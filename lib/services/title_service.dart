import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../table/levels.dart';
import '../table/rivals.dart';
import '../table/titles.dart';
import '../table/zones.dart';
import 'ability_service.dart';
import 'item_service.dart';
import 'party_service.dart';
import 'table_service.dart';

/// I titoli segreti in partita (regole in lib/table/titles.dart, pilot-2.md sezione 0). Solo al tavolo: dal vivo
/// restano le vie della vittoria.
class TitleService {
  static final _rnd = Random();

  static DocumentReference<Map<String, dynamic>> playerRef(String party, String uid) => PartyService.players(party).doc(uid);

  /// I titoli sono in gioco in questa partita (al tavolo, dalla partita avviata con i titoli).
  static bool active(Map<String, dynamic>? st) => st?['titleMode'] == true;

  static List<String> keysOf(Map<String, dynamic>? player, [String field = 'titles']) =>
      [for (final k in (player?[field] as List? ?? const [])) '$k'];

  /// Il contesto della partita per le soglie (regioni e capipalestra in gioco, giocatori).
  /// In solitario i rivali NPC contano come giocatori (Duellante, missione).
  static TitleContext contextOf(Map<String, dynamic>? st, int players) {
    players += rivalsOf(st).length;
    final zones = [for (final z in (st?['biomes'] as List? ?? const [])) '$z'];
    return TitleContext(
      zonesInPlay: zones,
      gymsInPlay: zones.where((z) => kZoneGyms.containsKey(z)).length,
      players: players,
      solo: isSolo(st),
      locals: !openPositions(st),
    );
  }

  /// Avanzamento dei titoli di un giocatore.
  static List<TitleProgress> progressOf(Map<String, dynamic>? player, Map<String, dynamic>? user,
          {required TitleContext ctx}) =>
      [for (final k in keysOf(player)) titleProgress(k, user, ctx: ctx, huntTargets: huntOf(player))];

  /// I bersagli della missione "Trova e sconfiggi".
  static List<String> huntOf(Map<String, dynamic>? player) => keysOf(player, 'huntTargets');

  /// Campi di `Users/{uid}` da azzerare a ogni nuova partita.
  static Map<String, dynamic> resetUserFields() => {
        'legendaryBeaten': FieldValue.delete(),
        'catchFamilies': FieldValue.delete(),
        'zonesVisited': ['hub'], // tutti partono dalla Gilda
        'localsZones': FieldValue.delete(),
        'betNet': FieldValue.delete(),
        'stealthWins': FieldValue.delete(),
        'itemsFound': FieldValue.delete(),
      };

  /// Nuova partita: 2 titoli segreti a testa più la missione "Trova e sconfiggi" con i suoi bersagli (nel batch di
  /// startGame).
  /// In solitario ([rivals] non vuoto) i titoli che servono altri giocatori sono fuori e la missione caccia i rivali.
  /// Nel livello Base non ci sono obiettivi segreti: si cancellano quelli della partita prima.
  static void assign(WriteBatch batch, String party, List<String> uids,
      {List<String> rivals = const [], GameLevel level = GameLevel.completo}) {
    if (level == GameLevel.base) {
      for (final u in uids) {
        batch.set(
            playerRef(party, u),
            {for (final k in ['titles', 'huntTargets', 'titlesDone', 'titlesRevealed', 'medalsTold']) k: FieldValue.delete()},
            SetOptions(merge: true));
      }
      return;
    }
    final solo = rivals.isNotEmpty;
    final titles = assignTitles(uids, rnd: _rnd, exclude: excludedTitles(level, solo: solo));
    final hunts = solo ? {for (final u in uids) u: assignSoloHunt(rivals, rnd: _rnd)} : assignHunts(uids, rnd: _rnd);
    for (final e in titles.entries) {
      final hunt = hunts[e.key] ?? const <String>[];
      batch.set(
          playerRef(party, e.key),
          {
            'titles': [...e.value, if (hunt.isNotEmpty) TitleKey.caccia],
            'huntTargets': hunt,
            'titlesDone': <String>[],
            'titlesRevealed': <String>[],
          },
          SetOptions(merge: true));
    }
  }

