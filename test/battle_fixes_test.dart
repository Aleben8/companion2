import 'dart:math';

import 'package:companion2/constants.dart';
import 'package:companion2/services/battle_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// correzioni-lotta.md: la difesa conta, Rallentamento senza Schiva, Debuff −3 per 3 turni, niente effetto col Nullo.
class _Fixed implements Random {
  final int roll;
  final double frac;
  _Fixed(this.roll, {this.frac = 0.99});
  @override
  int nextInt(int max) => (roll - 1).clamp(0, max - 1);
  @override
  double nextDouble() => frac;
  @override
  bool nextBool() => true;
}

const _phys = {'MoveName': 'Colpo', 'Dmg': 2, 'MoveType': 'Normale', 'MoveTypo': 'Fisico'};
const _magic = {'MoveName': 'Colpo', 'Dmg': 2, 'MoveType': 'Normale', 'MoveTypo': 'Speciale'};
const _debuffMove = {
  'MoveName': 'Colpo',
  'Dmg': 2,
  'MoveType': 'Normale',
  'MoveTypo': 'Fisico',
  'AltEffect': 'Debuff',
  'AltStatusPerc': 1.0,
  'targetStat': 'Atk',
};

Map<String, dynamic> _f(String name, {String action = 'none', Map? move, Map<String, dynamic> stats = const {}}) => {
      'uid': name,
      'pokemon_name': name,
      'current_hp': 40,
      'max_hp': 40,
      'current_energies': 10,
      'max_energies': 15,
      'last_action': action,
      'last_move_used': move == null ? null : 'Colpo',
      'moveset_data': {'Colpo': move ?? _phys},
      'Atk': 6,
      'AtkSpec': 6,
      'Def': 6,
      'DefSpec': 6,
      'Vel': 6,
      'debolezze': <String>[],
      'resistenze': <String>[],
      ...stats,
    };

/// Un turno: restituisce i due combattenti aggiornati e il racconto.
({Map<String, dynamic> a, Map<String, dynamic> b, String log}) _turn(Map<String, dynamic> a, Map<String, dynamic> b,
    {int roll = 10, double frac = 0.99, String dist = kNear}) {
  final u = BattleService.computeTurn({'turn_number': 1, 'distance': dist, 'playerA': a, 'playerB': b},
          rnd: _Fixed(roll, frac: frac))
      .updates;
  Map<String, dynamic> next(String k, Map<String, dynamic> p) {
    final out = Map<String, dynamic>.from(p);
    u.forEach((key, v) {
      if (!key.startsWith('$k.')) return;
      final f = key.substring(k.length + 1);
      if (v is Map || v is num || v is String || v is bool || v is List) {
        out[f] = v;
      } else {
        out.remove(f); // FieldValue.delete()
      }
    });
    return out;
  }

  return (a: next('playerA', a), b: next('playerB', b), log: '${u['last_turn_log']}');
}

String _cat(int raw, {int atk = 6, int def = BattleService.kNeutralDefense, String action = 'attack'}) =>
    BattleService.rollAttack(
      altEffect: null,
      altPerc: 0,
      targetStat: null,
      atk: atk,
      atkSpec: atk,
      dmg: 2,
      targetWeak: const [],
      moveType: 'normale',
      action: action,
      targetRes: const [],
      defense: def,
      forcedRaw: raw,
    ).category;

/// Le soglie di prima della correzione.
String _oldCat(int raw, int atk) {
  final stat = atk * 0.3;
  if (raw == 1) return 'Nullo';
  if (raw <= (9 - stat).clamp(2, 9)) return 'Debole';
  if (raw <= (14 - stat).clamp(5, 14)) return 'Medio';
  if (raw <= (18 - stat).clamp(10, 18)) return 'Forte';
  return 'Forte e Imbloccabile';
}

const _rank = {'Nullo': 0, 'Debole': 1, 'Medio': 2, 'Forte': 3, 'Forte e Imbloccabile': 4};

