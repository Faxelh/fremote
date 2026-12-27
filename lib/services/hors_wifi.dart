// Commander la TV sans Wi‑Fi : infrarouge, télécommande Bluetooth, réveil réseau.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../protocol/keycodes.dart';

/// Une télécommande infrarouge : touche Android → code court (« NEC:4:8 »).
typedef Telecommande = Map<int, String>;

class HorsWifi extends ChangeNotifier {
  HorsWifi._();
  static final HorsWifi instance = HorsWifi._();

  static const _canal = MethodChannel('fremote/horswifi');

  late SharedPreferences _prefs;

  /// Ce que ce téléphone sait faire.
  bool aInfrarouge = false;
  bool aBluetooth = false;

  /// Peut se présenter comme la télécommande d'origine (Bluetooth basse énergie), iPhone compris.
  bool aBle = false;

  /// Réglages de la TV active.
  String _tv = '';
  String get tv => _tv;
  String? marque;
  Telecommande touches = {};

  /// Vrai quand la TV a réagi deux fois au code. Un code seulement supposé
  /// ne doit jamais empêcher les autres voies d'essayer.
  bool codeSur = false;
  String? bluetoothNom;
  String? bluetoothAdresse;
  String? mac;

  /// Vrai : la TV a ajouté Fremote comme télécommande. Faux : ancienne association.
  bool ble = false;

  /// La TV est à l'écoute en ce moment même.
  bool lie = false;

  /// Association comme télécommande : '' (rien), 'attente' (visible par la TV), 'pret', ou un échec.
  String associationBle = '';
  String nomVisible = '';

  /// Bluetooth : recherche en cours, TV trouvées (nom, adresse, sans doute une TV),
  /// adresse en cours d'association et raison du dernier échec.
  bool recherche = false;
  List<(String, String, bool)> trouves = [];
  String? enAssociation;
  String? echecBluetooth;

  bool get infrarougePret => aInfrarouge && touches.isNotEmpty;
  bool get bluetoothPret => (ble ? aBle : aBluetooth) && bluetoothAdresse != null;
  bool get pret => infrarougePret || bluetoothPret;

  /// Une voie directe répond sans attendre, comme une vraie télécommande.
  bool get immediat => (infrarougePret && codeSur && touches[TvKey.power] != null) || (bluetoothPret && ble && lie);

  /// Au moins une voie a fait ses preuves sur cette TV.
  bool get pretSur => (infrarougePret && codeSur) || bluetoothPret;

  Future<void> init(SharedPreferences prefs, String? tv) async {
    _prefs = prefs;
    _canal.setMethodCallHandler(_evenement);
    try {
      final e = await _canal.invokeMapMethod<String, dynamic>('etat');
      aInfrarouge = e?['infrarouge'] == true;
      aBluetooth = e?['bluetooth'] == true;
      aBle = e?['ble'] == true;
    } catch (_) {
      // Ordinateur : ni infrarouge, ni télécommande Bluetooth.
    }
    choisirTv(tv);
  }

  /// App à l'écran : la TV peut se reconnecter à sa télécommande, avant même le premier appui.
  Future<void> preparer() => _ble('blePreparer', bluetoothAdresse);
  Future<void> pause() => _ble('blePause');

  Future<void> _ble(String methode, [String? adresse]) async {
    if (!aBle || !ble || bluetoothAdresse == null) return;
    try {
      await _canal.invokeMethod<bool>(methode, adresse);
    } catch (_) {}
  }

  /// Chaque TV garde ses réglages ; sans TV enregistrée, ils sont communs.
  void choisirTv(String? tv) {
    _tv = tv ?? '';
    final json = _prefs.getString('horsWifi_$_tv') ?? _prefs.getString('horsWifi_');
    marque = null;
    touches = {};
    codeSur = false;
    bluetoothNom = null;
    bluetoothAdresse = null;
    ble = false;
    mac = null;
    if (json != null) {
      try {
        final d = Map<String, dynamic>.from(jsonDecode(json) as Map);
        marque = d['marque'] as String?;
        touches = lireTouches(d['touches'] as Map? ?? const {});
        codeSur = d['sur'] == true;
        bluetoothNom = d['btNom'] as String?;
        bluetoothAdresse = d['btAdresse'] as String?;
        ble = d['ble'] == true;
        mac = d['mac'] as String?;
      } catch (_) {
        // Réglage illisible : on repart de zéro plutôt que de bloquer l'app.
      }
    }
    notifyListeners();
    unawaited(preparer());
  }

