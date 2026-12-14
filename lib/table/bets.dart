// Risonanza e scommesse (vedi risonanza-scommesse.md): regole pure, senza Firestore.

const int kBetMin = 1; // monete minime di una puntata
const int kBetMax = 3; // monete massime di una puntata (una sola puntata per lotta)

/// Una puntata sulla lavagna della Gilda: su quale combattente ('A' o 'B') e quante monete.
class Stake {
  final String on;
  final int amount;
  const Stake(this.on, this.amount);
}

/// Esito del totalizzatore: monete da dare a chi ha puntato, al combattente vincitore e quelle che tiene Gustaf.
class BetOutcome {
  final Map<String, int> pay; // uid → monete restituite (puntata compresa)
  final int toFighter; // al combattente vincitore (solo se è un giocatore)
  final int toBank; // restano al banco di Gustaf
  const BetOutcome(this.pay, this.toFighter, this.toBank);
}

/// Il totalizzatore.
///  - [winner] null (Cristallo di fumo, pareggio, partita chiusa): tutti rimborsati.
///  - Chi ha puntato sul vincitore si divide il piatto in proporzione, per difetto. Se il vincitore era il
///    **favorito** ([favorite]) il guadagno (quello che prende oltre la sua puntata) si dimezza, per difetto.
///    Quello che avanza va al combattente vincitore, se è un giocatore; altrimenti resta a Gustaf.
///  - Nessuno sul vincitore: se è un giocatore prende tutto il piatto; se ha vinto un capopalestra, il Campione o un
///    leggendario ognuno riprende **metà** della sua puntata, per eccesso, e il resto resta a Gustaf.
BetOutcome settleBets(Map<String, Stake> stakes, {String? winner, required bool winnerIsPlayer, String? favorite}) {
  final pot = stakes.values.fold<int>(0, (a, s) => a + s.amount);
  if (winner == null) return BetOutcome({for (final e in stakes.entries) e.key: e.value.amount}, 0, 0);
  final onWinner = stakes.values.where((s) => s.on == winner).fold<int>(0, (a, s) => a + s.amount);
  if (onWinner == 0) {
    if (winnerIsPlayer) return BetOutcome(const {}, pot, 0);
    final pay = {for (final e in stakes.entries) e.key: (e.value.amount + 1) ~/ 2};
    return BetOutcome(pay, 0, pot - pay.values.fold<int>(0, (a, b) => a + b));
  }
  final pay = <String, int>{};
  for (final e in stakes.entries) {
    if (e.value.on != winner) continue;
    final share = pot * e.value.amount ~/ onWinner;
    var gain = share - e.value.amount;
    if (favorite == winner) gain = gain ~/ 2;
    pay[e.key] = e.value.amount + gain;
  }
  final left = pot - pay.values.fold<int>(0, (a, b) => a + b);
  return winnerIsPlayer ? BetOutcome(pay, left, 0) : BetOutcome(pay, 0, left);
}

/// Il favorito: il combattente con almeno una mossa superefficace sull'avversario, se l'avversario non ne ha.
/// [movesA]/[movesB]: i tipi delle mosse; [weakA]/[weakB]: le debolezze. null = nessun favorito.
String? favoriteSide({
  required Iterable<String> movesA,
  required Iterable<String> movesB,
  required Iterable<String> weakA,
  required Iterable<String> weakB,
}) {
  Set<String> low(Iterable<String> l) => {for (final s in l) s.trim().toLowerCase()}..remove('');
  final wa = low(weakA), wb = low(weakB);
  final aSuper = low(movesA).any(wb.contains);
  final bSuper = low(movesB).any(wa.contains);
  if (aSuper == bSuper) return null;
  return aSuper ? 'A' : 'B';
}
