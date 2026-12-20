/// Sentire le lotte vicine (rumore-lotte.md): ogni lotta ha un rumore da 1 a 3 che può solo salire; i giocatori
/// vicini sulla mappa a esagoni la sentono se la loro Percezione è abbastanza alta, senza tiri di dado.
///
/// Decisioni di Ale (20 dicembre 2026): la tabella del documento (danno della mossa 4/6, colpo Forte, Forte e
/// Imbloccabile, KO), anche le lotte con i selvatici, al margine alto si riconosce il tipo della mossa, solo al tavolo.
library;

import 'dart:math';

import 'hexmap.dart';

const int kNoiseLoudDmg = 4; // mossa con danno 4 o più: rumore 2 (vivace)
const int kNoiseFuriousDmg = 6; // mossa con danno 6 o più: rumore 3 (furiosa)
const int kNoiseBase = 6; // soglia: Percezione + rumore × 2 ≥ 6 + distanza × 2
const int kNoiseMaxDistance = 4; // oltre questa distanza non si controlla nemmeno (serve Percezione ≥ 8 + …)

/// Rumore di un attacco lanciato: [dmg] è il danno della mossa (1–7), [category] la categoria del colpo.
int attackNoise(int dmg, String category) {
  if (dmg >= kNoiseFuriousDmg || category == 'Forte e Imbloccabile') return 3;
  if (dmg >= kNoiseLoudDmg || category == 'Forte') return 2;
  return 1;
}

/// Quanto si supera la soglia (negativo = non si sente). [distance] in esagoni (≥ 1).
int noiseMargin(int perception, int noise, int distance) => perception + noise * 2 - kNoiseBase - distance * 2;

/// Cosa si capisce secondo il margine: 0 = solo la direzione, 1 = anche distanza e intensità, 2 = anche il tipo della mossa.
int noiseTier(int margin) => margin >= 6 ? 2 : (margin >= 3 ? 1 : 0);

String noiseLabel(int noise) => switch (noise) { >= 3 => 'furiosa', 2 => 'vivace', _ => 'normale' };

/// Direzione da [from] verso [to] (punti cardinali, come sulla mappa: nord in alto).
String hexDirection(Hex from, Hex to) {
  final a = from.center(1), b = to.center(1);
  final deg = atan2(-(b.y - a.y), b.x - a.x) * 180 / pi; // 0 = est, 90 = nord
  const names = ['est', 'nord-est', 'nord', 'nord-ovest', 'ovest', 'sud-ovest', 'sud', 'sud-est'];
  final i = (((deg + 360 + 22.5) % 360) ~/ 45).toInt();
  return names[i % 8];
}

/// Indice del lato dell'esagono (Hex.dirs: E, NE, NO, O, SO, SE) che guarda verso [to]: per illuminare il bordo.
int hexSide(Hex from, Hex to) {
  final a = from.center(1), b = to.center(1);
  final deg = atan2(-(b.y - a.y), b.x - a.x) * 180 / pi; // i lati stanno a 0, 60, 120, ... gradi
  return (((deg + 360 + 30) % 360) ~/ 60).toInt() % 6;
}

/// Il testo dell'avviso per chi sente.
String noiseText({required int tier, required int noise, required int distance, required String direction, String? moveType}) {
  final where = distance == 1 ? 'nel settore accanto' : 'a $distance settori da te';
  return switch (tier) {
    0 => '👂 Senti rumori di lotta verso $direction.',
    1 => '👂 Una lotta ${noiseLabel(noise)} $where, verso $direction.',
    _ => '👂 Una lotta ${noiseLabel(noise)} $where, verso $direction.'
        '${moveType == null || moveType.isEmpty ? '' : ' Riconosci il fragore di una mossa di tipo ${_cap(moveType)}.'}',
  };
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
