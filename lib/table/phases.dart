/// Fasi del giorno (tavolo senza turni).
///
/// Non ci sono turni: chiunque agisce quando vuole. Ogni giocatore ha N azioni per fase
/// (`state.actionsPerPlayer`, le sceglie il Master) e la fase passa alla successiva quando **tutti** hanno
/// finito la loro: Mattina → Pomeriggio → Sera → Notte → mattina del giorno dopo (vedi [settle]).
/// Le azioni perse (Trappola, eventi, Spavento, sconfitta) contano come usate, al massimo [kMaxLostPerPhase]
/// per fase; chi è fermo o non vuole fare altro preme "Ho concluso" (le azioni rimaste diventano "stare fermo").
/// Chi è in lotta non blocca la fase: passa senza di lui e, finché lotta, gli altri fanno al massimo 1 azione.
/// Il "giro" del resto della app (`state.round`, `TableClock.round`) è la fase: tutto ciò che
/// dura "N giri" dura N fasi.
///
/// Regole per agire (vedi [actBlock]):
///  1. mai due volte di fila: dopo una tua azione deve agire qualcun altro (se qualcuno ha ancora azioni);
///  2. mai due azioni uguali di fila (es. "cerca" dopo "cerca"); gli spostamenti tra settori della
///     stessa zona e lo stare fermo sono liberi (si pagano solo le azioni);
///  3. cambiare regione costa sempre [kRegionMoveCost] azioni, senza limiti al giorno (pilot-2.md 3.1);
///  4. chi è stato sconfitto resta fermo nel rifugio per una fase; chi è in lotta non agisce fuori dalla lotta.
/// Le reazioni obbligate (eludere, fuggire dal selvatico) si fanno sempre: senza azioni, si perdono nella fase dopo.
library;

import 'pause.dart';

/// `true` = si torna ai turni (ordine, azioni a turno, "Fine turno"). Il codice dei turni è rimasto.
const bool kTableTurns = false;

const List<String> kPhaseNames = ['Mattina', 'Pomeriggio', 'Sera', 'Notte'];
const List<String> kPhaseIcons = ['🌅', '☀️', '🌇', '🌙']; // per i testi; l'icona vera è [phaseImage]

/// Icona disegnata della fase: assets/images/icons/fasi/<mattina|pomeriggio|sera|notte>.png
const List<String> kPhaseImages = ['mattina', 'pomeriggio', 'sera', 'notte'];
/// Cambiare regione costa sempre 2 azioni (pilot-2.md 3.1): a piedi, in treno, in traghetto o con il Biglietto. I costi
/// extra (settore impervio, bufera, eruzione, Fiammata, Gelata) non si sommano all'arrivo: si pagano spostandosi
/// dentro la regione. Nessun limite di cambi al giorno.
const int kRegionMoveCost = 2;
const int kTrapWaitActions = 2; // Trappola: perdi 2 azioni (quelle che restano in questa fase, poi della prossima)
const int kMaxLostPerPhase = 2; // azioni perse al massimo per fase (da qualsiasi fonte): le altre si scartano
const int kMinPhaseActions = 2;
const int kMaxPhaseActions = 20;
const int kDefaultActionsPerPlayer = 2; // azioni a testa per fase (le sceglie il Master)
const int kMinActionsPerPlayer = 1;
const int kMaxActionsPerPlayer = 6;
const int kWaitHp = 3; // "Stai fermo": PS recuperati
const int kWaitEnergy = 2; // "Stai fermo": energie recuperate

