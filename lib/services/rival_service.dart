import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';
import '../gyms.dart';
import '../table/hexmap.dart';
import '../table/levels.dart';
import '../table/phases.dart';
import '../table/rivals.dart';
import '../table/sectors.dart';
import '../table/zones.dart';
import 'ability_service.dart';
import 'battle_service.dart';
import 'gazette_service.dart';
import 'gym_service.dart';
import 'item_service.dart';
import 'party_service.dart';
import 'pause_service.dart';
import 'shared_stream.dart';
import 'table_service.dart';

/// I rivali NPC della partita in solitario (regole in lib/table/rivals.dart).
class RivalService {
  static final _rnd = Random();

  static CollectionReference<Map<String, dynamic>> col(String party) => PartyService.party(party).collection('rivals');

  /// Posizioni visibili: i rivali nella regione di [uid], con il motivo se adesso non si possono sfidare.
  static Future<List<({String uid, String? why})>> challengeables(String party, String uid) async {
    final st = (await TableService.stateRef(party).get()).data();
    final zone = ((await ItemService.userRef(uid).get()).data()?['pos'] as Map?)?['zone'];
    return [
      for (final d in (await col(party).get()).docs)
        if (zone != null && (d.data()['pos'] as Map?)?['zone'] == zone)
          (uid: d.id, why: resting(d.data(), _i(st?['round'], 1)) ? 'è al rifugio a curarsi' : null),
    ];
  }

  static Stream<QuerySnapshot<Map<String, dynamic>>> watch(String party) =>
      shared('rivals:$party', () => col(party).snapshots());

  static int _i(dynamic v, [int d = 0]) => v is num ? v.toInt() : d;

  /// Nuova partita: cancella i rivali di prima e, se [n] > 0, ne crea [n] (nel batch di startGame): nome, Pokémon di
  /// tipo a caso con i punti statistica di un giocatore, livello 1, in un esagono a caso fuori da Corteluce.
  /// Restituisce i nomi.
  static Future<List<String>> create(WriteBatch batch, String party,
      {required Set<String> inPlay, required HexMap? map, int n = kSoloRivals}) async {
    for (final d in (await col(party).get()).docs) {
      batch.delete(d.reference);
    }
    if (n <= 0) return const [];
    final names = ([...kRivalNames]..shuffle(_rnd)).take(n).toList();
    final types = kTypeProfiles.keys.toList();
    final taken = <String>{};
    for (final name in names) {
      final type = types[_rnd.nextInt(types.length)];
      final leader = await GymService.generateLeader(type, statPoints: kStatPointsTotal);
      leader['trainer'] = name;
      final at = map == null ? null : rivalStart(map, inPlay: inPlay, hub: kGuildZone, taken: taken, rnd: _rnd);
      if (at != null) taken.add('${at.zone}#${at.sector}');
      batch.set(col(party).doc(name), {
        'name': name,
        'type': type,
        'level': 1,
        'leader': leader,
        'pos': {'zone': at?.zone ?? kGuildZone, 'sector': at?.sector ?? 1},
        'restUntil': 0,
      });
    }
    return names;
  }

  /// Un rivale è al rifugio dopo una sconfitta (non si sfida e non sfida) fino alla fase `restUntil` compresa.
  static bool resting(Map<String, dynamic>? r, int round) => _i(r?['restUntil']) >= round;