  /// Dopo ogni progresso di [uid]: i titoli appena completati finiscono in `titlesDone`; la spilla della Gilda risuona
  /// per tutti ("Marco ha completato un obiettivo", senza dire quale). Con tutti completati (2 titoli e la missione) la
  /// partita è vinta.
  static Future<void> check(String party, String uid) async {
    final p = (await PartyService.party(party).get()).data();
    if (p?['gameOver'] != null) return;
    final st = (await TableService.stateRef(party).get()).data();
    if (!active(st)) return;
    if (isBase(st)) return _checkMedals(party, uid);
    final pref = playerRef(party, uid);
    final player = (await pref.get()).data();
    final mine = keysOf(player);
    if (mine.isEmpty) return;
    final done = keysOf(player, 'titlesDone').toSet();
    final user = (await ItemService.userRef(uid).get()).data();
    final players = (await PartyService.players(party).get()).docs;
    final ctx = contextOf(st, players.length);
    final fresh = [
      for (final k in mine)
        if (!done.contains(k) &&
            titleProgress(k, user, ctx: ctx, huntTargets: huntOf(player)).done)
          k,
    ];
    if (fresh.isEmpty) return;
    // in transazione: se due controlli partono insieme il titolo si annuncia una volta sola
    final added = await FirebaseFirestore.instance.runTransaction<List<String>>((tx) async {
      final cur = keysOf((await tx.get(pref)).data(), 'titlesDone').toSet();
      final add = [for (final k in fresh) if (!cur.contains(k)) k];
      if (add.isNotEmpty) tx.set(pref, {'titlesDone': FieldValue.arrayUnion(add)}, SetOptions(merge: true));
      return add;
    });
    if (added.isEmpty) return;
    final total = done.length + added.length;
    for (final k in added) {
      await AbilityService.notice(
          party,
          [uid],
          k == TitleKey.caccia
              ? '🎯 Hai completato la missione Trova e sconfiggi! ($total/${mine.length})'
              : '🏅 Hai completato il titolo ${titleDef(k)?.name ?? k}! ($total/${mine.length})');
    }
    await AbilityService.notice(party, [for (final o in players) if (o.id != uid) o.id],
        '🏅 $uid ha completato un obiettivo ($total/${mine.length})');
    // la spilla della Gilda risuona per tutti
    await PartyService.party(party).set({'titleEvent': {'uid': uid, 'count': total, 'at': FieldValue.serverTimestamp()}},
        SetOptions(merge: true));
    if (total >= mine.length) await endGame(party, winner: uid);
  }

  /// Livello Base: a una medaglia dalla vittoria lo sanno tutti (una volta sola), a [kBaseMedals] la partita è vinta.
  static Future<void> _checkMedals(String party, String uid) async {
    final n = baseMedals((await ItemService.userRef(uid).get()).data()).length;
    if (n >= kBaseMedals) return endGame(party, winner: uid);
    if (n != kBaseMedals - 1) return;
    final pref = playerRef(party, uid);
    final first = await FirebaseFirestore.instance.runTransaction<bool>((tx) async {
      if ((await tx.get(pref)).data()?['medalsTold'] == true) return false;
      tx.set(pref, {'medalsTold': true}, SetOptions(merge: true));
      return true;
    });
    if (!first) return;
    await AbilityService.notice(party, [for (final o in (await PartyService.players(party).get()).docs) o.id],
        '🏅 A $uid manca una medaglia');
  }

  /// Chi ha dato una medaglia, da mostrare: il capopalestra della regione o il nome del giocatore.
  static String medalFrom(Medal m) => m.zone == null ? m.from : 'Capopalestra di ${zoneSpec(m.zone!).name}';

