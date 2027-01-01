#!/usr/bin/env swift
// Compile or interpret on macOS. Offline modes never create a CBCentralManager.
import Foundation
import CoreBluetooth
import Darwin

private let traceService = CBUUID(string: "00002140-5B1E-4347-B07C-97B514DAE121")
private let traceCharacteristic = CBUUID(string: "00002141-5B1E-4347-B07C-97B514DAE121")
private let names = ["closed", "waiting_for_key", "empty", "connection", "disconnect",
                     "cccd", "read_copy", "tx_submit", "tx_blocked", "indication_complete",
                     "control_point_write"]

private enum TraceError: Error, CustomStringConvertible {
    case invalid(String)
    var description: String { switch self { case .invalid(let message): return message } }
}

// Both versions have a 19-byte header and three trailing UInt16 counters.
private enum TraceLayout: UInt8 {
    case v1 = 1, v2 = 2

    var capacity: Int { self == .v1 ? 7 : 10 }
    var counters: Int { 19 + capacity }
    var size: Int { counters + 6 }
    var minimumMTU: Int { size + 2 }
}

private func hex(_ bytes: some Sequence<UInt8>) -> String {
    bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
}

private func parseHex(_ value: String) throws -> Data {
    let compact = value.filter { !$0.isWhitespace }
    guard !compact.isEmpty, compact.count.isMultiple(of: 2),
          compact.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
        throw TraceError.invalid("HEX 必须由完整的十六进制字节组成，可用空格分隔")
    }
    let characters = Array(compact)
    return Data(stride(from: 0, to: characters.count, by: 2).map {
        UInt8(String(characters[$0...($0 + 1)]), radix: 16)!
    })
}

private func decode(_ data: Data, mtu: Int? = nil) throws -> [String: Any] {
    let b = Array(data)
    guard let first = b.first, let layout = TraceLayout(rawValue: first >> 4) else {
        throw TraceError.invalid("缺少或不支持的诊断帧版本")
    }
    guard b.count == layout.size else {
        throw TraceError.invalid("v\(layout.rawValue) 诊断帧长度应为 \(layout.size) 字节")
    }
    if let mtu, mtu < layout.minimumMTU {
        throw TraceError.invalid("v\(layout.rawValue) 诊断要求 ATT MTU 至少为 \(layout.minimumMTU)")
    }
    let kind = Int(first & 15)
    guard names.indices.contains(kind) else { throw TraceError.invalid("不支持的事件类型") }
    var event: [String: Any] = ["version": Int(layout.rawValue), "kind": kind,
                               "event": names[kind], "raw_hex": hex(b)]
    func u16(_ offset: Int) -> UInt16 { UInt16(b[offset]) | UInt16(b[offset + 1]) << 8 }
    func u32(_ offset: Int) -> UInt32 { UInt32(u16(offset)) | UInt32(u16(offset + 2)) << 16 }
    let length = Int(b[18] & 15), offset = Int(b[18] >> 4)
    guard offset + length <= layout.capacity, offset == 0 || kind == 6 else {
        throw TraceError.invalid("诊断有效载荷或读取偏移越界")
    }
    let counters = layout.counters
    event.merge([
        "core_notify": b[1] & 1 != 0,
        "control_indicate": b[1] & 2 != 0,
        "hts_indicate": b[1] & 4 != 0,
        "attribute_handle": String(format: "%04X", UInt16(b[2])),
        "generation": Int(b[3]), "connection_handle": String(format: "%04X", u16(4)),
        "event_sequence": Int(u16(6)), "uptime_ms": UInt64(u32(8)),
        "sample_sequence": UInt64(u32(12)), "result": Int(Int16(bitPattern: u16(16))),
        "read_offset": offset, "payload_length": length,
        "payload_hex": hex(b[19..<(19 + length)]),
        "blocked": Int(u16(counters)), "failed": Int(u16(counters + 2)),
        "dropped": Int(u16(counters + 4))
    ]) { _, new in new }
    return event
}

private func emit(_ fields: [String: Any]) {
    var fields = fields
    let date = ISO8601DateFormatter()
    date.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    fields["mac_time"] = date.string(from: Date())
    let data = try! JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
    FileHandle.standardOutput.write(data + Data([10]))
}

