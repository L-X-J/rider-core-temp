package com.icxl.icxl_rtemp_companion

import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var installer: AppInstaller? = null
    private var ota: RiderOta? = null

    private val files by lazy { FirmwareFiles(applicationContext) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) {
            files.open(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        files.open(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        installer = AppInstaller(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.icxl.rtemp/update")
            .setMethodCallHandler(installer)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.icxl.rtemp/firmware")
            .setStreamHandler(files)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.icxl.rtemp/ota")
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<Int>("id")
            when (call.method) {
                "start" -> {
                    val device = call.argument<String>("device")
                    val data = call.argument<ByteArray>("firmware")
                    if (ota != null || id == null || device == null || data == null || data.isEmpty()) {
                        result.error("start", "升级正在进行或缺少设备和升级包", null)
                        return@setMethodCallHandler
                    }
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    val wasOn = window.attributes.flags and flag != 0
                    try {
                        val session = RiderOta(applicationContext, id, channel) { code, message ->
                            ota = null
                            if (!wasOn) window.clearFlags(flag)
                            if (code == null) result.success(true) else result.error(code, message, null)
                        }
                        ota = session
                        window.addFlags(flag)
                        session.start(device, data)
                    } catch (e: Exception) {
                        ota?.close()
                        ota = null
                        if (!wasOn) window.clearFlags(flag)
                        result.error("start", "无法启动升级，请检查蓝牙与附近设备权限", null)
                    }
                }
                "release" -> {
                    ota?.takeIf { it.id == id }?.abort()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        installer?.onResult(requestCode)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        installer?.close()
        installer = null
        files.close()
        ota?.abort()
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
