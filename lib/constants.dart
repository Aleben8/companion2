import 'package:flutter/material.dart';

const int kBaseHp = 30; // PS massimi (vie-della-vittoria.md 7: da 40 a 30 per lotte più brevi)
// Distanza in lotta (pilot-2.md 1.4): Vicino o Lontano
const String kNear = 'near', kFar = 'far';
const int kDistancePenalty = 2; // −2 al dado: magia da Vicino, carica fisica da Lontano
const int kDodgeEnergy = 1; // la Schiva recupera 1 energia (la Difesa 3)

/// Distanza di una lotta (le lotte nate prima del secondo pilot contano come Lontano).
String battleDistance(Map<String, dynamic>? battle) => battle?['distance'] == kNear ? kNear : kFar;

/// −2 al dado se la mossa non è adatta alla distanza ([action]: attack = fisica, attackSpec = magica).
int distancePenalty(String action, String distance) =>
    (action == 'attackSpec' && distance == kNear) || (action == 'attack' && distance == kFar) ? kDistancePenalty : 0;

const int kBoostCostFactor = 2; // Boost: una volta per lotta paghi il doppio delle energie...
const int kBoostDamageFactor = 2; // ...e il danno finale del colpo raddoppia
const int kBaseEnergy = 15;
const int kStatMax = 15; // massimo per singola statistica
const int kStatPointsTotal = 34; // punti totali distribuibili (pilot-2.md 1.1: 6 statistiche)
const int kStatMin = 2; // minimo per statistica: nessuna si può azzerare
const int kInitialLife = 25;
const Color kDefaultColor = Color(0xFF0277BD);

const List<String> kTypes = [
  'Acciaio', 'Acqua', 'Buio', 'Coleottero', 'Drago', 'Elettro', 'Erba',
  'Folletto', 'Fuoco', 'Ghiaccio', 'Lotta', 'Normale', 'Psico', 'Roccia',
  'Spettro', 'Terra', 'Veleno', 'Volante',
];

/// Costo in energia di una mossa in base al suo "Dmg" (1-7).
int energyCostForDmg(int dmg) {
  switch (dmg) {
    case 1: return 1;
    case 2: return 2;
    case 3: return 4;
    case 4: return 7;
    case 5: return 9;
    case 6: return 10;
    case 7: return 11;
    default: return 99;
  }
}

/// Danno in più secondo il colpo: Debole +0, Medio e Forte (anche Imbloccabile) così.
const int kMediumBonus = 2;
const int kStrongBonus = 3;

/// Danno di una mossa con un colpo debole, medio e forte, prima di debolezze e resistenze dell'avversario. [typeMod]:
/// bonus o malus per il tipo della mossa rispetto al Pokémon (`moveTypeModifier`; il colpo a segno fa almeno 1).
({int weak, int medium, int strong}) moveDamage(int dmg, {int typeMod = 0}) {
  int hit(int bonus) => typeMod == 0 ? dmg + bonus : (dmg + bonus + typeMod < 1 ? 1 : dmg + bonus + typeMod);
  return (weak: hit(0), medium: hit(kMediumBonus), strong: hit(kStrongBonus));
}

/// "4–7": dal colpo debole a quello forte.
String moveDamageRange(int dmg, {int typeMod = 0}) {
  final d = moveDamage(dmg, typeMod: typeMod);
  return '${d.weak}–${d.strong}';
}

/// "Energie: ne servono 4" (con [have]: "ne hai 9") per il dettaglio di una mossa.
String moveEnergyLine(int dmg, {int? have}) {
  final cost = energyCostForDmg(dmg);
  return 'Energie: ${cost == 1 ? 'ne serve 1' : 'ne servono $cost'}${have == null ? '' : ' (ne hai $have)'}';
}

/// "Danno: 3 con un colpo debole, 5 medio, 6 forte" per il dettaglio di una mossa.
String moveDamageLine(int dmg, {int typeMod = 0}) {
  final d = moveDamage(dmg, typeMod: typeMod);
  return 'Danno: ${d.weak} con un colpo debole, ${d.medium} medio, ${d.strong} forte';
}

