// Assistant Fremote : le téléphone reconnaît la phrase (« ouvre Netflix »,
// « ouvre YouTube et va sur la chaîne de H5 », « monte le volume »…)
// puis envoie les bonnes commandes à la TV.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../protocol/autres_tv.dart';
import '../protocol/keycodes.dart';
import 'adb_service.dart';
import 'app_state.dart';
import 'i18n.dart';

class AssistantService extends ChangeNotifier {
  AssistantService._();
  static final AssistantService instance = AssistantService._();

  final SpeechToText _stt = SpeechToText();
  bool _ready = false;
  bool listening = false;
  String heard = '';
  String? result;
  String? error;

  Future<void> toggle() => listening ? stop() : start();

  Future<void> start() async {
    error = null;
    result = null;
    heard = '';
    if (!_ready) {
      try {
        _ready = await _stt.initialize(
          onError: (e) {
            error = tr('Je n\'ai pas compris, réessaie.');
            listening = false;
            notifyListeners();
          },
          onStatus: (s) {
            if ((s == 'done' || s == 'notListening') && listening) {
              listening = false;
              notifyListeners();
            }
          },
        );
      } catch (_) {
        _ready = false;
      }
    }
    if (!_ready) {
      error = tr('Reconnaissance vocale indisponible : autorise le micro et la reconnaissance vocale.');
      notifyListeners();
      return;
    }
    listening = true;
    notifyListeners();
    await _stt.listen(
      onResult: _onResult,
      listenOptions: SpeechListenOptions(
        partialResults: true,
        localeId: LocaleService.instance.speechLocale,
        listenFor: const Duration(seconds: 15),
        pauseFor: const Duration(seconds: 3),
        listenMode: ListenMode.confirmation,
      ),
    );
  }

  Future<void> stop() async {
    await _stt.stop();
    listening = false;
    notifyListeners();
  }

  void _onResult(SpeechRecognitionResult r) {
    heard = r.recognizedWords;
    notifyListeners();
    if (r.finalResult) {
      listening = false;
      notifyListeners();
      if (heard.trim().isNotEmpty) execute(heard);
    }
  }

  // ---------- Compréhension des phrases ----------

