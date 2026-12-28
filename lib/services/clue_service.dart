import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';

import '../abilities.dart';
import '../geo.dart';
import '../items.dart';
import '../mode.dart';
import '../table/phases.dart';
import '../table/sectors.dart';
import 'ability_service.dart';
import 'item_service.dart';
import 'live_service.dart';
import 'party_service.dart';
import 'shared_stream.dart';
import 'table_service.dart';
import 'victory_service.dart';

/// Raggio (dal vivo) entro cui si trova un indizio. Il GPS ha un'incertezza di qualche metro:
/// se la ricerca fallisce spesso, alzalo (es. 15).
const double kClueRadiusMeters = 10;
const int kCluesPerPlayer = 3;

/// Al tavolo, perché un indizio non può stare nel settore [sector] di [zone] (null = può). Come nella versione
/// offline: i 3 indizi vanno in settori diversi e mai alla Gilda, da dove si parte tutti. [others]: gli altri posti scelti.
String? clueSectorBlock(String zone, int sector, Iterable<Map?> others) {
  if (TableLayout.isGuild(zone, sector)) return 'alla Gilda no: si parte tutti da lì';
  if (others.any((p) => p != null && p['zone'] == zone && p['sector'] == sector)) return 'c’è già un altro tuo indizio';
  return null;
}

/// Un simbolo per giocatore: identifica chi ha piazzato l'indizio (carte sul tavolo).
const List<String> kClueSymbols = ['▲', '●', '■', '◆', '★', '✚', '☾', '❖', '♥', '♣'];

/// Indizi (Babbo Natale segreto): ognuno sceglie **una** persona a cui nascondere [kCluesPerPlayer] indizi (non se
/// stesso, non chi è già stato scelto: ognuno riceve da una sola persona, vedi [canChoose]). Chi nasconde i tuoi
/// indizi è il tuo Babbo Natale, e chi sia resta segreto fino alla fine. Gli indizi hanno il simbolo del Babbo Natale (▲1, ▲2, ▲3) e formano una
/// catena (▲1 → ▲2 → ▲3 → ▲1). Vince chi ha per primo in mano tutti e 3 i suoi.
///
/// Firestore:
///   Party/{codice}                      -> { cluePhase: 'placing' | 'playing', gameOver: {winner, ranking, at} }
///   Party/{codice}/players/{uid}        -> { symbol, cluesReady, santaFor (a chi nasconde gli indizi) }
///   Party/{codice}/clues/{id}           -> { ownerUid (Babbo Natale), targetUid, symbol, number, text, nextHint,
///                                            place: {zone, sector} | {lat, lng}, origPlace,
///                                            status: 'hidden' | 'found', holder, foundBy, declared,
///                                            moved, movedBy, movedBySymbol }
///   Party/{codice}/traces/{id}          -> tracce vecchie: { old: true, clueId, to, symbol, zone, sector }
class ClueService {
  static final _db = FirebaseFirestore.instance;
  static final _rnd = Random();

  static CollectionReference<Map<String, dynamic>> clues(String party) =>
      PartyService.party(party).collection('clues');

  static Stream<String?> watchPhase(String party) =>
      shared('cluePhase:$party', () => PartyService.watchParty(party).map((d) => d?['cluePhase'] as String?));

  static Stream<QuerySnapshot<Map<String, dynamic>>> watchClues(String party) =>
      shared('clues:$party', () => clues(party).snapshots());

  static String symbolFor(int i) {
    final base = kClueSymbols[i % kClueSymbols.length];
    final n = i ~/ kClueSymbols.length;
    return n == 0 ? base : '$base${n + 1}';
  }

  // ---------------------------------------------------------------- Master

  /// Apre il piazzamento: un simbolo a ogni giocatore, indizi e destinatari azzerati.
  static Future<void> openPlacement(String party) async {
    final players = await PartyService.players(party).get();
    if (players.docs.length < 3) throw Exception('Per il Babbo Natale segreto servono almeno 3 giocatori');
    final batch = _db.batch();
    await resetPlacement(batch, party, players.docs.map((d) => d.id).toList());
    await batch.commit();
  }

