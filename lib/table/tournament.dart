/// Torneo (torneo-app.md): partita di sole lotte al tavolo. Regole pure, senza Firestore: i documenti sono mappe.
///
/// `Party/{codice}/tournament/current`:
///  - `id` (istante d'avvio), `status` ('round' | 'final' | 'done'), `round` (1..[kTourRounds], poi la finale);
///  - `players` {uid: {wins, pct: [% di PS rimasti nelle lotte vinte], from (incontro d'ingresso), left, items
///    {strumento: n}, abilityUsed, status (status alterato che si porta dietro), npc (ha già affrontato il
///    capopalestra), lot (spareggio, tirato una volta sola)}};
///  - `matches` [{round, final, a, b (null = capopalestra), npc (tipo del capopalestra), ready {uid: true},
///    pre {uid: true} (abilità "prima della lotta"), battleId, winner (uid | [kTourNpc]), hpPct, void}];
///  - in solitario `players.{nome}.cpu` = il rivale (come un capopalestra) e `matches[].cpu` = chi dei due è un rivale;
///  - `predictions` {uid: finalista}, `podium` [uid, ...].
library;

import 'dart:math';

import '../abilities.dart';
import '../families.dart';
import '../items.dart';

// ---- valori da tarare ----
const int kTourMinPlayers = 4;
const int kTourMaxPlayers = 16;
const int kTourSoloRivals = 7; // in solitario: rivali guidati dalla app (in tutto 8, così nessuno resta fuori)
const int kTourRounds = 3; // incontri prima della finale
const int kTourTurnLimit = 20; // dopo questo turno vince chi ha la % di PS più alta
const int kTourWalkoverPct = 50; // % di PS di chi vince perché l'avversario va via
const int kTourHibernateHp = 5; // Ibernazione nel Torneo: solo questi PS
const Map<ItemId, int> kTourBag = {
  ItemId.pozione: 2,
  ItemId.elisir: 1,
  ItemId.antidoto: 1,
  ItemId.caramella: 1,
};

const String kTourNpc = 'npc'; // il vincitore è il capopalestra

const String kGameAdventure = 'avventura';
const String kGameTournament = 'torneo';

/// La partita del tavolo è un Torneo? (`state.gameType`, manca = Avventura)
bool isTournament(Map<String, dynamic>? st) => st?['gameType'] == kGameTournament;

// ---- abilità ---------------------------------------------------------------------

/// Quando si usa l'abilità del Torneo: sempre attiva, prima della lotta ("Sono pronto") o in lotta (prende il turno).
enum TourAbilityWhen { always, before, during }

/// Un'abilità di lotta per famiglia. Le attive si usano una volta in tutto il torneo.
const Map<String, (String, TourAbilityWhen)> kTourAbility = {
  Fam.fiamma: (Ab.ardore, TourAbilityWhen.before),
  Fam.marea: (Ab.idratazione, TourAbilityWhen.during),
  Fam.gelo: (Ab.ibernazione, TourAbilityWhen.during),
  Fam.natura: (Ab.sintesi, TourAbilityWhen.during),
  Fam.terra: (Ab.corazza, TourAbilityWhen.always),
  Fam.tempesta: (Ab.riflessi, TourAbilityWhen.before),
  Fam.acciaio: (Ab.rinforzo, TourAbilityWhen.before),
  Fam.arcano: (Ab.auraDrago, TourAbilityWhen.before),
  Fam.spirito: (Ab.incanto, TourAbilityWhen.before),
  Fam.notte: (Ab.secrezione, TourAbilityWhen.before),
  Fam.comune: (Ab.pugnoDiFerro, TourAbilityWhen.before),
};

/// L'abilità del Torneo di un Pokémon: quella della famiglia del suo tipo principale.
(String, TourAbilityWhen) tourAbilityOf(String? type) =>
    kTourAbility[familyOfType(type)?.key] ?? kTourAbility[Fam.comune]!;

/// Cosa fa nel Torneo.
String tourAbilityText(String key) => switch (key) {
      Ab.ardore => 'Per tutta la lotta le tue mosse Fuoco fanno +$kArdorFireBonus danno.',
      Ab.idratazione => 'Recuperi $kHydrateHp PS e togli gli status alterati.',
      Ab.ibernazione => 'Recuperi $kTourHibernateHp PS.',
      Ab.sintesi => 'Recuperi $kSynthesisHp PS.',
      Ab.corazza => 'Sempre attiva: Difesa ti dà $kArmorDefenseEnergy energie in più.',
      Ab.riflessi => 'La tua prima Schiva riesce anche contro un attacco imbloccabile.',
      Ab.rinforzo => 'Il primo colpo che subisci è dimezzato anche senza Difesa.',
      Ab.auraDrago => 'L’avversario parte con $kDragonAuraMalus energie in meno.',
      Ab.incanto => 'Il primo status alterato che ricevi torna all’avversario.',
      Ab.secrezione => 'Il tuo primo attacco a segno avvelena sempre.',
      Ab.pugnoDiFerro => 'Il tuo primo attacco a segno conta almeno come Forte.',
      _ => abilityDef(key)?.text ?? '',
    };

