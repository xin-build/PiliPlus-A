import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    application.applicationSupportsShakeToEdit = false // Disable shake to undo
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PipPlugin") {
      PipPlugin.register(with: registrar)
    }
    if let linuxRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "LinuxContainerPlugin") {
      LinuxContainerPlugin.register(with: linuxRegistrar)
    }
    if let proxyRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "AgentProxyPlugin") {
      AgentProxyPlugin.register(with: proxyRegistrar)
    }
    if let fileRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "FileExternalPlugin") {
      FileExternalPlugin.register(with: fileRegistrar)
    }
  }
}
