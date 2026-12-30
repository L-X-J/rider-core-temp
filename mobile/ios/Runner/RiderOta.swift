import CoreBluetooth
import Flutter
import JL_HashPair
import JL_OTALib
import UIKit

final class RiderOtaPlugin: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private var session: RiderOta?

  private init(channel: FlutterMethodChannel) { self.channel = channel }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "com.icxl.rtemp/ota", binaryMessenger: registrar.messenger())
    let plugin = RiderOtaPlugin(channel: channel)
    registrar.addMethodCallDelegate(plugin, channel: channel)
    registrar.publish(plugin)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any], let id = args["id"] as? Int else {
      result(FlutterError(code: "args", message: "缺少升级参数", details: nil))
      return
    }
    switch call.method {
    case "start":
      guard session == nil, let device = args["device"] as? String,
            let uuid = UUID(uuidString: device),
            let bytes = args["firmware"] as? FlutterStandardTypedData, !bytes.data.isEmpty else {
        result(FlutterError(code: "start", message: "升级正在进行或缺少设备和升级包", details: nil))
        return
      }
      session = RiderOta(id: id, device: uuid, data: bytes.data, channel: channel) { [weak self] value in
        self?.session = nil
        result(value)
      }
    case "release":
      if session?.id == id { session?.abort() }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func detachFromEngine(for registrar: FlutterPluginRegistrar) { session?.abort() }
}

