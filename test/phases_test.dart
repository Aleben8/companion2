import 'package:companion2/table/phases.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> st({int actions = 0, int round = 1, String? last}) =>
      {'started': true, 'actions': actions, 'round': round, 'lastUid': last, 'phaseActions': 5};

  test('fasi: 4 al giorno, il giro è la fase', () {
    expect(phaseLabel(1), 'Giorno 1 · Mattina');
    expect(phaseLabel(4), 'Giorno 1 · Notte');
    expect(phaseLabel(5), 'Giorno 2 · Mattina');
    expect(roundAfter(0, 5), 1);
    expect(roundAfter(4, 5), 1);
    expect(roundAfter(5, 5), 2);
    expect(roundAfter(21, 5), 5);
    expect(suggestedPhaseActions(4), 5);
  });

  test('quando: "nel pomeriggio", "domani mattina"', () {
    expect(whenLabel(2, 1), 'nel pomeriggio');
    expect(whenLabel(3, 1), 'stasera');
    expect(whenLabel(5, 3), 'domani mattina');
    expect(untilLabel(4, 2), 'fino a stanotte');
  });

  test('mai due volte di fila e mai due azioni uguali di fila', () {
    expect(actBlock(state: st(last: 'ash'), user: {}, uid: 'ash', kind: ActKind.search), isNotNull);
    expect(actBlock(state: st(last: 'misty'), user: {}, uid: 'ash', kind: ActKind.search), isNull);
    expect(actBlock(state: st(last: 'misty'), user: {'lastKind': 'search'}, uid: 'ash', kind: ActKind.search), isNotNull);
    expect(actBlock(state: st(last: 'misty'), user: {'lastKind': 'search'}, uid: 'ash', kind: ActKind.move), isNull);
    // spostarsi tra i settori della stessa zona è libero anche dopo uno spostamento
    expect(actBlock(state: st(last: 'misty'), user: {'lastKind': 'move'}, uid: 'ash', kind: ActKind.move), isNull);
    // cambiare zona due volte di fila no
    expect(actBlock(state: st(last: 'misty'), user: {'lastKind': 'zone'}, uid: 'ash', kind: ActKind.zone), isNotNull);
    // Clessidra: una volta si può
    expect(actBlock(state: st(last: 'ash'), user: {'lastKind': 'search', 'freeAction': true}, uid: 'ash', kind: ActKind.search),
        isNull);
    // le reazioni obbligate (eludere, fuggire) si fanno sempre
    expect(actBlock(state: st(last: 'ash'), user: {}, uid: 'ash', kind: ActKind.forced), isNull);
  });

  test('cambi di zona: 2 al giorno, con una fase in mezzo', () {
    // cambiato zona la sera (fase 3): la notte (4) e la mattina dopo (5) no, il pomeriggio (6) sì
    final u = {'zoneMoves': [3]};
    expect(actBlock(state: st(round: 4, last: 'x'), user: u, uid: 'ash', kind: ActKind.zone), isNotNull);
    expect(actBlock(state: st(round: 5, last: 'x'), user: u, uid: 'ash', kind: ActKind.zone), isNotNull);
    expect(actBlock(state: st(round: 6, last: 'x'), user: u, uid: 'ash', kind: ActKind.zone), isNull);
    // già 2 oggi (mattina e sera del giorno 1): stanotte no
    expect(actBlock(state: st(round: 4, last: 'x'), user: {'zoneMoves': [1, 3]}, uid: 'ash', kind: ActKind.zone),
        contains('2 volte oggi'));
  });

  test('Trappola: fermo finché il gruppo non fa altre azioni', () {
    final u = {'waitUntilAction': 7};
    expect(actBlock(state: st(actions: 5, last: 'x'), user: u, uid: 'ash', kind: ActKind.move), contains('2 azioni'));
    expect(actBlock(state: st(actions: 7, last: 'x'), user: u, uid: 'ash', kind: ActKind.move), isNull);
  });

  test('azioni a testa: la fase passa quando tutti hanno usato le loro', () {
    final st = {'started': true, 'round': 1, 'actionsPerPlayer': 2, 'order': ['ash', 'misty'], 'used': {'ash': 2, 'misty': 1}};
    expect(actionsLeft(st, 'ash'), 0);
    expect(actionsLeft(st, 'misty'), 1);
    expect(waitingFor(st), ['misty']);
    expect(actBlock(state: st, user: {}, uid: 'ash', kind: ActKind.search), contains('aspetta gli altri'));
    // se gli altri hanno finito, "mai due volte di fila" non blocca
    final solo = {...st, 'used': {'ash': 2, 'misty': 0}, 'lastUid': 'misty'};
    expect(actBlock(state: solo, user: {}, uid: 'misty', kind: ActKind.search), isNull);
    final done = settle({...st, 'used': {'ash': 2, 'misty': 2}});
    expect(done.advanced, 1);
    expect(done.patch['round'], 2);
    expect(done.patch['used'], isEmpty);
  });

  final base = {'started': true, 'round': 1, 'actionsPerPlayer': 2, 'order': ['ash', 'misty']};

  test('azioni perse: prima questa fase, poi la prossima, al massimo 2 per fase', () {
    // Trappola con 1 azione rimasta: 1 persa ora, 1 nella fase dopo
    var l = loseIn({...base, 'used': {'ash': 1}}, 'ash', 2);
    expect(l.lost, {'ash': 1});
    expect(l.lostNext, {'ash': 1});
    // già 2 perse in questa fase: le altre si scartano (non passano alla fase dopo)
    l = loseIn({...base, 'actionsPerPlayer': 4, 'lost': {'ash': 2}}, 'ash', 3);
    expect(l.lost, {'ash': 2});
    expect(l.lostNext, isEmpty);
    // con 4 azioni a testa, una sconfitta ne fa perdere al massimo 2
    l = loseIn({...base, 'actionsPerPlayer': 4}, 'ash', 4);
    expect(l.lost, {'ash': 2});
    // al cambio di fase le perse della prossima diventano quelle della fase
    final r = settle({...base, 'used': {'ash': 2, 'misty': 2}, 'lostNext': {'ash': 2}});
    expect(r.patch['lost'], {'ash': 2});
    expect(r.patch['lostNext'], isEmpty);
  });

  test('chi è fermo deve premere "Ho concluso"', () {
    final st = {...base, 'used': {'misty': 2}, 'lost': {'ash': 2}};
    expect(actionsLeft(st, 'ash'), 0);
    expect(waitingFor(st), ['ash']);
    expect(settle(st).advanced, 0);
    expect(settle({...st, 'done': {'ash': true}}).advanced, 1);
    expect(actBlock(state: {...st, 'done': {'misty': true}}, user: {}, uid: 'misty', kind: ActKind.search), contains('concluso'));
  });

  test('lotta: la fase passa senza chi lotta, poi gli altri fanno 1 azione', () {
    final st = {...base, 'used': {'misty': 2}, 'fighting': {'ash': 'b1'}};
    final r = settle(st);
    expect(r.advanced, 1);
    expect(r.patch['fightCarry'], ['ash']);
    final next = {...st, ...r.patch};
    expect(actBlock(state: next, user: {}, uid: 'misty', kind: ActKind.search), isNull);
    final after = {...next, 'used': {'misty': 1}, 'lastUid': 'x'};
    expect(actBlock(state: after, user: {}, uid: 'misty', kind: ActKind.search), contains('ash è in lotta'));
    // anche se misty finisce, la fase non passa finché ash lotta
    expect(settle({...after, 'used': {'misty': 2}}).advanced, 0);
    // lotta finita: regole normali
    final free = {...after, 'fighting': {}};
    expect(actBlock(state: free, user: {}, uid: 'misty', kind: ActKind.search), isNull);
    // se lottano tutti si aspetta
    expect(settle({...base, 'fighting': {'ash': 'b', 'misty': 'b'}}).advanced, 0);
  });

  test('sconfitta: fermo fino alla fase indicata', () {
    expect(actBlock(state: {...base, 'lastUid': 'x'}, user: {'koUntil': 1}, uid: 'ash', kind: ActKind.move), contains('sconfitto'));
    expect(actBlock(state: {...base, 'round': 2, 'lastUid': 'x'}, user: {'koUntil': 1}, uid: 'ash', kind: ActKind.move), isNull);
  });

  test('priorità: fino alla prossima azione di chi è stato notato', () {
    final u = {'priority': {'target': 'misty', 'round': 1, 'targetUsed': 0}};
    expect(priorityActive({...base, 'used': {}}, u), isTrue);
    expect(priorityActive({...base, 'used': {'misty': 1}}, u), isFalse);
    expect(priorityActive({...base, 'round': 2}, u), isFalse);
    expect(priorityActive(base, {'priority': {...u['priority']!, 'pending': true}}), isFalse);
  });
}
