import CryptoKit
import Foundation
import JL_AdvParse

/// Only a package approved on the normal GATT can be resumed on a loader.
/// The loader has neither the model and partition checks nor a battery service.
struct RiderOtaRecovery: Codable {
  let original: UUID
  let address: String?
  let name: String
  let firmware: Data
  let digest: String

  init(original: UUID, address: String?, name: String, firmware: Data) {
    self.original = original
    self.address = address
    self.name = name
    self.firmware = firmware
    self.digest = Self.checksum(firmware)
  }

  private static func checksum(_ bytes: Data) -> String {
    SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
  }

  static func normalized(_ address: String?) -> String? {
    guard let value = address?.lowercased().filter({ $0.isHexDigit }),
          value.count == 12, value != "000000000000", value != "ffffffffffff" else { return nil }
    return value
  }

  func matches(_ identifier: UUID, manufacturer: Data?) -> Bool {
    // The new single-bank address is unrelated to the CoreBluetooth UUID.
    // A later scan response can contain the original address even when the
    // first advertisement has only service UUIDs.
    guard let address else { return identifier == original }
    guard Self.normalized(address) == address, let manufacturer, manufacturer.count >= 6 else { return false }
    return JLAdvParse.otaBleMacAddress(address, isEqualToCBAdvDataManufacturerData: manufacturer)
  }

  private static var path: URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("ocbt-pending-ota.plist")
  }

  func save() throws {
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    try encoder.encode(self).write(to: Self.path, options: [.atomic, .completeFileProtection])
  }

  static func load() -> RiderOtaRecovery? {
    guard let data = try? Data(contentsOf: path),
          let record = try? PropertyListDecoder().decode(Self.self, from: data),
          record.digest == checksum(record.firmware) else { return nil }
    return record
  }

  static func clear() {
    try? FileManager.default.removeItem(at: path)
  }
}
