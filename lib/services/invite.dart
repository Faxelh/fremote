// Télécommande d'invité : une petite page ouverte dans le navigateur d'un autre téléphone, sans rien installer.
// Elle vit sur le Wi‑Fi de la maison, derrière une adresse secrète qui change à chaque partage.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../protocol/keycodes.dart';
import 'app_state.dart';
import 'i18n.dart';
import 'media_server.dart';

class Invite extends ChangeNotifier {
  Invite._();
  static final Invite instance = Invite._();

  HttpServer? _serveur;
  Timer? _fin;
  String? adresse;

  /// Rien d'autre que ces touches ne peut être demandé.
  static const touches = {
    'marche': TvKey.power, 'haut': TvKey.up, 'bas': TvKey.down, 'gauche': TvKey.left, 'droite': TvKey.right, 'ok': TvKey.center, //
    'retour': TvKey.back, 'accueil': TvKey.home, 'plus': TvKey.volumeUp, 'moins': TvKey.volumeDown, 'muet': TvKey.mute,
    'suiv': TvKey.channelUp, 'prec': TvKey.channelDown, 'lecture': TvKey.playPause, //
  };

  Future<void> ouvrir() async {
    await fermer();
    final r = Random.secure();
    final secret = List.generate(10, (_) => r.nextInt(36).toRadixString(36)).join();
    final ip = await MediaServer.localIpFor(AppState.instance.active?.host ?? '');
    final s = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _serveur = s;
    s.listen((q) => _repondre(q, secret, AppState.instance.sendKey), onError: (Object _) {});
    adresse = 'http://$ip:${s.port}/$secret';
    _fin = Timer(const Duration(hours: 2), fermer);
    notifyListeners();
  }

  Future<void> fermer() async {
    _fin?.cancel();
    adresse = null;
    final s = _serveur;
    _serveur = null;
    await s?.close(force: true);
    notifyListeners();
  }

  static Future<void> _repondre(HttpRequest q, String secret, Future<void> Function(int) presser) async {
    final chemin = q.uri.pathSegments;
    final res = q.response;
    try {
      res.headers.set('Cache-Control', 'no-store');
      if (chemin.isEmpty || chemin.first != secret) {
        res.statusCode = HttpStatus.notFound;
      } else if (q.method == 'GET' && chemin.length == 1) {
        res.headers.contentType = ContentType.html;
        res.write(page());
      } else if (q.method == 'POST' && chemin.length == 2 && touches.containsKey(chemin[1])) {
        res.statusCode = HttpStatus.noContent;
        unawaited(presser(touches[chemin[1]]!));
      } else {
        res.statusCode = HttpStatus.notFound;
      }
      await res.close();
    } catch (_) {}
  }

  /// Pour les essais.
  static Future<void> repondre(HttpRequest q, String secret, Future<void> Function(int) presser) =>
      _repondre(q, secret, presser);

  static String page() {
    String b(String touche, String signe, String nom, [String classe = '']) =>
        '<button class="$classe" data-t="$touche" aria-label="${const HtmlEscape().convert(tr(nom))}">$signe</button>';
    return '''
<!doctype html><html lang="fr"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no">
<title>Fremote</title><style>
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
body{margin:0;min-height:100vh;background:#101217;color:#fff;font:600 18px system-ui,sans-serif;display:flex;justify-content:center;touch-action:manipulation}
main{width:min(100%,380px);padding:24px;display:grid;grid-template-columns:repeat(3,1fr);gap:14px;align-content:center}
button{height:76px;border:0;border-radius:22px;background:#23262e;color:#fff;font:inherit;font-size:26px}
button:active{background:#0a84ff}.r{background:#3a1518;color:#ff6b6b}.o{background:#0a84ff}h1{grid-column:1/4;margin:0;font-size:20px;text-align:center}
#e{grid-column:1/4;min-height:22px;font-size:14px;font-weight:400;text-align:center;color:#ffb4a9}</style>
<main><h1>Fremote</h1>
${b('marche', '&#9211;', 'Allumer / éteindre', 'r')}${b('accueil', '&#8962;', 'Accueil')}${b('retour', '&#8592;', 'Retour')}
${b('moins', '&#8722;', 'Volume baissé')}${b('haut', '&#9650;', 'Haut')}${b('plus', '+', 'Volume monté')}
${b('gauche', '&#9664;', 'Gauche')}${b('ok', 'OK', 'OK', 'o')}${b('droite', '&#9654;', 'Droite')}
${b('prec', 'CH&#8722;', 'Précédent')}${b('bas', '&#9660;', 'Bas')}${b('suiv', 'CH+', 'Suivant')}
${b('muet', '&#128263;', 'Muet')}${b('lecture', '&#9199;', 'Lecture')}<span></span>
<div id="e" role="status"></div></main>
<script>
const e=document.getElementById('e'),d=${jsonEncode(tr('Le partage est terminé.')).replaceAll('<', r'\u003c')};
document.querySelectorAll('button').forEach(b=>b.onclick=()=>fetch(location.pathname+'/'+b.dataset.t,{method:'POST'})
.then(r=>{e.textContent=r.ok?'':d}).catch(()=>{e.textContent=d}));
</script></html>''';
  }
}
