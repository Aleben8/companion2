import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'firebase_options.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/location_service.dart';
import 'services/mode_service.dart';
import 'services/session.dart';
import 'services/theme_settings.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // in debug ogni errore di disegno si stampa per intero (non solo il primo), così si capisce dov'è
  if (kDebugMode) {
    FlutterError.onError = (d) => FlutterError.dumpErrorToConsole(d, forceReport: true);
  }
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final dark = await ThemeSettings.load();
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ThemeSettings(dark)),
      ChangeNotifierProvider(create: (_) => Session()..restore()),
      ChangeNotifierProvider(create: (_) => LocationService()),
      ChangeNotifierProvider(create: (_) => ModeService()),
    ],
    child: const CompanionApp(),
  ));
}

class CompanionApp extends StatelessWidget {
  const CompanionApp({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<ThemeSettings>().dark;
    return MaterialApp(
      title: 'Companion',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(dark: dark),
      // cambiando tema la Home si ricostruisce da capo: i colori (Pal) si rileggono ovunque
      home: KeyedSubtree(
        key: ValueKey(dark),
        child: Consumer<Session>(
          builder: (_, s, __) => s.isLoggedIn
              ? const HomeScreen()
              : s.restoring
                  ? const Scaffold(body: Center(child: CircularProgressIndicator()))
                  : const LoginScreen(),
        ),
      ),
    );
  }
}
