import AVFoundation
import CoreBluetooth
import Flutter
import MediaPlayer
import UIKit
import UserNotifications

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

/// L'iPhone se présente comme la télécommande d'une Google TV : un accessoire Bluetooth basse
/// énergie avec des touches. C'est la TV qui l'ajoute dans « Télécommandes et accessoires ».
/// Apple ne prévoit pas cet usage et refuse le nom court du service des touches (1812) ; son nom
/// complet, lui, est accepté. Une version future d'iOS peut changer cela : l'échec est alors dit.
final class TelecommandeBle: NSObject, CBPeripheralManagerDelegate {
  private static func nom(_ court: String) -> CBUUID {
    CBUUID(string: "0000\(court)-0000-1000-8000-00805F9B34FB")
  }

  private static let touches = nom("1812")
  private static let rapport = nom("2A4D")
  private static let protocole = nom("2A4E")

  /// Touches multimédia (1), clavier (2), puis éteindre / veille / réveil (3).
  private static let descripteur: [UInt8] = [
    0x05, 0x0C, 0x09, 0x01, 0xA1, 0x01, 0x85, 0x01,
    0x15, 0x00, 0x26, 0xFF, 0x03, 0x19, 0x00, 0x2A, 0xFF, 0x03,
    0x75, 0x10, 0x95, 0x01, 0x81, 0x00, 0xC0,
    0x05, 0x01, 0x09, 0x06, 0xA1, 0x01, 0x85, 0x02, 0x05, 0x07,
    0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x08, 0x81, 0x02,
    0x95, 0x01, 0x75, 0x08, 0x81, 0x01,
    0x95, 0x06, 0x75, 0x08, 0x15, 0x00, 0x25, 0x65, 0x19, 0x00, 0x29, 0x65, 0x81, 0x00, 0xC0,
    0x05, 0x01, 0x09, 0x80, 0xA1, 0x01, 0x85, 0x03, 0x15, 0x00, 0x25, 0x01,
    0x19, 0x81, 0x29, 0x83, 0x75, 0x01, 0x95, 0x03, 0x81, 0x02,
    0x95, 0x05, 0x81, 0x01, 0xC0,
  ]
  private static let tailles = [1: 2, 2: 8, 3: 1]

  private struct Appui {
    let id = UUID()
    let page: Int
    let usage: Int
    let fin: (Bool) -> Void
  }

  /// (état, détail, adresse)
  var prevenir: ((String, String, String) -> Void)?

  private var gerant: CBPeripheralManager?
  private var aAjouter: [CBMutableService] = []
  private var pret = false
  private var voulu = false
  private var association = false
  private var debut: ((String) -> Void)?
  private var rapports: [Int: CBMutableCharacteristic] = [:]
  private var niveau: CBMutableCharacteristic?
  /// TV à l'écoute des touches, et les rapports qu'elle écoute.
  private var tv: [UUID: Set<Int>] = [:]
  private var attente: [Appui] = []
  private var envois: [(CBMutableCharacteristic, Data)] = []

  func associer(_ reponse: @escaping (String) -> Void) {
    debut?("annule")
    debut = reponse
    association = true
    ouvrir()
    // La TV est déjà liée : rien à refaire.
    if let id = tv.keys.first {
      association = false
      DispatchQueue.main.async { [weak self] in self?.prevenir?("connecte", "", id.uuidString) }
    }
  }

  func preparer() { ouvrir() }

  func pause() {
    association = false
    voulu = false
    gerant?.stopAdvertising()
  }

  func oublier() {
    pause()
    tv = [:]
    gerant?.removeAllServices()
    gerant?.delegate = nil
    gerant = nil
    pret = false
    rapports = [:]
  }

  private func ouvrir() {
    voulu = true
    guard let g = gerant else {
      gerant = CBPeripheralManager(delegate: self, queue: nil, options: [CBPeripheralManagerOptionShowPowerAlertKey: association])
      return
    }
    suivre(g)
  }

