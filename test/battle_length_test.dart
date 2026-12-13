import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:companion2/constants.dart';
import 'package:companion2/gyms.dart';
import 'package:companion2/services/battle_service.dart';
import 'package:companion2/services/gym_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Simulazione della durata delle lotte (vie-della-vittoria.md, sezione 7): due Pokémon da 30 punti statistica,
/// tipi e mosse a caso come i capipalestra, che scelgono come i capipalestra ([BattleService.npcDecision]).
/// Stampa i turni medi; il test controlla solo che le lotte finiscano.
Map<String, dynamic> _fighter(String uid, Map<String, dynamic> l, int hp) => {
      'uid': uid,
      'pokemon_name': l['pokemon'],
      'type': l['typePrim'],
      'current_hp': hp,
      'max_hp': hp,
      'current_energies': kBaseEnergy,
      'max_energies': kBaseEnergy,
      'last_action': 'none',
      'moveset_data': l['moves'],
      'Atk': l['Atk'] ?? 0,
      'AtkSpec': l['AtkSpec'] ?? 0,
      'Def': l['Def'] ?? 0,
      'DefSpec': l['DefSpec'] ?? 0,
      'Vel': l['Vel'] ?? 0,
      'debolezze': l['Debolezze'],
      'resistenze': l['Resistenze'],
      'ai': l['ai'],
      'mods': <String>[],
    };

/// Applica gli aggiornamenti di [BattleService.computeTurn] ("playerA.current_hp": 12, ...) allo stato in memoria.
void _apply(Map<String, dynamic> d, Map<String, dynamic> u) {
  u.forEach((k, v) {
    final dot = k.indexOf('.');
    final target = dot < 0 ? d : (d[k.substring(0, dot)] as Map<String, dynamic>);
    final field = dot < 0 ? k : k.substring(dot + 1);
    if (v is FieldValue) {
      if (field == 'turn_number') {
        target[field] = ((target[field] as num?) ?? 0) + 1;
      } else {
        target.remove(field);
      }
    } else {
      target[field] = v;
    }
  });
}

/// Turni di una lotta (massimo 200).
int _battle(Map<String, dynamic> a, Map<String, dynamic> b, Random rnd, {bool boost = false}) {
  final d = <String, dynamic>{'turn_number': 0, 'status': 'in_progress', 'playerA': a, 'playerB': b};
  for (var t = 1; t <= 200; t++) {
    for (final k in ['playerA', 'playerB']) {
      final p = d[k] as Map<String, dynamic>;
      final dec = BattleService.npcDecision(p, rnd: rnd, distance: battleDistance(d));
      p['last_action'] = dec.action;
      p['last_move_used'] = dec.move;
      p['dodge_move'] = dec.dodgeMove;
      // boost: alla prima occasione in cui può permetterselo
      if (boost && dec.move != null && p['used_boost'] != true) {
        final dmg = ((p['moveset_data'] as Map)[dec.move] as Map)['Dmg'] as num;
        p['boost'] = (p['current_energies'] as num) >= energyCostForDmg(dmg.toInt()) * kBoostCostFactor;
      }
    }
    final r = BattleService.computeTurn(d, rnd: rnd);
    _apply(d, r.updates);
    if (r.status != 'in_progress') return t;
  }
  return 200;
}

Future<double> averageTurns(int hp, {int n = 600, int seed = 7, bool boost = false}) async {
  final rnd = Random(seed);
  final types = kTypeProfiles.keys.toList();
  var total = 0;
  for (var i = 0; i < n; i++) {
    final la = await GymService.generateLeader(types[rnd.nextInt(types.length)]);
    final lb = await GymService.generateLeader(types[rnd.nextInt(types.length)]);
    total += _battle(_fighter('a', la, hp), _fighter('b', lb, hp), rnd, boost: boost);
  }
  return total / n;
}

/// Giocatore medio (30 punti, 30 PS) contro selvatico (kWildStatPoints punti, kWildHp PS, 3 mosse leggere):
/// vittorie e PS persi da chi vince, separando i selvatici con un tipo superefficace sul giocatore.
Future<Map<String, double>> wildStats({int n = 800, int seed = 11}) async {
  final rnd = Random(seed);
  final types = kTypeProfiles.keys.toList();
  var wins = 0, lostSum = 0, halfOk = 0, se = 0, winsNoSe = 0, halfOkNoSe = 0, nNoSe = 0;
  for (var i = 0; i < n; i++) {
    final lp = await GymService.generateLeader(types[rnd.nextInt(types.length)]);
    final lw = await GymService.generateLeader(types[rnd.nextInt(types.length)], wild: true, statPoints: kWildStatPoints);
    final a = _fighter('a', lp, kBaseHp);
    final b = _fighter('b', lw, kWildHp);
    final superEffective = ((lp['Debolezze'] as List?) ?? const []).map((e) => '$e'.toLowerCase()).contains('${lw['typePrim']}'.toLowerCase());
    final d = <String, dynamic>{'turn_number': 0, 'status': 'in_progress', 'playerA': a, 'playerB': b};
    String status = 'in_progress';
    for (var t = 1; t <= 200 && status == 'in_progress'; t++) {
      for (final k in ['playerA', 'playerB']) {
        final p = d[k] as Map<String, dynamic>;
        final dec = BattleService.npcDecision(p, rnd: rnd, distance: battleDistance(d));
        p['last_action'] = dec.action;
        p['last_move_used'] = dec.move;
        p['dodge_move'] = dec.dodgeMove;
      }
      final r = BattleService.computeTurn(d, rnd: rnd);
      _apply(d, r.updates);
      status = r.status;
    }
    final won = status == 'playerA_win';
    final lost = kBaseHp - ((d['playerA'] as Map)['current_hp'] as num).toInt();
    final ok = won && lost <= kBaseHp ~/ 2;
    if (won) {
      wins++;
      lostSum += lost;
    }
    if (ok) halfOk++;
    if (superEffective) {
      se++;
    } else {
      nNoSe++;
      if (won) winsNoSe++;
      if (ok) halfOkNoSe++;
    }
  }
  return {
    'vittorie%': wins * 100 / n,
    'PS persi medi (vincendo)': wins == 0 ? 0 : lostSum / wins,
    'vince perdendo ≤ metà PS %': halfOk * 100 / n,
    'selvatici superefficaci %': se * 100 / n,
    'senza superefficace: vittorie%': winsNoSe * 100 / nNoSe,
    'senza superefficace: ≤ metà PS %': halfOkNoSe * 100 / nNoSe,
  };
}

void main() {
  test('selvatici: un giocatore medio li batte perdendo al massimo metà dei PS', () async {
    final s = await wildStats();
    // ignore: avoid_print
    print('Selvatici: ${s.entries.map((e) => '${e.key} = ${e.value.toStringAsFixed(1)}').join(', ')}');
    expect(s['vittorie%']!, greaterThan(50));
  });

  test('durata media delle lotte: 40 PS contro 30 PS', () async {
    final t40 = await averageTurns(40);
    final t30 = await averageTurns(30);
    final t30b = await averageTurns(30, boost: true);
    // ignore: avoid_print
    print('Turni medi: 40 PS = ${t40.toStringAsFixed(1)}, 30 PS = ${t30.toStringAsFixed(1)} '
        '(${((1 - t30 / t40) * 100).toStringAsFixed(0)}% più corte), 30 PS con boost = ${t30b.toStringAsFixed(1)} '
        '(${((1 - t30b / t40) * 100).toStringAsFixed(0)}% più corte)');
    expect(t30, lessThan(t40));
  });
}
