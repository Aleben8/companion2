import 'package:cloud_firestore/cloud_firestore.dart';

import '../abilities.dart';
import '../mode.dart';
import '../progress.dart';
import '../table/phases.dart';
import 'ability_service.dart';
import 'item_service.dart';

/// Punti esperienza e livelli (regole in lib/progress.dart): PE delle lotte e dell'esplorazione, salita di livello e le
/// due scelte ("Migliora una statistica" o "Nuova abilità").
class ProgressService {
  static final _db = FirebaseFirestore.instance;

  /// Aggiunge [quarters] PE in quarti al Pokémon di [uid]. Con [exploreKey] (esplorazione) il PE si dà una volta al giorno
  /// per quella chiave (es. "tracks:canyon:3", "locals:canyon"). Restituisce il testo ("+1 PE · Sali al livello 3!") o
  /// null se non ha dato niente.
  static Future<String?> addXp(String uid, int quarters, {String? exploreKey}) async {
    if (quarters <= 0 || uid.startsWith('gym:')) return null;
    final ref = await AbilityService.pokemonRef(uid);
    if (ref == null) return null;
    final day = dayOf(TableClock.round);
    var newLevel = 0;
    final res = await _db.runTransaction<String?>((tx) async {
      final p = (await tx.get(ref)).data() ?? {};
      final log = (p['xpExploreLog'] as Map?)?.cast<String, dynamic>();
      if (exploreKey != null && exploreRewarded(log, day, exploreKey)) return null;
      final before = xpQOf(p), lv = levelOf(p);
      final after = before + quarters;
      final to = levelForXpQ(after);
      tx.set(ref, {
        'gameXpQ': after,
        if (to > lv) 'gameLevel': to,
        if (to > lv) 'levelUpPending': FieldValue.increment(to - lv),
        if (exploreKey != null)
          'xpExploreLog': {
            'day': day,
            'keys': [if ((log?['day'] as num?)?.toInt() == day) ...((log?['keys'] as List?) ?? const []), exploreKey],
          },
      }, SetOptions(merge: true));
      if (to > lv) newLevel = to;
      return '+${xpLabel(quarters)} PE${to > lv ? ' · Sali al livello $to!' : ''}';
    });
    if (newLevel > 0) await ItemService.userRef(uid).set({'gameLevel': newLevel}, SetOptions(merge: true));
    return res;
  }

  /// PE interi (lotte).
  static Future<String?> addXpWhole(String uid, int pe) => addXp(uid, pe * 4);

  /// Livello di [uid] in questa partita (dal suo documento utente).
  static Future<int> levelOfUser(String uid) async =>
      ((await ItemService.userRef(uid).get()).data()?['gameLevel'] as num?)?.toInt() ?? 1;

  /// "Migliora una statistica": +[kStatStep] a [stat] (al massimo +[kStatMaxBonus] sulla stessa).
  static Future<void> raiseStat(String uid, String stat) async {
    if (!kLevelStats.contains(stat)) throw Exception('Statistica sconosciuta');
    final ref = await AbilityService.pokemonRef(uid);
    if (ref == null) throw Exception('Nessun Pokémon');
    final err = await _db.runTransaction<String?>((tx) async {
      final p = (await tx.get(ref)).data() ?? {};
      if (pendingLevelUps(p) <= 0) return 'Non hai livelli da scegliere';
      if (!canRaiseStat(p, stat)) return '$stat è già a +$kStatMaxBonus: scegline un’altra';
      final bonus = statBonusOf(p)..update(stat, (v) => v + kStatStep, ifAbsent: () => kStatStep);
      tx.set(ref, {'gameStatBonus': bonus, 'levelUpPending': pendingLevelUps(p) - 1}, SetOptions(merge: true));
      return null;
    });
    if (err != null) throw Exception(err);
  }

  /// "Nuova abilità": si apre la scelta tra le abilità della riserva (come prima con le medaglie).
  static Future<String> chooseAbility(String uid) async {
    final ref = await AbilityService.pokemonRef(uid);
    if (ref == null) throw Exception('Nessun Pokémon');
    // in transazione: un doppio tocco non consuma due livelli (né dà due abilità)
    final err = await _db.runTransaction<String?>((tx) async {
      final p = (await tx.get(ref)).data();
      if (pendingLevelUps(p) <= 0) return 'Non hai livelli da scegliere';
      if (kitComplete(p)) return 'Hai già tutte le abilità: scegli una statistica';
      tx.set(ref, {'levelUpPending': pendingLevelUps(p) - 1}, SetOptions(merge: true));
      return null;
    });
    if (err != null) throw Exception(err);
    return await AbilityService.onBadge(uid) ?? 'Hai già tutte le abilità';
  }

  /// Campi da azzerare a ogni "Nuova partita" (documento del Pokémon).
  static Map<String, dynamic> resetFields() => {
        'gameXpQ': FieldValue.delete(),
        'gameLevel': FieldValue.delete(),
        'gameStatBonus': FieldValue.delete(),
        'levelUpPending': FieldValue.delete(),
        'xpExploreLog': FieldValue.delete(),
      };
}
