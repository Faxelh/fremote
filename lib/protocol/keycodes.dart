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

  static int digit(int d) => num0 + d;
}

/// Sens de la pression envoyée à la TV.
class KeyDirection {
  static const startLong = 1;
  static const endLong = 2;
  static const short = 3;
}
