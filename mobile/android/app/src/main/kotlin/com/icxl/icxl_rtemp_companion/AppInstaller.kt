package com.icxl.icxl_rtemp_companion

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.zip.ZipFile

private const val PREFS = "rider_update"
private const val SETTINGS_REQUEST = 4107
private const val ABI = "arm64-v8a"

private fun ByteArray.hex() = joinToString("") { "%02x".format(it) }

private fun signer(info: PackageInfo): String {
    val cert = info.signingInfo?.apkContentsSigners?.singleOrNull() ?: return ""
    return MessageDigest.getInstance("SHA-256").digest(cert.toByteArray()).hex()
}

/** Explicit, non-exported target for this application's own install session. */
class InstallStatusReceiver : BroadcastReceiver() {
    @Suppress("DEPRECATION")
    override fun onReceive(context: Context, intent: Intent) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val session = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
        if (session < 0 || prefs.getInt("session", -1) != session) return
        val state = when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                try {
                    context.startActivity(requireNotNull(confirm).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    return
                } catch (_: Exception) {
                    runCatching { context.packageManager.packageInstaller.abandonSession(session) }
                    "failed"
                }
            }
            PackageInstaller.STATUS_SUCCESS -> "verify"
            PackageInstaller.STATUS_FAILURE_ABORTED -> "cancelled"
            PackageInstaller.STATUS_FAILURE_BLOCKED -> "denied"
            PackageInstaller.STATUS_FAILURE_STORAGE -> "storage"
            else -> "failed"
        }
        prefs.edit().putString("state", state).remove("session").apply()
    }
}

/** Only an app-private, re-verified file can reach PackageInstaller.
 * No caller-provided file paths, URIs, commands or exported install actions. */
