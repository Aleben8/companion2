import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:companion2/abilities.dart';
import 'package:companion2/constants.dart';
import 'package:companion2/families.dart';
import 'package:companion2/gyms.dart';
import 'package:companion2/services/battle_service.dart';
import 'package:companion2/services/gym_service.dart';
import 'package:companion2/services/tournament_service.dart';
import 'package:companion2/table/tournament.dart';
import 'package:companion2/widgets/game_manual.dart';
import 'package:companion2/widgets/tournament_view.dart';
import 'package:flutter_test/flutter_test.dart';

const _types = ['Fuoco', 'Acqua', 'Erba'];

Map<String, dynamic> _start(int n, int seed) =>
    newTournament([for (var i = 0; i < n; i++) 'p$i'], id: 1, gymTypes: _types, rnd: Random(seed));

/// Chiude tutte le lotte dell'incontro in corso con un vincitore a caso.
Map<String, dynamic> _playAll(Map<String, dynamic> t, Random rnd) {
  for (var i = 0; i < tourMatches(t).length; i++) {
    final m = tourMatches(t)[i];
    if (matchDone(m)) continue;
    final f = fightersOf(m);
    final w = f.length == 1 ? (rnd.nextBool() ? f[0] : kTourNpc) : f[rnd.nextInt(2)];
    t = recordTourResult(t, i, winner: w, hpPct: 1 + rnd.nextInt(100))!;
  }
  return t;
}

