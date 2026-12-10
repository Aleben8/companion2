import 'package:flutter_test/flutter_test.dart';
import 'package:companion2/table/sectors.dart';

void main() {
  test('forza della traccia di una lotta dalla categoria più forte', () {
    expect(fightTraceStrength(0), 1); // Nullo
    expect(fightTraceStrength(1), 1); // Debole
    expect(fightTraceStrength(2), 2); // Medio
    expect(fightTraceStrength(3), 3); // Forte
    expect(fightTraceStrength(4), 3); // Forte e Imbloccabile
  });

  test('durata: forza × 2 giri, almeno minRounds', () {
    expect(traceRounds({'strength': 1}), 2);
    expect(traceRounds({'strength': 3}), 6);
    expect(traceRounds({}), 2);
    expect(traceRounds({'strength': 1, 'minRounds': kFightTraceMinRounds}), 4);
    expect(traceRounds({'strength': 3, 'minRounds': kFightTraceMinRounds}), 6);
  });

  test('visibilità', () {
    final fight = {'strength': 1, 'minRounds': kFightTraceMinRounds, 'round': 5};
    expect(traceVisible(fight, 9), isTrue);
    expect(traceVisible(fight, 10), isFalse);
    expect(traceVisible({'strength': 1, 'round': 5}, 7), isTrue);
    expect(traceVisible({'strength': 1, 'round': 5}, 8), isFalse);
  });
}
