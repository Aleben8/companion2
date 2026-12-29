import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../abilities.dart';
import '../gyms.dart';
import '../items.dart';
import '../mode.dart';
import '../constants.dart';
import '../table/tournament.dart';
import 'battle_service.dart';
import 'gym_service.dart';
import 'party_service.dart';
import 'shared_stream.dart';
import 'table_service.dart';

/// Il Torneo su Firestore (regole in lib/table/tournament.dart). Un solo documento, `Party/{codice}/tournament/current`:
/// ogni cambiamento è una transazione. Monete, PE, medaglie, borsa, abilità, PS, energie e status dell'Avventura non si
/// toccano mai: quello che serve sta tutto nel documento del torneo.
class TournamentService {
  static final _db = FirebaseFirestore.instance;
  static final _rnd = Random();
  static List<String> get _gymTypes => kTypeProfiles.keys.toList();

  static DocumentReference<Map<String, dynamic>> ref(String party) =>
      PartyService.party(party).collection('tournament').doc('current');

  static Stream<Map<String, dynamic>?> watch(String party) =>
      shared('tournament:$party', () => ref(party).snapshots().map((s) => s.data()));

  /// Cambia il torneo con [f] in transazione (null = niente da scrivere). Restituisce il torneo di dopo.
  static Future<Map<String, dynamic>?> _change(String party, Map<String, dynamic>? Function(Map<String, dynamic> t) f) =>
      _db.runTransaction<Map<String, dynamic>?>((tx) async {
        final t = (await tx.get(ref(party))).data();
        if (t == null) return null;
        final next = f(t);
        if (next != null) tx.set(ref(party), next);
        return next ?? t;
      });

  /// Il Master avvia un Torneo al posto dell'Avventura.
  static Future<void> start(String party) async {
    if (!kTableMode) throw Exception('Il Torneo si gioca solo al tavolo');
    final uids = [for (final d in (await PartyService.players(party).get()).docs) if (d.data()['absent'] != true) d.id];
    if (uids.length < kTourMinPlayers) throw Exception('Servono almeno $kTourMinPlayers giocatori');
    if (uids.length > kTourMaxPlayers) throw Exception('Al Torneo si gioca al massimo in $kTourMaxPlayers');
    for (final u in uids) {
      if (await TableService.activePokemon(u) == null) throw Exception('$u non ha ancora un personaggio');
    }
    final t = newTournament(uids, id: DateTime.now().millisecondsSinceEpoch, gymTypes: _gymTypes, rnd: _rnd);
    final batch = _db.batch();
    // della partita prima restano solo i dati dei giocatori: via eventi di zona, prove in attesa, scommesse e rumori
    for (final c in [
      TableService.eventsCol(party),
      for (final n in ['localsRequests', 'bets', 'noises']) PartyService.party(party).collection(n),
    ]) {
      for (final d in (await c.get()).docs) {
        batch.delete(d.reference);
      }
    }
    batch.set(
        PartyService.party(party),
        {'gameOver': FieldValue.delete(), 'councilOpen': FieldValue.delete(), 'councilDecided': FieldValue.delete()},
        SetOptions(merge: true));
    // started: false tiene spento tutto quello che è dell'Avventura (mappa, fasi, Gazzetta, Consiglio, eventi)
    batch.set(TableService.stateRef(party),
        {'started': false, 'gameType': kGameTournament, 'round': 0, 'startedAt': FieldValue.serverTimestamp()});
    // incontri e sfide dell'Avventura rimasti in sospeso: nel Torneo non devono aprire popup
    for (final u in uids) {
      batch.set(
          _db.collection('Users').doc(u),
          {
            for (final f in ['wildEncounter', 'spotted', 'priority', 'duelRequest', 'forcedBattle', 'ambush'])
              f: FieldValue.delete(),
          },
          SetOptions(merge: true));
    }
    batch.set(ref(party), t);
    await batch.commit();
  }

  /// Il Master passa all'incontro dopo (o alla finale). Chi è arrivato tardi entra adesso.
  static Future<void> nextRound(String party) async {
    final here = [for (final d in (await PartyService.players(party).get()).docs) if (d.data()['absent'] != true) d.id]..sort();
    final able = [for (final u in here) if (await TableService.activePokemon(u) != null) u];
    var blocked = false;
    await _change(party, (t) {
      final n = nextTourRound(t, arrivals: able, gymTypes: _gymTypes, rnd: _rnd);
      blocked = n == null;
      return n;
    });
    if (blocked) throw Exception('Prima devono finire tutte le lotte');
  }

