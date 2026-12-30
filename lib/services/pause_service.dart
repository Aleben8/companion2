import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../mode.dart';
import '../table/pause.dart';
import '../table/phases.dart';
import '../table/titles.dart';
import '../table/tournament.dart';
import 'ability_service.dart';
import 'battle_service.dart';
import 'council_service.dart';
import 'item_service.dart';
import 'party_service.dart';
import 'table_service.dart';
import 'title_service.dart';
import 'tournament_service.dart';

/// Pausa, presenza, cambio del Master e giocatori assenti (regole in lib/table/pause.dart).
class PauseService {
  static final _db = FirebaseFirestore.instance;
  static final _rnd = Random();

  // ------------------------------------------------------------- il blocco

  /// Da chiamare all'inizio di ogni azione di gioco: in pausa non parte niente. [uid]: chi agisce (se è assente no).
  static Future<void> check(String? party, [String? uid]) async {
    if (!kTableMode || party == null) return;
    final st = (await TableService.stateRef(party).get()).data();
    final why = uid == null ? (isPaused(st) ? kPausedText : null) : awayBlock(st, uid);
    if (why != null) throw Exception(why);
  }

  /// Come [check], per chi conosce solo il giocatore.
  static Future<void> checkUser(String uid) async {
    if (!kTableMode) return;
    await check(await PartyService.actualParty(uid), uid);
  }

  /// [target] è in gioco? (non si sfida chi è segnato come assente)
  static Future<void> assertHere(String party, String target) async {
    if (!kTableMode) return;
    if (isAway((await TableService.stateRef(party).get()).data(), target)) throw Exception('$target è assente');
  }

  static Future<bool> paused(String? party) async =>
      kTableMode && party != null && isPaused((await TableService.stateRef(party).get()).data());

  // ------------------------------------------------------------- pausa

  /// "Metti in pausa": chiunque, in qualsiasi momento. [by] null = la app.
  static Future<void> pause(String party, String? by) async {
    final err = await _db.runTransaction<String?>((tx) async {
      final st = (await tx.get(TableService.stateRef(party))).data();
      if (st == null || (st['started'] != true && !isTournament(st))) return 'Non c’è una partita in corso';
      if (isPaused(st)) return null;
      tx.update(TableService.stateRef(party), {
        'paused': {'by': by, 'at': DateTime.now().millisecondsSinceEpoch}
      });
      return null;
    });
    if (err != null) throw Exception(err);
  }

  /// "Riprendi": chiunque. I conti alla rovescia ripartono dal tempo che mancava.
  static Future<void> resume(String party) async {
    final open = [
      for (final d in (await TableService.localsRequests(party).get()).docs)
        if (d.data()['voters'] is List && d.data()['voteClosed'] != true) d.reference,
    ];
    await _db.runTransaction<void>((tx) async {
      final st = (await tx.get(TableService.stateRef(party))).data();
      if (!isPaused(st)) return;
      final at = ((st!['paused'] as Map)['at'] as num?)?.toInt();
      final now = DateTime.now().millisecondsSinceEpoch;
      final until = <DocumentReference<Map<String, dynamic>>, int>{};
      for (final r in open) {
        final v = (await tx.get(r)).data()?['voteUntil'];
        if (v is num && at != null) until[r] = shiftUntil(v.toInt(), pausedAt: at, now: now);
      }
      for (final e in until.entries) {
        tx.update(e.key, {'voteUntil': e.value});
      }
      tx.update(TableService.stateRef(party), {'paused': FieldValue.delete()});
    });
    await TableService.settlePhase(party); // se intanto avevano finito tutti la fase passa adesso
  }

  // ------------------------------------------------------------- presenza

  /// "Ci sono": per tutti i giocatori di questo telefono.
  static Future<void> touch(String party, Iterable<String> uids) async {
    for (final u in uids) {
      // update e non set: chi non è nel party non ci entra
      await PartyService.players(party).doc(u).update({'lastSeen': FieldValue.serverTimestamp()}).catchError((_) {});
    }
  }

  static DateTime? seenOf(Map<String, dynamic>? player) =>
      player?['lastSeen'] is Timestamp ? (player!['lastSeen'] as Timestamp).toDate() : null;

  // ------------------------------------------------------------- Master

  /// "Diventa Master": solo se il Master non è collegato da più di 3 minuti. Il documento del party fa da serratura:
  /// se lo premono in due, il Master è uno solo.
  static Future<void> becomeMaster(String party, String uid) async {
    await touch(party, [uid]);
    await _giveMaster(party, uid, (masters, me) {
      for (final m in masters) {
        if (!masterGone(seenOf(m), seenOf(me))) return 'Il Master è collegato';
      }
      return null;
    });
  }

  /// "Cedi il ruolo di Master" a [to].
  static Future<void> cedeMaster(String party, String from, String to) async {
    if (!await PartyService.isMaster(party, from)) throw Exception('Non sei il Master');
    await _giveMaster(party, to, (masters, _) => masters.any((m) => m['userId'] == from) ? null : 'Non sei più il Master');
  }

