import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let firmwareFiles = FirmwareFiles()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = registrar(forPlugin: "RiderOtaPlugin") {
      RiderOtaPlugin.register(with: registrar)
    }
    if let registrar = registrar(forPlugin: "RiderFirmwareFiles") {
      FlutterEventChannel(name: "com.icxl.rtemp/firmware", binaryMessenger: registrar.messenger())
        .setStreamHandler(firmwareFiles)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // This target uses UIApplicationDelegate (no scene manifest). UIKit also
  // delivers the first document here after didFinishLaunching on cold start.
  override func application(
    _ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    guard url.isFileURL, url.pathExtension.lowercased() == "ufw" else {
      return super.application(app, open: url, options: options)
    }
    firmwareFiles.open(url)
    return true
  }
}