  /// Aggiunge a [batch] la riapertura del piazzamento: cancella tutti gli indizi, nuovi simboli e
  /// tutti "non pronti". La usa anche il (ri)avvio della partita, così ognuno li ridispone.
  static Future<void> resetPlacement(WriteBatch batch, String party, List<String> players) async {
    final ids = [...players]..shuffle(_rnd);
    final placement = DateTime.now().millisecondsSinceEpoch; // identifica questo piazzamento
    for (final d in (await clues(party).get()).docs) {
      batch.delete(d.reference);
    }
    for (var i = 0; i < ids.length; i++) {
      batch.set(
        PartyService.players(party).doc(ids[i]),
        {'symbol': symbolFor(i), 'cluesReady': false, 'cluePlacement': placement, 'santaFor': FieldValue.delete()},
        SetOptions(merge: true),
      );
    }
    batch.set(PartyService.party(party), {'cluePhase': 'placing', 'gameOver': FieldValue.delete()}, SetOptions(merge: true));
  }

  /// [me] può scegliere [target] come destinatario dei suoi indizi? [santaFor]: per ogni giocatore chi ha già scelto
  /// (null = nessuno). Non se stesso, non chi è già stato scelto da un altro, e non una scelta che lascerebbe l'ultimo
  /// giocatore senza nessuno da scegliere tranne se stesso (così ognuno riceve da una sola persona).
  static String? chooseBlock(Map<String, String?> santaFor, String me, String target) {
    if (target == me) return 'Non puoi scegliere te stesso';
    if (santaFor.entries.any((e) => e.key != me && e.value == target)) return 'già scelto da un altro';
    final givers = [for (final e in santaFor.entries) if (e.key != me && e.value == null) e.key];
    final taken = {for (final e in santaFor.entries) if (e.key != me && e.value != null) e.value, target};
    final left = [for (final p in santaFor.keys) if (!taken.contains(p)) p];
    if (givers.length == 1 && left.length == 1 && givers.first == left.first) {
      return '${givers.first} resterebbe senza nessuno da scegliere';
    }
    return null;
  }

  static bool canChoose(Map<String, String?> santaFor, String me, String target) => chooseBlock(santaFor, me, target) == null;

  /// Al primo avvio al tavolo: chi ha nascosto un indizio in un bioma che non è in gioco deve
  /// ridisporre i suoi (vengono cancellati e il piazzamento si riapre). Restituisce chi deve rifarli.
  static Future<List<String>> dropOutOfPlay(WriteBatch batch, String party, Set<String> inPlay) async {
    final redo = <String>{};
    final all = (await clues(party).get()).docs;
    for (final d in all) {
      final z = (d.data()['place'] as Map?)?['zone'];
      if (z != null && !inPlay.contains(z)) redo.add('${d.data()['ownerUid']}');
    }
    if (redo.isEmpty) return const [];
    for (final d in all) {
      if (redo.contains(d.data()['ownerUid'])) batch.delete(d.reference);
    }
    for (final uid in redo) {
      batch.set(PartyService.players(party).doc(uid), {'cluesReady': false}, SetOptions(merge: true));
    }
    batch.set(PartyService.party(party), {'cluePhase': 'placing'}, SetOptions(merge: true));
    return redo.toList();
  }

