import 'dart:math';

import 'package:companion2/table/titles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('assegnazione: gruppi diversi, al massimo un difficile, nessun doppione fino a 5, max 2 da 6 in su', () {
    for (var n = 2; n <= 9; n++) {
      for (var seed = 0; seed < 50; seed++) {
        final uids = [for (var i = 0; i < n; i++) 'p$i'];
        final a = assignTitles(uids, rnd: Random(seed));
        final count = <String, int>{};
        for (final t in a.values) {
          expect(t.length, 2);
          final d0 = titleDef(t[0])!, d1 = titleDef(t[1])!;
          expect(d0.group == d1.group, isFalse);
          expect(d0.hard && d1.hard, isFalse);
          for (final k in t) {
            count[k] = (count[k] ?? 0) + 1;
          }
        }
        expect(count.values.every((c) => c <= (n <= 5 ? 1 : 2)), isTrue, reason: 'n=$n seed=$seed $count');
      }
    }
  });

  const ctx = TitleContext(zonesInPlay: ['hub', 'neve', 'isola', 'canyon'], gymsInPlay: 4, players: 3);

  test('Domatore: 5 famiglie e almeno una rara', () {
    expect(
        titleProgress(TitleKey.domatore, {'catchFamilies': ['fiamma', 'marea', 'gelo', 'natura', 'terra']}, ctx: ctx).done,
        isFalse);
    expect(
        titleProgress(TitleKey.domatore, {'catchFamilies': ['fiamma', 'marea', 'gelo', 'natura', 'spirito']}, ctx: ctx)
            .done,
        isTrue);
  });

  test('Duellante: con 3 giocatori bastano i 2 avversari', () {
    expect(titleProgress(TitleKey.duellante, {'pvpBeaten': ['a', 'b']}, ctx: ctx).done, isTrue);
  });

  test('Esploratore: tutte le regioni e i locali in 4', () {
    final u = {'zonesVisited': ['hub', 'neve', 'isola', 'canyon'], 'localsZones': ['hub', 'neve', 'isola']};
    expect(titleProgress(TitleKey.esploratore, u, ctx: ctx).done, isFalse);
    expect(titleProgress(TitleKey.esploratore, {...u, 'localsZones': ['hub', 'neve', 'isola', 'canyon']}, ctx: ctx).done,
        isTrue);
  });

  test('Magnate, Sapiente, Tesori', () {
    expect(titleProgress(TitleKey.magnate, {'coins': 40}, ctx: ctx).done, isTrue);
    expect(titleProgress(TitleKey.sapiente, {'gameLevel': 4}, ctx: ctx).done, isFalse);
    expect(titleProgress(TitleKey.tesori, {'itemsFound': kTitleItems - 1}, ctx: ctx).done, isFalse);
    final t = titleProgress(TitleKey.tesori, {'itemsFound': kTitleItems}, ctx: ctx);
    expect(t.done, isTrue);
    expect(t.label, '4/4 strumenti');
    // partita iniziata prima: il contatore non c'è ancora
    expect(titleProgress(TitleKey.tesori, {}, ctx: ctx).label, '0/4 strumenti');
  });

  test('Trova e sconfiggi: quanti bersagli in base ai giocatori', () {
    expect([for (final n in [2, 3, 4, 5, 6, 7, 8]) huntTargetsCount(n)], [1, 1, 1, 1, 2, 2, 3]);
  });

  test('Trova e sconfiggi: bersagli diversi da sé, ognuno cercato lo stesso numero di volte', () {
    final uids = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'];
    final h = assignHunts(uids, rnd: Random(3));
    final hunted = <String, int>{};
    for (final e in h.entries) {
      expect(e.value.length, 3);
      expect(e.value.contains(e.key), isFalse);
      expect(e.value.toSet().length, 3);
      for (final t in e.value) {
        hunted[t] = (hunted[t] ?? 0) + 1;
      }
    }
    expect(hunted.values.toSet(), {3});
  });

  test('Trova e sconfiggi: completata quando hai battuto tutti i bersagli', () {
    const ctx = TitleContext(zonesInPlay: ['hub'], gymsInPlay: 0, players: 6);
    final p1 = titleProgress(TitleKey.caccia, {'pvpBeaten': ['luca']}, ctx: ctx, huntTargets: ['luca', 'sara']);
    expect(p1.done, isFalse);
    expect(p1.label, '1/2 battuti');
    final p2 = titleProgress(TitleKey.caccia, {'pvpBeaten': ['sara', 'luca', 'x']}, ctx: ctx,
        huntTargets: ['luca', 'sara']);
    expect(p2.done, isTrue);
  });
}
