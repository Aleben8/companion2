import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../table/bets.dart';
import 'gazette_service.dart';
import 'party_service.dart';
import 'pause_service.dart';
import 'shared_stream.dart';

int _i(dynamic v, [int d = 0]) => v is num ? v.toInt() : d;

/// Risonanza e scommesse (risonanza-scommesse.md). Una lotta importante (giocatori tra loro, capipalestra,
/// leggendari, Campione; mai i selvatici) fa risuonare le spille di tutto il party e apre la lavagna di Gustaf.
///
/// Un documento per lotta, `Party/{codice}/bets/{battleId}`:
/// `{battleId, at, open, settled, favorite: 'A'|'B'|null, label, a: {uid, pokemon, type, level}, b: {...},
///   to: [chi non combatte], stakes: {uid: {on, amount}}, winnerSide, payouts: {uid: n}, toFighter, endedAt}`.
/// Gli stessi dati servono al popup "Risonanza!", alla scheda "Lotta in corso", alla spilla e alla lavagna.
class ResonanceService {
  static final _db = FirebaseFirestore.instance;

  static CollectionReference<Map<String, dynamic>> col(String party) => PartyService.party(party).collection('bets');

  /// Le ultime lotte del party (in corso e finite), dalla più recente.
  static Stream<QuerySnapshot<Map<String, dynamic>>> watch(String party) => shared(
      'bets:$party', () => col(party).orderBy('at', descending: true).limit(15).snapshots());

  static Stream<DocumentSnapshot<Map<String, dynamic>>> watchOne(String party, String battleId) =>
      shared('bet:$party:$battleId', () => col(party).doc(battleId).snapshots());

  static Map<String, dynamic> _fighter(Map p, {int? level}) => {
        'uid': p['uid'],
        'pokemon': p['pokemon_name'],
        'type': p['type'],
        if (level != null) 'level': level,
        if (p['trainer'] != null) 'trainer': p['trainer'],
      };

  static List<String> _moveTypes(Map p) => [
        for (final m in ((p['moveset_data'] as Map?) ?? const {}).values)
          if (m is Map) '${m['MoveType'] ?? ''}',
      ];

  static List<String> _weak(Map p) => [for (final w in (p['debolezze'] as List?) ?? const []) '$w'];

  /// All'inizio di una lotta già partita: crea la risonanza (non per i selvatici).
  static Future<void> start(String battleId) async {
    try {
      final b = (await _db.collection('Battles').doc(battleId).get()).data();
      if (b == null || b['wild'] == true) return;
      final a = b['playerA'] as Map?, o = b['playerB'] as Map?;
      if (a == null || o == null) return;
      final aUid = '${a['uid']}', oUid = '${o['uid']}';
      final party = b['party'] as String? ?? await PartyService.actualParty(aUid);
      if (party == null) return;
      Future<int?> level(String uid) async =>
          uid.startsWith('gym:') ? null : _i((await _db.collection('Users').doc(uid).get()).data()?['gameLevel'], 1);
      final players = (await PartyService.players(party).get()).docs.map((d) => d.id).toList();
      // dove si combatte: mai il luogo di una lotta tra giocatori o con il leggendario personale
      final String? label = b['champion'] == true
          ? 'contro il Campione, nella Gilda'
          : b['legendary'] == true
              ? 'contro il leggendario dell’evento'
              : b['personalLegendary'] == true
                  ? 'contro il suo leggendario'
                  : b['npc'] == true
                      ? 'contro ${b['gymName'] ?? 'il capopalestra'}'
                      : null;
      await col(party).doc(battleId).set({
        'battleId': battleId,
        'at': FieldValue.serverTimestamp(),
        'open': true,
        'settled': false,
        'favorite': favoriteSide(movesA: _moveTypes(a), movesB: _moveTypes(o), weakA: _weak(a), weakB: _weak(o)),
        'label': label,
        'npc': oUid.startsWith('gym:'),
        'a': _fighter(a, level: await level(aUid)),
        'b': _fighter(o, level: await level(oUid)),
        'to': [for (final p in players) if (p != aUid && p != oUid) p],
        'stakes': <String, dynamic>{},
      });
    } catch (e) {
      debugPrint('Risonanza non creata: $e');
    }
  }

  /// Fine del primo turno: le scommesse si chiudono.
  static Future<void> close(String party, String battleId) =>
      col(party).doc(battleId).set({'open': false}, SetOptions(merge: true)).catchError((_) {});

