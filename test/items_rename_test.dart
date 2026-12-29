import 'package:companion2/abilities.dart';
import 'package:companion2/families.dart';
import 'package:companion2/items.dart';
import 'package:companion2/services/item_service.dart';
import 'package:companion2/table/events.dart';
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
      // questi tre restano definiti solo per il gioco di carta
      if (!const {'sensore', 'revitalizzante', 'guanto'}.contains(k)) expect(itemIdOf(k), isNull, reason: k);
    }
    expect(inv['pozione'], 1);
    expect(ItemService.bagCount(inv), 1); // non occupano più posto
    for (final k in ItemService.dropKeys()) {
      expect(kRemovedItems, isNot(contains(k)));
    }
  });

  test('Cristallo cercatore tolto: chi lo ha in borsa non ha errori e non lo trova più', () {
    final inv = ItemService.readInventory({
      'inventory': {'sensore': 2, 'pozione': 1},
    });
    expect(inv['sensore'], 0); // a 0 così la scrittura (merge) lo azzera
    expect(ItemService.bagCount(inv), 1);
    final d = itemDef(ItemId.sensore);
    expect(d.buyable || d.random || d.tradable, isFalse);
    expect(kBasicStock, isNot(contains(ItemId.sensore)));
    expect(kStartingInventory.keys, isNot(contains(ItemId.sensore)));
    expect(ItemService.dropKeys(), isNot(contains('sensore')));
    expect(ItemService.tradeInOptions({'sensore': 1}), isEmpty);
  });

  test('pulizia del 29 dicembre: in gioco restano solo gli strumenti scelti', () {
    const buyable = {
      ItemId.pozione, ItemId.superPozione, ItemId.elisir, ItemId.antidoto, ItemId.caramella, // lotta
      ItemId.repellente, ItemId.trappola, ItemId.radar, ItemId.lente, ItemId.passoFelpato, ItemId.clessidra, //
      ItemId.biglietto, // mappa
      ItemId.pokeball, // cattura
    };
    const rare = {ItemId.mt, ItemId.anima, ItemId.quadrifoglio}; // non si comprano
    expect({for (final i in kItems) if (i.buyable) i.id}, buyable);
    final gone = {ItemId.fune, for (final k in kRemovedItems) itemIdOf(k)};
    expect({for (final i in kItems) if (!i.buyable && !gone.contains(i.id)) i.id}, rare);
    // Borsa ed emporio: ogni strumento in un solo gruppo, i rari a parte
    final grouped = [for (final g in kItemGroups.values) ...g];
    expect(grouped.length, grouped.toSet().length);
    expect(grouped.toSet(), {...buyable, ...rare});
    expect(kItemGroups[ItemCategory.rari]!.toSet(), rare);
    expect([for (final (c, _) in groupItems(kItems)) c.label], ['Lotta', 'Mappa', 'Cattura', 'Rari']);
    expect([for (final (c, _) in groupItems([for (final id in kBasicStock) itemDef(id)])) c.label], ['Lotta', 'Mappa', 'Cattura']);
    expect({...buyable, ...rare}.containsAll(kStartingInventory.keys), isTrue);
    for (final e in kZoneEventDefs) {
      for (final k in e.claimPool ?? const <String>[]) {
        expect(buyable, contains(itemIdOf(k)), reason: e.id);
      }
    }
    for (final id in [ItemId.revitalizzante, ItemId.guanto]) {
      final d = itemDef(id);
      expect(d.random || d.tradable, isFalse);
      expect(ItemService.dropKeys(), isNot(contains(id.name)));
    }
    final old = ItemService.readInventory({
      'inventory': {'chiave': 1, 'meteo': 2, 'guanto': 1, 'amuleto': 1, 'calmanella': 1, 'allarme': 1, 'revitalizzante': 1, 'lente': 1},
    });
    expect(ItemService.bagCount(old), 1);
  });

  test('Cacciatore di tesori: si contano solo gli strumenti entrati in borsa', () {
    expect(ItemService.foundFields(0), isEmpty);
    expect(ItemService.foundFields(2).keys, ['itemsFound']);
  });
}
