import 'package:companion2/services/clue_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Babbo Natale segreto: chi crea sceglie il destinatario, uno a testa', () {
    // nessuno ha ancora scelto
    final none = <String, String?>{'ash': null, 'misty': null, 'brock': null};
    expect(ClueService.canChoose(none, 'ash', 'ash'), isFalse);
    expect(ClueService.canChoose(none, 'ash', 'misty'), isTrue);
    // misty è già stata scelta da brock
    final taken = <String, String?>{'ash': null, 'misty': null, 'brock': 'misty'};
    expect(ClueService.canChoose(taken, 'ash', 'misty'), isFalse);
    // ash -> brock lascerebbe misty a poter scegliere solo se stessa: vietato; ash -> misty va bene
    final tight = <String, String?>{'ash': null, 'misty': null, 'brock': 'ash'};
    expect(ClueService.canChoose(tight, 'ash', 'brock'), isFalse);
    expect(ClueService.canChoose(tight, 'ash', 'misty'), isTrue);
    // chi modifica la sua scelta può riprendere il suo vecchio destinatario
    expect(ClueService.canChoose({'ash': 'misty', 'misty': 'brock', 'brock': 'ash'}, 'ash', 'misty'), isTrue);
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
