import 'dart:math';

import 'package:companion2/abilities.dart';
import 'package:companion2/services/battle_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Abilità usate durante la lotta: richiedono il turno (l'attacco avversario prende pieno), una volta per lotta.
class _Fixed implements Random {
  final int roll;
  _Fixed(this.roll);
  @override
  int nextInt(int max) => (roll - 1).clamp(0, max - 1);
  @override
  double nextDouble() => 0;
  @override
  bool nextBool() => true;
}

const _hit = {'Dmg': 4, 'MoveType': 'Normale', 'MoveTypo': 'Fisico'};

Map<String, dynamic> _f(String name,
        {String action = 'none',
        String? ability,
        List<String> have = const [],
        List<String> used = const [],
        int hp = 40,
        int en = 10,
        Map? stato,
        Map? move,
        List<String> mods = const []}) =>
    {
      'uid': name,
      'pokemon_name': name,
      'current_hp': hp,
      'max_hp': 40,
      'current_energies': en,
      'max_energies': 15,
      'last_action': action,
      'last_ability': ability,
      'last_move_used': move == null ? null : 'Colpo',
      'moveset_data': {'Colpo': move ?? _hit},
      'Atk': 0,
      'AtkSpec': 0,
      'Def': 0,
      'DefSpec': 0,
      'Vel': 0,
      'debolezze': <String>[],
      'resistenze': <String>[],
      'mods': mods,
      'battle_abilities': have,
      'abilities_used': used,
      if (stato != null) 'stato': stato,
    };

Map<String, dynamic> _turn(Map<String, dynamic> a, Map<String, dynamic> b,
        {int roll = 5, Map<String, dynamic> extra = const {}}) =>
    BattleService.computeTurn({'turn_number': 1, 'distance': 'near', 'playerA': a, 'playerB': b, ...extra}, rnd: _Fixed(roll))
        .updates;

void main() {
  test('Idratazione: +5 PS e via lo status, e l’attacco avversario prende pieno', () {
    final u = _turn(
        _f('A',
            action: 'ability',
            ability: Ab.idratazione,
            have: [Ab.idratazione],
            hp: 20,
            stato: {'type': 'dot', 'damage_per_turn': 2, 'remaining_turns': 2}),
        _f('B', action: 'attack', move: _hit));
    // 20 + 5 = 25, poi il colpo di B senza Difesa; lo status è sparito prima del fine turno (niente danno DOT)
    final noAbility = _turn(_f('A', hp: 25), _f('B', action: 'attack', move: _hit));
    expect(u['playerA.current_hp'], noAbility['playerA.current_hp']);
    expect(u['playerA.abilities_used'], [Ab.idratazione]);
    expect(u['playerA.stato'] is Map, isFalse);
  });

  test('Sintesi: +10 PS e +3 energie', () {
    final u = _turn(_f('A', action: 'ability', ability: Ab.sintesi, have: [Ab.sintesi], hp: 20, en: 4), _f('B'));
    expect(u['playerA.current_hp'], 30);
    expect(u['playerA.current_energies'], 7);
  });

  test('Aura del drago in PvP: l’avversario perde subito 2 energie; contro un capopalestra non si può', () {
    final pvp = _turn(_f('A', action: 'ability', ability: Ab.auraDrago, have: [Ab.auraDrago]), _f('B', en: 9));
    expect(pvp['playerB.current_energies'], 7);
    final gym =
        _turn(_f('A', action: 'ability', ability: Ab.auraDrago, have: [Ab.auraDrago]), _f('B', en: 9), extra: {'npc': true});
    expect(gym['playerB.current_energies'], 9);
    expect(gym['playerA.abilities_used'], isEmpty);
  });

  test('Rinforzo: vale dal turno dopo (nel turno in cui lo usi sei allo scoperto)', () {
    final u = _turn(_f('A', action: 'ability', ability: Ab.rinforzo, have: [Ab.rinforzo]), _f('B', action: 'attack', move: _hit));
    final plain = _turn(_f('A'), _f('B', action: 'attack', move: _hit));
    expect(u['playerA.current_hp'], plain['playerA.current_hp']); // colpo pieno
    expect(u['playerA.mods'], contains(Ab.rinforzo));
    expect(u['playerA.used_rinforzo'], isNull);
  });

  test('Ardore: si aggiunge per il resto dello scontro', () {
    final u = _turn(_f('A', action: 'ability', ability: Ab.ardore, have: [Ab.ardore]), _f('B'));
    expect(u['playerA.mods'], [Ab.ardore]);
  });

  test('una volta per lotta', () {
    final u = _turn(_f('A', action: 'ability', ability: Ab.sintesi, have: [Ab.sintesi], used: [Ab.sintesi], hp: 20), _f('B'));
    expect(u['playerA.current_hp'], 20);
  });

  test('solo le abilità sbloccate', () {
    final u = _turn(_f('A', action: 'ability', ability: Ab.sintesi, hp: 20), _f('B'));
    expect(u['playerA.current_hp'], 20);
  });

  group('inBattleAbilityBlock', () {
    test('cure inutili a PS pieni', () {
      expect(inBattleAbilityBlock(Ab.ibernazione, _f('A', have: [Ab.ibernazione]), pvp: true), isNotNull);
      expect(inBattleAbilityBlock(Ab.idratazione, _f('A', have: [Ab.idratazione], stato: {'type': 'dot'}), pvp: true), isNull);
    });
    test('già attiva dall’inizio (attivata prima della lotta)', () {
      expect(inBattleAbilityBlock(Ab.rinforzo, _f('A', have: [Ab.rinforzo], mods: [Ab.rinforzo]), pvp: true), isNotNull);
    });
    test('le abilità da mappa non si usano in lotta', () {
      expect(inBattleAbilityBlock(Ab.gelata, _f('A', have: [Ab.gelata]), pvp: true), isNotNull);
      expect(inBattleAbilities({'abilities': [Ab.gelata, Ab.sintesi, Ab.rinforzo]}), [Ab.sintesi, Ab.rinforzo]);
    });
  });
}