  static Future<void> _giveMaster(String party, String uid,
      String? Function(List<Map<String, dynamic>> masters, Map<String, dynamic>? me) block) async {
    final pref = PartyService.party(party), mref = PartyService.players(party).doc(uid);
    final before = (await pref.get()).data()?['masterChanges'];
    final olds = (await PartyService.players(party).where('isMaster', isEqualTo: true).get()).docs;
    final err = await _db.runTransaction<String?>((tx) async {
      final p = (await tx.get(pref)).data();
      if (p?['masterChanges'] != before) return 'Il Master è appena cambiato';
      final me = await tx.get(mref);
      if (!me.exists) return 'Non è nel party';
      if (me.data()?['isMaster'] == true) return null;
      final masters = <Map<String, dynamic>>[];
      for (final o in olds) {
        final d = (await tx.get(o.reference)).data();
        if (d?['isMaster'] == true) masters.add({...d!, 'userId': o.id});
      }
      final why = block(masters, me.data());
      if (why != null) return why;
      for (final o in olds) {
        tx.update(o.reference, {'isMaster': false});
      }
      tx.update(mref, {'isMaster': true});
      tx.set(pref, {'masterChanges': FieldValue.increment(1)}, SetOptions(merge: true));
      return null;
    });
    if (err != null) throw Exception(err);
    final others = [for (final d in (await PartyService.players(party).get()).docs) if (d.id != uid) d.id];
    await AbilityService.notice(party, others, '$uid è il nuovo Master');
    await AbilityService.notice(party, [uid], 'Ora sei il Master');
  }

  // ------------------------------------------------------------- assenti

  /// Il Master ([by]) segna [uid] come assente. Conserva tutto; la fase non lo aspetta più.
  static Future<void> setAbsent(String party, String uid, {required String by}) async {
    if (!await PartyService.isMaster(party, by)) throw Exception('Solo il Master può segnare gli assenti');
    await PartyService.players(party).doc(uid).update({'absent': true});
    final st = (await TableService.stateRef(party).get()).data();
    if (isTournament(st)) {
      await TournamentService.remove(party, uid); // "Chi va via"
      final t = (await TournamentService.ref(party).get()).data();
      if (t != null && t['status'] != 'done' && tourActive(t).length <= 1) await pause(party, null);
      return;
    }
    if (st?['started'] != true || isAway(st, uid)) {
      if (isComingBack(st, uid)) await TableService.putAbsent(party, uid);
      return;
    }
    // prima si toglie dalla partita (nessuno può più sfidarlo o aspettarlo), poi si chiude quello che aveva in sospeso
    await TableService.putAbsent(party, uid);
    await _step('lotta', () async {
      final fight = (st?['fighting'] as Map?)?[uid];
      if (fight is String) await BattleService.cancelBattle(fight, '$uid è assente: la lotta è annullata, senza vincitore.');
    });
    await _step('sfide', () => _clearPending(party, uid));
    await _step('prove', () => TableService.dropFromChecks(party, uid));
    await _step('Consiglio', () => CouncilService.dropVoter(party, uid));
    await _step('bersagli', () => _newTargets(party, uid));
    final after = (await TableService.stateRef(party).get()).data();
    if (phasePlayers(after).length <= 1) await pause(party, null);
  }

  /// Un passo che non riesce non deve lasciare a metà gli altri.
  static Future<void> _step(String what, Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      debugPrint('assente, $what: $e');
    }
  }

  /// Le sfide e gli incontri in sospeso di [uid], e le sfide che aveva fatto agli altri, si annullano.
  static Future<void> _clearPending(String party, String uid) async {
    await ItemService.userRef(uid).set({
      for (final f in ['duelRequest', 'forcedBattle', 'ambush', 'priority', 'wildEncounter', 'spotted']) f: FieldValue.delete(),
    }, SetOptions(merge: true));
    for (final p in (await PartyService.players(party).get()).docs) {
      if (p.id == uid) continue;
      final u = (await ItemService.userRef(p.id).get()).data();
      final off = <String, dynamic>{
        if ((u?['duelRequest'] as Map?)?['from'] == uid) 'duelRequest': FieldValue.delete(),
        if ((u?['ambush'] as Map?)?['target'] == uid) 'ambush': FieldValue.delete(),
        if ((u?['priority'] as Map?)?['target'] == uid) 'priority': FieldValue.delete(),
      };
      if (off.isNotEmpty) await ItemService.userRef(p.id).set(off, SetOptions(merge: true));
    }
  }

  /// "Trova e sconfiggi": chi cercava [uid] riceve subito un altro bersaglio, e lo tiene.
  static Future<void> _newTargets(String party, String uid) async {
    final st = (await TableService.stateRef(party).get()).data();
    final present = phasePlayers(st);
    for (final p in (await PartyService.players(party).get()).docs) {
      final targets = TitleService.huntOf(p.data());
      if (p.id == uid || !targets.contains(uid)) continue;
      final user = (await ItemService.userRef(p.id).get()).data();
      final beaten = [for (final b in (user?['pvpBeaten'] as List? ?? const [])) '$b'];
      final next = replaceHuntTarget(targets, uid, hunter: p.id, present: present, beaten: beaten, rnd: _rnd);
      if (next.contains(uid)) continue;
      await p.reference.update({'huntTargets': next});
      await AbilityService.notice(party, [p.id], 'Trova e sconfiggi: hai un nuovo bersaglio');
    }
  }

  /// "Riprendi a giocare" (lui, da qualsiasi telefono, o il Master per lui): rientra dalla fase dopo; nel Torneo dal
  /// prossimo incontro.
  static Future<void> setPresent(String party, String uid) async {
    await PartyService.players(party).doc(uid).update({'absent': FieldValue.delete()});
    final st = (await TableService.stateRef(party).get()).data();
    if (isTournament(st)) {
      await TournamentService.comeBack(party, uid);
    } else if (st?['started'] == true) {
      await TableService.takeBack(party, uid);
    }
  }
}
