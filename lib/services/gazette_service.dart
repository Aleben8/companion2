import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../table/gazette.dart';
import '../table/levels.dart';
import '../table/phases.dart';
import '../table/zones.dart';
import 'council_service.dart';
import 'party_service.dart';
import 'pause_service.dart';
import 'search_service.dart';
import 'shared_stream.dart';
import 'table_service.dart';

/// La Gazzetta di Zenitia in partita (regole in lib/table/gazette.dart). Solo al tavolo (anche in solitario).
class GazetteService {
  static final _db = FirebaseFirestore.instance;
  static final _rnd = Random();

  static int _i(dynamic v, [int d = 0]) => v is num ? v.toInt() : d;

  static CollectionReference<Map<String, dynamic>> col(String party) => PartyService.party(party).collection('gazette');
  static CollectionReference<Map<String, dynamic>> chronicle(String party) =>
      PartyService.party(party).collection('chronicle');

  static Stream<Map<String, dynamic>?> watchDay(String party, int day) =>
      shared('gazette:$party:$day', () => col(party).doc('$day').snapshots().map((s) => s.data()));

  /// Qualcuno (un giocatore o, in solitario, un rivale) è entrato nella regione [zone]: serve al Traffico di domani.
  static Future<void> countEntry(String party, String zone) async {
    try {
      await TableService.stateRef(party).update({'zoneEntries.$zone': FieldValue.increment(1)});
    } catch (e) {
      debugPrint('Gazzetta, ingresso non contato: $e');
    }
  }

