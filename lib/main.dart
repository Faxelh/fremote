import 'package:flutter/material.dart' hide Text;

import 'services/app_state.dart';
import 'services/i18n.dart';
import 'ui/i18n_text.dart';
import 'ui/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocaleService.instance.load();
  await AppState.instance.init();
  runApp(const FRemoteApp());
}

class FRemoteApp extends StatelessWidget {
  const FRemoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF4F8CFF);
    return MaterialApp(
      title: 'FRemote',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
          surface: const Color(0xFF101114),
        ),
        scaffoldBackgroundColor: const Color(0xFF0B0C0F),
      ),
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: seed),
      builder: (context, child) => LocaleScope(child: child ?? const SizedBox()),
      home: const HomeScreen(),
    );
  }
}
