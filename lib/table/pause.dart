/// Pausa, chi è collegato, cambio del Master e giocatori assenti (pausa-cambio-giocatore.md). Solo al tavolo, in
/// Avventura e nel Torneo. Regole pure, senza Firestore.
///
///  - `state.paused` = {by, at}: nessuno agisce; `by` null = l'ha messa la app (è rimasto un solo giocatore);
///  - `state.absent` = {uid: true | [kBack]}: assente, o che rientra dalla fase dopo (lo toglie `settle`);
///  - `players/{uid}.absent`: true finché è assente (pedina grigia, Torneo);
///  - `players/{uid}.lastSeen`: ora del server, ogni [kSeenEverySeconds] secondi con la app aperta.
library;

import 'council.dart' show kCouncilMinPlayers;
import 'phases.dart';
import 'tournament.dart';
import 'votes.dart';

const int kSeenEverySeconds = 30;
const int kConnectedSeconds = 90; // "collegato": visto da meno di così (tre battiti)
const int kMasterGoneMinutes = 3; // il Master non è collegato da più di così: un altro può prendere il ruolo
const String kPausedText = 'La partita è in pausa';
const String kBack = 'back';

bool isPaused(Map<String, dynamic>? st) => st?['paused'] is Map;

/// Segnato come assente (o in attesa di rientrare)? In quel caso non agisce e nessuno lo aspetta.
bool isAway(Map<String, dynamic>? st, String uid) => (st?['absent'] as Map?)?[uid] != null;

/// Ha già detto che riprende: rientra dalla prossima fase.
bool isComingBack(Map<String, dynamic>? st, String uid) => (st?['absent'] as Map?)?[uid] == kBack;

/// Gli assenti che non hanno ancora ripreso (a ogni fase si riposano).
List<String> restingAway(Map<String, dynamic>? st) =>
    [for (final e in ((st?['absent'] as Map?) ?? const {}).entries) if (e.value == true) '${e.key}'];

/// Perché [uid] non può fare niente adesso (null = può).
String? awayBlock(Map<String, dynamic>? st, String uid) => isPaused(st)
    ? kPausedText
    : isComingBack(st, uid)
        ? 'Rientri dalla prossima fase'
        : isAway(st, uid)
            ? 'Sei segnato come assente: premi "Riprendi a giocare"'
            : null;

/// `state.absent` quando [uid] riprende: rientra dalla fase dopo, ma se non c'è più nessuno in gioco rientra subito
/// (altrimenti la fase non passerebbe mai).
Map<String, dynamic> absentAfterReturn(Map<String, dynamic> st, String uid) {
  final a = Map<String, dynamic>.from((st['absent'] as Map?) ?? const {});
  if (a[uid] == null) return a;
  if (phasePlayers(st).isEmpty) {
    a.remove(uid);
  } else {
    a[uid] = kBack;
  }
  return a;
}

/// Una scadenza (millisecondi) dopo una pausa cominciata a [pausedAt] e finita a [now]: resta lo stesso tempo che
/// mancava. Una scadenza già passata prima della pausa non cambia.
int shiftUntil(int until, {required int pausedAt, required int now}) =>
    until <= pausedAt || now <= pausedAt ? until : until + (now - pausedAt);

// ---- chi è collegato --------------------------------------------------------------

/// Visto di recente? [now]: la mia ultima `lastSeen` (anche lei ora del server: gli orologi dei telefoni non contano).
bool isConnected(DateTime? seen, DateTime? now) =>
    seen != null && now != null && now.difference(seen).inSeconds <= kConnectedSeconds;

/// Il Master non è collegato da più di [kMasterGoneMinutes] minuti (mai visto = non collegato).
bool masterGone(DateTime? masterSeen, DateTime? now) =>
    now != null && (masterSeen == null || now.difference(masterSeen) > const Duration(minutes: kMasterGoneMinutes));

// ---- due giocatori sullo stesso telefono ---------------------------------------------

/// [uid] deve fare qualcosa? Serve solo a mostrare "Tocca a Marco", senza dire cosa.
///  - [requests]: le prove aperte; [battle]: la sua lotta in corso; [tour]: il Torneo; [council]: il voto di oggi.
bool needsAttention(
  String uid, {
  required Map<String, dynamic>? st,
  Map<String, dynamic>? user,
  Iterable<Map<String, dynamic>> requests = const [],
  Map<String, dynamic>? battle,
  Map<String, dynamic>? tour,
  Map<String, dynamic>? council,
  required DateTime now,
}) {
  if (isPaused(st) || isAway(st, uid)) return false;
  if (battle?['status'] == 'in_progress') {
    for (final k in ['playerA', 'playerB']) {
      final p = battle![k];
      if (p is Map && p['uid'] == uid) return p['turn_ready'] != true || p['cloverAsk'] != null;
    }
  }
  if (isTournament(st)) {
    if (tour == null || tour['status'] == 'done') return false;
    final i = myMatchIndex(tour, uid);
    if (i < 0) return false;
    final m = tourMatches(tour)[i];
    return !matchDone(m) && m['battleId'] == null && (m['ready'] as Map?)?[uid] != true;
  }
  if (st?['started'] != true) return false;
  for (final k in ['duelRequest', 'spotted', 'wildEncounter']) {
    if (user?[k] is Map) return true;
  }
  for (final r in requests) {
    final voters = r['voters'];
    if (r['uid'] == uid) {
      if (r['failed'] == true) return true; // decide sul Quadrifoglio
      continue;
    }
    if (voteOpen(r, now) && voters is List && voters.contains(uid) && (r['votes'] as Map?)?[uid] == null) return true;
    if (r['approver'] == uid && r['failed'] != true && !voteOpen(r, now)) return true;
  }
  if (council != null && council['closed'] != true) {
    final voters = (council['voters'] as List?) ?? const [];
    if (voters.length >= kCouncilMinPlayers && voters.contains(uid) && (council['votes'] as Map?)?[uid] == null) return true;
  }
  return waitingFor(st).contains(uid) && anyActBlock(state: st, user: user, uid: uid) == null;
}
