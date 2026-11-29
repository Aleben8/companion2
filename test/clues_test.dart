import 'dart:math';

import 'package:companion2/services/clue_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Babbo Natale segreto: ognuno dà a uno e riceve da uno, mai se stesso', () {
    for (var seed = 0; seed < 50; seed++) {
      final players = ['ash', 'misty', 'brock', 'may', 'max'];
      final s = ClueService.drawSecretSanta(players, rnd: Random(seed));
      expect(s.keys.toSet(), players.toSet());
      expect(s.values.toSet(), players.toSet());
      for (final e in s.entries) {
        expect(e.key, isNot(e.value));
      }
    }
  });

  test('progressi: indizi propri in mano', () {
    final clues = [
      {'targetUid': 'ash', 'holder': 'ash'},
      {'targetUid': 'ash', 'holder': 'misty'},
      {'targetUid': 'ash', 'foundBy': 'ash'}, // vecchie partite: chi l'ha trovato lo tiene
      {'targetUid': 'misty', 'holder': 'ash'},
    ];
    expect(ClueService.progress(clues, 'ash'), 2);
    expect(ClueService.progress(clues, 'misty'), 0);
  });
}
