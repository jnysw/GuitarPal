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
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PracticeResume") else {
      return
    }
    let key = "melpal.practiceResume"
    let channel = FlutterMethodChannel(
      name: "com.guitarpal/app_settings", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "loadPracticeResume":
        result(UserDefaults.standard.string(forKey: key))
      case "savePracticeResume":
        guard let bookmark = call.arguments as? String,
          !bookmark.isEmpty, bookmark.utf16.count <= 4096
        else {
          result(FlutterError(code: "invalid_practice_resume", message: "练习进度无效", details: nil))
          return
        }
        UserDefaults.standard.set(bookmark, forKey: key)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
