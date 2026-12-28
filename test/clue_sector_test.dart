import 'package:companion2/mode.dart';
import 'package:companion2/services/clue_service.dart';
import 'package:companion2/table/zones.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('niente Gilda e niente settori ripetuti, come nella versione offline', () {
    if (!kTableMode) return; // la regola vale solo al tavolo
    final gilda = TableLayout.guildSector();
    expect(clueSectorBlock('hub', gilda, const []), isNotNull);
    expect(clueSectorBlock('neve', 2, [
      {'zone': 'neve', 'sector': 2},
    ]), isNotNull);
    expect(clueSectorBlock('neve', 3, [
      {'zone': 'neve', 'sector': 2},
      null,
    ]), isNull);
    expect(clueSectorBlock('giungla', 2, [
      {'zone': 'neve', 'sector': 2},
    ]), isNull);
  });
}
