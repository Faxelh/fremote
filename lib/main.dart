import 'package:flutter/material.dart' hide Text;

import 'services/app_state.dart';
import 'services/appearance.dart';
import 'services/confort.dart';
import 'services/i18n.dart';
import 'services/shortcuts.dart';
import 'ui/confort_screen.dart';
import 'ui/home_screen.dart';
import 'ui/i18n_text.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocaleService.instance.load();
  await AppearanceService.instance.load();
  await Raccourcis.instance.charger();
  await AppState.instance.init();
  await Confort.instance.charger();
  runApp(const FremoteApp());
}

class FremoteApp extends StatelessWidget {
  const FremoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    final look = AppearanceService.instance;
    return ListenableBuilder(
      listenable: look,
      builder: (context, _) => MaterialApp(
        title: 'Fremote',
        debugShowCheckedModeBanner: false,
        themeMode: look.mode,
        darkTheme: look.theme(Brightness.dark),
        theme: look.theme(Brightness.light),
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(
              textScaler: TextScaler.linear(
                  (mq.textScaler.scale(1) * look.textScale).clamp(0.8, 1.6).toDouble()),
            ),
            child: LocaleScope(child: child ?? const SizedBox()),
          );
        },
        home: ListenableBuilder(
          listenable: Confort.instance,
          builder: (context, _) => Confort.instance.facile ? const ModeFacile() : const HomeScreen(),
        ),
      ),
    );
  }
}
