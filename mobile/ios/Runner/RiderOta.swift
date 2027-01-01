import CoreBluetooth
import Flutter
import JLLogHelper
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
    case "pending":
      guard session == nil, let saved = RiderOtaRecovery.load(),
            let device = args["device"] as? String, let uuid = UUID(uuidString: device),
            let packets = args["manufacturer"] as? [FlutterStandardTypedData],
            saved.address == nil ? saved.original == uuid :
              packets.isEmpty || packets.contains(where: { saved.matches(uuid, manufacturer: $0.data) }) else {
        result(nil)
        return
      }
      result(["original": saved.original.uuidString, "name": saved.name, "digest": saved.digest])
    case "verified":
      if session == nil, let saved = RiderOtaRecovery.load(),
         let device = args["original"] as? String, saved.original == UUID(uuidString: device),
         saved.digest == args["digest"] as? String {
        RiderOtaRecovery.clear()
      }
      result(nil)
    case "start", "resume":
      guard session == nil, let device = args["device"] as? String, let uuid = UUID(uuidString: device) else {
        result(FlutterError(code: "start", message: "升级正在进行或缺少设备", details: nil))
        return
      }
      let package: RiderOtaRecovery
      let resuming = call.method == "resume"
      if resuming {
        guard let saved = RiderOtaRecovery.load(), saved.digest == args["digest"] as? String,
              saved.original.uuidString == args["original"] as? String else {
          result(FlutterError(code: "resume", message: "原升级记录已变化，无法继续", details: nil))
          return
        }
        package = saved
      } else {
        guard let name = args["name"] as? String, let bytes = args["firmware"] as? FlutterStandardTypedData,
              !bytes.data.isEmpty else {
          result(FlutterError(code: "start", message: "缺少升级包", details: nil))
          return
        }
        package = RiderOtaRecovery(original: uuid, address: nil, name: name, firmware: bytes.data)
      }
      session = RiderOta(id: id, package: package, loader: resuming ? uuid : nil, channel: channel) { [weak self] value in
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

/// Use the SDK's delegate API for both links. In 2.6.0 the internal reconnect
/// manager keeps a non-owning result block after resetting the first manager.
private final class RiderOta: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate,
    JLHashHandlerDelegate, JL_OTAManagerDelegate {
  let id: Int
  private var package: RiderOtaRecovery
  private let selectedLoader: UUID?
  private var onLoader: Bool
  private var waitingForDisconnect = false
  private var transferStarted = false
  private var completed = false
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
  private enum Probe { case off, ready, waiting }
  private var probe = Probe.off
  private var closed = false
  private let service = CBUUID(string: "AE00")
  private let writeID = CBUUID(string: "AE01")
  private let notifyID = CBUUID(string: "AE02")

  init(id: Int, package: RiderOtaRecovery, loader: UUID?, channel: FlutterMethodChannel,
       complete: @escaping FlutterResult) {
    self.id = id
    self.package = package
    self.selectedLoader = loader
    self.onLoader = loader != nil
    self.channel = channel
    self.complete = complete
    super.init()
    // Do not write the SDK's authentication frames to Documents.
    JLLogManager.saveLog(asFile: false)
    JLLogManager.setLog(false, isMore: false, level: .ERROR)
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
    if onLoader {
      scanForLoader()
      return
    }
    guard let target = central.retrievePeripherals(withIdentifiers: [package.original]).first else {
      fail("connect", "未找到刚才连接的设备，请重新扫描")
      return
    }
    connect(target)
  }

  private func connect(_ target: CBPeripheral) {
    peripheral = target
    target.delegate = self
    central.connect(target)
  }

  private func scanForLoader() {
    guard !closed, peripheral == nil, !central.isScanning else { return }
    onLoader = true
    waitingForDisconnect = false
    started = false
    probe = .off
    authenticated = false
    auth.stopAuthPair()
    manager.resetOTAManager()
    progress("reconnecting")
    central.scanForPeripherals(withServices: nil,
                               options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
  }

  func centralManager(_ central: CBCentralManager, didDiscover candidate: CBPeripheral,
                      advertisementData: [String: Any], rssi RSSI: NSNumber) {
    guard !closed, onLoader, peripheral == nil,
          selectedLoader == nil || selectedLoader == candidate.identifier,
          package.matches(candidate.identifier,
                          manufacturer: advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data) else { return }
    central.stopScan()
    connect(candidate)
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    guard !closed, self.peripheral === peripheral else { return }
    peripheral.discoverServices(onLoader ? nil : [service])
  }

  func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
    if self.peripheral === peripheral { fail("connect", "无法连接升级设备，请靠近设备后重试") }
  }

  func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                      error: Error?) {
    guard !closed, self.peripheral === peripheral else { return }
    peripheral.delegate = nil
    self.peripheral = nil
    tx = nil
    pending.removeAll()
    if completed {
      finish(true)
      return
    }
    // With cmdOTAData the SDK may emit the reconnect event synchronously
    // from this notification, after the physical link has already gone away.
    manager.noteEntityDisconnected()
    if waitingForDisconnect { scanForLoader() }
    else if !started { fail("connect", "升级连接已断开") }
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard !closed, self.peripheral === peripheral else { return }
    guard error == nil, let services = peripheral.services,
          !onLoader || services.count == 1, let ota = services.first(where: { $0.uuid == service }) else {
      fail("AE00", "未发现 RCSP 升级服务")
      return
    }
    peripheral.discoverCharacteristics([writeID, notifyID], for: ota)
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                  error: Error?) {
    guard !closed, self.peripheral === peripheral else { return }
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
    guard !closed, self.peripheral === peripheral, !authenticated, !started else { return }
    guard c.uuid == notifyID, c.isNotifying, error == nil else {
      fail("AE02", "升级通道不可用，请断开其他升级客户端")
      return
    }
    progress("authenticating")
    manager.delegate = self
    manager.logSendData(false)
    manager.mBLE_UUID = peripheral.identifier.uuidString
    manager.mBLE_NAME = peripheral.name ?? "OCBT-T1"
    manager.noteEntityConnected()
    auth.delegate = self
    auth.hashResetPair()
    auth.bluetoothPairingKey(nil) { [weak self] ok in
      DispatchQueue.main.async {
        guard let self, !self.closed, self.peripheral === peripheral else { return }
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
    guard !closed, self.peripheral === peripheral else { return }
    guard c.uuid == notifyID, let value = c.value, error == nil else {
      fail("AE02", "无法接收升级数据")
      return
    }
    if authenticated {
      if probe == .waiting {
        channel.invokeMethod("check", arguments: [
          "id": id, "loader": onLoader, "reply": FlutterStandardTypedData(bytes: value)
        ])
      }
      manager.cmdOtaDataReceive(value)
    } else { auth.inputPairData(value) }
  }

  func hash(onPairOutputData data: Data) { otaDataSend(data) }

  func otaDataSend(_ data: Data) {
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.closed, let peripheral = self.peripheral, self.tx != nil else { return }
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

  func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
    if !closed, self.peripheral === peripheral { drain() }
  }

  private func drain() {
    guard let peripheral, let tx else { return }
    while !pending.isEmpty && peripheral.canSendWriteWithoutResponse {
      let chunk = pending.removeFirst()
      peripheral.writeValue(chunk, for: tx, type: .withoutResponse)
      // Only observe actual RCSP command submissions, never the pairing data
      // or the contents of firmware blocks. A BLE write is not a device reply.
      if probe != .off, chunk.count >= 8, chunk.starts(with: [0xfe, 0xdc, 0xba]) {
        let op = chunk[4]
        if chunk[3] & 0x80 != 0 && (op == 0xe1 || op == 0xe2) {
          probe = .waiting
          channel.invokeMethod("check", arguments: [
            "id": id, "loader": onLoader, "op": Int(op), "sn": Int(chunk[7])
          ])
        } else {
          probe = op == 0xe5 ? .off : .ready
        }
      }
    }
  }

  func otaFeatureResult(_ manager: JL_OTAManager) {
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.closed, self.authenticated, !self.started, self.peripheral != nil else { return }
      guard manager.otaPartition == .single,
            self.onLoader ? manager.otaStatus == .force && manager.bootloaderType.rawValue == 0
                          : manager.otaStatus == .normal else {
        self.fail("mode", "设备升级模式与当前步骤不一致，已停止")
        return
      }
      if !self.onLoader {
        let address = RiderOtaRecovery.normalized(manager.bleAddr)
        guard address != nil || manager.otaReconnectType.rawValue == 0 else {
          self.fail("identity", "无法确认设备的升级地址，已停止")
          return
        }
        self.package = RiderOtaRecovery(original: self.package.original, address: address,
                                       name: self.package.name, firmware: self.package.firmware)
        do { try self.package.save() } catch {
          self.fail("storage", "无法保留升级包，请检查手机存储空间")
          return
        }
      }
      self.started = true
      self.probe = .ready
      self.progress("checking")
      manager.cmdOTAData(self.package.firmware)
      if !self.onLoader {
        // The SDK can time out on E1/E2 without a terminal callback when
        // both byte counters are still zero. Never replay a write on timeout.
        DispatchQueue.main.asyncAfter(deadline: .now() + 18) { [weak self] in
          guard let self, !self.closed, !self.transferStarted, !self.onLoader,
                self.manager.otaSent == 0, self.manager.otaLength == 0 else { return }
          self.fail("preflight", "设备未响应升级准备指令")
        }
      }
    }
  }

  func otaUpgradeResult(_ result: JL_OTAResult, progress: Float) {
    DispatchQueue.main.async { [weak self] in self?.handle(result, progress) }
  }

  private func handle(_ result: JL_OTAResult, _ fraction: Float) {
    guard !closed, started, !completed else { return }
    let code = String(format: "0x%02X", result.rawValue)
    switch result {
    case .preparing, .prepared:
      probe = .off
      transferStarted = true
      progress("preparing", result == .prepared ? 1 : fraction)
    case .reconnect, .reconnectWithMacAddr:
      guard !onLoader, !waitingForDisconnect else { return }
      transferStarted = true
      if result == .reconnect {
        package = RiderOtaRecovery(original: package.original, address: nil,
                                    name: package.name, firmware: package.firmware)
        try? package.save()
      } else if package.address?.isEmpty != false {
        fail("identity", "无法确认升级设备地址，已停止")
        return
      }
      waitingForDisconnect = true
      if peripheral == nil { scanForLoader() }
    case .upgrading:
      probe = .off
      transferStarted = true
      progress("writing", fraction)
    case .success, .reboot:
      // Let the SDK flush the reboot command. The expected disconnect may
      // race its reboot notification. Dart still checks DIS on the original ID.
      completed = true
      progress("restarting")
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
        self?.finish(true)
      }
    case .disconnect:
      if !waitingForDisconnect { fail(code, "升级连接已断开") }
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
    let canReconnect = !onLoader && !transferStarted && (!started || manager.otaSent == 0)
    if canReconnect && started { RiderOtaRecovery.clear() }
    finish(FlutterError(code: code, message: message, details: ["beforeTransfer": canReconnect]))
  }

  private func finish(_ result: Any) {
    guard !closed else { return }
    closed = true
    auth.delegate = nil
    auth.stopAuthPair()
    manager.delegate = nil
    manager.resetOTAManager()
    peripheral?.delegate = nil
    central.stopScan()
    central.delegate = nil
    if let peripheral { central.cancelPeripheralConnection(peripheral) }
    UIApplication.shared.isIdleTimerDisabled = previousIdleTimer
    complete(result)
  }
}