  static String _norm(String s) {
    const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœ’';
    const to = 'aaaaaaceeeeiiiinooooouuuuyyo\'';
    final b = StringBuffer();
    for (final ch in s.toLowerCase().split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static bool _has(String s, List<String> words) =>
      words.any((w) => RegExp('(^|\\s)$w(\\s|\$)').hasMatch(s));

  /// Ce qui suit l'un des mots-clés (sans les petits mots du début).
  static String? _after(String s, List<String> keys) {
    for (final k in keys) {
      final m = RegExp('(^|\\s)$k\\s+(.+)\$').firstMatch(s);
      if (m != null) {
        var q = m.group(2)!.trim();
        q = q.replaceFirst(
            RegExp(r"^(de la |de l'|du |des |de |la |le |les |l'|un |une |sur |the |a |an |for |of |nach |die |der |el |los |las )+"),
            '');
        q = q.replaceFirst(RegExp(r'\s+(sur|on|auf|en) (youtube|netflix)$'), '');
        if (q.isNotEmpty) return q;
      }
    }
    return null;
  }

  static const _openWords = ['ouvre', 'ouvrir', 'lance', 'lancer', 'demarre', 'mets', 'met', 'va sur',
    'open', 'launch', 'start', 'abre', 'abrir', 'pon', 'offne', 'starte', 'открой', 'запусти'];
  static const _searchWords = ['cherche', 'recherche', 'trouve', 'chaine de', 'chaine', 'va sur',
    'regarde', 'search for', 'search', 'find', 'watch', 'channel', 'busca', 'buscar', 'canal de', 'canal',
    'suche', 'kanal', 'найди', 'канал'];

  /// Commande écrite au clavier (ordinateur).
  Future<void> executer(String phrase) async {
    if (phrase.trim().isEmpty) return;
    error = null;
    heard = phrase.trim();
    notifyListeners();
    await execute(phrase);
  }

  Future<void> execute(String phrase) async {
    final app = AppState.instance;
    final s = _norm(phrase);
    String done;

    Future<void> keys(int k, [int times = 1]) async {
      for (var i = 0; i < times; i++) {
        await app.sendKey(k);
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    }

    if (s.contains('youtube')) {
      final q = _after(s.replaceFirst(RegExp(r'.*youtube'), '').trim(), _searchWords) ??
          _after(s, _searchWords.where((w) => w != 'va sur').toList());
      if (q != null && !q.contains('youtube')) {
        await app.launch('https://www.youtube.com/results?search_query=${Uri.encodeComponent(q)}');
        done = trf('YouTube : recherche « {q} »', {'q': q});
      } else {
        await app.launch('https://www.youtube.com');
        done = trf('Ouverture de {app}', {'app': 'YouTube'});
      }
    } else if (s.contains('netflix')) {
      final q = _after(s.replaceFirst(RegExp(r'.*netflix'), '').trim(), _searchWords);
      if (q != null) {
        await app.launch('https://www.netflix.com/search?q=${Uri.encodeComponent(q)}');
        done = trf('Netflix : recherche « {q} »', {'q': q});
      } else {
        await app.launch('https://www.netflix.com/title');
        done = trf('Ouverture de {app}', {'app': 'Netflix'});
      }
    } else if (s.contains('volume') || _has(s, ['plus fort', 'moins fort', 'louder', 'quieter'])) {
      final down = _has(s, ['baisse', 'baisser', 'moins', 'diminue', 'down', 'lower', 'quieter', 'bajar', 'baja', 'leiser', 'тише']);
      final n = RegExp(r'(\d+)').firstMatch(s)?.group(1);
      await keys(down ? TvKey.volumeDown : TvKey.volumeUp, n != null ? int.parse(n).clamp(1, 30) : 3);
      done = down ? tr('Volume baissé') : tr('Volume monté');
    } else if (_has(s, ['coupe le son', 'muet', 'silence', 'mute', 'silencio', 'stumm'])) {
      await keys(TvKey.mute);
      done = tr('Son coupé');
    } else if (_has(s, ['pause', 'stop', 'arrete', 'pausa'])) {
      await keys(TvKey.playPause);
      done = tr('Pause');
    } else if (_has(s, ['lecture', 'reprends', 'reprendre', 'play', 'continue', 'reproducir', 'weiter'])) {
      await keys(TvKey.playPause);
      done = tr('Lecture');
    } else if (_has(s, ['suivant', 'next', 'siguiente', 'weiter'])) {
      await keys(TvKey.next);
      done = tr('Suivant');
    } else if (_has(s, ['precedent', 'previous', 'anterior', 'zuruck'])) {
      await keys(TvKey.previous);
      done = tr('Précédent');
    } else if (_has(s, ['accueil', 'home', 'inicio', 'startseite'])) {
      await keys(TvKey.home);
      done = tr('Accueil');
    } else if (_has(s, ['retour', 'back', 'atras', 'zuruck'])) {
      await keys(TvKey.back);
      done = tr('Retour');
    } else if (_has(s, ['eteins', 'eteindre', 'allume', 'allumer', 'power', 'apaga', 'enciende', 'ausschalten', 'einschalten'])) {
      await keys(TvKey.power);
      done = tr('Allumer / éteindre');
    } else if (RegExp(r'(chaine|channel|canal|kanal) (numero )?(\d+)').hasMatch(s)) {
      final n = RegExp(r'(\d+)').firstMatch(s)!.group(1)!;
      for (final c in n.split('')) {
        await keys(TvKey.digit(int.parse(c)));
      }
      done = trf('Chaîne {n}', {'n': n});
    } else {
      final opened = _has(s, _openWords) ? await _openApp(s) : null;
      if (opened != null) {
        done = trf('Ouverture de {app}', {'app': opened});
      } else {
        // Sinon : recherche Google TV avec la phrase.
        final q = _after(s, _searchWords) ?? phrase.trim();
        // Samsung, LG, Fire TV… : le texte va dans la recherche déjà ouverte à l'écran.
        if (app.connection is! AutreTv) {
          await keys(TvKey.search);
          await Future<void>.delayed(const Duration(milliseconds: 1500));
        }
        await app.sendText(q);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await keys(TvKey.enter);
        done = trf('Recherche sur la TV : « {q} »', {'q': q});
      }
    }
    result = done;
    notifyListeners();
  }

  /// Ouvre une app nommée dans la phrase (lanceur Fremote ou apps de la TV).
  Future<String?> _openApp(String s) async {
    final app = AppState.instance;
    final conn = app.connection;
    if (conn is AutreTv) {
      // Le nom le plus long d'abord : « YouTube Kids » avant « YouTube ».
      for (final a in [...conn.catalogue]..sort((a, b) => b.nom.length - a.nom.length)) {
        if (a.nom.length > 1 && s.contains(_norm(a.nom))) {
          await app.launch('app:${a.id}');
          return a.nom;
        }
      }
    }
    for (final a in app.apps) {
      if (s.contains(_norm(a.name))) {
        await app.launch(a.link);
        return a.name;
      }
    }
    final adb = AdbService.instance;
    if (adb.connected) {
      for (final a in adb.apps) {
        if (s.contains(_norm(a.label))) {
          await adb.launch(a);
          return a.label;
        }
      }
    }
    return null;
  }
}