  /// Cambio di fase: ogni rivale (se non è al rifugio) forse si sposta in un esagono vicino e lascia una traccia; a ogni
  /// nuovo giorno sale di livello (+2 a una statistica). Poi chi si trova nello stesso settore del giocatore lo sfida.
  static Future<void> onNewPhase(String party, int round) async {
    final st = (await TableService.stateRef(party).get()).data();
    if (!isSolo(st)) return;
    await TableService.loadLayout(party);
    final map = TableLayout.hexMap;
    final inPlay = TableService.biomesOf(st) ?? {for (final z in kZones) z.id};
    final events = await TableService.activeEvents(party);
    final newDay = round > 1 && dayOf(round) != dayOf(round - 1);
    for (final d in (await col(party).get()).docs) {
      final r = d.data();
      final patch = <String, dynamic>{};
      if (newDay && _i(r['level'], 1) < kRivalMaxLevel) {
        final leader = Map<String, dynamic>.from(r['leader'] as Map);
        final open = [for (final s in kBattleStats) if (_i(leader[s]) < kStatMax) s];
        if (open.isNotEmpty) {
          final s = open[_rnd.nextInt(open.length)];
          leader[s] = min(kStatMax, _i(leader[s]) + kRivalLevelStat);
        }
        patch['leader'] = leader;
        patch['level'] = _i(r['level'], 1) + 1;
      }
      final pos = r['pos'] as Map?;
      if (map != null && pos != null && !resting(r, round)) {
        final zone = '${pos['zone']}';
        final sector = _i(pos['sector'], 1);
        final blocked = <String>{
          for (final z in inPlay)
            for (final s in TableService.blockedSectors(events, z)) '$z#$s',
        };
        final next = rivalStep(map, zone, sector, inPlay: inPlay, blocked: blocked, rnd: _rnd);
        if (next != null) {
          patch['pos'] = {'zone': next.zone, 'sector': next.sector};
          if (next.zone != zone) await GazetteService.countEntry(party, next.zone); // Gazzetta: Traffico
          // la traccia, come quella di un giocatore che si sposta
          if (!openPositions(st)) await PartyService.party(party).collection('traces').add({
            'uid': r['name'] ?? d.id,
            'npc': true,
            'kind': 'move',
            'fromZone': zone,
            'fromSector': sector,
            'zone': next.zone,
            'sector': next.sector,
            'strength': traceStrength(TableLayout.typeOf(next.zone, next.sector)),
            'round': round,
            'at': FieldValue.serverTimestamp(),
          });
        }
      }
      if (patch.isNotEmpty) await d.reference.set(patch, SetOptions(merge: true));
    }
    for (final p in (await PartyService.players(party).get()).docs) {
      await meet(party, p.id);
    }
  }

  /// Un rivale nello stesso settore di [uid] lo sfida sempre (popup: accetta o evita perdendo un'azione).
  /// Non se [uid] sta lottando, è in un incontro, ha già una sfida in sospeso, è al rifugio o è fermo per una sconfitta.
  /// Restituisce il messaggio per [uid] (null se non succede nulla).
  static Future<String?> meet(String party, String uid) async {
    final st = (await TableService.stateRef(party).get()).data();
    if (!isSolo(st)) return null;
    final u = (await ItemService.userRef(uid).get()).data();
    final pos = u?['pos'] as Map?;
    if (pos == null) return null;
    final round = _i(st?['round'], 1);
    if (isFighting(st, uid) || defeatedUntil(u, round)) return null;
    if (u?['duelRequest'] is Map || u?['wildEncounter'] is Map || u?['spotted'] is Map) return null;
    if (ItemService.isActive(u?['pvpRestUntil'])) return null; // posizioni visibili: la pausa dopo una sconfitta
    await TableService.loadLayout(party);
    final zone = '${pos['zone']}';
    final sector = _i(pos['sector']);
    if (TableLayout.typeOf(zone, sector) == SectorType.rifugio) return null; // nei rifugi non si lotta
    for (final d in (await col(party).get()).docs) {
      final r = d.data();
      final rp = r['pos'] as Map?;
      if (rp?['zone'] != zone || _i(rp?['sector']) != sector || resting(r, round)) continue;
      final name = '${r['name'] ?? d.id}';
      await ItemService.userRef(uid).set({
        'duelRequest': {'from': name, 'npc': true, 'zone': zone, 'sector': sector, 'round': round}
      }, SetOptions(merge: true));
      await AbilityService.notice(party, [uid], '⚔️ Il rivale $name è nel tuo settore e ti sfida: accetta o evitala');
      return 'Qui c’è il rivale $name: ti sfida!';
    }
    return null;
  }