// ---- giocatori e classifica ---------------------------------------------------------

int _n(dynamic v) => v is num ? v.toInt() : 0;
Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

/// Copia profonda di giocatori e lotte: le funzioni qui sotto non toccano il documento letto.
Map<String, dynamic> copyTour(Map<String, dynamic> t) => {
      ...t,
      'players': {for (final e in _map(t['players']).entries) e.key: _map(e.value)},
      'matches': [
        for (final m in (t['matches'] as List? ?? const []))
          {..._map(m), 'ready': _map((m as Map)['ready']), 'pre': _map(m['pre'])},
      ],
      'predictions': _map(t['predictions']),
    };

Map<String, dynamic> newTourPlayer(int round, Random rnd) => {
      'wins': 0,
      'pct': <int>[],
      'from': round,
      'left': false,
      'items': {for (final e in kTourBag.entries) e.key.name: e.value},
      'abilityUsed': false,
      'npc': false,
      'lot': rnd.nextDouble(),
    };

Map<String, dynamic> tourPlayer(Map<String, dynamic> t, String uid) => _map((t['players'] as Map?)?[uid]);
List<Map<String, dynamic>> tourMatches(Map<String, dynamic> t) => [for (final m in (t['matches'] as List? ?? const [])) _map(m)];

/// Chi è ancora nel torneo.
List<String> tourActive(Map<String, dynamic> t) =>
    [for (final e in _map(t['players']).entries) if ((e.value as Map)['left'] != true) e.key];

/// Classifica: vittorie (più [bonus]), poi somma delle % di PS nelle lotte vinte, poi il sorteggio salvato. Chi è
/// andato via in fondo.
List<String> tourRanking(Map<String, dynamic> t, {Map<String, int> bonus = const {}}) {
  final p = {for (final e in _map(t['players']).entries) e.key: _map(e.value)};
  int pct(String u) => ((p[u]!['pct'] as List?) ?? const []).fold<int>(0, (s, x) => s + _n(x));
  return p.keys.toList()
    ..sort((a, b) {
      final la = p[a]!['left'] == true, lb = p[b]!['left'] == true;
      if (la != lb) return la ? 1 : -1;
      var c = (_n(p[b]!['wins']) + (bonus[b] ?? 0)).compareTo(_n(p[a]!['wins']) + (bonus[a] ?? 0));
      if (c != 0) return c;
      c = pct(b).compareTo(pct(a));
      if (c != 0) return c;
      c = ((p[b]!['lot'] as num?) ?? 0).compareTo((p[a]!['lot'] as num?) ?? 0);
      return c != 0 ? c : a.compareTo(b);
    });
}

// ---- lotte ------------------------------------------------------------------------

bool matchDone(Map m) => m['winner'] != null || m['void'] == true;

/// Le lotte dell'incontro in corso (o la finale).
List<Map<String, dynamic>> currentMatches(Map<String, dynamic> t) =>
    [for (final m in tourMatches(t)) if (_n(m['round']) == _n(t['round'])) m];

bool roundDone(Map<String, dynamic> t) => currentMatches(t).every(matchDone);

/// L'indice (in `matches`) della lotta di [uid] nell'incontro in corso (−1 se non ne ha).
int myMatchIndex(Map<String, dynamic> t, String uid) {
  final ms = tourMatches(t);
  return ms.indexWhere((m) => _n(m['round']) == _n(t['round']) && (m['a'] == uid || m['b'] == uid));
}

String? opponentIn(Map m, String uid) => m['a'] == uid ? m['b'] as String? : m['a'] as String?;

/// Le persone della lotta che devono dire "Sono pronto".
List<String> fightersOf(Map m) => [for (final k in ['a', 'b']) if (m[k] is String) m[k] as String];
bool allReady(Map m) => humansOf(m).every((u) => (m['ready'] as Map?)?[u] == true);

// ---- in solitario: i rivali guidati dalla app

