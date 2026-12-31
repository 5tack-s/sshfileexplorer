import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SSHThumbnail")
    else { return }
    let channel = FlutterMethodChannel(name: "ssh/thumbnail", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      guard call.method == "frame", let args = call.arguments as? [String: Any],
            let address = args["url"] as? String, let url = URL(string: address),
            url.scheme == "http", url.host == "127.0.0.1" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let edge = CGFloat(min(512, max(1, args["edge"] as? Int ?? 160)))
      DispatchQueue.global(qos: .utility).async {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: edge, height: edge)
        let frame = try? generator.copyCGImage(at: .zero, actualTime: nil)
        let data = frame.flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.75) }
        DispatchQueue.main.async { result(data.map { FlutterStandardTypedData(bytes: $0) }) }
      }
    }
  }
}