/// Own the original peripheral only. cmdUpgrade handles the loader's new
/// advertisement, authentication and second connection inside the SDK.
private final class RiderOta: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate,
    JLHashHandlerDelegate, JL_OTAManagerDelegate {
  let id: Int
  private let device: UUID
  private let data: Data
  private let channel: FlutterMethodChannel
  private let complete: FlutterResult
  private let previousIdleTimer = UIApplication.shared.isIdleTimerDisabled
  private let manager = JL_OTAManager.getOTAManager()
  private let auth = JLHashHandler()
  private var central: CBCentralManager!
  private var peripheral: CBPeripheral?
  private var tx: CBCharacteristic?
  private var pending = [Data]()
  private var authenticated = false
  private var started = false
  private var closed = false
  private let service = CBUUID(string: "AE00")
  private let writeID = CBUUID(string: "AE01")
  private let notifyID = CBUUID(string: "AE02")

  init(id: Int, device: UUID, data: Data, channel: FlutterMethodChannel,
       complete: @escaping FlutterResult) {
    self.id = id
    self.device = device
    self.data = data
    self.channel = channel
    self.complete = complete
    super.init()
    UIApplication.shared.isIdleTimerDisabled = true
    central = CBCentralManager(delegate: self, queue: .main)
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    guard !closed, central.state != .unknown else { return }
    guard central.state == .poweredOn else {
      fail("bluetooth", "请检查蓝牙开关和权限")
      return
    }
    guard peripheral == nil, !started else { return }
    guard let target = central.retrievePeripherals(withIdentifiers: [device]).first else {
      fail("connect", "未找到刚才连接的设备，请重新扫描")
      return
    }
    peripheral = target
    target.delegate = self
    central.connect(target)
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    peripheral.discoverServices([service])
  }

  func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
    fail("connect", "无法连接升级设备，请靠近设备后重试")
  }

  func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                      error: Error?) {
    guard !closed else { return }
    tx = nil
    pending.removeAll()
    manager.noteEntityDisconnected()
    if !started { fail("connect", "升级连接已断开") }
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard error == nil, let ota = peripheral.services?.first(where: { $0.uuid == service }) else {
      fail("AE00", "未发现 RCSP 升级服务")
      return
    }
    peripheral.discoverCharacteristics([writeID, notifyID], for: ota)
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                  error: Error?) {
    guard error == nil, let chars = service.characteristics,
          let write = chars.first(where: { $0.uuid == writeID && $0.properties.contains(.writeWithoutResponse) }),
          let notify = chars.first(where: { $0.uuid == notifyID && $0.properties.contains(.notify) }) else {
      fail("AE00", "未发现完整的 RCSP 升级通道")
      return
    }
    tx = write
    peripheral.setNotifyValue(true, for: notify)
  }

  func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic,
                  error: Error?) {
    guard c.uuid == notifyID, c.isNotifying, error == nil else {
      fail("AE02", "升级通道不可用，请断开其他升级客户端")
      return
    }
    progress("authenticating")
    manager.delegate = self
    manager.logSendData(false)
    manager.mBLE_UUID = device.uuidString
    manager.mBLE_NAME = peripheral.name ?? "ICXL-RTemp"
    manager.noteEntityConnected()
    auth.delegate = self
    auth.hashResetPair()
    auth.bluetoothPairingKey(nil) { [weak self] ok in
      DispatchQueue.main.async {
        guard let self, !self.closed else { return }
        guard ok else {
          self.fail("auth", "设备认证失败")
          return
        }
        self.authenticated = true
        self.manager.cmdTargetFeature()
      }
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
    guard c.uuid == notifyID, let value = c.value, error == nil else {
      fail("AE02", "无法接收升级数据")
      return
    }
    if authenticated { manager.cmdOtaDataReceive(value) }
    else { auth.inputPairData(value) }
  }

  func hash(onPairOutputData data: Data) { otaDataSend(data) }

  func otaDataSend(_ data: Data) {
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.closed, let peripheral = self.peripheral else { return }
      let size = min(244, peripheral.maximumWriteValueLength(for: .withoutResponse))
      guard size > 0 else {
        self.fail("AE01", "蓝牙写入长度无效")
        return
      }
      var remaining = data[...]
      while !remaining.isEmpty {
        self.pending.append(Data(remaining.prefix(size)))
        remaining = remaining.dropFirst(size)
      }
      self.drain()
    }
  }

  func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) { drain() }

  private func drain() {
    guard let peripheral, let tx else { return }
    while !pending.isEmpty && peripheral.canSendWriteWithoutResponse {
      peripheral.writeValue(pending.removeFirst(), for: tx, type: .withoutResponse)
    }
  }

  func otaFeatureResult(_ manager: JL_OTAManager) {
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.closed, self.authenticated, !self.started else { return }
      self.started = true
      self.progress("checking")
      let option = JLOtaReConnectOption.default()
      option.deviceAuthorize = true
      manager.cmdUpgrade(self.data, option: option) { [weak self] result, fraction in
        DispatchQueue.main.async { self?.handle(result, fraction) }
      }
    }
  }

  private func handle(_ result: JL_OTAResult, _ fraction: Float) {
    guard !closed else { return }
    let code = String(format: "0x%02X", result.rawValue)
    switch result {
    case .preparing: progress("checking", fraction)
    case .prepared: progress("checking", 1)
    case .reconnect, .reconnectWithMacAddr: progress("reconnecting")
    case .upgrading: progress("writing", fraction)
    case .success, .reboot: finish(true)
    case .lowPower: fail(code, "设备电压过低，请先充电")
    case .failedConnectMore: fail(code, "请断开码表或其他手机后重试")
    case .failCmdTimeout, .commandFail: fail(code, "设备指令失败或超时，请核对当前固件的 OTA 支持")
    case .failSameVersion: fail(code, "设备报告固件版本相同")
    case .failErrorFile, .failVerification, .failKey, .failUboot, .infoFail:
      fail(code, "升级包校验失败，请核对板型与文件")
    default: fail(code, "设备升级失败，请检查升级包和蓝牙连接")
    }
  }

  private func progress(_ phase: String, _ fraction: Float? = nil) {
    var event: [String: Any] = ["id": id, "phase": phase]
    if let fraction { event["fraction"] = Double(fraction) }
    channel.invokeMethod("progress", arguments: event)
  }

  func abort() { fail("timeout", "升级会话已结束") }

  private func fail(_ code: String, _ message: String) {
    finish(FlutterError(code: code, message: message, details: nil))
  }

  private func finish(_ result: Any) {
    guard !closed else { return }
    closed = true
    auth.delegate = nil
    auth.stopAuthPair()
    manager.delegate = nil
    manager.resetOTAManager()
    peripheral?.delegate = nil
    central.delegate = nil
    if let peripheral { central.cancelPeripheralConnection(peripheral) }
    UIApplication.shared.isIdleTimerDisabled = previousIdleTimer
    complete(result)
  }
}