private func message(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

// Use the protocol's stable fields to suppress repetitive empty-state polls.
private func statusSignature(_ data: Data) -> Data {
    Data(data.prefix(8) + data.suffix(6))
}

private final class Capture: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private let device: UUID
    private let seconds: TimeInterval
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var characteristic: CBCharacteristic?
    private var timeout: DispatchWorkItem?
    private var poll: DispatchWorkItem?
    private var duration: DispatchWorkItem?
    private var signals: [DispatchSourceSignal] = []
    private var connected = false
    private var started = false
    private var stopping = false
    private var closing = false
    private var closeAcknowledged = false
    private var requestPending = false
    private var mtu = 0
    private var opened = false
    private var exitCode: Int32 = 0
    private var lastStatus: Data?

    init(device: UUID, seconds: TimeInterval) {
        self.device = device
        self.seconds = seconds
        super.init()
    }

    func start() {
        for number in [SIGINT, SIGTERM] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in self?.stop("signal") }
            source.resume()
            signals.append(source)
        }
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
        armTimeout(15, "bluetooth_initialization_timeout")
    }

    private func armTimeout(_ seconds: TimeInterval = 4, _ reason: String = "att_timeout") {
        timeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.exitCode = 1
            self.stop(reason)
        }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func reportError(_ error: Error?) -> [String: Any] {
        guard let error = error as NSError? else { return [:] }
        // Error userInfo may include identifiers. Keep only domain and code.
        return ["error_domain": error.domain, "error_code": error.code]
    }

    private func fail(_ reason: String, _ error: Error? = nil) {
        emit(["event": "error", "reason": reason].merging(reportError(error)) { _, new in new })
        exitCode = 1
        stop(reason)
    }

    private func finish() -> Never {
        timeout?.cancel()
        poll?.cancel()
        duration?.cancel()
        emit(["event": "capture_finished", "exit_code": Int(exitCode)])
        exit(exitCode)
    }

    private func stop(_ reason: String) {
        guard !stopping else { return }
        stopping = true
        poll?.cancel()
        duration?.cancel()
        timeout?.cancel()
        emit(["event": "capture_stopping", "reason": reason])
        // Allow an in-flight read/write to finish before sending CLOSE.
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if !self.closeAcknowledged { self.emitCloseUnconfirmed() }
            if let peripheral = self.peripheral { self.central.cancelPeripheralConnection(peripheral) }
            self.finish()
        }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
        if !requestPending { close() }
    }

    private func emitCloseUnconfirmed() {
        exitCode = 1
        emit(["event": "close_unconfirmed", "reason": "device_session_expires_without_reads"])
    }

    private func close() {
        // Another process can share this Mac's ATT connection. Never cancel
        // an existing session if our own OPEN failed or was never sent.
        guard opened, connected, let peripheral, let characteristic else {
            if let peripheral { central.cancelPeripheralConnection(peripheral) }
            finish()
        }
        guard !closing else { return }
        closing = true
        requestPending = true
        peripheral.writeValue(Data([0]), for: characteristic, type: .withResponse)
    }

    private func read(after delay: TimeInterval = 0) {
        guard !stopping else { close(); return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.stopping, let peripheral = self.peripheral,
                  let characteristic = self.characteristic else { return }
            self.requestPending = true
            self.armTimeout()
            peripheral.readValue(for: characteristic)
        }
        poll = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            guard !started && !stopping else { return }
            started = true
            let matches = central.retrievePeripherals(withIdentifiers: [device])
            guard let peripheral = matches.first else { fail("device_uuid_unknown_to_this_mac"); return }
            self.peripheral = peripheral
            peripheral.delegate = self
            armTimeout(15, "connection_timeout")
            central.connect(peripheral, options: nil)
        case .unknown: break
        case .unauthorized: fail("bluetooth_permission_denied")
        case .unsupported: fail("bluetooth_unsupported")
        case .poweredOff: fail("bluetooth_powered_off")
        case .resetting: fail("bluetooth_resetting")
        @unknown default: fail("bluetooth_unknown_state")
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connected = true
        guard !stopping else { close(); return }
        emit(["event": "connected"])
        armTimeout(10, "service_discovery_timeout")
        peripheral.discoverServices([traceService])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        connected = false
        fail("connection_failed", error)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        connected = false
        if !stopping {
            exitCode = 1
            emit(["event": "disconnected"].merging(reportError(error)) { _, new in new })
        } else if characteristic != nil && !closeAcknowledged {
            emitCloseUnconfirmed()
        }
        finish()
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard !stopping else { requestPending = false; close(); return }
        guard error == nil else { fail("service_discovery_failed", error); return }
        guard let service = peripheral.services?.first(where: { $0.uuid == traceService }) else {
            fail("trace_service_missing"); return
        }
        armTimeout(10, "characteristic_discovery_timeout")
        peripheral.discoverCharacteristics([traceCharacteristic], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        guard !stopping else { requestPending = false; close(); return }
        guard error == nil else { fail("characteristic_discovery_failed", error); return }
        guard let characteristic = service.characteristics?.first(where: { $0.uuid == traceCharacteristic }),
              characteristic.properties.contains(.read), characteristic.properties.contains(.write) else {
            fail("trace_characteristic_missing_or_properties_invalid"); return
        }
        self.characteristic = characteristic
        // Never probe 2141 before OPEN: that could dequeue another reader's event
        // on the same Mac. Firmware checks its version's MTU at OPEN. Also verify
        // the version once we have a response, keeping v1 usable at MTU 34–36.
        mtu = peripheral.maximumWriteValueLength(for: .withoutResponse) + 3
        guard mtu >= TraceLayout.v1.minimumMTU else {
            fail("att_mtu_below_34"); return
        }
        requestPending = true
        armTimeout()
        peripheral.writeValue(Data([1]), for: characteristic, type: .withResponse)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard characteristic.uuid == traceCharacteristic else { return }
        requestPending = false
        if closing {
            closeAcknowledged = error == nil
            if error != nil { exitCode = 1 }
            emit(["event": error == nil ? "close_acknowledged" : "close_failed"]
                .merging(reportError(error)) { _, new in new })
            central.cancelPeripheralConnection(peripheral)
            return
        }
        opened = error == nil
        guard !stopping else { close(); return }
        timeout?.cancel()
        guard opened else {
            if mtu < TraceLayout.v2.minimumMTU {
                message("当前 ATT MTU 为 \(mtu)，诊断 v2 至少需要 \(TraceLayout.v2.minimumMTU)。")
            }
            fail("open_write_failed", error)
            return
        }
        emit(["event": "open_acknowledged"])
        message("30 秒内，保持电池供电，短按设备按键两次以启用诊断。Ctrl-C 关闭并断开。")
        let work = DispatchWorkItem { [weak self] in self?.stop("duration_complete") }
        duration = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
        read()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard characteristic.uuid == traceCharacteristic else { return }
        requestPending = false
        // A read in flight at Ctrl-C may already have dequeued an event.
        // Emit it before CLOSE, without cancelling the shutdown deadline.
        defer { if stopping { close() } }
        if !stopping { timeout?.cancel() }
        guard error == nil, let data = characteristic.value else { fail("read_failed", error); return }
        do {
            let event = try decode(data, mtu: mtu)
            let kind = event["kind"] as! Int
            if kind <= 2 {
                let signature = statusSignature(data)
                if signature != lastStatus { emit(event); lastStatus = signature }
            } else {
                emit(event)
                lastStatus = nil
            }
            if kind == 0 {
                opened = false
                fail("device_session_closed")
                return
            }
            if !stopping { read(after: kind <= 2 ? 0.2 : 0) }
        } catch {
            emit(["event": "invalid_frame", "raw_hex": hex(data), "reason": String(describing: error)])
            fail("invalid_trace_frame")
        }
    }
}

