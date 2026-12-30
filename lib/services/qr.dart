// Un QR code (version 4, correction L : jusqu'à 78 octets), sans bibliothèque ni Internet.
import 'dart:convert';

const tailleQr = 33;

/// 33 lignes de 33 cases (vrai = noir), à entourer de quatre cases blanches.
List<List<bool>> qr(String texte) {
  const total = 80, controle = 20;
  final octets = utf8.encode(texte);
  if (octets.length > total - 2) throw ArgumentError('texte trop long');
  final exp = List<int>.filled(512, 0), log = List<int>.filled(256, 0);
  for (var i = 0, x = 1; i < 255; i++) {
    exp[i] = exp[i + 255] = x;
    log[x] = i;
    x = (x << 1) ^ ((x & 0x80) != 0 ? 0x11D : 0);
  }
  // Mode octets (0100), longueur, texte, fin (0000) : tout est décalé d'un demi-octet.
  final demis = [4, octets.length >> 4, octets.length & 15, for (final o in octets) ...[o >> 4, o & 15], 0];
  final mots = [for (var i = 0; i < demis.length; i += 2) demis[i] << 4 | demis[i + 1]];
  for (var i = 0; mots.length < total; i++) {
    mots.add(i.isEven ? 0xEC : 0x11);
  }
  var poly = [1];
  for (var i = 0; i < controle; i++) {
    poly = [
      for (var j = 0; j <= poly.length; j++)
        (j < poly.length ? poly[j] : 0) ^ (j > 0 ? exp[log[poly[j - 1]] + i] : 0),
    ];
  }
  final reste = [...mots, ...List<int>.filled(controle, 0)];
  for (var i = 0; i < total; i++) {
    if (reste[i] == 0) continue;
    final f = log[reste[i]];
    for (var j = 0; j < poly.length; j++) {
      reste[i + j] ^= exp[log[poly[j]] + f];
    }
  }
  final suite = [...mots, ...reste.sublist(total)];

  const n = tailleQr;
  final g = List.generate(n, (_) => List<bool?>.filled(n, null));
  int max(int a, int b) => a > b ? a : b;
  for (final (haut, gauche) in const [(0, 0), (0, n - 7), (n - 7, 0)]) {
    for (var y = -1; y < 8; y++) {
      for (var x = -1; x < 8; x++) {
        final l = haut + y, c = gauche + x;
        if (l < 0 || l >= n || c < 0 || c >= n) continue;
        g[l][c] = const [0, 1, 3].contains(max((y - 3).abs(), (x - 3).abs()));
      }
    }
  }
  for (var y = -2; y < 3; y++) {
    for (var x = -2; x < 3; x++) {
      g[26 + y][26 + x] = max(y.abs(), x.abs()) != 1;
    }
  }
  for (var i = 8; i < n - 8; i++) {
    g[6][i] = g[i][6] = i.isEven;
  }
  final format = [
    [for (final i in const [0, 1, 2, 3, 4, 5, 7, 8]) (8, i), for (final i in const [7, 5, 4, 3, 2, 1, 0]) (i, 8)],
    [for (var i = 0; i < 7; i++) (n - 1 - i, 8), for (var i = 0; i < 8; i++) (8, n - 8 + i)],
  ];
  // Correction L et masque 0 : ces quinze cases sont toujours les mêmes.
  const code = 0x77C4;
  for (final groupe in format) {
    for (final (i, (y, x)) in groupe.indexed) {
      g[y][x] = (code >> (14 - i) & 1) == 1;
    }
  }
  g[n - 8][8] = true;
  var bit = 0;
  var monte = true;
  for (var colonne = n - 1; colonne > 0; colonne -= 2) {
    if (colonne == 6) colonne--;
    for (var i = 0; i < n; i++) {
      final y = monte ? n - 1 - i : i;
      for (final x in [colonne, colonne - 1]) {
        if (g[y][x] != null) continue;
        final un = bit < suite.length * 8 && (suite[bit ~/ 8] >> (7 - bit % 8) & 1) == 1;
        bit++;
        g[y][x] = un != ((y + x).isEven);
      }
    }
    monte = !monte;
  }
  return [for (final l in g) [for (final c in l) c ?? false]];
}