  /// Una puntata: [side] 'A' o 'B', da [kBetMin] a [kBetMax] monete, una sola per lotta, solo per chi non combatte,
  /// fino alla fine del primo turno. Le monete si tolgono subito.
  static Future<void> bet(String party, String battleId, String uid, String side, int amount) async {
    await PauseService.check(party, uid);
    if (amount < kBetMin || amount > kBetMax) throw Exception('Si puntano da $kBetMin a $kBetMax monete');
    final ref = col(party).doc(battleId);
    final bRef = _db.collection('Battles').doc(battleId);
    final uRef = _db.collection('Users').doc(uid);
    await _db.runTransaction((tx) async {
      final d = (await tx.get(ref)).data();
      final battle = (await tx.get(bRef)).data();
      final u = (await tx.get(uRef)).data();
      if (d == null) throw Exception('Lotta non trovata');
      if (d['open'] != true || battle?['status'] != 'in_progress' || _i(battle?['turn_number']) >= 1) {
        throw Exception('Scommesse chiuse');
      }
      if ((d['a'] as Map?)?['uid'] == uid || (d['b'] as Map?)?['uid'] == uid) throw Exception('Non puoi scommettere sulla tua lotta');
      if ((d['stakes'] as Map?)?[uid] != null) throw Exception('Hai già puntato su questa lotta');
      final coins = _i(u?['coins']);
      if (coins < amount) throw Exception('Monete insufficienti');
      tx.set(uRef, {'coins': coins - amount}, SetOptions(merge: true));
      tx.update(ref, {'stakes.$uid': {'on': side, 'amount': amount}});
    });
  }

  static Map<String, Stake> stakesOf(Map<String, dynamic>? d) => {
        for (final e in ((d?['stakes'] as Map?) ?? const {}).entries)
          if (e.value is Map) '${e.key}': Stake('${(e.value as Map)['on']}', _i((e.value as Map)['amount'])),
      };

  /// Fine della lotta: il totalizzatore paga, una volta sola (`settled` in transazione).
  /// [winnerUid] null = nessun vincitore (Cristallo di fumo, pareggio): tutti rimborsati.
  static Future<void> settle(String party, String battleId, String? winnerUid) async {
    final ref = col(party).doc(battleId);
    Map<String, dynamic>? log; // per la Cronaca della Gazzetta
    try {
      await _db.runTransaction((tx) async {
        final d = (await tx.get(ref)).data();
        if (d == null || d['settled'] == true) return;
        final aUid = (d['a'] as Map?)?['uid'], bUid = (d['b'] as Map?)?['uid'];
        final side = winnerUid == null ? null : (winnerUid == aUid ? 'A' : (winnerUid == bUid ? 'B' : null));
        final o = settleBets(stakesOf(d),
            winner: side, winnerIsPlayer: winnerUid != null && !winnerUid.startsWith('gym:'), favorite: d['favorite'] as String?);
        final gains = <String, int>{...o.pay};
        if (o.toFighter > 0 && winnerUid != null) gains[winnerUid] = (gains[winnerUid] ?? 0) + o.toFighter;
        // prima tutte le letture, poi le scritture
        final users = <String, int>{};
        for (final uid in gains.keys) {
          users[uid] = _i((await tx.get(_db.collection('Users').doc(uid))).data()?['coins']);
        }
        // Scommettitore: guadagno netto di chi ha puntato (vincite meno puntata)
        final net = <String, int>{
          for (final e in stakesOf(d).entries) e.key: (o.pay[e.key] ?? 0) - e.value.amount,
        };
        for (final uid in {...gains.keys, ...net.keys}) {
          final g = gains[uid] ?? 0;
          tx.set(_db.collection('Users').doc(uid), {
            if (g > 0) 'coins': users[uid]! + g,
            if ((net[uid] ?? 0) != 0) 'betNet': FieldValue.increment(net[uid]!),
          }, SetOptions(merge: true));
        }
        if (side != null) {
          final w = d[side == 'A' ? 'a' : 'b'] as Map?, l = d[side == 'A' ? 'b' : 'a'] as Map?;
          final best = net.entries.where((e) => e.value > 0).fold<MapEntry<String, int>?>(
              null, (b, e) => b == null || e.value > b.value ? e : b);
          log = {
            'winner': _name(w),
            'loser': _name(l),
            'upset': d['favorite'] != null && d['favorite'] != side,
            'bettor': best?.key,
            'bet': best?.value ?? 0,
          };
        }
        tx.update(ref, {
          'open': false,
          'settled': true,
          'winnerSide': side,
          'payouts': o.pay,
          'toFighter': o.toFighter,
          'toBank': o.toBank,
          'endedAt': FieldValue.serverTimestamp(),
        });
      });
    } catch (e) {
      debugPrint('Scommesse non pagate: $e');
    }
    final l = log;
    if (l != null) {
      await GazetteService.logFight(party,
          winner: '${l['winner']}',
          loser: '${l['loser']}',
          upset: l['upset'] == true,
          bettor: l['bettor'] as String?,
          bet: _i(l['bet']));
    }
  }

  /// Nome per la Cronaca: il giocatore, l'allenatore dell'NPC o il Pokémon (leggendario).
  static String _name(Map? f) {
    final uid = '${f?['uid']}';
    if (!uid.startsWith('gym:')) return uid;
    return f?['trainer'] != null ? '${f!['trainer']}' : '${f?['pokemon'] ?? 'un leggendario'}';
  }
}
