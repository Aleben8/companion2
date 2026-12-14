import 'package:companion2/abilities.dart';
import 'package:companion2/families.dart';
import 'package:companion2/items.dart';
import 'package:companion2/services/item_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Strumenti dopo il secondo pilot (pilot-2.md 4).
void main() {
  test('le Funi delle borse vecchie diventano Cristalli di fumo', () {
    final inv = ItemService.readInventory({
      'inventory': {'repellente': 1, 'fune': 2, 'pozione': 1},
    });
    expect(inv['repellente'], 3);
    expect(inv.containsKey('fune'), isFalse);
    expect(itemDef(ItemId.repellente).name, 'Cristallo di fumo');
    expect(itemDef(ItemId.fune).buyable || itemDef(ItemId.fune).random || itemDef(ItemId.fune).tradable, isFalse);
    expect(kStartingInventory[ItemId.repellente], 2);
  });

  test('nuovi nomi e riga "quando usarlo"', () {
    expect(itemDef(ItemId.pokeball).name, 'Prisma');
    expect(itemDef(ItemId.mt).name, 'Pergamena');
    expect(itemDef(ItemId.caramella).when, 'Prima di una lotta');
    for (final i in kItems) {
      expect(i.when, isNotEmpty);
    }
    // ogni cristallo ha un colore diverso
    final crystals = [for (final i in kItems) if (i.name.startsWith('Cristallo') && i.id != ItemId.fune) i.colors.first];
    expect(crystals.toSet().length, crystals.length);
  });

  test('Forgia esce: Acciaio ha Rinforzo, chi aveva Forgia ha Rinforzo', () {
    expect(familyDef(Fam.acciaio)!.abilities, [Ab.sonda, Ab.rinforzo, Ab.lega]);
    expect(unlockedAbilities({'abilities': [Ab.forgia]}), [Ab.rinforzo]);
  });

  test('strumenti lasciati: la chiave salvata torna allo strumento; Percezione 5 = 10%', () {
    expect(itemIdOf('lente'), ItemId.lente);
    expect(itemIdOf('non-esiste'), isNull);
    expect(5 * kPassiveFindPerPoint, closeTo(0.10, 1e-9));
    expect(kDroppedFindChance, 0.5);
  });
}
