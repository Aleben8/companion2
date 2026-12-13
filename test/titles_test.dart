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
        titleProgress(TitleKey.domatore, {'catchFamilies': ['fiamma', 'marea', 'gelo', 'natura', 'terra']}, cluesInHand: 0, ctx: ctx).done,
        isFalse);
    expect(
        titleProgress(TitleKey.domatore, {'catchFamilies': ['fiamma', 'marea', 'gelo', 'natura', 'spirito']}, cluesInHand: 0, ctx: ctx)
            .done,
        isTrue);
  });

  test('Duellante: con 3 giocatori bastano i 2 avversari', () {
    expect(titleProgress(TitleKey.duellante, {'pvpBeaten': ['a', 'b']}, cluesInHand: 0, ctx: ctx).done, isTrue);
  });

  test('Esploratore: tutte le regioni e i locali in 4', () {
    final u = {'zonesVisited': ['hub', 'neve', 'isola', 'canyon'], 'localsZones': ['hub', 'neve', 'isola']};
    expect(titleProgress(TitleKey.esploratore, u, cluesInHand: 0, ctx: ctx).done, isFalse);
    expect(titleProgress(TitleKey.esploratore, {...u, 'localsZones': ['hub', 'neve', 'isola', 'canyon']}, cluesInHand: 0, ctx: ctx).done,
        isTrue);
  });

  test('Magnate, Sapiente, Tesori', () {
    expect(titleProgress(TitleKey.magnate, {'coins': 40}, cluesInHand: 0, ctx: ctx).done, isTrue);
    expect(titleProgress(TitleKey.sapiente, {'gameLevel': 4}, cluesInHand: 0, ctx: ctx).done, isFalse);
    expect(titleProgress(TitleKey.tesori, {}, cluesInHand: 3, ctx: ctx).done, isTrue);
  });
}
