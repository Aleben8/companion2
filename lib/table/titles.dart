/// I titoli segreti (pilot-2.md, sezione 0): a inizio partita ognuno ne riceve 2 di gruppi diversi; vince chi li
/// completa per primo entrambi. Regole pure, senza Firestore: definizioni, avanzamento, assegnazione.
///
/// Dati: `Party/{codice}/players/{uid}` -> { titles: [k1, k2], titlesDone: [...], titlesRevealed: [...] };
/// contatori su `Users/{uid}`: gameBadges, pvpBeaten, legendaryBeaten, catchFamilies, zonesVisited, localsZones,
/// coins, betNet, stealthWins, gameLevel. Gli indizi in mano vengono da `Party/{codice}/clues`.
library;

import 'dart:math';

class TitleGroup {
  static const lotta = 'lotta', esplorazione = 'esplorazione', astuzia = 'astuzia';
  static String label(String g) => switch (g) { lotta => 'Lotta', esplorazione => 'Esplorazione', _ => 'Astuzia' };
}

class TitleKey {
  static const campione = 'campione',
      duellante = 'duellante',
      leggende = 'leggende',
      domatore = 'domatore',
      tesori = 'tesori',
      esploratore = 'esploratore',
      magnate = 'magnate',
      scommettitore = 'scommettitore',
      fantasma = 'fantasma',
      sapiente = 'sapiente';
}

// ---- soglie (da tarare) --------------------------------------------------------------
const int kTitleBadges = 4; // Campione: medaglie (al massimo i capipalestra in gioco)
const int kTitlePvp = 3; // Duellante: giocatori diversi battuti (al massimo gli altri giocatori)
const int kTitleFamilies = 5; // Domatore: famiglie diverse catturate...
const Set<String> kRareFamilies = {'arcano', 'acciaio', 'notte', 'spirito'}; // ...di cui almeno una rara
const int kTitleClues = 3; // Cacciatore di tesori: i propri indizi
const int kTitleLocalsZones = 4; // Esploratore: regioni dove hai parlato con i locali (al massimo quelle in gioco)
const int kTitleCoins = 40; // Magnate: monete in tasca nello stesso momento
const int kTitleBetNet = 15; // Scommettitore: guadagno netto con le scommesse
const int kTitleStealth = 5; // Fantasma: ingressi non notati in un settore con un altro giocatore
const int kTitleLevel = 5; // Sapiente: livello

const int kDefaultGameDays = 3; // durata indicativa della partita (la chiude il Master)
const int kTitleLegendaries = 2; // il leggendario compare almeno 2 volte a partita (Cacciatore di leggende)

class TitleDef {
  final String key, name, group, howTo;
  final bool hard, easy;
  const TitleDef(this.key, this.name, this.group, this.howTo, {this.hard = false, this.easy = false});
}

const List<TitleDef> kTitles = [
  TitleDef(TitleKey.campione, 'Campione', TitleGroup.lotta, 'Vinci $kTitleBadges medaglie (capipalestra battuti per la prima volta)'),
  TitleDef(TitleKey.duellante, 'Duellante', TitleGroup.lotta, 'Batti $kTitlePvp giocatori diversi in PvP'),
  TitleDef(TitleKey.leggende, 'Cacciatore di leggende', TitleGroup.lotta, 'Batti un leggendario', hard: true),
  TitleDef(TitleKey.domatore, 'Domatore', TitleGroup.esplorazione,
      'Cattura Pokémon di $kTitleFamilies famiglie diverse, di cui almeno una rara (Arcano, Acciaio, Notte o Spirito)'),
  TitleDef(TitleKey.tesori, 'Cacciatore di tesori', TitleGroup.esplorazione, 'Trova i tuoi $kTitleClues indizi'),
  TitleDef(TitleKey.esploratore, 'Esploratore', TitleGroup.esplorazione,
      'Metti piede in tutte le regioni in gioco e parla con i locali in almeno $kTitleLocalsZones',
      easy: true),
  TitleDef(TitleKey.magnate, 'Magnate', TitleGroup.astuzia, 'Abbi $kTitleCoins monete in tasca nello stesso momento'),
  TitleDef(TitleKey.scommettitore, 'Scommettitore', TitleGroup.astuzia, 'Vinci in tutto $kTitleBetNet monete con le scommesse (guadagno netto)'),
  TitleDef(TitleKey.fantasma, 'Fantasma', TitleGroup.astuzia,
      'Entra $kTitleStealth volte in un settore dove c’è un altro giocatore senza farti notare',
      hard: true),
  TitleDef(TitleKey.sapiente, 'Sapiente', TitleGroup.astuzia, 'Raggiungi il livello $kTitleLevel', easy: true),
];

TitleDef? titleDef(String key) {
  for (final t in kTitles) {
    if (t.key == key) return t;
  }
  return null;
}

/// Il contesto della partita che serve per le soglie.
class TitleContext {
  final List<String> zonesInPlay; // regioni in gioco (Hub compreso)
  final int gymsInPlay; // capipalestra in gioco
  final int players; // giocatori del party
  const TitleContext({required this.zonesInPlay, required this.gymsInPlay, required this.players});
}

class TitleProgress {
  final TitleDef def;
  final double ratio; // 0..1
  final bool done;
  final String label; // "2/4 medaglie"
  const TitleProgress(this.def, this.ratio, this.done, this.label);
  int get percent => (ratio * 100).round();
}