private func offlineChecks() throws {
    var b = [UInt8](repeating: 0, count: 32)
    b[0] = 0x17; b[1] = 7; b[2] = 0x0e; b[3] = 2
    b[4] = 0x34; b[5] = 0x12; b[6] = 0xff; b[7] = 0xff
    b[8] = 0x78; b[9] = 0x56; b[10] = 0x34; b[11] = 0x12
    b[12] = 0x18; b[13] = 0x18; b[16] = 0x9c; b[17] = 0xff
    b[18] = 7
    b.replaceSubrange(19..<26, with: [0x15, 0x90, 0x0e, 0x40, 0x0d, 0x23, 0x5f])
    b[26] = 1; b[28] = 2; b[30] = 3
    let event = try decode(Data(b), mtu: 34)
    precondition(event["connection_handle"] as? String == "1234")
    precondition(event["result"] as? Int == -100)
    precondition(event["uptime_ms"] as? UInt64 == 0x12345678)
    precondition(event["sample_sequence"] as? UInt64 == 6168)
    precondition(event["payload_hex"] as? String == "15 90 0E 40 0D 23 5F")
    precondition(event["dropped"] as? Int == 3)
    let parsed = try parseHex("15 FF 7F 40 0D 23 5F")
    precondition(parsed == Data([0x15, 255, 127, 64, 13, 35, 95]))
    b[0] = 0x16; b[18] = 0x21
    let partial = try decode(Data(b))
    precondition(partial["read_offset"] as? Int == 2)
    var invalidLength = b
    invalidLength[18] = 8
    var invalidKind = b
    invalidKind[0] = 0x1f
    b[0] = 0x11; b[18] = 0
    let waiting = try decode(Data(b))
    precondition(waiting["kind"] as? Int == 1)
    var changedTime = b
    changedTime[8] &+= 1
    precondition(statusSignature(Data(b)) == statusSignature(Data(changedTime)))
    for value in ["15 FF 7F 40 0D 23 5F", "15 90 0E 40 0D 23 5F",
                  "14 FF 7F 20 5E", "15 87 0E 5A 0D 23 54"] {
        let payload = try parseHex(value)
        b[0] = 0x17; b[18] = UInt8(payload.count)
        b.replaceSubrange(19..<(19 + payload.count), with: payload)
        let decoded = try decode(Data(b))
        precondition(decoded["payload_hex"] as? String == value)
    }

    var v2 = Array(b.prefix(19))
    v2[0] = 0x27; v2[18] = 9
    v2 += [0x17, 0x7b, 0x0e, 0xb2, 0x0d, 0, 0, 0x23, 0x51, 0]
    v2 += [0x34, 0x12, 0x78, 0x56, 0xff, 0xff]
    let nine = try decode(Data(v2), mtu: 37)
    precondition(nine["version"] as? Int == 2)
    precondition(nine["payload_hex"] as? String == "17 7B 0E B2 0D 00 00 23 51")
    precondition(nine["blocked"] as? Int == 0x1234)
    precondition(nine["failed"] as? Int == 0x5678)
    precondition(nine["dropped"] as? Int == 65535)
    var changedCounter = v2
    changedCounter[34] = 0
    precondition(statusSignature(Data(v2)) != statusSignature(Data(changedCounter)))
    v2[18] = 10; v2[19] = 0x37; v2[28] = 0xff
    let ten = try decode(Data(v2))
    precondition(ten["payload_hex"] as? String == "37 7B 0E B2 0D 00 00 23 51 FF")
    precondition(ten["blocked"] as? Int == 0x1234)
    precondition(ten["result"] as? Int == -100)
    var fragment = v2
    fragment[0] = 0x26; fragment[18] = 0x81
    fragment[19] = 0x51
    let copied = try decode(Data(fragment))
    precondition(copied["read_offset"] as? Int == 8)
    precondition(copied["payload_hex"] as? String == "51")
    var oversized = v2
    oversized[18] = 11
    fragment[18] = 0x83
    var unknownVersion = v2
    unknownVersion[0] = 0x37
    for invalid in [Data(), Data([0x11]), Data(repeating: 0, count: 31),
                    Data(repeating: 0x27, count: 32), Data(invalidLength), Data(invalidKind),
                    Data(b + [0, 0, 0]), Data(v2.dropLast()), Data(oversized),
                    Data(fragment), Data(unknownVersion)] {
        precondition((try? decode(invalid)) == nil)
    }
    precondition((try? decode(Data(b), mtu: 33)) == nil)
    precondition((try? decode(Data(v2), mtu: 36)) == nil)
    emit(["event": "offline_self_test_passed"])
}

