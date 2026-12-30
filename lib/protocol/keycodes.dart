// Codes de touches Android (KeyEvent) acceptés par Google TV.
class TvKey {
  static const home = 3;
  static const back = 4;
  static const num0 = 7; // 0 à 9 : 7 à 16
  static const up = 19;
  static const down = 20;
  static const left = 21;
  static const right = 22;
  static const center = 23;
  static const volumeUp = 24;
  static const volumeDown = 25;
  static const power = 26;
  static const enter = 66;
  static const del = 67;
  static const menu = 82;
  static const search = 84;
  static const playPause = 85;
  static const stop = 86;
  static const next = 87;
  static const previous = 88;
  static const rewind = 89;
  static const fastForward = 90;
  static const mute = 164;
  static const info = 165;
  static const channelUp = 166;
  static const channelDown = 167;
  static const guide = 172;
  static const captions = 175;
  static const settings = 176;
  static const input = 178;
  static const assistant = 219;
  static const play = 126;
  static const pause = 127;
  static const record = 130;
  static const red = 183;
  static const green = 184;
  static const yellow = 185;
  static const blue = 186;
  static const lastChannel = 229;
  static const exit = 111; // Échap
  static const tools = 257; // menu du contenu en cours
  static const channelList = 256;

  static int digit(int d) => num0 + d;

  static const _chars = {
    ' ': 62, '.': 56, ',': 55, '-': 69, '=': 70, '[': 71, ']': 72,
    '\\': 73, ';': 74, '\'': 75, '/': 76, '@': 77, '+': 81, '*': 17, '#': 18,
  };

  /// Touche Android équivalente à un caractère simple (minuscules, chiffres,
  /// ponctuation courante), ou null s'il faut l'envoyer comme texte.
  static int? forChar(String c) {
    if (c.length != 1) return null;
    final u = c.codeUnitAt(0);
    if (u >= 0x61 && u <= 0x7a) return 29 + (u - 0x61); // a-z
    if (u >= 0x30 && u <= 0x39) return 7 + (u - 0x30); // 0-9
    return _chars[c];
  }
}

/// Sens de la pression envoyée à la TV.
class KeyDirection {
  static const startLong = 1;
  static const endLong = 2;
  static const short = 3;
}