  /// Chiude il piazzamento: da qui gli indizi si possono cercare. Al tavolo fissa per ogni indizio il tipo di settore
  /// dell'indizio successivo della catena ("Il prossimo è in un settore impervio") e lascia, dove il Babbo Natale ha
  /// nascosto ogni indizio, una **traccia vecchia** che vede solo il destinatario.
  static Future<void> closePlacement(String party) async {
    final all = (await clues(party).get()).docs;
    final batch = _db.batch();
    final traces = PartyService.party(party).collection('traces');
    for (final d in (await traces.where('old', isEqualTo: true).get()).docs) {
      batch.delete(d.reference);
    }
    if (kTableMode) await TableService.loadLayout(party);
    for (final d in all) {
      final c = d.data();
      final place = c['place'] as Map?;
      final next = all.where((o) =>
          o.data()['ownerUid'] == c['ownerUid'] && o.data()['number'] == ((c['number'] as num? ?? 1).toInt() % kCluesPerPlayer) + 1);
      final np = next.isEmpty ? null : next.first.data()['place'] as Map?;
      final type = kTableMode && np?['zone'] != null ? TableLayout.typeOf('${np!['zone']}', (np['sector'] as num).toInt()) : null;
      batch.update(d.reference, {
        'origPlace': place,
        if (type != null) 'nextHint': 'Il prossimo è in un settore ${type.label.toLowerCase()}',
      });
      if (kTableMode && place?['zone'] != null && c['status'] == 'hidden') {
        batch.set(traces.doc(), {
          'old': true,
          'kind': 'old',
          'clueId': d.id,
          'to': c['targetUid'],
          'symbol': c['symbol'],
          'zone': place!['zone'],
          'sector': place['sector'],
          'strength': 1,
          'round': 0,
        });
      }
    }
    batch.set(PartyService.party(party), {'cluePhase': 'playing'}, SetOptions(merge: true));
    await batch.commit();
  }

  /// Tracce vecchie da ricreare (dopo che l'avvio della partita ha svuotato le tracce).
  static Future<void> addOldTraces(WriteBatch batch, String party) async {
    final traces = PartyService.party(party).collection('traces');
    for (final d in (await clues(party).where('status', isEqualTo: 'hidden').get()).docs) {
      final c = d.data();
      final place = (c['origPlace'] ?? c['place']) as Map?;
      if (place?['zone'] == null) continue;
      batch.set(traces.doc(), {
        'old': true,
        'kind': 'old',
        'clueId': d.id,
        'to': c['targetUid'],
        'symbol': c['symbol'],
        'zone': place!['zone'],
        'sector': place['sector'],
        'strength': 1,
        'round': 0,
      });
    }
  }

  // ------------------------------------------------------------ Giocatori

