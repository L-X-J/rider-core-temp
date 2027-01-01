@file:Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")

package com.icxl.icxl_rtemp_companion

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.os.Handler
import com.jieli.jl_bt_ota.constant.StateCode
import java.util.UUID

/** Only the initial Rider link. All GATT operations and callbacks run on main. */
@SuppressLint("MissingPermission")
internal class OtaGatt(private val session: RiderOta) : BluetoothGattCallback() {
    private fun uuid(short: String) = UUID.fromString("0000$short-0000-1000-8000-00805f9b34fb")
    private val service = uuid("ae00")
    private val tx = uuid("ae01")
    private val rx = uuid("ae02")
    private val ccc = uuid("2902")
    private var active: BluetoothGatt? = null
    @Volatile var connected: BluetoothGatt? = null
        private set
    private var mtu = 23
    private var waitingForMtu = false
    private val pending = ArrayDeque<ByteArray>()

    fun open(context: Context, device: BluetoothDevice, main: Handler) {
        active = device.connectGatt(
            context, false, this, BluetoothDevice.TRANSPORT_LE, BluetoothDevice.PHY_LE_1M_MASK, main
        )
        if (active == null) session.fail("connect", "无法连接升级设备")
    }

    override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
        if (active !== gatt) return
        if (status != BluetoothGatt.GATT_SUCCESS || newState == BluetoothProfile.STATE_DISCONNECTED) {
            val ready = connected != null
            close()
            if (ready) {
                // A single-bank loader deliberately drops the first connection.
                session.onBtDeviceConnection(gatt.device, StateCode.CONNECTION_DISCONNECT)
            } else {
                session.fail("connect-$status", "升级连接已断开，请靠近设备后重试")
            }
        } else if (newState == BluetoothProfile.STATE_CONNECTED && !gatt.discoverServices()) {
            session.fail("discovery", "无法发现升级服务")
        }
    }

    override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
        if (active !== gatt) return
        val ota = gatt.getService(service)
        if (status != 0 || ota?.getCharacteristic(tx) == null || ota.getCharacteristic(rx) == null) {
            session.fail("AE00", "未发现完整的 RCSP 升级服务")
            return
        }
        waitingForMtu = gatt.requestMtu(247)
        if (!waitingForMtu) subscribe(gatt)
    }

    override fun onMtuChanged(gatt: BluetoothGatt, value: Int, status: Int) {
        if (active !== gatt) return
        if (status == 0) mtu = value.coerceIn(23, 247)
        // Android may also report a link-wide change before service discovery.
        if (waitingForMtu) {
            waitingForMtu = false
            subscribe(gatt)
        } else if (connected != null) {
            session.onMtuChanged(gatt, mtu, status)
        }
    }

    private fun subscribe(gatt: BluetoothGatt) {
        val notify = gatt.getService(service)?.getCharacteristic(rx)
        val descriptor = notify?.getDescriptor(ccc)
        if (descriptor == null || !gatt.setCharacteristicNotification(notify, true)) {
            session.fail("AE02", "无法订阅升级通知")
            return
        }
        descriptor.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
        if (!gatt.writeDescriptor(descriptor)) session.fail("AE02", "启用升级通知失败")
    }

    override fun onDescriptorWrite(gatt: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
        if (active !== gatt || descriptor.uuid != ccc || descriptor.characteristic.uuid != rx) return
        if (status != 0) {
            session.fail("AE02-$status", "升级通道不可用，请断开其他升级客户端")
            return
        }
        connected = gatt
        session.progress("authenticating")
        session.onBtDeviceConnection(gatt.device, StateCode.CONNECTION_OK)
        session.onMtuChanged(gatt, mtu, BluetoothGatt.GATT_SUCCESS)
    }

    override fun onCharacteristicChanged(gatt: BluetoothGatt, c: BluetoothGattCharacteristic) {
        onCharacteristicChanged(gatt, c, c.value ?: return)
    }

    override fun onCharacteristicChanged(gatt: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
        if (connected === gatt && c.uuid == rx && c.service.uuid == service) {
            session.observeReply(value)
            session.onReceiveDeviceData(gatt.device, value)
        }
    }

    // RCSP packets can exceed ATT payload size. Keep the in-flight chunk
    // at the head until Android accepts it, even for WRITE_NO_RESPONSE.
    fun write(bytes: ByteArray) {
        val idle = pending.isEmpty()
        val size = mtu - 3
        for (start in bytes.indices step size) {
            pending.addLast(bytes.copyOfRange(start, minOf(start + size, bytes.size)))
        }
        if (idle) sendHead()
    }

    private fun sendHead() {
        val gatt = connected ?: return
        val chunk = pending.firstOrNull() ?: return
        val write = gatt.getService(service)?.getCharacteristic(tx)
            ?: return session.fail("AE01", "升级写入通道已失效")
        write.writeType = BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
        write.value = chunk
        if (gatt.writeCharacteristic(write)) session.observeWrite(chunk)
        else session.fail("AE01", "升级写入失败")
    }

    override fun onCharacteristicWrite(gatt: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
        if (connected !== gatt || c.uuid != tx || pending.isEmpty()) return
        if (status != 0) {
            session.fail("AE01-$status", "升级写入失败")
            return
        }
        pending.removeFirst()
        sendHead()
    }

    fun disconnect() {
        active?.disconnect()
    }

    fun close() {
        connected = null
        pending.clear()
        val gatt = active
        active = null
        gatt?.close()
    }
}