  Future<void> _enregistrer() async {
    notifyListeners();
    await _prefs.setString(
      'horsWifi_$_tv',
      jsonEncode({
        'marque': marque,
        'touches': {for (final e in touches.entries) '${e.key}': e.value},
        'sur': codeSur,
        'btNom': bluetoothNom,
        'btAdresse': bluetoothAdresse,
        'ble': ble,
        'mac': mac,
      }),
    );
  }

  static Telecommande lireTouches(Map<dynamic, dynamic> m) => {
        for (final e in m.entries) int.parse('${e.key}'): '${e.value}',
      };

  // ---------- Base de codes ----------

  Map<String, List<Telecommande>>? _marques;
  List<Telecommande> _toutes = const [];

  /// Marques sans code publié : on y cherche parmi tous les codes connus.
  Set<String> aChercher = const {};

  /// Marques connues, par ordre alphabétique.
  Future<Map<String, List<Telecommande>>> marques() async {
    final deja = _marques;
    if (deja != null) return deja;
    final base = jsonDecode(await rootBundle.loadString('assets/ir/tv.json')) as Map;
    final lues = analyser(base);
    _toutes = lues.$2;
    aChercher = {for (final m in base['chercher'] as List? ?? const []) '$m'};
    final noms = [...lues.$1.keys, ...aChercher]
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return _marques = {for (final n in noms) n: lues.$1[n] ?? _toutes};
  }

  /// Toutes les télécommandes à essayer quand la marque n'est pas connue,
  /// de la plus répandue à la plus rare.
  Future<List<Telecommande>> toutes() async {
    await marques();
    return _toutes;
  }

  /// Toutes les télécommandes connues, la plus répandue d'abord, sans doublon.
  Future<List<Telecommande>> pourRecherche() async {
    final m = await marques();
    final vues = <String>{};
    return [
      for (final t in [..._toutes, ...m.values.expand((l) => l)])
        if (vues.add('${t[TvKey.power]} ${t[TvKey.volumeUp]}')) t,
    ];
  }

  @visibleForTesting
  static (Map<String, List<Telecommande>>, List<Telecommande>) analyser(Map<dynamic, dynamic> base) {
    final marques = <String, List<Telecommande>>{
      for (final e in (base['marques'] as Map).entries)
        '${e.key}': [for (final t in e.value as List) lireTouches(t as Map)],
    };
    // Pour un même code d'allumage, on garde la télécommande la plus complète.
    final completes = <String, Telecommande>{};
    for (final liste in marques.values) {
      for (final t in liste) {
        final code = t[TvKey.power]!;
        if (t.length > (completes[code]?.length ?? 0)) completes[code] = t;
      }
    }
    final toutes = [
      for (final code in base['marche'] as List)
        completes['$code'] ?? <int, String>{TvKey.power: '$code'},
    ];
    return (marques, toutes);
  }

  Future<void> choisirTelecommande(String? nom, Telecommande t) async {
    marque = nom;
    touches = t;
    codeSur = t.isNotEmpty;
    await _enregistrer();
  }

  // ---------- Envoi ----------

