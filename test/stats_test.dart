import 'package:companion2/abilities.dart';
import 'package:companion2/progress.dart';
import 'package:companion2/widgets/stats_editor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PS = 20 + Costituzione (con i livelli), Borsa = 8 + metà Forza', () {
    expect(maxHpOf({'Def': 10}), 30);
    expect(maxHpOf({'Def': 4, 'gameStatBonus': {'Def': 2}}), 26);
    expect(maxHpOf(null), 30);
    expect(bagBaseOf({'Atk': 8}), 12);
    expect(bagBaseOf({'Atk': 3}), 9);
    expect(strengthCheckBonus({'Atk': 7}), 3);
  });

  test('Magia accorcia la ricarica (minimo 1 giro)', () {
    final def = abilityDef(Ab.racimolare)!; // ricarica 2
    expect(cooldownFor({'AtkSpec': 5}, def), 2);
    expect(cooldownFor({'AtkSpec': 6}, def), 1);
    expect(cooldownFor({'AtkSpec': 12}, def), 1);
  });

  test('Scudo magico: 5% a punto', () {
    expect(shieldChanceOf({'DefSpec': 4}), closeTo(0.2, 1e-9));
  });

  test('editor: 34 punti, minimo 2', () {
    final s = StatsEditor.initial();
    expect(StatsEditor.total(s), 12);
    expect(StatsEditor.problem(s), contains('Ti restano 22'));
    s['Atk'] = 15;
    s['Def'] = 11;
    expect(StatsEditor.problem(s), isNull);
    s['Per'] = 1;
    expect(StatsEditor.problem(s), contains('almeno'));
  });
}
