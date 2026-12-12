import 'package:companion2/table/type_chart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tipo della mossa: +1 se è il tuo tipo, −1 se sei debole a quel tipo, −1 per gli altri tipi, −2 se sei debole', () {
    final weak = kTypeWeak['Fuoco']!; // Acqua, Terra, Roccia
    expect(moveTypeModifier('Fuoco', weak, 'Fuoco'), kSameTypeMoveBonus);
    expect(moveTypeModifier('Fuoco', weak, 'acqua'), -kWeakTypeMoveMalus);
    expect(moveTypeModifier('Fuoco', weak, 'Erba'), -kOtherTypeMoveMalus);
    expect(moveTypeModifier('Fuoco', weak, ''), 0);
  });
}
