import 'dart:io';
import 'dart:math';

import 'package:companion2/services/battle_service.dart';
import 'package:companion2/table/pause.dart';
import 'package:companion2/table/phases.dart';
import 'package:companion2/table/titles.dart';
import 'package:companion2/table/tournament.dart';
import 'package:companion2/widgets/game_manual.dart';
import 'package:companion2/widgets/game_popups.dart';
import 'package:companion2/widgets/pause_view.dart';
import 'package:companion2/widgets/popup_queue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> game({List<String> order = const ['a', 'b', 'c'], Map<String, dynamic> extra = const {}}) => {
      'started': true,
      'order': order,
      'actionsPerPlayer': 2,
      'round': 3,
      'used': <String, int>{},
      ...extra,
    };
const paused = {'paused': {'by': 'a', 'at': 1000}};

/// Il corpo di un metodo statico nel sorgente.
String body(String file, String name) {
  final s = File('lib/services/$file.dart').readAsStringSync();
  final i = s.indexOf(RegExp('  static Future<[^=\\n]*> $name\\('));
  expect(i, greaterThanOrEqualTo(0), reason: '$file.$name');
  return s.substring(i, min(s.length, i + 900));
}

void main() {
  test('in pausa nessuno agisce, neanche le reazioni obbligate, e la fase non passa', () {
    final st = game(extra: paused);
    for (final k in [ActKind.move, ActKind.search, ActKind.wait, ActKind.forced]) {
      expect(actBlock(state: st, user: const {}, uid: 'a', kind: k), kPausedText);
    }
    expect(concludeBlock(st, 'a'), kPausedText);
    final done = {'done': {'a': true, 'b': true, 'c': true}};
    expect(settle(game(extra: {...paused, ...done})).advanced, 0);
    expect(settle(game(extra: done)).advanced, 1); // alla ripresa passa
  });

  test('ogni azione di gioco controlla la pausa', () {
    const guarded = {
      'table_service': [
        'challengeInRegion', 'answerDuel', 'moveTo', 'elude', 'face', 'priorityChallenge', 'searchTracks', 'requestLocals', //
        'challengeZoneGym', 'sectorAction', 'fleeWild', 'fightWild', 'claimEventItem', 'challengeLegendary', 'waitInPlace',
        'castVote', 'answerCheck', 'answerCheckClover', 'createManualEvent', 'activateEvent',
      ],
      'ability_service': ['use', 'challenge', 'ambushChallenge'],
      'item_service': [
        'useAnima', 'useRopeOnTrap', 'placeTrap', 'answerTrade', 'offerTrade', 'useLens', 'useHourglass', 'useRadar', //
        'replaceMoveWithTm', 'buy',
      ],
      'search_service': ['search', 'dropItem', 'retakeDropped'],
      'council_service': ['vote', 'close'],
      'resonance_service': ['bet'],
      'gazette_service': ['buy'],
      'victory_service': ['buyTitle'],
      'rival_service': ['challenge'],
      'tournament_service': ['nextRound', 'predict', 'ready', 'startReady'],
      'battle_service': [
        'createBattle', 'joinBattle', 'createForcedBattle', 'createGymBattle', 'chooseAction', 'answerClover', //
        'useBattleItem', 'throwBall', 'declarePrefight', 'declareCandy', 'flee', 'healOutsideBattle', 'useOutsideBattle',
      ],
    };
    guarded.forEach((f, names) {
      for (final n in names) {
        expect(body(f, n), contains(RegExp(r'PauseService\.(check|checkUser|paused)\(')), reason: '$f.$n');
      }
    });
  });

  test('i conti alla rovescia ripartono dal tempo che mancava', () {
    expect(shiftUntil(16000, pausedAt: 10000, now: 70000), 76000);
    expect(shiftUntil(9000, pausedAt: 10000, now: 70000), 9000); // era già scaduto
  });

  test('assente: la fase non lo aspetta, non agisce, rientra dalla fase dopo con le azioni complete', () {
    var st = game(extra: {
      'absent': {'c': true},
      'done': {'a': true, 'b': true},
    });
    expect(phasePlayers(st), ['a', 'b']);
    expect(actBlock(state: st, user: const {}, uid: 'c', kind: ActKind.forced), contains('assente'));
    expect(restingAway(st), ['c']);
    st = {...st, ...settle(st).patch};
    expect(st['round'], 4);
    expect(st['absent'], {'c': true}); // resta assente per tutte le fasi che servono

    st = {...st, 'absent': absentAfterReturn(st, 'c')};
    expect(isComingBack(st, 'c'), isTrue);
    expect(restingAway(st), isEmpty);
    expect(waitingFor(st), ['a', 'b']);
    st = {...st, 'done': {'a': true, 'b': true}, 'used': {'c': 1}};
    final s = settle(st);
    expect(s.advanced, 1);
    st = {...st, ...s.patch};
    expect(st['absent'], isEmpty);
    expect(waitingFor(st), contains('c'));
    expect(actionsLeft(st, 'c'), 2);
  });

  test('assenti tutti: la fase non corre da sola e chi riprende rientra subito', () {
    final st = game(extra: {'absent': {'a': true, 'b': true, 'c': true}});
    expect(settle(st).advanced, 0);
    final back = {...st, 'absent': absentAfterReturn(st, 'b')};
    expect(phasePlayers(back), ['b']);
    expect(actBlock(state: back, user: const {}, uid: 'b', kind: ActKind.search), isNull);
  });

  test('Trova e sconfiggi: chi cercava l’assente riceve un altro bersaglio', () {
    for (var s = 0; s < 20; s++) {
      final t = replaceHuntTarget(['x', 'b'], 'x', hunter: 'a', present: ['a', 'b', 'c', 'd'], beaten: ['d'], rnd: Random(s));
      expect(t, ['c', 'b']); // non sé stesso, non uno che cerca già, non uno già battuto
    }
    expect(replaceHuntTarget(['x'], 'x', hunter: 'a', present: ['a', 'b'], beaten: ['x']), ['x']); // già battuto: vale
    expect(replaceHuntTarget(['x', 'b'], 'x', hunter: 'a', present: ['a', 'b']), ['x', 'b']); // nessun altro
    expect(replaceHuntTarget(['b'], 'x', hunter: 'a', present: ['a', 'b', 'c']), ['b']);
  });

  test('Master scollegato da più di 3 minuti', () {
    final now = DateTime(2026, 12, 30, 21);
    expect(masterGone(now.subtract(const Duration(minutes: 3)), now), isFalse);
    expect(masterGone(now.subtract(const Duration(minutes: 3, seconds: 1)), now), isTrue);
    expect(masterGone(null, now), isTrue);
    expect(masterGone(null, null), isFalse); // non so ancora che ore sono per il server
    expect(isConnected(now.subtract(const Duration(seconds: 60)), now), isTrue);
    expect(isConnected(now.subtract(const Duration(seconds: 100)), now), isFalse);
  });

  test('stesso giocatore su due telefoni: una sola scelta per turno, un solo strumento', () {
    final now = DateTime.fromMillisecondsSinceEpoch(100000);
    Map<String, dynamic> d(Map<String, dynamic> p, [Map<String, dynamic> x = const {}]) =>
        {'status': 'in_progress', 'turn_number': 4, 'playerA': p, ...x};
    String? block(Map<String, dynamic> b, {bool claimed = false}) =>
        BattleService.choiceBlock(b, 'playerA', claimed: claimed, now: now);
    expect(block(d({})), isNull);
    expect(block(d({'turn_ready': true})), contains('già scelto'));
    final claim = {'claim': {'turn': 4, 'at': 98000}};
    expect(block(d(claim)), contains('strumento'));
    expect(block(d(claim), claimed: true), isNull);
    expect(block(d({'claim': {'turn': 3, 'at': 98000}})), isNull); // turno passato
    expect(block(d({'claim': {'turn': 4, 'at': 80000}})), isNull); // chi l'aveva prenotato si è chiuso
    expect(block(d({}, {'catchPending': {'by': 'a'}})), contains('cattura'));
    expect(block(d({}, {'status': 'draw'})), isNotNull);
  });

  test('"Tocca a": solo quando l’altro deve fare qualcosa', () {
    final now = DateTime(2026);
    bool need(String u, Map<String, dynamic> st,
            {Map<String, dynamic>? user, List<Map<String, dynamic>> req = const [], Map<String, dynamic>? battle, Map<String, dynamic>? tour, Map<String, dynamic>? council}) =>
        needsAttention(u, st: st, user: user, requests: req, battle: battle, tour: tour, council: council, now: now);
    expect(need('b', game()), isTrue); // ha azioni
    expect(need('b', game(extra: paused)), isFalse);
    expect(need('b', game(extra: {'absent': {'b': true}})), isFalse);
    final done = game(extra: {'done': {'b': true}});
    expect(need('b', done), isFalse);
    expect(need('b', done, user: {'duelRequest': {'from': 'a'}}), isTrue);
    final vote = {'uid': 'a', 'approver': 'c', 'voters': ['b', 'c'], 'votes': <String, int>{}, 'voteUntil': now.millisecondsSinceEpoch + 5000};
    expect(need('b', done, req: [vote]), isTrue);
    expect(need('b', done, req: [{...vote, 'votes': {'b': 0}}]), isFalse);
    expect(need('b', done, req: [{'uid': 'a', 'approver': 'b'}]), isTrue);
    expect(need('b', done, council: {'voters': ['a', 'b', 'c'], 'votes': {'a': 1}}), isTrue);
    expect(need('b', done, council: {'voters': ['a', 'b', 'c'], 'votes': {'b': 1}}), isFalse);
    Map<String, dynamic> fight(bool ready) =>
        {'status': 'in_progress', 'playerA': {'uid': 'a'}, 'playerB': {'uid': 'b', 'turn_ready': ready}};
    expect(need('b', game(), battle: fight(false)), isTrue);
    expect(need('b', game(), battle: fight(true)), isFalse); // ha scelto: aspetta l'altro
    final t = newTournament(['a', 'b', 'c', 'd'], id: 1, gymTypes: const ['Fuoco'], rnd: Random(1));
    expect(need('b', {'gameType': kGameTournament}, tour: t), isTrue);
    expect(need('b', {'gameType': kGameTournament}, tour: {...t, 'status': 'done'}), isFalse);
  });

  test('cambiando giocatore: schede fissate pulite, popup già visti ricordati per ognuno', () {
    final c = PopupCenter()..useFor('a');
    expect(c.firstTime('x'), isTrue);
    c.pin('x', 't', const [Colors.red], (_, __) => const SizedBox());
    c.useFor('b');
    expect(c.pinned, isEmpty);
    expect(c.firstTime('x'), isTrue);
    c.useFor('a');
    expect(c.firstTime('x'), isFalse);
  });

  testWidgets('coda svuotata a popup aperto: quello vecchio non sblocca la coda nuova', (tester) async {
    final q = PopupQueue.instance..reset();
    var open = 0, most = 0;
    Future<void> show(int ms) async {
      open++;
      most = max(most, open);
      await Future<void>.delayed(Duration(milliseconds: ms));
      open--;
    }

    q.add(1, () async => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump(const Duration(milliseconds: 400));
    q.reset();
    q.add(1, () => show(5000));
    q.add(1, () => show(100));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(most, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(open, 0);
    q.reset();
  });

  testWidgets('schermata coperta: dice solo a chi passare il telefono; "Annulla" torna indietro', (tester) async {
    kPassingTo.value = 'Marco';
    await tester.pumpWidget(const MaterialApp(home: PassPhoneScreen(to: 'Marco')));
    expect(find.text('Passa il telefono a Marco'), findsOneWidget);
    expect(find.text('Sono Marco'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    expect(kPassingTo.value, isNull);
  });

  test('il manuale parla della pausa in Avventura e nel Torneo', () {
    for (final st in [game(), <String, dynamic>{'gameType': kGameTournament}]) {
      expect([for (final s in manualFor(st)) s.$1], contains('Pausa e giocatori assenti'));
    }
  });
}
