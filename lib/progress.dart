/// Punti esperienza (PE) e livelli della partita (esperienza-livelli.md). Regole pure.
///
/// Sul documento del Pokémon: `gameXpQ` (PE in quarti: 1 PE = 4), `gameLevel`, `gameStatBonus` ({Atk: 2, Vel: 4}),
/// `levelUpPending` (passaggi di livello ancora da scegliere), `xpExploreLog` ({day, keys}: esplorazione già premiata
/// oggi). Tutto si azzera a ogni "Nuova partita". Il livello è copiato anche su `Users/{uid}.gameLevel` (per la Corsa
/// al titolo e il confronto in PvP).
library;

/// PE totali per arrivare a ogni livello: indice 0 = livello 1 (0 PE), poi livelli 2..6.
const List<int> kLevelXp = [0, 5, 12, 21, 32, 45];
int get kMaxLevel => kLevelXp.length;

/// PE delle lotte (in PE interi).
const int kXpWild = 1; // vittoria su un selvatico (abbattuto o catturato)
const int kXpPvpNew = 3; // vittoria su un giocatore mai battuto prima (non di livello più basso)
const int kXpPvpAgain = 1; // vittoria su un giocatore già battuto o di livello più basso
const int kXpPvpHigherBonus = 1; // bonus: il giocatore battuto ha un livello più alto del tuo
const int kXpGymFirst = 3; // prima vittoria su un capopalestra in questa partita
const int kXpGymAgain = 1; // capopalestra già battuto in questa partita
const int kXpLegend = 4; // leggendario, il tuo leggendario o il Campione
const int kXpDefeat = 1; // sconfitta (e pareggio), contro chiunque: il fallimento fa crescere

/// PE dell'esplorazione, in quarti (0,25 PE = 1).
const int kXpExploreQ = 1; // Parla con i locali, Cerca tracce, cambio di zona

/// Livello: +2 a una statistica, al massimo +4 sulla stessa per partita.
const int kStatStep = 2;
const int kStatMaxBonus = 4;
const List<String> kLevelStats = ['Atk', 'AtkSpec', 'Def', 'DefSpec', 'Vel', 'Per'];

int _n(dynamic v, [int d = 0]) => v is num ? v.toInt() : d;

/// Livello con [xpQ] PE in quarti.
int levelForXpQ(int xpQ) {
  var lv = 1;
  for (var i = 1; i < kLevelXp.length; i++) {
    if (xpQ >= kLevelXp[i] * 4) lv = i + 1;
  }
  return lv;
}

int xpQOf(Map<String, dynamic>? pokemon) => _n(pokemon?['gameXpQ']);
int levelOf(Map<String, dynamic>? pokemon) => _n(pokemon?['gameLevel'], 1).clamp(1, kMaxLevel);
int pendingLevelUps(Map<String, dynamic>? pokemon) => _n(pokemon?['levelUpPending']);

/// PE da mostrare: "12,75".
String xpLabel(int xpQ) {
  final whole = xpQ ~/ 4, q = xpQ % 4;
  return q == 0 ? '$whole' : '$whole,${const ['', '25', '5', '75'][q]}';
}

/// PE che servono per il livello dopo (null = livello massimo).
int? nextLevelXp(int level) => level >= kMaxLevel ? null : kLevelXp[level];

/// Statistiche aggiunte salendo di livello.
Map<String, int> statBonusOf(Map<String, dynamic>? pokemon) =>
    {for (final e in ((pokemon?['gameStatBonus'] as Map?) ?? const {}).entries) '${e.key}': _n(e.value)};

/// La statistica si può ancora alzare? (al massimo [kStatMaxBonus] sulla stessa)
bool canRaiseStat(Map<String, dynamic>? pokemon, String stat) => (statBonusOf(pokemon)[stat] ?? 0) + kStatStep <= kStatMaxBonus;

/// Statistica con il bonus dei livelli (per la lotta e, fuori dalla lotta, destrezza e percezione).
int statWithBonus(Map<String, dynamic>? pokemon, String stat) => _n(pokemon?[stat]) + (statBonusOf(pokemon)[stat] ?? 0);

// ---- effetti delle statistiche fuori dalla lotta (pilot-2.md 1.1) ------------------------
const int kHpBase = 20; // PS massimi = 20 + Costituzione
const int kBagBase = 8; // posti nella Borsa = 8 + metà della Forza
const double kShieldPerPoint = 0.05; // Scudo magico × 5% di evitare gli effetti degli altri

/// PS massimi: 20 + Costituzione (con i livelli). Senza statistiche (NPC, dati vecchi) i PS di sempre.
int maxHpOf(Map<String, dynamic>? pokemon) =>
    pokemon == null || pokemon['Def'] == null ? kBaseHpFallback : kHpBase + statWithBonus(pokemon, 'Def');
const int kBaseHpFallback = 30;

/// Posti nella Borsa: 8 + metà della Forza (Forza 8 → 12).
int bagBaseOf(Map<String, dynamic>? pokemon) =>
    pokemon == null || pokemon['Atk'] == null ? 12 : kBagBase + statWithBonus(pokemon, 'Atk') ~/ 2;

/// Bonus alle prove fisiche (Scalare): metà della Forza.
int strengthCheckBonus(Map<String, dynamic>? pokemon) => statWithBonus(pokemon, 'Atk') ~/ 2;

/// Ricarica delle abilità: −1 giro con Magia 6 o più, −2 con 10 o più (minimo 1 giro).
int magicCooldownCut(Map<String, dynamic>? pokemon) {
  final m = statWithBonus(pokemon, 'AtkSpec');
  return m >= 10 ? 2 : (m >= 6 ? 1 : 0);
}

/// Probabilità di evitare un effetto di un altro giocatore su di te (Trappola, Gelata, Rovi, Borseggio, Spavento...).
double shieldChanceOf(Map<String, dynamic>? pokemon) => (statWithBonus(pokemon, 'DefSpec') * kShieldPerPoint).clamp(0, 1).toDouble();

/// PE (interi) per chi vince contro un altro giocatore: 3 se non l'aveva mai battuto e non è di livello più basso,
/// altrimenti 1; +1 se ha un livello più alto.
int pvpWinXp({required bool beatenBefore, required int myLevel, required int oppLevel}) =>
    (beatenBefore || oppLevel < myLevel ? kXpPvpAgain : kXpPvpNew) + (oppLevel > myLevel ? kXpPvpHigherBonus : 0);

/// Esplorazione: la chiave è già stata premiata oggi? [log]: `xpExploreLog`, [day]: il giorno della partita.
bool exploreRewarded(Map<String, dynamic>? log, int day, String key) =>
    _n(log?['day']) == day && ((log?['keys'] as List?) ?? const []).contains(key);
