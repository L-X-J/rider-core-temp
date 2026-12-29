package com.icxl.icxl_rtemp_companion

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.os.Handler
import android.os.Looper
import com.jieli.jl_bt_ota.constant.ErrorCode
import com.jieli.jl_bt_ota.constant.JL_Constant
import com.jieli.jl_bt_ota.constant.StateCode
import com.jieli.jl_bt_ota.impl.BluetoothOTAManager
import com.jieli.jl_bt_ota.interfaces.BtEventCallback
import com.jieli.jl_bt_ota.interfaces.IUpgradeCallback
import com.jieli.jl_bt_ota.model.BluetoothOTAConfigure
import com.jieli.jl_bt_ota.model.base.BaseError
import com.jieli.jl_bt_ota.model.ble.BleConnectParam
import com.jieli.jl_bt_ota.util.JL_Log
import io.flutter.plugin.common.MethodChannel

/** The application GATT is ours. After loader handoff the SDK owns BLE and
 * matches the reboot advertisement, which can have a different address. */
@SuppressLint("MissingPermission")
internal class RiderOta(
    private val app: Context,
    val id: Int,
    private val channel: MethodChannel,
    private val complete: (String?, String?) -> Unit
) : BluetoothOTAManager(app) {
    private val main = Handler(Looper.getMainLooper())
    private var started = false
    private var closed = false
    private val link = OtaGatt(this)

    fun start(address: String, data: ByteArray) {
        JL_Log.setLog(false)
        val device = app.getSystemService(BluetoothManager::class.java).adapter.getRemoteDevice(address)
        configure(BluetoothOTAConfigure.createDefault()
            .setPriority(BluetoothOTAConfigure.PREFER_BLE)
            .setUseAuthDevice(true)
            .setUseReconnect(false)
            .setBleConnectParam(BleConnectParam())
            .setBleScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .setNeedChangeMtu(false)
            .setFirmwareFileData(data))
        registerBluetoothCallback(events)
        link.open(app, device, main)
    }

    override fun getConnectedDevice(): BluetoothDevice? = link.connected?.device
    override fun getConnectedBluetoothGatt(): BluetoothGatt? = link.connected

    // The non-null BleConnectParam enables the SDK's built-in reconnect.
    override fun connectBluetoothDevice(device: BluetoothDevice?) = Unit

    override fun disconnectBluetoothDevice(device: BluetoothDevice?) {
        main.post { if (!closed && device == link.connected?.device) link.disconnect() }
    }

    override fun sendDataToDevice(device: BluetoothDevice?, data: ByteArray?): Boolean {
        if (device == null || data == null || device != link.connected?.device) return false
        val copy = data.copyOf()
        return main.post { if (!closed && device == link.connected?.device) link.write(copy) }
    }

    private val events = object : BtEventCallback() {
        override fun onConnection(device: BluetoothDevice?, status: Int) {
            main.post {
                if (closed || started) return@post
                when (status) {
                    StateCode.CONNECTION_OK -> {
                        if (device == null || device != link.connected?.device) return@post
                        started = true
                        try {
                            startOTA(upgrade)
                        } catch (_: Exception) {
                            fail("start", "无法启动升级，请检查设备和蓝牙权限")
                        }
                    }
                    StateCode.CONNECTION_FAILED, StateCode.CONNECTION_DISCONNECT ->
                        fail("auth", "认证或读取设备信息失败，请重新连接")
                }
            }
        }

        override fun onError(error: BaseError?) {
            main.post { if (!started) sdkError(error) }
        }
    }

    private val upgrade = object : IUpgradeCallback {
        override fun onStartOTA() = progress("checking")
        override fun onNeedReconnect(addr: String?, isNewReconnectWay: Boolean) =
            progress("reconnecting")

        override fun onProgress(type: Int, progress: Float) {
            val phase = if (type == JL_Constant.TYPE_CHECK_FILE) "checking" else "writing"
            progress(phase, progress / 100.0)
        }

        override fun onStopOTA() {
            main.post { finish(null, null) }
        }

        override fun onCancelOTA() = fail("cancelled", "设备已取消升级")
        override fun onError(error: BaseError?) = sdkError(error)
    }

    fun progress(phase: String, fraction: Double? = null) {
        main.post {
            if (!closed) channel.invokeMethod("progress", mapOf(
                "id" to id, "phase" to phase, "fraction" to fraction
            ))
        }
    }

    private fun sdkError(error: BaseError?) {
        val code = error?.subCode ?: ErrorCode.ERR_UNKNOWN
        val op = error?.opCode ?: -1
        val detail = when (code) {
            ErrorCode.SUB_ERR_SEND_TIMEOUT ->
                if (op == 0xE1) "设备未响应升级文件偏移查询，请核对当前固件的 OTA 支持"
                else "设备响应超时，请检查连接和固件"
            ErrorCode.SUB_ERR_AUTH_DEVICE -> "设备认证失败"
            ErrorCode.SUB_ERR_DEVICE_LOW_VOLTAGE -> "设备电压过低，请先充电"
            ErrorCode.SUB_ERR_DEVICE_IN_DOUBLE_CONNECTION -> "请断开码表或其他手机后重试"
            ErrorCode.SUB_ERR_RECONNECT_TIMEOUT, ErrorCode.SUB_ERR_RECONNECT_FAILED ->
                "未能回连升级设备，请保持供电并检查设备状态"
            ErrorCode.SUB_ERR_UPGRADE_SAME_FILE, ErrorCode.SUB_ERR_UPGRADE_FILE_VERSION_SAME ->
                "设备报告固件版本相同"
            ErrorCode.SUB_ERR_CHECK_UPGRADE_FILE, ErrorCode.SUB_ERR_UPGRADE_TYPE_NOT_MATCH,
            ErrorCode.SUB_ERR_UPGRADE_KEY_NOT_MATCH -> "升级包校验失败，请核对板型与文件"
            else -> "设备升级失败，请检查升级包和蓝牙连接"
        }
        val command = if (op in 1..255) " / 0x%02X".format(op) else ""
        fail("0x%04X".format(code) + command, detail)
    }

    fun fail(code: String, message: String) {
        main.post { finish(code, message) }
    }

    fun abort() = finish("timeout", "升级会话已结束")

    private fun finish(code: String?, message: String?) {
        if (closed) return
        close()
        complete(code, message)
    }

    fun close() {
        if (closed) return
        closed = true
        link.close()
        unregisterBluetoothCallback(events)
        release()
    }
}
