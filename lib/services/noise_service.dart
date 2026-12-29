import 'package:cloud_firestore/cloud_firestore.dart';

import '../table/hexmap.dart';
import '../table/levels.dart';
import '../table/noise.dart';
import 'item_service.dart';
import 'party_service.dart';
import 'table_service.dart';

int _i(dynamic v) => v is num ? v.toInt() : 0;

/// Sentire le lotte vicine (rumore-lotte.md, lib/table/noise.dart). Un documento per giocatore e lotta in
/// `Party/{codice}/noises/{battleId}_{uid}`: { uid, battleId, zone, sector, q, r (esagono della lotta), tier (0 solo
/// direzione, 1 distanza e intensità, 2 anche il tipo della mossa), noise, distance, direction, side (lato del proprio
/// esagono verso la lotta), text, active (finché la lotta dura), seq }. Si aggiorna solo se si capisce di più o il
/// rumore sale. Chi combatte non sa di essere stato sentito.
class NoiseService {
  static CollectionReference<Map<String, dynamic>> col(String party) => PartyService.party(party).collection('noises');

  /// Rumori che senti tu (la mappa disegna quelli attivi, i popup li annunciano).
  static Stream<QuerySnapshot<Map<String, dynamic>>> watchMine(String party, String uid) =>
      col(party).where('uid', isEqualTo: uid).snapshots();

  /// Il rumore della lotta è salito: chi è vicino e ha Percezione abbastanza alta la sente.
  static Future<void> notify(String battleId, Map<String, dynamic> battle) async {
    final fighters = [
      for (final k in ['playerA', 'playerB'])
        if ((battle[k] as Map?)?['uid'] case final String u when !u.startsWith('gym:')) u,
    ];
    if (fighters.isEmpty) return;
    final party = battle['party'] as String? ?? await PartyService.actualParty(fighters.first);
    if (party == null) return;
    final st = await TableService.loadLayout(party);
    if (openPositions(st)) return; // posizioni visibili: le lotte si vedono sulla mappa
    final map = TableService.hexMapOf(st);
    if (map == null) return; // partite iniziate prima della mappa a esagoni
    final pos = (await ItemService.userRef(fighters.first).get()).data()?['pos'] as Map?;
    if (pos == null) return;
    final at = map.cellOf('${pos['zone']}', _i(pos['sector']));
    if (at == null) return;
    final noise = _i(battle['noise']).clamp(1, 3);
    final moveType = '${battle['noiseType'] ?? ''}';
    for (final p in (await PartyService.players(party).get()).docs) {
      if (fighters.contains(p.id)) continue;
      final user = (await ItemService.userRef(p.id).get()).data();
      final mine = user?['pos'] as Map?;
      final here = mine == null ? null : map.cellOf('${mine['zone']}', _i(mine['sector']));
      if (here == null) continue;
      final distance = here.at.distance(at.at);
      if (distance == 0 || distance > kNoiseMaxDistance) continue; // nello stesso settore la lotta si vede comunque
      final margin = noiseMargin(await TableService.perception(p.id, user), noise, distance);
      if (margin < 0) continue;
      final tier = noiseTier(margin);
      final ref = col(party).doc('${battleId}_${p.id}');
      final old = (await ref.get()).data();
      if (old != null && _i(old['tier']) >= tier && _i(old['noise']) >= noise) continue;
      final direction = hexDirection(here.at, at.at);
      await ref.set({
        'uid': p.id,
        'battleId': battleId,
        'zone': at.zone,
        'sector': at.sector,
        'q': at.at.q,
        'r': at.at.r,
        'fromQ': here.at.q,
        'fromR': here.at.r,
        'side': hexSide(here.at, at.at),
        'tier': tier,
        'noise': noise,
        'distance': distance,
        'direction': direction,
        'text': noiseText(tier: tier, noise: noise, distance: distance, direction: direction, moveType: moveType),
        'active': true,
        'seq': FieldValue.increment(1),
        'at': FieldValue.serverTimestamp(),
      });
    }
  }

  /// Fine della lotta: i segni ⚔ sulla mappa si spengono.
  static Future<void> endBattle(String party, String battleId) async {
    for (final d in (await col(party).where('battleId', isEqualTo: battleId).get()).docs) {
      await d.reference.update({'active': false});
    }
  }

  /// Nuova partita: via i rumori della partita prima.
  static Future<void> clear(WriteBatch batch, String party) async {
    for (final d in (await col(party).get()).docs) {
      batch.delete(d.reference);
    }
  }

  /// Esagono della lotta (per la mappa).
  static Hex hexOf(Map<String, dynamic> n) => Hex(_i(n['q']), _i(n['r']));
}
