package com.icxl.icxl_rtemp_companion

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.EventChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/** A file manager may launch us before Flutter subscribes. Keep only the
 * latest selection and never interpret a provider's display name as a path. */
class FirmwareFiles(context: Context) : EventChannel.StreamHandler {
    private val resolver = context.contentResolver
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var pending: Map<String, Any>? = null
    @Volatile private var generation = 0

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        pending?.let { events.success(it) }
        pending = null
    }

    override fun onCancel(arguments: Any?) { sink = null }

    fun close() {
        generation++
        sink = null
        pending = null
        worker.shutdownNow()
    }

    @Suppress("DEPRECATION")
    fun open(intent: Intent) {
        val uri = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> runCatching {
                if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                }
            }.getOrNull()
            else -> return
        }
        val current = ++generation
        pending = null
        worker.execute {
            if (current != generation) return@execute
            val result = try {
                require(uri != null && uri.scheme == ContentResolver.SCHEME_CONTENT)
                read(uri)
            } catch (_: Exception) {
                mapOf("error" to "无法读取文件，请将升级包存到手机后重新选择。")
            }
            main.post {
                if (current == generation) {
                    sink?.success(result) ?: run { pending = result }
                }
            }
        }
    }

    private fun read(uri: Uri): Map<String, Any> {
        val column = OpenableColumns.DISPLAY_NAME
        val name = runCatching {
            resolver.query(uri, arrayOf(column), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(it.getColumnIndexOrThrow(column)) else null
            }
        }.getOrNull() ?: uri.lastPathSegment?.substringAfterLast('/')
        if (name == null || !name.endsWith(".ufw", ignoreCase = true)) {
            return mapOf("error" to "请选择 Rider 的 .ufw 升级包。")
        }
        // Length metadata is optional and untrusted, even for local files.
        val limit = 2 * 1024 * 1024
        val data = ByteArrayOutputStream()
        requireNotNull(resolver.openInputStream(uri)).use { input ->
            val buffer = ByteArray(16 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                require(count > 0)
                if (data.size() + count > limit) {
                    return mapOf("error" to "升级包超过 2 MiB，请检查文件。")
                }
                data.write(buffer, 0, count)
            }
        }
        return mapOf("name" to name, "bytes" to data.toByteArray())
    }
}
