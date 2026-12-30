import Flutter
import Foundation
import UIKit

/// The document may arrive before Dart subscribes to the event channel.
final class FirmwareFiles: NSObject, FlutterStreamHandler, FlutterSceneLifeCycleDelegate {
  private var sink: FlutterEventSink?
  private var pending: [String: Any]?
  private var generation = 0
  private let worker = DispatchQueue(label: "com.icxl.rtemp.files", qos: .userInitiated)

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    if let file = pending {
      pending = nil
      events(file)
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  // On cold launch UIKit delivers the document with the scene connection.
  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    openFirmware(in: connectionOptions?.urlContexts ?? [])
  }

  func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) -> Bool {
    openFirmware(in: contexts)
  }

  private func openFirmware(in contexts: Set<UIOpenURLContext>) -> Bool {
    guard let url = contexts.first(where: {
      $0.url.isFileURL && $0.url.pathExtension.lowercased() == "ufw"
    })?.url else { return false }
    open(url)
    return true
  }

  private func open(_ url: URL) {
    generation += 1
    let request = generation
    pending = nil
    let scoped = url.startAccessingSecurityScopedResource()
    worker.async { [weak self] in
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let result = Self.read(url)
      DispatchQueue.main.async { [weak self] in
        guard let self, request == self.generation else { return }
        if let sink = self.sink { sink(result) } else { self.pending = result }
      }
    }
  }

  private static func read(_ url: URL) -> [String: Any] {
    let failure = ["error": "无法读取文件，请将升级包存到手机后重新选择。"]
    var result: [String: Any] = failure
    var error: NSError?
    // File providers may materialize a cloud document during coordination.
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { local in
      do {
        guard try local.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { return }
        let input = try FileHandle(forReadingFrom: local)
        defer { try? input.close() }
        let limit = 2 * 1024 * 1024
        var bytes = Data()
        while let chunk = try input.read(upToCount: 16384), !chunk.isEmpty {
          guard bytes.count + chunk.count <= limit else {
            result = ["error": "升级包超过 2 MiB，请检查文件。"]
            return
          }
          bytes.append(chunk)
        }
        result = ["name": url.lastPathComponent, "bytes": FlutterStandardTypedData(bytes: bytes)]
      } catch { result = failure }
    }
    return error == nil ? result : failure
  }
}
