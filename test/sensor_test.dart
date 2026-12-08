import 'package:companion2/mode.dart';
import 'package:companion2/services/item_service.dart';
import 'package:companion2/table/zones.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Sensore: usi per partita = zone in gioco − 3, almeno 1', () {
    AppMode.current = 'table';
    TableLayout.biomes = {'hub', 'canyon', 'giungla', 'neve', 'campi'}; // 5 zone (3 giocatori)
    expect(ItemService.sensorMaxUses(), 2);
    TableLayout.biomes = {'hub', 'canyon', 'giungla', 'neve', 'campi', 'isola'}; // 6 zone
    expect(ItemService.sensorMaxUses(), 3);
    expect(ItemService.sensorUsesLeft({'sensorUses': 1}), 2);
    expect(ItemService.sensorUsesLeft({'sensorUses': 5}), 0);
    TableLayout.biomes = {'hub', 'canyon'};
    expect(ItemService.sensorMaxUses(), 1);
    TableLayout.biomes = null; // tutte le 8 zone
    expect(ItemService.sensorMaxUses(), 5);
  });
}
