import 'dart:math';

import 'package:companion2/table/hexmap.dart';
import 'package:companion2/table/rivals.dart';
import 'package:companion2/table/titles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // tre esagoni in fila: hub#1 - giungla#1 - canyon#1
  final map = HexMap([
    const HexCell(Hex(0, 0), 'hub', 1),
    const HexCell(Hex(1, 0), 'giungla', 1),
    const HexCell(Hex(2, 0), 'canyon', 1),
  ]);

  test('il rivale va solo in esagoni vicini, in gioco e non bloccati', () {
    final seen = <String>{};
    for (var i = 0; i < 300; i++) {
      final c = rivalStep(map, 'giungla', 1, inPlay: {'hub', 'giungla', 'canyon'}, blocked: {'canyon#1'}, rnd: Random(i));
      if (c != null) seen.add('${c.zone}#${c.sector}');
    }
    expect(seen, {'hub#1'});
    // canyon fuori gioco e hub bloccato: resta fermo
    for (var i = 0; i < 50; i++) {
      expect(rivalStep(map, 'giungla', 1, inPlay: {'hub', 'giungla'}, blocked: {'hub#1'}, rnd: Random(i)), isNull);
    }
  });

  test('a volte resta fermo, più spesso si sposta', () {
    var moved = 0;
    for (var i = 0; i < 1000; i++) {
      if (rivalStep(map, 'giungla', 1, inPlay: {'hub', 'giungla', 'canyon'}, rnd: Random(i)) != null) moved++;
    }
    expect(moved, inInclusiveRange(600, 740)); // circa kRivalMoveChance
  });

  test('i rivali partono fuori da Corteluce e in posti diversi', () {
    final a = rivalStart(map, inPlay: {'hub', 'giungla', 'canyon'}, hub: 'hub', rnd: Random(1))!;
    expect(a.zone, isNot('hub'));
    final b = rivalStart(map, inPlay: {'hub', 'giungla', 'canyon'}, hub: 'hub', taken: {'${a.zone}#${a.sector}'}, rnd: Random(1))!;
    expect('${b.zone}#${b.sector}', isNot('${a.zone}#${a.sector}'));
  });

  test('in solitario niente Scommettitore e Fantasma, il Cacciatore di tesori può uscire', () {
    final seen = <String>{};
    for (var i = 0; i < 200; i++) {
      final t = assignTitles(['me'], rnd: Random(i), exclude: kSoloExcludedTitles)['me']!;
      expect(t.toSet().intersection(kSoloExcludedTitles), isEmpty);
      seen.addAll(t);
      expect(t.length, 2);
    }
    expect(seen, contains(TitleKey.tesori));
  });

  test('missione in solitario: con 3 rivali un bersaglio, tra i rivali', () {
    final h = assignSoloHunt(['Lia', 'Teo', 'Nora'], rnd: Random(3));
    expect(h.length, 1);
    expect(['Lia', 'Teo', 'Nora'], contains(h.single));
  });

  test('Duellante in solitario: rivali battuti, al massimo quanti sono', () {
    const ctx = TitleContext(zonesInPlay: ['hub'], gymsInPlay: 1, players: 4, solo: true);
    final p = titleProgress(TitleKey.duellante, {'pvpBeaten': ['Lia', 'Teo']}, ctx: ctx);
    expect(p.label, '2/3 rivali battuti');
    expect(p.done, isFalse);
    expect(p.howTo, kSoloDuelHowTo);
  });
}