  /// Fine partita del livello Base: medaglie, poi livello, poi monete. Si scrive una volta sola: se due giocatori
  /// arrivano insieme alla terza medaglia vince il primo che la app registra.
  static Future<void> _endBase(String party, {String? winner}) async {
    final rows = <Map<String, dynamic>>[];
    for (final p in (await PartyService.players(party).get()).docs) {
      final u = (await ItemService.userRef(p.id).get()).data();
      final medals = baseMedals(u);
      rows.add({
        'uid': p.id,
        'medals': medals.length,
        'from': [for (final m in medals) medalFrom(m)],
        'level': (u?['gameLevel'] as num?)?.toInt() ?? 1,
        'coins': ItemService.coinsOf(u),
      });
    }
    rows.sort((a, b) {
      if (winner != null && (a['uid'] == winner) != (b['uid'] == winner)) return a['uid'] == winner ? -1 : 1;
      return compareBaseRows(a, b);
    });
    final ref = PartyService.party(party);
    await FirebaseFirestore.instance.runTransaction<void>((tx) async {
      if ((await tx.get(ref)).data()?['gameOver'] != null) return;
      tx.set(
          ref,
          {
            'gameOver': {
              'winner': winner,
              'way': 'medaglie',
              'title': null,
              'baseMode': true,
              'ranking': rows,
              'id': DateTime.now().millisecondsSinceEpoch,
              'at': FieldValue.serverTimestamp(),
            },
          },
          SetOptions(merge: true));
    });
  }

  /// Vittoria in PvP: si svela un titolo dell'avversario (a caso tra quelli non ancora svelati). Restituisce il nome.
  static Future<String?> revealOnPvp(String party, String winner, String loser) async {
    final st = (await TableService.stateRef(party).get()).data();
    if (!active(st)) return null;
    final ref = playerRef(party, loser);
    final p = (await ref.get()).data();
    // la missione non si svela: i bersagli restano segreti
    final hidden = [
      for (final k in keysOf(p))
        if (k != TitleKey.caccia && !keysOf(p, 'titlesRevealed').contains(k)) k,
    ];
    if (hidden.isEmpty) return null;
    final k = hidden[_rnd.nextInt(hidden.length)];
    await ref.set({'titlesRevealed': FieldValue.arrayUnion([k])}, SetOptions(merge: true));
    final name = titleDef(k)?.name ?? k;
    await AbilityService.notice(party, [winner], '🔎 Hai scoperto un titolo di $loser: $name');
    await AbilityService.notice(party, [loser], '🔎 $winner ha scoperto il tuo titolo $name');
    return name;
  }

  /// Fine partita con i titoli: per chi li completa entrambi ([winner]) o quando il Master preme "Fine partita".
  /// Classifica: titoli completati, poi la percentuale nel titolo che manca (il migliore se mancano tutti e due), poi
  /// il livello. Si svelano tutti i titoli.
  static Future<void> endGame(String party, {String? winner}) async {
    final st = (await TableService.stateRef(party).get()).data();
    if (isBase(st)) return _endBase(party, winner: winner);
    final players = (await PartyService.players(party).get()).docs;
    final ctx = contextOf(st, players.length);
    final rows = <Map<String, dynamic>>[];
    final titles = <String, List<String>>{};
    for (final p in players) {
      final u = (await ItemService.userRef(p.id).get()).data();
      final prog = progressOf(p.data(), u, ctx: ctx);
      final done = keysOf(p.data(), 'titlesDone').toSet();
      final missing = [for (final t in prog) if (!done.contains(t.def.key)) t];
      rows.add({
        'uid': p.id,
        'done': done.length,
        'percent': missing.isEmpty ? 100 : missing.map((t) => t.percent).reduce(max),
        'level': (u?['gameLevel'] as num?)?.toInt() ?? 1,
        'titles': [
          for (final t in prog)
            {
              'name': t.def.key == TitleKey.caccia ? '${t.def.name} (${huntOf(p.data()).join(', ')})' : t.def.name,
              'done': done.contains(t.def.key),
              'label': t.label,
            },
        ],
      });
      titles[p.id] = keysOf(p.data());
    }
    rows.sort((a, b) {
      if (winner != null && (a['uid'] == winner) != (b['uid'] == winner)) return a['uid'] == winner ? -1 : 1;
      return compareTitleRows(a, b);
    });
    await PartyService.party(party).set({
      'gameOver': {
        'winner': winner,
        'way': 'titoli',
        'title': null,
        'titleMode': true,
        'ranking': rows,
        'id': DateTime.now().millisecondsSinceEpoch, // identifica questa fine partita (popup)
        'at': FieldValue.serverTimestamp(),
      },
    }, SetOptions(merge: true));
  }
}