  /// Il Master toglie un giocatore. Se stava lottando la lotta si chiude.
  static Future<void> remove(String party, String uid) async {
    await _db.runTransaction<void>((tx) async {
      final t = (await tx.get(ref(party))).data();
      if (t == null) return;
      final i = myMatchIndex(t, uid);
      final m = i < 0 ? null : tourMatches(t)[i];
      final id = m?['battleId'] as String?;
      final b = id == null || matchDone(m!) ? null : (await tx.get(BattleService.battleRef(id))).data();
      tx.set(ref(party), leaveTour(t, uid));
      if (b == null || b['status'] != 'in_progress') return;
      final mineA = (b['playerA'] as Map?)?['uid'] == uid;
      tx.update(BattleService.battleRef(id!), {
        'status': mineA ? 'playerB_win' : 'playerA_win',
        'winnerUid': (b[mineA ? 'playerB' : 'playerA'] as Map?)?['uid'],
        'processing': FieldValue.delete(),
        'last_turn_log': '$uid ha lasciato il torneo: la lotta è finita.',
      });
    });
  }

  /// [uid] rientra dal prossimo incontro, con le vittorie che aveva.
  static Future<void> comeBack(String party, String uid) => _change(party, (t) => returnToTour(t, uid));

  /// "Fine partita": il Master chiude il torneo con la classifica di adesso.
  static Future<void> finish(String party) => _change(party, (t) => t['status'] == 'done' ? null : finishTour(copyTour(t)));

  /// Pronostico prima della finale: chi vincerà (non i finalisti). Si cambia finché la finale non comincia.
  static Future<void> predict(String party, String uid, String who) async {
    String? why;
    await _change(party, (t0) {
      final t = copyTour(t0);
      final f = currentMatches(t).firstOrNull;
      if (t['status'] != 'final' || f == null) return null;
      if (fightersOf(f).contains(uid)) why = 'I finalisti non fanno pronostici';
      if (f['battleId'] != null) why = 'La finale è già cominciata';
      if (!fightersOf(f).contains(who)) why = 'Scegli uno dei due finalisti';
      if (why != null) return null;
      (t['predictions'] as Map)[uid] = who;
      return t;
    });
    if (why != null) throw Exception(why);
  }

  /// "Sono pronto". [ability]: attiva adesso l'abilità che si usa prima della lotta. Quando sono pronti tutti e due la
  /// lotta parte. Restituisce l'id della lotta, se è partita.
  static Future<String?> ready(String party, String uid, {bool ability = false}) async {
    final when = await _abilityWhen(uid);
    String? why;
    final t = await _change(party, (t0) {
      final t = copyTour(t0);
      final i = myMatchIndex(t, uid);
      if (i < 0) {
        why = 'In questo incontro non hai una lotta';
        return null;
      }
      final m = (t['matches'] as List)[i] as Map<String, dynamic>;
      if (matchDone(m) || m['battleId'] != null) return null;
      final use = ability && when == TourAbilityWhen.before && tourPlayer(t, uid)['abilityUsed'] != true;
      (m['ready'] as Map)[uid] = true;
      (m['pre'] as Map)[uid] = use;
      return t;
    });
    if (why != null) throw Exception(why);
    return t == null ? null : startReady(party, uid);
  }

  static Future<TourAbilityWhen> _abilityWhen(String uid) async =>
      tourAbilityOf('${(await _pokemon(uid)).$2['PkmTypePrim'] ?? ''}').$2;

  static Future<(String, Map<String, dynamic>)> _pokemon(String uid) async {
    final pk = await TableService.activePokemon(uid);
    final d = pk == null ? null : (await _db.collection('Users').doc(uid).collection('Pokemon').doc(pk).get()).data();
    if (pk == null || d == null) throw Exception('$uid non ha ancora un personaggio');
    return (pk, d);
  }

  /// Fa partire la lotta di [uid] se tutti e due sono pronti (anche se il telefono che doveva farlo si è chiuso).
  /// L'id è deciso dal torneo e la lotta si crea nella transazione: due telefoni insieme ne creano una sola.
  static Future<String?> startReady(String party, String uid) async {
    final t = (await ref(party).get()).data();
    if (t == null) return null;
    final i = myMatchIndex(t, uid);
    if (i < 0) return null;
    final m0 = tourMatches(t)[i];
    if (m0['battleId'] != null) return m0['battleId'] as String;
    if (matchDone(m0) || !allReady(m0)) return null;
    final data = <String, (String, Map<String, dynamic>, Map<String, Map<String, dynamic>>)>{};
    for (final u in fightersOf(m0)) {
      final (pk, d) = await _pokemon(u);
      data[u] = (pk, d, await BattleService.loadMoves(u, pk));
    }
    final leader = m0['npc'] == null ? null : await GymService.generateLeader('${m0['npc']}');
    final id = 'torneo-$party-${t['id']}-$i';
    return _db.runTransaction<String?>((tx) async {
      final cur = (await tx.get(ref(party))).data();
      if (cur == null || cur['id'] != t['id']) return null;
      final next = copyTour(cur);
      final m = (next['matches'] as List)[i] as Map<String, dynamic>;
      if (m['battleId'] != null) return m['battleId'] as String;
      if (matchDone(m) || !allReady(m) || !fightersOf(m).every(data.containsKey)) return null;
      final battle = tourBattle(next, m, data, leader: leader)..['party'] = party;
      m['battleId'] = id;
      for (final u in fightersOf(m)) {
        if ((m['pre'] as Map)[u] == true) (next['players'] as Map)[u]['abilityUsed'] = true;
      }
      tx.set(BattleService.battleRef(id), battle);
      tx.set(ref(party), next);
      return id;
    });
  }

