/// Livelli di gioco dell'Avventura al tavolo (livelli-di-gioco.md e posizioni-visibili.md). Il Master sceglie il livello
/// a "Nuova partita" (`state.level`) e a partita iniziata non si cambia. Le posizioni dipendono solo dal livello.
///
///  - **Base**: vince chi arriva per primo a [kBaseMedals] medaglie; posizioni visibili;
///  - **Avanzato**: titoli segreti e missione, senza Fantasma; posizioni visibili;
///  - **Completo**: titoli segreti e missione; posizioni nascoste (il gioco com'era prima dei livelli).
///
/// Se il campo manca (partite già iniziate) vale Completo. Dal vivo non ci sono livelli. Regole pure, senza Firestore.
library;

import '../mode.dart';

enum GameLevel { base, avanzato, completo }

extension GameLevelX on GameLevel {
  String get label => switch (this) {
        GameLevel.base => 'Base',
        GameLevel.avanzato => 'Avanzato',
        GameLevel.completo => 'Completo',
      };

  /// Il testo per il Master a "Nuova partita".
  String get text => switch (this) {
        GameLevel.base => 'Vince chi arriva per primo a $kBaseMedals medaglie',
        GameLevel.avanzato => 'Ognuno ha obiettivi segreti',
        GameLevel.completo => 'Obiettivi segreti e movimenti segreti',
      };

  bool get openPositions => this != GameLevel.completo;
}

const GameLevel kDefaultLevel = GameLevel.base; // quello proposto a "Nuova partita"
const int kBaseMedals = 3; // Base: medaglie per vincere (da tarare: se una partita dura meno di 45 minuti provare 4)

// ---- posizioni visibili (da tarare) ----
const int kOpenRestPhases = 1; // chi perde contro un giocatore non si sfida fino alla fine della fase dopo
const int kOpenLocalsCoins = 2; // Parla con i locali riuscito: monete
const int kOpenFleeCd = 15; // fuga dal selvatico: d20 + Destrezza, da qui in su è gratis
const int kOpenRainEnergy = 4; // Pioggia: energie recuperate

/// Il livello della partita (manca = Completo).
GameLevel levelOf(Map<String, dynamic>? st) => GameLevel.values.asNameMap()['${st?['level']}'] ?? GameLevel.completo;

bool isBase(Map<String, dynamic>? st) => levelOf(st) == GameLevel.base;

/// In questa partita tutti vedono la posizione di tutti (solo al tavolo).
bool openPositions(Map<String, dynamic>? st) => kTableMode && st != null && levelOf(st).openPositions;

/// Come [openPositions], sull'ultimo stato del tavolo visto da questo telefono.
bool get kOpenPositions => openPositions(TableClock.state);

/// Fuga dal selvatico con le posizioni visibili: gratis se d20 + Destrezza arriva a [kOpenFleeCd].
bool fleeIsFree(int roll, int dexterity) => roll + dexterity >= kOpenFleeCd;

// ---- Base: le medaglie -----------------------------------------------------------

List<String> _list(dynamic v) => [for (final x in (v as List? ?? const [])) '$x'];

/// Una medaglia: chi l'ha data. [zone] solo per i capipalestra (id della regione).
class Medal {
  final String from;
  final String? zone;
  const Medal(this.from, {this.zone});
}

/// Le medaglie di un giocatore: una per avversario, tra capipalestra e giocatori (in solitario anche i rivali).
/// Selvatici e leggendario non ne danno.
List<Medal> baseMedals(Map<String, dynamic>? user) => [
      for (final g in _list(user?['gameBadges']).toSet())
        Medal(g, zone: g.startsWith('zona-') ? g.substring(5) : null),
      for (final p in _list(user?['pvpBeaten']).toSet()) Medal(p),
    ];

/// Classifica del livello Base: medaglie, poi livello, poi monete.
int compareBaseRows(Map<String, dynamic> a, Map<String, dynamic> b) {
  int n(dynamic v) => v is num ? v.toInt() : 0;
  for (final k in ['medals', 'level', 'coins']) {
    final c = n(b[k]).compareTo(n(a[k]));
    if (c != 0) return c;
  }
  return 0;
}
