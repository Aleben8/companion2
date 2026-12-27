import 'package:companion2/abilities.dart';
import 'package:companion2/mode.dart';
import 'package:companion2/services/table_service.dart';
import 'package:companion2/services/victory_service.dart';
import 'package:companion2/table/zones.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    AppMode.current = 'table';
    TableLayout.sectors = kDefaultSectors;
  });

  test('bufera: palestra chiusa, Pelle spessa la apre; evento = capopalestra nel suo elemento', () {
    final storm = [
      {'zone': 'neve', 'status': 'active', 'defId': 'neve_bufera'},
    ];
    expect(TableService.gymClosedReason(storm, 'neve'), isNotNull);
    expect(TableService.gymClosedReason(storm, 'neve', mob: const Mobility(passives: {Ab.pelleSpessa})), isNull);
    expect(TableService.gymClosedReason(storm, 'canyon'), isNull);
    expect(TableService.gymInElement(storm, 'neve'), isTrue);
    expect(TableService.gymInElement(storm, 'neve', mob: const Mobility(passives: {Ab.pelleSpessa})), isFalse);
    expect(TableService.gymInElement([], 'neve'), isFalse);
  });

  test('Campione: medaglie, Gilda e una fase intera nell’Hub', () {
    final st = {'round': 3, 'winBadges': 2, 'winWays': ['palestre']};
    final ready = {
      'gameBadges': ['a', 'b'],
      'pos': {'zone': 'hub', 'sector': TableLayout.guildSector()},
      'zoneSince': 1,
    };
    expect(TableService.championBlock(st: st, user: ready), isNull);
    expect(TableService.championBlock(st: st, user: {...ready, 'gameBadges': ['a']}), contains('medaglie'));
    expect(TableService.championBlock(st: st, user: {...ready, 'pos': {'zone': 'hub', 'sector': 1}}), contains('Gilda'));
    expect(TableService.championBlock(st: st, user: {...ready, 'zoneSince': 3}), contains('fase intera'));
    expect(TableService.championBlock(st: {...st, 'winWays': ['tesoro']}, user: ready), contains('non è in gioco'));
  });

  test('Titolo: alla Gilda, con abbastanza monete, se la via è in gioco', () {
    final st = {'winWays': ['monete']};
    final rich = {'coins': 40, 'pos': {'zone': 'hub', 'sector': TableLayout.guildSector()}};
    expect(VictoryService.titleBlock(st: st, user: rich), isNull);
    expect(VictoryService.titleBlock(st: st, user: {...rich, 'coins': 39}), contains('40 monete'));
    expect(VictoryService.titleBlock(st: st, user: {...rich, 'pos': {'zone': 'hub', 'sector': 1}}), contains('Gilda'));
    expect(VictoryService.titleBlock(st: {'winWays': ['tesoro']}, user: rich), contains('non è in gioco'));
  });
}
