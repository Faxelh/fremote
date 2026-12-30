import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../services/app_state.dart';
import '../services/assistant.dart';
import '../services/raccourcis_pc.dart';
import 'apps_tab.dart';
import 'keyboard_tab.dart';
import 'cast_tab.dart';
import 'devices_screen.dart';
import 'keyboard_sheet.dart';
import 'pairing_dialog.dart';
import 'remote_tab.dart';
import 'touchpad_tab.dart';
import 'history_screen.dart';
import 'settings_screen.dart';
import 'shortcuts_ui.dart';
import 'update_ui.dart';
import 'widgets.dart';
import 'i18n_text.dart';
import 'confort_screen.dart';
import 'rappels_screen.dart';
import '../services/rappels.dart';
import '../services/i18n.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final app = AppState.instance;
  // Sur ordinateur, Fremote s'ouvre sur la télécommande : le clavier la pilote.
  int _tab = Platform.isWindows ? 1 : 0;
  bool _keyboardOpen = false;
  StreamSubscription<void>? _kbSub;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) FocusManager.instance.addEarlyKeyEventHandler(_toucheClavier);
    _kbSub = app.keyboardRequests.stream.listen((_) {
      if (mounted) setState(() => _tab = 2);
    });
    if (app.status == ConnStatus.noTv) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openDevices());
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => checkForUpdateOnStart(context));
    }
  }

  @override
  void dispose() {
    _kbSub?.cancel();
    if (Platform.isWindows) FocusManager.instance.removeEarlyKeyEventHandler(_toucheClavier);
    super.dispose();
  }

  /// Onglet Remote affiché : le clavier de l'ordinateur commande la TV.
  KeyEventResult _toucheClavier(KeyEvent e) {
    if (e is KeyUpEvent || !mounted || _tab != 1) return KeyEventResult.ignored;
    if (ModalRoute.of(context)?.isCurrent != true) return KeyEventResult.ignored;
    final h = HardwareKeyboard.instance;
    if (h.isControlPressed || h.isAltPressed || h.isMetaPressed) return KeyEventResult.ignored;
    final touche = toucheTv(e.logicalKey);
    if (touche == null) return KeyEventResult.ignored;
    if (e is KeyDownEvent || seRepete(touche)) app.sendKey(touche);
    return KeyEventResult.handled;
  }

  Future<void> _openKeyboard() async {
    if (_keyboardOpen || !mounted) return;
    _keyboardOpen = true;
    await showKeyboardSheet(context);
    _keyboardOpen = false;
  }

  void _openDevices() {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const DevicesScreen()));
  }

  Future<void> _pairActive() async {
    final tv = app.active;
    if (tv == null) {
      _openDevices();
      return;
    }
    await showPairingDialog(context, tv);
  }

  String _appLabel(String pkg) {
    const known = {
      'com.google.android.youtube.tv': 'YouTube',
      'com.netflix.ninja': 'Netflix',
      'com.amazon.amazonvideo.livingroom': 'Prime Video',
      'com.disney.disneyplus': 'Disney+',
      'com.spotify.tv.android': 'Spotify',
      'com.google.android.apps.tv.launcherx': 'Accueil',
    };
    return known[pkg] ?? pkg;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([app, LocaleService.instance]),
      builder: (context, _) {
        final tv = app.active;
        final conn = app.connection;
        final scheme = Theme.of(context).colorScheme;
        Color dot;
        switch (app.status) {
          case ConnStatus.connected:
            dot = Colors.greenAccent;
          case ConnStatus.connecting:
            dot = Colors.amber;
          default:
            dot = Colors.redAccent;
        }
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 8,
            title: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _openDevices,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(tv?.name ?? 'Fremote',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                          if (conn != null && conn.currentApp.isNotEmpty)
                            Text(_appLabel(conn.currentApp),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    const Icon(Icons.expand_more),
                  ],
                ),
              ),
            ),
            actions: [
              IconButton(
                tooltip: tr('Saisie rapide (clavier du téléphone)'),
                icon: const Icon(Icons.keyboard_outlined),
                visualDensity: VisualDensity.compact,
                onPressed: _openKeyboard,
              ),
              IconButton(
                tooltip: tr('Assistant'),
                icon: const Icon(Icons.mic_none),
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  showAssistantSheet(context);
                  if (!Platform.isWindows && !AssistantService.instance.listening) AssistantService.instance.toggle();
                },
              ),
              IconButton(
                tooltip: tr('Caster sur la TV'),
                icon: const Icon(Icons.cast),
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _tab = 0),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  Widget? page;
                  switch (v) {
                    case 'tv':
                      _openDevices();
                    case 'fav':
                      page = const HistoryScreen(bookmarks: true);
                    case 'hist':
                      page = const HistoryScreen();
                    case 'conf':
                      page = const ConfortScreen();
                    case 'rap':
                      page = const RappelsScreen();
                    case 'rac':
                      page = const ShortcutsScreen();
                    case 'lib':
                      if (app.enPause) {
                        app.reprendre();
                      } else {
                        app.liberer();
                      }
                    case 'set':
                      page = const SettingsScreen();
                    case 'maj':
                      page = const UpdateScreen();
                  }
                  if (page != null) {
                    final p = page;
                    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => p));
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: 'lib',
                      child: Text(app.enPause
                          ? tr('Reprendre la main sur la TV')
                          : tr('Libérer la TV'))),
                  const PopupMenuItem(value: 'tv', child: Text('Mes TV')),
                  PopupMenuItem(value: 'fav', child: Text('Favoris')),
                  PopupMenuItem(value: 'hist', child: Text('Historique')),
                  const PopupMenuItem(value: 'conf', child: Text('Confort')),
                  if (Rappels.possible) PopupMenuItem(value: 'rap', child: Text('Rappels')),
                  PopupMenuItem(value: 'rac', child: Text('Raccourcis')),
                  PopupMenuItem(value: 'set', child: Text('Réglages')),
                  PopupMenuItem(value: 'maj', child: Text('Mises à jour')),
                ],
              ),
            ],
          ),
          body: Stack(
            children: [
              Column(
            children: [
              StatusBanner(onPair: _pairActive, onAddTv: _openDevices),
              const ConfortBar(),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: IndexedStack(
                  index: _tab,
                  children: [
                    CastTab(onOpenRemote: () => setState(() => _tab = 1)),
                    RemoteTab(onKeyboard: () => setState(() => _tab = 2)),
                    // Construit seulement quand l'onglet est ouvert (sinon le clavier
                    // du téléphone s'ouvrirait au démarrage).
                    _tab == 2 ? const KeyboardTab() : const SizedBox.shrink(),
                    const TouchpadTab(),
                    const AppsTab(),
                  ],
                ),
                  ),
                ),
              ),
            ],
              ),
              const Positioned.fill(child: VolumeOverlay()),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: [
              NavigationDestination(icon: const Icon(Icons.home_outlined), label: tr('Accueil')),
              NavigationDestination(icon: const Icon(Icons.settings_remote_outlined), label: tr('Remote')),
              NavigationDestination(icon: const Icon(Icons.keyboard_outlined), label: tr('Clavier')),
              NavigationDestination(icon: const Icon(Icons.touch_app_outlined), label: tr('Pavé')),
              NavigationDestination(icon: const Icon(Icons.apps), label: tr('Apps')),
            ],
          ),
        );
      },
    );
  }
}
