/// Prove con racconto e voto del tavolo (prove-voto-timer.md 1, deciso il 19 dicembre).
///
/// Chi fa una prova (Parla con i locali, azioni di settore) racconta in una frase cosa fa; gli altri votano entro
/// [kVoteSeconds] secondi: ogni 👍 vale +1 al dado, ogni 👎 −1, in tutto da −[kVoteModMax] a +[kVoteModMax].
/// La app lo traduce in una CD più bassa o più alta, che è quella che vede l'approvatore a rotazione.
/// I voti sono gettoni: [kVotesStartUp] 👍 e [kVotesStartDown] 👎 a inizio partita; finiti tutti e due, la Gilda ne
/// dà [kVotesRefill] e [kVotesRefill].
library;

import 'dart:math';

const int kVotesStartUp = 6;
const int kVotesStartDown = 3;
const int kVotesRefill = 4; // a ogni ricarica: 4 👍 e 4 👎
const int kVoteSeconds = 15;
const int kVoteModMax = 3;

/// Somma dei voti (1, −1, 0 = passa), limitata a ±[kVoteModMax].
int voteModOf(Map? votes) {
  var sum = 0;
  for (final v in (votes ?? const {}).values) {
    if (v is num) sum += v.toInt().sign;
  }
  return sum.clamp(-kVoteModMax, kVoteModMax);
}

/// La CD dopo i voti: ogni 👍 la abbassa di 1, ogni 👎 la alza di 1 (minimo 1).
int cdAfterVotes(int cd, int mod) => max(1, cd - mod);

/// I gettoni rimasti dopo aver dato il voto [v] (1 o −1); null se non ne hai di quel tipo.
/// [refilled] = li avevi finiti tutti e due e la Gilda te ne ha dati di nuovi.
({int up, int down, bool refilled})? spendVote(int up, int down, int v) {
  if (v > 0 && up <= 0) return null;
  if (v < 0 && down <= 0) return null;
  if (v > 0) up--;
  if (v < 0) down--;
  if (up <= 0 && down <= 0) return (up: kVotesRefill, down: kVotesRefill, refilled: true);
  return (up: up, down: down, refilled: false);
}

/// Il voto di una prova è ancora aperto? (c'è chi vota, non è stato chiuso e il tempo non è finito)
bool voteOpen(Map<String, dynamic>? r, DateTime now) {
  if (r == null) return false;
  final voters = r['voters'];
  if (voters is! List || voters.isEmpty || r['voteClosed'] == true) return false;
  final until = voteUntilOf(r);
  return until == null || now.isBefore(until);
}

/// La prova ha avuto un voto ed è chiuso (o il tempo è finito).
bool voteDone(Map<String, dynamic>? r, DateTime now) {
  final voters = r?['voters'];
  return voters is List && voters.isNotEmpty && !voteOpen(r, now);
}

/// Fine del voto: `voteUntil` (millisecondi), se c'è.
DateTime? voteUntilOf(Map<String, dynamic>? r) {
  final v = r?['voteUntil'];
  return v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
}

/// "Sara 👍, Luca 👎, Giulia —": chi ha votato cosa (pubblico). Chi non ha fatto in tempo conta come "—".
String voteLine(Map<String, dynamic> r) {
  final votes = r['votes'] as Map? ?? const {};
  final voters = (r['voters'] as List? ?? const []).map((e) => '$e');
  return [
    for (final u in voters)
      '$u ${switch (votes[u]) {
        num n when n > 0 => '👍',
        num n when n < 0 => '👎',
        _ => '—',
      }}',
  ].join(', ');
}

/// "+2", "0", "−1".
String modLabel(int mod) => mod > 0 ? '+$mod' : mod < 0 ? '−${-mod}' : '0';
