import 'dart:math';

import 'package:companion2/table/council.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const zones = ['hub', 'neve', 'vulcano', 'giungla'];
  String name(String z) => {'hub': 'Corteluce', 'vulcano': 'Fumaria', 'giungla': 'Altafronda'}[z] ?? z;

  test('3 proposte, una per gruppo, regioni in gioco', () {
    for (var i = 0; i < 100; i++) {
      final o = pickCouncil(zonesInPlay: zones, rnd: Random(i));
      expect(o.length, 3);
      expect([for (final x in o) councilDef(x.key)!.group], kCouncilGroups);
      for (final x in o) {
        expect(x.zone != null, councilDef(x.key)!.zone);
        if (x.zone != null) expect(zones.contains(x.zone), isTrue);
      }
    }
  });

  test('mai la proposta vinta ieri', () {
    for (var i = 0; i < 100; i++) {
      final o = pickCouncil(zonesInPlay: zones, yesterday: Council.guaritori, rnd: Random(i));
      expect(o.any((x) => x.key == Council.guaritori), isFalse);
      expect(o.first.key, Council.mercato); // l'altra degli Aiuti
    }
  });

  test('Tregua e Arena: la regione più visitata ieri', () {
    for (var i = 0; i < 100; i++) {
      final o = pickCouncil(zonesInPlay: zones, entries: {'vulcano': 4, 'neve': 1}, rnd: Random(i));
      for (final x in o.where((x) => x.zone != null)) {
        expect(x.zone, 'vulcano');
      }
    }
  });

  test('vince chi ha più voti; a pari merito una delle prime; nessun voto = niente', () {
    expect(councilWinner({'a': 0, 'b': 2, 'c': 2}, 3), 2);
    for (var i = 0; i < 30; i++) {
      expect([0, 2].contains(councilWinner({'a': 0, 'b': 2}, 3, rnd: Random(i))), isTrue);
    }
    expect(councilWinner({}, 3), isNull);
  });

  test('chiusura: tutti hanno votato, o a mano da metà dei voti', () {
    expect(councilAllVoted({'a': 0, 'b': 1, 'c': 1}, ['a', 'b', 'c']), isTrue);
    expect(councilAllVoted({'a': 0, 'b': 1}, ['a', 'b', 'c']), isFalse);
    expect(councilCanClose({'a': 0}, 3), isFalse);
    expect(councilCanClose({'a': 0, 'b': 1}, 3), isTrue);
    expect(councilCanClose({'a': 0, 'b': 1}, 4), isTrue);
  });

  test('l’effetto vale solo nel suo giorno (fino all’alba dopo)', () {
    final st = {
      'round': 5, // giorno 2
      'councilEffect': {'key': Council.tregua, 'zone': 'vulcano', 'day': 2, 'used': <String>[]},
    };
    expect(councilIs(st, Council.tregua, zone: 'vulcano'), isTrue);
    expect(councilIs(st, Council.tregua, zone: 'neve'), isFalse);
    expect(councilIs({...st, 'round': 9}, Council.tregua), isFalse); // giorno 3: scaduto
  });

  test('Strade sgombre: una volta per giocatore', () {
    final st = {
      'round': 1,
      'councilEffect': {'key': Council.strade, 'day': 1, 'used': ['sara']},
    };
    expect(councilRoadFree(st, 'luca'), isTrue);
    expect(councilRoadFree(st, 'sara'), isFalse);
  });

  test('titoli e chi ha votato cosa', () {
    const tregua = CouncilOption(Council.tregua, zone: 'vulcano');
    const arena = CouncilOption(Council.arena, zone: 'giungla');
    expect(tregua.title(name), 'Tregua a Fumaria');
    expect(arena.title(name), 'Arena ad Altafronda');
    expect(councilVoteLine({'sara': 0}, ['sara', 'luca'], [tregua, arena], name), 'sara → Tregua a Fumaria, luca —');
  });
}
