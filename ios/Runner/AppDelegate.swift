import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    // Icône de l'app au choix (Réglages › Apparence › Icône).
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "fremote/update", binaryMessenger: controller.binaryMessenger)
      channel.setMethodCallHandler { call, result in
        switch call.method {
        case "setIcon":
          guard UIApplication.shared.supportsAlternateIcons else {
            result(FlutterError(code: "icon", message: "Icônes alternatives indisponibles", details: nil))
            return
          }
          let wanted = call.arguments as? String ?? "Original"
          let name: String? = wanted == "Original" ? nil : "Icone" + wanted
          UIApplication.shared.setAlternateIconName(name) { error in
            if let error = error {
              result(FlutterError(code: "icon", message: error.localizedDescription, details: nil))
            } else {
              result(true)
            }
          }
        case "currentIcon":
          result(UIApplication.shared.alternateIconName ?? "Original")
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
