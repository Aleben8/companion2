import 'package:cloud_firestore/cloud_firestore.dart';

import '../abilities.dart';
import '../families.dart';
import '../mode.dart';
import 'ability_service.dart';
import 'shared_stream.dart';

/// Catture della partita e compagno (abilita.md, seconda versione). Solo al tavolo.
///
/// Ogni cattura riuscita finisce in `Users/{uid}/Pokemon/{pk}/gameCatches/{id}` (nome, tipo, famiglia, zona, fase).
/// Con una cattura di un'altra famiglia si stringe un legame: `companionCatchId` e `companionFamily` sul Pokémon.
/// Da allora la "Nuova abilità" offre una terza carta della famiglia del compagno; presa quella
/// (`companionAbility`) il legame è definitivo.
class CompanionService {
  static final _db = FirebaseFirestore.instance;

  static CollectionReference<Map<String, dynamic>> catchesOf(DocumentReference<Map<String, dynamic>> pokemon) =>
      pokemon.collection('gameCatches');

  /// Le catture della partita, in ordine di arrivo.
  static Stream<List<Map<String, dynamic>>> watch(DocumentReference<Map<String, dynamic>> pokemon) =>
      shared('catches:${pokemon.path}', () => catchesOf(pokemon).orderBy('at').snapshots().map(
            (q) => [for (final d in q.docs) {...d.data(), 'id': d.id}],
          ));

  /// Registra una cattura (dopo una lotta vinta con la Poké Ball).
  static Future<void> record(String uid,
      {required String name, required String? type, required String? family, required String? zone}) async {
    final ref = await AbilityService.pokemonRef(uid);
    if (ref == null) return;
    await catchesOf(ref).add({
      'name': name,
      'type': type,
      'family': family ?? familyOfType(type)?.key,
      'zone': zone,
      'round': TableClock.round,
      'at': FieldValue.serverTimestamp(),
    });
  }

  /// Stringe il legame con la cattura [catchId] (nessun costo in azioni).
  static Future<void> bond(DocumentReference<Map<String, dynamic>> pokemon, String catchId) =>
      _db.runTransaction((tx) async {
        final p = (await tx.get(pokemon)).data() ?? {};
        if (locked(p)) throw Exception('Il legame è ormai definitivo: hai già preso un’abilità del compagno');
        final c = (await tx.get(catchesOf(pokemon).doc(catchId))).data();
        if (c == null) throw Exception('Cattura non trovata');
        final fam = '${c['family'] ?? familyOfType('${c['type']}')?.key ?? ''}';
        if (fam.isEmpty) throw Exception('Famiglia sconosciuta');
        if (familiesOfPokemon(p).any((f) => f.key == fam)) throw Exception('È della tua stessa famiglia: non ti darebbe nulla di nuovo');
        tx.set(pokemon, {'companionCatchId': catchId, 'companionFamily': fam}, SetOptions(merge: true));
      });

  /// Scioglie il legame (solo finché non hai preso un'abilità del compagno).
  static Future<void> unbond(DocumentReference<Map<String, dynamic>> pokemon) => _db.runTransaction((tx) async {
        final p = (await tx.get(pokemon)).data() ?? {};
        if (locked(p)) throw Exception('Il legame è ormai definitivo');
        tx.set(pokemon, {'companionCatchId': FieldValue.delete(), 'companionFamily': FieldValue.delete()},
            SetOptions(merge: true));
      });

  /// Il legame non si può più cambiare: è già stata presa un'abilità del compagno.
  static bool locked(Map<String, dynamic>? pokemon) {
    final a = pokemon?['companionAbility'];
    return a is String && a.isNotEmpty && abilityDef(a) != null;
  }
}
