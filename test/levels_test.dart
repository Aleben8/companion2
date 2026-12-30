import 'dart:math';

import 'package:companion2/abilities.dart';
import 'package:companion2/items.dart';
import 'package:companion2/mode.dart';
import 'package:companion2/screens/hex_map_view.dart';
import 'package:companion2/services/item_service.dart';
import 'package:companion2/services/title_service.dart';
import 'package:companion2/table/council.dart';
import 'package:companion2/table/hexmap.dart';
import 'package:companion2/table/levels.dart';
import 'package:companion2/table/sectors.dart';
import 'package:companion2/table/titles.dart';
import 'package:companion2/table/zones.dart';
import 'package:companion2/widgets/game_manual.dart';
import 'package:companion2/widgets/open_positions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> game(GameLevel l) => {'started': true, 'titleMode': true, 'level': l.name};

String manualText(GameLevel l) => [for (final s in tableManual(l)) '${s.$1}\n${s.$2.join('\n')}'].join('\n');

void main() {
  tearDown(() => TableClock.state = null);

  test('senza livello vale Completo; le posizioni dipendono dal livello', () {
    expect(levelOf({'started': true}), GameLevel.completo);
    expect(levelOf(null), GameLevel.completo);
    expect(openPositions(null), isFalse);
    expect(openPositions({'started': true}), isFalse);
    expect(openPositions(game(GameLevel.base)), isTrue);
    expect(openPositions(game(GameLevel.avanzato)), isTrue);
    expect(openPositions(game(GameLevel.completo)), isFalse);
    expect(kDefaultLevel, GameLevel.base);
  });

  test('Base: una medaglia per avversario, contando capipalestra e giocatori', () {
    expect(baseMedals(null), isEmpty);
    final m = baseMedals({
      'gameBadges': ['zona-neve', 'zona-neve'],
      'pvpBeaten': ['Sara', 'Sara', 'Luca'],
      'legendaryBeaten': 2,
    });
    expect(m.length, 3);
    expect(TitleService.medalFrom(m.first), 'Capopalestra di ${zoneSpec('neve').name}');
    expect(m[1].from, 'Sara');
  });

  test('Base: classifica per medaglie, livello, monete', () {
    final rows = [
      {'uid': 'a', 'medals': 1, 'level': 5, 'coins': 9},
      {'uid': 'b', 'medals': 2, 'level': 1, 'coins': 0},
      {'uid': 'c', 'medals': 1, 'level': 5, 'coins': 12},
      {'uid': 'd', 'medals': 1, 'level': 6, 'coins': 0},
    ]..sort(compareBaseRows);
    expect([for (final r in rows) r['uid']], ['b', 'd', 'c', 'a']);
  });

  test('Avanzato: Fantasma non esce mai, da 2 a 9 giocatori', () {
    for (var n = 2; n <= 9; n++) {
      for (var seed = 0; seed < 60; seed++) {
        final a = assignTitles([for (var i = 0; i < n; i++) 'p$i'],
            rnd: Random(seed), exclude: excludedTitles(GameLevel.avanzato));
        expect(a.length, n);
        for (final t in a.values) {
          expect(t.toSet().length, 2);
          expect(t, isNot(contains(TitleKey.fantasma)));
          expect(titleDef(t[0])!.group == titleDef(t[1])!.group, isFalse);
        }
      }
    }
    expect(excludedTitles(GameLevel.completo), isEmpty);
    expect(excludedTitles(GameLevel.avanzato, solo: true), contains(TitleKey.scommettitore));
  });

  group('posizioni visibili', () {
    test('strumenti: gli spenti non si trovano, non sono in borsa e nella dotazione', () {
      const bag = {'inventory': {'radar': 1, 'lente': 2, 'passoFelpato': 1, 'pozione': 3}};
      TableClock.state = game(GameLevel.completo);
      expect(ItemService.dropKeys(), contains('lente'));
      expect(ItemService.readInventory(bag)['lente'], 2);
      TableClock.state = game(GameLevel.base);
      for (final id in kOpenItemsOff) {
        expect(ItemService.dropKeys(), isNot(contains(id.name)));
        expect(ItemService.readInventory(bag)[id.name], 0);
        expect(ItemService.startingInventory()[id.name] ?? 0, 0);
      }
      expect(ItemService.readInventory(bag)['pozione'], 3);
      final r = Random(1);
      for (var i = 0; i < 500; i++) {
        expect(itemInPlay(ItemService.randomDrop(rnd: r)), isTrue);
      }
    });

    test('abilità: sostituite in lettura, attive con attive, senza doppioni; nel Completo le originali', () {
      for (final e in kOpenAbilitySwap.entries) {
        expect(abilityDef(e.key)!.active, abilityDef(e.value)!.active, reason: e.key);
        expect(kOpenAbilitySwap.containsKey(e.value), isFalse, reason: 'catena ${e.key}');
      }
      final pk = {
        'PkmTypePrim': 'Coleottero',
        'abilities': [Ab.fiuto, Ab.sintesi],
      };
      TableClock.state = game(GameLevel.completo);
      expect(kitAbilities(pk), [Ab.fiuto, Ab.sintesi]);
      TableClock.state = game(GameLevel.avanzato);
      expect(kitAbilities(pk), [Ab.sintesi]);
      expect(pk['abilities'], [Ab.fiuto, Ab.sintesi]); // sul personaggio non cambia niente
      for (final f in ['Coleottero', 'Elettro', 'Spettro', 'Psico', 'Acqua', 'Buio']) {
        final keys = [for (final a in abilityPool({'PkmTypePrim': f})) a.key];
        expect(keys.toSet().length, keys.length);
        expect(keys.any(kOpenAbilitySwap.containsKey), isFalse, reason: f);
      }
      expect(abilityDef(Ab.impulso)!.text, contains('1 azione in meno'));
    });

    test('niente azioni sulle tracce, Appello mai proposto, fuga da 15', () {
      TableClock.state = game(GameLevel.base);
      for (final t in SectorType.values) {
        expect(SectorAction.allowed(SectorAction.follow, t), isFalse);
        expect(SectorAction.allowed(SectorAction.erase, t), isFalse);
      }
      TableClock.state = game(GameLevel.completo);
      expect(SectorAction.allowed(SectorAction.follow, SectorType.selvaggio), isTrue);
      for (var s = 0; s < 200; s++) {
        final o = pickCouncil(zonesInPlay: ['hub', 'neve', 'isola'], entries: const {}, exclude: {Council.appello}, rnd: Random(s));
        expect(o.map((x) => '$x').join(), isNot(contains('appello')));
      }
      expect(fleeIsFree(14, 0), isFalse);
      expect(fleeIsFree(14, 1), isTrue);
      expect(fleeIsFree(15, 0), isTrue);
    });
  });

  test('manuale: solo le regole del livello scelto', () {
    TableClock.state = game(GameLevel.base);
    final base = manualText(GameLevel.base).toLowerCase();
    for (final w in ['titoli', 'trova e sconfiggi', 'fantasma', 'cerca tracce', 'locali', 'orme', 'appello', 'eludere', 'priorità', 'lente di ricerca', 'missione']) {
      expect(base, isNot(contains(w)), reason: w);
    }
    expect(base, contains('$kBaseMedals medaglie'));
    TableClock.state = game(GameLevel.avanzato);
    final adv = manualText(GameLevel.avanzato).toLowerCase();
    expect(adv, contains('trova e sconfiggi'));
    for (final w in ['fantasma', 'cerca tracce', 'locali', 'appello', 'eludere', 'piuma del silenzio']) {
      expect(adv, isNot(contains(w)), reason: w);
    }
    TableClock.state = game(GameLevel.completo);
    final full = manualText(GameLevel.completo).toLowerCase();
    expect(full, contains('fantasma'));
    expect(full, contains('cerca tracce'));
    expect(full, isNot(contains('le posizioni si vedono')));
  });

  test('manuale: Contrattare sta nell’emporio; Indaga solo nel Completo', () {
    for (final l in GameLevel.values) {
      TableClock.state = game(l);
      expect(manualText(l), contains('Contrattare (1 azione, prova con CD $kBargainCd): si fa nell’emporio'));
      expect(manualText(l).contains('Indaga'), l == GameLevel.completo);
    }
  });

  test('Esploratore: senza locali bastano le regioni; nel Completo servono anche loro', () {
    const user = {'zonesVisited': ['hub', 'neve']};
    TitleProgress p(GameLevel l) => titleProgress(TitleKey.esploratore, user,
        ctx: TitleService.contextOf({...game(l), 'biomes': ['hub', 'neve']}, 3));
    expect(p(GameLevel.avanzato).done, isTrue);
    expect(p(GameLevel.avanzato).howTo, isNot(contains('locali')));
    expect(p(GameLevel.completo).done, isFalse);
    expect(p(GameLevel.completo).howTo, contains('locali'));
  });

  test('pedine: ordine della partita, colori diversi, assenti grigi, medaglie solo in Base', () {
    final st = {...game(GameLevel.base), 'order': ['Sara', 'Marco'], 'fighting': {'Marco': 'x'}};
    final users = {
      'Anna': <String, dynamic>{},
      'Marco': <String, dynamic>{'pos': {'zone': 'neve', 'sector': 2}, 'pvpBeaten': ['Sara']},
      'Sara': <String, dynamic>{'pos': {'zone': 'hub', 'sector': 1}},
    };
    final p = tablePawns(st, users, absent: {'Anna'});
    expect([for (final x in p) x.name], ['Sara', 'Marco', 'Anna']);
    expect(p[0].color == p[1].color, isFalse);
    expect(p[2].absent, isTrue);
    expect(p[1].medals.length, 1);
    expect(p[1].fighting, isTrue);
    expect(p[1].at('neve', 2), isTrue);
    expect(tablePawns({...st, 'level': 'avanzato'}, users)[1].medals, isEmpty);
  });

  testWidgets('mappa con 9 pedine nello stesso settore e barra delle medaglie', (t) async {
    TableClock.state = game(GameLevel.base);
    final map = generateHexMap(kDefaultSectors, ['hub', 'neve']);
    final pawns = [
      for (var i = 0; i < 9; i++)
        TablePawn('Gino$i', kPawnColors[i], pos: const {'zone': 'hub', 'sector': 1}, fighting: i == 0, medals: [if (i == 1) const Medal('Sara')]),
    ];
    expect(mapPawns(map, pawns).length, 9);
    expect(openFights(map, pawns).length, 1);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [
          HexMapView(map: map, onTap: (_) {}, pawns: mapPawns(map, pawns), heard: openFights(map, pawns)),
          MedalsBar(pawns: pawns, me: 'Gino1'),
          WhereCard(pawns: pawns, me: 'Gino1'),
        ]),
      ),
    ));
    expect(t.takeException(), isNull);
    expect(find.textContaining('Tu 1 · Gino0 0'), findsOneWidget);
    await t.tap(find.textContaining('Tu 1 · Gino0 0'));
    await t.pumpAndSettle();
    expect(find.text('🏅 Sara'), findsOneWidget);
  });
}