private let usage = """
用法
  ./rider-link-trace --device <Mac 外设 UUID> [--seconds 900] > trace.jsonl
  swift tools/rider_link_trace.swift --decode "<诊断帧 HEX>"
  ./rider-link-trace --decode-stdin < frames.hex > decoded.jsonl
  swift tools/rider_link_trace.swift --self-test
支持 2141 v1（32 字节）和 v2（35 字节）。批量解码每行一个完整帧，遇错停止。
离线 JSON 的 mac_time 是解码时间，原始采集时间请另行保留。
采集前按 DEBUG.md 编译并嵌入蓝牙用途说明。仅 --device 创建蓝牙会话。
工具不扫描，退出时请求关闭诊断。
JSONL 写 stdout，操作提示写 stderr。结果只反映设备侧诊断，不能证明 DURA 解析或保存成功。
"""

do {
    let args = Array(CommandLine.arguments.dropFirst())
    if args == ["--help"] || args.isEmpty {
        message(usage)
        exit(args.isEmpty ? 2 : 0)
    }
    if args == ["--self-test"] { try offlineChecks(); exit(0) }
    if args == ["--decode-stdin"] {
        var number = 0
        while let line = readLine() {
            number += 1
            do { emit(try decode(parseHex(line))) }
            catch { throw TraceError.invalid("第 \(number) 行，\(error)") }
        }
        exit(0)
    }
    if args.first == "--decode", args.count >= 2 {
        emit(try decode(parseHex(args.dropFirst().joined(separator: " "))))
        exit(0)
    }
    guard (args.count == 2 || args.count == 4), args[0] == "--device",
          let device = UUID(uuidString: args[1]) else { throw TraceError.invalid(usage) }
    var seconds: TimeInterval = 900
    if args.count == 4 {
        guard args[2] == "--seconds", let parsed = Double(args[3]), parsed > 0, parsed <= 1200 else {
            throw TraceError.invalid("--seconds 必须大于零且不超过 1200 秒")
        }
        seconds = parsed
    }
    guard Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil else {
        throw TraceError.invalid("采集模式需按 DEBUG.md 编译，链接时嵌入 NSBluetoothAlwaysUsageDescription")
    }
    let capture = Capture(device: device, seconds: seconds)
    capture.start()
    withExtendedLifetime(capture) { RunLoop.main.run() }
} catch {
    message(String(describing: error))
    exit(2)
}
