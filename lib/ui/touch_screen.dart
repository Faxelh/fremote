import 'dart:typed_data';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../protocol/keycodes.dart';
import '../services/adb_service.dart';
import '../services/app_state.dart';
import '../services/i18n.dart';
import 'i18n_text.dart';
import 'palette.dart';

/// Écran tactile : Fremote affiche ce que montre la TV et renvoie les
/// touchers aux bonnes coordonnées. Indispensable pour les apps pensées
/// pour un téléphone (MovieBox+, navigateurs…), où la croix directionnelle
/// n'atteint pas la moitié des boutons.
class TouchScreen extends StatefulWidget {
  const TouchScreen({super.key});

  @override
  State<TouchScreen> createState() => _TouchScreenState();
}

class _TouchScreenState extends State<TouchScreen> {
  final adb = AdbService.instance;
  final app = AppState.instance;

  Uint8List? _image;
  int _largeur = 0;
  int _hauteur = 0;
  bool _charge = false;
  bool _auto = true;
  String? _erreur;
  Offset? _depart;

  @override
  void initState() {
    super.initState();
    _rafraichir();
  }

  Future<void> _rafraichir() async {
    if (_charge) return;
    setState(() {
      _charge = true;
      _erreur = null;
    });
    try {
      final png = await adb.screenshot();
      final taille = _taillePng(png);
      if (!mounted) return;
      setState(() {
        _image = png;
        if (taille != null) {
          _largeur = taille.$1;
          _hauteur = taille.$2;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _erreur = '$e');
    } finally {
      if (mounted) setState(() => _charge = false);
    }
  }

  /// Dimensions lues dans l'en-tête IHDR du PNG.
  static (int, int)? _taillePng(Uint8List png) {
    if (png.length < 24) return null;
    final d = ByteData.sublistView(png);
    try {
      return (d.getUint32(16), d.getUint32(20));
    } catch (_) {
      return null;
    }
  }

  Future<void> _apresAction() async {
    if (!_auto) return;
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await _rafraichir();
  }

  Future<void> _toucher(Offset local, Size vue) async {
    if (_largeur == 0 || _hauteur == 0) return;
    final x = (local.dx / vue.width * _largeur).round().clamp(0, _largeur - 1);
    final y = (local.dy / vue.height * _hauteur).round().clamp(0, _hauteur - 1);
    HapticFeedback.selectionClick();
    try {
      await adb.tap(x, y);
    } catch (e) {
      if (mounted) setState(() => _erreur = '$e');
      return;
    }
    await _apresAction();
  }

  Future<void> _glisser(Offset de, Offset vers, Size vue) async {
    if (_largeur == 0 || _hauteur == 0) return;
    int px(double v) => (v / vue.width * _largeur).round().clamp(0, _largeur - 1);
    int py(double v) => (v / vue.height * _hauteur).round().clamp(0, _hauteur - 1);
    HapticFeedback.selectionClick();
    try {
      await adb.swipe(px(de.dx), py(de.dy), px(vers.dx), py(vers.dy), 220);
    } catch (e) {
      if (mounted) setState(() => _erreur = '$e');
      return;
    }
    await _apresAction();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Écran tactile'),
        actions: [
          IconButton(
            tooltip: tr('Rafraîchir'),
            icon: _charge
                ? const SizedBox(
                    width: 18, height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2))
                : const Icon(Icons.refresh),
            onPressed: _charge ? null : _rafraichir,
          ),
          IconButton(
            tooltip: tr('Rafraîchir après chaque action'),
            icon: Icon(_auto ? Icons.motion_photos_auto : Icons.pause_circle_outline),
            onPressed: () => setState(() => _auto = !_auto),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!adb.connected)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'L\'écran tactile passe par l\'ADB. Connecte-le dans « Apps de la TV » '
                'ou « Installer un APK », puis reviens ici.',
                style: TextStyle(color: AppColors.muted(context)),
              ),
            ),
          if (_erreur != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(_erreur!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          Expanded(
            child: Center(
              child: _image == null
                  ? (_charge
                      ? const CircularProgressIndicator()
                      : Text('Touche l\'icône de rafraîchissement pour voir la TV.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.muted(context))))
                  : LayoutBuilder(
                      builder: (context, c) {
                        final ratio = _hauteur == 0 ? 16 / 9 : _largeur / _hauteur;
                        var w = c.maxWidth;
                        var h = w / ratio;
                        if (h > c.maxHeight) {
                          h = c.maxHeight;
                          w = h * ratio;
                        }
                        final vue = Size(w, h);
                        return GestureDetector(
                          onTapUp: (d) => _toucher(d.localPosition, vue),
                          onPanStart: (d) => _depart = d.localPosition,
                          onPanEnd: (d) {
                            final de = _depart;
                            _depart = null;
                            if (de == null) return;
                            // On ne glisse que si le doigt a vraiment voyagé.
                            final vers = de + (d.velocity.pixelsPerSecond / 6);
                            if ((vers - de).distance < 24) return;
                            _glisser(de, vers, vue);
                          },
                          child: SizedBox(
                            width: w,
                            height: h,
                            child: Image.memory(_image!,
                                fit: BoxFit.fill, gaplessPlayback: true),
                          ),
                        );
                      },
                    ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
            child: Column(
              children: [
                Text(
                  'Touche l\'image : la TV est touchée au même endroit. Balaie pour faire défiler.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _Bouton(Icons.arrow_back, tr('Retour'), () async {
                      await app.sendKey(TvKey.back);
                      await _apresAction();
                    }),
                    _Bouton(Icons.home, tr('Accueil'), () async {
                      await app.sendKey(TvKey.home);
                      await _apresAction();
                    }),
                    _Bouton(Icons.menu, tr('Menu'), () async {
                      await app.sendKey(TvKey.menu);
                      await _apresAction();
                    }),
                    _Bouton(Icons.keyboard, tr('Clavier'), () async {
                      await app.sendKey(TvKey.search);
                      await _apresAction();
                    }),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Bouton extends StatelessWidget {
  const _Bouton(this.icone, this.nom, this.onTap);
  final IconData icone;
  final String nom;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 22),
            const SizedBox(height: 3),
            Text(nom, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