// ---- azioni a testa per fase -------------------------------------------------------
//
// Stato della fase (`Party/{codice}/table/state`), tutto per giocatore e azzerato a ogni fase:
//  - `used`: azioni usate (anche "Ho concluso", che trasforma quelle rimaste in "stare fermo");
//  - `lost`: azioni perse in questa fase (Trappola, eventi, Spavento, sconfitta...), al massimo [kMaxLostPerPhase];
//  - `lostNext`: azioni perse che toccano alla fase dopo (sempre al massimo [kMaxLostPerPhase]);
//  - `done`: ha premuto "Ho concluso";
//  - `fighting`: {uid: id della lotta} chi è in lotta adesso (non blocca il cambio di fase);
//  - `fightCarry`: chi era in lotta quando la fase è passata: finché lotta, gli altri fanno al massimo 1 azione;
//  - `priorityPairs`: ["chi>chi"] priorità già avute in questa fase (una volta per coppia).

/// Azioni di ogni giocatore in una fase.
int actionsPerPlayer(Map<String, dynamic>? st) =>
    _n(st?['actionsPerPlayer'], kDefaultActionsPerPlayer).clamp(kMinActionsPerPlayer, kMaxActionsPerPlayer);

/// Giocatori della partita (l'ordine sorteggiato all'avvio), senza chi è segnato come assente: la fase non lo aspetta,
/// non vota e non approva.
List<String> phasePlayers(Map<String, dynamic>? st) =>
    [for (final p in (st?['order'] as List? ?? const [])) if (!isAway(st, '$p')) '$p'];

int _of(Map<String, dynamic>? st, String field, String uid) => _n((st?[field] as Map?)?[uid]);
Map<String, int> _ints(dynamic m) => {for (final e in ((m as Map?) ?? const {}).entries) '${e.key}': _n(e.value)};

/// Azioni usate per scelta in questa fase (senza quelle perse).
int usedByChoice(Map<String, dynamic>? st, String uid) => _of(st, 'used', uid);

/// Azioni perse in questa fase.
int lostActions(Map<String, dynamic>? st, String uid) => _of(st, 'lost', uid);

/// Azioni perse che toccano alla fase dopo.
int lostNextActions(Map<String, dynamic>? st, String uid) => _of(st, 'lostNext', uid);

/// Azioni già usate in questa fase, contando quelle perse.
int usedActions(Map<String, dynamic>? st, String uid) {
  final per = actionsPerPlayer(st);
  final u = usedByChoice(st, uid) + lostActions(st, uid);
  return u > per ? per : u;
}

/// Azioni che restano a [uid] in questa fase.
int actionsLeft(Map<String, dynamic>? st, String uid) => actionsPerPlayer(st) - usedActions(st, uid);

/// [uid] è in lotta adesso?
bool isFighting(Map<String, dynamic>? st, String uid) => (st?['fighting'] as Map?)?[uid] != null;

/// Ha premuto "Ho concluso"?
bool hasConcluded(Map<String, dynamic>? st, String uid) => (st?['done'] as Map?)?[uid] == true;

/// [uid] ha finito la sua fase? Chi ha usato tutte le azioni ha finito; chi ne ha perse (è fermo) deve
/// premere "Ho concluso", così ha il tempo di usare la Borsa o scambiare. Chi è in lotta
/// non blocca la fase.
bool phaseFinished(Map<String, dynamic>? st, String uid) =>
    hasConcluded(st, uid) || isFighting(st, uid) || (actionsLeft(st, uid) <= 0 && lostActions(st, uid) == 0);

/// Chi deve ancora finire la sua fase (chi è in lotta escluso).
List<String> waitingFor(Map<String, dynamic>? st) => [for (final p in phasePlayers(st)) if (!phaseFinished(st, p)) p];

/// Chi era in lotta quando la fase è passata e lotta ancora: finché è così gli altri fanno al massimo 1 azione.
List<String> fightHold(Map<String, dynamic>? st) => [
      for (final p in (st?['fightCarry'] as List? ?? const [])) if (isFighting(st, '$p')) '$p',
    ];

