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
    expect(inv['fune'], 0); // resta a 0 così la scrittura (merge) azzera la Fune salvata
    expect(itemDef(ItemId.repellente).name, 'Cristallo di fumo');
  });

  test('lasciando uno strumento il Cristallo di fumo non cresce (bug della borsa)', () {
    // borsa salvata con le Funi vecchie; si lascia 1 Pozione e la borsa viene riscritta con "merge"
    var stored = <String, dynamic>{'repellente': 1, 'fune': 2, 'pozione': 2};
    for (var i = 0; i < 2; i++) {
      final inv = ItemService.readInventory({'inventory': stored});
      inv['pozione'] = inv['pozione']! - 1;
      stored = {...stored, ...inv}; // come Firestore con SetOptions(merge: true)
    }
    final after = ItemService.readInventory({'inventory': stored});
    expect(after['pozione'], 0);
    expect(after['repellente'], 3); // 1 + le 2 Funi, una volta sola
    expect(ItemService.bagCount(after), 3);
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

  test('protezioni di bioma tolte: spariscono dalle borse vecchie e dai premi', () {
    final inv = ItemService.readInventory({
      'inventory': {'zattera': 2, 'tutaNeve': 1, 'bussola': 1, 'pozione': 1},
    });
    for (final k in kRemovedItems) {
      expect(inv[k] ?? 0, 0, reason: k);
      expect(itemIdOf(k), isNull, reason: k);
    }
    expect(inv['pozione'], 1);
    expect(ItemService.bagCount(inv), 1); // non occupano più posto
    for (final k in ItemService.dropKeys()) {
      expect(kRemovedItems, isNot(contains(k)));
    }
  });
}
