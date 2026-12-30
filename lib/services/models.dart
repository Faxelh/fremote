import '../protocol/autres_tv.dart';

class TvDevice {
  TvDevice({
    required this.id,
    required this.name,
    required this.host,
    this.port = 6466,
    this.paired = false,
    this.ancien = false,
    this.marque = MarqueTv.google,
    this.cle = '',
  });

  final String id;
  String name;
  String host;
  int port;
  bool paired;

  /// Box qui parle l'ancienne version du protocole (trouvé à l'appairage).
  bool ancien;
  MarqueTv marque;

  /// Jeton donné par la TV à l'association (Samsung, LG, Vizio).
  String cle;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'host': host, 'port': port, 'paired': paired, 'ancien': ancien,
       'marque': marque.name, 'cle': cle};

  static TvDevice fromJson(Map<String, dynamic> j) => TvDevice(
        id: j['id'] as String,
        name: j['name'] as String,
        host: j['host'] as String,
        port: (j['port'] as num?)?.toInt() ?? 6466,
        paired: j['paired'] as bool? ?? false,
        ancien: j['ancien'] as bool? ?? false,
        marque: MarqueTv.lire(j['marque']),
        cle: j['cle'] as String? ?? '',
      );
}

class TvApp {
  TvApp({required this.name, required this.link, required this.color});

  final String name;
  final String link;
  final int color;

  Map<String, dynamic> toJson() => {'name': name, 'link': link, 'color': color};

  static TvApp fromJson(Map<String, dynamic> j) => TvApp(
        name: j['name'] as String,
        link: j['link'] as String,
        color: (j['color'] as num).toInt(),
      );

  static List<TvApp> defaults() => [
        TvApp(name: 'YouTube', link: 'https://www.youtube.com', color: 0xFFFF0000),
        TvApp(name: 'Netflix', link: 'https://www.netflix.com/title', color: 0xFFE50914),
        TvApp(name: 'Prime Video', link: 'https://app.primevideo.com', color: 0xFF00A8E1),
        TvApp(name: 'Disney+', link: 'https://www.disneyplus.com', color: 0xFF113CCF),
        TvApp(name: 'YouTube Music', link: 'https://music.youtube.com', color: 0xFFC4302B),
        TvApp(name: 'Spotify', link: 'spotify://', color: 0xFF1DB954),
        TvApp(name: 'Twitch', link: 'twitch://', color: 0xFF9146FF),
        TvApp(name: 'Plex', link: 'plex://', color: 0xFFE5A00D),
      ];
}