/// [uid] perde [n] azioni: prima quelle che gli restano in questa fase, poi quelle della fase dopo, al massimo
/// [kMaxLostPerPhase] per fase. Quelle in più si scartano. Restituisce le mappe `lost` e `lostNext` aggiornate.
({Map<String, int> lost, Map<String, int> lostNext}) loseIn(Map<String, dynamic> st, String uid, int n) {
  final lost = _ints(st['lost']), next = _ints(st['lostNext']);
  if (n <= 0) return (lost: lost, lostNext: next);
  final capNow = kMaxLostPerPhase - (lost[uid] ?? 0);
  final left = actionsLeft(st, uid);
  final within = n < capNow ? n : (capNow > 0 ? capNow : 0); // sotto il limite di questa fase
  final now = within < left ? within : left;
  if (now > 0) lost[uid] = (lost[uid] ?? 0) + now;
  // non c'erano abbastanza azioni in questa fase: il resto passa alla prossima (sempre con il limite)
  final carry = within - now;
  if (carry > 0) {
    final nx = (next[uid] ?? 0) + carry;
    next[uid] = nx > kMaxLostPerPhase ? kMaxLostPerPhase : nx;
  }
  return (lost: lost, lostNext: next);
}

/// Se tutti hanno finito la fase, si passa alla successiva. Chi è in lotta non blocca: le azioni che non ha usato
/// sono perse (senza recupero) e nella fase nuova, finché lotta, gli altri fanno al massimo 1 azione ([fightHold]).
/// Restituisce i campi dello stato da scrivere (`round`, `used`, `lost`, `lostNext`, `done`, `fightCarry`,
/// `priorityPairs`) e quante fasi sono passate.
({Map<String, dynamic> patch, int advanced}) settle(Map<String, dynamic> st) {
  if (isPaused(st)) return (patch: const {}, advanced: 0); // in pausa la fase non passa
  final per = actionsPerPlayer(st);
  var cur = Map<String, dynamic>.from(st);
  var advanced = 0;
  for (var guard = 0; guard < 4; guard++) {
    final players = phasePlayers(cur);
    if (players.isEmpty) break;
    if (fightHold(cur).isNotEmpty || waitingFor(cur).isNotEmpty) break;
    // se lottano tutti si aspetta: la fase passa senza chi lotta solo se gli altri l'hanno finita
    if (players.every((p) => isFighting(cur, p))) break;
    final next = _ints(cur['lostNext']);
    cur = {
      ...cur,
      'round': _n(cur['round'], 1) + 1,
      'used': <String, int>{},
      'done': <String, bool>{},
      'lost': {for (final e in next.entries) if (e.value > 0) e.key: e.value > per ? per : e.value},
      'lostNext': <String, int>{},
      'fightCarry': [for (final p in players) if (isFighting(cur, p)) p],
      'priorityPairs': <String>[],
      // chi ha detto che riprende rientra adesso
      if (cur['absent'] is Map)
        'absent': {for (final e in (cur['absent'] as Map).entries) if (e.value != kBack) '${e.key}': e.value},
    };
    advanced++;
  }
  return (
    patch: {
      for (final k in ['round', 'used', 'lost', 'lostNext', 'done', 'fightCarry', 'priorityPairs', 'absent'])
        if (cur.containsKey(k)) k: cur[k],
    },
    advanced: advanced,
  );
}

/// La priorità di chi ha notato qualcuno entrare nel suo settore vale fino alla prossima azione di chi è stato
/// notato, oppure fino alla fine della fase. In sospeso (`pending`) finché chi è entrato decide se eludere.
bool priorityActive(Map<String, dynamic>? st, Map<String, dynamic>? user) {
  final p = user?['priority'];
  if (p is! Map || p['pending'] == true) return false;
  if (st == null || _n(p['round']) != _n(st['round'], 1)) return false;
  return usedByChoice(st, '${p['target']}') <= _n(p['targetUsed']);
}

/// Chiave di una coppia per la priorità (una volta per fase).
String priorityPair(String spotter, String target) => '$spotter>$target';

/// Azioni per fase suggerite al Master: una a testa più una.
int suggestedPhaseActions(int players) => (players + 1).clamp(kMinPhaseActions, kMaxPhaseActions);

