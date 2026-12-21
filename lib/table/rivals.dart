/// Partita in solitario (dicembre 2026): un solo giocatore nel party, gli altri allenatori sono **rivali NPC** generati
/// dalla app come i capipalestra. Girano per la mappa a esagoni a ogni fase, lasciano tracce, salgono di livello ogni
/// giorno e ti sfidano sempre quando vi trovate nello stesso settore. Contano come avversari in PvP (Duellante, missione
/// "Trova e sconfiggi"). Regole pure, senza Firestore.
///
/// Dati: `Party/{codice}/rivals/{nome}` -> { name, type, level, leader: {...come un capopalestra...},
/// pos: {zone, sector}, restUntil: fase fino a cui è al rifugio dopo una sconfitta }.
/// Sullo stato del tavolo: `solo: true` e `rivals: [nomi]`.
library;

import 'dart:math';

import 'hexmap.dart';
import 'titles.dart';

const int kSoloRivals = 3; // rivali NPC in una partita in solitario
const double kRivalMoveChance = 0.67; // a ogni fase: probabilità che un rivale si sposti in un esagono vicino
const int kRivalMaxLevel = 6; // come i giocatori
const int kRivalLevelStat = 2; // a ogni livello +2 a una statistica (come i giocatori)
const int kRivalRestPhases = 1; // sconfitto: al rifugio per una fase, non si può sfidare

/// Nomi degli allenatori rivali (si pescano senza ripetizioni).
const List<String> kRivalNames = [
  'Lia', 'Teo', 'Nora', 'Ivo', 'Mira', 'Dario', 'Sole', 'Bruno', 'Greta', 'Elio', 'Vera', 'Ottavio',
];

/// Titoli che in solitario non si possono fare: niente indizi (Cacciatore di tesori), niente scommesse (Scommettitore),
/// i rivali ti notano sempre (Fantasma).
const Set<String> kSoloExcludedTitles = {TitleKey.tesori, TitleKey.scommettitore, TitleKey.fantasma};

/// È una partita in solitario?
bool isSolo(Map<String, dynamic>? st) => st?['solo'] == true;

/// I rivali NPC della partita (nomi), dallo stato del tavolo.
List<String> rivalsOf(Map<String, dynamic>? st) => [for (final r in (st?['rivals'] as List? ?? const [])) '$r'];

/// Il prossimo passo di un rivale: con [kRivalMoveChance] un esagono vicino a caso tra quelli delle regioni in gioco e
/// non bloccati ([blocked]: "zona#settore"); altrimenti resta dov'è (null).
HexCell? rivalStep(HexMap map, String zone, int sector,
    {required Set<String> inPlay, Set<String> blocked = const {}, Random? rnd}) {
  final r = rnd ?? Random();
  if (r.nextDouble() >= kRivalMoveChance) return null;
  final options = [
    for (final c in map.neighborsOf(zone, sector))
      if (inPlay.contains(c.zone) && !blocked.contains('${c.zone}#${c.sector}')) c
  ];
  if (options.isEmpty) return null;
  return options[r.nextInt(options.length)];
}

/// Dove parte un rivale: un esagono a caso fuori da Corteluce ([hub]), se ce n'è uno.
HexCell? rivalStart(HexMap map, {required Set<String> inPlay, required String hub, Set<String> taken = const {}, Random? rnd}) {
  final r = rnd ?? Random();
  final out = [
    for (final c in map.cells)
      if (inPlay.contains(c.zone) && c.zone != hub && !taken.contains('${c.zone}#${c.sector}')) c
  ];
  final any = out.isNotEmpty ? out : [for (final c in map.cells) if (inPlay.contains(c.zone)) c];
  if (any.isEmpty) return null;
  return any[r.nextInt(any.length)];
}