  /// Sfida un rivale: nel tuo settore, o in tutta la regione ([region], come "Sfida un giocatore della regione").
  /// Costa [kRegionChallengeCost] azione anche se non lo trovi. Se c'è la lotta parte subito (i rivali accettano sempre),
  /// da Lontano. Restituisce l'id della lotta (o null) e il messaggio.
  static Future<({String? battleId, String msg})> challenge(String party, String uid, String name,
      {bool region = false}) async {
    await PauseService.check(party, uid);
    final st = (await TableService.stateRef(party).get()).data();
    final me = (await ItemService.userRef(uid).get()).data();
    if (me?['wildEncounter'] is Map || me?['spotted'] is Map) throw Exception('Prima risolvi quello che ti è successo');
    final why = actBlock(state: st, user: me, uid: uid, kind: ActKind.challenge);
    if (why != null) throw Exception(why);
    await ItemService.assertCanFight(uid);
    await TableService.assertNotInRefuge(uid);
    final pos = me?['pos'] as Map?;
    if (pos == null) throw Exception('Non sei ancora sulla mappa');
    final r = (await col(party).doc(name).get()).data();
    if (openPositions(st)) {
      // si vede dov'è: si paga solo se la sfida parte
      final rp = r?['pos'] as Map?;
      if (r == null || rp?['zone'] != pos['zone']) throw Exception('$name non è nella tua regione');
      if (resting(r, _i(st?['round'], 1))) throw Exception('$name è al rifugio a curarsi');
    }
    await TableService.spendAction(party, uid, kind: ActKind.challenge);
    final rp = r?['pos'] as Map?;
    final here = rp?['zone'] == pos['zone'] && (region || _i(rp?['sector']) == _i(pos['sector']));
    final where = region ? zoneSpec('${pos['zone']}').name : 'questo settore';
    if (r == null || !here) return (battleId: null, msg: 'Hai cercato $name in $where, ma non l’hai trovato.');
    if (resting(r, _i(st?['round'], 1))) {
      return (battleId: null, msg: '$name è in $where, ma è al rifugio a curarsi: riprova più tardi.');
    }
    return (battleId: await startBattle(party, uid, name), msg: 'Hai trovato $name: la lotta è iniziata!');
  }

  /// Risposta alla sfida di un rivale: [accept] = la lotta parte subito (l'id); altrimenti perdi [kDuelDeclineCost] azione.
  static Future<String?> answer(String party, String uid, Map r, {required bool accept}) async {
    await ItemService.userRef(uid).set({'duelRequest': FieldValue.delete()}, SetOptions(merge: true));
    if (!accept) {
      await TableService.loseActions(party, uid, kDuelDeclineCost);
      return null;
    }
    return startBattle(party, uid, '${r['from']}');
  }

  /// La lotta contro il rivale [name], da Lontano, come contro un giocatore.
  static Future<String> startBattle(String party, String uid, String name) async {
    final r = (await col(party).doc(name).get()).data();
    if (r == null) throw Exception('Il rivale $name non c’è più');
    final pk = await TableService.activePokemon(uid);
    if (pk == null) throw Exception('Nessun Pokémon');
    return BattleService.createGymBattle(
      party: party,
      gymId: 'rival-$name',
      gym: {'name': 'Rivale $name', 'type': r['type'], 'leader': r['leader']},
      uid: uid,
      pk: pk,
      extra: {'rival': name, 'rivalLevel': _i(r['level'], 1)},
    );
  }

  /// Fine della lotta: il rivale sconfitto va al rifugio della sua regione e per [kRivalRestPhases] fase non si sfida.
  static Future<void> onDefeated(String party, String name) async {
    final ref = col(party).doc(name);
    final r = (await ref.get()).data();
    if (r == null) return;
    await TableService.loadLayout(party);
    final round = _i((await TableService.stateRef(party).get()).data()?['round'], 1);
    final zone = '${(r['pos'] as Map?)?['zone'] ?? kGuildZone}';
    final refuge = TableLayout.firstOf(zone, SectorType.rifugio);
    await ref.set({
      'restUntil': round + kRivalRestPhases,
      if (refuge != null) 'pos': {'zone': zone, 'sector': refuge},
    }, SetOptions(merge: true));
  }
}
