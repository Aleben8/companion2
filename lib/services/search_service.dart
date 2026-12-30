import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';

import '../abilities.dart';
import '../items.dart';
import '../mode.dart';
import '../table/sectors.dart';
import 'ability_service.dart';
import 'item_service.dart';
import 'live_service.dart';
import 'party_service.dart';
import 'pause_service.dart';
import 'table_service.dart';

/// Cercare strumenti: "Cerca" (al tavolo 1 azione, dal vivo un'attesa), la ricerca passiva con la Percezione e gli
/// strumenti lasciati nei settori.
///
/// Firestore: `Party/{codice}/dropped/{id}` -> { owner, item, zone, sector, at }
class SearchService {
  static final _db = FirebaseFirestore.instance;
  static final _rnd = Random();

  /// "Cerca": al tavolo nel tuo settore (costa 1 azione), dal vivo dove ti trovi (poi aspetti
  /// [kLiveSearchCooldownMinutes] minuti). Restituisce il testo dello strumento trovato, o null.
  static Future<String?> search({
    required String party,
    required String uid,
    Position? pos,
  }) async {
    await PauseService.check(party, uid);
    if ((await TableService.stateRef(party).get()).data()?['started'] != true) {
      throw Exception('La partita non è ancora iniziata');
    }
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
          throw Exception('Questo settore è bloccato: spostati');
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

    // Anima Zenit: nei settori impervi si tira prima dello strumento normale (solo al tavolo)
    String? item;
    if (kTableMode && sectorType == SectorType.impervio) {
      item = await ItemService.tryAnima(uid, kAnimaSearchChance, rnd: _rnd);
    }
    // strumenti lasciati da altri in questo settore: 50%, prima del tiro normale (pilot-2.md 4.1)
    if (item == null && kTableMode) {
      item = await takeDropped(party, uid, '${myPos!['zone']}', (myPos['sector'] as num).toInt(), kDroppedFindChance);
    }
    // Quadrifoglio: si trova solo con Cerca e Cerca tracce
    item ??= await ItemService.tryClover(uid, rnd: _rnd);
    // nei settori impervi si trova qualcosa più spesso
    final chance = sectorType == SectorType.impervio ? kImperviousSearchItemChance : kSearchItemChance;
    if (item == null && _rnd.nextDouble() < chance) {
      final id = ItemService.randomDrop(rnd: _rnd);
      item = await ItemService.grant(uid, items: await ItemService.luckyDrops(uid, [id], rnd: _rnd)); // Fortuna
    }
    return item;
  }

  // ------------------------------------------------ strumenti lasciati nei settori (pilot-2.md 4.1)

  static CollectionReference<Map<String, dynamic>> dropped(String party) =>
      PartyService.party(party).collection('dropped');

  /// Lascia 1 [id] dalla Borsa nel tuo settore (solo al tavolo, non costa azioni).
  static Future<void> dropItem(String party, String uid, ItemId id) async {
    await PauseService.check(party, uid);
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

  /// Gli strumenti lasciati in [zone]/[sector] (quelli tolti dal gioco non contano, vedi [kRemovedItems]).
  static Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> droppedIn(String party, String zone, int sector) async =>
      [
        for (final d in (await dropped(party).where('zone', isEqualTo: zone).get()).docs)
          if ((d.data()['sector'] as num?)?.toInt() == sector && !kRemovedItems.contains(d.data()['item'])) d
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

  /// Chi ha lasciato uno strumento lo riprende (gratis, se è nello stesso settore). Non conta come trovato.
  static Future<String> retakeDropped(String party, String uid, String dropId) async {
    await PauseService.check(party, uid);
    final ref = dropped(party).doc(dropId);
    final d = (await ref.get()).data();
    if (d == null) throw Exception('Lo strumento non è più qui: qualcuno l’ha trovato');
    if (d['owner'] != uid) throw Exception('Non l’hai lasciato tu');
    final pos = (await ItemService.userRef(uid).get()).data()?['pos'] as Map?;
    if (pos?['zone'] != d['zone'] || pos?['sector'] != d['sector']) throw Exception('Non sei nel settore dove l’hai lasciato');
    final id = itemIdOf('${d['item']}');
    if (id == null) throw Exception('Strumento sconosciuto');
    await ref.delete();
    return ItemService.grant(uid, items: [id], found: false);
  }

  /// Ricerca passiva entrando in un settore (pilot-2.md 8): con probabilità Percezione × 2% trovi uno strumento
  /// (prima quelli lasciati da altri, poi uno a caso).
  static Future<List<String>> passiveFind(String party, String uid, String zone, int sector, int perception) async {
    if (_rnd.nextDouble() >= perception * kPassiveFindPerPoint) return const [];
    final item = await takeDropped(party, uid, zone, sector, 1) ??
        await ItemService.grant(uid, items: [ItemService.randomDrop(rnd: _rnd)]);
    return ['👁️ Percezione: entrando hai notato qualcosa a terra: $item'];
  }
}

/// Distrazione: per 1 giro chi è nel settore di chi l'ha usata (tranne lui) non può cercare.
Future<void> _assertNotDistracted(String party, String uid, Map pos) async {
  final fx = await AbilityService.activeEffects(party);
  if (effectsAt(fx, Ab.distrazione, '${pos['zone']}', sector: (pos['sector'] as num?)?.toInt(), notOwner: uid).isNotEmpty) {
    throw Exception('Qualcuno ti distrae: in questo settore non puoi cercare per questo giro');
  }
}
