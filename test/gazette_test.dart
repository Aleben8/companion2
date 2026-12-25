import 'dart:math';

import 'package:companion2/table/events.dart';
import 'package:companion2/table/gazette.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const zones = ['hub', 'neve', 'vulcano', 'giungla'];
  final wild = wildNews('giungla', 'Altafronda');
  final traffic = trafficNews('neve', 'Nevalta');
  final dropped = droppedNews('hub', 'Corteluce');

  test('ogni regione ha 3 notizie di colore', () {
    for (final z in ['hub', 'neve', 'vulcano', 'giungla', 'canyon', 'campi', 'colline', 'isola']) {
      expect(kGazetteColorNews[z]?.length, 3, reason: z);
    }
  });

  test('1 utile e 2 di colore, da regioni diverse', () {
    for (var i = 0; i < 100; i++) {
      final g = pickGazette(zonesInPlay: zones, useful: [traffic], wild: wild, rnd: Random(i));
      expect(g.news.length, 3);
      expect(g.news.first.kind, GazetteKind.traffic);
      expect(g.news.first.hint, isNotNull);
      final color = g.news.where((n) => n.kind == GazetteKind.color).toList();
      expect(color.length, 2);
      expect({for (final n in color) n.zone}.length, 2);
      expect(color.any((n) => n.zone == 'neve'), isFalse); // diverse da quella della notizia utile
      expect(color.every((n) => zones.contains(n.zone)), isTrue);
    }
  });

  test('primo giorno: senza altri tipi esce il ripiego Selvatici e niente edizione completa', () {
    final g = pickGazette(zonesInPlay: zones, useful: const [], wild: wild, rnd: Random(1));
    expect(g.news.first.kind, GazetteKind.wild);
    expect(g.news.where((n) => n.kind == GazetteKind.color).length, 2);
    expect(g.extra, isNull);
  });

  test('i Selvatici non si vendono e non escono se c’è un altro tipo', () {
    for (var i = 0; i < 30; i++) {
      final g = pickGazette(zonesInPlay: zones, useful: [dropped], wild: wild, rnd: Random(i));
      expect(g.news.first.kind, GazetteKind.dropped);
      expect(g.extra, isNull); // nessuna seconda utile: niente bottone
    }
  });

  test('edizione completa: una seconda utile di tipo diverso', () {
    for (var i = 0; i < 50; i++) {
      final g = pickGazette(zonesInPlay: zones, useful: [traffic, dropped], wild: wild, rnd: Random(i));
      expect(g.extra, isNotNull);
      expect(g.extra!.kind, isNot(g.news.first.kind));
      expect(g.extra!.kind, isNot(GazetteKind.wild));
    }
  });

  test('si evita il tipo di ieri se ce n’è un altro', () {
    for (var i = 0; i < 30; i++) {
      final g = pickGazette(
          zonesInPlay: zones, useful: [traffic, dropped], wild: wild, yesterday: GazetteKind.traffic, rnd: Random(i));
      expect(g.news.first.kind, GazetteKind.dropped);
    }
    final only = pickGazette(zonesInPlay: zones, useful: [traffic], yesterday: GazetteKind.traffic, rnd: Random(1));
    expect(only.news.first.kind, GazetteKind.traffic);
  });

  test('le notizie di colore non si ripetono nella partita', () {
    final used = <String>{};
    for (var day = 0; day < 6; day++) {
      final g = pickGazette(zonesInPlay: zones, useful: const [], wild: wild, usedKeys: used, rnd: Random(day));
      for (final n in g.news.where((n) => n.kind == GazetteKind.color)) {
        expect(used.contains(n.key), isFalse);
        used.add(n.key!);
      }
    }
    expect(used.length, 12); // tutte quelle delle 4 regioni in gioco
  });

  test('Traffico: la regione più frequentata, nessuna se nessuno si è mosso', () {
    expect(busiestZone({'neve': 3, 'hub': 1}), 'neve');
    expect(busiestZone({}), isNull);
    expect(busiestZone({'neve': 0}), isNull);
  });

  test('testi delle notizie utili', () {
    expect(traffic.text, 'Ieri gran viavai a Nevalta');
    expect(trafficNews('giungla', 'Altafronda').text, 'Ieri gran viavai ad Altafronda');
    final bufera = eventNews('neve_bufera', 'neve', 'Nevalta');
    expect(bufera.text, 'I vecchi di Nevalta sentono odore di bufera');
    expect(bufera.hint, 'Presto entrare nella regione costerà di più');
    expect(wild.text, 'Ad Altafronda si incontrano soprattutto Pokémon della famiglia Natura');
    final c = chronicleNews(winner: 'Marco', loser: 'Luca', upset: true, bettor: 'Sara', bet: 6);
    expect(c.text, 'Marco batte il favorito');
    expect(c.hint, 'Sara ha vinto 6 monete con le scommesse');
    expect(c.zone, isNull); // mai il luogo
    for (final d in kZoneEventDefs) {
      expect(kGazetteEventTitle.containsKey(d.id), isTrue, reason: d.id);
      expect(eventHint(d), isNot('Presto succederà qualcosa nella regione'), reason: d.id);
    }
  });
}