/// Probabilità dell'effetto alterato: più la mossa è forte, meno è probabile.
double altStatusChanceForDmg(int dmg) {
  if (dmg >= 5) return 0;
  if (dmg == 4) return 0.2;
  if (dmg == 3) return 0.35;
  if (dmg == 2) return 0.5;
  return 0.8;
}

const Map<String, List<Color>> kTypeGradients = {
  'Fuoco': [Color(0xFFE5533D), Color(0xFFF29C38)],
  'Drago': [Color(0xFF1A237E), Color(0xFF6A1B9A)],
  'Acqua': [Color(0xFF1976D2), Color(0xFF4FC3F7)],
  'Erba': [Color(0xFF2E7D32), Color(0xFF9CCC65)],
  'Elettro': [Color(0xFFF9A825), Color(0xFFFFEE58)],
  'Ghiaccio': [Color(0xFF4DD0E1), Color(0xFFB2EBF2)],
  'Lotta': [Color(0xFFC62828), Color(0xFFFF8A65)],
  'Veleno': [Color(0xFF6A1B9A), Color(0xFFBA68C8)],
  'Terra': [Color(0xFF8D6E63), Color(0xFFD7B98E)],
  'Volante': [Color(0xFF7986CB), Color(0xFFB39DDB)],
  'Psico': [Color(0xFFD81B60), Color(0xFFF48FB1)],
  'Coleottero': [Color(0xFF689F38), Color(0xFFC0CA33)],
  'Roccia': [Color(0xFF8D8741), Color(0xFFBDB76B)],
  'Spettro': [Color(0xFF4527A0), Color(0xFF7E57C2)],
  'Buio': [Color(0xFF3E2723), Color(0xFF6D4C41)],
  'Acciaio': [Color(0xFF607D8B), Color(0xFFB0BEC5)],
  'Folletto': [Color(0xFFEC407A), Color(0xFFF8BBD0)],
  'Normale': [Color(0xFF757575), Color(0xFFBDBDBD)],
};

const Map<String, List<Color>> kStatGradients = {
  'Atk': [Color(0xFFE8574F), Color(0xFFF2C14E)],
  'AtkSpec': [Color(0xFFF2884B), Color(0xFFE0337A)],
  'Def': [Color(0xFF4FA3E8), Color(0xFF5BD6A0)],
  'DefSpec': [Color(0xFF7C5CE0), Color(0xFF4FA3E8)],
  'Vel': [Color(0xFFF2C14E), Color(0xFF5BD6A0)],
  'Per': [Color(0xFF5BD6A0), Color(0xFF3E8ED0)],
};

/// Nomi delle statistiche (pilot-2.md 1.1). I campi su Firestore restano Atk, AtkSpec, Def, DefSpec, Vel; Per è nuovo.
const Map<String, String> kStatLabels = {
  'Atk': 'Forza',
  'AtkSpec': 'Magia',
  'Def': 'Costituzione',
  'DefSpec': 'Scudo magico',
  'Vel': 'Destrezza',
  'Per': 'Percezione',
};

/// Le statistiche che contano in lotta (i capipalestra hanno solo queste).
const List<String> kBattleStats = ['Atk', 'AtkSpec', 'Def', 'DefSpec', 'Vel'];

/// A cosa serve ogni statistica: in lotta e fuori dalla lotta.
const Map<String, (String, String)> kStatUses = {
  'Atk': ('colpi delle mosse fisiche', 'posti nella Borsa = 8 + metà della Forza; metà Forza alle prove fisiche (Scalare)'),
  'AtkSpec': ('colpi delle mosse magiche', 'ricarica delle abilità: −1 giro con Magia 6 o più, −2 con 10 o più'),
  'Def': ('i colpi fisici che ricevi sono più deboli (6 è neutro)', 'PS massimi = 20 + Costituzione'),
  'DefSpec': ('i colpi magici che ricevi sono più deboli (6 è neutro)', '5% a punto di evitare gli effetti degli altri su di te (Trappola, Rovi, Esca tossica, Borseggio, Spavento)'),
  'Vel': ('—', 'entrare in un settore senza farsi notare'),
  'Per': ('—', 'accorgersi di chi entra nel tuo settore e trovare cose entrando in un settore'),
};
