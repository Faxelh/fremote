import AVFoundation
import Flutter
import MediaPlayer
import UIKit

/// Boutons de volume de l'iPhone → volume de la TV.
/// iOS ne donne pas les touches aux apps : on surveille le volume de sortie,
/// on envoie la commande à la TV, puis on remet le volume du téléphone au
/// milieu pour pouvoir détecter l'appui suivant. Le bandeau volume d'iOS est
/// masqué par la vue MPVolumeView cachée.
final class VolumeKeys: NSObject {
  private var volumeView: MPVolumeView?
  private var observation: NSKeyValueObservation?
  private let session = AVAudioSession.sharedInstance()

  /// Dernier volume réellement constaté : le sens de l'appui s'en déduit.
  /// On ne suppose jamais que le recentrage a fonctionné — sur certaines
  /// versions d'iOS il est ignoré — donc on relit toujours la vraie valeur.
  private var last: Float = 0.5
  private var suppressUntil = Date.distantPast
  private var savedVolume: Float?

  var onKey: ((String) -> Void)?
  private(set) var active = false

  func start(in window: UIWindow?) {
    guard !active, let window = window else { return }
    do {
      try session.setCategory(.ambient, options: [.mixWithOthers])
      try session.setActive(true)
    } catch {
      return
    }

    let view = MPVolumeView(frame: CGRect(x: -4000, y: -4000, width: 1, height: 1))
    view.alpha = 0.01
    view.isUserInteractionEnabled = false
    window.addSubview(view)
    volumeView = view

    savedVolume = session.outputVolume
    last = session.outputVolume
    active = true

    observation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
      guard let self = self, let value = change.newValue else { return }
      if Date() < self.suppressUntil { return }
      let delta = value - self.last
      if abs(delta) < 0.005 { return }
      self.last = value
      self.onKey?(delta > 0 ? "up" : "down")
      // Près des extrêmes il n'y a plus de marge pour détecter l'appui
      // suivant : on revient au milieu, puis on relit la vraie valeur.
      if value > 0.92 || value < 0.08 {
        self.recentre(to: 0.5)
      }
    }

    // Marge de manœuvre dès le départ, dans les deux sens.
    if savedVolume! > 0.9 || savedVolume! < 0.1 { recentre(to: 0.5) }
  }

  func stop() {
    guard active else { return }
    active = false
    observation?.invalidate()
    observation = nil
    if let saved = savedVolume { recentre(to: saved) }
    let view = volumeView
    volumeView = nil
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
      view?.removeFromSuperview()
      try? self.session.setActive(false, options: [.notifyOthersOnDeactivation])
    }
  }

  /// Change le volume du téléphone sans faire apparaître le bandeau d'iOS,
  /// puis resynchronise la référence sur ce qui s'est vraiment passé.
  private func recentre(to value: Float) {
    suppressUntil = Date().addingTimeInterval(0.8)
    guard let slider = volumeView?.subviews.compactMap({ $0 as? UISlider }).first else {
      suppressUntil = Date.distantPast
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      slider.value = value
      slider.sendActions(for: .valueChanged)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
      self.last = self.session.outputVolume
    }
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let volumeKeys = VolumeKeys()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let messenger = controller.binaryMessenger

      // Icône de l'app au choix (Réglages › Apparence › Icône).
      let update = FlutterMethodChannel(name: "fremote/update", binaryMessenger: messenger)
      update.setMethodCallHandler { call, result in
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

      // Boutons de volume de l'iPhone → TV.
      let system = FlutterMethodChannel(name: "fremote/system", binaryMessenger: messenger)
      volumeKeys.onKey = { [weak system] direction in
        system?.invokeMethod("volumeKey", arguments: direction)
      }
      system.setMethodCallHandler { [weak self] call, result in
        guard let self = self else { return }
        switch call.method {
        case "setVolumeKeys":
          let on = call.arguments as? Bool ?? false
          if on {
            self.volumeKeys.start(in: self.window)
          } else {
            self.volumeKeys.stop()
          }
          result(self.volumeKeys.active)
        case "volumeKeysEnabled":
          result(self.volumeKeys.active)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationWillResignActive(_ application: UIApplication) {
    volumeKeys.stop()
    super.applicationWillResignActive(application)
  }
}
