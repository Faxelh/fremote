// Les petites aides du quotidien : couper la pub, éteindre plus tard, zapper tout seul, plafonner le volume.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../protocol/autres_tv.dart';
import '../protocol/keycodes.dart';
import 'adb_service.dart';
import 'app_state.dart';
import 'i18n.dart';

class Confort extends ChangeNotifier {
  Confort._();
  static final Confort instance = Confort._();

  AppState get _app => AppState.instance;
  Timer? _rythme;
  String? message;

  Future<void> charger() async {
    final p = await SharedPreferences.getInstance();
    plafond = p.getInt('plafondVolume') ?? 0;
    plafondNuit = p.getBool('plafondNuit') ?? false;
    _app.garderLiaison = plafond > 0;
    facile = p.getBool('modeFacile') ?? false;
    _app.addListener(_surveillerVolume);
    notifyListeners();
  }

  bool get actif => finPub != null || finVeille != null || zappe;

  /// Un seul battement par seconde, et seulement quand une aide est en marche.
  void _reveiller() {
    message = null;
    _rythme ??= Timer.periodic(const Duration(seconds: 1), (_) => _battre());
    notifyListeners();
  }

  void _battre() {
    final t = DateTime.now();
    if (finPub != null && !t.isBefore(finPub!)) unawaited(remettreSon());
    if (finVeille != null) _veiller(t);
    if (zappe && !t.isBefore(_prochainZap)) {
      _prochainZap = t.add(const Duration(seconds: secondesZap));
      unawaited(_app.sendKey(TvKey.channelUp));
    }
    if (!actif) {
      _rythme?.cancel();
      _rythme = null;
    }
    notifyListeners();
  }

  // ---------- Couper la pub ----------

  DateTime? finPub;

  /// Le son se coupe puis revient tout seul ; un nouvel appui ajoute du temps.
  Future<void> couperPub(int secondes) async {
    final duree = Duration(seconds: secondes);
    if (finPub != null) {
      finPub = finPub!.add(duree);
      notifyListeners();
      return;
    }
    finPub = DateTime.now().add(duree);
    _reveiller();
    if (!_sonCoupe) await _app.sendKey(TvKey.mute);
  }

  /// Vrai seulement si la TV le dit : certaines ne donnent pas l'état du son.
  bool get _sonCoupe {
    final c = _app.connection;
    return c != null && c.volumeMax > 0 && c.muted;
  }

  Future<void> remettreSon() async {
    if (finPub == null) return;
    finPub = null;
    notifyListeners();
    final c = _app.connection;
    // Déjà remis à la main : une touche de plus le couperait.
    if (c != null && c.volumeMax > 0 && !c.muted) return;
    await _app.sendKey(TvKey.mute);
  }

  // ---------- Éteindre plus tard ----------

  DateTime? finVeille;
  int? _surTv;
  int _baisse = 0;

  /// La TV compte elle-même : Fremote peut être fermé.
  bool get veilleSurTv => _surTv != null;

  Future<void> eteindreDans(int minutes) async {
    await annulerVeille();
    finVeille = DateTime.now().add(Duration(minutes: minutes));
    _baisse = 0;
    _reveiller();
    if (_app.active?.marque == MarqueTv.google && AdbService.instance.connected) {
      try {
        final r = await AdbService.instance.commande(
            "nohup sh -c 'sleep ${minutes * 60}; input keyevent 223' >/dev/null 2>&1 & echo \$!");
        _surTv = int.tryParse(r.trim().split('\n').last.trim());
      } catch (_) {}
      notifyListeners();
    }
  }

  Future<void> annulerVeille() async {
    final pid = _surTv;
    _surTv = null;
    finVeille = null;
    notifyListeners();
    if (pid == null) return;
    try {
      await AdbService.instance.commande('kill $pid');
    } catch (_) {
      message = tr('La TV n\'a pas reçu l\'annulation : elle s\'éteindra peut-être.');
      notifyListeners();
    }
  }

  void _veiller(DateTime t) {
    final reste = finVeille!.difference(t).inSeconds;
    if (reste > 0) {
      // La dernière minute, le son descend doucement.
      if (_surTv == null && reste <= 60 && _baisse < 6 && reste <= 60 - _baisse * 10) {
        _baisse++;
        unawaited(_app.sendKey(TvKey.volumeDown));
      }
      return;
    }
    final surTv = _surTv != null;
    finVeille = null;
    _surTv = null;
    if (surTv) return;
    // Le téléphone dormait à l'heure dite : éteindre maintenant surprendrait.
    if (reste < -120) {
      message = tr('La TV n\'a pas été éteinte : Fremote était fermé à ce moment-là.');
      return;
    }
    unawaited(_eteindre());
  }

  Future<void> _eteindre() async {
    if (!_app.connected && !await _app.connect()) return;
    final c = _app.connection;
    if (c == null) return;
    // La touche Marche rallumerait une TV déjà éteinte.
    final allumee = c is AutreTv ? await c.estAllumee() : c.isOn != false;
    if (allumee) await _app.sendKey(TvKey.power);
  }

  // ---------- Zapper tout seul ----------

  static const secondesZap = 8;
  bool zappe = false;
  DateTime _prochainZap = DateTime.now();

  void zapper() {
    zappe = true;
    _prochainZap = DateTime.now();
    _reveiller();
  }

  void rester() {
    zappe = false;
    notifyListeners();
  }

  // ---------- Volume maximum ----------

  /// En pourcentage du volume de la TV ; 0 = pas de limite.
  int plafond = 0;
  bool plafondNuit = false;
  DateTime _dernierBaisse = DateTime(2000);

  static bool nuit(DateTime t) => t.hour >= 21 || t.hour < 7;

  /// Volume le plus haut permis, ou null s'il n'y a pas de limite en ce moment.
  static int? limite({required int plafond, required bool seulementNuit, required int max, required DateTime t}) =>
      plafond <= 0 || max <= 0 || (seulementNuit && !nuit(t)) ? null : (max * plafond / 100).round();

  Future<void> reglerPlafond(int valeur, {bool? seulementNuit}) async {
    plafond = valeur;
    plafondNuit = seulementNuit ?? plafondNuit;
    _app.garderLiaison = plafond > 0;
    notifyListeners();
    _surveillerVolume();
    final p = await SharedPreferences.getInstance();
    await p.setInt('plafondVolume', plafond);
    await p.setBool('plafondNuit', plafondNuit);
  }

  /// La TV annonce son volume à chaque changement : trop fort, il redescend cran par cran.
  void _surveillerVolume() {
    final c = _app.connection;
    if (c == null || plafond == 0) return;
    final t = DateTime.now();
    final max = limite(plafond: plafond, seulementNuit: plafondNuit, max: c.volumeMax, t: t);
    if (max == null || c.volume <= max || t.difference(_dernierBaisse).inMilliseconds < 150) return;
    _dernierBaisse = t;
    c.sendKey(TvKey.volumeDown);
    Timer(const Duration(milliseconds: 400), _surveillerVolume);
  }

  // ---------- Mode facile ----------

  bool facile = false;

  Future<void> choisirFacile(bool v) async {
    facile = v;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool('modeFacile', v);
  }
}
