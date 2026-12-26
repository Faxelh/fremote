// Sur ordinateur, le vrai clavier sert de télécommande.
import 'package:flutter/services.dart';

import '../protocol/keycodes.dart';

/// Touche TV pour une touche du clavier de l'ordinateur, ou null.
int? toucheTv(LogicalKeyboardKey k) {
  final chiffre = _chiffres.indexOf(k);
  if (chiffre >= 0) return TvKey.digit(chiffre % 10);
  return _touches[k];
}

/// Touches qui se répètent quand on les garde enfoncées.
bool seRepete(int touche) => const {
      TvKey.up,
      TvKey.down,
      TvKey.left,
      TvKey.right,
      TvKey.volumeUp,
      TvKey.volumeDown,
    }.contains(touche);

final _chiffres = [
  LogicalKeyboardKey.digit0, LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6, LogicalKeyboardKey.digit7, LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
  LogicalKeyboardKey.numpad0, LogicalKeyboardKey.numpad1, LogicalKeyboardKey.numpad2,
  LogicalKeyboardKey.numpad3, LogicalKeyboardKey.numpad4, LogicalKeyboardKey.numpad5,
  LogicalKeyboardKey.numpad6, LogicalKeyboardKey.numpad7, LogicalKeyboardKey.numpad8,
  LogicalKeyboardKey.numpad9,
];

final _touches = <LogicalKeyboardKey, int>{
  LogicalKeyboardKey.arrowUp: TvKey.up,
  LogicalKeyboardKey.arrowDown: TvKey.down,
  LogicalKeyboardKey.arrowLeft: TvKey.left,
  LogicalKeyboardKey.arrowRight: TvKey.right,
  LogicalKeyboardKey.enter: TvKey.center,
  LogicalKeyboardKey.numpadEnter: TvKey.center,
  LogicalKeyboardKey.escape: TvKey.back,
  LogicalKeyboardKey.backspace: TvKey.back,
  LogicalKeyboardKey.home: TvKey.home,
  LogicalKeyboardKey.space: TvKey.playPause,
  LogicalKeyboardKey.add: TvKey.volumeUp,
  LogicalKeyboardKey.numpadAdd: TvKey.volumeUp,
  LogicalKeyboardKey.minus: TvKey.volumeDown,
  LogicalKeyboardKey.numpadSubtract: TvKey.volumeDown,
  LogicalKeyboardKey.keyM: TvKey.mute,
  LogicalKeyboardKey.keyP: TvKey.power,
  LogicalKeyboardKey.pageUp: TvKey.channelUp,
  LogicalKeyboardKey.pageDown: TvKey.channelDown,
};
