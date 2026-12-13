import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:companion2/constants.dart';
import 'package:companion2/services/battle_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Distanza in lotta (pilot-2.md 1.4).
class _Fixed implements Random {
  final int roll;
  _Fixed(this.roll);
  @override
  int nextInt(int max) => (roll - 1).clamp(0, max - 1);
  @override
  double nextDouble() => 0.99;
  @override
  bool nextBool() => true;
}

const _phys = {'MoveName': 'Colpo', 'Dmg': 2, 'MoveType': 'Normale', 'MoveTypo': 'Fisico'};
const _magic = {'MoveName': 'Colpo', 'Dmg': 2, 'MoveType': 'Normale', 'MoveTypo': 'Speciale'};

Map<String, dynamic> _f(String name, {String action = 'none', Map? move, String? dodge}) => {
      'uid': name,
      'pokemon_name': name,
      'current_hp': 40,
      'max_hp': 40,
      'current_energies': 10,
      'max_energies': 15,
      'last_action': action,
      'last_move_used': move == null ? null : 'Colpo',
      'moveset_data': {'Colpo': move ?? _phys},
      if (dodge != null) 'dodge_move': dodge,
      'Atk': 0,
      'AtkSpec': 0,
      'Def': 0,
      'DefSpec': 0,
      'Vel': 0,
      'debolezze': <String>[],
      'resistenze': <String>[],
    };

({Map<String, dynamic> u, String log}) _turn(String dist, Map<String, dynamic> a, Map<String, dynamic> b, {int roll = 10}) {
  final u = BattleService.computeTurn({'turn_number': 1, 'distance': dist, 'playerA': a, 'playerB': b}, rnd: _Fixed(roll)).updates;
  return (u: u, log: '${u['last_turn_log']}');
}

void main() {
  test('−2 al dado: magia da Vicino, fisica da Lontano', () {
    expect(distancePenalty('attackSpec', kNear), kDistancePenalty);
    expect(distancePenalty('attackSpec', kFar), 0);
    expect(distancePenalty('attack', kFar), kDistancePenalty);
    expect(distancePenalty('attack', kNear), 0);
    expect(battleDistance({}), kFar);
  });

  test('la carica porta a Vicino, anche se manca il bersaglio', () {
    final t = _turn(kFar, _f('A', action: 'attack', move: _phys), _f('B', action: 'defense'), roll: 1);
    expect(t.u['distance'], kNear);
    expect(t.log, contains('carica'));
    final magic = _turn(kFar, _f('A', action: 'attackSpec', move: _magic), _f('B', action: 'defense'));
    expect(magic.u['distance'], kFar);
  });

  test('Schiva: +1 energia e, se riesce, sceglie la distanza', () {
    final away = _turn(kNear, _f('A', action: 'attack', move: _phys), _f('B', action: 'dodge', dodge: 'away'));
    expect(away.u['distance'], kFar);
    expect(away.u['playerB.current_energies'], 10 + kDodgeEnergy);
    expect(away.log, contains('si allontana'));
    // contro la carica vale la scelta di chi schiva
    final stay = _turn(kFar, _f('A', action: 'attack', move: _phys), _f('B', action: 'dodge', dodge: 'stay'));
    expect(stay.u['distance'], kFar);
    // anche senza attacchi da evitare
    final closer = _turn(kFar, _f('A', action: 'dodge', dodge: 'closer'), _f('B', action: 'defense'));
    expect(closer.u['distance'], kNear);
    // contro un imbloccabile (dado 20) la Schiva non riesce: la carica porta a Vicino
    final fail = _turn(kFar, {..._f('A', action: 'attack', move: _phys), 'Atk': 6}, _f('B', action: 'dodge', dodge: 'away'),
        roll: 20);
    expect(fail.u['distance'], kNear);
  });

  test('l’NPC sceglie in carattere', () {
    final mage = {..._f('M', move: _magic), 'AtkSpec': 10, 'Atk': 2};
    expect(BattleService.npcDecision(mage, rnd: Random(1)).dodgeMove, 'away');
    final brute = {..._f('F', move: _phys), 'Atk': 10, 'AtkSpec': 2};
    expect(BattleService.npcDecision(brute, rnd: Random(1)).dodgeMove, 'closer');
  });

  test('simulazione: tutto Magia contro tutto Forza, nessuno vince sempre', () {
    final rnd = Random(7);
    Map<String, dynamic> build(String uid, bool mage) {
      // 34 punti: 15 nella statistica d'attacco, 2 nell'altra, il resto diviso
      final moves = {
        for (var i = 0; i < 4; i++)
          'M$i': {'MoveName': 'M$i', 'Dmg': 1 + i, 'MoveType': 'Normale', 'MoveTypo': mage ? 'Speciale' : 'Fisico'},
      };
      return {
        ..._f(uid),
        'moveset_data': moves,
        'current_hp': 28,
        'max_hp': 28,
        'current_energies': kBaseEnergy,
        'max_energies': kBaseEnergy,
        'Atk': mage ? 2 : 15,
        'AtkSpec': mage ? 15 : 2,
        'Def': 6,
        'DefSpec': 5,
        'Vel': 6,
        'ai': {'defense': 0.15, 'dodge': 0.15},
      };
    }

    void apply(Map<String, dynamic> d, Map<String, dynamic> u) => u.forEach((k, v) {
          final dot = k.indexOf('.');
          final target = dot < 0 ? d : (d[k.substring(0, dot)] as Map<String, dynamic>);
          final field = dot < 0 ? k : k.substring(dot + 1);
          if (v is FieldValue) {
            field == 'turn_number' ? target[field] = ((target[field] as num?) ?? 0) + 1 : target.remove(field);
          } else {
            target[field] = v;
          }
        });

    var mageWins = 0, games = 0;
    for (var g = 0; g < 400; g++) {
      final d = <String, dynamic>{
        'turn_number': 0,
        'distance': g.isEven ? kFar : kNear,
        'playerA': build('mage', true),
        'playerB': build('brute', false),
      };
      for (var t = 0; t < 200; t++) {
        for (final k in ['playerA', 'playerB']) {
          final p = d[k] as Map<String, dynamic>;
          final dec = BattleService.npcDecision(p, rnd: rnd, distance: battleDistance(d));
          p['last_action'] = dec.action;
          p['last_move_used'] = dec.move;
          p['dodge_move'] = dec.dodgeMove;
        }
        final r = BattleService.computeTurn(d, rnd: rnd);
        apply(d, r.updates);
        if (r.status != 'in_progress') {
          games++;
          if (r.status == 'playerA_win') mageWins++;
          break;
        }
      }
    }
    final pct = 100 * mageWins / games;
    // ignore: avoid_print
    print('Magia contro Forza: il mago vince il ${pct.toStringAsFixed(1)}% su $games lotte');
    expect(pct, inInclusiveRange(25, 75));
  });
}
