import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:companion2/table/signs.dart';
import 'package:companion2/widgets/sector_sign.dart';

Map<String, dynamic> mark(String id, {String zone = 'neve', int sector = 2, int round = 10, int noise = 2, List<String> uids = const ['bob']}) =>
    {'id': id, 'zone': zone, 'sector': sector, 'round': round, 'noise': noise, 'uids': uids, 'types': ['Fuoco']};

Map<String, dynamic> trace(String id,
        {String uid = 'bob', String kind = 'move', String zone = 'neve', int sector = 2, int round = 10, int strength = 3, bool old = false}) =>
    {'id': id, 'uid': uid, 'kind': kind, 'zone': zone, 'sector': sector, 'round': round, 'strength': strength, if (old) 'old': true};

SectorSign? pick({List<Map<String, dynamic>> traces = const [], List<Map<String, dynamic>> marks = const [], int per = 0, int round = 10, Set<String> seen = const {}}) =>
    pickSectorSign(uid: 'ale', zone: 'neve', sector: 2, round: round, perception: per, traces: traces, marks: marks, seen: seen);

void main() {
  test('nessuna frase senza fatti', () => expect(pick(), isNull));

  test('i propri fatti non contano', () {
    expect(pick(traces: [trace('t1', uid: 'ale')], marks: [mark('m1', uids: ['ale', 'bob'])]), isNull);
    // anche una lotta propria in un altro settore della regione non fa nascere voci
    expect(pick(marks: [mark('m2', sector: 3, uids: ['ale'])]), isNull);
  });

  test('le tracce `old` delle partite vecchie non fanno mai comparire una frase', () {
    expect(pick(traces: [trace('t1', old: true, strength: 3)], per: 20), isNull);
  });

  test('ordine: scompiglio, poi impronte, poi voci', () {
    final t = [trace('t1')];
    final here = mark('m1');
    final there = mark('m2', sector: 4);
    expect(pick(traces: t, marks: [there, here])!.kind, SignKind.scompiglio);
    expect(pick(traces: t, marks: [there])!.kind, SignKind.impronte);
    expect(pick(marks: [there])!.kind, SignKind.voci);
    // le voci solo dalla stessa regione
    expect(pick(marks: [mark('m3', zone: 'vulcano')]), isNull);
  });

  test('le lotte contano con rumore 2 o più; le tracce di lotta non sono impronte', () {
    expect(pick(marks: [mark('m1', noise: 1)]), isNull);
    expect(pick(traces: [trace('t1', kind: 'fight')]), isNull);
  });

  test('scadenza: la fase in corso e le 3 prima (un giorno)', () {
    expect(pick(marks: [mark('m1', round: 7)], round: 10)!.kind, SignKind.scompiglio);
    expect(pick(marks: [mark('m1', round: 6)], round: 10), isNull);
    expect(pick(traces: [trace('t1', round: 7)], round: 10)!.kind, SignKind.impronte);
    expect(pick(traces: [trace('t1', round: 6)], round: 10), isNull);
  });

  test('soglie della Percezione: evidenti tutti, chiare 6, deboli 10', () {
    expect(pick(traces: [trace('t', strength: 3)], per: 0)!.strength, 3);
    expect(pick(traces: [trace('t', strength: 2)], per: 5), isNull);
    expect(pick(traces: [trace('t', strength: 2)], per: 6)!.strength, 2);
    expect(pick(traces: [trace('t', strength: 1)], per: 9), isNull);
    expect(pick(traces: [trace('t', strength: 1)], per: 10)!.strength, 1);
    // con più tracce conta la più forte che si nota
    expect(pick(traces: [trace('a', strength: 1), trace('b', strength: 2)], per: 10)!.factId, 't:b');
    expect(footprintNoticed(2, 3 + 3), isTrue); // la Lente (+3) arriva alla soglia
  });

  test('lo stesso fatto non si ripete', () {
    final marks = [mark('m1'), mark('m2', round: 9)];
    expect(pick(marks: marks)!.factId, 'm:m1'); // l'ultima lotta
    expect(pick(marks: marks, seen: {'m:m1'})!.factId, 'm:m2');
    expect(pick(marks: marks, seen: {'m:m1', 'm:m2'}), isNull);
    // le voci su una lotta non nascondono lo scompiglio nel suo settore
    expect(pick(marks: [mark('m1')], seen: {'v:m1'})!.kind, SignKind.scompiglio);
  });

  test('testi: la parola cambia con la forza, mai nomi', () {
    expect(signText(SignKind.impronte, 'neve', 3), 'Impronte decise nella neve');
    expect(signText(SignKind.impronte, 'isola', 1), 'Impronte appena visibili sulla sabbia chiara');
    expect(signText(SignKind.scompiglio, 'hub'), contains('bancarella'));
    expect(signAction(SignKind.voci), 'Parla con i locali');
    expect(signAction(SignKind.impronte), 'Cerca tracce');
  });

  test('la frase resta solo nel settore in cui è nata', () {
    final s = const SectorSign(SignKind.voci, 'v:1').toMap('neve', 2);
    expect(signStillHere(s, {'zone': 'neve', 'sector': 2}), isTrue);
    expect(signStillHere(s, {'zone': 'neve', 'sector': 3}), isFalse);
  });

  test('Cerca tracce e locali raccontano la lotta', () {
    expect(searchFightLine(mark('m', round: 9, noise: 2), 9), '⚔️ Qui si è combattuto stamattina');
    expect(searchFightLine(mark('m', round: 9, noise: 3), 10), '⚔️ Qui si è combattuto stamattina: è stato uno scontro violento');
    expect(searchFightLine(mark('m', round: 8), 9), contains('ieri notte'));
    final m = mark('m', round: 10);
    expect(localsFightLine(m, 10, success: false, place: 'Teleferica'), 'Sì, c’è stata una battaglia, ma non so dirti dove');
    expect(localsFightLine(m, 10, success: true, place: 'Teleferica'), 'C’è stata una battaglia a Teleferica, oggi pomeriggio');
    expect(localsFightLine(m, 10, success: true, place: 'Teleferica', type: 'Fuoco'), endsWith('Uno sputava fuoco'));
  });

  testWidgets('la riga: frase, bottone e motivo se è grigio', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SectorSignRow(kind: SignKind.impronte, text: 'Impronte decise nella neve', onTap: () => taps++))));
    await tester.pumpAndSettle();
    expect(find.text('Impronte decise nella neve'), findsOneWidget);
    await tester.tap(find.text('Cerca tracce'));
    expect(taps, 1);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SectorSignRow(kind: SignKind.voci, text: 'x', block: 'Hai finito le azioni', onTap: () => taps++))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parla con i locali'));
    expect(taps, 1);
    expect(find.text('Hai finito le azioni'), findsOneWidget);
  });
}