  /// Salva i 3 indizi del giocatore (sostituisce quelli già piazzati).
  /// [places]: {zone, sector} al tavolo, {lat, lng} dal vivo.
  /// [targetUid]: a chi sono destinati (lo sceglie chi li nasconde, vedi [chooseBlock]).
  static Future<void> placeClues({
    required String party,
    required String uid,
    required String targetUid,
    required List<String> texts,
    required List<Map<String, dynamic>> places,
  }) async {
    final p = (await PartyService.party(party).get()).data();
    if (p?['cluePhase'] != 'placing') throw Exception('Il piazzamento degli indizi non è aperto');
    if (targetUid.isEmpty) throw Exception('Scegli a chi sono destinati i tuoi indizi');
    final santaFor = {
      for (final d in (await PartyService.players(party).get()).docs) d.id: d.data()['santaFor'] as String?,
    };
    final why = chooseBlock(santaFor, uid, targetUid);
    if (why != null) throw Exception(why == 'già scelto da un altro' ? '$targetUid è già stato scelto da un altro' : why);
    if (texts.length != kCluesPerPlayer || places.length != kCluesPerPlayer) {
      throw Exception('Servono esattamente $kCluesPerPlayer indizi');
    }
    // il testo è facoltativo: basta il posto (la carta dell'indizio la scrive chi gioca al tavolo)
    for (final pl in places) {
      final ok = kTableMode ? pl['zone'] != null && pl['sector'] != null : pl['lat'] != null && pl['lng'] != null;
      if (!ok) throw Exception('Scegli dove piazzare tutti gli indizi');
    }
    if (kTableMode) {
      await TableService.loadLayout(party);
      for (var i = 0; i < places.length; i++) {
        final why = clueSectorBlock('${places[i]['zone']}', (places[i]['sector'] as num).toInt(),
            [for (var j = 0; j < places.length; j++) if (j != i) places[j]]);
        if (why != null) throw Exception('Indizio ${i + 1}: $why');
      }
    }
    final me = (await PartyService.players(party).doc(uid).get()).data();
    final symbol = (me?['symbol'] ?? '?').toString();

    final batch = _db.batch();
    final old = await clues(party).where('ownerUid', isEqualTo: uid).get();
    for (final d in old.docs) {
      batch.delete(d.reference);
    }
    for (var i = 0; i < kCluesPerPlayer; i++) {
      batch.set(clues(party).doc(), {
        'ownerUid': uid,
        'targetUid': targetUid,
        'symbol': symbol,
        'number': i + 1,
        'text': texts[i].trim(),
        'place': places[i],
        'status': 'hidden',
        'declared': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    batch.set(PartyService.players(party).doc(uid), {'cluesReady': true, 'santaFor': targetUid}, SetOptions(merge: true));
    await batch.commit();
  }

  /// Cerca gli indizi nascosti qui: al tavolo nel tuo settore (costa 1 azione),
  /// dal vivo entro [kClueRadiusMeters]. Gli indizi trovati passano a te (i tuoi non si trovano).
  static Future<SearchResult> search({
    required String party,
    required String uid,
    Position? pos,
  }) async {
    final phase = (await PartyService.party(party).get()).data()?['cluePhase'];
    if (phase != 'playing') throw Exception('Gli indizi non sono ancora in gioco');
    Map? myPos;
    SectorType? sectorType;
    if (kTableMode) {
      final me = (await ItemService.userRef(uid).get()).data();
      myPos = me?['pos'] as Map?;
      if (myPos == null) throw Exception('Non sei ancora sulla mappa');
      if (me?['wildEncounter'] is Map) throw Exception('Prima affronta o sfuggi al Pokémon selvatico');
      if (me?['spotted'] is Map) throw Exception('Ti hanno notato: prima elùdili (azione o Cristallo di fumo)');
      await TableService.loadLayout(party);
      sectorType = TableLayout.typeOf('${myPos['zone']}', (myPos['sector'] as num).toInt());
      await _assertNotDistracted(party, uid, myPos);
      await TableService.spendAction(party, uid); // cercare è un'azione
    } else {
      if (pos == null) throw Exception('Posizione non disponibile');
      // dal vivo cercare non costa azioni ma un'attesa
      final ref = ItemService.userRef(uid);
      final u = (await ref.get()).data();
      LiveService.assertNotBusy(u);
      final wait = LiveService.left(u?['searchReadyAt']);
      if (wait != null) throw Exception('Hai appena cercato: puoi riprovare tra ${LiveService.fmt(wait)}');
      final here = u?['pos'] as Map?;
      if (here != null) {
        final blocked = TableService.blockedSectors(await TableService.activeEvents(party), here['zone'] as String,
            mob: await AbilityService.mobility(party, uid, u));
        if (blocked.contains((here['sector'] as num?)?.toInt())) {
          throw Exception('Questo settore è bloccato: spostati o usa una Chiave');
        }
        await _assertNotDistracted(party, uid, here);
      }
      myPos = here;
      await ref.set({
        'searchReadyAt': Timestamp.fromDate(DateTime.now().add(const Duration(minutes: kLiveSearchCooldownMinutes))),
      }, SetOptions(merge: true));
    }

    // Traccia per la Lente di ricerca: dove hai cercato.
    await ItemService.addTrace(
      party,
      uid,
      kTableMode
          ? {'kind': 'search', 'zone': myPos!['zone'], 'sector': myPos['sector'], 'strength': traceStrength(sectorType)}
          // dal vivo anche la zona (per la Pioggia)
          : {'kind': 'search', 'lat': pos!.latitude, 'lng': pos.longitude, if (myPos != null) 'zone': myPos['zone']},
    );

    final q = await clues(party).where('status', isEqualTo: 'hidden').get();
    final found = <Map<String, dynamic>>[];
    final foreign = <Map<String, dynamic>>[];
    for (final d in q.docs) {
      final c = d.data();
      if (c['ownerUid'] == uid) continue; // i tuoi (che hai nascosto tu) non si trovano
      final place = c['place'] as Map?;
      if (place == null) continue;
      final here = kTableMode
          ? place['zone'] == myPos!['zone'] && place['sector'] == myPos['sector']
          : distanceMeters(pos!.latitude, pos.longitude, (place['lat'] as num).toDouble(), (place['lng'] as num).toDouble()) <=
              kClueRadiusMeters;
      if (!here) continue;
      if (c['targetUid'] != uid) {
        // non è tuo: vedi solo simbolo e numero, e scegli (lascialo, spostalo, prendilo)
        foreign.add({'id': d.id, 'symbol': c['symbol'], 'number': c['number'], 'moved': c['moved'] == true});
        continue;
      }
      // è tuo: lo prendi (è pubblico come numero: "Marco · 2/3")
      if (await _claimOwn(party, uid, d.reference)) found.add({...c, 'id': d.id});
    }

    // Nessun indizio: con una piccola probabilità trovi invece uno strumento.
    String? item;
    // nei settori impervi si trova qualcosa più spesso
    final itemChance = sectorType == SectorType.impervio ? kImperviousSearchItemChance : kSearchItemChance;
    // Anima Zenit: nei settori impervi si tira prima dello strumento normale (solo al tavolo)
    if (found.isEmpty && foreign.isEmpty && kTableMode && sectorType == SectorType.impervio) {
      item = await ItemService.tryAnima(uid, kAnimaSearchChance, rnd: _rnd);
    }
    // strumenti lasciati da altri in questo settore: 50%, prima del tiro normale (pilot-2.md 4.1)
    if (item == null && found.isEmpty && foreign.isEmpty && kTableMode) {
      item = await takeDropped(party, uid, '${myPos!['zone']}', (myPos['sector'] as num).toInt(), kDroppedFindChance);
    }
    // Quadrifoglio: si trova solo cercando indizi e tracce
    if (item == null && found.isEmpty && foreign.isEmpty) item = await ItemService.tryClover(uid, rnd: _rnd);
    if (item == null && found.isEmpty && foreign.isEmpty && _rnd.nextDouble() < itemChance) {
      final id = ItemService.randomDrop(rnd: _rnd);
      final txt = await ItemService.grant(uid, items: await ItemService.luckyDrops(uid, [id], rnd: _rnd)); // Fortuna
      item = txt;
    }
    return SearchResult(found, item, foreign: foreign);
  }

  /// Prende un tuo indizio nascosto (trovato cercando o con la Percezione): passa in mano tua con le monete.
  static Future<bool> _claimOwn(String party, String uid, DocumentReference<Map<String, dynamic>> ref) async {
    final ok = await _db.runTransaction<bool>((tx) async {
      final cur = (await tx.get(ref)).data();
      if (cur == null || cur['status'] != 'hidden') return false;
      tx.update(ref, {
        'status': 'found',
        'foundBy': uid,
        'holder': uid,
        'declared': true,
        'foundAt': FieldValue.serverTimestamp(),
      });
      return true;
    });
    if (ok) {
      await ItemService.grant(uid, coins: kCoinsDeclare);
      await _inHand(party, uid, ref.id);
    }
    return ok;
  }

  // ------------------------------------------------ strumenti lasciati nei settori (pilot-2.md 4.1)

  static CollectionReference<Map<String, dynamic>> dropped(String party) =>
      PartyService.party(party).collection('dropped');

  /// Lascia 1 [id] dalla Borsa nel tuo settore (solo al tavolo, non costa azioni).
  static Future<void> dropItem(String party, String uid, ItemId id) async {
    if (!kTableMode) throw Exception('Gli strumenti si lasciano solo al tavolo');
    final me = (await ItemService.userRef(uid).get()).data();
    final pos = me?['pos'] as Map?;
    if (pos == null) throw Exception('Non sei ancora sulla mappa');
    await ItemService.consume(uid, id);
    await dropped(party).add({
      'owner': uid,
      'item': id.name,
      'zone': pos['zone'],
      'sector': pos['sector'],
      'at': FieldValue.serverTimestamp(),
    });
  }

  /// Gli strumenti lasciati in [zone]/[sector].
  static Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> droppedIn(String party, String zone, int sector) async =>
      [
        for (final d in (await dropped(party).where('zone', isEqualTo: zone).get()).docs)
          if ((d.data()['sector'] as num?)?.toInt() == sector) d
      ];

  /// Con probabilità [chance] trovi uno degli strumenti lasciati da altri qui (a caso): passa nella tua Borsa.
  static Future<String?> takeDropped(String party, String uid, String zone, int sector, double chance) async {
    final here = [for (final d in await droppedIn(party, zone, sector)) if (d.data()['owner'] != uid) d];
    if (here.isEmpty || _rnd.nextDouble() >= chance) return null;
    final d = here[_rnd.nextInt(here.length)];
    final id = itemIdOf('${d.data()['item']}');
    if (id == null) return null;
    final gone = await _db.runTransaction<bool>((tx) async {
      if (!(await tx.get(d.reference)).exists) return false;
      tx.delete(d.reference);
      return true;
    });
    if (!gone) return null;
    return '${await ItemService.grant(uid, items: [id])} (lasciato da qualcuno)';
  }

  /// Chi ha lasciato uno strumento lo riprende (gratis, se è nello stesso settore).
  static Future<String> retakeDropped(String party, String uid, String dropId) async {
    final ref = dropped(party).doc(dropId);
    final d = (await ref.get()).data();
    if (d == null) throw Exception('Lo strumento non è più qui: qualcuno l’ha trovato');
    if (d['owner'] != uid) throw Exception('Non l’hai lasciato tu');
    final pos = (await ItemService.userRef(uid).get()).data()?['pos'] as Map?;
    if (pos?['zone'] != d['zone'] || pos?['sector'] != d['sector']) throw Exception('Non sei nel settore dove l’hai lasciato');
    final id = itemIdOf('${d['item']}');
    if (id == null) throw Exception('Strumento sconosciuto');
    await ref.delete();
    return ItemService.grant(uid, items: [id]);
  }

  /// I tuoi indizi ancora nascosti in [zone] (il capopalestra che fa da sensore, pilot-2.md 7).
  static Future<int> myHiddenIn(String party, String uid, String zone) async => (await clues(party)
          .where('targetUid', isEqualTo: uid)
          .where('status', isEqualTo: 'hidden')
          .get())
      .docs
      .where((d) => (d.data()['place'] as Map?)?['zone'] == zone)
      .length;

  /// Ricerca passiva entrando in un settore (pilot-2.md 8): con probabilità Percezione × 2% trovi uno strumento
  /// (prima quelli lasciati da altri, poi uno a caso); con metà di quella probabilità un tuo indizio nascosto qui.
  static Future<List<String>> passiveFind(String party, String uid, String zone, int sector, int perception) async {
    final chance = perception * kPassiveFindPerPoint;
    if (chance <= 0) return const [];
    final msgs = <String>[];
    if ((await PartyService.party(party).get()).data()?['cluePhase'] == 'playing' && _rnd.nextDouble() < chance / 2) {
      final mine = [
        for (final d in (await clues(party).where('targetUid', isEqualTo: uid).where('status', isEqualTo: 'hidden').get()).docs)
          if ((d.data()['place'] as Map?)?['zone'] == zone && (d.data()['place'] as Map?)?['sector'] == sector) d
      ];
      if (mine.isNotEmpty && await _claimOwn(party, uid, mine.first.reference)) {
        msgs.add('👁️ Percezione: entrando hai notato un tuo indizio (${mine.first.data()['number']}) e l’hai preso!');
      }
    }
    if (_rnd.nextDouble() < chance) {
      final item = await takeDropped(party, uid, zone, sector, 1) ??
          await ItemService.grant(uid, items: [ItemService.randomDrop(rnd: _rnd)]);
      msgs.add('👁️ Percezione: entrando hai notato qualcosa a terra: $item');
    }
    return msgs;
  }

  /// Chi tiene in mano un indizio (dopo averlo trovato, preso, scambiato o vinto in PvP).
  static String? holderOf(Map<String, dynamic> c) => (c['holder'] ?? c['foundBy']) as String?;

  /// Quanti dei suoi indizi [uid] ha in mano (pubblico: "Marco · 2/3").
  static int progress(Iterable<Map<String, dynamic>> all, String uid) =>
      all.where((c) => c['targetUid'] == uid && holderOf(c) == uid).length;

  static Future<DocumentSnapshot<Map<String, dynamic>>> _foreignClue(String party, String uid, String clueId) async {
    final d = await clues(party).doc(clueId).get();
    final c = d.data();
    if (c == null || c['status'] != 'hidden') throw Exception('L’indizio non è più qui');
    if (c['targetUid'] == uid || c['ownerUid'] == uid) throw Exception('Questo indizio non si sceglie così');
    if (kTableMode) {
      final pos = (await ItemService.userRef(uid).get()).data()?['pos'] as Map?;
      final pl = c['place'] as Map?;
      if (pos?['zone'] != pl?['zone'] || pos?['sector'] != pl?['sector']) throw Exception('L’indizio non è nel tuo settore');
    }
    return d;
  }

  /// "Lascialo e cerca ancora": l'indizio resta dov'era e hai un tentativo gratis di trovare uno strumento.
  static Future<String?> leaveClue(String party, String uid, String clueId) async {
    await _foreignClue(party, uid, clueId);
    if (_rnd.nextDouble() >= kLeaveClueItemChance) return null;
    return ItemService.grant(uid, items: await ItemService.luckyDrops(uid, [ItemService.randomDrop(rnd: _rnd)], rnd: _rnd));
  }

  /// Settori dove puoi spostare un indizio trovato: gli altri della tua zona.
  static Future<List<int>> moveTargets(String party, String uid) async {
    await TableService.loadLayout(party);
    final pos = (await ItemService.userRef(uid).get()).data()?['pos'] as Map?;
    if (pos == null) return const [];
    final zone = '${pos['zone']}';
    return [for (var n = 1; n <= TableLayout.count(zone); n++) if (n != (pos['sector'] as num).toInt()) n];
  }

  /// "Spostalo" (1 azione, solo al tavolo): lo nascondi in un altro settore della stessa zona, una sola volta per
  /// indizio. La traccia vecchia resta dov'era; nel nuovo settore resta la tua traccia normale.
  static Future<void> moveClue(String party, String uid, String clueId, int sector) async {
    if (!kTableMode) throw Exception('Dal vivo gli indizi non si spostano');
    final d = await _foreignClue(party, uid, clueId);
    if (d.data()?['moved'] == true) throw Exception('Questo indizio è già stato spostato una volta');
    if (!(await moveTargets(party, uid)).contains(sector)) throw Exception('Scegli un altro settore della tua zona');
    final pl = d.data()!['place'] as Map;
    // è una reazione alla ricerca: si paga l'azione (se non ne hai, la perdi nella fase dopo) senza le regole di turno
    await TableService.spendAction(party, uid, kind: ActKind.forced);
    final me = (await PartyService.players(party).doc(uid).get()).data();
    await d.reference.update({
      'place': {'zone': pl['zone'], 'sector': sector},
      'origPlace': d.data()!['origPlace'] ?? pl,
      'moved': true,
      'movedBy': uid,
      'movedBySymbol': me?['symbol'] ?? '?',
    });
    await ItemService.addTrace(party, uid, {
      'kind': 'move',
      'zone': pl['zone'],
      'sector': sector,
      'strength': traceStrength(TableLayout.typeOf('${pl['zone']}', sector)),
    });
  }

  /// "Prendilo": viene dichiarato a tutti e ricevi lo strumento bonus e le monete. Il destinatario può recuperarlo con
  /// uno scambio o battendoti in PvP. Restituisce il nome dello strumento.
  static Future<String> takeClue(String party, String uid, String clueId) async {
    final d = await _foreignClue(party, uid, clueId);
    final uref = ItemService.userRef(uid);
    final limit = await ItemService.bagLimit(uid);
    final drops = await ItemService.luckyDrops(uid, [ItemService.randomDrop(rnd: _rnd)], rnd: _rnd); // Fortuna
    return _db.runTransaction<String>((tx) async {
      final c = (await tx.get(d.reference)).data();
      final u = (await tx.get(uref)).data() ?? {};
      if (c == null || c['status'] != 'hidden') throw Exception('L’indizio non è più qui');
      tx.update(d.reference, {
        'status': 'found',
        'foundBy': uid,
        'holder': uid,
        'declared': true,
        'declaredAt': FieldValue.serverTimestamp(),
        'bonusGiven': true,
      });
      final inv = ItemService.readInventory(u);
      final name = [
        for (final id in drops)
          ItemService.addItem(inv, id.name, 1, limit) ? itemDef(id).name : '${itemDef(id).name} (borsa piena: perso)',
      ].join(' e ');
      tx.set(uref, {'inventory': inv, 'coins': ItemService.coinsOf(u) + kCoinsDeclare}, SetOptions(merge: true));
      return name;
    });
  }

  /// Un indizio passa a [to] (scambio o PvP). Se è suo, conta per la vittoria.
  static Future<void> handOver(String party, String clueId, String to) async {
    await clues(party).doc(clueId).update({'holder': to});
    await _inHand(party, to, clueId);
  }

  /// PvP: chi vince prende un indizio destinato a lui, se l'avversario ne ha. Restituisce "▲2" o null.
  static Future<String?> onPvpWin(String party, String winner, String loser) async {
    final held = (await clues(party).where('targetUid', isEqualTo: winner).get()).docs.where((d) => holderOf(d.data()) == loser);
    if (held.isEmpty) return null;
    final d = held.first;
    await handOver(party, d.id, winner);
    return '${d.data()['symbol']}${d.data()['number']}';
  }

  /// [uid] ha in mano un suo indizio: la traccia vecchia sparisce e, se sono tutti e 3, ha vinto.
  static Future<void> _inHand(String party, String uid, String clueId) async {
    final c = (await clues(party).doc(clueId).get()).data();
    if (c?['targetUid'] != uid) return;
    for (final t in (await PartyService.party(party).collection('traces').where('clueId', isEqualTo: clueId).get()).docs) {
      await t.reference.delete();
    }
    // Cacciatore di tesori: con tutti e 3 in mano ha vinto (se la via è in gioco)
    await VictoryService.check(party, uid);
  }

  /// Fine partita decisa dal tavolo (il Master preme "Fine partita"): vedi [VictoryService.endGame].
  static Future<void> endGame(String party) => VictoryService.endGame(party);

  /// Vecchie partite: "Ho preso la carta" per un indizio trovato ma non ancora dichiarato.
  static Future<String?> declare(String party, String clueId, String uid) async {
    final ref = clues(party).doc(clueId);
    final c = (await ref.get()).data();
    if (c == null || c['foundBy'] != uid) throw Exception('Non hai questo indizio');
    if (c['declared'] == true) return null;
    await ref.update({'declared': true, 'holder': uid, 'declaredAt': FieldValue.serverTimestamp()});
    await ItemService.grant(uid, coins: kCoinsDeclare);
    return '';
  }
}

/// Distrazione: per 1 giro chi è nel settore di chi l'ha usata (tranne lui) non può cercare.
Future<void> _assertNotDistracted(String party, String uid, Map pos) async {
  final fx = await AbilityService.activeEffects(party);
  if (effectsAt(fx, Ab.distrazione, '${pos['zone']}', sector: (pos['sector'] as num?)?.toInt(), notOwner: uid).isNotEmpty) {
    throw Exception('Qualcuno ti distrae: in questo settore non puoi cercare per questo giro');
  }
}

/// Esito di una ricerca: indizi trovati e, se non c'erano indizi, l'eventuale strumento trovato.
class SearchResult {
  final List<Map<String, dynamic>> clues; // i tuoi, trovati e presi (con il testo)
  final String? item; // testo del premio ("Pozione di cura")
  final List<Map<String, dynamic>> foreign; // non tuoi: solo id, simbolo e numero (scegli cosa farne)
  const SearchResult(this.clues, this.item, {this.foreign = const []});
}