internal class AppInstaller(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val pm = activity.packageManager
    private val prefs = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private val apk = File(activity.cacheDir, "rider-updates/install.apk")
    private val worker = Executors.newSingleThreadExecutor()
    private var permission: MethodChannel.Result? = null
    private var missingSince: Long? = null

    // The system can remove a finished session before the status broadcast
    // arrives. Leave time for its cancellation or failure reason to arrive.
    private fun waiting(id: Int): Boolean {
        if (pm.packageInstaller.getSessionInfo(id) != null) {
            missingSince = null
            return true
        }
        val now = SystemClock.elapsedRealtime()
        if (missingSince == null) missingSince = now
        return now - (missingSince ?: now) < 5000L
    }

    @Suppress("DEPRECATION")
    private fun current() = pm.getPackageInfo(activity.packageName, PackageManager.GET_SIGNING_CERTIFICATES)

    @Suppress("DEPRECATION")
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> {
                val app = current()
                val pending = prefs.getLong("target", -1)
                val state = prefs.getString("state", null)
                val active = prefs.getInt("session", -1)
                val outcome = when {
                    pending < 0 -> null
                    app.longVersionCode == pending && signer(app) == prefs.getString("cert", null) -> "installed"
                    state == "waiting" && active >= 0 && waiting(active) -> "waiting"
                    state == "waiting" || state == "verify" -> "unverified"
                    else -> state
                }
                if (outcome != null && outcome != "waiting") {
                    missingSince = null
                    prefs.edit().clear().apply()
                }
                if (outcome == "installed") apk.delete()
                result.success(mapOf(
                    "version" to app.versionName, "code" to app.longVersionCode,
                    "package" to app.packageName, "sdk" to Build.VERSION.SDK_INT,
                    "abis" to Build.SUPPORTED_ABIS.toList(), "signer" to signer(app),
                    "path" to apk.absolutePath, "outcome" to outcome
                ))
            }
            "authorize" -> {
                when {
                    pm.canRequestPackageInstalls() -> result.success(true)
                    permission != null -> result.error("busy", "请先完成系统授权。", null)
                    else -> try {
                        permission = result
                        activity.startActivityForResult(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:${activity.packageName}")), SETTINGS_REQUEST)
                    } catch (_: Exception) {
                        permission = null
                        result.error("permission", "请在系统设置中允许本应用安装未知应用。", null)
                    }
                }
            }
            "verify", "install" -> worker.execute {
                try {
                    verify(call)
                    if (call.method == "install") install(call)
                    activity.runOnUiThread { result.success(true) }
                } catch (e: Exception) {
                    val message = if (e is Rejected) e.message else "无法验证或安装更新，请检查存储空间后重试。"
                    activity.runOnUiThread { result.error("install", message, null) }
                }
            }
            else -> result.notImplemented()
        }
    }

    fun onResult(code: Int) {
        if (code == SETTINGS_REQUEST) {
            permission?.success(pm.canRequestPackageInstalls())
            permission = null
        }
    }

    fun close() {
        permission?.success(false)
        permission = null
        worker.shutdown()
    }

    private class Rejected(message: String) : Exception(message)

    @Suppress("DEPRECATION")
    private fun verify(call: MethodCall) {
        val installed = current()
        if (apk.length() != call.argument<Number>("size")!!.toLong()) throw Rejected("安装包大小不符，请重新下载。")
        val digest = MessageDigest.getInstance("SHA-256")
        apk.inputStream().use { input ->
            val buffer = ByteArray(65536)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                digest.update(buffer, 0, n)
            }
        }
        if (digest.digest().hex() != call.argument<String>("hash")) throw Rejected("文件已变化，请重新下载。")
        val info = pm.getPackageArchiveInfo(apk.absolutePath, PackageManager.GET_SIGNING_CERTIFICATES)
            ?: throw Rejected("系统无法验证这个安装包，请重新下载。")
        val app = info.applicationInfo ?: throw Rejected("缺少应用信息。")
        if (info.packageName != installed.packageName || info.packageName != call.argument<String>("package") ||
            info.longVersionCode != call.argument<Number>("code")!!.toLong() ||
            info.longVersionCode <= installed.longVersionCode || info.versionName != call.argument<String>("version") ||
            (app.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0 || !info.splitNames.isNullOrEmpty()) {
            throw Rejected("应用包名、版本或发布类型不符，已停止安装。")
        }
        if (signer(info).isEmpty() || signer(info) != call.argument<String>("signer") ||
            signer(info) != signer(installed)) {
            throw Rejected("签名不匹配，无法覆盖安装。请先导出数据，再自行处理旧版本迁移。")
        }
        val abis = ZipFile(apk).use { zip ->
            zip.entries().asSequence().map { it.name }
                .filter { it.startsWith("lib/") && it.endsWith(".so") }
                .map { it.split('/')[1] }.toSet()
        }
        if (app.minSdkVersion != call.argument<Int>("sdk") || app.minSdkVersion > Build.VERSION.SDK_INT ||
            ABI !in Build.SUPPORTED_ABIS || abis != setOf(ABI)) throw Rejected("此安装包与手机系统或架构不兼容。")
    }

    private fun install(call: MethodCall) {
        if (!pm.canRequestPackageInstalls()) throw Rejected("尚未允许安装，请在系统设置中授权后重试。")
        val installer = pm.packageInstaller
        val prior = prefs.getInt("session", -1)
        if (prior >= 0 && installer.getSessionInfo(prior) != null) throw Rejected("请先完成系统安装确认。")
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(activity.packageName)
            setSize(apk.length())
            if (Build.VERSION.SDK_INT >= 31) setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED)
        }
        val id = installer.createSession(params)
        try {
            installer.openSession(id).use { session ->
                session.openWrite("base.apk", 0, apk.length()).use { output ->
                    apk.inputStream().use { it.copyTo(output) }
                    session.fsync(output)
                }
                // Persist before commit. A successful self-update can kill this
                // process before either Flutter or the receiver is called.
                check(prefs.edit().putLong("target", call.argument<Number>("code")!!.toLong())
                    .putString("cert", call.argument("signer")).putString("state", "waiting")
                    .putInt("session", id).commit())
                val mutable = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
                val callback = PendingIntent.getBroadcast(activity, id,
                    Intent(activity, InstallStatusReceiver::class.java), PendingIntent.FLAG_UPDATE_CURRENT or mutable)
                session.commit(callback.intentSender)
            }
        } catch (e: Exception) {
            prefs.edit().clear().apply()
            runCatching { installer.abandonSession(id) }
            throw e
        }
    }
}
