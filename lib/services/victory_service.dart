import 'package:cloud_firestore/cloud_firestore.dart';

import '../table/victory.dart';
import 'ability_service.dart';
import 'clue_service.dart';
import 'item_service.dart';
import 'party_service.dart';
import 'shared_stream.dart';
import 'table_service.dart';
import 'title_service.dart';

/// Le vie della vittoria in partita (regole in lib/table/victory.dart): controlla l'avanzamento dopo ogni progresso,
/// annuncia a tutti le sfide finali sbloccate e chiude la partita con la classifica.
class VictoryService {
  static final _db = FirebaseFirestore.instance;

  /// I documenti dei giocatori del party (per la "Corsa al titolo").
  static Stream<QuerySnapshot<Map<String, dynamic>>> watchPartyUsers(String party) => shared(
      'partyUsers:$party', () => _db.collection('Users').where('actualParty', isEqualTo: party).snapshots());

  /// L'avanzamento di [uid] in ogni via in gioco.
  static Future<List<WayProgress>> progressFor(String party, String uid,
      {Map<String, dynamic>? state, List<Map<String, dynamic>>? clues, int? players}) async {
    final st = state ?? (await TableService.stateRef(party).get()).data();
    final u = (await ItemService.userRef(uid).get()).data();
    final all = clues ?? [for (final d in (await ClueService.clues(party).get()).docs) d.data()];
    final n = players ?? (await PartyService.players(party).get()).docs.length;
    return progressOf(st, u, cluesInHand: ClueService.progress(all, uid), players: n);
  }

  /// Dopo un progresso di [uid] (medaglia, indizio in mano, cattura, vittoria in PvP...): se ha sbloccato una sfida
  /// finale lo dice a tutti ("Marco può sfidare il Campione"); se ha completato una via senza sfida finale ha vinto.
  /// Vince con la prima via che completa: la partita finisce lì.
  static Future<void> check(String party, String uid) async {
    final p = (await PartyService.party(party).get()).data();
    if (p?['gameOver'] != null) return;
    // al tavolo: titoli segreti
    if (TitleService.active((await TableService.stateRef(party).get()).data())) return TitleService.check(party, uid);
    final user = (await ItemService.userRef(uid).get()).data();
    final unlocked = (user?['finalUnlocked'] as Map?) ?? const {};
    for (final w in await progressFor(party, uid)) {
      if (!w.done) continue;
      switch (w.way.id) {
        case Way.cattura || Way.palestre:
          if (unlocked[w.way.id] == true) continue;
          await ItemService.userRef(uid).set({'finalUnlocked': {w.way.id: true}}, SetOptions(merge: true));
          final everyone = [for (final d in (await PartyService.players(party).get()).docs) d.id];
          await AbilityService.notice(party, [for (final o in everyone) if (o != uid) o],
              '🏆 $uid può sfidare ${w.way.finalChallenge}: è a un passo dal titolo di ${w.way.title}!');
          if (w.way.id == Way.cattura) {
            // il tuo leggendario compare in un settore impervio: dove, lo sai solo tu
            final where = await TableService.spawnMyLegendary(party, uid);
            await AbilityService.notice(party, [uid], '🐉 Hai completato le catture: $where. Battilo per vincere. Gli altri sanno '
                'che puoi sfidarlo, non dove.');
          } else {
            await AbilityService.notice(party, [uid],
                '🏆 Hai completato la via ${w.way.name}: ora puoi sfidare ${w.way.finalChallenge}. Gli altri lo sanno.');
          }
        case Way.tesoro || Way.lotta:
          await endGame(party, winner: uid, way: w.way.id);
          return;
        // Monete: la condizione è comprare il Titolo alla Gilda (vedi buyTitle)
      }
    }
  }

  /// Perché [user] non può comprare il Titolo (null = può): via delle Monete in gioco, alla Gilda (dal vivo nell'Hub),
  /// almeno [kTitlePrice] monete.
  static String? titleBlock({required Map<String, dynamic>? st, required Map<String, dynamic>? user}) {
    if (!activeWays(st).contains(Way.monete)) return 'La via delle Monete non è in gioco';
    if (!TableService.atGuild(user?['pos'] as Map?)) return 'Il Titolo si compra alla Gilda';
    final coins = ItemService.coinsOf(user);
    if (coins < kTitlePrice) return 'Servono $kTitlePrice monete (ne hai $coins)';
    return null;
  }

  /// Magnate: compri il Titolo alla Gilda (non costa azioni) e vinci la partita.
  static Future<void> buyTitle(String party, String uid) async {
    final st = (await TableService.stateRef(party).get()).data();
    final uref = ItemService.userRef(uid);
    final why = titleBlock(st: st, user: (await uref.get()).data());
    if (why != null) throw Exception(why);
    final ok = await _db.runTransaction<bool>((tx) async {
      final u = (await tx.get(uref)).data();
      if (ItemService.coinsOf(u) < kTitlePrice) return false;
      tx.set(uref, {'coins': ItemService.coinsOf(u) - kTitlePrice, 'titleBought': true}, SetOptions(merge: true));
      return true;
    });
    if (!ok) throw Exception('Servono $kTitlePrice monete');
    await endGame(party, winner: uid, way: Way.monete);
  }

  /// Fine partita: per chi completa per primo una via ([winner], [way]), oppure quando lo decide il tavolo (il Master
  /// preme "Fine partita"). Senza vincitore la classifica è per percentuale nella via più avanzata di ciascuno, a pari
  /// merito contano le medaglie, poi le monete. Ognuno scopre chi era il suo Babbo Natale segreto.
  static Future<void> endGame(String party, {String? winner, String? way}) async {
    final st = (await TableService.stateRef(party).get()).data();
    if (TitleService.active(st)) return TitleService.endGame(party, winner: winner);
    final all = [for (final d in (await ClueService.clues(party).get()).docs) d.data()];
    final players = (await PartyService.players(party).get()).docs;
    final rows = <Map<String, dynamic>>[];
    final santas = <String, String>{};
    for (final p in players) {
      final u = (await ItemService.userRef(p.id).get()).data();
      final prog = progressOf(st, u, cluesInHand: ClueService.progress(all, p.id), players: players.length);
      final best = bestWay(prog);
      rows.add({
        'uid': p.id,
        'way': best?.way.name,
        'wayLabel': best?.label,
        'percent': best == null ? 0 : (best.ratio * 100).round(),
        'clues': ClueService.progress(all, p.id),
        'badges': (u?['gameBadges'] as List?)?.length ?? 0,
        'coins': ItemService.coinsOf(u),
      });
      final to = p.data()['santaFor'];
      if (to is String) santas[to] = p.id;
    }
    rows.sort((a, b) {
      if (winner != null && (a['uid'] == winner) != (b['uid'] == winner)) return a['uid'] == winner ? -1 : 1;
      for (final k in ['percent', 'badges', 'coins']) {
        final c = (b[k] as int).compareTo(a[k] as int);
        if (c != 0) return c;
      }
      return 0;
    });
    await PartyService.party(party).set({
      'gameOver': {
        'winner': winner,
        'way': way,
        'title': way == null ? null : winWay(way).title,
        'ranking': rows,
        'santas': santas,
        'at': FieldValue.serverTimestamp(),
      },
    }, SetOptions(merge: true));
  }
}
