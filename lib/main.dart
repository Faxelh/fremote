import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'services/app_state.dart';
import 'ui/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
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
      home: const HomeScreen(),
    );
  }
}
