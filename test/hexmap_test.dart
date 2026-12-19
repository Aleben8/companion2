import 'dart:math';

import 'package:companion2/table/hexmap.dart';
import 'package:companion2/table/zones.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final all = [for (final z in kZones) z.id];

  test('vicini e distanza degli esagoni', () {
    const o = Hex(0, 0);
    expect(o.neighbors.length, 6);
    expect(o.neighbors.every((n) => n.distance(o) == 1), isTrue);
    expect(const Hex(2, -1).distance(o), 2);
  });

  test('dal pixel all’esagono e ritorno', () {
    for (final h in [const Hex(0, 0), const Hex(3, -2), const Hex(-1, 4)]) {
      final c = h.center(30);
      expect(Hex.at(c, 30), h);
      expect(Hex.at(Point(c.x + 8, c.y - 8), 30), h);
    }
  });

  test('la proposta posa tutti i settori, senza sovrapposizioni', () {
    final map = generateHexMap(kDefaultSectors, all);
    final total = kDefaultSectors.values.fold<int>(0, (n, l) => n + l.length);
    expect(map.cells.length, total);
    expect(map.cells.map((c) => c.at).toSet().length, total);
    for (final z in all) {
      for (var s = 1; s <= kDefaultSectors[z]!.length; s++) {
        expect(map.cellOf(z, s), isNotNull, reason: '$z $s');
      }
    }
  });

  test('nella proposta ogni regione tocca l’Hub con il suo passaggio, e non è divisa', () {
    final map = generateHexMap(kDefaultSectors, all);
    for (final z in all.where((z) => z != kGuildZone)) {
      expect(map.zonesTouch(z, kGuildZone), isTrue, reason: z);
      final pass = kDefaultSectors[z]!.indexOf(SectorType.passaggio) + 1;
      expect(map.neighborsOf(z, pass).any((c) => c.zone == kGuildZone), isTrue, reason: '$z passaggio');
      expect(zoneSplit(map, z), isFalse, reason: z);
    }
    expect(isolatedZones(map, all), isEmpty);
    expect(map.links.contains('canyon|hub'), isTrue);
  });

  test('con meno regioni in gioco la proposta è più piccola', () {
    final map = generateHexMap(kDefaultSectors, ['hub', 'neve', 'isola']);
    expect({for (final c in map.cells) c.zone}, {'hub', 'neve', 'isola'});
    expect(isolatedZones(map, ['hub', 'neve', 'isola']), isEmpty);
  });

  test('salvataggio e lettura', () {
    final map = generateHexMap(kDefaultSectors, all);
    final back = HexMap.parse(map.toJson())!;
    expect(back.cells.length, map.cells.length);
    expect(back.links, map.links);
    expect(HexMap.parse(null), isNull);
  });

  test('spostare e scambiare un settore', () {
    final map = HexMap(const [HexCell(Hex(0, 0), 'hub', 1), HexCell(Hex(1, 0), 'neve', 1)]);
    final swapped = map.moved(const Hex(0, 0), const Hex(1, 0));
    expect(swapped.cellAt(const Hex(1, 0))!.zone, 'hub');
    expect(swapped.cellAt(const Hex(0, 0))!.zone, 'neve');
    final moved = map.moved(const Hex(1, 0), const Hex(5, 5));
    expect(moved.cellAt(const Hex(1, 0)), isNull);
    expect(moved.zonesTouch('hub', 'neve'), isFalse);
    expect(moved.links, isEmpty);
  });

  test('settori che si toccano e porte verso un’altra regione', () {
    final map = HexMap(const [
      HexCell(Hex(0, 0), 'hub', 1),
      HexCell(Hex(1, 0), 'hub', 2),
      HexCell(Hex(2, 0), 'neve', 1),
      HexCell(Hex(3, 0), 'neve', 2),
    ]);
    expect(map.touches('hub', 2, 'neve', 1), isTrue);
    expect(map.touches('hub', 1, 'neve', 1), isFalse);
    expect(map.gatewaysTo('hub', 'neve'), [2]);
    expect(map.links, {'hub|neve'});
  });

  test('adattare la mappa: via le regioni fuori gioco e i settori in più, aggiunti quelli mancanti', () {
    final map = HexMap(const [
      HexCell(Hex(0, 0), 'hub', 1),
      HexCell(Hex(1, 0), 'neve', 1),
      HexCell(Hex(2, 0), 'neve', 9),
      HexCell(Hex(0, 1), 'vulcano', 1),
    ]);
    final sectors = {...kDefaultSectors, 'hub': [SectorType.cittadino, SectorType.passaggio]};
    final out = normalizeHexMap(map, sectors, ['hub', 'neve']);
    expect({for (final c in out.cells) c.zone}, {'hub', 'neve'});
    expect(out.cells.length, 2 + kDefaultSectors['neve']!.length);
    expect(out.cellOf('neve', 9), isNull);
    expect(out.cellOf('hub', 2), isNotNull);
    expect(out.cellOf('neve', 4), isNotNull);
    expect(out.cellAt(const Hex(0, 0))!.sector, 1); // quelli già posati restano dove sono
  });
}
