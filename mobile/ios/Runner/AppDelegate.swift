import Flutter

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let firmwareFiles = FirmwareFiles()

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    let registry = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: registry)
    if let registrar = registry.registrar(forPlugin: "RiderOtaPlugin") {
      RiderOtaPlugin.register(with: registrar)
    }
    if let registrar = registry.registrar(forPlugin: "RiderFirmwareFiles") {
      registrar.addSceneDelegate(firmwareFiles)
      FlutterEventChannel(name: "com.icxl.rtemp/firmware", binaryMessenger: registrar.messenger())
        .setStreamHandler(firmwareFiles)
    }
  }
}
