/// Le cinque vie della vittoria (vie-della-vittoria.md). Regole pure: soglie, avanzamento, percentuali.
///
/// Stato della partita (`Party/{codice}/table/state`): `winWays` (vie in gioco, di base tutte), `winBadges` e
/// `winCatches` (medaglie e catture che servono). Per giocatore (`Users/{uid}`): `gameBadges` (medaglie della partita),
/// `catches` ({zona: Pokémon}), `pvpBeaten` (giocatori battuti in PvP), `coins`, `finalUnlocked` ({via: true}, per
/// l'avviso della sfida finale). Gli indizi in mano vengono da `Party/{codice}/clues`.
library;

class WinWay {
  final String id;
  final String name; // nome della via
  final String title; // titolo di chi vince
  final String counter; // come si chiama il conteggio nella "Corsa al titolo"
  final String finalChallenge; // sfida finale ('' = nessuna)
  const WinWay(this.id, this.name, this.title, this.counter, this.finalChallenge);
}

class Way {
  static const cattura = 'cattura', tesoro = 'tesoro', palestre = 'palestre', monete = 'monete', lotta = 'lotta';
}

const List<WinWay> kWinWays = [
  WinWay(Way.cattura, 'Cattura', 'Maestro Pokémon', 'Catture', 'il suo leggendario'),
  WinWay(Way.tesoro, 'Tesoro', 'Cacciatore di tesori', 'Indizi', ''),
  WinWay(Way.palestre, 'Palestre', 'Campione', 'Medaglie', 'il Campione'),
  WinWay(Way.monete, 'Monete', 'Magnate', 'Titolo', ''),
  WinWay(Way.lotta, 'Lotta', 'Il più temuto', 'Vittorie', ''),
];

WinWay winWay(String id) => kWinWays.firstWhere((w) => w.id == id, orElse: () => kWinWays[1]);

const int kMaxWinThreshold = 4; // medaglie e catture: al massimo
const int kTitlePrice = 40; // Magnate: prezzo del Titolo alla Gilda (proposta, da tarare)
const int kWinBeatenPlayers = 3; // Il più temuto: giocatori diversi da battere in PvP
const int kWinClues = 3; // Cacciatore di tesori: i propri indizi in mano

/// Medaglie e catture proposte: zone in gioco − 2 (l'Hub conta), al massimo [kMaxWinThreshold], almeno 1.
int suggestedWinThreshold(int zonesInPlay) => (zonesInPlay - 2).clamp(1, kMaxWinThreshold);

int _n(dynamic v, [int d = 0]) => v is num ? v.toInt() : d;

int _zonesIn(Map<String, dynamic>? st) {
  final b = st?['biomes'];
  return b is List && b.isNotEmpty ? b.length : 8; // dal vivo (o partite vecchie): tutte le zone
}

/// Vie in gioco (di base tutte).
List<String> activeWays(Map<String, dynamic>? st) {
  if (st?['titleMode'] == true) return const []; // al tavolo ci sono i titoli segreti (pilot-2.md)
  final w = st?['winWays'];
  if (w is List && w.isNotEmpty) return [for (final x in w) '$x'];
  return [for (final w in kWinWays) w.id];
}

int winBadges(Map<String, dynamic>? st) => _n(st?['winBadges'], suggestedWinThreshold(_zonesIn(st)));
int winCatches(Map<String, dynamic>? st) => _n(st?['winCatches'], suggestedWinThreshold(_zonesIn(st)));

/// Giocatori da battere per "Il più temuto": 3, o tutti gli altri se siete meno.
int winBeaten(int players) => (players - 1).clamp(1, kWinBeatenPlayers);

/// Avanzamento di un giocatore in una via.
class WayProgress {
  final WinWay way;
  final int have, need;
  const WayProgress(this.way, this.have, this.need);

  /// Condizione raggiunta: per Cattura e Palestre sblocca la sfida finale, per le altre è la vittoria (il Magnate deve
  /// ancora comprare il Titolo alla Gilda).
  bool get done => have >= need;

  double get ratio => need <= 0 ? 0 : (have / need).clamp(0, 1).toDouble();

  /// Per le monete la percentuale del prezzo, arrotondata per difetto al 25%.
  int get percent => way.id == Way.monete ? (ratio * 4).floor() * 25 : (ratio * 100).round();

  String get label => way.id == Way.monete ? '${way.counter} $percent%' : '${way.counter} $have/$need';
}

/// L'avanzamento di [user] in ogni via in gioco. [cluesInHand]: i suoi indizi in mano; [players]: giocatori del party.
List<WayProgress> progressOf(Map<String, dynamic>? st, Map<String, dynamic>? user, {required int cluesInHand, required int players}) {
  final out = <WayProgress>[];
  for (final id in activeWays(st)) {
    final w = winWay(id);
    out.add(switch (id) {
      Way.cattura => WayProgress(w, ((user?['catches'] as Map?) ?? const {}).length, winCatches(st)),
      Way.tesoro => WayProgress(w, cluesInHand, kWinClues),
      Way.palestre => WayProgress(w, ((user?['gameBadges'] as List?) ?? const []).length, winBadges(st)),
      Way.monete => WayProgress(w, _n(user?['coins']), kTitlePrice),
      Way.lotta => WayProgress(w, ((user?['pvpBeaten'] as List?) ?? const []).toSet().length, winBeaten(players)),
      _ => WayProgress(w, 0, 1),
    });
  }
  return out;
}

/// La via più avanzata (per la classifica a Fine partita senza vincitore).
WayProgress? bestWay(List<WayProgress> p) =>
    p.isEmpty ? null : p.reduce((a, b) => b.ratio > a.ratio ? b : a);