/// Il rivale [uid] (Pokémon, statistiche e mosse, come un capopalestra), null se è una persona.
Map<String, dynamic>? tourCpu(Map<String, dynamic> t, String? uid) {
  final c = uid == null ? null : tourPlayer(t, uid)['cpu'];
  return c is Map ? Map<String, dynamic>.from(c) : null;
}

/// È un torneo in solitario?
bool isSoloTour(Map<String, dynamic> t) => _map(t['players']).keys.any((u) => tourCpu(t, u) != null);

/// Le persone della lotta (senza i rivali).
List<String> humansOf(Map m) => [for (final u in fightersOf(m)) if ((m['cpu'] as List?)?.contains(u) != true) u];

/// Una lotta tra due rivali: la gioca la app da sola.
bool cpuOnly(Map m) => m['b'] is String && humansOf(m).isEmpty;

/// Una lotta nuova. Contro un rivale la persona sta sempre in `a`.
Map<String, dynamic> _newMatch(Map<String, dynamic> t, int round, String a, String? b, {String? npc, bool last = false}) {
  if (b != null && tourCpu(t, a) != null && tourCpu(t, b) == null) (a, b) = (b, a);
  final cpu = [for (final u in [a, if (b != null) b]) if (tourCpu(t, u) != null) u];
  return {
    'round': round,
    if (last) 'final': true,
    'a': a,
    'b': b,
    if (npc != null) 'npc': npc,
    if (cpu.isNotEmpty) 'cpu': cpu,
    'ready': <String, bool>{},
    'pre': <String, bool>{},
  };
}

Set<String> _met(List<Map<String, dynamic>> matches) => {
      for (final m in matches)
        if (m['a'] is String && m['b'] is String) ([m['a'] as String, m['b'] as String]..sort()).join('|'),
    };

/// Abbinamento di costo minimo tra [uids] (pari): prima niente rivincite, poi vittorie più vicine, poi a caso.
({List<(String, String)> pairs, int rematches}) _bestPairs(
    List<String> uids, int Function(String) wins, Set<String> met, Random rnd) {
  final n = uids.length;
  if (n == 0) return (pairs: const [], rematches: 0);
  bool again(int i, int j) => met.contains(([uids[i], uids[j]]..sort()).join('|'));
  final cost = List.generate(n, (i) => List<double>.filled(n, 0));
  for (var i = 0; i < n; i++) {
    for (var j = i + 1; j < n; j++) {
      final d = wins(uids[i]) - wins(uids[j]);
      cost[i][j] = (again(i, j) ? 100000 : 0) + d * d * 100 + rnd.nextDouble();
    }
  }
  final best = List<double>.filled(1 << n, double.infinity);
  final pick = List<int>.filled(1 << n, 0);
  best[0] = 0;
  for (var mask = 1; mask < (1 << n); mask++) {
    var i = 0;
    while (mask & (1 << i) == 0) {
      i++;
    }
    for (var j = i + 1; j < n; j++) {
      if (mask & (1 << j) == 0) continue;
      final c = best[mask ^ (1 << i) ^ (1 << j)] + cost[i][j];
      if (c < best[mask]) {
        best[mask] = c;
        pick[mask] = j;
      }
    }
  }
  final out = <(String, String)>[];
  var rem = 0;
  for (var mask = (1 << n) - 1; mask != 0;) {
    var i = 0;
    while (mask & (1 << i) == 0) {
      i++;
    }
    final j = pick[mask];
    out.add((uids[i], uids[j]));
    if (again(i, j)) rem++;
    mask ^= (1 << i) ^ (1 << j);
  }
  return (pairs: out, rematches: rem);
}

/// Le lotte dell'incontro [round]. Se i giocatori sono dispari uno affronta un capopalestra di tipo a caso: chi ha meno
/// vittorie tra chi non l'ha ancora affrontato. Mai due volte la stessa coppia, se si può evitare.
List<Map<String, dynamic>> drawRound(Map<String, dynamic> t, int round, {required List<String> gymTypes, Random? rnd}) {
  final r = rnd ?? Random();
  final active = tourActive(t)..shuffle(r);
  int wins(String u) => _n(tourPlayer(t, u)['wins']);
  final met = _met(tourMatches(t));
  List<Map<String, dynamic>> pairs(List<(String, String)> l) => [for (final p in l) _newMatch(t, round, p.$1, p.$2)];
  // in solitario, se la persona è andata via: i rivali dispari, uno salta l'incontro
  if (active.length.isOdd && isSoloTour(t)) active.removeAt(active.lastIndexWhere((u) => tourCpu(t, u) != null));
  if (active.length.isEven) return pairs(_bestPairs(active, wins, met, r).pairs);
  final fresh = [for (final u in active) if (tourPlayer(t, u)['npc'] != true) u];
  final pool = (fresh.isEmpty ? [...active] : fresh)..sort((a, b) => wins(a).compareTo(wins(b)));
  // tra chi ha meno vittorie il primo che non costringe gli altri a una rivincita
  String? solo;
  List<(String, String)>? rest;
  var fewest = 1 << 30;
  for (final u in pool) {
    final p = _bestPairs([for (final x in active) if (x != u) x], wins, met, r);
    if (p.rematches < fewest) (solo, rest, fewest) = (u, p.pairs, p.rematches);
    if (fewest == 0) break;
  }
  return [...pairs(rest!), _newMatch(t, round, solo!, null, npc: gymTypes[r.nextInt(gymTypes.length)])];
}

