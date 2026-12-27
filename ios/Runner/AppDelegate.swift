import AVFoundation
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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "VideoExportPlugin") {
      let channel = FlutterMethodChannel(name: "com.example.piliplus/media_export", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        guard call.method == "muxDashToMp4" else { result(FlutterMethodNotImplemented); return }
        guard let args = call.arguments as? [String: Any], let path = args["videoPath"] as? String,
              let output = args["outputPath"] as? String else { result(false); return }
        let audio = args["audioPath"] as? String
        DispatchQueue.global(qos: .userInitiated).async {
          let composition = AVMutableComposition()
          func insert(_ file: String, _ type: AVMediaType) throws {
            let asset = AVURLAsset(url: URL(fileURLWithPath: file))
            guard let source = asset.tracks(withMediaType: type).first,
                  let track = composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw NSError(domain: "VideoExport", code: 1) }
            try track.insertTimeRange(source.timeRange, of: source, at: .zero)
            if type == .video { track.preferredTransform = source.preferredTransform }
          }
          do {
            try insert(path, .video)
            if let audio = audio { try insert(audio, .audio) }
            guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough),
                  exporter.supportedFileTypes.contains(.mp4) else { throw NSError(domain: "VideoExport", code: 2) }
            exporter.outputURL = URL(fileURLWithPath: output)
            exporter.outputFileType = .mp4
            exporter.exportAsynchronously {
              let success = exporter.status == .completed
              DispatchQueue.main.async { result(success) }
            }
          } catch {
            DispatchQueue.main.async { result(false) }
          }
        }
      }
    }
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
