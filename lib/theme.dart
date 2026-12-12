import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Palette dell'app: sfondo chiaro, inchiostro scuro, accenti sfumati. Con il **tema notte** ([dark]) sfondo,
/// schede, testi e linee diventano scuri; gli accenti restano uguali.
class Pal {
  static bool dark = false;

  static Color get bg => dark ? const Color(0xFF15151C) : const Color(0xFFF7F6FB);
  static Color get ink => dark ? const Color(0xFFECEBF4) : const Color(0xFF2B2B3A);
  static Color get sub => dark ? const Color(0xFFA6A5BA) : const Color(0xFF70708A);
  static Color get line => dark ? const Color(0xFF34333F) : const Color(0xFFE4E1EF);
  /// Inchiostro scuro fisso: per testi e icone su fondi che restano chiari anche di notte (es. riquadri bianchi
  /// sopra le sfumature colorate).
  static const inkDay = Color(0xFF2B2B3A);
  /// Fondo delle strisce scure (eventi in corso, posizione): scuro sia di giorno sia di notte.
  static Color get strip => dark ? const Color(0xFF2C2B38) : const Color(0xFF2B2B3A);
  /// Fondo di schede e riquadri (bianco di giorno).
  static Color get card => dark ? const Color(0xFF22212C) : Colors.white;
  /// Fondo grigio chiaro (riquadri spenti o secondari).
  static Color get soft => dark ? const Color(0xFF2B2A36) : const Color(0xFFF1F2F4);

  /// Un colore chiaro di sfondo (tinta) che di notte diventa una tinta scura dello stesso colore.
  static Color tint(Color light) => dark ? Color.lerp(light, const Color(0xFF22212C), 0.82)! : light;
  static const accent = Color(0xFF6750A4);
  static const ok = Color(0xFF43A047);
  static const warn = Color(0xFFF2A74B);
  static const bad = Color(0xFFE05555);
  static const gold = [Color(0xFFF4C542), Color(0xFFF2A74B)];
  static const neutral = [Color(0xFF8E8AA8), Color(0xFFC9C5DC)];
}

Color lighten(Color c, [double t = 0.35]) => Color.lerp(c, Colors.white, t)!;

ThemeData buildTheme({bool dark = false}) {
  Pal.dark = dark;
  final base = ThemeData(useMaterial3: true, colorSchemeSeed: Pal.accent, brightness: dark ? Brightness.dark : Brightness.light);
  return base.copyWith(
    scaffoldBackgroundColor: Pal.bg,
    textTheme: GoogleFonts.montserratTextTheme(base.textTheme).apply(bodyColor: Pal.ink, displayColor: Pal.ink),
    cardColor: Pal.card,
    dialogTheme: DialogThemeData(backgroundColor: Pal.card),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: Pal.bg),
    appBarTheme: AppBarTheme(
      backgroundColor: Pal.card,
      foregroundColor: Pal.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
    ),
  );
}