/// Avvia il torneo: il primo incontro è a caso. [cpus]: in solitario i rivali, nome → dati.
Map<String, dynamic> newTournament(List<String> uids,
    {required int id, required List<String> gymTypes, Random? rnd, Map<String, Map<String, dynamic>> cpus = const {}}) {
  final r = rnd ?? Random();
  final t = <String, dynamic>{
    'id': id,
    'status': 'round',
    'round': 1,
    'players': {
      for (final u in uids) u: newTourPlayer(1, r),
      for (final c in cpus.entries) c.key: {...newTourPlayer(1, r), 'cpu': c.value},
    },
    'matches': <Map<String, dynamic>>[],
    'predictions': <String, String>{},
  };
  _addMatches(t, drawRound(t, 1, gymTypes: gymTypes, rnd: r));
  return t;
}

void _addMatches(Map<String, dynamic> t, List<Map<String, dynamic>> ms) {
  t['matches'] = [...tourMatches(t), ...ms];
  for (final m in ms) {
    if (m['npc'] != null) (t['players'] as Map)[m['a']] = {...tourPlayer(t, '${m['a']}'), 'npc': true};
  }
}

/// "Prossimo incontro": entrano gli [arrivals], si abbinano le lotte; dopo l'ultimo incontro la finale tra i primi due.
/// Se l'incontro in corso non è finito, o il torneo è finito, il torneo non cambia (null).
Map<String, dynamic>? nextTourRound(Map<String, dynamic> t0,
    {List<String> arrivals = const [], required List<String> gymTypes, Random? rnd}) {
  if (t0['status'] != 'round' || !roundDone(t0)) return null;
  final r = rnd ?? Random();
  final t = copyTour(t0);
  final round = _n(t['round']) + 1;
  if (round > kTourRounds) {
    final top = [for (final u in tourRanking(t)) if (tourPlayer(t, u)['left'] != true) u];
    if (top.length < 2) return finishTour(t);
    t['status'] = 'final';
    t['round'] = round;
    t['matches'] = [
      ...tourMatches(t),
      _newMatch(t, round, top[0], top[1], last: true),
    ];
    return t;
  }
  for (final u in arrivals) {
    if (isSoloTour(t)) break; // in solitario non entra nessuno
    if (!(t['players'] as Map).containsKey(u) && tourActive(t).length < kTourMaxPlayers) {
      (t['players'] as Map)[u] = newTourPlayer(round, r);
    }
  }
  if (tourActive(t).length < 2) return finishTour(t);
  t['round'] = round;
  _addMatches(t, drawRound(t, round, gymTypes: gymTypes, rnd: r));
  return t;
}

/// Registra il risultato della lotta [i]: una volta sola (null se c'era già). [status]: lo status alterato rimasto a
/// ognuno. Dopo la finale il torneo è finito.
Map<String, dynamic>? recordTourResult(Map<String, dynamic> t0, int i,
    {required String winner, required int hpPct, Map<String, Map<String, dynamic>?>? status}) {
  final t = copyTour(t0);
  final ms = t['matches'] as List;
  if (i < 0 || i >= ms.length || matchDone(ms[i] as Map)) return null;
  final m = ms[i] as Map<String, dynamic>;
  m['winner'] = winner;
  m['hpPct'] = hpPct.clamp(0, 100);
  final players = t['players'] as Map;
  if (winner != kTourNpc && m['final'] != true) {
    final p = players[winner] as Map<String, dynamic>;
    p['wins'] = _n(p['wins']) + 1;
    p['pct'] = [...((p['pct'] as List?) ?? const []), m['hpPct']];
  }
  status?.forEach((u, s) {
    final p = players[u];
    if (p is! Map) return;
    if (s == null) {
      p.remove('status');
    } else {
      p['status'] = {...s}..remove('fresh');
    }
  });
  return m['final'] == true ? finishTour(t) : t;
}

