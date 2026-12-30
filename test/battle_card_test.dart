import 'package:companion2/widgets/battle_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const base = {'pokemon_name': 'Un nome di Pokémon davvero lungo', 'current_hp': 11, 'max_hp': 26, 'current_energies': 6, 'max_energies': 15};
  for (final (w, h) in [(360.0, 163.0), (300.0, 135.0), (220.0, 96.0), (360.0, 96.0)]) {
    testWidgets('scheda della lotta senza overflow, $w×$h', (t) async {
      for (final stato in [
        null,
        {'type': 'debuff', 'stat': 'DefSpec', 'remaining_turns': 1},
        {'type': 'slow', 'remaining_turns': 3, 'fresh': true},
        {'type': 'dot', 'damage_per_turn': 10, 'remaining_turns': 4},
      ]) {
        await t.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: w,
                height: h,
                child: BattleCard(
                    player: {...base, 'stato': stato}, glow: true, buffs: const ['Uno: a', 'Due: b', 'Tre: c', 'Quattro: d']),
              ),
            ),
          ),
        ));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('11 / 26'), findsOneWidget);
        expect(find.text('6 / 15'), findsOneWidget);
        expect(find.text('Un nome di Pokémon davvero lungo'), findsOneWidget);
        expect(find.text('Debuff'), stato?['type'] == 'debuff' ? findsOneWidget : findsNothing);
        if (stato?['type'] == 'debuff') expect(find.text('Scudo magico'), findsOneWidget);
      }
    });
  }

  test('a che turno è lo status: rallentamento e debuff 3 turni, veleno 2 (3 con Sangue caldo)', () {
    ({int now, int total}) t(String type, int left, [int? total]) =>
        BattleCard.statusTurns({'type': type, 'remaining_turns': left, if (total != null) 'total_turns': total});
    expect([for (final l in [3, 2, 1]) t('debuff', l)], [(now: 1, total: 3), (now: 2, total: 3), (now: 3, total: 3)]);
    expect(t('slow', 3), (now: 1, total: 3));
    expect([t('dot', 2), t('dot', 1)], [(now: 1, total: 2), (now: 2, total: 2)]);
    expect([t('dot', 2, 3), t('dot', 1, 3)], [(now: 2, total: 3), (now: 3, total: 3)]);
  });

  test('valori mancanti o fuori scala non rompono la scheda; colore dei PS', () {
    expect(BattleCard.hpColor(1), BattleCard.lime);
    expect(BattleCard.hpColor(0.5) == BattleCard.lime, isFalse);
    expect(BattleCard.hpColor(0.25) == BattleCard.hpColor(0.5), isFalse);
    expect(BattleCard.statusLabel({'type': 'dot', 'damage_per_turn': 3}), ('Veleno', '−3 PS a turno'));
  });
}