/// Tipi di azione (per la regola "mai due uguali di fila").
class ActKind {
  static const move = 'move'; // spostarsi in un altro settore della stessa zona
  static const zone = 'zone'; // cambiare zona
  static const search = 'search'; // cercare (strumenti)
  static const tracks = 'tracks'; // cercare tracce
  static const locals = 'locals'; // parlare con i locali
  static const forced = 'forced'; // eludere, fuggire: reazioni obbligate
  static const wait = 'wait'; // stare fermo: è un'azione (recuperi un po' di PS ed energie)
  static const ability = 'ability'; // usare un'abilità attiva del Pokémon (lib/abilities.dart)
  static const item = 'item'; // usare uno strumento che costa un'azione (Pergamena)
  static const challenge = 'challenge'; // ingaggiare chi hai notato entrare nel tuo settore (con la priorità)

  static String label(String? k) => switch (k) {
        move => 'spostarti tra i settori',
        zone => 'cambiare zona',
        search => 'cercare',
        tracks => 'cercare tracce',
        locals => 'parlare con i locali',
        wait => 'stare fermo',
        ability => 'usare un’abilità',
        item => 'usare uno strumento',
        challenge => 'sfidare',
        // azioni di settore (lib/table/sectors.dart, SectorAction)
        'contrattare' => 'contrattare',
        'seguire' => 'seguire le tracce',
        'cancellare' => 'cancellare le tracce',
        'scalare' => 'scalare',
        'riposare' => 'riposare',
        _ => 'agire',
      };
}

int dayOf(int round) => round < 1 ? 1 : (round - 1) ~/ kPhaseNames.length + 1;
int phaseIndex(int round) => round < 1 ? 0 : (round - 1) % kPhaseNames.length;
String phaseName(int round) => kPhaseNames[phaseIndex(round)];
String phaseIcon(int round) => kPhaseIcons[phaseIndex(round)];
String phaseImage(int round) => 'assets/images/icons/fasi/${kPhaseImages[phaseIndex(round)]}.png';
String phaseLabel(int round) => 'Giorno ${dayOf(round)} · ${phaseName(round)}';

/// Fase (giro) dopo [actions] azioni del gruppo, con [perPhase] azioni a fase.
int roundAfter(int actions, int perPhase) => 1 + actions ~/ (perPhase < 1 ? 1 : perPhase);

/// "nel pomeriggio", "stasera", "domani mattina", "giorno 4 di notte" visto dalla fase [now].
String whenLabel(int round, int now) {
  final i = phaseIndex(round);
  final dd = dayOf(round) - dayOf(now);
  if (dd == 0) return const ['stamattina', 'nel pomeriggio', 'stasera', 'stanotte'][i];
  final part = const ['mattina', 'pomeriggio', 'sera', 'notte'][i];
  if (dd == 1) return 'domani $part';
  return 'giorno ${dayOf(round)}, $part';
}

/// Fino a quando dura qualcosa che finisce con la fase [round]: "fino a stasera", "fino a domani mattina".
String untilLabel(int round, int now) {
  if (round <= now) return 'fino alla fine di questa fase';
  return 'fino a ${whenLabel(round, now)}';
}

