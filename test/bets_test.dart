import 'package:companion2/table/bets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // l'esempio del documento: Sara 3 su Teo (B), Luca 1 su Marco (A), Giulia 2 su Teo (B)
  const stakes = {'Sara': Stake('B', 3), 'Luca': Stake('A', 1), 'Giulia': Stake('B', 2)};

  test('vince Teo: divisione proporzionale per difetto, il resto al vincitore', () {
    final o = settleBets(stakes, winner: 'B', winnerIsPlayer: true);
    expect(o.pay, {'Sara': 3, 'Giulia': 2});
    expect(o.toFighter, 1);
  });

  test('vince Marco: Luca prende tutto', () {
    final o = settleBets(stakes, winner: 'A', winnerIsPlayer: true);
    expect(o.pay, {'Luca': 6});
    expect(o.toFighter, 0);
  });

  test('favorito: il guadagno si dimezza', () {
    // Luca 1 su A, Sara 3 su B; piatto 4. Vince A favorito: quota 4, guadagno 3 → 1
    final o = settleBets({'Luca': const Stake('A', 1), 'Sara': const Stake('B', 3)},
        winner: 'A', winnerIsPlayer: true, favorite: 'A');
    expect(o.pay, {'Luca': 2});
    expect(o.toFighter, 2);
  });

  test('nessun vincitore: tutti rimborsati', () {
    final o = settleBets(stakes, winner: null, winnerIsPlayer: false);
    expect(o.pay, {'Sara': 3, 'Luca': 1, 'Giulia': 2});
  });

  test('nessuno sul vincitore giocatore: tutto a lui', () {
    final o = settleBets({'Sara': const Stake('B', 3)}, winner: 'A', winnerIsPlayer: true);
    expect(o.pay, isEmpty);
    expect(o.toFighter, 3);
  });

  test('nessuno sul capopalestra che vince: metà per eccesso, il resto a Gustaf', () {
    final o = settleBets({'Sara': const Stake('A', 3), 'Luca': const Stake('A', 2)}, winner: 'B', winnerIsPlayer: false);
    expect(o.pay, {'Sara': 2, 'Luca': 1});
    expect(o.toBank, 2);
  });

  test('il totale non supera mai il piatto', () {
    for (final w in ['A', 'B']) {
      for (final fav in [null, 'A', 'B']) {
        for (final player in [true, false]) {
          final o = settleBets(stakes, winner: w, winnerIsPlayer: player, favorite: fav);
          expect(o.pay.values.fold<int>(0, (a, b) => a + b) + o.toFighter + o.toBank, 6);
        }
      }
    }
  });

  test('favorito: chi ha una mossa superefficace e l’altro no', () {
    expect(favoriteSide(movesA: ['Acqua'], movesB: ['Normale'], weakA: ['Lotta'], weakB: ['acqua']), 'A');
    expect(favoriteSide(movesA: ['Acqua'], movesB: ['Erba'], weakA: ['Erba'], weakB: ['Acqua']), isNull);
    expect(favoriteSide(movesA: ['Normale'], movesB: ['Fuoco'], weakA: ['Fuoco'], weakB: ['N/A']), 'B');
  });
}
