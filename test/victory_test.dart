import 'package:companion2/table/victory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('soglia proposta: zone in gioco − 2, al massimo 4', () {
    expect(suggestedWinThreshold(5), 3); // 3 giocatori
    expect(suggestedWinThreshold(6), 4); // 4 giocatori
    expect(suggestedWinThreshold(8), 4);
    expect(suggestedWinThreshold(2), 1);
  });

  test('avanzamento nelle vie', () {
    // `tesoro` (gli indizi) sta ancora nelle partite iniziate prima: si ignora
    final st = {'winWays': ['palestre', 'monete', 'lotta', 'tesoro'], 'winBadges': 3, 'biomes': ['hub', 'a', 'b', 'c', 'd']};
    final u = {'gameBadges': ['g1', 'g2', 'g3'], 'coins': 25, 'pvpBeaten': ['ash', 'ash', 'misty']};
    final p = progressOf(st, u, players: 3);
    expect([for (final w in p) w.way.id], ['palestre', 'monete', 'lotta']);
    expect(p[0].done, isTrue); // 3/3 medaglie: Campione sbloccato
    expect(p[1].label, 'Titolo 50%'); // 25 su 40, per difetto al 25%
    expect(p[2].label, 'Vittorie 2/2'); // in 3: entrambi gli altri; lo stesso giocatore conta una volta
    expect(bestWay(p)!.way.id, 'palestre');
    // di base tutte le vie, soglia proposta dalle zone
    expect(activeWays({}).length, 4);
    expect(activeWays({'winWays': ['tesoro']}).length, 4); // solo il Tesoro in gioco: valgono tutte le altre
    expect(winCatches({'biomes': ['hub', 'a', 'b', 'c', 'd', 'e']}), 4);
  });
}