void main() {
  group('1. la difesa conta', () {
    test('con difesa 6 (e 0, dati vecchi) le categorie sono quelle di prima', () {
      for (final atk in [2, 6, 12]) {
        for (var raw = 1; raw <= 20; raw++) {
          expect(_cat(raw, atk: atk), _oldCat(raw, atk), reason: 'attacco $atk, dado $raw');
          expect(_cat(raw, atk: atk, def: 0), _oldCat(raw, atk), reason: 'difesa 0, attacco $atk, dado $raw');
        }
      }
    });

    test('difesa 15: mai più forte, almeno una volta più debole; difesa 2 il contrario', () {
      for (final atk in [2, 6, 12]) {
        var lower = 0, higher = 0;
        for (var raw = 1; raw <= 20; raw++) {
          final base = _rank[_cat(raw, atk: atk)]!;
          final high = _rank[_cat(raw, atk: atk, def: 15)]!;
          final low = _rank[_cat(raw, atk: atk, def: 2)]!;
          expect(high, lessThanOrEqualTo(base));
          expect(low, greaterThanOrEqualTo(base));
          if (high < base) lower++;
          if (low > base) higher++;
        }
        expect(lower, greaterThan(0), reason: 'attacco $atk');
        expect(higher, greaterThan(0), reason: 'attacco $atk');
      }
    });

    test('una mossa fisica guarda la Costituzione, una magica lo Scudo magico', () {
      // dado 8 con attacco 6: Medio con difesa 6, Debole con difesa 15
      final tank = {'Def': 15, 'DefSpec': 6};
      final phys = _turn(_f('A', action: 'attack', move: _phys), _f('B', action: 'defense', stats: tank), roll: 8);
      expect(phys.log, contains('Colpo (Debole'));
      final magic = _turn(_f('A', action: 'attackSpec', move: _magic), _f('B', action: 'defense', stats: tank),
          roll: 8, dist: kFar);
      expect(magic.log, contains('Colpo (Medio'));
      final shield = _turn(_f('A', action: 'attackSpec', move: _magic),
          _f('B', action: 'defense', stats: {'Def': 6, 'DefSpec': 15}), roll: 8, dist: kFar);
      expect(shield.log, contains('Colpo (Debole'));
    });
  });

  group('3. Debuff', () {
    test('nel turno in cui nasce non pesa, vale nei 3 dopo, al quarto la statistica è quella di partenza', () {
      // B ha Forza 12: col dado 6 fa Medio; indebolito (Forza 9) fa Debole
      var a = _f('A', action: 'attack', move: _debuffMove);
      var b = _f('B', action: 'attack', move: _phys, stats: {'Atk': 12});
      var t = _turn(a, b, roll: 6, frac: 0.5);
      expect(t.b['stato'], isA<Map>());
      expect(t.log, contains('B lancia Colpo (Medio')); // il Debuff appena preso non pesa
      expect(t.b['Atk'], 12);
      for (var i = 1; i <= 3; i++) {
        expect(BattleService.battleStat(t.b, 'Atk'), 9, reason: 'turno $i dopo');
        a = {...t.a, 'last_action': 'defense'};
        b = {...t.b, 'last_action': 'attack', 'last_move_used': 'Colpo'};
        t = _turn(a, b, roll: 6);
        expect(t.log, contains('B lancia Colpo (Debole'), reason: 'turno $i dopo');
        expect(t.b['Atk'], 12, reason: 'la statistica non si tocca');
      }
      expect(t.b['stato'], isNull);
      expect(BattleService.battleStat(t.b, 'Atk'), 12);
      t = _turn({...t.a, 'last_action': 'defense'}, {...t.b, 'last_action': 'attack', 'last_move_used': 'Colpo'}, roll: 6);
      expect(t.log, contains('B lancia Colpo (Medio'));
    });

    test('due Debuff di fila non si sommano: la durata riparte, senza un turno di sconto', () {
      final b = _f('B', action: 'defense', stats: {
        'Atk': 12,
        'stato': {'type': 'debuff', 'stat': 'Atk', 'value': BattleService.kDebuffValue, 'remaining_turns': 1},
      });
      final t = _turn(_f('A', action: 'attack', move: _debuffMove), b, frac: 0.5);
      final s = t.b['stato'] as Map;
      expect(s['fresh'], isNot(true));
      expect(s['value'], BattleService.kDebuffValue);
      expect(s['remaining_turns'], 2); // rinnovato a 3, poi il fine turno ne conta uno
      expect(BattleService.battleStat(t.b, 'Atk'), 9);
    });

    test('la statistica non scende sotto 1', () {
      expect(
          BattleService.battleStat({
            'Def': 2,
            'stato': {'type': 'debuff', 'stat': 'Def', 'value': -3, 'remaining_turns': 2}
          }, 'Def'),
          1);
    });

    test('lotte vecchie: un Debuff −1 (che aveva già abbassato la statistica) non si conta di nuovo', () {
      final p = {
        'Atk': 5,
        'stato': {'type': 'debuff', 'stat': 'Atk', 'value': -1, 'remaining_turns': 2}
      };
      expect(BattleService.battleStat(p, 'Atk'), 5);
      final t = _turn(_f('A', action: 'defense', stats: p), _f('B', action: 'defense'));
      expect(t.a['Atk'], 5);
      expect((t.a['stato'] as Map)['remaining_turns'], 1);
    });
  });

  group('2. Rallentamento', () {
    test('l’NPC non sceglie mai Schiva nei 3 turni, poi può di nuovo', () {
      final always = {'defense': 0.0, 'dodge': 1.0};
      var a = _f('A', action: 'attack', move: {..._phys, 'AltEffect': 'Rallentamento', 'AltStatusPerc': 1.0});
      var b = _f('B', action: 'defense', stats: {'ai': always});
      var t = _turn(a, b, frac: 0.5);
      expect((t.b['stato'] as Map)['type'], 'slow');
      expect(t.b['Vel'], 6);
      final dodge = <bool>[];
      for (var i = 0; i < 5; i++) {
        final dec = BattleService.npcDecision(t.b, rnd: _Fixed(10, frac: 0.5));
        dodge.add(dec.action == 'dodge');
        a = {...t.a, 'last_action': 'defense'};
        b = {...t.b, 'last_action': dec.action};
        t = _turn(a, b);
        expect(t.b['Vel'], 6, reason: 'la Destrezza non si tocca');
      }
      expect(dodge, [false, false, false, true, true]);
    });

    test('una Schiva arrivata da uno schermo vecchio vale come Difesa', () {
      final b = _f('B', action: 'dodge', stats: {
        'stato': {'type': 'slow', 'remaining_turns': 2}
      });
      final t = _turn(_f('A', action: 'attack', move: _phys), b, roll: 10);
      expect(t.log, contains('non può schivare'));
      expect(t.log, contains('dimezza'));
    });

    test('Pelle spessa: il Rallentamento non colpisce', () {
      final b = _f('B', action: 'defense', stats: {
        'mods': ['pelleSpessa']
      });
      final t = _turn(_f('A', action: 'attack', move: {..._phys, 'AltEffect': 'Rallentamento', 'AltStatusPerc': 1.0}), b,
          frac: 0.5);
      expect(t.b['stato'], isNull);
    });

    test('lotte vecchie: uno slow con value non dà errori e non tocca la Destrezza', () {
      final p = _f('A', action: 'defense', stats: {
        'stato': {'type': 'slow', 'value': -2, 'remaining_turns': 2}
      });
      final t = _turn(p, _f('B', action: 'defense'));
      expect(t.a['Vel'], 6);
      expect((t.a['stato'] as Map)['remaining_turns'], 1);
    });
  });

  test('4. con un 1 naturale e altPerc 1 nessuno status', () {
    final t = _turn(_f('A', action: 'attack', move: _debuffMove), _f('B', action: 'none'), roll: 1, frac: 0.0);
    expect(t.log, contains('Nullo'));
    expect(t.b['stato'], isNull);
  });
}
