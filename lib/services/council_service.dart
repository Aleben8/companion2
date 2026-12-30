import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../table/council.dart';
import '../table/levels.dart';
import '../table/phases.dart';
import 'party_service.dart';
import 'pause_service.dart';
import 'shared_stream.dart';
import 'table_service.dart';

/// Il Consiglio della Gilda in partita (regole in lib/table/council.dart). Solo al tavolo, con almeno
/// [kCouncilMinPlayers] giocatori. Si apre all'alba, nello stesso punto della Gazzetta.
///
/// `Party.councilOpen` = giorno del voto aperto (la spilla pulsa in ambra, il popup si apre dopo la Gazzetta);
/// `Party.councilDecided` = {day} quando si chiude (il popup con l'esito).
class CouncilService {
  static final _db = FirebaseFirestore.instance;
  static final _rnd = Random();

  static int _i(dynamic v, [int d = 0]) => v is num ? v.toInt() : d;

  static CollectionReference<Map<String, dynamic>> col(String party) => PartyService.party(party).collection('council');

  static Stream<Map<String, dynamic>?> watchDay(String party, int day) =>
      shared('council:$party:$day', () => col(party).doc('$day').snapshots().map((s) => s.data()));

  /// L'alba del giorno [day]: chiude il Consiglio di ieri se è rimasto aperto, toglie l'effetto di ieri e apre il
  /// voto di oggi (una volta sola, in transazione). [entries]: gli ingressi di ieri per regione (Tregua e Arena).
  static Future<void> open(String party, int day, {required List<String> zones, required Map<String, int> entries}) async {
    try {
      if (day > 1) await _finish(party, day - 1, dawn: true);
      await TableService.stateRef(party).set({'councilEffect': FieldValue.delete()}, SetOptions(merge: true));
      final voters = [for (final d in (await PartyService.players(party).get()).docs) if (d.data()['absent'] != true) d.id];
      if (voters.length < kCouncilMinPlayers) return;
      final ref = col(party).doc('$day');
      final last = day > 1 ? (await col(party).doc('${day - 1}').get()).data() : null;
      String? yesterday;
      final w = last?['winner'];
      if (w is num) yesterday = CouncilOption.parse((last!['options'] as List?)?[w.toInt()])?.key;
      final open = openPositions((await TableService.stateRef(party).get()).data());
      final options = pickCouncil(
          zonesInPlay: zones,
          entries: entries,
          yesterday: yesterday,
          exclude: open ? const {Council.appello} : const {},
          rnd: _rnd);
      final created = await _db.runTransaction<bool>((tx) async {
        if ((await tx.get(ref)).exists) return false;
        tx.set(ref, {
          'day': day,
          'options': [for (final o in options) o.toJson()],
          'voters': voters,
          'votes': <String, int>{},
          'closed': false,
          'at': FieldValue.serverTimestamp(),
        });
        return true;
      });
      if (created) await PartyService.party(party).set({'councilOpen': day}, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Consiglio non aperto: $e');
    }
  }

  /// [uid] vota la proposta [index] (si può cambiare finché il voto è aperto). Se hanno votato tutti, si chiude.
  static Future<void> vote(String party, String uid, int day, int index) async {
    await PauseService.check(party, uid);
    final ref = col(party).doc('$day');
    final all = await _db.runTransaction<bool>((tx) async {
      final c = (await tx.get(ref)).data();
      if (c == null || c['closed'] == true) throw Exception('Il Consiglio ha già deciso');
      final voters = (c['voters'] as List? ?? const []).map((e) => '$e').toList();
      if (!voters.contains(uid)) throw Exception('Non sei nel Consiglio di oggi');
      if (index < 0 || index >= (c['options'] as List? ?? const []).length) throw Exception('Proposta non valida');
      final votes = {...(c['votes'] as Map? ?? const {}), uid: index};
      tx.update(ref, {'votes.$uid': index});
      return councilAllVoted(votes, voters);
    });
    if (all) await _finish(party, day);
  }

  /// [uid] è assente: il Consiglio aperto non lo aspetta e il suo voto non conta.
  static Future<void> dropVoter(String party, String uid) async {
    final day = (await PartyService.party(party).get()).data()?['councilOpen'];
    if (day is! num) return;
    final ref = col(party).doc('${day.toInt()}');
    final all = await _db.runTransaction<bool>((tx) async {
      final c = (await tx.get(ref)).data();
      if (c == null || c['closed'] == true) return false;
      final voters = [for (final v in (c['voters'] as List? ?? const [])) if (v != uid) '$v'];
      final votes = {...(c['votes'] as Map? ?? const {})}..remove(uid);
      tx.update(ref, {'voters': voters, 'votes': votes});
      return voters.isNotEmpty && councilAllVoted(votes, voters);
    });
    if (all) await _finish(party, day.toInt());
  }

  /// Chiude il voto a mano: si può quando ha votato almeno la metà.
  static Future<void> close(String party, int day) async {
    await PauseService.check(party);
    final c = (await col(party).doc('$day').get()).data();
    if (c == null || c['closed'] == true) return;
    if (!councilCanClose(c['votes'] as Map? ?? const {}, (c['voters'] as List? ?? const []).length)) {
      throw Exception('Prima deve votare almeno la metà del tavolo');
    }
    await _finish(party, day);
  }

  /// Chiusura (transazione, la fa un solo telefono): vince la proposta con più voti, a pari merito una a caso; se non
  /// ha votato nessuno non cambia nulla. [dawn]: è già l'alba dopo, l'effetto non serve più.
  static Future<void> _finish(String party, int day, {bool dawn = false}) async {
    final ref = col(party).doc('$day');
    final st = TableService.stateRef(party);
    final won = await _db.runTransaction<CouncilOption?>((tx) async {
      final c = (await tx.get(ref)).data();
      if (c == null || c['closed'] == true) return null;
      final options = [for (final o in (c['options'] as List? ?? const [])) CouncilOption.parse(o)];
      final w = councilWinner(c['votes'] as Map? ?? const {}, options.length, rnd: _rnd);
      tx.update(ref, {'closed': true, 'winner': w, 'closedAt': FieldValue.serverTimestamp()});
      final opt = w == null ? null : options[w];
      if (opt != null && !dawn) {
        tx.set(st, {
          'councilEffect': {...opt.toJson(), 'day': day, 'used': <String>[]}
        }, SetOptions(merge: true));
      }
      return opt;
    });
    final p = PartyService.party(party);
    final pd = (await p.get()).data();
    await p.set({
      if (_i(pd?['councilOpen']) == day) 'councilOpen': FieldValue.delete(),
      if (!dawn) 'councilDecided': {'day': day},
    }, SetOptions(merge: true));
    // Appello generale deciso nel pomeriggio o più tardi: le spille rispondono subito
    if (won?.key == Council.appello && !dawn) {
      final round = _i((await st.get()).data()?['round'], 1);
      if (dayOf(round) == day && phaseIndex(round) >= kCouncilRollCallPhase) await TableService.councilRollCall(party, round);
    }
  }
}