  Future<bool> infrarouge(String code) async {
    try {
      return await _canal.invokeMethod<bool>('infrarouge', code) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Touche Android → page et usage HID. Page 7 : clavier, page 12 : multimédia.
  static (int, int)? usage(int touche) {
    if (touche >= TvKey.num0 && touche <= TvKey.num0 + 9) {
      final n = touche - TvKey.num0;
      return (7, n == 0 ? 0x27 : 0x1D + n);
    }
    return switch (touche) {
      TvKey.right => (7, 0x4F),
      TvKey.left => (7, 0x50),
      TvKey.down => (7, 0x51),
      TvKey.up => (7, 0x52),
      TvKey.center || TvKey.enter => (7, 0x28),
      TvKey.del => (7, 0x2A),
      TvKey.power => (12, 0x30),
      TvKey.menu => (12, 0x40),
      TvKey.guide => (12, 0x8D),
      TvKey.channelUp => (12, 0x9C),
      TvKey.channelDown => (12, 0x9D),
      TvKey.fastForward => (12, 0xB3),
      TvKey.rewind => (12, 0xB4),
      TvKey.next => (12, 0xB5),
      TvKey.previous => (12, 0xB6),
      TvKey.stop => (12, 0xB7),
      TvKey.playPause => (12, 0xCD),
      TvKey.mute => (12, 0xE2),
      TvKey.volumeUp => (12, 0xE9),
      TvKey.volumeDown => (12, 0xEA),
      TvKey.search => (12, 0x221),
      TvKey.home => (12, 0x223),
      TvKey.back => (12, 0x224),
      _ => null,
    };
  }

  /// Envoie une touche sans Wi‑Fi. Faux si aucune voie ne la connaît.
  Future<bool> envoyer(int touche, {int direction = KeyDirection.short}) async {
    if (!pret) return false;
    // Un appui long compte pour un appui ; sa fin n'a rien à envoyer.
    if (direction == KeyDirection.endLong) return true;
    final code = aInfrarouge ? touches[touche] : null;
    // L'infrarouge n'a pas de retour : il ne passe devant que s'il a fait ses preuves.
    if (codeSur && code != null && await infrarouge(code)) return true;
    if (await parBluetooth(touche)) return true;
    return code != null && await infrarouge(code);
  }

  Future<bool> parBluetooth(int touche) async {
    final u = usage(touche);
    final adresse = bluetoothAdresse;
    if (!bluetoothPret || adresse == null || u == null) return false;
    return _usage(u.$1, u.$2);
  }

  Future<bool> _usage(int page, int usage) async {
    try {
      return await _canal.invokeMethod<bool>(ble ? 'bleTouche' : 'bluetooth',
              {'adresse': bluetoothAdresse, 'page': page, 'usage': usage}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Deux ordres sans ambiguïté, quel que soit l'état de la TV : « réveil » et « veille ».
  Future<bool> allumer() async => bluetoothPret && ble && await _usage(1, 0x83);
  Future<bool> eteindre() async => bluetoothPret && ble && await _usage(1, 0x82);

  /// Rend le téléphone visible pour la TV. Réponse : recherche, eteint, refuse, absent ou erreur.
  Future<void> associerBle() async {
    associationBle = 'attente';
    notifyListeners();
    String etat;
    try {
      etat = await _canal.invokeMethod<String>('bleAssocier') ?? 'erreur';
    } catch (_) {
      etat = 'erreur';
    }
    if (etat != 'recherche') associationBle = etat;
    notifyListeners();
  }

  Future<void> arreterBle() async {
    associationBle = '';
    if (bluetoothPret && ble) return;
    try {
      await _canal.invokeMethod<bool>('blePause');
    } catch (_) {}
  }

  // ---------- Bluetooth ----------

  Future<dynamic> _evenement(MethodCall call) async {
    final d = Map<String, dynamic>.from(call.arguments as Map);
    if (call.method == 'ble') {
      await _evenementBle('${d['etat']}', '${d['detail']}', '${d['adresse']}');
      return null;
    }
    if (call.method != 'bluetooth') return null;
    final nom = '${d['nom']}';
    final adresse = '${d['adresse']}';
    switch (d['etat']) {
      case 'tv' || 'autre':
        final tele = d['etat'] == 'tv';
        trouves = [
          for (final t in trouves)
            if (t.$2 != adresse) t,
          (nom, adresse, tele),
        ]..sort((a, b) => a.$3 == b.$3 ? a.$1.toLowerCase().compareTo(b.$1.toLowerCase()) : (a.$3 ? -1 : 1));
      case 'finRecherche':
        recherche = false;
      case 'connecte' when enAssociation == adresse:
        enAssociation = null;
        echecBluetooth = null;
        await _retenir(nom, adresse);
      case 'echec' when enAssociation == adresse:
        enAssociation = null;
        echecBluetooth = nom;
    }
    notifyListeners();
    return null;
  }

  Future<void> _evenementBle(String etat, String detail, String adresse) async {
    switch (etat) {
      case 'annonce':
        nomVisible = detail;
      case 'connecte':
        lie = true;
        if (associationBle == 'attente') {
          associationBle = 'pret';
          ble = true;
          bluetoothNom = detail.isEmpty ? 'TV' : detail;
          bluetoothAdresse = adresse;
          await _enregistrer();
        }
      case 'deconnecte':
        lie = false;
      case 'echec':
        if (associationBle == 'attente') associationBle = detail;
    }
    notifyListeners();
  }

  Future<void> _retenir(String nom, String adresse) async {
    ble = false;
    bluetoothNom = nom;
    bluetoothAdresse = adresse;
    await _enregistrer();
  }

  /// Cherche les TV autour. Réponse : recherche, eteint, refuse, absent ou erreur.
  Future<String> chercher() async {
    trouves = [];
    echecBluetooth = null;
    enAssociation = null;
    recherche = true;
    notifyListeners();
    String etat;
    try {
      etat = await _canal.invokeMethod<String>('associer') ?? 'erreur';
    } catch (_) {
      etat = 'erreur';
    }
    if (etat != 'recherche') recherche = false;
    notifyListeners();
    return etat;
  }

  Future<void> arreterRecherche() async {
    recherche = false;
    try {
      await _canal.invokeMethod<bool>('arreterRecherche');
    } catch (_) {}
  }

  /// Associe la TV choisie ; la suite arrive par [_evenement].
  Future<void> jumeler(String adresse) async {
    recherche = false;
    echecBluetooth = null;
    enAssociation = adresse;
    notifyListeners();
    var parti = false;
    try {
      parti = await _canal.invokeMethod<bool>('jumeler', adresse) ?? false;
    } catch (_) {}
    if (!parti) {
      enAssociation = null;
      echecBluetooth = 'service';
      notifyListeners();
    }
  }

  Future<void> oublierBluetooth() async {
    await _ble('bleOublier');
    ble = false;
    lie = false;
    associationBle = '';
    bluetoothNom = null;
    bluetoothAdresse = null;
    await _enregistrer();
  }

  // ---------- Réveil par le réseau ----------

  /// « aa-bb-cc… » ou « AABBCC… » → « AA:BB:CC:… », ou null si ce n'est pas une adresse MAC.
  static String? normaliserMac(String s) {
    final h = s.replaceAll(RegExp(r'[\s:.\-]'), '').toUpperCase();
    if (!RegExp(r'^[0-9A-F]{12}$').hasMatch(h)) return null;
    return [for (var i = 0; i < 12; i += 2) h.substring(i, i + 2)].join(':');
  }

  static Uint8List paquetReveil(String mac) {
    final octets = [for (final o in mac.split(':')) int.parse(o, radix: 16)];
    return Uint8List.fromList([
      for (var i = 0; i < 6; i++) 0xFF,
      for (var i = 0; i < 16; i++) ...octets,
    ]);
  }

  Future<void> choisirMac(String? m) async {
    mac = m;
    await _enregistrer();
  }

  /// Réveille une TV en veille restée sur le réseau (câble ou Wi‑Fi).
  Future<bool> reveiller(String? hote) async {
    final m = mac;
    if (m == null) return false;
    final paquet = paquetReveil(m);
    final cibles = <String>{'255.255.255.255'};
    if (hote != null && InternetAddress.tryParse(hote)?.type == InternetAddressType.IPv4) {
      cibles
        ..add(hote)
        ..add('${hote.substring(0, hote.lastIndexOf('.'))}.255');
    }
    var parti = false;
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      s.broadcastEnabled = true;
      // Une puce Wi‑Fi en veille n'écoute que par moments : on insiste deux secondes.
      for (var i = 0; i < 10; i++) {
        for (final c in cibles) {
          for (final port in const [9, 7]) {
            try {
              // L'iPhone refuse la diffusion générale ; l'adresse directe passe.
              if (s.send(paquet, InternetAddress(c), port) > 0) parti = true;
            } catch (_) {}
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      s.close();
    } catch (_) {}
    return parti;
  }
}