/// Applica gli aggiornamenti di computeTurn allo stato in memoria.
void _apply(Map<String, dynamic> d, Map<String, dynamic> u) => u.forEach((k, v) {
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

Future<(String, Map<String, dynamic>, Map<String, Map<String, dynamic>>)> _pk(String type) async {
  final l = await GymService.generateLeader(type);
  return (
    '${l['pokemon']}',
    <String, dynamic>{...l, 'PkmTypePrim': type},
    {for (final e in (l['moves'] as Map).entries) '${e.key}': Map<String, dynamic>.from(e.value as Map)},
  );
}

/// Una lotta del Torneo giocata come i capipalestra. [abA], [abB]: usano la loro abilità (e gli strumenti, quando serve).
Future<({bool aWins, int turns, bool limit})> _fight(String ta, String tb, Random rnd,
    {bool abA = true, bool abB = true, bool items = true}) async {
  final t = newTournament(['a', 'b', 'c', 'd'], id: 1, gymTypes: _types, rnd: rnd);
  final m = {'round': 1, 'a': 'a', 'b': 'b', 'pre': {'a': abA, 'b': abB}};
  final data = {'a': await _pk(ta), 'b': await _pk(tb)};
  final d = TournamentService.tourBattle(t, m, data);
  for (final k in ['playerA', 'playerB']) {
    (d[k] as Map)['ai'] = kTypeProfiles[k == 'playerA' ? ta : tb] == null
        ? null
        : {'defense': kTypeProfiles[k == 'playerA' ? ta : tb]!.defenseChance, 'dodge': kTypeProfiles[k == 'playerA' ? ta : tb]!.dodgeChance};
    // chi non usa l'abilità non ha nemmeno la passiva
    if (!(k == 'playerA' ? abA : abB)) {
      (d[k] as Map)['mods'] = <String>[];
      (d[k] as Map)['battle_abilities'] = <String>[];
    }
    if (items) (d[k] as Map)['candy'] = false;
  }
  for (var turn = 1;; turn++) {
    for (final k in ['playerA', 'playerB']) {
      final p = d[k] as Map<String, dynamic>;
      final hp = p['current_hp'] as int, mx = p['max_hp'] as int;
      final during = [for (final x in (p['battle_abilities'] as List)) '$x'].where((x) => !((p['abilities_used'] as List?) ?? const []).contains(x)).firstOrNull;
      final bag = p['bag'] as Map<String, dynamic>;
      if (during != null && mx - hp >= 10 && hp <= mx * 0.6) {
        p['last_action'] = 'ability';
        p['last_ability'] = during;
        continue;
      }
      if (items && (bag['pozione'] as int) > 0 && hp <= mx * 0.35 && rnd.nextDouble() < 0.34) {
        bag['pozione'] = (bag['pozione'] as int) - 1;
        p['last_action'] = 'item';
        p['last_item'] = 'pozione';
        continue;
      }
      final dec = BattleService.npcDecision(p, rnd: rnd, distance: battleDistance(d));
      p['last_action'] = dec.action;
      p['last_move_used'] = dec.move;
      p['dodge_move'] = dec.dodgeMove;
      if (dec.move != null && p['used_boost'] != true) {
        final dmg = ((p['moveset_data'] as Map)[dec.move] as Map)['Dmg'] as num;
        p['boost'] = (p['current_energies'] as num) >= energyCostForDmg(dmg.toInt()) * kBoostCostFactor;
      }
    }
    final r = BattleService.computeTurn(d, rnd: rnd);
    _apply(d, r.updates);
    if (r.status != 'in_progress') {
      expect(r.status, isNot('draw'));
      final a = d['playerA'] as Map, b = d['playerB'] as Map;
      return (aWins: r.winnerUid == 'a', turns: turn, limit: (a['current_hp'] as int) > 0 && (b['current_hp'] as int) > 0);
    }
    expect(turn, lessThan(kTourTurnLimit));
  }
}

void main() {
  test('abbinamenti da 4 a 16: tutti lottano, nessuna rivincita, il capopalestra mai due volte alla stessa persona', () {
    for (var n = kTourMinPlayers; n <= kTourMaxPlayers; n++) {
      for (var seed = 0; seed < (n > 13 ? 6 : 20); seed++) {
        final rnd = Random(seed);
        var t = _start(n, seed);
        final met = <String>{};
        final npc = <String>{};
        for (var round = 1; round <= kTourRounds; round++) {
          final ms = currentMatches(t);
          final all = [for (final m in ms) ...fightersOf(m)];
          expect(all.toSet().length, n, reason: 'n=$n incontro $round');
          expect(all.length, n);
          expect(ms.where((m) => m['npc'] != null).length, n.isOdd ? 1 : 0);
          for (final m in ms) {
            if (m['b'] == null) {
              expect(npc.add('${m['a']}'), isTrue);
            } else {
              expect(met.add(([m['a'], m['b']]..sort()).join('|')), isTrue, reason: 'rivincita n=$n seed=$seed $m');
            }
          }
          expect(nextTourRound(t, gymTypes: _types, rnd: rnd), isNull); // le lotte non sono finite
          t = nextTourRound(_playAll(t, rnd), gymTypes: _types, rnd: rnd)!;
        }
        expect(t['status'], 'final');
        final top = tourRanking(t).take(2).toSet();
        expect(fightersOf(currentMatches(t).single).toSet(), top);
      }
    }
  });

  test('si abbina chi ha le stesse vittorie', () {
    var t = _start(8, 3);
    t = nextTourRound(_playAll(t, Random(1)), gymTypes: _types, rnd: Random(2))!;
    for (final m in currentMatches(t)) {
      expect(tourPlayer(t, m['a'] as String)['wins'], tourPlayer(t, m['b'] as String)['wins']);
    }
  });

  test('il risultato si scrive una volta sola; la % di PS e le vittorie contano per la classifica', () {
    final t = _start(4, 1);
    final m = tourMatches(t)[0];
    final t1 = recordTourResult(t, 0, winner: m['a'] as String, hpPct: 40, status: {
      m['b'] as String: {'type': 'slow', 'remaining_turns': 2, 'fresh': true},
      m['a'] as String: null,
    })!;
    expect(recordTourResult(t1, 0, winner: m['b'] as String, hpPct: 99), isNull);
    expect(tourPlayer(t1, m['a'] as String)['wins'], 1);
    expect(tourPlayer(t1, m['b'] as String)['status'], {'type': 'slow', 'remaining_turns': 2});
    final m2 = tourMatches(t)[1];
    final t2 = recordTourResult(t1, 1, winner: m2['b'] as String, hpPct: 70)!;
    expect(tourRanking(t2).take(2), [m2['b'], m['a']]);
    expect(tourPlayer(t, m['a'] as String)['wins'], 0); // il documento letto non cambia
  });

  test('finale, podio e pronostico: chi indovina vale una vittoria in più solo per il terzo posto', () {
    Map<String, dynamic> p(int wins, int pct, double lot) => {'wins': wins, 'pct': [pct], 'lot': lot, 'left': false};
    final t = <String, dynamic>{
      'status': 'final',
      'round': 4,
      'players': {'a': p(3, 90, .1), 'b': p(2, 80, .2), 'c': p(2, 50, .3), 'd': p(1, 60, .4), 'e': p(1, 60, .5)},
      'matches': [
        {'round': 4, 'final': true, 'a': 'a', 'b': 'b', 'battleId': 'x'},
      ],
      'predictions': {'c': 'a', 'd': 'b', 'e': 'b'},
    };
    final end = recordTourResult(t, 0, winner: 'b', hpPct: 30)!;
    expect(end['status'], 'done');
    // e ha 1+1 = 2 vittorie come c, ma una % di PS più alta; d pareggia con e e perde il sorteggio
    expect(end['podium'], ['b', 'a', 'e', 'c', 'd']);
    expect(tourPlayer(end, 'b')['wins'], 2); // la finale non aggiunge vittorie
    final wrong = recordTourResult(t, 0, winner: 'a', hpPct: 30)!;
    expect(wrong['podium'], ['a', 'b', 'c', 'e', 'd']);
  });

  test('chi va via: vince l’avversario con il 50%; un finalista lascia il posto al terzo; chi arriva entra dopo', () {
    var t = _start(5, 4);
    final m = tourMatches(t).firstWhere((m) => m['b'] != null);
    t = leaveTour(t, m['b'] as String);
    expect(tourPlayer(t, m['a'] as String)['wins'], 1);
    expect(tourPlayer(t, m['a'] as String)['pct'], [kTourWalkoverPct]);
    t = _playAll(t, Random(1));
    t = nextTourRound(t, arrivals: ['nuovo', 'p0'], gymTypes: _types, rnd: Random(5))!;
    expect(tourPlayer(t, 'nuovo')['wins'], 0);
    expect(tourPlayer(t, 'nuovo')['from'], 2);
    expect(myMatchIndex(t, m['b'] as String), -1);
    // torna: rientra dal prossimo incontro
    t = returnToTour(t, m['b'] as String);
    expect(myMatchIndex(t, m['b'] as String), -1);
    t = nextTourRound(_playAll(t, Random(2)), gymTypes: _types, rnd: Random(5))!;
    expect(myMatchIndex(t, m['b'] as String), greaterThanOrEqualTo(0));
    t = nextTourRound(_playAll(t, Random(3)), gymTypes: _types, rnd: Random(5))!;
    expect(t['status'], 'final');
    final order = tourRanking(t);
    (t['predictions'] as Map)[order[2]] = order[0];
    t = leaveTour(t, order[0]);
    expect(fightersOf(currentMatches(t).single).toSet(), {order[1], order[2]});
    expect(t['predictions'], isEmpty);
    // a finale cominciata vince l'altro
    final run = copyTour(t);
    ((run['matches'] as List).last as Map)['battleId'] = 'x';
    final end = leaveTour(run, order[1]);
    expect(end['status'], 'done');
    expect((end['podium'] as List).first, order[2]);
  });

  test('limite dei turni e doppio KO: c’è sempre un vincitore', () {
    Map<String, dynamic> p(String uid, int hp, int max, {Map? stato}) => {
          'uid': uid,
          'pokemon_name': uid,
          'current_hp': hp,
          'max_hp': max,
          'current_energies': 15,
          'max_energies': 15,
          'last_action': 'defense',
          'moveset_data': const {},
          if (stato != null) 'stato': stato,
        };
    ({Map<String, dynamic> updates, String? winnerUid, String status}) turn(int n, Map a, Map b, int seed) =>
        BattleService.computeTurn({'tournament': true, 'turn_number': n, 'playerA': a, 'playerB': b}, rnd: Random(seed));
    // 15/30 (50%) contro 14/26 (54%): vince la percentuale, non i PS
    expect(turn(kTourTurnLimit - 1, p('a', 15, 30), p('b', 14, 26), 1).winnerUid, 'b');
    expect(turn(kTourTurnLimit - 2, p('a', 15, 30), p('b', 14, 26), 1).status, 'in_progress');
    final won = <String?>{};
    final dot = {'type': 'dot', 'damage_per_turn': 5, 'remaining_turns': 2};
    for (var s = 0; s < 30; s++) {
      won.add(turn(kTourTurnLimit - 1, p('a', 10, 30), p('b', 10, 30), s).winnerUid);
      final ko = turn(3, p('a', 2, 30, stato: dot), p('b', 2, 30, stato: dot), s);
      expect(ko.status, isNot('draw'));
      expect(ko.winnerUid, isNotNull);
    }
    expect(won, {'a', 'b'});
    // fuori dal Torneo il doppio KO resta un pareggio
    expect(BattleService.computeTurn({'turn_number': 3, 'playerA': p('a', 2, 30, stato: dot), 'playerB': p('b', 2, 30, stato: dot)}).status, 'draw');
  });

  test('si comincia con PS ed energie pieni, senza i bonus dell’Avventura; restano borsa, abilità usata e status', () {
    final pk = {
      'PkmTypePrim': 'Acqua', 'Atk': 5, 'Def': 6, 'currentHp': 3, 'currentEnergy': 1, //
      'currentStatus': {'type': 'dot', 'damage_per_turn': 2, 'remaining_turns': 2}, 'gameStatBonus': {'Atk': 4},
      'abilities': [Ab.pioggia],
    };
    final before = '$pk';
    final player = newTourPlayer(1, Random(1));
    final c = BattleService.tourCombatant('u', 'Pk', pk, const {}, player);
    expect(c['current_hp'], c['max_hp']);
    expect(c['current_energies'], kBaseEnergy);
    expect(c['stato'], isNull);
    expect(c['Atk'], 5);
    expect(c['battle_abilities'], [Ab.idratazione]);
    expect(c['bag'], {'pozione': 2, 'elisir': 1, 'antidoto': 1, 'caramella': 1});
    final later = BattleService.tourCombatant('u', 'Pk', pk, const {}, {
      ...player, 'abilityUsed': true, 'items': {'pozione': 0}, 'status': {'type': 'slow', 'remaining_turns': 1},
    });
    expect(later['battle_abilities'], isEmpty);
    expect(later['bag'], {'pozione': 0});
    expect((later['stato'] as Map)['type'], 'slow');
    expect('$pk', before); // il personaggio dell'Avventura non cambia
  });

  test('un’abilità di lotta per famiglia; Ibernazione +5 e Sintesi solo PS', () {
    expect(kTourAbility.length, kFamilies.length);
    for (final e in kTourAbility.values) {
      expect(abilityDef(e.$1), isNotNull);
      expect(tourAbilityText(e.$1), isNotEmpty);
    }
    int heal(String key) {
      final r = BattleService.computeTurn({
        'tournament': true, 'turn_number': 1,
        'playerA': {'uid': 'a', 'pokemon_name': 'a', 'current_hp': 5, 'max_hp': 30, 'current_energies': 5, 'max_energies': 15, 'last_action': 'ability', 'last_ability': key, 'battle_abilities': [key], 'mods': <String>[]},
        'playerB': {'uid': 'b', 'pokemon_name': 'b', 'current_hp': 30, 'max_hp': 30, 'current_energies': 5, 'max_energies': 15, 'last_action': 'defense'},
      });
      expect(r.updates['playerA.current_energies'], 5);
      return (r.updates['playerA.current_hp'] as int) - 5;
    }

    expect(heal(Ab.ibernazione), kTourHibernateHp);
    expect(heal(Ab.sintesi), kSynthesisHp);
  });

  test('tabellone e manuale: testi del Torneo', () {
    var t = _start(5, 1);
    expect(missingFights(t), 'Mancano 3 lotte');
    expect(tourRoundLabel(2), 'Incontro 2 di 3');
    expect(tourRoundLabel(4), 'Finale');
    final i = tourMatches(t).indexWhere((m) => m['npc'] != null);
    final me = tourMatches(t)[i]['a'] as String;
    expect(matchResult(tourMatches(t)[i], me), 'Da cominciare');
    expect(tourSide(tourMatches(t)[i], 'b', me), startsWith('Capopalestra di tipo '));
    expect(matchResult(tourMatches(recordTourResult(t, i, winner: kTourNpc, hpPct: 30)!)[i], me), 'Vince il capopalestra (30% PS)');
    expect(matchResult(tourMatches(recordTourResult(t, i, winner: me, hpPct: 30)!)[i], me), 'Vinci tu (30% PS)');
    t = _playAll(t, Random(1));
    expect(missingFights(t), '');
    final manual = [for (final s in manualFor({'gameType': kGameTournament})) s.$2.join('\n')].join('\n');
    expect(manual, contains('2 Pozione di cura'));
    for (final w in ['Gazzetta', 'Consiglio', 'emporio', 'Trova e sconfiggi']) {
      expect(manual, isNot(contains(w)));
    }
  });

  Future<Map<String, Map<String, dynamic>>> rivals(Random rnd) async {
    final types = kTypeProfiles.keys.toList()..shuffle(rnd);
    return {
      for (var i = 0; i < kTourSoloRivals; i++)
        'R$i': (await GymService.generateLeader(types[i], statPoints: kStatPointsTotal))..['trainer'] = 'R$i',
    };
  }

  test('in solitario: 8 in gara, la app gioca le lotte tra rivali, tu lotti a ogni incontro contro rivali diversi', () async {
    var cpuFinals = 0, wins = 0, fights = 0;
    for (var seed = 0; seed < 40; seed++) {
      final rnd = Random(seed);
      var t = TournamentService.playCpuMatches(
          newTournament(['io'], id: 1, gymTypes: _types, rnd: rnd, cpus: await rivals(rnd)), rnd: rnd);
      expect(tourActive(t).length, 8);
      expect(isSoloTour(t), isTrue);
      final met = <String>{};
      for (var r = 1; r <= kTourRounds; r++) {
        final ms = currentMatches(t);
        expect(ms.length, 4);
        expect(ms.where((m) => m['npc'] != null), isEmpty);
        final i = myMatchIndex(t, 'io');
        final m = tourMatches(t)[i];
        expect(m['a'], 'io'); // il motore vuole la persona in playerA
        expect(met.add(m['b'] as String), isTrue);
        expect(ms.where((x) => !matchDone(x)).length, 1); // manca solo la mia
        expect(allReady(m), isFalse);
        expect(matchResult(m, 'io'), 'Da cominciare');
        expect(allReady({...m, 'ready': {'io': true}}), isTrue); // il rivale è sempre pronto
        expect(nextTourRound(t, gymTypes: _types), isNull);
        // la lotta, giocata come i capipalestra
        final pk = await _pk(_types[rnd.nextInt(3)]);
        final b = TournamentService.tourBattle(t, m, {'io': pk}, leader: tourCpu(t, m['b'] as String));
        expect(b['npc'], isTrue);
        expect(b['gymName'], m['b']);
        expect(((b['playerB'] as Map)['uid'] as String).startsWith('gym:'), isTrue);
        final (won, pct) = TournamentService.cpuFight(pk.$2, tourCpu(t, m['b'] as String)!, rnd: rnd);
        expect(pct, inInclusiveRange(0, 100));
        fights++;
        if (won) wins++;
        t = recordTourResult(t, i, winner: won ? 'io' : m['b'] as String, hpPct: pct)!;
        t = nextTourRound(t, arrivals: ['tardi'], gymTypes: _types, rnd: rnd)!;
        expect((t['players'] as Map).containsKey('tardi'), isFalse);
        t = TournamentService.playCpuMatches(t, rnd: rnd);
      }
      expect(t['status'], 'final');
      final f = currentMatches(t).single;
      if (cpuOnly(f)) {
        cpuFinals++;
        expect(matchDone(f), isFalse); // prima c'è il pronostico
        t = TournamentService.playCpuMatches(t, last: true, rnd: rnd);
      } else {
        expect(f['a'], 'io');
        t = recordTourResult(t, myMatchIndex(t, 'io'), winner: 'io', hpPct: 40)!;
      }
      expect(t['status'], 'done');
      expect((t['podium'] as List).toSet().length, 8);
    }
    expect(cpuFinals, inExclusiveRange(0, 40));
    // ignore: avoid_print
    print('Solitario: $wins vittorie su $fights scegliendo le mosse a caso, senza strumenti né abilità');
  });

  test('in solitario: se la persona va via il rivale vince e il torneo può finire lo stesso', () async {
    final rnd = Random(3);
    var t = TournamentService.playCpuMatches(
        newTournament(['io'], id: 1, gymTypes: _types, rnd: rnd, cpus: await rivals(rnd)), rnd: rnd);
    final opp = tourMatches(t)[myMatchIndex(t, 'io')]['b'] as String;
    t = leaveTour(t, 'io');
    expect(tourPlayer(t, opp)['wins'], 1);
    while (t['status'] != 'done') {
      expect(currentMatches(t).where((m) => m['npc'] != null), isEmpty);
      t = TournamentService.playCpuMatches(t, last: true, rnd: rnd);
      if (t['status'] != 'done') t = nextTourRound(t, gymTypes: _types, rnd: rnd)!;
    }
    expect((t['podium'] as List).last, 'io');
    // finalista che va via prima della finale: il suo posto lo prende un rivale
    var u = newTournament(['io'], id: 1, gymTypes: _types, rnd: rnd, cpus: await rivals(rnd));
    for (var r = 1; r <= kTourRounds; r++) {
      u = recordTourResult(u, myMatchIndex(u, 'io'), winner: 'io', hpPct: 100)!;
      u = nextTourRound(TournamentService.playCpuMatches(u, rnd: rnd), gymTypes: _types, rnd: rnd)!;
    }
    expect(humansOf(currentMatches(u).single), ['io']);
    expect(cpuOnly(currentMatches(leaveTour(u, 'io')).single), isTrue);
  });

  test('simulazione: durata delle lotte e lotte che arrivano al limite', () async {
    final rnd = Random(5);
    final types = kTypeProfiles.keys.toList();
    var turns = 0, limit = 0;
    const n = 1500;
    for (var i = 0; i < n; i++) {
      final f = await _fight(types[rnd.nextInt(types.length)], types[rnd.nextInt(types.length)], rnd);
      turns += f.turns;
      if (f.limit) limit++;
    }
    // ignore: avoid_print
    print('Torneo: ${(turns / n).toStringAsFixed(1)} turni in media, ${(limit * 100 / n).toStringAsFixed(1)}% al limite');
  });

  test('simulazione: vittorie per famiglia', () async {
    final rnd = Random(9);
    final types = kTypeProfiles.keys.toList();
    const n = 700;
    for (final f in kFamilies) {
      final mine = [for (final t in types) if (familyOfType(t)?.key == f.key) t];
      var w = 0, wNo = 0;
      for (var i = 0; i < n; i++) {
        final opp = types[rnd.nextInt(types.length)];
        if ((await _fight(mine[rnd.nextInt(mine.length)], opp, rnd)).aWins) w++;
        if ((await _fight(mine[rnd.nextInt(mine.length)], opp, rnd, abA: false)).aWins) wNo++;
      }
      // ignore: avoid_print
      print('${f.name.padRight(9)} ${(w * 100 / n).toStringAsFixed(0)}% con ${abilityDef(kTourAbility[f.key]!.$1)!.name}, '
          '${(wNo * 100 / n).toStringAsFixed(0)}% senza');
    }
  });
}