int _n(dynamic v) => v is num ? v.toInt() : 0;
Set<String> _set(dynamic v) => {if (v is List) for (final x in v) '$x'};

TitleProgress _count(TitleDef d, int have, int need, String what) {
  final n = max(1, need);
  return TitleProgress(d, (have / n).clamp(0, 1).toDouble(), have >= n, '${min(have, n)}/$n $what');
}

/// Avanzamento di un titolo per [user] (`Users/{uid}`). [cluesInHand]: i suoi indizi in mano.
TitleProgress titleProgress(String key, Map<String, dynamic>? user, {required int cluesInHand, required TitleContext ctx}) {
  final d = titleDef(key) ?? kTitles.first;
  switch (key) {
    case TitleKey.campione:
      return _count(d, _set(user?['gameBadges']).length, min(kTitleBadges, max(1, ctx.gymsInPlay)), 'medaglie');
    case TitleKey.duellante:
      return _count(d, _set(user?['pvpBeaten']).length, min(kTitlePvp, max(1, ctx.players - 1)), 'giocatori battuti');
    case TitleKey.leggende:
      final ok = user?['legendaryBeaten'] == true;
      return TitleProgress(d, ok ? 1 : 0, ok, ok ? 'leggendario battuto' : 'nessun leggendario battuto');
    case TitleKey.domatore:
      final fams = _set(user?['catchFamilies']);
      final rare = fams.any(kRareFamilies.contains);
      final have = min(fams.length, kTitleFamilies);
      return TitleProgress(d, (have + (rare ? 1 : 0)) / (kTitleFamilies + 1), fams.length >= kTitleFamilies && rare,
          '$have/$kTitleFamilies famiglie · rara ${rare ? '✓' : '✗'}');
    case TitleKey.tesori:
      return _count(d, cluesInHand, kTitleClues, 'indizi');
    case TitleKey.esploratore:
      final zones = ctx.zonesInPlay.toSet();
      final visited = _set(user?['zonesVisited']).intersection(zones).length;
      final locals = _set(user?['localsZones']).intersection(zones).length;
      final needL = min(kTitleLocalsZones, max(1, zones.length));
      final ratio = (visited + min(locals, needL)) / max(1, zones.length + needL);
      return TitleProgress(d, ratio.clamp(0, 1).toDouble(), visited >= zones.length && locals >= needL,
          '${min(visited, zones.length)}/${zones.length} regioni · locali ${min(locals, needL)}/$needL');
    case TitleKey.magnate:
      return _count(d, _n(user?['coins']), kTitleCoins, 'monete');
    case TitleKey.scommettitore:
      return _count(d, max(0, _n(user?['betNet'])), kTitleBetNet, 'monete vinte');
    case TitleKey.fantasma:
      return _count(d, _n(user?['stealthWins']), kTitleStealth, 'ingressi non notati');
    case TitleKey.sapiente:
      return _count(d, max(1, _n(user?['gameLevel'])), kTitleLevel, 'livello');
  }
  return TitleProgress(d, 0, false, '');
}

/// Assegna 2 titoli a testa: di gruppi diversi, al massimo uno difficile; fino a 5 giocatori tutti diversi, da 6 in su
/// ogni titolo al massimo a 2 giocatori. Restituisce uid → [titolo, titolo].
Map<String, List<String>> assignTitles(List<String> uids, {Random? rnd}) {
  final r = rnd ?? Random();
  final cap = uids.length <= 5 ? 1 : 2;
  for (var attempt = 0; attempt < 500; attempt++) {
    final used = <String, int>{};
    final out = <String, List<String>>{};
    var ok = true;
    for (final u in uids) {
      final pairs = <List<TitleDef>>[];
      for (var i = 0; i < kTitles.length; i++) {
        for (var j = i + 1; j < kTitles.length; j++) {
          final a = kTitles[i], b = kTitles[j];
          if (a.group == b.group || (a.hard && b.hard)) continue;
          if ((used[a.key] ?? 0) >= cap || (used[b.key] ?? 0) >= cap) continue;
          pairs.add([a, b]);
        }
      }
      if (pairs.isEmpty) {
        ok = false;
        break;
      }
      // prima i titoli meno usati, così da 6 giocatori in su le ripetizioni si spargono
      final least = pairs.map((p) => (used[p[0].key] ?? 0) + (used[p[1].key] ?? 0)).reduce(min);
      final best = [for (final p in pairs) if ((used[p[0].key] ?? 0) + (used[p[1].key] ?? 0) == least) p];
      final pick = best[r.nextInt(best.length)];
      for (final t in pick) {
        used[t.key] = (used[t.key] ?? 0) + 1;
      }
      out[u] = [pick[0].key, pick[1].key]..shuffle(r);
    }
    if (ok) return out;
  }
  throw StateError('Impossibile assegnare i titoli');
}

/// Riga della classifica a fine partita: titoli completati, poi percentuale nel migliore dei titoli che mancano,
/// poi livello.
int compareTitleRows(Map<String, dynamic> a, Map<String, dynamic> b) {
  for (final k in ['done', 'percent', 'level']) {
    final c = _n(b[k]).compareTo(_n(a[k]));
    if (c != 0) return c;
  }
  return 0;
}
