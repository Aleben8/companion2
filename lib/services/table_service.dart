import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../abilities.dart';
import '../items.dart';
import '../mode.dart';
import '../progress.dart';
import '../constants.dart';
import '../families.dart';
import '../table/council.dart';
import '../table/events.dart';
import '../table/hexmap.dart';
import '../table/levels.dart';
import '../table/pause.dart';
import '../table/phases.dart';
import '../table/rivals.dart';
import '../table/sectors.dart';
import '../table/signs.dart';
import '../table/type_chart.dart';
import '../table/titles.dart';
import '../table/tournament.dart';
import '../table/victory.dart';
import '../table/votes.dart';
import '../gyms.dart';
import '../table/zones.dart';
import 'ability_service.dart';
import 'battle_service.dart';
import 'companion_service.dart';
import 'gazette_service.dart';
import 'gym_service.dart';
import 'item_service.dart';
import 'live_service.dart';
import 'noise_service.dart';
import 'party_service.dart';
import 'pause_service.dart';
import 'progress_service.dart';
import 'rival_service.dart';
import 'shared_stream.dart';
import 'search_service.dart';
import 'title_service.dart';
import 'tournament_service.dart';

/// Esito di [TableService.routeTo].
enum MoveRoute { direct, passage, ticket }

/// Dove si trova chi chiede ai locali e che tipo di settore è (per la CD).
class LocalsCheck {
  final String uid;
  final String place;
  final SectorType? type;
  final String zone;
  const LocalsCheck(this.uid, this.place, this.type, [this.zone = '']);
  int get cdModifier => type?.localsCdModifier ?? 0;
}

/// Partita a zone: turni, azioni, posizione per zona/settore ed eventi di zona.
/// La stessa partita si gioca anche dal vivo (vedi [LiveService]): niente turni, il giro avanza
/// da solo ogni N minuti e la posizione arriva dal GPS.
///
/// Firestore:
///   Party/{codice}/table/state        -> { started, round (= fase del giorno), actions, phaseActions, lastUid,
///                                          (turni) order[], idx, actionsPerTurn, actionsLeft }
///   Party/{codice}/zoneEvents/{id}    -> { defId, zone, name, status, announceRound, startRound, endRound,
///                                          blocked[], claimedBy[], legendary, leader?, legendaryName?, defeatedBy? }
///   Party/{codice}/traps/{id}         -> { ownerUid, zone, sector, active }
///   Party/{codice}/events/{id}        -> { type:'spotted' | 'notice', uid, to, zone, sector, text, at }
///   Users/{uid}.pos                   -> { zone, sector }      (posizione dichiarata)
///   Users/{uid}.trappedSkip           -> turni da saltare per una Trappola
///   Users/{uid}.actionPenalty         -> azioni perse al prossimo turno (es. eruzione)
class TableService {
  static final _db = FirebaseFirestore.instance;
  static final _rnd = Random();

  static DocumentReference<Map<String, dynamic>> stateRef(String party) =>
      PartyService.party(party).collection('table').doc('state');
  static CollectionReference<Map<String, dynamic>> eventsCol(String party) =>
      PartyService.party(party).collection('zoneEvents');
  static CollectionReference<Map<String, dynamic>> trapsCol(String party) =>
      PartyService.party(party).collection('traps');

  // condivisi: un solo ascolto per party (vedi shared_stream.dart)
  static Stream<Map<String, dynamic>?> watchState(String party) =>
      shared('state:$party', () => stateRef(party).snapshots().map((s) => s.data()));
  static Stream<QuerySnapshot<Map<String, dynamic>>> watchEvents(String party) =>
      shared('zoneEvents:$party', () => eventsCol(party).snapshots());

  static int _i(dynamic v, [int d = 0]) => v is num ? v.toInt() : d;

  // ------------------------------------------------------------ database

  /// In un Firestore nuovo la collezione "Tipi" è vuota: la riempie con la tabella dei tipi.
  static Future<void> seedTypesIfMissing() async {
    final any = await _db.collection('Tipi').limit(1).get();
    if (any.docs.isNotEmpty) return;
    final batch = _db.batch();
    kTypeWeak.forEach((t, weak) {
      batch.set(_db.collection('Tipi').doc(t), {
        'Debolezze': weak,
        'Resistenze': kTypeResist[t] ?? [],
        'altStatus': '',
        'altStatusName': '',
      });
    });
    await batch.commit();
  }

  // ------------------------------------------------------------- partita

  /// Avvia (o riavvia) la partita nella modalità corrente del party.
  /// Tavolo: ordine dei turni casuale, tutti nell'Hub. Dal vivo: parte l'orologio dei giri e
  /// la posizione arriva dal GPS (servono tutte le zone posizionate sulla mappa).
  /// In entrambi i casi gli eventi di zona vengono pianificati.
  /// Al tavolo [biomes] sono le zone in gioco scelte dal Master (l'Hub c'è sempre; null = estrazione
  /// automatica) e i settori sono quelli impostati per il party.
  /// [actionsPerPlayer]: al tavolo senza turni, quante azioni ha ogni giocatore in una fase del giorno.
  /// [winWays]: vie della vittoria in gioco (null = tutte); [winBadges] / [winCatches]: medaglie e catture che servono
  /// (null = la proposta: zone in gioco − 2, al massimo 4; vedi lib/table/victory.dart).
  /// [level]: il livello di gioco al tavolo (lib/table/levels.dart); decide obiettivi e posizioni visibili.
  static Future<void> startGame(String party,
      {bool manualEvents = false,
      List<String>? biomes,
      int? actionsPerPlayer,
      List<String>? winWays,
      int? winBadges,
      int? winCatches,
      int? gameDays,
      GameLevel level = GameLevel.completo}) async {
    final live = !kTableMode;
    final open = !live && level.openPositions; // posizioni visibili a tutti
    final players = await PartyService.players(party).get();
    // al tavolo si può giocare da soli: partita in solitario con i rivali NPC (lib/table/rivals.dart)
    final solo = !live && players.docs.length == 1;
    if (players.docs.length < (live ? 2 : 1)) throw Exception('Servono almeno 2 giocatori nel party');
    if (!live && players.docs.length > kMaxTablePlayers) {
      throw Exception('Al tavolo si gioca al massimo in $kMaxTablePlayers');
    }
    List<String>? inPlay;
    Map<String, List<SectorType>>? sectors;
    HexMap? hex; // al tavolo: la mappa a esagoni (quella del Master o la proposta) decide i collegamenti
    if (!live) {
      inPlay = {'hub', ...(biomes ?? drawBiomes(players.docs.length + (solo ? kSoloRivals : 0)))}.toList();
      sectors = await partySectors(party);
      TableLayout.sectors = sectors;
      TableLayout.biomes = inPlay.toSet();
      hex = hexMapFor(await partyHexMap(party), sectors, inPlay);
      TableLayout.hexMap = hex;
    }
    if (live) {
      final miss = LiveService.missing(await LiveService.zones(party));
      if (miss.isNotEmpty) {
        throw Exception('Posiziona prima tutte le zone sulla mappa (mancano: ${miss.map((z) => z.name).join(', ')})');
      }
    }
    await seedTypesIfMissing();
    final order = players.docs.map((d) => d.id).toList()..shuffle(_rnd);
    final per = order.length.isOdd ? kActionsOdd : kActionsEven;
    final links = hex?.links ?? await partyLinks(party);
    final minutes = await roundMinutes(party);

    final batch = _db.batch();
    for (final d in (await eventsCol(party).get()).docs) {
      batch.delete(d.reference);
    }
    // capipalestra del tavolo: uno per zona in gioco, nuovi a ogni partita
    for (final d in (await zoneGyms(party).get()).docs) {
      batch.delete(d.reference);
    }
    if (inPlay != null) {
      for (final z in inPlay) {
        final g = kZoneGyms[z];
        if (g == null) continue;
        final spec = zoneSpec(z);
        batch.set(zoneGyms(party).doc(z), {
          'zone': z,
          'place': g.place,
          'name': 'Capopalestra · ${g.place}',
          'type': spec.type,
          'leader': await GymService.generateLeader(spec.type),
        });
      }
    }
    // il Campione alla Gilda (via delle Palestre, solo dal vivo: al tavolo ci sono i titoli): nuovo a ogni partita
    if (live) {
      final types = kTypeProfiles.keys.toList();
      batch.set(championRef(party), {
        'name': 'Campione · La Gilda',
        'type': types[_rnd.nextInt(types.length)],
        'leader': await GymService.generateLeader(types[_rnd.nextInt(types.length)],
            champion: true, statPoints: kChampionStatPoints),
      });
    }
    // partita in solitario: i rivali NPC (nuovi a ogni partita; senza solitario si cancellano quelli di prima)
    final rivals = live
        ? const <String>[]
        : await RivalService.create(batch, party, inPlay: inPlay!.toSet(), map: hex, n: solo ? kSoloRivals : 0);
    for (final d in (await trapsCol(party).get()).docs) {
      batch.delete(d.reference);
    }
    for (final name in ['alarms', 'traces', 'trades', 'localsRequests', 'sectorEffects', 'bets', 'dropped', 'gazette', 'chronicle', 'council', 'battleMarks']) {
      for (final d in (await PartyService.party(party).collection(name).get()).docs) {
        batch.delete(d.reference);
      }
    }
    // niente fine partita, voto aperto del Consiglio della Gilda né esito della partita di prima
    batch.set(
        PartyService.party(party),
        {'gameOver': FieldValue.delete(), 'councilOpen': FieldValue.delete(), 'councilDecided': FieldValue.delete()},
        SetOptions(merge: true));
    batch.delete(TournamentService.ref(party)); // una partita nuova cancella il Torneo
    batch.set(stateRef(party), {
      'started': true,
      'gameType': kGameAdventure,
      'round': 1,
      // fasi del giorno (tavolo senza turni): azioni del gruppo, azioni per fase, chi ha agito per ultimo
      'actions': 0,
      // azioni a testa per fase: la fase cambia quando tutti le hanno usate (used/lost per giocatore)
      'actionsPerPlayer': (actionsPerPlayer ?? kDefaultActionsPerPlayer).clamp(kMinActionsPerPlayer, kMaxActionsPerPlayer),
      'used': <String, int>{},
      'lost': <String, int>{},
      'lostNext': <String, int>{},
      'done': <String, bool>{},
      'fighting': <String, String>{},
      'fightCarry': <String>[],
      'priorityPairs': <String>[],
      // vie della vittoria (vie-della-vittoria.md): quali sono in gioco e quante medaglie / catture servono
      'winWays': winWays ?? [for (final w in kWinWays) w.id],
      'winBadges': winBadges ?? suggestedWinThreshold(inPlay?.length ?? kZones.length),
      'winCatches': winCatches ?? suggestedWinThreshold(inPlay?.length ?? kZones.length),
      // titoli segreti (pilot-2.md): al tavolo sostituiscono le vie della vittoria; la durata è indicativa
      // (la partita la chiude il Master con "Fine partita")
      // (nel livello Base non se ne assegnano: contano le medaglie)
      'titleMode': !live,
      if (!live) 'level': level.name,
      'solo': solo,
      'rivals': rivals,
      'gameDays': live ? null : (gameDays ?? kDefaultGameDays),
      'lastUid': null,
      'order': order,
      'idx': 0,
      'actionsPerTurn': per,
      'actionsLeft': per,
      'eventMode': manualEvents ? 'manual' : 'auto',
      'zoneEntries': <String, int>{}, // Gazzetta: ingressi per regione nel giorno (il Traffico)
      'links': links.toList(),
      'roundMinutes': minutes,
      'roundStartedAt': Timestamp.now(),
      'startedAt': FieldValue.serverTimestamp(),
      if (inPlay != null) 'biomes': inPlay,
      if (sectors != null) 'sectors': TableLayout.encode(sectors),
      if (hex != null) 'hexMap': hex.toJson(),
    });
    if (!live) TitleService.assign(batch, party, order, rivals: rivals, level: level);
    if (!live) await NoiseService.clear(batch, party); // rumori delle lotte della partita prima
    for (final uid in order) {
      // borsa: come un personaggio appena creato (la dotazione di partenza, Prisma compresi). mergeFields sostituisce
      // tutta la mappa: con merge semplice gli strumenti della partita prima resterebbero
      batch.set(ItemService.userRef(uid), {'inventory': ItemService.startingInventory(open: open)}, SetOptions(mergeFields: ['inventory']));
      batch.set(
        ItemService.userRef(uid),
        {
          // dal vivo la posizione la scrive il GPS appena entri in una zona
          'pos': live ? FieldValue.delete() : {'zone': kGuildZone, 'sector': TableLayout.guildSector()}, // tutti partono dalla Gilda
          'busyUntil': FieldValue.delete(),
          'searchReadyAt': FieldValue.delete(),
          'wildEncounter': FieldValue.delete(),
          'spotted': FieldValue.delete(),
          'trainerSeen': FieldValue.delete(),
          'defeatFrom': FieldValue.delete(),
          'ticketReturn': FieldValue.delete(),
          'lastKind': FieldValue.delete(),
          'waitUntilAction': FieldValue.delete(),
          'zoneMoves': FieldValue.delete(),
          'freeAction': FieldValue.delete(),
          'bargainUntil': FieldValue.delete(),
          'zoneSince': 1, // tutti partono dall'Hub alla prima fase
          'moveDiscount': FieldValue.delete(),
          'refugeRound': FieldValue.delete(),
          'localsInfo': FieldValue.delete(),
          'sectorSign': FieldValue.delete(), // segni nel settore: niente frase né fatti già visti della partita di prima
          'signsSeen': FieldValue.delete(),
          'trappedSkip': 0,
          'actionPenalty': 0,
          // effetti di partite precedenti (i giri ripartono da 1)
          'repellentUntil': FieldValue.delete(),
          'koUntil': FieldValue.delete(),
          'trappedUntil': FieldValue.delete(),
          'fleeBlocks': FieldValue.delete(),
          'stealthUntil': FieldValue.delete(),
          'lensUntil': FieldValue.delete(),
          'shield': FieldValue.delete(),
          'coins': kStartingCoins,
          // abilità: badge della partita (lo storico `badges` resta) e stato delle abilità del Pokémon
          'gameBadges': FieldValue.delete(),
          // vie della vittoria: catture, giocatori battuti, sfide finali già annunciate
          'catches': FieldValue.delete(),
          'pvpBeaten': FieldValue.delete(),
          'finalUnlocked': FieldValue.delete(),
          'myLegendary': FieldValue.delete(),
          'gameLevel': FieldValue.delete(), // livello della partita (copia di quello sul Pokémon)
          'forcedBattle': FieldValue.delete(),
          'duelRequest': FieldValue.delete(),
          'ambush': FieldValue.delete(),
          'pvpRestUntil': FieldValue.delete(), // posizioni visibili: la pausa dopo una sconfitta
          // contatori dei titoli
          ...TitleService.resetUserFields(),
        },
        SetOptions(merge: true),
      );
      final pk = await AbilityService.pokemonRef(uid);
      if (pk != null) {
        // l'abilità iniziale (scelta alla creazione) si riceve a ogni nuova partita
        final start = (await pk.get()).data()?['startAbility'];
        batch.set(
            pk,
            {
              ...AbilityService.resetFields(),
              if (start is String) 'abilities': [start],
              // come un personaggio appena creato: PV ed energie piene, niente status della partita prima
              'currentHp': FieldValue.delete(),
              'currentEnergy': FieldValue.delete(),
              'currentStatus': FieldValue.delete(),
            },
            SetOptions(merge: true));
        // catture della partita precedente (e le loro abilità) ripartono da zero
        for (final c in (await CompanionService.catchesOf(pk).get()).docs) {
          batch.delete(c.reference);
        }
      }
    }
    // voti delle prove (prove-voto-timer.md 1.3): 6 👍 e 3 👎 a testa
    for (final d in players.docs) {
      batch.set(
          d.reference,
          {
            'votesUp': kVotesStartUp,
            'votesDown': kVotesStartDown,
            'votesRefill': 0,
            'absent': FieldValue.delete(), // una partita nuova comincia con tutti
          },
          SetOptions(merge: true));
    }
    if (!manualEvents) {
      // con i titoli il leggendario compare almeno 2 volte (Cacciatore di leggende)
      for (final e in _schedule(legendaries: live || level == GameLevel.base ? 1 : kTitleLegendaries)) {
        batch.set(eventsCol(party).doc(), e);
      }
    }
    await batch.commit();
    TableClock.round = 1;
    TableClock.state = (await stateRef(party).get()).data(); // il livello vale da subito
    if (open) {
      for (final s in await AbilityService.openSwaps(party)) {
        await AbilityService.notice(party, [s.uid],
            '✨ Le posizioni sono visibili: in questa partita la tua abilità ${s.from} diventa ${s.to}');
      }
    }
    if (!live) await GazetteService.publish(party, 1); // la prima Gazzetta, all'alba del primo giorno
  }

  /// Eventi disponibili nella modalità corrente: dal vivo niente treno/traghetto
  /// (ci si sposta a piedi, i collegamenti tra zone non ci sono); al tavolo solo nei biomi in gioco.
  static List<ZoneEventDef> get availableEvents =>
      [for (final d in kZoneEventDefs) if ((kTableMode || !d.passage) && TableLayout.inPlay(d.zone)) d];

  /// Zone dove può comparire il leggendario: biomi in gioco (non l'Hub) con un settore impervio;
  /// se nessuno ne ha, uno qualsiasi dei biomi in gioco.
  static List<String> legendaryZones() {
    final biomes = [for (final z in TableLayout.zonesInPlay) if (z.id != 'hub') z.id];
    final rough = [for (final z in biomes) if (TableLayout.firstOf(z, SectorType.impervio) != null) z];
    if (!kTableMode) return biomes;
    return rough.isNotEmpty ? rough : (biomes.isNotEmpty ? biomes : [for (final z in kZones) if (z.id != 'hub') z.id]);
  }

