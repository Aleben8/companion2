import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tema notte: la scelta resta salvata nel browser (o nel telefono).
class ThemeSettings extends ChangeNotifier {
  static const _key = 'theme.dark';
  bool dark;
  ThemeSettings(this.dark);

  /// Letta prima di avviare l'app, così parte già con il tema giusto.
  static Future<bool> load() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_key) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setDark(bool v) async {
    if (v == dark) return;
    dark = v;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, v);
    } catch (_) {}
  }
}