  func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
    if peripheral.state != .poweredOn {
      pret = false
      aAjouter = []
      if !tv.isEmpty {
        tv = [:]
        prevenir?("deconnecte", "", "")
      }
    }
    suivre(peripheral)
  }

  private func suivre(_ g: CBPeripheralManager) {
    switch g.state {
    case .poweredOn:
      repondreDebut("recherche")
      if pret { annoncer() } else if aAjouter.isEmpty { installer(g) }
    case .poweredOff: repondreDebut("eteint")
    case .unauthorized: repondreDebut("refuse")
    case .unsupported: repondreDebut("absent")
    default: break
    }
  }

  private func repondreDebut(_ etat: String) {
    let r = debut
    debut = nil
    r?(etat)
  }

  // MARK: Services

  private func lecture(_ court: String, _ valeur: [UInt8]) -> CBMutableCharacteristic {
    CBMutableCharacteristic(type: Self.nom(court), properties: .read, value: Data(valeur), permissions: .readEncryptionRequired)
  }

  private func abonnable(_ uuid: CBUUID) -> CBMutableCharacteristic {
    CBMutableCharacteristic(type: uuid, properties: [.read, .notifyEncryptionRequired], value: nil, permissions: .readEncryptionRequired)
  }

  private func installer(_ g: CBPeripheralManager) {
    g.removeAllServices()
    rapports = [:]

    let batterie = CBMutableService(type: Self.nom("180F"), primary: true)
    let n = abonnable(Self.nom("2A19"))
    niveau = n
    batterie.characteristics = [n]

    let fiche = CBMutableService(type: Self.nom("180A"), primary: true)
    fiche.characteristics = [
      lecture("2A29", Array("Faxel".utf8)),
      lecture("2A24", Array("Fremote".utf8)),
      lecture("2A50", [0x01, 0xE0, 0x00, 0x01, 0x00, 0x00, 0x01]),
    ]

    let hid = CBMutableService(type: Self.touches, primary: true)
    var liste = [
      // Version 1.11, sait réveiller la TV, reste joignable.
      lecture("2A4A", [0x11, 0x01, 0x00, 0x03]),
      lecture("2A4B", Self.descripteur),
      CBMutableCharacteristic(
        type: Self.nom("2A4C"), properties: .writeWithoutResponse, value: nil, permissions: .writeEncryptionRequired),
      CBMutableCharacteristic(
        type: Self.protocole, properties: [.read, .writeWithoutResponse], value: nil,
        permissions: [.readEncryptionRequired, .writeEncryptionRequired]),
    ]
    for id in 1...3 {
      let c = abonnable(Self.rapport)
      c.descriptors = [CBMutableDescriptor(type: Self.nom("2908"), value: NSData(data: Data([UInt8(id), 1])))]
      rapports[id] = c
      liste.append(c)
    }
    hid.characteristics = liste

    aAjouter = [batterie, fiche, hid]
    g.add(batterie)
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
    if error != nil && service.uuid == Self.touches {
      aAjouter = []
      association = false
      prevenir?("echec", "service", "")
      vider(false)
      return
    }
    // Batterie et fiche sont un plus : sans elles, les touches suffisent.
    if !aAjouter.isEmpty { aAjouter.removeFirst() }
    if let suite = aAjouter.first {
      peripheral.add(suite)
    } else {
      pret = true
      annoncer()
    }
  }

  private func annoncer() {
    guard let g = gerant, pret, voulu, tv.isEmpty, !g.isAdvertising else { return }
    g.startAdvertising([
      CBAdvertisementDataLocalNameKey: "Fremote",
      CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: "1812")],
    ])
  }

  func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
    if error != nil {
      association = false
      prevenir?("echec", "annonce", "")
    } else {
      prevenir?("annonce", UIDevice.current.name, "")
    }
  }

  // MARK: Demandes de la TV

  func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
    let c = request.characteristic
    let valeur: Data
    if let id = rapports.first(where: { $0.value === c })?.key {
      valeur = Data(count: Self.tailles[id] ?? 1)
    } else if c.uuid == Self.protocole {
      valeur = Data([1])
    } else {
      valeur = Data([100])
    }
    guard request.offset <= valeur.count else {
      peripheral.respond(to: request, withResult: .invalidOffset)
      return
    }
    request.value = valeur.subdata(in: request.offset..<valeur.count)
    peripheral.respond(to: request, withResult: .success)
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
    if let premiere = requests.first { peripheral.respond(to: premiere, withResult: .success) }
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
    guard let id = rapports.first(where: { $0.value === characteristic })?.key, let c = rapports[id] else { return }
    let nouvelle = tv[central.identifier] == nil
    tv[central.identifier, default: []].insert(id)
    // Certaines TV attendent un premier état des touches avant d'écouter.
    envoyer(c, Data(count: Self.tailles[id] ?? 1))
    guard nouvelle else { return }
    association = false
    peripheral.stopAdvertising()
    peripheral.setDesiredConnectionLatency(.low, for: central)
    prevenir?("connecte", "", central.identifier.uuidString)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.vider(true) }
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
    guard let id = rapports.first(where: { $0.value === characteristic })?.key else { return }
    tv[central.identifier]?.remove(id)
    guard tv[central.identifier]?.isEmpty == true else { return }
    tv[central.identifier] = nil
    envois = []
    prevenir?("deconnecte", "", central.identifier.uuidString)
    annoncer()
  }

  // MARK: Touches

  private func envoyer(_ c: CBMutableCharacteristic, _ donnees: Data) {
    envois.append((c, donnees))
    ecouler()
  }

  private func ecouler() {
    while let (c, donnees) = envois.first {
      // File d'iOS pleine : la suite part quand il rappelle.
      guard gerant?.updateValue(donnees, for: c, onSubscribedCentrals: nil) == true else { return }
      envois.removeFirst()
    }
  }

  func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) { ecouler() }

  private func presser(_ page: Int, _ usage: Int) -> Bool {
    let id = page == 7 ? 2 : page == 1 ? 3 : 1
    guard !tv.isEmpty, let c = rapports[id] else { return false }
    var appui: [UInt8]
    switch id {
    case 2: appui = [0, 0, UInt8(truncatingIfNeeded: usage), 0, 0, 0, 0, 0]
    case 3: appui = [UInt8(truncatingIfNeeded: 1 << max(0, usage - 0x81))]
    default: appui = [UInt8(usage & 0xFF), UInt8((usage >> 8) & 0xFF)]
    }
    envoyer(c, Data(appui))
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
      self?.envoyer(c, Data(count: appui.count))
    }
    return true
  }

  private func vider(_ joignable: Bool) {
    let liste = attente
    attente = []
    for a in liste {
      // La TV vient d'être jointe : « Marche » veut dire « réveille-toi », pas « change d'état ».
      let reveil = a.page == 12 && a.usage == 0x30
      a.fin(joignable && (reveil ? presser(1, 0x83) : presser(a.page, a.usage)))
    }
  }

  func touche(_ page: Int, _ usage: Int, _ fin: @escaping (Bool) -> Void) {
    if !tv.isEmpty {
      fin(presser(page, usage))
      return
    }
    if attente.count >= 3 { attente.removeFirst().fin(false) }
    let a = Appui(page: page, usage: usage, fin: fin)
    attente.append(a)
    ouvrir()
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
      guard let self = self, let i = self.attente.firstIndex(where: { $0.id == a.id }) else { return }
      self.attente.remove(at: i).fin(false)
    }
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let volumeKeys = VolumeKeys()
  private let telecommande = TelecommandeBle()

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

      // Télécommande Bluetooth : allumer et éteindre la TV sans Wi‑Fi.
      let horsWifi = FlutterMethodChannel(name: "fremote/horswifi", binaryMessenger: messenger)
      telecommande.prevenir = { [weak horsWifi] etat, detail, adresse in
        horsWifi?.invokeMethod("ble", arguments: ["etat": etat, "detail": detail, "adresse": adresse])
      }
      horsWifi.setMethodCallHandler { [weak self] call, result in
        guard let self = self else { return }
        switch call.method {
        case "etat": result(["infrarouge": false, "bluetooth": false, "ble": true])
        case "bleAssocier": self.telecommande.associer { result($0) }
        case "blePreparer":
          self.telecommande.preparer()
          result(true)
        case "blePause":
          self.telecommande.pause()
          result(true)
        case "bleOublier":
          self.telecommande.oublier()
          result(true)
        case "bleTouche":
          let d = call.arguments as? [String: Any]
          self.telecommande.touche(d?["page"] as? Int ?? 0, d?["usage"] as? Int ?? 0) { result($0) }
        default: result(FlutterMethodNotImplemented)
        }
      }

      // Rappels de programme.
      UNUserNotificationCenter.current().delegate = self
      let rappels = FlutterMethodChannel(name: "fremote/rappels", binaryMessenger: messenger)
      rappels.setMethodCallHandler { call, result in
        let centre = UNUserNotificationCenter.current()
        switch call.method {
        case "autoriser":
          centre.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            DispatchQueue.main.async { result(ok) }
          }
        case "programmer":
          let d = call.arguments as? [String: Any] ?? [:]
          let contenu = UNMutableNotificationContent()
          contenu.title = d["titre"] as? String ?? "Fremote"
          contenu.body = d["texte"] as? String ?? ""
          contenu.sound = .default
          let ms = (d["quand"] as? NSNumber)?.doubleValue ?? 0
          let date = Date(timeIntervalSince1970: ms / 1000)
          let jours = (d["jours"] as? NSNumber)?.intValue ?? 0
          let parts: Set<Calendar.Component>
          switch jours {
          case 1: parts = [.hour, .minute]
          case 7: parts = [.weekday, .hour, .minute]
          default: parts = [.year, .month, .day, .hour, .minute]
          }
          let moment = Calendar.current.dateComponents(parts, from: date)
          let declencheur = UNCalendarNotificationTrigger(dateMatching: moment, repeats: jours > 0)
          let id = "rappel-\((d["id"] as? NSNumber)?.intValue ?? 0)"
          centre.add(UNNotificationRequest(identifier: id, content: contenu, trigger: declencheur)) { erreur in
            DispatchQueue.main.async {
              if let erreur = erreur {
                result(FlutterError(code: "rappel", message: erreur.localizedDescription, details: nil))
              } else {
                result(nil)
              }
            }
          }
        case "annuler":
          let id = "rappel-\((call.arguments as? NSNumber)?.intValue ?? 0)"
          centre.removePendingNotificationRequests(withIdentifiers: [id])
          result(nil)
        default: result(FlutterMethodNotImplemented)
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

  /// Fremote ouvert : le rappel s'affiche quand même.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.alert, .sound])
  }

  override func applicationWillResignActive(_ application: UIApplication) {
    volumeKeys.stop()
    super.applicationWillResignActive(application)
  }
}