  /// Sceglie a caso gli eventi e i giri in cui partono.
  static List<Map<String, dynamic>> _schedule({int base = 1, int legendaries = 1}) {
    final pool = [...availableEvents]..shuffle(_rnd);
    final chosen = pool.take(kEventsPerGame).toList();
    final defs = [...chosen, for (var i = 0; i < legendaries; i++) kLegendaryDef];
    final starts = [for (var i = 0; i < defs.length; i++) kFirstEventRound - 1 + base + i * kEventGap]..shuffle(_rnd);
    final out = <Map<String, dynamic>>[];
    final legendaryIn = legendaryZones();
    for (var i = 0; i < defs.length; i++) {
      final d = defs[i];
      final start = starts[i];
      final zone = d.legendary ? legendaryIn[_rnd.nextInt(legendaryIn.length)] : d.zone;
      out.add({
        'defId': d.id,
        'zone': zone,
        'name': d.name,
        'status': 'scheduled',
        'announceRound': start - 1,
        'startRound': start,
        'endRound': start + d.duration - 1,
        'blocked': <int>[],
        'claimedBy': <String>[],
        'legendary': d.legendary,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    return out;
  }

  // ------------------------------------------------------- biomi in gioco

  /// Estrazione dei biomi: l'Hub c'è sempre, poi giocatori + 1 biomi a caso tra gli altri 7.
  static List<String> drawBiomes(int players) {
    final others = [for (final z in kZones) if (z.id != 'hub') z.id]..shuffle(_rnd);
    return ['hub', ...others.take(min(others.length, players + 1))];
  }

  /// Biomi della partita dallo stato (null = tutte le zone, es. partite avviate prima dei biomi).
  static Set<String>? biomesOf(Map<String, dynamic>? state) {
    final raw = state?['biomes'];
    return raw is List ? {'hub', ...raw.map((e) => '$e')} : null;
  }

  /// Biomi che l'Hub NON riesce a raggiungere a piedi con i collegamenti (solo tra biomi in gioco).
  static List<String> unreachableBiomes(Set<String> biomes, Set<String> links) {
    final seen = <String>{'hub'};
    final todo = ['hub'];
    while (todo.isNotEmpty) {
      final z = todo.removeLast();
      for (final o in biomes) {
        if (!seen.contains(o) && links.contains(linkKey(z, o))) {
          seen.add(o);
          todo.add(o);
        }
      }
    }
    return [for (final b in biomes) if (!seen.contains(b)) b];
  }

  // ------------------------------------------------------------- settori

  /// Settori scelti dal Master per il party (se non li ha cambiati, la proposta di [kDefaultSectors]).
  static Future<Map<String, List<SectorType>>> partySectors(String party) async =>
      TableLayout.parse((await PartyService.party(party).get()).data()?['sectorTypes']);

  /// Settori in uso: quelli della partita se è avviata, altrimenti quelli del party.
  static Map<String, List<SectorType>> sectorsOf(Map<String, dynamic>? state, Map<String, dynamic>? partyDoc) =>
      state?['started'] == true && state?['sectors'] is Map
          ? TableLayout.parse(state!['sectors'])
          : TableLayout.parse(partyDoc?['sectorTypes']);

  /// Ricarica settori e biomi della partita (per i servizi che non passano dall'interfaccia).
  static Future<Map<String, dynamic>?> loadLayout(String party) async {
    final st = (await stateRef(party).get()).data();
    final p = (await PartyService.party(party).get()).data();
    TableClock.state = st; // livello e posizioni visibili (levels.dart)
    TableLayout.sectors = sectorsOf(st, p);
    TableLayout.biomes = st?['started'] == true ? biomesOf(st) : null;
    TableLayout.hexMap = st?['started'] == true ? hexMapOf(st) : null;
    return st;
  }

  /// Il Master salva tipo e numero dei settori: valgono dalla prossima partita e, se è in corso, subito.
  /// Se una zona ha meno settori di prima, posizioni, tracce, trappole e allarmi
  /// che stavano nei settori spariti finiscono nell'ultimo settore rimasto.
  static Future<void> setSectorTypes(String party, Map<String, List<SectorType>> sectors) async {
    final enc = TableLayout.encode(sectors);
    await PartyService.party(party).set({'sectorTypes': enc}, SetOptions(merge: true));
    final st = (await stateRef(party).get()).data();
    final before = sectorsOf(st, null);
    if (st == null || st['started'] != true) return;
    final hex = hexMapOf(st);
    final newHex = hex == null ? null : normalizeHexMap(hex, sectors, biomesOf(st) ?? {for (final z in kZones) z.id});
    await stateRef(party).update({
      'sectors': enc,
      if (newHex != null) 'hexMap': newHex.toJson(),
      if (newHex != null) 'links': newHex.links.toList(),
    });
    TableLayout.sectors = sectors;
    if (newHex != null) TableLayout.hexMap = newHex;
    final shrunk = <String, int>{
      for (final e in sectors.entries)
        if ((before[e.key]?.length ?? 0) > e.value.length) e.key: e.value.length,
    };
    if (shrunk.isEmpty) return;
    final batch = _db.batch();
    // sottocollezioni con { zone, sector }
    for (final name in ['traces', 'traps', 'sectorEffects']) {
      for (final d in (await PartyService.party(party).collection(name).get()).docs) {
        final z = d.data()['zone'], s = _i(d.data()['sector']);
        final max = shrunk[z];
        if (max != null && s > max) batch.update(d.reference, {'sector': max});
        final fz = d.data()['fromZone'], fs = _i(d.data()['fromSector']);
        final fmax = shrunk[fz];
        if (fmax != null && fs > fmax) batch.update(d.reference, {'fromSector': fmax});
      }
    }
    for (final p in (await PartyService.players(party).get()).docs) {
      final u = (await ItemService.userRef(p.id).get()).data();
      final pos = u?['pos'];
      final max = pos is Map ? shrunk[pos['zone']] : null;
      if (max != null && _i(pos['sector']) > max) batch.update(ItemService.userRef(p.id), {'pos.sector': max});
    }
    // settori bloccati dagli eventi in corso
    for (final d in (await eventsCol(party).get()).docs) {
      final e = d.data();
      final max = shrunk[e['zone']];
      if (max == null) continue;
      final blocked = [for (final b in (e['blocked'] as List? ?? [])) if (_i(b) <= max) _i(b)];
      batch.update(d.reference, {
        'blocked': blocked,
        if (e['sector'] != null && _i(e['sector']) > max) 'sector': max,
      });
    }
    await batch.commit();
  }

  // ------------------------------------------------- mappa a esagoni (lib/table/hexmap.dart)

  /// Mappa a esagoni della partita (dallo stato); null nelle partite iniziate prima della mappa.
  static HexMap? hexMapOf(Map<String, dynamic>? state) => HexMap.parse(state?['hexMap']);

  /// Mappa scelta dal Master per il party (null = la proposta della app).
  static Future<HexMap?> partyHexMap(String party) async =>
      HexMap.parse((await PartyService.party(party).get()).data()?['hexMap']);

  /// La mappa per una partita con quei settori e quelle regioni: quella del Master (adattata) o la proposta.
  static HexMap hexMapFor(HexMap? chosen, Map<String, List<SectorType>> sectors, Iterable<String> zones) =>
      chosen == null || chosen.cells.isEmpty ? generateHexMap(sectors, zones) : normalizeHexMap(chosen, sectors, zones);

  /// Il Master salva la mappa (null = torna alla proposta): vale dalla prossima partita e, se è in corso, subito.
  static Future<void> setHexMap(String party, HexMap? map) async {
    await PartyService.party(party).set({'hexMap': map?.toJson() ?? FieldValue.delete()}, SetOptions(merge: true));
    final st = (await stateRef(party).get()).data();
    if (st == null || st['started'] != true || !kTableMode) return;
    final sectors = sectorsOf(st, null);
    final hex = hexMapFor(map, sectors, biomesOf(st) ?? {for (final z in kZones) z.id});
    await stateRef(party).update({'hexMap': hex.toJson(), 'links': hex.links.toList()});
    TableLayout.hexMap = hex;
  }

  // ------------------------------------------------- collegamenti tra zone

  static String linkKey(String a, String b) => ([a, b]..sort()).join('|');

  static Set<String> get defaultLinks => {for (final l in kDefaultLinks) linkKey(l[0], l[1])};

  /// Collegamenti scelti dal Master per il party (se non ne ha scelti, la proposta di [kDefaultLinks]).
  static Future<Set<String>> partyLinks(String party) async {
    final raw = (await PartyService.party(party).get()).data()?['zoneLinks'];
    return raw is List ? raw.map((e) => e.toString()).toSet() : defaultLinks;
  }

  /// Collegamenti in uso nella partita (dallo stato; altrimenti la proposta).
  static Set<String> linksOf(Map<String, dynamic>? state) {
    final hex = hexMapOf(state);
    if (hex != null) return hex.links; // mappa a esagoni: collegate le regioni che si toccano
    final raw = state?['links'];
    return raw is List ? raw.map((e) => e.toString()).toSet() : defaultLinks;
  }

  /// Il Master salva i collegamenti: valgono dalla prossima partita e, se la partita è in corso, subito.
  static Future<void> setLinks(String party, Set<String> links) async {
    final list = links.toList()..sort();
    await PartyService.party(party).set({'zoneLinks': list}, SetOptions(merge: true));
    final st = (await stateRef(party).get()).data();
    if (st != null && st['started'] == true) await stateRef(party).update({'links': list});
  }

  // ------------------------------------------------------ modalità e orologio

  /// Il Master cambia modalità (anche a partita in corso). Lo stato si adatta:
  ///  - verso il live: l'orologio riparte dal giro corrente, trappole e azioni perse diventano attese;
  ///  - verso il tavolo: se manca, si crea l'ordine dei turni; chi non è in una zona torna all'Hub.
  static Future<void> switchMode(String party, String mode) async {
    // AppMode.current lo aggiorna ModeService quando arriva il cambio (così la home si ricostruisce)
    await PartyService.setMode(party, mode);
    final st = (await stateRef(party).get()).data();
    if (st == null || st['started'] != true) return;
    final players = (await PartyService.players(party).get()).docs.map((d) => d.id).toList();
    final batch = _db.batch();
    if (mode == kModeLive) {
      batch.update(stateRef(party), {
        'roundMinutes': _i(st['roundMinutes'], await roundMinutes(party)),
        'roundStartedAt': Timestamp.now(),
      });
      // treno e traghetto non servono a piedi
      for (final d in (await eventsCol(party).get()).docs) {
        final e = d.data();
        if (e['status'] != 'ended' && eventDef(e['defId'] as String).passage) batch.update(d.reference, {'status': 'ended'});
      }
      for (final uid in players) {
        final u = (await ItemService.userRef(uid).get()).data() ?? {};
        final skip = _i(u['trappedSkip']), pen = _i(u['actionPenalty']);
        batch.set(
            ItemService.userRef(uid),
            {
              'trappedSkip': 0,
              'actionPenalty': 0,
              if (skip > 0) 'trappedUntil': Timestamp.fromDate(DateTime.now().add(const Duration(minutes: kTrapPenaltyMinutes))),
              if (pen > 0) ...LiveService.addBusy(u, pen * kLivePenaltyMinutes),
            },
            SetOptions(merge: true));
      }
    } else {
      final order = st['order'] is List ? List<String>.from(st['order'] as List) : <String>[];
      order.removeWhere((p) => !players.contains(p));
      for (final p in players) {
        if (!order.contains(p)) order.add(p);
      }
      if (st['order'] is! List) order.shuffle(_rnd);
      final per = order.length.isOdd ? kActionsOdd : kActionsEven;
      batch.update(stateRef(party), {
        'order': order,
        'idx': _i(st['idx']) < order.length ? _i(st['idx']) : 0,
        'actionsPerTurn': per,
        if (st['actionsLeft'] == null || st['order'] is! List) 'actionsLeft': per,
      });
      for (final uid in players) {
        final u = (await ItemService.userRef(uid).get()).data() ?? {};
        if (u['pos'] is! Map) {
          batch.set(ItemService.userRef(uid), {'pos': {'zone': kGuildZone, 'sector': TableLayout.guildSector()}}, SetOptions(merge: true));
        }
      }
    }
    await batch.commit();
  }

  /// Durata di un giro dal vivo, scelta dal Master.
  static Future<int> roundMinutes(String party) async {
    final v = (await PartyService.party(party).get()).data()?['roundMinutes'];
    return v is num && v > 0 ? v.toInt() : kDefaultRoundMinutes;
  }

  /// Il Master cambia la durata del giro: vale subito (se la partita è in corso) e per le prossime.
  static Future<void> setRoundMinutes(String party, int minutes) async {
    await PartyService.party(party).set({'roundMinutes': minutes}, SetOptions(merge: true));
    final st = (await stateRef(party).get()).data();
    if (st != null && st['started'] == true) await stateRef(party).update({'roundMinutes': minutes});
  }

  /// Quando parte il prossimo giro dal vivo (null se l'orologio non c'è).
  static DateTime? nextRoundAt(Map<String, dynamic>? st) {
    final at = st?['roundStartedAt'];
    if (at is! Timestamp) return null;
    return at.toDate().add(Duration(minutes: _i(st!['roundMinutes'], kDefaultRoundMinutes)));
  }

  /// Dal vivo: se il giro è scaduto lo fa avanzare (una transazione, quindi lo fa un solo telefono)
  /// e aggiorna gli eventi di zona. Restituisce il nuovo giro, o null se non è cambiato.
  static Future<int?> tickLive(String party) async {
    final ref = stateRef(party);
    final round = await _db.runTransaction<int?>((tx) async {
      final s = (await tx.get(ref)).data();
      if (s == null || s['started'] != true) return null;
      final at = s['roundStartedAt'];
      if (at is! Timestamp) {
        tx.update(ref, {'roundStartedAt': Timestamp.now()});
        return null;
      }
      final mins = _i(s['roundMinutes'], kDefaultRoundMinutes);
      final n = DateTime.now().difference(at.toDate()).inSeconds ~/ (mins * 60);
      if (n <= 0) return null;
      final r = _i(s['round'], 1) + n;
      tx.update(ref, {
        'round': r,
        'roundStartedAt': Timestamp.fromDate(at.toDate().add(Duration(minutes: mins * n))),
      });
      return r;
    });
    if (round == null) return null;
    final before = TableClock.round;
    TableClock.round = round;
    await advanceEvents(party, round);
    await _guildRollCall(party, round);
    // Fotosintesi: +2 PS a ogni nuovo giro (anche dal vivo)
    final passed = (before > 0 && round > before) ? round - before : 1;
    for (final p in (await PartyService.players(party).get()).docs) {
      for (var i = 0; i < passed && i < 4; i++) {
        await AbilityService.photosynthesis(p.id);
      }
    }
    return round;
  }

  /// Dal vivo: il GPS ha cambiato zona/settore. Entrare in una zona con bufera/eruzione costa un'attesa.
  static Future<void> updateLivePos(String uid, Map<String, dynamic>? pos, {String? party}) async {
    final ref = ItemService.userRef(uid);
    final me = (await ref.get()).data();
    final cur = me?['pos'] as Map?;
    if (cur?['zone'] == pos?['zone'] && _i(cur?['sector']) == _i(pos?['sector'])) return;
    final update = <String, dynamic>{'pos': pos ?? FieldValue.delete()};
    final zone = pos?['zone'] as String?;
    if (party != null && zone != null) {
      // eventi (bufera, eruzione) entrando nella zona e abilità degli altri (Fiammata, Gelata): un'attesa
      final mob = await AbilityService.mobility(party, uid, me);
      final extra = moveCost(await activeEvents(party), cur?['zone'] as String?, zone, mob: mob, sector: _i(pos!['sector'])) -
          kMoveActionCost;
      if (extra > 0) update.addAll(LiveService.addBusy(me, extra * kLiveEnterWaitMinutes));
    }
    await ref.set(update, SetOptions(merge: true));
    // PE dell'esplorazione dal vivo: entrare in un'altra zona, una volta per zona al giorno
    if (zone != null && cur?['zone'] != zone) await ProgressService.addXp(uid, kXpExploreQ, exploreKey: 'zone:$zone');
    if (party != null && zone != null) {
      await AbilityService.onEnter(
          party: party, uid: uid, fromZone: cur?['zone'] as String?, zone: zone, sector: _i(pos!['sector']));
    }
  }

  /// Come si va da [from] a [to]: stessa zona o collegamento diretto (a piedi, settore di arrivo libero),
  /// passaggio di un evento (treno/traghetto) o solo con un Biglietto. Treno, traghetto e Biglietto
  /// partono solo da un settore di passaggio e arrivano nel settore di passaggio della zona (vedi [moveTo]).
  /// Con [fromSector] e [sector]: dal tuo settore di passaggio il passaggio di QUALSIASI altra regione si
  /// raggiunge con Biglietto, treno o traghetto, anche se la regione tocca la tua ma a piedi da lì non ci arrivi.
  static MoveRoute routeTo(Map<String, dynamic>? state, List<Map<String, dynamic>> events, String? from, String to,
      {int? fromSector, int? sector}) {
    if (from == null || from == to) return MoveRoute.direct;
    MoveRoute travel() {
      for (final e in events) {
        if (e['status'] == 'active' && e['zone'] == from && eventDef(e['defId'] as String).passage) {
          return MoveRoute.passage;
        }
      }
      return MoveRoute.ticket;
    }

    if (linksOf(state).contains(linkKey(from, to))) {
      if (fromSector != null &&
          sector != null &&
          TableLayout.typeOf(from, fromSector) == SectorType.passaggio &&
          sector == arrivalSector(to) &&
          arrivalBlock(from, to, sector, fromSector: fromSector) != null) {
        return travel();
      }
      return MoveRoute.direct;
    }
    return travel();
  }

  // ------------------------------------------------------ eventi: auto / manuale

  /// Giro da cui un evento annunciato a mano "aspetta" il Master (non parte da solo).
  static const int kManualStart = 9999;

  static bool isManual(Map<String, dynamic>? state) => state?['eventMode'] == 'manual';

  /// Il Master passa da eventi automatici a manuali (e viceversa) durante la partita.
  /// Auto: pianifica nuovi eventi a partire dal giro corrente. Manuale: toglie quelli non ancora annunciati.
  /// Gli eventi già in corso restano.
  static Future<void> setEventMode(String party, {required bool manual}) async {
    final st = (await stateRef(party).get()).data();
    if (st == null || st['started'] != true) throw Exception('La partita non è iniziata');
    final round = _i(st['round'], 1);
    final batch = _db.batch();
    var legendKept = 0; // leggendari già comparsi (o in corso) che restano
    for (final d in (await eventsCol(party).get()).docs) {
      final status = d.data()['status'];
      if (status == 'scheduled' || (!manual && status == 'announced')) {
        batch.delete(d.reference);
      } else if (d.data()['legendary'] == true) {
        legendKept++;
      }
    }
    if (!manual) {
      // con i titoli il leggendario deve comparire almeno kTitleLegendaries volte in tutta la partita
      final legends = TitleService.active(st) && !isBase(st) ? max(0, kTitleLegendaries - legendKept) : 1;
      for (final e in _schedule(base: round, legendaries: legends)) {
        batch.set(eventsCol(party).doc(), e);
      }
    }
    batch.update(stateRef(party), {'eventMode': manual ? 'manual' : 'auto'});
    await batch.commit();
  }

  /// Manuale: il Master inserisce l'evento della carta pescata. [zone] serve solo per il leggendario.
  /// Con [activateNow] l'evento parte subito, altrimenti viene solo annunciato.
  static Future<void> createManualEvent(String party, String defId,
      {String? zone, required bool activateNow}) async {
    await PauseService.check(party);
    final st = (await stateRef(party).get()).data();
    if (st == null || st['started'] != true) throw Exception('La partita non è iniziata');
    final def = eventDef(defId);
    final z = def.legendary ? zone : def.zone;
    if (z == null || z.isEmpty) throw Exception('Scegli la zona');
    final round = _i(st['round'], 1);
    final ref = eventsCol(party).doc();
    await ref.set({
      'defId': def.id,
      'zone': z,
      'name': def.name,
      'status': 'announced',
      'announceRound': round,
      'startRound': kManualStart,
      'endRound': kManualStart + def.duration - 1,
      'blocked': <int>[],
      'claimedBy': <String>[],
      'legendary': def.legendary,
      'manual': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (activateNow) await activateEvent(party, ref.id);
  }

  /// Manuale: fa partire un evento annunciato (applica subito i suoi effetti).
  static Future<void> activateEvent(String party, String eventId) async {
    await PauseService.check(party);
    final st = (await stateRef(party).get()).data();
    final round = _i(st?['round'], 1);
    final ref = eventsCol(party).doc(eventId);
    final e = (await ref.get()).data();
    if (e == null) throw Exception('Evento non trovato');
    if (e['status'] == 'active') throw Exception('L’evento è già in corso');
    final def = eventDef(e['defId'] as String);
    await ref.update({'startRound': round, 'endRound': round + def.duration - 1});
    await _activate(party, await ref.get());
    // lo stato resta in sincronia con il giro corrente
    TableClock.round = round;
  }

  /// Manuale: chiude subito un evento (in corso o annunciato).
  static Future<void> endEvent(String party, String eventId) =>
      eventsCol(party).doc(eventId).update({'status': 'ended'});

  // -------------------------------------------------------------- turni

  static void _checkTurn(Map<String, dynamic>? s, String uid) {
    if (s == null || s['started'] != true) throw Exception('La partita non è ancora iniziata');
    final order = List<String>.from(s['order'] as List);
    if (order[_i(s['idx'])] != uid) throw Exception('Non è il tuo turno');
  }

  /// Consuma [cost] azioni (ed eventualmente sposta la pedina).
  ///  - Fasi del giorno ([kTableTurns] = false): controlla le regole di [actBlock] per il tipo di
  ///    azione [kind], aggiunge [cost] alle azioni del gruppo e, se si completa una fase, la fa avanzare.
  ///  - Turni: solo il giocatore di turno, con le azioni rimaste.
  static Future<void> _spend(String party, String uid, int cost, {Map<String, dynamic>? setPos, String kind = ActKind.move}) async {
    final ref = stateRef(party);
    if (kTableTurns) {
      return _db.runTransaction<void>((tx) async {
        final s = (await tx.get(ref)).data();
        _checkTurn(s, uid);
        final left = _i(s!['actionsLeft']);
        if (left < cost) throw Exception('Azioni insufficienti: servono $cost, ne hai $left');
        tx.update(ref, {'actionsLeft': left - cost});
        if (setPos != null) {
          tx.set(ItemService.userRef(uid), {'pos': setPos}, SetOptions(merge: true));
        }
      });
    }
    // controlli prima della transazione: sul web un errore lanciato lì dentro arriva illeggibile
    {
      final s0 = (await ref.get()).data();
      final u0 = (await ItemService.userRef(uid).get()).data();
      final why = actBlock(state: s0, user: u0, uid: uid, kind: kind);
      if (why != null) throw Exception(why);
      final left = actionsLeft(s0, uid);
      if (kind != ActKind.forced && s0?['order'] is List && left < cost) {
        throw Exception('Servono $cost azioni: in questa fase te ne ${left == 1 ? 'resta 1' : 'restano $left'}');
      }
    }
    var from = 0, to = 0;
    final err = await _db.runTransaction<String?>((tx) async {
      final s = (await tx.get(ref)).data();
      final uref = ItemService.userRef(uid);
      final u = (await tx.get(uref)).data();
      final why = actBlock(state: s, user: u, uid: uid, kind: kind);
      if (why != null) return why;
      final left = actionsLeft(s, uid);
      if (kind != ActKind.forced && s!['order'] is List && left < cost) return 'Non hai abbastanza azioni in questa fase';
      final used = {for (final e in ((s!['used'] as Map?) ?? const {}).entries) '${e.key}': _i(e.value)};
      // reazioni obbligate senza azioni rimaste: si perdono nella fase dopo (contano nel limite delle azioni perse)
      final take = kind == ActKind.forced ? min(cost, left) : cost;
      used[uid] = (used[uid] ?? 0) + take;
      var next = <String, dynamic>{...s, 'used': used};
      if (cost > take) {
        final l = loseIn(next, uid, cost - take);
        next = {...next, 'lost': l.lost, 'lostNext': l.lostNext};
      }
      from = _i(s['round'], 1);
      final settled = s['order'] is List ? settle(next).patch : {'used': used};
      to = _i(settled['round'], from);
      tx.update(ref, {
        'actions': _i(s['actions']) + cost,
        'lastUid': uid,
        ...settled, // contiene anche `lost` / `lostNext` aggiornati
      });
      tx.set(
        uref,
        {
          if (setPos != null) 'pos': setPos,
          if (kind != ActKind.forced) 'lastKind': kind,
          if (kind != ActKind.forced) 'freeAction': FieldValue.delete(),
          if (kind != ActKind.forced) 'priority': FieldValue.delete(), // la priorità vale per una sola azione
          if (kind == ActKind.zone) 'zoneMoves': FieldValue.arrayUnion([from]),
          if (kind == ActKind.zone) 'zoneSince': from, // capipalestra: serve restare una fase intera
        },
        SetOptions(merge: true),
      );
      return null;
    });
    if (err != null) throw Exception(err);
    for (var r = from + 1; r <= to; r++) {
      await _newPhase(party, r);
    }
  }

  // ------------------------------------------------------ sfida nella regione (pilot-2.md 6.2)

  /// [uid] sfida [target] se è nella sua stessa regione: costa [kRegionChallengeCost] azione anche se non lo trova (chi
  /// ha il Cristallo di fumo attivo non si trova). Non nei rifugi. [target] può accettare (la lotta parte da Lontano)
  /// o evitarla perdendo [kDuelDeclineCost] azione. Restituisce il messaggio per chi sfida.
  static Future<String> challengeInRegion(String party, String uid, String target) async {
    await PauseService.check(party, uid);
    if (target == uid) throw Exception('Non puoi sfidare te stesso');
    final st = (await stateRef(party).get()).data();
    final me = (await ItemService.userRef(uid).get()).data();
    if (me?['wildEncounter'] is Map || me?['spotted'] is Map) throw Exception('Prima risolvi quello che ti è successo');
    final why = actBlock(state: st, user: me, uid: uid, kind: ActKind.challenge);
    if (why != null) throw Exception(why);
    await ItemService.assertCanFight(uid);
    await assertNotInRefuge(uid);
    if (await AbilityService.hasPersonal(party, Ab.ibernazione, uid)) throw Exception('Sei in Ibernazione: non puoi sfidare');
    final pos = me?['pos'] as Map?;
    if (pos == null) throw Exception('Non sei ancora sulla mappa');
    if (councilIs(st, Council.tregua, zone: '${pos['zone']}')) {
      throw Exception('Oggi a ${zoneSpec('${pos['zone']}').name} c’è la tregua del Consiglio: niente sfide tra giocatori');
    }
    final region = zoneSpec('${pos['zone']}').name;
    final t = (await ItemService.userRef(target).get()).data();
    if (openPositions(st)) {
      // si vede dov'è: l'azione si paga solo se la sfida parte
      if ((t?['pos'] as Map?)?['zone'] != pos['zone']) throw Exception('$target non è più in $region');
      final no = await _challengeBlock(party, st, uid, target, t);
      if (no != null) throw Exception('$target: $no');
    }
    await _spend(party, uid, kRegionChallengeCost, kind: ActKind.challenge);
    if (openPositions(st)) {
      await ItemService.userRef(target).set({
        'duelRequest': {'from': uid, 'zone': pos['zone'], 'round': _i(st?['round'])}
      }, SetOptions(merge: true));
      await AbilityService.notice(party, [target], '⚔️ $uid ti sfida: accetta o evitala');
      return 'Sfida inviata a $target: aspetta la sua risposta.';
    }
    final tpos = t?['pos'] as Map?;
    if (ItemService.isActive(t?['repellentUntil']) || tpos?['zone'] != pos['zone']) {
      return 'Hai cercato $target in $region, ma non l’hai trovato.';
    }
    if ((st?['fighting'] as Map?)?[target] != null) return '$target è in $region, ma sta già lottando.';
    if (t?['duelRequest'] is Map) return '$target è in $region, ma ha già una sfida in sospeso.';
    try {
      await AbilityService.assertCanChallenge(party, uid, target);
    } catch (e) {
      return '$target è in $region, ma ora non può lottare: ${'$e'.replaceFirst('Exception: ', '')}';
    }
    await ItemService.userRef(target).set({
      'duelRequest': {'from': uid, 'zone': pos['zone'], 'round': _i(st?['round'])}
    }, SetOptions(merge: true));
    await AbilityService.notice(party, [target], '⚔️ $uid è nella tua regione e ti sfida: accetta o evitala');
    return 'Hai trovato $target in $region: la sfida è inviata, aspetta la sua risposta.';
  }

  /// Posizioni visibili: perché [target] (con i dati [t]) non si può sfidare adesso (null = si può).
  static Future<String?> _challengeBlock(
      String party, Map<String, dynamic>? st, String uid, String target, Map<String, dynamic>? t) async {
    final pos = t?['pos'] as Map?;
    if (pos != null && TableLayout.typeOf('${pos['zone']}', _i(pos['sector'])) == SectorType.rifugio) return 'è al rifugio';
    if (ItemService.isActive(t?['repellentUntil'])) return 'è protetto dal Cristallo di fumo';
    if (ItemService.isActive(t?['pvpRestUntil'])) return 'ha appena perso: riposa fino alla fine della prossima fase';
    if ((st?['fighting'] as Map?)?[target] != null) return 'sta già lottando';
    if (t?['duelRequest'] is Map) return 'ha già una sfida in sospeso';
    if (t?['wildEncounter'] is Map) return 'è alle prese con un selvatico';
    try {
      await AbilityService.assertCanChallenge(party, uid, target);
      return null;
    } catch (e) {
      return '$e'.replaceFirst('Exception: ', '');
    }
  }

  /// Posizioni visibili: gli altri giocatori nella regione di [uid], con il motivo se adesso non si possono sfidare.
  static Future<List<({String uid, String? why})>> challengeables(String party, String uid) async {
    final st = await loadLayout(party);
    final zone = ((await ItemService.userRef(uid).get()).data()?['pos'] as Map?)?['zone'];
    final out = <({String uid, String? why})>[];
    for (final p in (await PartyService.players(party).get()).docs) {
      if (p.id == uid || zone == null) continue;
      final t = (await ItemService.userRef(p.id).get()).data();
      if ((t?['pos'] as Map?)?['zone'] != zone) continue;
      out.add((uid: p.id, why: await _challengeBlock(party, st, uid, p.id, t)));
    }
    return out;
  }

  /// Risposta alla sfida nella regione. [accept]: la lotta parte subito, da Lontano (restituisce l'id della lotta);
  /// altrimenti chi è sfidato perde [kDuelDeclineCost] azione.
  static Future<String?> answerDuel(String party, String uid, {required bool accept}) async {
    await PauseService.check(party, uid);
    final ref = ItemService.userRef(uid);
    // in transazione: con due telefoni la risposta vale una volta sola
    final r = await _db.runTransaction<Map?>((tx) async {
      final d = (await tx.get(ref)).data()?['duelRequest'];
      if (d is Map) tx.update(ref, {'duelRequest': FieldValue.delete()});
      return d is Map ? d : null;
    });
    if (r == null) throw Exception('La sfida non c’è più');
    if (r['npc'] == true) return RivalService.answer(party, uid, r, accept: accept); // un rivale NPC (solitario)
    final from = '${r['from']}';
    if (!accept) {
      await loseActions(party, uid, kDuelDeclineCost);
      await AbilityService.notice(party, [from], '$uid ha evitato la tua sfida: perde $kDuelDeclineCost azione');
      return null;
    }
    final fpos = (await ItemService.userRef(from).get()).data()?['pos'] as Map?;
    final mpos = (await ref.get()).data()?['pos'] as Map?;
    if (fpos?['zone'] != mpos?['zone']) throw Exception('$from non è più nella tua regione');
    await AbilityService.assertCanChallenge(party, from, uid);
    final id = await BattleService.createForcedBattle(party: party, uid: from, target: uid, distance: kFar);
    await ItemService.userRef(from).set({'forcedBattle': {'id': id, 'by': uid, 'accepted': true}}, SetOptions(merge: true));
    await AbilityService.notice(party, [from], '⚔️ $uid ha accettato la tua sfida: la lotta è iniziata');
    return id;
  }

  // ------------------------------------------------------- Appello della Gilda (pilot-2.md 5)

  /// Una volta al giorno, in una fase a caso, le spille mostrano a tutti la regione di ogni giocatore (non il settore);
  /// chi ha il Cristallo di fumo attivo risulta "Nascosto". Il piano del giorno sta in `appelloPlan` ({day, round}),
  /// l'ultimo appello in `appello` ({round, regions}) sullo stato del tavolo; la spilla lampeggia con `appelloEvent`.
  static Future<void> _guildRollCall(String party, int round) async {
    final st = (await stateRef(party).get()).data();
    if (st == null || st['started'] != true) return;
    final day = dayOf(round);
    var plan = st['appelloPlan'] as Map?;
    if (plan == null || _i(plan['day']) != day) {
      final last = day * kPhaseNames.length; // ultima fase del giorno
      final pick = round + _rnd.nextInt(max(1, last - round + 1));
      plan = {'day': day, 'round': pick};
      await stateRef(party).set({'appelloPlan': plan}, SetOptions(merge: true));
    }
    if (_i(plan['round']) != round) return;
    await councilRollCall(party, round);
  }

  /// L'appello: la regione di ogni giocatore (Appello della Gilda dal vivo, Appello generale del Consiglio al tavolo).
  static Future<void> councilRollCall(String party, int round) async {
    if (kOpenPositions) return; // posizioni visibili: l'appello non serve
    final regions = <String, String>{};
    for (final p in (await PartyService.players(party).get()).docs) {
      final u = (await ItemService.userRef(p.id).get()).data();
      final z = (u?['pos'] as Map?)?['zone'];
      regions[p.id] = ItemService.isActive(u?['repellentUntil'])
          ? 'Nascosto'
          : (z == null ? 'Non ancora sulla mappa' : zoneSpec('$z').name);
    }
    await stateRef(party).set({'appello': {'round': round, 'regions': regions}}, SetOptions(merge: true));
    await PartyService.party(party).set({'appelloEvent': {'round': round}}, SetOptions(merge: true));
  }

  /// Cambio di fase del giorno: eventi (annunci, inizi, fine) e riposo nei rifugi.
  static Future<void> _newPhase(String party, int round) async {
    TableClock.round = round;
    await advanceEvents(party, round);
    for (final p in (await PartyService.players(party).get()).docs) {
      await _refugeRest(party, p.id);
      await AbilityService.photosynthesis(p.id);
    }
    // assenti: le azioni di questa fase diventano "Riposati"
    final ast = (await stateRef(party).get()).data();
    for (final u in restingAway(ast)) {
      await _restFor(u, actionsLeft(ast, u), round);
    }
    await RivalService.onNewPhase(party, round); // solitario: i rivali si spostano, crescono e ti sfidano
    // Consiglio della Gilda: Guaritori in viaggio (a ogni nuova fase) e Appello generale (nel pomeriggio). All'alba
    // l'effetto di ieri non vale più (councilEffect guarda il giorno).
    final cst = (await stateRef(party).get()).data();
    if (councilIs(cst, Council.guaritori)) {
      for (final p in (await PartyService.players(party).get()).docs) {
        await AbilityService.heal(p.id, kCouncilHeal);
      }
    }
    if (councilIs(cst, Council.appello) && phaseIndex(round) == kCouncilRollCallPhase) await councilRollCall(party, round);
    // all'alba di ogni giorno esce la Gazzetta di Zenitia
    if (dayOf(round) != dayOf(round - 1)) await GazetteService.publish(party, round);
  }

  /// [uid] perde [n] azioni (Trappola, eventi, Spavento, sconfitta): contano come usate in questa fase e, se non bastano
  /// quelle rimaste, nella prossima; al massimo [kMaxLostPerPhase] per fase (le altre si scartano). Se così tutti hanno
  /// finito, la fase passa.
  static Future<void> loseActions(String party, String uid, int n) async {
    if (n <= 0) return;
    await _phaseTx(party, (s) {
      if (isAway(s, uid)) return null; // assente: Trappole ed effetti non lo toccano
      final l = loseIn(s, uid, n);
      return {'lost': l.lost, 'lostNext': l.lostNext};
    });
  }

  /// Cambia lo stato della fase con [change] (dentro una transazione), poi vede se la fase passa.
  static Future<void> _phaseTx(String party, Map<String, dynamic>? Function(Map<String, dynamic> s) change) async {
    final ref = stateRef(party);
    var from = 0, to = 0;
    await _db.runTransaction<void>((tx) async {
      final s = (await tx.get(ref)).data();
      if (s == null || s['started'] != true || kTableTurns) return;
      final c = change(s);
      if (c == null) return;
      final next = {...s, ...c};
      from = _i(s['round'], 1);
      final settled = s['order'] is List ? settle(next).patch : const <String, dynamic>{};
      to = _i(settled['round'], from);
      tx.update(ref, {...c, ...settled});
    });
    for (var r = from + 1; r <= to; r++) {
      await _newPhase(party, r);
    }
  }

  /// Guarda se la fase può passare (dopo una pausa).
  static Future<void> settlePhase(String party) => _phaseTx(party, (_) => const {});

  /// [uid] è assente: le azioni che gli restano in questa fase diventano "Riposati".
  static Future<void> putAbsent(String party, String uid) async {
    var rest = 0, round = 1;
    await _phaseTx(party, (s) {
      final was = isAway(s, uid);
      rest = was || hasConcluded(s, uid) ? 0 : actionsLeft(s, uid);
      round = _i(s['round'], 1);
      return {
        'absent': {...((s['absent'] as Map?) ?? const {}), uid: true},
      };
    });
    await _restFor(uid, rest, round);
  }

  /// [uid] riprende: rientra dalla fase dopo.
  static Future<void> takeBack(String party, String uid) =>
      _phaseTx(party, (s) => isAway(s, uid) ? {'absent': absentAfterReturn(s, uid)} : null);

  /// [uid] è assente: la sua prova in sospeso si annulla, i suoi voti non si aspettano, un altro approva al suo posto.
  static Future<void> dropFromChecks(String party, String uid) async {
    for (final d in (await localsRequests(party).get()).docs) {
      final r0 = d.data();
      if (r0['uid'] == uid) {
        await d.reference.delete();
        continue;
      }
      final approver = r0['approver'] == uid ? await _pickApprover(party, '${r0['uid']}') : null;
      await _db.runTransaction<void>((tx) async {
        final r = (await tx.get(d.reference)).data();
        if (r == null) return;
        final voters = [for (final v in (r['voters'] as List? ?? const [])) if (v != uid) '$v'];
        final votes = r['votes'] as Map? ?? const {};
        tx.update(d.reference, {
          if (r['approver'] == uid) 'approver': approver,
          if (r['voters'] is List) 'voters': voters,
          if (r['voters'] is List && r['voteClosed'] != true && voters.every(votes.containsKey)) ..._closeFields(r, votes),
        });
      });
      if (r0['kind'] == 'capture' && r0['approver'] == uid && r0['battleId'] is String) {
        await BattleService.battleRef('${r0['battleId']}').update({'catchPending.approver': approver}).catchError((_) {});
      }
      // nessun altro può approvare: il dado lo tira la app
      if (r0['approver'] == uid && approver == null) {
        final r = (await d.reference.get()).data();
        if (r == null) continue;
        final cd = _i(r['cd'], 10), roll = 1 + _rnd.nextInt(20);
        await _finishCheck(party, d.id, {...r, 'roll': roll}, success: roll >= cd, great: roll >= cd + 5);
      }
    }
  }

  /// Il recupero di [n] azioni passate a riposare (non da sconfitto).
  static Future<({int hp, int energy})> _restFor(String uid, int n, int round, {Map<String, dynamic>? user}) async {
    if (n <= 0) return (hp: 0, energy: 0);
    final me = user ?? (await ItemService.userRef(uid).get()).data();
    final pk = defeatedUntil(me, round) ? null : await activePokemon(uid, me);
    if (pk == null) return (hp: 0, energy: 0);
    final pref = ItemService.userRef(uid).collection('Pokemon').doc(pk);
    final p = (await pref.get()).data() ?? {};
    final hp = BattleService.currentHp(p), en = BattleService.startEnergy(p);
    final nh = min(maxHpOf(p), hp + kWaitHp * n), ne = min(kBaseEnergy, en + kWaitEnergy * n);
    await pref.set({'currentHp': nh, 'currentEnergy': ne}, SetOptions(merge: true));
    return (hp: nh - hp, energy: ne - en);
  }

  /// Cristallo di fumo contro la Trappola (fasi del giorno): ti restituisce le azioni perse.
  static Future<void> recoverLostActions(String party, String uid) =>
      stateRef(party).update({'lost.$uid': FieldValue.delete(), 'lostNext.$uid': FieldValue.delete()});

  /// "Ho concluso": chiudi la tua fase. Le azioni che ti restano diventano "stare fermo" (recuperi [kWaitHp] PS e
  /// [kWaitEnergy] energie per ognuna, se non sei stato sconfitto). Chi è fermo (sconfitta, Trappola...) lo preme quando
  /// ha finito con Borsa e scambi: fino ad allora la fase lo aspetta.
  static Future<String> concludePhase(String party, String uid) async {
    final s0 = (await stateRef(party).get()).data();
    final why = concludeBlock(s0, uid);
    if (why != null) throw Exception(why);
    final me = (await ItemService.userRef(uid).get()).data();
    if (me?['wildEncounter'] is Map) throw Exception('Prima affronta o sfuggi al Pokémon selvatico');
    if (me?['spotted'] is Map) throw Exception('Ti hanno notato: prima decidi cosa fare');
    var rest = 0;
    await _phaseTx(party, (s) {
      if (concludeBlock(s, uid) != null) return null;
      rest = actionsLeft(s, uid);
      return {
        'used': {..._intMap(s['used']), uid: usedByChoice(s, uid) + rest},
        'done': {...((s['done'] as Map?) ?? const {}), uid: true},
      };
    });
    if (rest <= 0) return 'Hai concluso la tua fase';
    final got = await _restFor(uid, rest, _i(s0?['round'], 1), user: me);
    if (got.hp == 0 && got.energy == 0) return 'Hai concluso la tua fase';
    return 'Hai concluso la tua fase: sei rimasto fermo ($rest ${rest == 1 ? 'azione' : 'azioni'}), +${got.hp} PS, +${got.energy} energie';
  }

  static Map<String, int> _intMap(dynamic m) => {for (final e in ((m as Map?) ?? const {}).entries) '${e.key}': _i(e.value)};

  /// Una lotta del tavolo è cominciata ([battleId]) o finita (null) per [uids]: chi lotta non blocca il cambio di fase.
  static Future<void> setFighting(String? party, List<String> uids, String? battleId) async {
    if (!kTableMode || kTableTurns || party == null) return;
    final players = [for (final u in uids) if (!u.startsWith('gym:')) u];
    if (players.isEmpty) return;
    await _phaseTx(party, (s) {
      final f = Map<String, dynamic>.from((s['fighting'] as Map?) ?? const {});
      for (final u in players) {
        if (battleId == null) {
          f.remove(u);
        } else {
          f[u] = battleId;
        }
      }
      return {'fighting': f};
    });
  }

  /// Lotte rimaste segnate ma ormai finite (app chiusa a metà, battaglia cancellata): si tolgono, così la fase non
  /// resta bloccata.
  static Future<void> healFights(String party, Map<String, dynamic>? st) async {
    final f = (st?['fighting'] as Map?) ?? const {};
    final over = <String>[];
    for (final e in f.entries) {
      final b = (await BattleService.battleRef('${e.value}').get()).data();
      if (b == null || (b['status'] != 'in_progress' && b['status'] != 'pending')) over.add('${e.key}');
    }
    if (over.isNotEmpty) await setFighting(party, over, null);
  }

  /// Sconfitta al tavolo (contro chiunque): vai subito nel rifugio della zona (o in quello dell'Hub), senza pagare
  /// azioni né lasciare tracce, e resti fermo per una fase: perdi le azioni che ti restano, o se non ne hai quelle
  /// della fase dopo. Con Tenacia vai al rifugio ma senza la fase da fermo.
  static Future<String> onDefeat(String party, String uid, {bool tenacity = false, bool pvp = false}) async {
    await loadLayout(party);
    final uref = ItemService.userRef(uid);
    final me = (await uref.get()).data();
    final pos = me?['pos'] as Map?;
    final zone = '${pos?['zone'] ?? 'hub'}';
    var to = (zone: zone, sector: TableLayout.firstOf(zone, SectorType.rifugio));
    if (to.sector == null) to = (zone: 'hub', sector: TableLayout.firstOf('hub', SectorType.rifugio));
    final s = (await stateRef(party).get()).data();
    final round = _i(s?['round'], 1);
    final left = actionsLeft(s, uid);
    await uref.set({
      if (to.sector != null) 'pos': {'zone': to.zone, 'sector': to.sector},
      if (to.sector != null && to.zone != zone) 'zoneSince': round,
      'spotted': FieldValue.delete(),
      'wildEncounter': FieldValue.delete(),
      'priority': FieldValue.delete(),
      // fermo fino alla fine di questa fase, o della prossima se in questa non hai più azioni
      if (!tenacity) 'koUntil': left > 0 ? round : round + 1,
      // posizioni visibili: chi perde contro un giocatore non si può sfidare fino alla fine della prossima fase
      if (pvp && openPositions(s)) 'pvpRestUntil': round + kOpenRestPhases,
    }, SetOptions(merge: true));
    if (!tenacity) await loseActions(party, uid, left > 0 ? left : actionsPerPlayer(s));
    final where = to.sector == null ? '' : ' nel rifugio (${zoneSpec(to.zone).name}, settore ${to.sector})';
    if (pvp) return 'Sei tornato$where con metà PS: contro un giocatore non resti fermo';
    return tenacity ? 'Sei tornato$where: Tenacia, riparti subito' : 'Sei tornato$where: resti fermo per una fase';
  }

  /// "Stai fermo" (1 azione): non fai nulla, ma recuperi [kWaitHp] PS e [kWaitEnergy] energie.
  static Future<String> waitInPlace(String party, String uid) async {
    await PauseService.check(party, uid);
    final me = (await ItemService.userRef(uid).get()).data();
    if (me?['wildEncounter'] is Map) throw Exception('Prima affronta o sfuggi al Pokémon selvatico');
    if (me?['spotted'] is Map) throw Exception('Ti hanno notato: prima decidi cosa fare');
    await _spend(party, uid, 1, kind: ActKind.wait);
    if (ItemService.isActive(me?['koUntil'])) return 'Sei rimasto fermo (il tuo Pokémon è esausto: niente recupero)';
    final pk = await activePokemon(uid, me);
    if (pk == null) return 'Sei rimasto fermo';
    final pref = ItemService.userRef(uid).collection('Pokemon').doc(pk);
    final p = (await pref.get()).data() ?? {};
    final hp = BattleService.currentHp(p), en = BattleService.startEnergy(p);
    final nh = min(maxHpOf(p), hp + kWaitHp), ne = min(kBaseEnergy, en + kWaitEnergy);
    await pref.set({'currentHp': nh, 'currentEnergy': ne}, SetOptions(merge: true));
    return 'Sei rimasto fermo: +${nh - hp} PS, +${ne - en} energie';
  }

  /// Azioni del gruppo finora (per chi deve aspettare: Trappola, eventi).
  static Future<int> groupActions(String party) async => _i((await stateRef(party).get()).data()?['actions']);

  /// Un'azione fatta al tavolo (es. cercare: [kind] = [ActKind.search]).
  static Future<void> spendAction(String party, String uid, {String kind = ActKind.search}) =>
      _spend(party, uid, 1, kind: kind);

  /// Fine turno: passa al giocatore successivo, saltando chi è in trappola.
  /// A fine giro avanza il contatore e aggiorna gli eventi di zona.
  static Future<void> endTurn(String party, String uid) async {
    final ref = stateRef(party);
    var roundAdvanced = false;
    var newRound = 0;
    String? next;
    await _db.runTransaction<void>((tx) async {
      final s = (await tx.get(ref)).data();
      _checkTurn(s, uid);
      final order = List<String>.from(s!['order'] as List);
      final per = _i(s['actionsPerTurn']);
      var idx = _i(s['idx']) + 1;
      var round = _i(s['round']);
      roundAdvanced = false;
      final writes = <MapEntry<DocumentReference<Map<String, dynamic>>, Map<String, dynamic>>>[];
      var left = per;
      var guard = 0;
      while (true) {
        if (idx >= order.length) {
          idx = 0;
          round++;
          roundAdvanced = true;
        }
        final u = (await tx.get(ItemService.userRef(order[idx]))).data() ?? {};
        final skip = _i(u['trappedSkip']);
        if (skip > 0 && guard < order.length * 2) {
          writes.add(MapEntry(ItemService.userRef(order[idx]), {'trappedSkip': skip - 1}));
          idx++;
          guard++;
          continue;
        }
        final pen = _i(u['actionPenalty']);
        if (pen > 0) {
          left = max(0, per - pen);
          writes.add(MapEntry(ItemService.userRef(order[idx]), {'actionPenalty': 0}));
        }
        break;
      }
      for (final w in writes) {
        tx.set(w.key, w.value, SetOptions(merge: true));
      }
      tx.update(ref, {'idx': idx, 'round': round, 'actionsLeft': left});
      newRound = round;
      next = order[idx];
    });
    if (roundAdvanced) {
      TableClock.round = newRound;
      await advanceEvents(party, newRound);
    }
    if (next != null) await _refugeRest(party, next!);
  }

  /// Rifugio: a inizio turno (o a ogni nuova fase del giorno) chi si trova in un settore rifugio recupera [kRefugeHp] PS.
  static Future<void> _refugeRest(String party, String uid) async {
    final uref = ItemService.userRef(uid);
    final u = (await uref.get()).data();
    final pos = u?['pos'] as Map?;
    if (pos == null) return;
    await loadLayout(party);
    if (TableLayout.typeOf('${pos['zone']}', _i(pos['sector'])) != SectorType.rifugio) return;
    if (ItemService.isActive(u?['koUntil'])) return; // esausto: serve il recupero
    final pk = await activePokemon(uid, u);
    if (pk == null) return;
    final pref = uref.collection('Pokemon').doc(pk);
    final p = (await pref.get()).data() ?? {};
    final hp = BattleService.currentHp(p);
    final en = BattleService.startEnergy(p);
    if (hp >= maxHpOf(p) && en >= kBaseEnergy) return;
    await pref.set({
      'currentHp': min(maxHpOf(p), hp + kRefugeHp),
      'currentEnergy': min(kBaseEnergy, en + kRefugeEnergy),
    }, SetOptions(merge: true));
  }

  /// Pokémon con cui il giocatore è entrato (salvato al login); altrimenti il primo che ha.
  static Future<String?> activePokemon(String uid, [Map<String, dynamic>? user]) async {
    final u = user ?? (await ItemService.userRef(uid).get()).data();
    final a = u?['activePokemon'];
    if (a is String && a.isNotEmpty) return a;
    final q = await ItemService.userRef(uid).collection('Pokemon').limit(1).get();
    return q.docs.isEmpty ? null : q.docs.first.id;
  }

  // ------------------------------------------------------------ spostamenti

  static Future<List<Map<String, dynamic>>> activeEvents(String party) async {
    final q = await eventsCol(party).where('status', isEqualTo: 'active').get();
    return [for (final d in q.docs) {...d.data(), 'id': d.id}];
  }

  /// Costo (in azioni) di uno spostamento verso [zone] (e, al tavolo, verso il settore [sector]):
  /// +1 per gli eventi che rendono difficile entrare nella zona e +1 se il settore è impervio.
  /// [mob]: protezioni (passive), Passo sicuro ed effetti delle abilità (Fiammata, Gelata).
  static int moveCost(List<Map<String, dynamic>> events, String? fromZone, String zone,
      {Mobility mob = Mobility.none, int? sector}) {
    if (kTableMode) {
      // pilot-2.md 3.1: cambiare regione costa sempre 2; dentro la regione 1 più i costi extra della regione
      // Consiglio della Gilda, Strade sgombre: il primo cambio di regione di oggi costa meno
      if (fromZone != null && fromZone != zone) return mob.roadFree ? kCouncilRoadCost : kRegionMoveCost;
      var c = kMoveActionCost;
      if (!mob.shielded(zone)) {
        for (final e in events) {
          if (e['zone'] == zone && e['status'] == 'active') c += eventDef(e['defId'] as String).moveExtra;
        }
      }
      if (sector != null && !mob.sureFooted && TableLayout.typeOf(zone, sector) == SectorType.impervio) {
        c += kImperviousExtraCost;
      }
      // Fiammata (sulla regione) e Gelata (sul settore): ora si pagano negli spostamenti dentro la regione
      return c + mob.abilityExtra('', zone, sector);
    }
    var cost = kMoveActionCost;
    if (fromZone != zone && !mob.shielded(zone)) {
      for (final e in events) {
        if (e['zone'] == zone && e['status'] == 'active') cost += eventDef(e['defId'] as String).moveExtra;
      }
    }
    if (sector != null && !mob.sureFooted && TableLayout.typeOf(zone, sector) == SectorType.impervio) {
      cost += kImperviousExtraCost;
    }
    return cost + mob.abilityExtra(fromZone, zone, sector);
  }

  /// Dove arrivano Biglietto, treno e traghetto: il settore di passaggio della zona.
  static int? arrivalSector(String zone) => TableLayout.firstOf(zone, SectorType.passaggio);

  /// A piedi in un'altra regione si arriva nel settore di passaggio o in un settore normale a scelta: non nel settore
  /// impervio, che si raggiunge poi dall'interno pagando il suo costo extra (pilot-2.md 3.1). Null = si può.
  /// Con la mappa a esagoni, in più, si entra solo in un settore che tocca quello da cui parti ([fromSector]).
  static String? arrivalBlock(String? fromZone, String zone, int sector, {int? fromSector}) {
    if (!kTableMode || fromZone == null || fromZone == zone) return null;
    if (TableLayout.typeOf(zone, sector) == SectorType.impervio) return 'Nel settore impervio si entra dall’interno della regione';
    final hex = TableLayout.hexMap;
    if (hex != null && fromSector != null && !hex.touches(fromZone, fromSector, zone, sector)) {
      final gates = hex.gatewaysTo(fromZone, zone);
      return gates.isEmpty
          ? '${zoneSpec(zone).name} non tocca la tua regione sulla mappa'
          : 'Questo settore non tocca il tuo: entri in ${zoneSpec(zone).name} da ${gates.map((s) => TableLayout.title(fromZone, s)).join(', ')}';
    }
    return null;
  }

  /// Pulsanti della mappa: le zone dove il giocatore di turno può andare adesso (colorate; le altre
  /// in grigio). A piedi: zone collegate (o la propria, se c'è un altro settore libero) con azioni
  /// sufficienti. Biglietto / treno / traghetto: solo dal settore di passaggio, verso il passaggio della zona.
  /// Ritorno gratis del Biglietto: chi è arrivato in una zona con il Biglietto può tornare alla zona di
  /// partenza senza un altro Biglietto, finché resta nella zona d'arrivo (`Users/{uid}.ticketReturn`).
  /// Restituisce la zona dove si può tornare gratis (o null).
  static String? freeReturnZone(Map? ticketReturn, Map? pos) {
    if (ticketReturn == null || pos == null) return null;
    return ticketReturn['at'] == pos['zone'] ? ticketReturn['from'] as String? : null;
  }

  static bool canReach({
    required Map<String, dynamic>? state,
    required List<Map<String, dynamic>> events,
    required Map? pos,
    required String to,
    required int actionsLeft,
    required int tickets,
    Mobility mob = Mobility.none,
    String? freeReturn,
  }) {
    for (var s = 1; s <= TableLayout.count(to); s++) {
      if (canReachSector(
          state: state, events: events, pos: pos, to: to, sector: s, actionsLeft: actionsLeft,
          tickets: tickets, mob: mob, freeReturn: freeReturn)) {
        return true;
      }
    }
    return false;
  }

  /// Si può andare adesso nel settore [sector] di [to]? (mappa a esagoni: gli esagoni colorati)
  static bool canReachSector({
    required Map<String, dynamic>? state,
    required List<Map<String, dynamic>> events,
    required Map? pos,
    required String to,
    required int sector,
    required int actionsLeft,
    required int tickets,
    Mobility mob = Mobility.none,
    String? freeReturn,
  }) {
    final from = pos?['zone'] as String?;
    final fromSector = _i(pos?['sector']);
    if (from == to && sector == fromSector) return false;
    if (blockedSectors(events, to, mob: mob).contains(sector)) return false;
    if (moveCost(events, from, to, mob: mob, sector: sector) > actionsLeft) return false;
    final route = routeTo(state, events, from, to, fromSector: fromSector, sector: sector);
    if (route == MoveRoute.direct) return arrivalBlock(from, to, sector, fromSector: fromSector) == null;
    // Biglietto, treno o traghetto: dal settore di passaggio al settore di passaggio
    if (from != null && TableLayout.typeOf(from, fromSector) != SectorType.passaggio) return false;
    if (route == MoveRoute.ticket && tickets <= 0 && freeReturn != to) return false;
    return arrivalSector(to) == sector;
  }

  /// Perché non puoi andare adesso nel settore [sector] di [to]: la spiegazione per il popup della mappa
  /// (null = puoi andarci). Stesse regole di [canReachSector] e [moveTo], in parole per chi gioca.
  /// [block]: perché non puoi agire (dal turno o dalla fase); [pending]: selvatico o "ti hanno notato" da risolvere.
  static String? whyNotReach({
    required Map<String, dynamic>? state,
    required List<Map<String, dynamic>> events,
    required Map? pos,
    required String to,
    required int sector,
    required int actionsLeft,
    required int tickets,
    Mobility mob = Mobility.none,
    String? freeReturn,
    String? block,
    bool pending = false,
  }) {
    final from = pos?['zone'] as String?;
    final fromSector = _i(pos?['sector']);
    final here = from == null ? '' : TableLayout.title(from, fromSector);
    final toName = zoneSpec(to).name;
    if (from == to && sector == fromSector) return 'Sei già qui.';
    if (block != null) return '$block.';
    if (pending) return 'Prima risolvi quello che ti è successo entrando (il Pokémon selvatico o chi ti ha notato).';
    if (blockedSectors(events, to, mob: mob).contains(sector)) {
      return 'Questo settore è bloccato da un evento o dall’abilità di qualcuno: per ora non ci si entra.';
    }
    final route = routeTo(state, events, from, to, fromSector: fromSector, sector: sector);
    final linked = routeTo(state, events, from, to) == MoveRoute.direct; // la regione tocca la tua
    if (route == MoveRoute.direct) {
      final arrive = arrivalBlock(from, to, sector, fromSector: fromSector);
      if (arrive != null) {
        final gates = from == null || from == to ? const <int>[] : TableLayout.hexMap?.gatewaysTo(from, to) ?? const <int>[];
        return TableLayout.typeOf(to, sector) == SectorType.impervio
            ? 'Nel settore impervio non si entra da un’altra regione: prima entra in $toName da un altro settore, poi '
                'vai nell’impervio dall’interno.'
            : gates.isEmpty
                ? '$arrive.'
                : 'A piedi entri in $toName solo da un settore della tua regione che la tocca sulla mappa, e arrivi '
                    'nel settore accanto. Tu sei in $here, che non tocca questo settore. '
                    'Spostati prima in ${gates.map((s) => TableLayout.title(from!, s)).join(' o ')} '
                    '(dentro la tua regione ti muovi liberamente).';
      }
    } else {
      final arrival = arrivalSector(to);
      final how = route == MoveRoute.ticket ? 'con un Biglietto' : 'con il treno o il traghetto';
      final intro = linked
          ? 'Dal tuo settore di passaggio vai nel passaggio di $toName.'
          : route == MoveRoute.ticket
              ? '$toName non tocca la tua regione sulla mappa: a piedi non ci arrivi.'
              : '$toName non tocca la tua regione, ma c’è il treno/traghetto.';
      if (from != null && TableLayout.typeOf(from, fromSector) != SectorType.passaggio) {
        final pass = TableLayout.firstOf(from, SectorType.passaggio);
        return '$intro Ci vai $how, ma si parte solo dal settore di passaggio'
            '${pass == null ? '' : ' (${TableLayout.title(from, pass)})'}: spostati prima lì.';
      }
      if (route == MoveRoute.ticket && tickets <= 0 && freeReturn != to) {
        return '$intro Ci vai solo con un Biglietto e non ne hai: si compra all’emporio.';
      }
      if (arrival != sector) {
        return '$intro $how arrivi solo nel suo settore di passaggio'
            '${arrival == null ? '' : ' (${TableLayout.title(to, arrival)})'}: tocca quello.';
      }
    }
    final cost = moveCost(events, from, to, mob: mob, sector: sector);
    if (cost > actionsLeft) {
      final what = from != to ? 'Cambiare regione costa $cost azioni' : 'Andare qui costa $cost ${cost == 1 ? 'azione' : 'azioni'}';
      final left = actionsLeft <= 0 ? 'non te ne restano' : 'te ne ${actionsLeft == 1 ? 'resta 1' : 'restano $actionsLeft'}';
      return '$what e in questa ${kTableTurns ? 'mossa' : 'fase'} $left. '
          '${kTableTurns ? '' : 'Potrai farlo nella prossima fase.'}';
    }
    return null;
  }

  /// Settori chiusi: dagli eventi (frana, marea; non per chi ne è protetto) e dalle abilità degli altri
  /// (Barricata, Sismo).
  static Set<int> blockedSectors(List<Map<String, dynamic>> events, String zone, {Mobility mob = Mobility.none}) => {
        if (!mob.shielded(zone))
          for (final e in events)
            if (e['zone'] == zone && e['status'] == 'active')
              for (final b in (e['blocked'] as List? ?? [])) _i(b),
        ...mob.abilityBlocked(zone),
      };

  /// Sposta la pedina. Restituisce un messaggio se succede qualcosa (trappola, incontro selvatico).
  ///  - Tra zone collegate (o nella stessa zona) si va a piedi e si sceglie il settore.
  ///  - Con Biglietto, treno o traghetto si parte da un settore di passaggio e si arriva nel settore di
  ///    passaggio della zona: [sector] viene ignorato.
  ///  - [visibleTrace]: "Lascia una traccia ben visibile" (forza +1).
  static Future<String?> moveTo({
    required String party,
    required String uid,
    required String zone,
    required int sector,
    bool useTicket = false,
    bool visibleTrace = false,
  }) async {
    await PauseService.check(party, uid);
    final spec = zoneSpec(zone);
    final st = await loadLayout(party);
    if (!TableLayout.inPlay(zone)) throw Exception('${spec.name} non è in gioco in questa partita');
    final events = await activeEvents(party);
    final me = (await ItemService.userRef(uid).get()).data();
    if (me?['wildEncounter'] is Map) throw Exception('Prima affronta o sfuggi al Pokémon selvatico');
    if (me?['spotted'] is Map) throw Exception('Ti hanno notato: prima elùdili (azione o Cristallo di fumo)');
    final mob = await AbilityService.mobility(party, uid, me);
    final cur = me?['pos'] as Map?;
    final from = cur?['zone'] as String?;
    final route = routeTo(st, events, from, zone, fromSector: _i(cur?['sector']), sector: sector);
    final travel = route != MoveRoute.direct; // Biglietto, treno o traghetto
    if (travel) {
      if (from != null && TableLayout.typeOf(from, _i(cur?['sector'])) != SectorType.passaggio) {
        throw Exception('Per ${route == MoveRoute.ticket ? 'usare il Biglietto' : 'salire su treno o traghetto'} '
            'devi partire dal settore di passaggio della tua zona');
      }
      final arrival = arrivalSector(zone);
      if (arrival == null) throw Exception('${spec.name} non ha un settore di passaggio dove arrivare');
      sector = arrival;
    }
    if (sector < 1 || sector > spec.sectors) throw Exception('Settore non valido');
    if (blockedSectors(events, zone, mob: mob).contains(sector)) {
      throw Exception('Il settore $sector di ${spec.name} è bloccato');
    }
    if (cur?['zone'] == zone && _i(cur?['sector']) == sector) throw Exception('Sei già in questo settore');
    final arrive = travel ? null : arrivalBlock(from, zone, sector, fromSector: _i(cur?['sector']));
    if (arrive != null) throw Exception(arrive);
    var cost = moveCost(events, from, zone, mob: mob, sector: sector);
    final discount = _i(me?['moveDiscount']); // Scalare riuscito: il prossimo spostamento costa meno
    if (discount > 0) cost = max(0, cost - discount);
    var needTicket = false;
    final freeReturn = route == MoveRoute.ticket && freeReturnZone(me?['ticketReturn'] as Map?, cur) == zone;
    if (route == MoveRoute.ticket && !freeReturn) {
      if (!useTicket) throw Exception('${spec.name} non è collegata alla tua zona: serve un Biglietto');
      if ((ItemService.readInventory(me)['biglietto'] ?? 0) <= 0) throw Exception('Non hai Biglietti');
      needTicket = true;
    }
    await _spend(party, uid, cost, setPos: {'zone': zone, 'sector': sector}, kind: zone == from ? ActKind.move : ActKind.zone);
    // PE dell'esplorazione: cambio di zona
    final zoneXp = zone != from ? await ProgressService.addXp(uid, kXpExploreQ) : null;
    // Esploratore: le regioni in cui hai messo piede
    if (zone != from) {
      if (mob.roadFree) {
        await stateRef(party).update({'councilEffect.used': FieldValue.arrayUnion([uid])}); // Strade sgombre: usata
      }
      await ItemService.userRef(uid).set({'zonesVisited': FieldValue.arrayUnion([zone])}, SetOptions(merge: true));
      await GazetteService.countEntry(party, zone); // Gazzetta: il Traffico di domani
    }
    if (discount > 0) await ItemService.userRef(uid).set({'moveDiscount': FieldValue.delete()}, SetOptions(merge: true));
    if (needTicket) {
      await ItemService.consume(uid, ItemId.biglietto);
      // andata con il Biglietto: il ritorno alla zona di partenza è gratis
      await ItemService.userRef(uid).set({'ticketReturn': {'from': from, 'at': zone}}, SetOptions(merge: true));
    } else if (zone != from && me?['ticketReturn'] != null) {
      // uscito dalla zona d'arrivo (anche usando il ritorno): il ritorno gratis non vale più
      await ItemService.userRef(uid).set({'ticketReturn': FieldValue.delete()}, SetOptions(merge: true));
    }
    final type = TableLayout.typeOf(zone, sector);
    final msgs = <String>[];
    // incontri selvatici: con la via della Cattura in gioco in quasi tutti i settori (kWildChanceBySector, mai nella
    // Gilda), altrimenti solo nei selvaggi come prima. Si tira subito: se esce un selvatico ha la precedenza su chi è
    // nel settore (che si nasconde gratis, "distrazione"); chi entra lo saprà a incontro finito.
    final stNow = (await stateRef(party).get()).data();
    final catching = TitleService.active(stNow) || activeWays(stNow).contains(Way.cattura);
    final wildChance = catching
        ? (TableLayout.isGuild(zone, sector) ? 0.0 : (kWildChanceBySector[type] ?? 0))
        : (type == SectorType.selvaggio ? kWildEncounterChance : 0.0);
    final wildRoll = wildChance > 0 && _rnd.nextDouble() < wildChance;
    final hereOthers = wildRoll && !openPositions(stNow) ? await _playersIn(party, uid, zone, sector) : const <String>[];
    var distracted = false;
    // Correnti ascensionali: il primo ingresso in una zona a ogni giro non lascia traccia
    final updraft = zone != from && mob.passives.contains(Ab.correnti) && _i(me?['updraftRound'], -1) != TableClock.round;
    if (updraft) {
      await ItemService.userRef(uid).set({'updraftRound': TableClock.round}, SetOptions(merge: true));
    }
    // Rovi: chi entra lascia una traccia evidente (anche con la Piuma del silenzio)
    final brambles = effectsAt(mob.effects, Ab.rovi, zone, sector: sector, notOwner: uid).isNotEmpty;
    if (!ItemService.isActive(me?['stealthUntil'])) {
      // Piuma del silenzio: niente tracce, trappole, allarmi e nessuno ti nota
      if (!updraft || brambles) {
        await ItemService.addTrace(party, uid, {
          'kind': 'move',
          'fromZone': cur?['zone'],
          'fromSector': cur?['sector'],
          'zone': zone,
          'sector': sector,
          'strength': brambles ? kBrambleTrace : traceStrength(type, visible: visibleTrace),
        }, force: brambles);
      }
      if (hereOthers.isNotEmpty) {
        // il selvatico ingaggia chi entra: chi è nel settore lo elude senza costo
        distracted = true;
      } else if (await _checkSpotted(party, uid, zone, sector)) {
        msgs.add('Qualcuno nel settore ti ha notato! Per eluderlo usa $kEludeCost azione oppure un Cristallo di fumo.');
      }
      if (await _checkTrap(party, uid, zone, sector)) {
        msgs.add(kTableTurns
            ? 'Sei finito in una Trappola! Salterai il prossimo turno, a meno di usare un Cristallo di fumo.'
            : 'Sei finito in una Trappola! Perdi $kTrapWaitActions azioni (prima quelle di questa fase, poi della prossima), '
                'a meno di usare un Cristallo di fumo.');
      }
    } else if (brambles) {
      await ItemService.addTrace(party, uid, {
        'kind': 'move',
        'fromZone': cur?['zone'],
        'fromSector': cur?['sector'],
        'zone': zone,
        'sector': sector,
        'strength': kBrambleTrace,
      }, force: true);
    }
    // abilità degli altri in questo settore/zona: Rovi, Esca tossica, Gelata, Imboscata, Vedetta
    msgs.addAll(await AbilityService.onEnter(party: party, uid: uid, fromZone: from, zone: zone, sector: sector));
    if (msgs.isEmpty && wildRoll) {
      final name = await _startWildEncounter(uid, zone, sector);
      msgs.add('Un $name selvatico ti sbarra la strada! '
          '${kOpenPositions ? 'Affrontalo o prova a fuggire.' : 'Affrontalo o fuggi (costa $kWildFleeCost azione).'}');
      if (distracted) {
        // Distrazione: chi è nel settore si nasconde gratis; chi entra lo scopre a incontro finito
        await ItemService.userRef(uid).set({'trainerSeen': {'zone': zone, 'sector': sector}}, SetOptions(merge: true));
        await AbilityService.notice(party, hereOthers,
            '🫥 $uid è entrato nel tuo settore, ma un $name selvatico l’ha ingaggiato: ti sei nascosto senza costo');
      }
    } else if (distracted && await _checkSpotted(party, uid, zone, sector)) {
      // il selvatico non è uscito (trappola, Rovi...): la furtività si tira come sempre
      msgs.add('Qualcuno nel settore ti ha notato! Per eluderlo usa $kEludeCost azione oppure un Cristallo di fumo.');
    }
    // Percezione: entrando puoi notare qualcosa senza spendere azioni (pilot-2.md 8)
    msgs.addAll(await SearchService.passiveFind(party, uid, zone, sector, await perception(uid, me)));
    if (zoneXp != null) msgs.add('Nuova zona: $zoneXp');
    // solitario: un rivale in questo settore ti sfida
    final rival = await RivalService.meet(party, uid);
    if (rival != null) msgs.add(rival);
    // segni nel settore: la frase nella scheda "La tua posizione" (non un messaggio)
    try {
      await sectorSign(party, uid, zone, sector, perception: await perception(uid, me));
    } catch (e) {
      debugPrint('segno nel settore: $e');
    }
    return msgs.isEmpty ? null : msgs.join('\n');
  }

  // ------------------------------------------------------- segni nel settore

  static CollectionReference<Map<String, dynamic>> battleMarks(String party) =>
      PartyService.party(party).collection('battleMarks');

  static Future<List<Map<String, dynamic>>> _marks(String party) async =>
      [for (final d in (await battleMarks(party).get()).docs) {...d.data(), 'id': d.id}];

  /// Segni nel settore (segni-settore.md, lib/table/signs.dart): chi entra in [zone]/[sector] può leggere una frase su
  /// cosa è successo lì da poco. Il risultato va in `Users/{uid}.sectorSign` (o si svuota) e il fatto in `signsSeen`.
  static Future<Map<String, dynamic>?> sectorSign(String party, String uid, String zone, int sector,
      {int? perception}) async {
    final uref = ItemService.userRef(uid);
    if (!kTableMode || kOpenPositions) return null;
    final me = (await uref.get()).data();
    final traces = [
      for (final d in (await PartyService.party(party).collection('traces').where('zone', isEqualTo: zone).get()).docs)
        {...d.data(), 'id': d.id},
    ];
    final sign = pickSectorSign(
      uid: uid,
      zone: zone,
      sector: sector,
      round: TableClock.round,
      perception: perception ?? await TableService.perception(uid, me),
      traces: traces,
      marks: (await _marks(party)).where((m) => m['zone'] == zone).toList(),
      seen: {for (final f in (me?['signsSeen'] as List?) ?? const []) '$f'},
    );
    if (sign == null) {
      await uref.set({'sectorSign': FieldValue.delete()}, SetOptions(merge: true));
      return null;
    }
    final map = sign.toMap(zone, sector);
    await uref.set({
      'sectorSign': map,
      'signsSeen': FieldValue.arrayUnion([sign.factId]),
    }, SetOptions(merge: true));
    return map;
  }

  /// Il giocatore ha usato il bottone sotto la frase (o un'azione che la sostituisce): la riga sparisce.
  static Future<void> clearSectorSign(String uid) =>
      ItemService.userRef(uid).set({'sectorSign': FieldValue.delete()}, SetOptions(merge: true));

  // ------------------------------------------------------------- furtività

  /// Statistiche del Pokémon attivo di [uid] (per destrezza e percezione).
  static Future<Map<String, dynamic>?> _stats(String uid) async {
    final pk = await activePokemon(uid);
    if (pk == null) return null;
    final p = (await ItemService.userRef(uid).collection('Pokemon').doc(pk).get()).data();
    // Destrezza (Vel) e Percezione (Per) contano anche i bonus dei livelli
    return p == null ? null : BattleService.withLevelStats(p);
  }

  /// Percezione di [uid]: quella del Pokémon attivo (con i livelli) + la Lente di ricerca se attiva.
  static Future<int> perception(String uid, [Map<String, dynamic>? user]) async {
    user ??= (await ItemService.userRef(uid).get()).data();
    return _i((await _stats(uid))?['Per']) + (ItemService.isActive(user?['lensUntil']) ? kLensPerception : 0);
  }

  /// Gli altri giocatori nel settore [zone]/[sector].
  static Future<List<String>> _playersIn(String party, String uid, String zone, int sector) async => [
        for (final p in (await PartyService.players(party).get()).docs)
          if (p.id != uid && p.data()['absent'] != true)
            if ((await ItemService.userRef(p.id).get()).data()?['pos'] case final Map pos
                when pos['zone'] == zone && _i(pos['sector']) == sector)
              p.id,
      ];

  /// Finito l'incontro selvatico: se intanto un allenatore si era nascosto nel settore, chi è entrato lo scopre.
  static Future<void> trainerSeenNotice(String party, String uid) async {
    final uref = ItemService.userRef(uid);
    final seen = (await uref.get()).data()?['trainerSeen'];
    if (seen is! Map) return;
    await uref.set({'trainerSeen': FieldValue.delete()}, SetOptions(merge: true));
    final place = '${zoneSpec('${seen['zone']}').name}, settore ${seen['sector']}';
    await AbilityService.notice(party, [uid],
        '👣 Mentre eri alle prese con il selvatico hai notato il passaggio di un allenatore ($place). Ormai si è nascosto.');
  }

  /// Chi entra in un settore dove ci sono altri giocatori tira d20 + Destrezza contro la CD
  /// del settore + la Percezione del più attento. Se fallisce resta "notato"
  /// (`Users/{uid}.spotted`) finché non elude (1 azione o un Cristallo di fumo) e chi è nel settore riceve
  /// subito l'avviso. Se riesce non succede niente (e non sa se c'era qualcuno).
  static Future<bool> _checkSpotted(String party, String uid, String zone, int sector) async {
    if (kOpenPositions) return false; // posizioni visibili: niente furtività
    final others = <String>[];
    var bestSpDef = 0;
    for (final p in (await PartyService.players(party).get()).docs) {
      if (p.id == uid) continue;
      final pos = (await ItemService.userRef(p.id).get()).data()?['pos'];
      if (pos is! Map || pos['zone'] != zone || _i(pos['sector']) != sector) continue;
      others.add(p.id);
      bestSpDef = max(bestSpDef, await perception(p.id)); // Percezione (con la Lente)
    }
    if (others.isEmpty) return false;
    final cd = stealthCd(TableLayout.typeOf(zone, sector), bestSpDef);
    final roll = _rnd.nextInt(20) + 1;
    final total = roll + dexterityBonus(_i((await _stats(uid))?['Vel']));
    debugPrint('Furtività: $uid entra in $zone/$sector con ${others.join(', ')}: '
        'tiro $roll, totale $total contro CD $cd → ${total >= cd ? 'non notato' : 'NOTATO'}');
    if (total >= cd) {
      // Fantasma: un ingresso non notato in un settore con un altro giocatore (con la Piuma non si tira, non conta)
      await ItemService.userRef(uid).set({'stealthWins': FieldValue.increment(1)}, SetOptions(merge: true));
      return false;
    }
    // chi ti ha notato ha la priorità: può reagire per primo (sfida, abilità, strumento...). Una volta per coppia
    // per fase: chi ti ha già avuto in questa fase ti nota, ma senza priorità.
    final st = (await stateRef(party).get()).data();
    final pairs = {for (final p in (st?['priorityPairs'] as List? ?? const [])) '$p'};
    final withPriority = [for (final o in others) if (!pairs.contains(priorityPair(o, uid))) o];
    if (withPriority.isNotEmpty) {
      await ItemService.userRef(uid).set({
        'spotted': {'zone': zone, 'sector': sector, 'by': withPriority, 'roll': roll, 'total': total, 'cd': cd},
      }, SetOptions(merge: true));
      await stateRef(party).update({'priorityPairs': FieldValue.arrayUnion([for (final o in withPriority) priorityPair(o, uid)])});
    }
    for (final o in withPriority) {
      await ItemService.userRef(o).set({
        // in sospeso: chi è entrato decide per primo se eludere o fuggire (vedi elude / face)
        'priority': {
          'target': uid,
          'zone': zone,
          'sector': sector,
          'round': _i(st?['round'], TableClock.round),
          'pending': true,
        }, // quando vale, la prossima azione ignora "mai due volte di fila" (vedi actBlock)
      }, SetOptions(merge: true));
    }
    // avviso subito a chi è nel settore (a comparsa in GameWatcher e nella scheda "Avvistamenti")
    await PartyService.party(party).collection('events').add({
      'type': 'spotted',
      'uid': uid,
      'to': others,
      'zone': zone,
      'sector': sector,
      'round': TableClock.round,
      'at': FieldValue.serverTimestamp(),
    });
    return withPriority.isNotEmpty; // senza priorità (già avuta in questa fase) chi entra non deve decidere nulla
  }

  /// Avvistamenti ricevuti da [uid] (eventi 'spotted' che lo hanno come destinatario).
  static Stream<QuerySnapshot<Map<String, dynamic>>> watchSightings(String party, String uid) => shared(
      'sightings:$party:$uid',
      () => PartyService.party(party).collection('events').where('to', arrayContains: uid).snapshots());

  /// Eludere chi ti ha notato (è già stato avvisato): con un'azione (se non ne hai più, la perdi al
  /// turno dopo) oppure con un Cristallo di fumo ([rope]).
  /// Chi entra e viene notato decide **per primo** (prima che chi l'ha notato possa reagire):
  ///  - eludere ([kEludeCost] azione): resta nel settore ma si nasconde; chi l'ha notato perde l'occasione;
  ///  - Cristallo di fumo ([rope]): scappa in un altro settore della zona ([toSector]); nessuno vede dove;
  ///  - affrontarlo ([face]): resta allo scoperto e chi l'ha notato ottiene la priorità.
  static Future<void> elude(String party, String uid, {bool rope = false, int? toSector}) async {
    await PauseService.check(party, uid);
    final uref = ItemService.userRef(uid);
    final me = (await uref.get()).data();
    final sp = me?['spotted'];
    if (sp is! Map) throw Exception('Nessuno ti ha notato');
    if (rope) {
      final pos = me!['pos'] as Map;
      if (toSector == null || !(await escapeSectors(party, uid)).contains(toSector)) {
        throw Exception('Scegli un altro settore libero della zona');
      }
      if ((ItemService.readInventory(me)['repellente'] ?? 0) <= 0) throw Exception('Non hai Cristalli di fumo');
      await ItemService.consume(uid, ItemId.repellente);
      await uref.set({'spotted': FieldValue.delete(), 'pos': {'zone': pos['zone'], 'sector': toSector}}, SetOptions(merge: true));
      await _releaseSpotters(party, uid, 'è fuggito con un Cristallo di fumo');
      return;
    }
    if (!kTableTurns) {
      // controllo fuori dalla transazione (sul web gli errori lì dentro arrivano illeggibili)
      final why = actBlock(state: (await stateRef(party).get()).data(), user: me, uid: uid, kind: ActKind.forced);
      if (why != null) throw Exception(why);
      // reazione obbligata: conta per il gruppo, ma non per "mai due volte di fila"
      await _spend(party, uid, kEludeCost, kind: ActKind.forced);
      await uref.set({'spotted': FieldValue.delete()}, SetOptions(merge: true));
      await _releaseSpotters(party, uid, 'si è nascosto: lo hai perso di vista');
      return;
    }
    final st = (await stateRef(party).get()).data();
    final mine = st?['order'] is List && List<String>.from(st!['order'] as List)[_i(st['idx'])] == uid;
    if (mine && _i(st['actionsLeft']) >= kEludeCost) {
      await _spend(party, uid, kEludeCost);
      await uref.set({'spotted': FieldValue.delete()}, SetOptions(merge: true));
    } else {
      await uref.set({'spotted': FieldValue.delete(), 'actionPenalty': FieldValue.increment(kEludeCost)},
          SetOptions(merge: true));
    }
    await _releaseSpotters(party, uid, 'si è nascosto: lo hai perso di vista');
  }

  /// Chi è stato notato resta allo scoperto: chi l'ha notato ottiene adesso la priorità per reagire.
  static Future<void> face(String party, String uid) async {
    await PauseService.check(party, uid);
    final uref = ItemService.userRef(uid);
    if ((await uref.get()).data()?['spotted'] is! Map) throw Exception('Nessuno ti ha notato');
    await uref.set({'spotted': FieldValue.delete()}, SetOptions(merge: true));
    final st = (await stateRef(party).get()).data();
    final told = <String>[];
    for (final p in (await PartyService.players(party).get()).docs) {
      final u = (await ItemService.userRef(p.id).get()).data();
      final pr = u?['priority'];
      if (pr is! Map || pr['target'] != uid || pr['pending'] != true) continue;
      // vale fino alla prossima azione di chi è entrato (o fino alla fine della fase)
      await ItemService.userRef(p.id).set({
        'priority': {
          ...Map<String, dynamic>.from(pr),
          'pending': false,
          'round': _i(st?['round'], 1),
          'targetUsed': usedByChoice(st, uid),
        },
      }, SetOptions(merge: true));
      told.add(p.id);
    }
    if (told.isNotEmpty) await AbilityService.notice(party, told, '👀 $uid non si è nascosto: hai la priorità, tocca a te');
  }

  /// Chi ha notato [uid] perde l'occasione (è sfuggito): via la priorità, e un avviso.
  static Future<void> _releaseSpotters(String party, String uid, String what) async {
    final told = <String>[];
    for (final p in (await PartyService.players(party).get()).docs) {
      final u = (await ItemService.userRef(p.id).get()).data();
      final pr = u?['priority'];
      if (pr is! Map || pr['target'] != uid) continue;
      await ItemService.userRef(p.id).set({'priority': FieldValue.delete()}, SetOptions(merge: true));
      told.add(p.id);
    }
    if (told.isNotEmpty) await AbilityService.notice(party, told, '💨 $uid $what');
  }

  /// Dove si può scappare con il Cristallo di fumo: gli altri settori della tua zona non bloccati.
  static Future<List<int>> escapeSectors(String party, String uid) async {
    await loadLayout(party);
    final me = (await ItemService.userRef(uid).get()).data();
    final pos = me?['pos'] as Map?;
    if (pos == null) return const [];
    final zone = '${pos['zone']}';
    final blocked = blockedSectors(await activeEvents(party), zone, mob: await AbilityService.mobility(party, uid, me));
    return [
      for (var s = 1; s <= TableLayout.count(zone); s++)
        if (s != _i(pos['sector']) && !blocked.contains(s)) s,
    ];
  }

  /// La priorità di chi ti ha notato è ancora valida? Fino alla prossima azione di chi è stato notato, o fino alla
  /// fine della fase ([priorityActive]). Senza [state] usa l'ultimo stato visto.
  static bool priorityValid(Map<String, dynamic>? user, {Map<String, dynamic>? state}) =>
      priorityActive(state ?? TableClock.state, user);

  /// Con la priorità: ingaggi in una sfida chi hai notato entrare (non può rifiutare; rifugi, Cristallo di fumo e
  /// Ibernazione valgono sempre). Costa [kPriorityChallengeCost] azione, che ignora le regole di turno.
  static Future<String> priorityChallenge(String party, String uid) async {
    await PauseService.check(party, uid);
    final me = (await ItemService.userRef(uid).get()).data();
    if (!priorityValid(me, state: (await stateRef(party).get()).data())) throw Exception('Non hai più la priorità');
    final p = me!['priority'] as Map;
    final target = '${p['target']}';
    final tpos = (await ItemService.userRef(target).get()).data()?['pos'] as Map?;
    if (tpos?['zone'] != p['zone'] || _i(tpos?['sector']) != _i(p['sector'])) throw Exception('$target se n’è già andato');
    // controlli prima di pagare (fuori dalle transazioni: sul web gli errori lì dentro arrivano illeggibili)
    final why = actBlock(state: (await stateRef(party).get()).data(), user: me, uid: uid, kind: ActKind.challenge);
    if (why != null) throw Exception(why);
    await AbilityService.assertCanChallenge(party, uid, target);
    await _spend(party, uid, kPriorityChallengeCost, kind: ActKind.challenge);
    final id = await AbilityService.challenge(party: party, uid: uid, target: target);
    // l'incontro si risolve con la lotta: chi è entrato non deve più eludere
    await ItemService.userRef(target).set({'spotted': FieldValue.delete()}, SetOptions(merge: true));
    return id;
  }

  /// Lascia perdere chi hai notato: la priorità finisce e chi è entrato può eludere.
  static Future<void> dropPriority(String uid) => ItemService.userRef(uid)
      .set({'priority': FieldValue.delete()}, SetOptions(merge: true));

  // ------------------------------------------------- informazioni dai locali

  /// CD per avere informazioni dai locali nel settore del giocatore.
  static int localsCd(SectorType? type) => kLocalsBaseCd + (type?.localsCdModifier ?? 0);

  /// Dove si trova [uid] e quale modificatore di CD vale lì.
  static Future<LocalsCheck> localsCheck(String party, String uid) async {
    await loadLayout(party);
    final pos = (await ItemService.userRef(uid).get()).data()?['pos'] as Map?;
    if (pos == null) throw Exception('$uid non è ancora sulla mappa');
    final zone = '${pos['zone']}';
    final type = TableLayout.typeOf(zone, _i(pos['sector']));
    final place = '${zoneSpec(zone).name}, settore ${pos['sector']}${type == null ? '' : ' (${type.label.toLowerCase()})'}';
    return LocalsCheck(uid, place, type, zone);
  }

  /// L'approvatore ha visto il tiro al tavolo e dice se [uid] ha superato la CD ([great]: di 5 o più). Il racconto
  /// dei locali (chi è passato nella zona di recente, eventi in arrivo) finisce su
  /// `Users/{uid}.localsInfo` e lo vede solo quel giocatore.
  static Future<void> sendLocals(String party, String uid,
      {required bool success, bool great = false, Map<String, int>? roll}) async {
    final check = await localsCheck(party, uid);
    final lines = [
      ...await _localsFight(party, uid, check.zone, success: success, great: great),
      if (success) ...await _localsLines(party, uid),
    ];
    await ItemService.userRef(uid).set({
      // al giocatore si parla di zone, non di settori numerati
      'localsInfo': {
        'place': zoneSpec(check.zone).name,
        'success': success,
        'lines': lines,
        'round': TableClock.round,
        if (roll != null) 'roll': roll,
      },
    }, SetOptions(merge: true));
  }

  /// Chi approva la prossima prova: il successivo nell'ordine del party dopo l'ultimo approvatore, saltando chi ha
  /// fatto la richiesta e chi è in lotta o fermo (se sono tutti occupati, il primo degli altri). Il Master non approva.
  static Future<String?> _pickApprover(String party, String requester) async {
    final ref = stateRef(party);
    final st = (await ref.get()).data();
    final order = phasePlayers(st);
    if (order.isEmpty) return null;
    final round = _i(st?['round'], 1);
    final start = _i(st?['approverIdx'], -1);
    int? pick, fallback;
    for (var k = 1; k <= order.length; k++) {
      final i = (start + k) % order.length;
      final p = order[i];
      if (p == requester) continue;
      fallback ??= i;
      final u = (await ItemService.userRef(p).get()).data();
      final busy = isFighting(st, p) || defeatedUntil(u, round) || (lostActions(st, p) > 0 && actionsLeft(st, p) <= 0);
      if (!busy) {
        pick = i;
        break;
      }
    }
    final idx = pick ?? fallback;
    if (idx == null) return null;
    await ref.update({'approverIdx': idx});
    return order[idx];
  }

  // ----------------------------------------------- esplorazione: tracce e locali

  /// "Cerca tracce" (1 azione): chi è passato dal tuo settore di recente, da dove è arrivato, dove è
  /// andato e chi ci ha cercato. Una traccia si vede per (forza × [kTraceRoundsPerStrength]) giri/fasi.
  /// La Lente di ricerca vede di più (tutta la zona e le direzioni).
  static Future<List<String>> searchTracks(String party, String uid) async {
    if (kOpenPositions) throw Exception('A questo livello di gioco non c’è');
    await PauseService.check(party, uid);
    final me = (await ItemService.userRef(uid).get()).data();
    final pos = me?['pos'] as Map?;
    if (pos == null) throw Exception('Non sei ancora sulla mappa');
    if (me?['wildEncounter'] is Map) throw Exception('Prima affronta o sfuggi al Pokémon selvatico');
    if (me?['spotted'] is Map) throw Exception('Ti hanno notato: prima elùdili (azione o Cristallo di fumo)');
    await _spend(party, uid, kTracksActionCost, kind: ActKind.tracks);
    final zone = pos['zone'];
    final sector = _i(pos['sector']);
    // PE dell'esplorazione: una volta per settore al giorno, anche se non trovi nulla
    final tracksXp = await ProgressService.addXp(uid, kXpExploreQ, exploreKey: 'tracks:$zone:$sector');
    final round = TableClock.round;
    bool here(dynamic z, dynamic s) => z == zone && _i(s) == sector;
    final out = <String>[];
    final docs = (await PartyService.party(party).collection('traces').get()).docs.map((d) => d.data()).toList()
      ..sort((a, b) => _i(b['round']).compareTo(_i(a['round'])));
    for (final t in docs) {
      if (t['old'] == true) continue; // partite vecchie: tracce degli indizi, non ci sono più
      if (t['uid'] == uid) continue;
      final str = _i(t['strength'], kTraceBaseStrength);
      if (!traceVisible(t, round)) continue;
      final when = '${roundRef(t['round'])}, traccia ${traceStrengthLabel(str)}';
      if (t['kind'] == 'search' && here(t['zone'], t['sector'])) {
        out.add('🔍 ${t['uid']} ha cercato qui ($when)');
      } else if (t['kind'] == 'fight' && here(t['zone'], t['sector'])) {
        out.add('⚔️ ${t['uid']} ha lottato qui${t['vs'] == null ? '' : ' (contro ${t['vs']})'} ($when)');
      } else if (t['kind'] == 'shop' && here(t['zone'], t['sector'])) {
        out.add('🛒 ${t['uid']} ha comprato qualcosa qui ($when)');
      } else if (t['kind'] == 'locals' && here(t['zone'], t['sector'])) {
        out.add('💬 ${t['uid']} ha parlato con i locali qui ($when)');
      } else if (t['kind'] == 'move' && here(t['zone'], t['sector'])) {
        final from = t['fromZone'] == null ? '' : ' da ${zoneSpec('${t['fromZone']}').name}';
        out.add('👣 ${t['uid']} è arrivato qui$from ($when)');
      } else if (t['kind'] == 'move' && here(t['fromZone'], t['fromSector'])) {
        out.add('👣 ${t['uid']} è partito da qui verso ${zoneSpec('${t['zone']}').name} ($when)');
      }
    }
    // segni nel settore: la lotta finita qui da poco (senza nomi), e la frase nella scheda sparisce
    final fights = (await _marks(party)).where((m) => here(m['zone'], m['sector']) && fightCounts(m, uid, round)).toList()
      ..sort((a, b) => _i(b['round']).compareTo(_i(a['round'])));
    if (fights.isNotEmpty) out.insert(0, searchFightLine(fights.first, round));
    await clearSectorSign(uid);
    // Quadrifoglio: si trova solo con Cerca e Cerca tracce
    final clover = await ItemService.tryClover(uid, rnd: _rnd);
    if (clover != null) out.add('🍀 Tra le tracce hai trovato: $clover');
    if (tracksXp != null) out.add('✨ $tracksXp');
    return out;
  }

  static CollectionReference<Map<String, dynamic>> localsRequests(String party) =>
      PartyService.party(party).collection('localsRequests');

  static Stream<QuerySnapshot<Map<String, dynamic>>> watchLocalsRequests(String party) =>
      shared('localsRequests:$party', () => localsRequests(party).snapshots());

  /// "Parla con i locali" (1 azione): la richiesta arriva a un giocatore a rotazione ([_pickApprover]), che vede solo
  /// "Marco: serve 12 o più?", guarda il tiro al tavolo e risponde con [answerCheck]. Il racconto lo vede solo chi ha chiesto.
  static Future<String> requestLocals(String party, String uid) async {
    if (kOpenPositions) throw Exception('A questo livello di gioco non c’è');
    await PauseService.check(party, uid);
    final me = (await ItemService.userRef(uid).get()).data();
    if (me?['pos'] == null) throw Exception('Non sei ancora sulla mappa');
    if (me?['wildEncounter'] is Map) throw Exception('Prima affronta o sfuggi al Pokémon selvatico');
    if (me?['spotted'] is Map) throw Exception('Ti hanno notato: prima elùdili (azione o Cristallo di fumo)');
    final pending = await localsRequests(party).where('uid', isEqualTo: uid).get();
    if (pending.docs.isNotEmpty) throw Exception('Hai già una prova in attesa: aspetta la risposta');
    final check = await localsCheck(party, uid);
    await _spend(party, uid, kLocalsActionCost, kind: ActKind.locals);
    await clearSectorSign(uid); // segni nel settore: hai seguito le voci
    // PE dell'esplorazione: una volta per zona al giorno, anche se la prova fallisce
    await ProgressService.addXp(uid, kXpExploreQ, exploreKey: 'locals:${(me?['pos'] as Map?)?['zone']}');
    // chi fa domande si fa notare: traccia normale (forza 1)
    final pos = me!['pos'] as Map;
    // Esploratore: parlare con i locali conta anche se la prova fallisce
    await ItemService.userRef(uid).set({'localsZones': FieldValue.arrayUnion([pos['zone']])}, SetOptions(merge: true));
    await ItemService.addTrace(party, uid, {'kind': 'locals', 'zone': pos['zone'], 'sector': pos['sector'], 'strength': kTraceBaseStrength});
    final vote = await _openVote(party, uid);
    final req = await localsRequests(party).add({
      'uid': uid,
      'kind': 'locals',
      'cd': localsCd(check.type),
      'approver': await _pickApprover(party, uid),
      'at': FieldValue.serverTimestamp(),
      ...vote,
    });
    if (await _soloRoll(party, req.id)) return 'Il dado l’ha tirato la app: guarda cosa ti raccontano i locali';
    return vote.isNotEmpty
        ? 'Racconta in una frase cosa fai, senza dire dove sei: il tavolo vota, poi tiri il dado'
        : 'Tira il dado: un altro giocatore ti dirà se hai superato la CD';
  }

  // ---------------------------------------------- voto del tavolo sulle prove (prove-voto-timer.md 1)

  /// Campi del voto per una nuova prova: chi può votare (tutti tranne chi la fa e chi è in lotta) e quando finisce.
  /// Vuoto se non c'è nessuno che può votare (la prova va dritta all'approvatore, come prima) o dal vivo.
  static Future<Map<String, dynamic>> _openVote(String party, String uid) async {
    if (!kTableMode) return const {};
    final st = (await stateRef(party).get()).data();
    final voters = [for (final p in phasePlayers(st)) if (p != uid && !isFighting(st, p)) p];
    if (voters.isEmpty) return const {};
    return {
      'voters': voters,
      'votes': <String, int>{},
      'voteUntil': DateTime.now().add(const Duration(seconds: kVoteSeconds)).millisecondsSinceEpoch,
    };
  }

  /// [voter] vota la prova [requestId]: [v] = 1 (👍), −1 (👎) o 0 (passa). Il gettone si scala subito; finiti 👍 e 👎
  /// arriva la ricarica. Quando hanno votato tutti il voto si chiude.
  static Future<void> castVote(String party, String requestId, String voter, int v) async {
    await PauseService.check(party, voter);
    final ref = localsRequests(party).doc(requestId);
    final pref = PartyService.players(party).doc(voter);
    await _db.runTransaction((tx) async {
      final r = (await tx.get(ref)).data();
      if (r == null) throw Exception('La prova è già finita');
      final voters = [for (final u in (r['voters'] as List? ?? const [])) '$u'];
      if (!voters.contains(voter)) throw Exception('Non voti questa prova');
      final votes = Map<String, dynamic>.from(r['votes'] as Map? ?? const {});
      if (votes.containsKey(voter)) return;
      // qualche secondo di tolleranza per gli orologi dei telefoni
      final until = voteUntilOf(r);
      if (r['voteClosed'] == true || (until != null && DateTime.now().isAfter(until.add(const Duration(seconds: 3))))) {
        throw Exception('Il voto è chiuso');
      }
      if (v != 0) {
        final p = (await tx.get(pref)).data() ?? const {};
        final left = spendVote(_i(p['votesUp'], kVotesStartUp), _i(p['votesDown'], kVotesStartDown), v.sign);
        if (left == null) throw Exception(v > 0 ? 'Non hai più voti positivi' : 'Non hai più voti negativi');
        tx.set(pref, {
          'votesUp': left.up,
          'votesDown': left.down,
          if (left.refilled) 'votesRefill': _i(p['votesRefill']) + 1,
        }, SetOptions(merge: true));
      }
      votes[voter] = v.sign;
      tx.update(ref, {
        'votes': votes,
        if (voters.every(votes.containsKey)) ..._closeFields(r, votes),
      });
    });
  }

  /// Chiude il voto (tempo finito): la CD della prova comprende i voti. Si può chiamare più volte.
  static Future<void> closeVote(String party, String requestId) async {
    final ref = localsRequests(party).doc(requestId);
    await _db.runTransaction((tx) async {
      final r = (await tx.get(ref)).data();
      if (r == null || r['voteClosed'] == true || r['voters'] is! List) return;
      // in pausa il tempo è fermo, e dopo una pausa la scadenza si è spostata: chi arriva prima non chiude
      if (isPaused((await tx.get(stateRef(party))).data())) return;
      final until = voteUntilOf(r);
      if (until != null && until.difference(DateTime.now()).inMilliseconds > 1500) return;
      tx.update(ref, _closeFields(r, r['votes'] as Map? ?? const {}));
    });
  }

  static Map<String, dynamic> _closeFields(Map<String, dynamic> r, Map votes) {
    final mod = voteModOf(votes);
    final base = _i(r['cd'], 10);
    return {'voteClosed': true, 'voteMod': mod, 'baseCd': base, 'cd': cdAfterVotes(base, mod)};
  }

  /// Cattura al tavolo: il giocatore tira il d20 e un altro giocatore (a rotazione) approva se ha fatto [cd] (i PS
  /// attuali del selvatico) o più. Restituisce chi approva (null se non c'è nessun altro giocatore: allora il dado lo tira la app).
  static Future<String?> requestCatch(String party,
      {required String uid,
      required String battleId,
      required String playerKey,
      required String wild,
      required int cd}) async {
    final approver = await _pickApprover(party, uid);
    if (approver == null) return null;
    await localsRequests(party).add({
      'uid': uid,
      'kind': 'capture',
      'cd': cd,
      'battleId': battleId,
      'playerKey': playerKey,
      'place': wild,
      'approver': approver,
      'at': FieldValue.serverTimestamp(),
    });
    return approver;
  }

  /// Risposta a una richiesta ai locali: il giocatore ha superato la CD ([great]: di 5 o più)?
  static Future<void> answerLocals(String party, String requestId, String uid,
      {required bool success, bool great = false, Map<String, int>? roll}) async {
    await sendLocals(party, uid, success: success, great: great, roll: roll);
    await localsRequests(party).doc(requestId).delete();
  }

  // ---------------------------------------------------------- capipalestra

  static CollectionReference<Map<String, dynamic>> zoneGyms(String party) =>
      PartyService.party(party).collection('zoneGyms');

  static Stream<QuerySnapshot<Map<String, dynamic>>> watchZoneGyms(String party) =>
      shared('zoneGyms:$party', () => zoneGyms(party).snapshots());

  /// Perché non puoi sfidare il capopalestra della tua zona adesso (null = puoi):
  /// devi essere nel suo settore ed essere rimasto nella zona per una fase intera
  /// (eri già lì all'inizio della fase in corso).
  static String? zoneGymBlock({required Map? pos, required Map<String, dynamic>? user, required int round}) {
    if (pos == null) return 'Non sei ancora sulla mappa';
    final zone = '${pos['zone']}';
    final sector = TableLayout.gymSector(zone);
    if (sector == null) return 'In ${zoneSpec(zone).name} non c’è un capopalestra';
    if (_i(pos['sector']) != sector) return 'Il capopalestra è a ${TableLayout.title(zone, sector)}';
    if (user?['wildEncounter'] is Map || user?['spotted'] is Map) return 'Prima risolvi quello che ti è successo';
    final since = _i(user?['zoneSince']);
    if (round <= since) {
      return 'Hai prenotato la sfida: resta in ${zoneSpec(zone).name} per una fase intera, potrai sfidarlo '
          '${whenLabel(since + 1, round)}';
    }
    return null;
  }

  /// Sfida il capopalestra della tua zona: battaglia contro un NPC (vittoria: monete e medaglia).
  /// La palestra della zona è chiusa per un evento? Bufera (Nevalta): chiusa finché dura, a meno di una passiva
  /// che protegge dalla zona. (Frana e marea chiudono la palestra bloccando il suo settore: serve la passiva.)
  static String? gymClosedReason(List<Map<String, dynamic>> events, String zone, {Mobility mob = Mobility.none}) {
    if (mob.shielded(zone)) return null;
    final storm = events.any((e) => e['zone'] == zone && e['status'] == 'active' && e['defId'] == 'neve_bufera');
    if (storm) return 'La palestra è chiusa per la bufera';
    final sector = TableLayout.gymSector(zone);
    if (sector != null && blockedSectors(events, zone, mob: mob).contains(sector)) {
      return 'La palestra è chiusa: il suo settore è bloccato';
    }
    return null;
  }

  /// Durante un evento nella sua zona il capopalestra è nel suo elemento (+[kGymEventDice] al dado), a meno di una
  /// passiva che protegge dalla zona.
  static bool gymInElement(List<Map<String, dynamic>> events, String zone, {Mobility mob = Mobility.none}) =>
      !mob.shielded(zone) && events.any((e) => e['zone'] == zone && e['status'] == 'active');

  /// Sfida al capopalestra di zona. Se la palestra è chiusa per un evento bisogna aspettare che finisca (o avere una
  /// passiva che protegge dalla zona).
  static Future<String> challengeZoneGym({required String party, required String uid, required String pk}) async {
    await PauseService.check(party, uid);
    await loadLayout(party);
    final st = (await stateRef(party).get()).data();
    final me = (await ItemService.userRef(uid).get()).data();
    final pos = me?['pos'] as Map?;
    final why = zoneGymBlock(pos: pos, user: me, round: _i(st?['round'], 1));
    if (why != null) throw Exception(why);
    final zone = '${pos!['zone']}';
    final gym = (await zoneGyms(party).doc(zone).get()).data();
    if (gym == null) throw Exception('Il capopalestra non c’è ancora: il Master deve avviare una nuova partita');
    final events = await activeEvents(party);
    final mob = await AbilityService.mobility(party, uid, me);
    final closed = gymClosedReason(events, zone, mob: mob);
    if (closed != null) throw Exception('$closed. Riapre quando finisce l’evento');
    return BattleService.createGymBattle(
        party: party, gymId: 'zona-$zone', gym: gym, uid: uid, pk: pk, npcDice: gymInElement(events, zone, mob: mob) ? kGymEventDice : 0);
  }

  // ---------------------------------------------------------- il Campione

  static DocumentReference<Map<String, dynamic>> championRef(String party) =>
      PartyService.party(party).collection('table').doc('champion');

  /// Sei alla Gilda? Al tavolo il suo settore dell'Hub, dal vivo tutto l'Hub centrale.
  static bool atGuild(Map? pos) => pos != null &&
      (kTableMode ? TableLayout.isGuild('${pos['zone']}', _i(pos['sector'])) : pos['zone'] == kGuildZone);

  static Stream<Map<String, dynamic>?> watchChampion(String party) =>
      shared('champion:$party', () => championRef(party).snapshots().map((d) => d.data()));

  /// Perché [user] non può sfidare il Campione (null = può): la via delle Palestre deve essere in gioco e completata
  /// (abbastanza medaglie della partita), bisogna essere alla Gilda ed esserci rimasti, nell'Hub, per una fase intera.
  static String? championBlock({required Map<String, dynamic>? st, required Map<String, dynamic>? user}) {
    if (!activeWays(st).contains(Way.palestre)) return 'La via delle Palestre non è in gioco';
    final badges = ((user?['gameBadges'] as List?) ?? const []).length;
    if (badges < winBadges(st)) return 'Servono ${winBadges(st)} medaglie di questa partita (ne hai $badges)';
    final pos = user?['pos'] as Map?;
    if (!atGuild(pos)) return kTableMode ? 'Il Campione è alla Gilda' : 'Il Campione è a Corteluce';
    if (user?['wildEncounter'] is Map || user?['spotted'] is Map) return 'Prima risolvi quello che ti è successo';
    final since = _i(user?['zoneSince']);
    final round = _i(st?['round'], 1);
    if (round <= since) return 'Resta a Corteluce per una fase intera: potrai sfidarlo ${whenLabel(since + 1, round)}';
    return null;
  }

  // --------------------------------------------------- il tuo leggendario

  /// Via della Cattura completata: il tuo leggendario compare in un settore impervio a caso di una zona in gioco (dal vivo
  /// in un settore a caso di una zona). Lo sai solo tu; gli altri ricevono l'avviso, non il posto.
  static Future<String> spawnMyLegendary(String party, String uid) async {
    if (kTableMode) await loadLayout(party);
    final zones = [for (final z in TableLayout.zonesInPlay) if (z.id != kGuildZone) z.id];
    final spots = <(String, int)>[];
    if (kTableMode) {
      for (final z in zones) {
        for (var n = 1; n <= TableLayout.count(z); n++) {
          if (TableLayout.typeOf(z, n) == SectorType.impervio) spots.add((z, n));
        }
      }
    }
    if (spots.isEmpty) {
      for (final z in zones) {
        for (var n = 1; n <= TableLayout.count(z); n++) {
          spots.add((z, n));
        }
      }
    }
    final at = spots[_rnd.nextInt(spots.length)];
    final type = zoneSpec(at.$1).type;
    final leader = await GymService.generateLeader(type, legendary: true);
    await ItemService.userRef(uid).set({
      'myLegendary': {'zone': at.$1, 'sector': at.$2, 'type': type, 'name': leader['pokemon'], 'leader': leader},
    }, SetOptions(merge: true));
    return '${leader['pokemon']} ti aspetta a ${myLegendaryPlace({'zone': at.$1, 'sector': at.$2})}';
  }

  /// Dove ti aspetta il tuo leggendario, per i testi.
  static String myLegendaryPlace(Map l) => kTableMode
      ? '${TableLayout.title('${l['zone']}', _i(l['sector']))} (${zoneSpec('${l['zone']}').name})'
      : '${zoneSpec('${l['zone']}').name}, ${LiveService.sectorLabel('${l['zone']}', l['sector'])}';

  /// Perché [user] non può sfidare il suo leggendario adesso (null = può).
  static String? myLegendaryBlock(Map<String, dynamic>? user) {
    final l = user?['myLegendary'];
    if (l is! Map) return 'Completa prima le catture';
    final pos = user?['pos'] as Map?;
    final here = pos != null && pos['zone'] == l['zone'] && (!kTableMode || _i(pos['sector']) == _i(l['sector']));
    if (!here) return 'Ti aspetta a ${myLegendaryPlace(l)}';
    if (user?['wildEncounter'] is Map || user?['spotted'] is Map) return 'Prima risolvi quello che ti è successo';
    return null;
  }

  /// Sfida al tuo leggendario: chi lo batte vince la partita (Maestro Pokémon). Non si cattura.
  static Future<String> challengeMyLegendary({required String party, required String uid, required String pk}) async {
    final me = (await ItemService.userRef(uid).get()).data();
    final why = myLegendaryBlock(me);
    if (why != null) throw Exception(why);
    final l = Map<String, dynamic>.from(me!['myLegendary'] as Map);
    return BattleService.createGymBattle(
      party: party,
      gymId: 'leggendario-$uid',
      gym: {'name': '${l['name']} leggendario', 'type': l['type'], 'leader': l['leader']},
      uid: uid,
      pk: pk,
      extra: {'personalLegendary': true},
    );
  }

  /// Sfida al Campione: chi lo batte vince la partita. Se perde valgono le regole della sconfitta e può riprovare.
  static Future<String> challengeChampion({required String party, required String uid, required String pk}) async {
    await loadLayout(party);
    final st = (await stateRef(party).get()).data();
    final me = (await ItemService.userRef(uid).get()).data();
    final why = championBlock(st: st, user: me);
    if (why != null) throw Exception(why);
    final champ = (await championRef(party).get()).data();
    if (champ == null) throw Exception('Il Campione non c’è ancora: il Master deve avviare una nuova partita');
    return BattleService.createGymBattle(party: party, gymId: 'campione', gym: champ, uid: uid, pk: pk, extra: {'champion': true});
  }


  // ------------------------------------------------------- azioni di settore

  /// Tracce recenti (ancora visibili) lasciate da altri giocatori nel settore.
  static List<Map<String, dynamic>> _visibleTracesIn(List<Map<String, dynamic>> all, String zone, int sector, String uid) {
    final round = TableClock.round;
    return [
      for (final t in all)
        if (t['old'] != true &&
            t['uid'] != uid &&
            t['zone'] == zone &&
            _i(t['sector']) == sector &&
            traceVisible(t, round))
          t,
    ];
  }

  /// Azione di settore (Esplorazione). Con prova: spende l'azione e manda la richiesta all'approvatore di turno
  /// (che risponde con [answerCheck]). Riposare: effetto subito. Restituisce un messaggio per il giocatore.
  static Future<String> sectorAction(String party, String uid, String id) async {
    await PauseService.check(party, uid);
    final me = (await ItemService.userRef(uid).get()).data();
    final pos = me?['pos'] as Map?;
    if (pos == null) throw Exception('Non sei ancora sulla mappa');
    if (me?['wildEncounter'] is Map) throw Exception('Prima affronta o sfuggi al Pokémon selvatico');
    if (me?['spotted'] is Map) throw Exception('Ti hanno notato: prima elùdili (azione o Cristallo di fumo)');
    await loadLayout(party);
    final zone = '${pos['zone']}';
    final sector = _i(pos['sector']);
    final type = TableLayout.typeOf(zone, sector);
    if (!SectorAction.allowed(id, type)) throw Exception('${SectorAction.label(id)} non si può fare in questo settore');
    if (!SectorAction.needsCheck(id)) {
      // Riposare: nessuna prova
      final pk = await activePokemon(uid, me);
      if (pk == null) throw Exception('Nessun Pokémon');
      if (ItemService.isActive(me?['koUntil'])) throw Exception('Il tuo Pokémon è esausto: aspetta il recupero');
      await _spend(party, uid, kSectorActionCost, kind: id);
      final pref = ItemService.userRef(uid).collection('Pokemon').doc(pk);
      final p = (await pref.get()).data() ?? {};
      final hp = BattleService.currentHp(p), en = BattleService.startEnergy(p);
      final newHp = min(maxHpOf(p), hp + kRestHp), newEn = min(kBaseEnergy, en + kRestEnergy);
      await pref.set({'currentHp': newHp, 'currentEnergy': newEn, 'currentStatus': FieldValue.delete()}, SetOptions(merge: true));
      return 'Hai riposato: +${newHp - hp} PS, +${newEn - en} energie, nessuno status alterato';
    }
    final pending = await localsRequests(party).where('uid', isEqualTo: uid).get();
    if (pending.docs.isNotEmpty) throw Exception('Hai già una prova in attesa: aspetta la risposta');
    var cd = SectorAction.fixedCd(id);
    if (cd == null) {
      final all = (await PartyService.party(party).collection('traces').get()).docs.map((d) => d.data()).toList();
      final total = _visibleTracesIn(all, zone, sector, uid).fold<int>(0, (a, t) => a + _i(t['strength'], kTraceBaseStrength));
      cd = followCd(total);
    }
    // Scalare è una prova fisica: metà della Forza abbassa la CD (chi approva vede solo il numero da fare)
    var strength = 0;
    if (id == SectorAction.climb) {
      strength = strengthCheckBonus(await AbilityService.pokemonOf(uid, me));
      cd = max(1, cd - strength);
    }
    await _spend(party, uid, kSectorActionCost, kind: id);
    final place = '${zoneSpec(zone).name}, settore $sector${type == null ? '' : ' (${type.label.toLowerCase()})'}';
    final approver = await _pickApprover(party, uid);
    final vote = await _openVote(party, uid);
    final req = await localsRequests(party).add({
      'uid': uid,
      'kind': id,
      'cd': cd,
      'place': place,
      'approver': approver,
      'at': FieldValue.serverTimestamp(),
      ...vote,
    });
    final forza = strength > 0 ? ' (la tua Forza ha già abbassato la CD di $strength)' : '';
    if (await _soloRoll(party, req.id)) return 'Il dado l’ha tirato la app$forza';
    if (vote.isNotEmpty) return 'Racconta in una frase cosa fai, senza dire dove sei: il tavolo vota, poi tiri il dado$forza';
    return 'Tira il dado: ${approver ?? 'un altro giocatore'} ti dirà se hai fatto $cd o più$forza';
  }

  /// L'approvatore risponde a una prova di settore: se è riuscita la app applica l'effetto.
  /// Il giocatore vede l'esito in una scheda (`Users/{uid}.localsInfo`, con il titolo dell'azione).
  /// L'approvatore ([by]) risponde a una prova: [success] = ha fatto la CD o più, [great] = 5 o più sopra la CD.
  /// Partita in solitario: non c'è nessuno che approvi, il d20 lo tira la app (CD compresa, come al tavolo). Il tiro resta
  /// sulla prova (`roll`) e finisce nella scheda dell'esito. false se non è una partita in solitario.
  static Future<bool> _soloRoll(String party, String requestId) async {
    if (!isSolo((await stateRef(party).get()).data())) return false;
    final ref = localsRequests(party).doc(requestId);
    final r = (await ref.get()).data();
    if (r == null) return true;
    final cd = _i(r['cd'], 10);
    final d = 1 + _rnd.nextInt(20);
    await ref.update({'roll': d});
    await answerCheck(party, requestId, success: d >= cd, great: d >= cd + 5);
    return true;
  }

  /// Il tiro della app in solitario: {d20, cd}, o null.
  static Map<String, int>? _soloRollOf(Map<String, dynamic> r) =>
      r['roll'] is num ? {'d20': _i(r['roll']), 'cd': _i(r['cd'], 10)} : null;

  static Future<void> answerCheck(String party, String requestId, {required bool success, bool great = false, String? by}) async {
    await PauseService.check(party, by);
    final ref = localsRequests(party).doc(requestId);
    final r = (await ref.get()).data();
    if (r == null) return;
    if (by != null && r['approver'] != null && r['approver'] != by) throw Exception('Questa prova la approva ${r['approver']}');
    if (r['failed'] == true) return; // aspetta che il giocatore decida sul Quadrifoglio
    if (r['voters'] is List && (r['voters'] as List).isNotEmpty && r['voteClosed'] != true) {
      throw Exception('Il tavolo sta ancora votando');
    }
    final uid = '${r['uid']}';
    // Quadrifoglio: prova fallita, chi ha tirato può ritirare il d20 (una volta per prova)
    if (!success && r['clover'] != true && await ItemService.hasClover(uid)) {
      await ref.update({'failed': true});
      return;
    }
    return _finishCheck(party, requestId, r, success: success, great: great);
  }

  /// Risposta al Quadrifoglio dopo una prova fallita: [use] = ritiri il d20 (si consuma) e chi approva giudica il nuovo
  /// tiro; altrimenti la prova resta fallita.
  static Future<void> answerCheckClover(String party, String requestId, String uid, {required bool use}) async {
    await PauseService.check(party, uid);
    final ref = localsRequests(party).doc(requestId);
    final r = (await ref.get()).data();
    if (r == null || r['failed'] != true || r['uid'] != uid) return;
    if (use) {
      await ItemService.consume(uid, ItemId.quadrifoglio);
      await ref.update({'failed': FieldValue.delete(), 'clover': true});
      await _soloRoll(party, requestId); // in solitario il nuovo tiro lo fa subito la app
      return;
    }
    await _finishCheck(party, requestId, r, success: false);
  }

  static Future<void> _finishCheck(String party, String requestId, Map<String, dynamic> r,
      {required bool success, bool great = false}) async {
    final ref = localsRequests(party).doc(requestId);
    // una risposta sola, anche se arriva da due telefoni (dopo 10 secondi si può riprovare, se il primo si è chiuso)
    final now = DateTime.now().millisecondsSinceEpoch;
    final mine = await _db.runTransaction<bool>((tx) async {
      final d = (await tx.get(ref)).data();
      if (d == null || now - _i(d['finishing']) < 10000) return false;
      tx.update(ref, {'finishing': now});
      return true;
    });
    if (!mine) return;
    final uid = '${r['uid']}';
    final kind = r['kind'] as String?;
    if (kind == null || kind == 'locals') {
      return answerLocals(party, requestId, uid, success: success, great: great, roll: _soloRollOf(r));
    }
    if (kind == 'capture') {
      await ref.delete();
      await BattleService.resolveCatch(battleId: '${r['battleId']}', playerKey: '${r['playerKey']}', success: success);
      return;
    }
    final round = _i((await stateRef(party).get()).data()?['round'], 1);
    final uref = ItemService.userRef(uid);
    final lines = <String>[];
    if (success) {
      switch (kind) {
        case SectorAction.bargain:
          await uref.set({'bargainUntil': round}, SetOptions(merge: true));
          lines.add('Per il resto della ${kTableTurns ? 'turno' : 'fase'} ogni acquisto all’emporio costa '
              '$kBargainDiscount moneta in meno (minimo 1).');
        case SectorAction.follow:
          lines.addAll(await _followLines(party, uid));
        case SectorAction.erase:
          lines.add(await _eraseMyTrace(party, uid)
              ? 'La traccia che hai lasciato entrando qui ora è debole.'
              : 'Non c’era nessuna tua traccia da cancellare qui.');
        case SectorAction.climb:
          await uref.set({'moveDiscount': 1}, SetOptions(merge: true));
          lines.add('Il tuo prossimo spostamento costa 1 azione in meno.');
      }
    }
    await uref.set({
      'localsInfo': {
        'title': SectorAction.label(kind),
        'place': r['place'] ?? '',
        'success': success,
        'lines': lines,
        'failText': 'Prova non riuscita: hai perso solo l’azione.',
        'round': round,
        if (_soloRollOf(r) != null) 'roll': _soloRollOf(r),
      },
    }, SetOptions(merge: true));
    await ref.delete();
  }

  /// Seguire le tracce: la traccia più forte di chi è già ripartito da qui, letta secondo la sua forza.
  static Future<List<String>> _followLines(String party, String uid) async {
    final pos = (await ItemService.userRef(uid).get()).data()?['pos'] as Map?;
    final zone = '${pos?['zone']}';
    final sector = _i(pos?['sector']);
    final all = (await PartyService.party(party).collection('traces').get()).docs.map((d) => d.data()).toList();
    final arrivals = _visibleTracesIn(all, zone, sector, uid).where((t) => t['kind'] == 'move').toList()
      ..sort((a, b) {
        final s = _i(b['strength'], 1).compareTo(_i(a['strength'], 1));
        return s != 0 ? s : _i(b['round']).compareTo(_i(a['round']));
      });
    for (final t in arrivals) {
      // "chiusa": lo stesso giocatore è poi ripartito da questo settore
      final leave = all.where((x) =>
          x['uid'] == t['uid'] &&
          x['kind'] == 'move' &&
          x['fromZone'] == zone &&
          _i(x['fromSector']) == sector &&
          _i(x['round']) >= _i(t['round']));
      if (leave.isEmpty) continue;
      final out = leave.reduce((a, b) => _i(a['round']) <= _i(b['round']) ? a : b);
      final str = _i(t['strength'], kTraceBaseStrength);
      final dest = out['zone'] == zone
          ? TableLayout.title(zone, _i(out['sector']))
          : '${TableLayout.title('${out['zone']}', _i(out['sector']))} (${zoneSpec('${out['zone']}').name})';
      final from = t['fromZone'] == null
          ? 'chissà dove'
          : (t['fromZone'] == zone
              ? TableLayout.title(zone, _i(t['fromSector']))
              : '${TableLayout.title('${t['fromZone']}', _i(t['fromSector']))} (${zoneSpec('${t['fromZone']}').name})');
      return [
        switch (str) {
          <= 1 => 'Traccia debole: qualcuno è passato di qui (${roundRef(t['round'])}).',
          2 => 'Traccia chiara: qualcuno è passato di qui ed è andato verso $dest (${roundRef(t['round'])}).',
          _ => 'Traccia evidente: ${t['uid']} è passato di qui, veniva da $from ed è andato verso $dest '
              '(${roundRef(t['round'])}).',
        },
      ];
    }
    return ['Non trovi tracce da seguire: nessuno è ripartito da qui di recente.'];
  }

  /// Cancellare le tracce: la tua traccia più recente nel settore in cui sei (ingresso o lotta) torna a forza 1.
  static Future<bool> _eraseMyTrace(String party, String uid) async {
    final pos = (await ItemService.userRef(uid).get()).data()?['pos'] as Map?;
    final mine = (await PartyService.party(party).collection('traces').where('uid', isEqualTo: uid).get())
        .docs
        .where((d) =>
            (d.data()['kind'] == 'move' || d.data()['kind'] == 'fight') &&
            d.data()['zone'] == pos?['zone'] &&
            _i(d.data()['sector']) == _i(pos?['sector']))
        .toList()
      ..sort((a, b) => _i(b.data()['round']).compareTo(_i(a.data()['round'])));
    if (mine.isEmpty) return false;
    // anche la traccia di una lotta torna debole e non dura più un giorno intero
    await mine.first.reference.update({'strength': 1, 'minRounds': FieldValue.delete()});
    return true;
  }

  /// Il giocatore chiude il messaggio dei locali.
  static Future<void> dismissLocals(String uid) =>
      ItemService.userRef(uid).update({'localsInfo': FieldValue.delete()});

  /// I locali raccontano l'ultima lotta della regione (segni-settore.md 4): anche con la prova fallita confermano
  /// che c'è stata; riuscita dicono dove e quando, riuscita di 5 o più anche il tipo di uno dei Pokémon. Mai i nomi.
  static Future<List<String>> _localsFight(String party, String uid, String zone,
      {required bool success, bool great = false}) async {
    if (!kTableMode) return const [];
    final round = TableClock.round;
    final fights = (await _marks(party)).where((m) => m['zone'] == zone && fightCounts(m, uid, round)).toList()
      ..sort((a, b) => _i(b['round']).compareTo(_i(a['round'])));
    if (fights.isEmpty) return const [];
    final m = fights.first;
    final types = [for (final t in (m['types'] as List?) ?? const []) '$t'];
    return [
      localsFightLine(m, round,
          success: success,
          place: TableLayout.title(zone, _i(m['sector'])),
          type: great && types.isNotEmpty ? types[_rnd.nextInt(types.length)] : null),
    ];
  }

  static Future<List<String>> _localsLines(String party, String uid) async {
    final pos = (await ItemService.userRef(uid).get()).data()?['pos'] as Map?;
    final zone = '${pos?['zone']}';
    final zoneName = zoneSpec(zone).name;
    final lines = <String>[];
    final round = TableClock.round;
    final traces = kOpenPositions ? const <Map<String, dynamic>>[] : (await PartyService.party(party).collection('traces').get()).docs.map((d) => d.data()).where((t) =>
        t['old'] != true && t['uid'] != uid && t['zone'] == zone && _i(t['round']) >= round - kLocalsRounds);
    for (final t in traces) {
      final s = _i(t['strength'], kTraceBaseStrength);
      // il settore si chiama col suo titolo (es. "Cittadino 2"), non "settore N"
      final where = TableLayout.title(zone, _i(t['sector']));
      final what = switch (t['kind']) {
        'search' => 'stato visto cercare qualcosa a',
        'fight' => 'stato visto lottare a',
        'shop' => 'stato visto comprare qualcosa a',
        'locals' => 'stato visto fare domande a',
        _ => 'passato da',
      };
      lines.add('${t['uid']} è $what $where '
          '(${roundRef(t['round'])}, traccia ${traceStrengthLabel(s)})');
    }
    if (traces.isEmpty && !kOpenPositions) {
      lines.add(kTableTurns
          ? 'Negli ultimi $kLocalsRounds giri non è passato nessuno per $zoneName'
          : 'Nelle ultime $kLocalsRounds fasi del giorno non è passato nessuno per $zoneName');
    }
    for (final d in (await eventsCol(party).get()).docs) {
      final e = d.data();
      if (e['zone'] != zone || (e['status'] != 'announced' && e['status'] != 'scheduled')) continue;
      final start = _i(e['startRound']);
      if (start >= kManualStart || start - round > kWeatherLookahead + 1) continue;
      lines.add('Si dice che presto in $zoneName ci sarà: ${e['name']}');
    }
    if (lines.isEmpty) lines.add('Nessun evento in arrivo a $zoneName');
    return lines;
  }

  // ------------------------------------------------------------- rifugi

  /// Consiglio della Gilda, Tregua: nella regione scelta i giocatori non possono sfidarsi (né con Sfida, priorità o
  /// imboscata). Capipalestra, selvatici e leggendario restano.
  static Future<void> assertNoTruce(String party, List<String> uids) async {
    final st = (await stateRef(party).get()).data();
    final e = councilEffect(st);
    if (e == null || e['key'] != Council.tregua) return;
    for (final u in uids) {
      final z = ((await ItemService.userRef(u).get()).data()?['pos'] as Map?)?['zone'];
      if (z != null && z == e['zone']) {
        throw Exception('Oggi a ${zoneSpec('$z').name} c’è la tregua del Consiglio: niente sfide tra giocatori');
      }
    }
  }

  /// Nessuno può sfidare chi è in un settore rifugio (solo tavolo; i capipalestra e i selvatici sì).
  static Future<void> assertNotInRefuge(String uid, {bool me = true}) async {
    if (!kTableMode) return;
    final party = await PartyService.actualParty(uid);
    if (party == null) return;
    await loadLayout(party);
    final pos = (await ItemService.userRef(uid).get()).data()?['pos'] as Map?;
    if (pos == null) return;
    if (TableLayout.typeOf('${pos['zone']}', _i(pos['sector'])) == SectorType.rifugio) {
      throw Exception(me ? 'Sei in un rifugio: qui non si combatte tra giocatori' : '$uid è in un rifugio: non può essere sfidato');
    }
  }

  // ------------------------------------------------------- incontri selvatici

  /// Genera il Pokémon selvatico (tipo della zona, forza simile alla tua) e lo mette in attesa
  /// su `Users/{uid}.wildEncounter` finché il giocatore non sceglie se affrontarlo o fuggire.
  static Future<String> _startWildEncounter(String uid, String zone, int sector) async {
    // famiglia estratta dalla tabella della zona, poi un tipo a caso della famiglia (abilita.md)
    final w = pickWild(zone, rnd: _rnd);
    // selvatici più deboli di un giocatore: kWildStatPoints punti, kWildHp PS, 3 mosse leggere (si possono catturare)
    final leader = await GymService.generateLeader(w.type, wild: true, statPoints: kWildStatPoints);
    await ItemService.userRef(uid).set({
      'wildEncounter': {
        'zone': zone,
        'sector': sector,
        'type': w.type,
        'family': w.family,
        'name': leader['pokemon'],
        'leader': leader,
        'at': FieldValue.serverTimestamp(), // da qui partono i [kWildDecideSeconds] secondi per scegliere
      },
    }, SetOptions(merge: true));
    return '${leader['pokemon']}';
  }

  /// Fuga dall'incontro selvatico: costa [kWildFleeCost] azione (se non ne hai, la perdi al prossimo turno).
  /// Con le posizioni visibili si tira d20 + Destrezza: da [kOpenFleeCd] in su la fuga è gratis. Restituisce il tiro da
  /// mostrare (null = niente da dire).
  static Future<String?> fleeWild(String party, String uid) async {
    await PauseService.check(party, uid);
    final msg = await _fleeWild(party, uid);
    await trainerSeenNotice(party, uid);
    return msg;
  }

  static Future<String?> _fleeWild(String party, String uid) async {
    final uref = ItemService.userRef(uid);
    final u = (await uref.get()).data();
    if (u?['wildEncounter'] is! Map) throw Exception('Non c’è nessun Pokémon selvatico');
    if ((await AbilityService.passives(uid, u)).contains(Ab.nido)) {
      // Nido: dagli incontri selvatici fuggi senza costo
      await uref.set({'wildEncounter': FieldValue.delete()}, SetOptions(merge: true));
      return null;
    }
    if (kOpenPositions) {
      final dex = dexterityBonus(_i((await _stats(uid))?['Vel']));
      final roll = _rnd.nextInt(20) + 1;
      final free = fleeIsFree(roll, dex);
      // l'incontro si chiude in transazione: due tocchi insieme non pagano due volte
      final mine = await _db.runTransaction<bool>((tx) async {
        if ((await tx.get(uref)).data()?['wildEncounter'] is! Map) return false;
        tx.set(uref, {'wildEncounter': FieldValue.delete()}, SetOptions(merge: true));
        return true;
      });
      if (!mine) return null;
      if (!free) await _spend(party, uid, kWildFleeCost, kind: ActKind.forced);
      return '🎲 $roll ${dex < 0 ? '−' : '+'} ${dex.abs()} Destrezza = ${roll + dex}: '
          '${free ? 'fuggi senza costo' : 'fuggi, ma ti costa $kWildFleeCost azione'}';
    }
    if (!kTableTurns) {
      await _spend(party, uid, kWildFleeCost, kind: ActKind.forced);
      await uref.set({'wildEncounter': FieldValue.delete()}, SetOptions(merge: true));
      return null;
    }
    final st = (await stateRef(party).get()).data();
    final mine = st?['order'] is List && List<String>.from(st!['order'] as List)[_i(st['idx'])] == uid;
    if (mine && _i(st['actionsLeft']) >= kWildFleeCost) {
      await _spend(party, uid, kWildFleeCost);
      await uref.set({'wildEncounter': FieldValue.delete()}, SetOptions(merge: true));
    } else {
      await uref.set({'wildEncounter': FieldValue.delete(), 'actionPenalty': FieldValue.increment(kWildFleeCost)},
          SetOptions(merge: true));
    }
    return null;
  }

  /// Affronta il Pokémon selvatico: battaglia contro un NPC, come con i capipalestra.
  /// Con [ambush] (non hai scelto in tempo) il selvatico attacca per primo: nel primo turno subisci il suo colpo senza agire.
  static Future<String> fightWild({required String party, required String uid, required String pk, bool ambush = false}) async {
    await PauseService.check(party, uid);
    final uref = ItemService.userRef(uid);
    final w = (await uref.get()).data()?['wildEncounter'];
    if (w is! Map) throw Exception('Non c’è nessun Pokémon selvatico');
    // niente due lotte se due schermi scadono insieme
    if (_wildStarting.contains(uid)) throw Exception('La lotta sta già partendo');
    _wildStarting.add(uid);
    try {
      return await _fightWild(party, uid, pk, w, ambush);
    } finally {
      _wildStarting.remove(uid);
    }
  }

  static final Set<String> _wildStarting = {};

  /// Quando scade il tempo per scegliere davanti al selvatico (null se non c'è un incontro o non ha l'ora d'inizio).
  static DateTime? wildDeadline(Map? wild) {
    final at = wild?['at'];
    return at is Timestamp ? at.toDate().add(const Duration(seconds: kWildDecideSeconds)) : null;
  }

  static Future<String> _fightWild(String party, String uid, String pk, Map w, bool ambush) async {
    final uref = ItemService.userRef(uid);
    final id = await BattleService.createGymBattle(
      party: party,
      gymId: 'wild-$uid',
      gym: {'name': '${w['name']} selvatico', 'type': w['type'], 'leader': w['leader']},
      uid: uid,
      pk: pk,
      extra: {'wild': true, 'zone': w['zone'], 'wildType': w['type'], 'family': w['family']},
      npcHp: kWildHp,
    );
    await uref.set({'wildEncounter': FieldValue.delete()}, SetOptions(merge: true));
    if (ambush) await BattleService.ambushOpening(id);
    return id;
  }

  /// Controlla (senza modificare nulla) che sia il turno del giocatore (fasi del giorno: che la partita sia iniziata).
  static Future<void> assertMyTurn(String party, String uid) async {
    final s = (await stateRef(party).get()).data();
    if (!kTableTurns) {
      if (s == null || s['started'] != true) throw Exception('La partita non è ancora iniziata');
      return;
    }
    _checkTurn(s, uid);
  }

  /// Cristallo del tempo con le fasi del giorno: la prossima azione ignora "mai due volte di fila" e "mai due uguali".
  static Future<void> grantFreeAction(String uid) =>
      ItemService.userRef(uid).set({'freeAction': true}, SetOptions(merge: true));

  /// Cristallo del tempo: aggiunge al turno corrente altre azioni (quante ne ha un turno).
  static Future<void> grantActions(String party, String uid) {
    final ref = stateRef(party);
    return _db.runTransaction<void>((tx) async {
      final s = (await tx.get(ref)).data();
      _checkTurn(s, uid);
      tx.update(ref, {'actionsLeft': _i(s!['actionsLeft']) + _i(s['actionsPerTurn'])});
    });
  }

  static Future<bool> _checkTrap(String party, String uid, String zone, int sector) async {
    if ((await AbilityService.passives(uid)).contains(Ab.attraversamuri)) return false; // Attraversamuri
    final q = await trapsCol(party)
        .where('active', isEqualTo: true)
        .where('zone', isEqualTo: zone)
        .where('sector', isEqualTo: sector)
        .get();
    for (final t in q.docs) {
      if (t.data()['ownerUid'] == uid) continue;
      final hit = await _db.runTransaction<bool>((tx) async {
        final d = (await tx.get(t.reference)).data();
        if (d == null || d['active'] != true) return false;
        tx.update(t.reference, {'active': false, 'triggeredBy': uid});
        if (kTableTurns) {
          tx.set(ItemService.userRef(uid), {'trappedSkip': FieldValue.increment(1)}, SetOptions(merge: true));
        }
        return true;
      });
      // Scudo magico: la Trappola scatta ma non ti blocca
      if (hit && await AbilityService.shieldSaves(uid)) {
        if (kTableTurns) await ItemService.userRef(uid).set({'trappedSkip': FieldValue.increment(-1)}, SetOptions(merge: true));
        await AbilityService.notice(party, [uid], '🛡️ Scudo magico: è scattata una Trappola, ma l’hai evitata');
        return false;
      }
      // fasi del giorno: perdi kTrapWaitActions azioni (contano come usate)
      if (hit && !kTableTurns) await loseActions(party, uid, kTrapWaitActions);
      if (hit) return true;
    }
    return false;
  }

  /// Zone dove il Cristallo risonatore non vede nessuno (es. nebbia).
  static Future<Set<String>> radarHiddenZones(String party) async => {
        for (final e in await activeEvents(party))
          if (eventDef(e['defId'] as String).hideRadar) e['zone'] as String,
      };

  /// Bonus di danno per tipo di mossa nella zona del giocatore (chiavi in minuscolo).
  static Future<Map<String, int>> zoneBonusFor(String? party, String uid) async {
    if (party == null) return {};
    final user = (await ItemService.userRef(uid).get()).data();
    final pos = user?['pos'] as Map?;
    final zone = pos?['zone'];
    if (zone == null || (await AbilityService.shieldedZones(uid, user)).contains(zone)) return {};
    final out = <String, int>{};
    for (final e in await activeEvents(party)) {
      if (e['zone'] != zone) continue;
      eventDef(e['defId'] as String).typeBonus.forEach((t, b) {
        out[t.toLowerCase()] = (out[t.toLowerCase()] ?? 0) + b;
      });
    }
    // Pioggia: per 1 giro il bonus Fuoco degli eventi della zona è annullato
    if (effectsAt(await AbilityService.activeEffects(party), Ab.pioggia, '$zone').isNotEmpty) out.remove('fuoco');
    return out;
  }

  // ---------------------------------------------------------- eventi di zona

  /// Chiamata a ogni nuovo giro: annuncia, avvia e chiude gli eventi.
  static Future<void> advanceEvents(String party, int round) async {
    final snap = await eventsCol(party).get();
    for (final d in snap.docs) {
      final e = d.data();
      final status = e['status'] as String? ?? 'scheduled';
      final ann = _i(e['announceRound']), start = _i(e['startRound']), end = _i(e['endRound']);
      if (status == 'ended') continue;
      if (round > end) {
        await d.reference.update({'status': 'ended'});
      } else if (round >= start && status != 'active') {
        await _activate(party, d);
      } else if (status == 'scheduled' && round >= ann && round < start) {
        await d.reference.update({'status': 'announced'});
      }
    }
  }

  static Future<void> _activate(String party, DocumentSnapshot<Map<String, dynamic>> d) async {
    final e = d.data()!;
    final def = eventDef(e['defId'] as String);
    final zone = e['zone'] as String;
    final spec = zoneSpec(zone);
    final update = <String, dynamic>{'status': 'active'};
    if (kTableMode) await loadLayout(party); // numero e tipo dei settori della partita

    if (def.blockSectors > 0) {
      final all = List<int>.generate(spec.sectors, (i) => i + 1)..shuffle(_rnd);
      update['blocked'] = all.take(min(def.blockSectors, spec.sectors - 1)).toList()..sort();
    }
    if (def.legendary) {
      final name = spec.legendaries[_rnd.nextInt(spec.legendaries.length)];
      update['leader'] = await GymService.generateLeader(spec.type, legendary: true, pokemon: name);
      update['legendaryName'] = name;
      if (kTableMode) {
        // compare solo in un settore impervio (se la zona non ne ha, in uno qualsiasi)
        final rough = [
          for (var s = 1; s <= spec.sectors; s++)
            if (TableLayout.typeOf(zone, s) == SectorType.impervio) s,
        ];
        final pool = rough.isNotEmpty ? rough : [for (var s = 1; s <= spec.sectors; s++) s];
        update['sector'] = pool[_rnd.nextInt(pool.length)];
      }
    }
    await d.reference.update(update);

    if (def.actionPenalty > 0) {
      final players = await PartyService.players(party).get();
      for (final p in players.docs) {
        final user = (await ItemService.userRef(p.id).get()).data();
        final pos = user?['pos'] as Map?;
        if (pos?['zone'] == zone && !(await AbilityService.shieldedZones(p.id, user)).contains(zone)) {
          if (kTableMode && !kTableTurns) {
            await loseActions(party, p.id, def.actionPenalty); // fasi del giorno: azioni perse
            continue;
          }
          await ItemService.userRef(p.id).set(
              kTableMode
                  ? {'actionPenalty': FieldValue.increment(def.actionPenalty)}
                  // dal vivo le azioni perse diventano un'attesa
                  : LiveService.addBusy(user, def.actionPenalty * kLivePenaltyMinutes),
              SetOptions(merge: true));
        }
      }
    }
  }

  /// Mercato / raccolto: una volta sola, chi è nella zona prende uno strumento a caso.
  static Future<String> claimEventItem(String party, String eventId, String uid) async {
    await PauseService.check(party, uid);
    final ref = eventsCol(party).doc(eventId);
    final uref = ItemService.userRef(uid);
    final limit = await ItemService.bagLimit(uid);
    final lucky = (await AbilityService.passives(uid)).contains(Ab.fortuna) && _rnd.nextDouble() < kLuckChance;
    late String got;
    await _db.runTransaction<void>((tx) async {
      final e = (await tx.get(ref)).data();
      final u = (await tx.get(uref)).data() ?? {};
      if (e == null || e['status'] != 'active') throw Exception('L’evento non è più attivo');
      final def = eventDef(e['defId'] as String);
      if (!def.claimItem) throw Exception('Questo evento non regala strumenti');
      if ((u['pos'] as Map?)?['zone'] != e['zone']) throw Exception('Devi essere nella zona dell’evento');
      if (!kTableMode) LiveService.assertNotBusy(u);
      final claimed = List<String>.from(e['claimedBy'] as List? ?? []);
      if (claimed.contains(uid)) throw Exception('Hai già preso il tuo strumento');
      final pool = [
        for (final k in def.claimPool ?? ItemService.dropKeys())
          if (itemIdOf(k) case final id? when itemInPlay(id)) k,
      ];
      final id = pool[_rnd.nextInt(pool.length)];
      final inv = ItemService.readInventory(u);
      if (!ItemService.addItem(inv, id, 1, limit)) throw Exception('Borsa piena ($limit oggetti): fai posto e riprova');
      // Fortuna: 25% di prenderne due
      final twice = lucky && ItemService.addItem(inv, id, 1, limit);
      tx.update(ref, {'claimedBy': [...claimed, uid]});
      tx.set(uref, {'inventory': inv, ...ItemService.foundFields(twice ? 2 : 1)}, SetOptions(merge: true));
      got = '${itemDef(ItemId.values.firstWhere((i) => i.name == id)).name}${twice ? ' (×2, Fortuna)' : ''}';
    });
    await ItemService.checkFound(uid, party); // Cacciatore di tesori
    return got;
  }

  /// Sfida al leggendario risvegliato (stessa meccanica dei capipalestra).
  static Future<String> challengeLegendary({
    required String party,
    required String eventId,
    required String uid,
    required String pk,
    required Future<String> Function(Map<String, dynamic> gym, Map<String, dynamic> extra) createBattle,
  }) async {
    await PauseService.check(party, uid);
    final e = (await eventsCol(party).doc(eventId).get()).data();
    if (e == null || e['status'] != 'active' || e['legendary'] != true) {
      throw Exception('Il leggendario non è più qui');
    }
    if (e['defeatedBy'] != null) throw Exception('Il leggendario è già stato sconfitto');
    final pos = (await ItemService.userRef(uid).get()).data()?['pos'] as Map?;
    if (pos?['zone'] != e['zone']) throw Exception('Devi essere in ${zoneSpec(e['zone'] as String).name}');
    if (kTableMode && e['sector'] != null && _i(pos?['sector']) != _i(e['sector'])) {
      throw Exception('Il leggendario è nel settore ${e['sector']}: raggiungilo');
    }
    final spec = zoneSpec(e['zone'] as String);
    return createBattle(
      {'name': e['legendaryName'] ?? 'Leggendario', 'type': spec.type, 'leader': e['leader']},
      {'legendary': true, 'eventId': eventId},
    );
  }

  /// Ricompensa al primo che batte il leggendario: 2 strumenti a caso. Restituisce il testo.
  static Future<String?> rewardLegendary(String party, String eventId, String uid) async {
    final ref = eventsCol(party).doc(eventId);
    final uref = ItemService.userRef(uid);
    final limit = await ItemService.bagLimit(uid);
    final drops = await ItemService.luckyDrops(uid, [ItemService.randomDrop(rnd: _rnd), ItemService.randomDrop(rnd: _rnd)],
        rnd: _rnd); // Fortuna
    String? text;
    await _db.runTransaction<void>((tx) async {
      final e = (await tx.get(ref)).data();
      final u = (await tx.get(uref)).data() ?? {};
      if (e == null || e['defeatedBy'] != null) return;
      final inv = ItemService.readInventory(u);
      final names = <String>[];
      var got = 0;
      for (final id in drops) {
        final ok = ItemService.addItem(inv, id.name, 1, limit);
        if (ok) got++;
        names.add(ok ? itemDef(id).name : '${itemDef(id).name} (borsa piena: perso)');
      }
      tx.update(ref, {'defeatedBy': uid, 'status': 'ended'});
      // (Cacciatore di tesori: il controllo lo fa chi chiama, con VictoryService.check)
      tx.set(uref, {'inventory': inv, 'coins': ItemService.coinsOf(u) + kCoinsLegendary, ...ItemService.foundFields(got)},
          SetOptions(merge: true));
      text = 'Leggendario sconfitto! Ricompensa: ${names.join(' e ')} e +$kCoinsLegendary 🪙';
    });
    return text;
  }
}
