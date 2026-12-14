import 'package:cloud_firestore/cloud_firestore.dart';

import '../families.dart';
import '../mode.dart';
import 'ability_service.dart';
import 'shared_stream.dart';

/// Catture della partita. Solo al tavolo.
///
/// Ogni cattura riuscita finisce in `Users/{uid}/Pokemon/{pk}/gameCatches/{id}` (nome, tipo, famiglia, zona, fase e
/// l'abilità ottenuta). Il compagno (legame) è uscito con pilot-2.md 2: la cattura dà subito un'abilità.
class CompanionService {
  static CollectionReference<Map<String, dynamic>> catchesOf(DocumentReference<Map<String, dynamic>> pokemon) =>
      pokemon.collection('gameCatches');

  /// Le catture della partita, in ordine di arrivo.
  static Stream<List<Map<String, dynamic>>> watch(DocumentReference<Map<String, dynamic>> pokemon) =>
      shared('catches:${pokemon.path}', () => catchesOf(pokemon).orderBy('at').snapshots().map(
            (q) => [for (final d in q.docs) {...d.data(), 'id': d.id}],
          ));

  /// Registra una cattura (dopo una lotta vinta con il Prisma).
  static Future<void> record(String uid,
      {required String name,
      required String? type,
      required String? family,
      required String? zone,
      String? ability}) async {
    final ref = await AbilityService.pokemonRef(uid);
    if (ref == null) return;
    await catchesOf(ref).add({
      'name': name,
      'type': type,
      'family': family ?? familyOfType(type)?.key,
      'zone': zone,
      if (ability != null) 'ability': ability, // abilità ottenuta con la cattura
      'round': TableClock.round,
      'at': FieldValue.serverTimestamp(),
    });
  }
}