/// Perché [uid] non può fare un'azione di tipo [kind] adesso (null = può).
///  - [state]: `round`, `lastUid` (chi ha agito per ultimo), le mappe della fase (vedi sopra);
///  - [user]: `lastKind`, `zoneMoves` (fasi in cui ha cambiato zona), `freeAction` (Cristallo del tempo), `priority`, `koUntil`.
String? actBlock({
  required Map<String, dynamic>? state,
  required Map<String, dynamic>? user,
  required String uid,
  required String kind,
}) {
  if (state == null || state['started'] != true) return 'La partita non è ancora iniziata';
  final away = awayBlock(state, uid); // pausa o assente: neanche le reazioni obbligate
  if (away != null) return away;
  final actions = _n(state['actions']);
  final round = _n(state['round'], 1);
  final wait = _n(user?['waitUntilAction']) - actions; // vecchie partite (prima delle azioni a testa)
  if (wait > 0) return 'Sei fermo: aspetta ancora $wait ${wait == 1 ? 'azione' : 'azioni'} degli altri';
  if (kind == ActKind.forced) return null;
  final phases = state['order'] is List;
  if (phases) {
    if (isFighting(state, uid)) return 'Sei in lotta: finisci prima la lotta';
    if (defeatedUntil(user, round)) {
      if (kind != ActKind.wait) return 'Sei stato sconfitto: resti fermo nel rifugio per questa fase (Borsa e scambi sì)';
    }
    if (hasConcluded(state, uid)) return 'Hai concluso la tua fase: aspetta gli altri';
    final hold = fightHold(state).where((p) => p != uid).toList();
    if (hold.isNotEmpty && usedByChoice(state, uid) >= 1) return 'Aspetta: ${hold.join(', ')} ${hold.length == 1 ? 'è' : 'sono'} in lotta';
    if (actionsLeft(state, uid) <= 0) {
      return lostActions(state, uid) > 0
          ? 'Hai perso le azioni di questa fase: premi "Ho concluso" quando hai finito'
          : 'Hai usato le tue azioni di questa fase: aspetta gli altri';
    }
  }
  // Cristallo del tempo, oppure la priorità di chi ha notato qualcuno entrare nel suo settore (finché non scade)
  final free = user?['freeAction'] == true || priorityActive(state, user);
  // mai due volte di fila, ma solo se qualcun altro ha ancora azioni in questa fase (altrimenti si resterebbe bloccati)
  final othersCanAct = !phases || waitingFor(state).any((p) => p != uid && actionsLeft(state, p) > 0);
  if (!free && othersCanAct && state['lastUid'] == uid) return 'Hai appena agito: aspetta che agisca qualcun altro';
  // dentro la zona ci si sposta (e si sta fermi) quante volte si vuole: la regola vale per il resto
  if (!free && kind != ActKind.move && kind != ActKind.wait && user?['lastKind'] == kind) {
    return 'Non puoi ${ActKind.label(kind)} due volte di fila';
  }
  return null;
}

/// Sconfitto e ancora fermo nel rifugio? (`koUntil` = ultima fase da fermo)
bool defeatedUntil(Map<String, dynamic>? user, int round) {
  final k = user?['koUntil'];
  return k is num && round <= k.toInt();
}

/// Perché non puoi premere "Ho concluso" (null = puoi).
String? concludeBlock(Map<String, dynamic>? state, String uid) {
  if (state == null || state['started'] != true) return 'La partita non è ancora iniziata';
  if (state['order'] is! List) return 'Si gioca a turni';
  final away = awayBlock(state, uid);
  if (away != null) return away;
  if (hasConcluded(state, uid)) return 'Hai già concluso questa fase';
  if (isFighting(state, uid)) return 'Sei in lotta';
  final hold = fightHold(state).where((p) => p != uid).toList();
  if (hold.isNotEmpty) return 'Aspetta: ${hold.join(', ')} ${hold.length == 1 ? 'è' : 'sono'} in lotta';
  return null;
}

/// Si può agire in generale (senza guardare il tipo di azione)? Per i messaggi della schermata.
String? anyActBlock({required Map<String, dynamic>? state, required Map<String, dynamic>? user, required String uid}) {
  final r = actBlock(state: state, user: user, uid: uid, kind: '_');
  return r;
}

/// Come citare un giro nei testi: "giro 3" con i turni, "Giorno 1 · Sera" con le fasi.
String roundRef(dynamic r) {
  final n = _n(r);
  return kTableTurns ? 'giro $n' : phaseLabel(n);
}

int _n(dynamic v, [int d = 0]) => v is num ? v.toInt() : d;