  /// Il documento della lotta [m] (senza il party). [data]: uid → (Pokémon, dati, mosse).
  static Map<String, dynamic> tourBattle(Map<String, dynamic> t, Map<String, dynamic> m,
      Map<String, (String, Map<String, dynamic>, Map<String, Map<String, dynamic>>)> data,
      {Map<String, dynamic>? leader}) {
    final names = <String>[];
    (Map<String, dynamic>, List<String>) side(String u) {
      final d = data[u]!;
      final ab = tourAbilityOf('${d.$2['PkmTypePrim'] ?? ''}');
      final pre = (m['pre'] as Map?)?[u] == true && ab.$2 == TourAbilityWhen.before;
      if (pre) names.add('$u ha attivato ${abilityDef(ab.$1)?.name ?? ab.$1}.');
      return (
        BattleService.tourCombatant(u, d.$1, d.$2, d.$3, tourPlayer(t, u)),
        [if (ab.$2 == TourAbilityWhen.always || pre) ab.$1],
      );
    }

    final a = side('${m['a']}');
    final b = m['b'] is String ? side('${m['b']}') : (BattleService.tourGym(leader!), const <String>[]);
    final start = BattleService.applyStartMods(a.$1, b.$1, a.$2, b.$2);
    final fin = m['final'] == true;
    return {
      'status': 'in_progress',
      'turn_number': 0,
      'tournament': true,
      if (m['npc'] != null) ...{
        'npc': true,
        'gymName': 'Capopalestra di tipo ${m['npc']}',
        'gymType': m['npc'],
      },
      'distance': kFar,
      'playerA': a.$1,
      'playerB': b.$1,
      'last_turn_log': [
        '${fin ? 'Finale' : 'Incontro ${m['round']} di $kTourRounds'}: ${m['a']} contro '
            '${m['b'] ?? 'il capopalestra${leader?['trainer'] == null ? '' : ' ${leader!['trainer']}'}'}. '
            'Al massimo $kTourTurnLimit turni. Scegli la tua mossa.',
        ...names,
        ...start,
      ].join('\n'),
    };
  }

  /// In lotta: consuma uno strumento della borsa del torneo. false = non è una lotta del Torneo.
  static Future<bool> consumeInBattle(String battleId, String playerKey, String uid, ItemId item) async {
    final bref = BattleService.battleRef(battleId);
    final b0 = (await bref.get()).data();
    if (b0?['tournament'] != true) return false;
    final party = '${b0!['party']}';
    final ok = await _db.runTransaction<bool>((tx) async {
      final t = (await tx.get(ref(party))).data();
      if (t == null) return false;
      final next = copyTour(t);
      final p = (next['players'] as Map)[uid];
      final items = Map<String, dynamic>.from((p is Map ? p['items'] as Map? : null) ?? const {});
      final n = items[item.name];
      if (n is! num || n <= 0) return false;
      items[item.name] = n - 1;
      (p as Map)['items'] = items;
      tx.set(ref(party), next);
      tx.update(bref, {'$playerKey.bag': items});
      return true;
    });
    if (!ok) throw Exception('Non hai più ${itemDef(item).name}');
    return true;
  }

  /// L'abilità in lotta è usata per tutto il torneo.
  static Future<void> useAbility(String party, String uid) => _change(party, (t0) {
        final t = copyTour(t0);
        final p = (t['players'] as Map)[uid];
        if (p is! Map || p['abilityUsed'] == true) return null;
        p['abilityUsed'] = true;
        return t;
      });

  /// Lotta finita: il risultato va sul tabellone, una volta sola. Si può richiamare quando si vuole.
  static Future<void> recordBattle(String party, String battleId) async {
    final b = (await BattleService.battleRef(battleId).get()).data();
    if (b == null || b['status'] == 'in_progress' || b['winnerUid'] == null) return;
    final w = '${b['winnerUid']}';
    final winKey = (b['playerA'] as Map?)?['uid'] == w ? 'playerA' : 'playerB';
    final status = <String, Map<String, dynamic>?>{
      for (final k in ['playerA', 'playerB'])
        if ((b[k] as Map?)?['uid'] case final String u when !u.startsWith('gym:'))
          u: (b[k] as Map)['stato'] is Map ? Map<String, dynamic>.from((b[k] as Map)['stato'] as Map) : null,
    };
    await _change(party, (t) {
      final i = tourMatches(t).indexWhere((m) => m['battleId'] == battleId);
      return recordTourResult(t, i,
          winner: w.startsWith('gym:') ? kTourNpc : w, hpPct: hpPctOf(b[winKey] as Map?), status: status);
    });
  }

  /// Lotte finite ma non ancora sul tabellone (app chiusa a metà).
  static Future<void> heal(String party, Map<String, dynamic> t) async {
    for (final m in currentMatches(t)) {
      if (!matchDone(m) && m['battleId'] is String) await recordBattle(party, m['battleId'] as String);
    }
  }
}
