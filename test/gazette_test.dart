import 'dart:math';

import 'package:companion2/table/gazette.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const zones = ['hub', 'neve', 'vulcano', 'giungla'];

  test('ogni regione ha 5 notizie di colore', () {
    for (final z in ['hub', 'neve', 'vulcano', 'giungla', 'canyon', 'campi', 'colline', 'isola']) {
      expect(kGazetteColorNews[z]?.length, 5, reason: z);
    }
  });

  test('2 di colore e 1 utile, da regioni diverse', () {
    for (var i = 0; i < 100; i++) {
      final g = pickGazette(
          zonesInPlay: zones, useful: const [GazetteNews(GazetteKind.traffic, 'x', zone: 'neve')], rnd: Random(i));
      expect(g.news.length, 3);
      expect(g.news.first.kind, GazetteKind.traffic);
      final color = g.news.where((n) => n.kind == GazetteKind.color).toList();
      expect(color.length, 2);
      expect({for (final n in color) n.zone}.length, 2);
      expect(color.any((n) => n.zone == 'neve'), isFalse); // diverse da quella della notizia utile
    }
  });

  test('senza notizie utili escono 3 di colore e niente edizione completa', () {
    final g = pickGazette(zonesInPlay: zones, useful: const [], rnd: Random(1));
    expect(g.news.length, 3);
    expect(g.news.every((n) => n.kind == GazetteKind.color), isTrue);
    expect(g.extra, isNull);
  });

  test('edizione completa: una seconda utile di tipo diverso', () {
    for (var i = 0; i < 50; i++) {
      final g = pickGazette(zonesInPlay: zones, useful: const [
        GazetteNews(GazetteKind.traffic, 'a', zone: 'neve'),
        GazetteNews(GazetteKind.dropped, 'b', zone: 'hub'),
      ], rnd: Random(i));
      expect(g.extra, isNotNull);
      expect(g.extra!.kind, isNot(g.news.first.kind));
    }
  });

  test('le notizie di colore non si ripetono', () {
    final used = <String>{};
    for (var day = 0; day < 8; day++) {
      final g = pickGazette(zonesInPlay: zones, useful: const [], usedKeys: used, rnd: Random(day));
      for (final n in g.news) {
        expect(used.contains(n.key), isFalse);
        used.add(n.key!);
      }
    }
  });

  test('Traffico: la regione più frequentata, nessuna se nessuno si è mosso', () {
    expect(busiestZone({'neve': 3, 'hub': 1}), 'neve');
    expect(busiestZone({}), isNull);
    expect(busiestZone({'neve': 0}), isNull);
  });

  test('testi utili e cronaca', () {
    expect(eventText('neve_bufera', 'Nevalta'), 'I vecchi di Nevalta sentono odore di bufera');
    expect(chronicleText(winner: 'Marco', loser: 'Luca', upset: true, bettor: 'Sara', bet: 6),
        'Marco batte il favorito Luca, Sara vince 6 monete');
    expect(chronicleText(winner: 'Marco', loser: 'il rivale Lia'), 'Marco batte il rivale Lia');
  });
}
