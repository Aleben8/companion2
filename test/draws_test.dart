import 'dart:math';

import 'package:companion2/abilities.dart';
import 'package:companion2/families.dart';
import 'package:companion2/gyms.dart';
import 'package:companion2/items.dart';
import 'package:companion2/table/draws.dart';
import 'package:companion2/table/zones.dart';
import 'package:companion2/widgets/draw_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Cerca: soglia come sulla scheda da stampare', () {
    expect(paperSearchTarget(4, impervious: false), 5);
    expect(paperSearchTarget(5, impervious: true), 8);
    final r = Random(1);
    for (var i = 0; i < 300; i++) {
      final s = drawSearch(perception: 6, impervious: false, rnd: r);
      expect(s.roll, inInclusiveRange(1, 20));
      expect(s.found, s.roll <= 6);
      if (s.found) expect(kPaperFindable, contains(s.item));
    }
  });

  test('gli strumenti si estraggono tutti, i comuni più spesso dei rari', () {
    final r = Random(2);
    final seen = <ItemId, int>{};
    for (var i = 0; i < 6000; i++) {
      final id = drawPaperItem(r);
      seen[id] = (seen[id] ?? 0) + 1;
    }
    expect(seen.keys.toSet(), kPaperFindable.toSet());
    expect(seen[ItemId.pozione]!, greaterThan(seen[ItemId.clessidra]!)); // comune contro raro
  });

  test('selvatico: in ogni regione un Pokémon del tipo estratto', () {
    final r = Random(3);
    for (final z in kZones) {
      for (var i = 0; i < 40; i++) {
        final w = drawWild(z.id, rnd: r);
        expect(familyDef(w.family)!.types, contains(w.type));
        expect(kTypeProfiles[w.type]?.pokemon ?? kTypeProfiles['Normale']!.pokemon, contains(w.pokemon));
      }
    }
  });

  test('nuova abilità: solo carte del gioco di carta, senza quelle che ha già', () {
    final pool = paperAbilityPool([Fam.fiamma]);
    expect(pool.map((a) => a.key), [Ab.ardore, Ab.fiammata, Ab.sangueCaldo]);
    final left = paperAbilityPool([Fam.fiamma, Fam.notte], owned: {Ab.ardore});
    expect(left.map((a) => a.key), isNot(contains(Ab.ardore)));
    expect(left.length, 5);
    final cards = drawAbilities(left, rnd: Random(4));
    expect(cards.length, kAbilityChoices);
    expect(cards.toSet().length, cards.length);
    expect(drawAbilities(paperAbilityPool([Fam.fiamma], owned: {Ab.ardore, Ab.fiammata})).length, 1);
  });

  testWidgets('la schermata: le tre estrazioni su un telefono piccolo', (t) async {
    t.view.physicalSize = const Size(340, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: DrawSheet(rnd: Random(5)))));
    // Cerca
    await t.tap(find.text('Un giocatore cerca'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tira il d20'));
    await t.pumpAndSettle();
    expect(find.textContaining('serviva'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.byTooltip('Indietro'));
    await t.pumpAndSettle();
    // Selvatico
    await t.scrollUntilVisible(find.text('Un giocatore incontra un selvatico').hitTestable(), 200);
    await t.pumpAndSettle();
    await t.tap(find.text('Un giocatore incontra un selvatico'));
    await t.pumpAndSettle();
    await t.tap(find.text('Nevalta'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Estrai il selvatico'), 200);
    await t.tap(find.text('Estrai il selvatico'));
    await t.pumpAndSettle();
    expect(find.textContaining('famiglia'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.byTooltip('Indietro'));
    await t.pumpAndSettle();
    // Nuova abilità
    await t.scrollUntilVisible(find.text('Nuova abilità').hitTestable(), 200);
    await t.pumpAndSettle();
    await t.tap(find.text('Nuova abilità'));
    await t.pumpAndSettle();
    await t.tap(find.text('Fiamma'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Pesca le carte'), 200);
    await t.tap(find.text('Pesca le carte'));
    await t.pumpAndSettle();
    expect(find.text('Il giocatore ne sceglie una:'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
