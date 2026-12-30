import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants.dart';
import 'item_service.dart';
import 'table_service.dart';

/// Stato di sessione: giocatore (documento `Users/{UserName}`) e
/// Pokémon attivo (documento `Users/{UserName}/Pokemon/{PokemonDocumentID}`).
class Session extends ChangeNotifier {
  final _db = FirebaseFirestore.instance;

  String? userName;
  String? pokemonId;
  Map<String, dynamic>? pokemon;
  bool loading = false;

  bool get isLoggedIn => userName != null && pokemonId != null;

  /// true finché all'avvio si controlla se c'è una sessione salvata (si mostra un caricamento, non il login).
  bool restoring = true;

  static const _kUser = 'session.user', _kPokemon = 'session.pokemon';

  /// All'avvio: rientra con l'ultimo giocatore e Pokémon usati su questo browser (la ricarica non fa più il logout).
  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final user = prefs.getString(_kUser), pk = prefs.getString(_kPokemon);
      if (user != null && pk != null && (await _db.collection('Users').doc(user).collection('Pokemon').doc(pk).get()).exists) {
        userName = user;
        pokemonId = pk;
        await ItemService.ensureInventory(user);
        await reload();
      }
    } catch (_) {
      // sessione non recuperabile: si torna al login
    } finally {
      restoring = false;
      notifyListeners();
    }
  }

  Future<void> _remember() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kUser, userName!);
    await prefs.setString(_kPokemon, pokemonId!);
  }

  DocumentReference<Map<String, dynamic>> get userRef =>
      _db.collection('Users').doc(userName);
  DocumentReference<Map<String, dynamic>> get pokemonRef =>
      userRef.collection('Pokemon').doc(pokemonId);

  Color get color => parseColor(pokemon?['Color']) ?? kDefaultColor;

  static Color? parseColor(dynamic v) {
    if (v is! String) return null;
    var s = v.replaceAll('#', '');
    if (s.length == 6) s = 'FF$s';
    final n = int.tryParse(s, radix: 16);
    return n == null ? null : Color(n);
  }

  static String colorToHex(Color c) =>
      '#${(c.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  /// Verifica che utente e Pokémon esistano, poi entra.
  Future<bool> login(String user, String pokemonName) async {
    loading = true;
    notifyListeners();
    try {
      final u = _db.collection('Users').doc(user);
      if (!(await u.get()).exists) return false;
      final p = await u.collection('Pokemon').doc(pokemonName).get();
      if (!p.exists) return false;
      userName = user;
      pokemonId = pokemonName;
      await ItemService.ensureInventory(user);
      await _saveActive();
      await _remember();
      await reload();
      return true;
    } catch (_) {
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Entra direttamente (dopo la creazione del personaggio).
  Future<void> enter(String user, String pokemonName) async {
    userName = user;
    pokemonId = pokemonName;
    await ItemService.ensureInventory(user);
    await _saveActive();
    await _remember();
    await reload();
  }

  // ---- giocatori di questo telefono (pausa-cambio-giocatore.md 2)

  static String _phoneKey(String party) => 'phone.players.$party';

  /// I giocatori usati su questo telefono in [party]: si passa dall'uno all'altro senza rifare l'accesso.
  static Future<List<String>> phonePlayers(String party) async =>
      (await SharedPreferences.getInstance()).getStringList(_phoneKey(party)) ?? const [];

  static Future<List<String>> rememberOnPhone(String party, String uid) async {
    final l = await phonePlayers(party);
    if (l.contains(uid)) return l;
    final next = [...l, uid];
    await (await SharedPreferences.getInstance()).setStringList(_phoneKey(party), next);
    return next;
  }

  static Future<List<String>> forgetOnPhone(String party, String uid) async {
    final next = [for (final u in await phonePlayers(party)) if (u != uid) u];
    await (await SharedPreferences.getInstance()).setStringList(_phoneKey(party), next);
    return next;
  }

  /// "Cambia giocatore": entra con [uid] e il personaggio con cui sta giocando.
  Future<void> switchTo(String uid) async {
    final pk = await TableService.activePokemon(uid);
    if (pk == null) throw Exception('$uid non ha ancora un personaggio');
    await enter(uid, pk);
  }

  /// Il Pokémon con cui si gioca (serve al rifugio e agli incontri selvatici del tavolo).
  Future<void> _saveActive() => userRef.set({'activePokemon': pokemonId}, SetOptions(merge: true));

  Future<void> reload() async {
    if (!isLoggedIn) return;
    final snap = await pokemonRef.get();
    pokemon = snap.data() == null
        ? null
        : {...snap.data()!, 'PokemonDocumentID': pokemonId};
    // pilot-2.md 1.3: il tipo doppio è tornato (PkmTypeSec, facoltativo)
    notifyListeners();
  }

  void logout() {
    // "Esci" dimentica la sessione su questo browser
    SharedPreferences.getInstance().then((p) {
      p.remove(_kUser);
      p.remove(_kPokemon);
    });
    userName = null;
    pokemonId = null;
    pokemon = null;
    notifyListeners();
  }
}