  /// Per la Cronaca: una lotta finita ([upset]: ha vinto chi non era favorito) e chi ha vinto di più alle scommesse.
  static Future<void> logFight(String party,
      {required String winner, required String loser, bool upset = false, String? bettor, int bet = 0}) async {
    try {
      final round = _i((await TableService.stateRef(party).get()).data()?['round'], 1);
      await chronicle(party).add({
        'round': round,
        'winner': winner,
        'loser': loser,
        'upset': upset,
        if (bettor != null && bet > 0) 'bettor': bettor,
        if (bettor != null && bet > 0) 'bet': bet,
        'at': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Gazzetta, cronaca non scritta: $e');
    }
  }

  /// L'alba del giorno di [round]: prepara l'edizione (una volta sola, in transazione) e fa lampeggiare le spille.
  static Future<void> publish(String party, int round) async {
    try {
      final day = dayOf(round);
      final ref = col(party).doc('$day');
      if ((await ref.get()).exists) return;
      final st = (await TableService.stateRef(party).get()).data();
      final zones = [for (final z in (st?['biomes'] as List? ?? const [])) '$z'];
      if (zones.isEmpty) zones.addAll([for (final z in kZones) z.id]); // partite senza regioni scelte: tutte
      final inPlay = zones.toSet();
      String name(String z) => zoneSpec(z).name;
      final useful = <GazetteNews>[];

      // Traffico (dal secondo giorno): la regione con più ingressi da un'altra regione ieri
      final entries = {
        for (final e in ((st?['zoneEntries'] as Map?) ?? const {}).entries)
          if (inPlay.contains('${e.key}')) '${e.key}': _i(e.value)
      };
      final busy = day > 1 ? busiestZone(entries, rnd: _rnd) : null;
      if (busy != null && !openPositions(st)) useful.add(trafficNews(busy, name(busy)));

      // eventi in arrivo e leggendario
      final events = [for (final d in (await TableService.eventsCol(party).get()).docs) d.data()];
      final soon = <GazetteNews>[], legends = <GazetteNews>[];
      for (final e in events) {
        final z = '${e['zone']}';
        if (!inPlay.contains(z)) continue;
        final status = '${e['status']}';
        final start = _i(e['startRound']);
        if (e['legendary'] == true) {
          // solo se la app l'ha già annunciato a tutti (o è già comparso) e nessuno l'ha ancora battuto
          if ((status == 'announced' || status == 'active') && e['defeatedBy'] == null) {
            legends.add(legendaryNews(z, name(z), active: status == 'active'));
          }
        } else if (e['manual'] == true
            ? status == 'announced' // eventi manuali: solo se il Master l'ha già annunciato
            : (status == 'scheduled' || status == 'announced') && start > round && start <= round + kGazetteSoon) {
          soon.add(eventNews('${e['defId']}', z, name(z)));
        }
      }
      if (soon.isNotEmpty) useful.add(soon[_rnd.nextInt(soon.length)]);
      if (legends.isNotEmpty) useful.add(legends[_rnd.nextInt(legends.length)]);

      // strumenti lasciati: solo la regione (mai il settore né chi l'ha lasciato)
      final dropped = {
        for (final d in (await SearchService.dropped(party).get()).docs)
          if (inPlay.contains('${d.data()['zone']}')) '${d.data()['zone']}'
      }.toList();
      if (dropped.isNotEmpty) {
        final z = dropped[_rnd.nextInt(dropped.length)];
        useful.add(droppedNews(z, name(z)));
      }

      // Cronaca (dal secondo giorno): le lotte di ieri (prima chi ha battuto il favorito) e chi ha vinto di più alle
      // scommesse
      if (day > 1) {
        final fights = [
          for (final d in (await chronicle(party).get()).docs)
            if (dayOf(_i(d.data()['round'], 1)) == day - 1) d.data()
        ];
        if (fights.isNotEmpty) {
          final upset = fights.where((f) => f['upset'] == true).toList();
          final from = upset.isNotEmpty ? upset : fights;
          final f = from[_rnd.nextInt(from.length)];
          Map<String, dynamic>? best;
          for (final x in fights) {
            if (_i(x['bet']) > _i(best?['bet'])) best = x;
          }
          useful.add(chronicleNews(
              winner: '${f['winner']}',
              loser: '${f['loser']}',
              upset: f['upset'] == true,
              bettor: best?['bettor'] as String?,
              bet: _i(best?['bet']),
              fights: fights.length));
        }
      }

      // ripiego: i Selvatici di una regione in gioco (solo se non c'è nient'altro)
      final wildZone = zones.isEmpty ? null : zones[_rnd.nextInt(zones.length)];

      // le edizioni già uscite: notizie di colore da non ripetere e il tipo della notizia utile di ieri
      final past = (await col(party).get()).docs;
      final used = <String>{
        for (final d in past)
          for (final n in (d.data()['news'] as List? ?? const []))
            if (n is Map && n['key'] != null) '${n['key']}'
      };
      String? yesterday;
      for (final d in past) {
        if (_i(d.data()['day']) != day - 1) continue;
        for (final n in (d.data()['news'] as List? ?? const [])) {
          if (n is Map && n['kind'] != GazetteKind.color) yesterday = '${n['kind']}';
        }
      }
      final ed = pickGazette(
          zonesInPlay: zones,
          useful: useful,
          wild: wildZone == null ? null : wildNews(wildZone, name(wildZone)),
          yesterday: yesterday,
          usedKeys: used,
          rnd: _rnd);
      final created = await _db.runTransaction<bool>((tx) async {
        if ((await tx.get(ref)).exists) return false;
        tx.set(ref, {
          'day': day,
          'news': [for (final n in ed.news) n.toJson()],
          if (ed.extra != null) 'extra': ed.extra!.toJson(),
          'buyers': <String>[],
          'at': FieldValue.serverTimestamp(),
        });
        return true;
      });
      if (!created) return;
      // dopo la Gazzetta, il Consiglio della Gilda (con gli ingressi di ieri, prima di azzerarli)
      await CouncilService.open(party, day, zones: zones, entries: entries);
      // il Traffico di domani riparte da zero
      await TableService.stateRef(party).update({'zoneEntries': <String, int>{}});
      // la spilla fa un lampo bianco
      await PartyService.party(party).set({'gazetteEvent': {'day': day}}, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Gazzetta non pubblicata: $e');
    }
  }

  /// Edizione completa: [kGazetteFullPrice] monete, una volta al giorno.
  static Future<void> buy(String party, String uid, int day) async {
    await PauseService.check(party, uid);
    final ref = col(party).doc('$day');
    final uRef = _db.collection('Users').doc(uid);
    await _db.runTransaction((tx) async {
      final g = (await tx.get(ref)).data();
      final u = (await tx.get(uRef)).data();
      if (g == null) throw Exception('La Gazzetta di oggi non c’è');
      if (g['extra'] == null) throw Exception('Oggi l’edizione completa non ha altro da dire');
      if ((g['buyers'] as List? ?? const []).contains(uid)) return;
      final coins = _i(u?['coins']);
      if (coins < kGazetteFullPrice) throw Exception('Servono $kGazetteFullPrice monete');
      tx.set(uRef, {'coins': coins - kGazetteFullPrice}, SetOptions(merge: true));
      tx.update(ref, {'buyers': FieldValue.arrayUnion([uid])});
    });
  }
}