/// Il podio: chi vince la finale, l'altro finalista, poi il terzo (il pronostico giusto vale una vittoria in più, solo
/// qui) e gli altri.
Map<String, dynamic> finishTour(Map<String, dynamic> t) {
  final fin = tourMatches(t).where((m) => m['final'] == true && m['winner'] != null).lastOrNull;
  final normal = tourRanking(t);
  if (fin == null) return {...t, 'status': 'done', 'podium': normal};
  final first = '${fin['winner']}';
  final second = first == fin['a'] ? '${fin['b']}' : '${fin['a']}';
  final right = {for (final e in _map(t['predictions']).entries) if (e.value == first) e.key: 1};
  final rest = [for (final u in tourRanking(t, bonus: right)) if (u != first && u != second) u];
  final third = rest.firstOrNull;
  return {
    ...t,
    'status': 'done',
    'podium': [first, second, if (third != null) third, for (final u in normal) if (u != first && u != second && u != third) u],
  };
}

/// Il Master toglie [uid] (o [uid] è assente). Se la sua lotta non è finita vince l'avversario con [kTourWalkoverPct]%
/// dei PS; se è un finalista e la finale non è cominciata, il suo posto lo prende il terzo (e i pronostici ripartono).
Map<String, dynamic> leaveTour(Map<String, dynamic> t0, String uid) {
  var t = copyTour(t0);
  final p = (t['players'] as Map)[uid];
  if (p is! Map || p['left'] == true || t['status'] == 'done') return t;
  p['left'] = true;
  final i = myMatchIndex(t, uid);
  (t['predictions'] as Map).remove(uid);
  if (i < 0) return t;
  final m = (t['matches'] as List)[i] as Map<String, dynamic>;
  if (matchDone(m)) return t;
  final other = opponentIn(m, uid);
  if (m['final'] == true && m['battleId'] == null) {
    final next = [for (final u in tourRanking(t)) if (u != other && (t['players'] as Map)[u]['left'] != true) u].firstOrNull;
    if (next != null) {
      m[m['a'] == uid ? 'a' : 'b'] = next;
      final cpu = [for (final u in fightersOf(m)) if (tourCpu(t, u) != null) u];
      if (cpu.isNotEmpty) m['cpu'] = cpu;
      m['ready'] = <String, bool>{};
      m['pre'] = <String, bool>{};
      t['predictions'] = <String, String>{};
      return t;
    }
  }
  if (other == null) {
    m['winner'] = kTourNpc;
    m['hpPct'] = kTourWalkoverPct;
    return t;
  }
  return recordTourResult(t, i, winner: other, hpPct: kTourWalkoverPct) ?? t;
}

/// [uid] torna: rientra dal prossimo incontro con le vittorie che aveva.
Map<String, dynamic> returnToTour(Map<String, dynamic> t0, String uid) {
  final t = copyTour(t0);
  final p = (t['players'] as Map)[uid];
  if (p is Map && t['status'] != 'done') p['left'] = false;
  return t;
}

// ---- fine di una lotta -------------------------------------------------------------

/// % di PS (0-100, arrotondata) di un combattente.
int hpPctOf(Map? p) {
  final m = _n(p?['max_hp']);
  return m <= 0 ? 0 : (_n(p?['current_hp']).clamp(0, m) * 100 / m).round();
}

/// Chi vince al limite dei turni o se vanno al tappeto insieme: la % di PS più alta, a pari merito a sorte.
/// true = playerA.
bool tieBreakA(Map a, Map b, Random rnd) {
  // frazioni esatte, non le percentuali arrotondate
  final x = max(0, _n(a['current_hp'])) * max(1, _n(b['max_hp']));
  final y = max(0, _n(b['current_hp'])) * max(1, _n(a['max_hp']));
  return x == y ? rnd.nextBool() : x > y;
}

/// Il personaggio del Torneo: quello creato, a livello 1 e senza i bonus, i PS, le energie e lo status dell'Avventura.
Map<String, dynamic> tourPokemon(Map<String, dynamic> pokemon, {Map<String, dynamic>? status}) => {
      for (final e in pokemon.entries)
        if (!const {'currentHp', 'currentEnergy', 'currentStatus', 'gameStatBonus'}.contains(e.key)) e.key: e.value,
      if (status != null) 'currentStatus': status,
    };
