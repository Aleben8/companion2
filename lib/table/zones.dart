import '../mode.dart';
import 'hexmap.dart';
import 'sectors.dart' show SectorTypeX;

/// Le 8 macro-zone della mappa da tavolo: un Hub centrale e 7 biomi.
/// `type` = tipo dominante del bioma (colori, capi di zona, leggendari).
/// Il numero di settori e il loro tipo stanno in [kDefaultSectors] e li può cambiare il Master
/// (riquadro Master > "Settori delle zone"): [sectors] legge sempre la disposizione in uso.
class ZoneSpec {
  final String id;
  final String name;
  final String type;
  final List<String> legendaries;
  const ZoneSpec(this.id, this.name, this.type, this.legendaries);

  /// Numero di settori della zona nella partita corrente (dal vivo sono sempre i 4 spicchi N/E/S/O).
  int get sectors => TableLayout.count(id);
}

const List<ZoneSpec> kZones = [
  ZoneSpec('hub', 'Corteluce', 'Normale', ['Mewtwo']),
  ZoneSpec('canyon', 'Rocca D’Ocra', 'Roccia', ['Regirock', 'Landorus']),
  ZoneSpec('giungla', 'Giungla', 'Erba', ['Celebi', 'Virizion']),
  ZoneSpec('neve', 'Regione innevata', 'Ghiaccio', ['Articuno', 'Regice']),
  ZoneSpec('vulcano', 'Vulcano', 'Fuoco', ['Moltres', 'Entei', 'Reshiram']),
  ZoneSpec('campi', 'Campi e fattoria', 'Normale', ['Mew', 'Shaymin']),
  ZoneSpec('isola', 'Isola dei relitti', 'Acqua', ['Kyogre', 'Suicune']),
  ZoneSpec('colline', 'Colline ventose', 'Volante', ['Zapdos', 'Lugia', 'Rayquaza']),
];

/// Collegamenti PROPOSTI tra le zone (letti dalla mappa). Il Master li può cambiare dal riquadro
/// "Collegamenti tra zone" della tab Tavolo: qui c'è solo il punto di partenza.
const List<List<String>> kDefaultLinks = [
  ['hub', 'canyon'],
  ['hub', 'giungla'],
  ['hub', 'neve'],
  ['hub', 'campi'],
  ['hub', 'isola'],
  ['giungla', 'vulcano'],
  ['giungla', 'neve'],
  ['giungla', 'colline'],
  ['neve', 'campi'],
  ['canyon', 'colline'],
];

ZoneSpec zoneSpec(String id) => kZones.firstWhere((z) => z.id == id, orElse: () => kZones.first);

// =============================================================================
//  Settori
// =============================================================================

/// Tipo di un settore (effetti in `lib/table/sectors.dart`).
enum SectorType { cittadino, selvaggio, impervio, rifugio, passaggio }

/// Disposizione PROPOSTA: 30 settori in tutto. Il Master la cambia dal riquadro Master.
const Map<String, List<SectorType>> kDefaultSectors = {
  'hub': [SectorType.cittadino, SectorType.cittadino, SectorType.cittadino, SectorType.rifugio, SectorType.passaggio],
  'giungla': [SectorType.cittadino, SectorType.rifugio, SectorType.passaggio, SectorType.selvaggio],
  'canyon': [SectorType.cittadino, SectorType.rifugio, SectorType.passaggio, SectorType.impervio],
  'neve': [SectorType.cittadino, SectorType.rifugio, SectorType.passaggio, SectorType.impervio],
  'vulcano': [SectorType.cittadino, SectorType.rifugio, SectorType.passaggio, SectorType.impervio],
  'campi': [SectorType.cittadino, SectorType.rifugio, SectorType.passaggio],
  'colline': [SectorType.cittadino, SectorType.rifugio, SectorType.passaggio],
  'isola': [SectorType.cittadino, SectorType.rifugio, SectorType.passaggio],
};

const int kMinSectors = 1;
const int kMaxSectors = 8;
const int kLiveSectors = 4; // dal vivo: i 4 spicchi del cerchio
const String kGuildZone = 'hub'; // la Gilda (rifornimento principale) sta nell'Hub centrale

/// Disposizione dei settori e biomi della partita corrente (tavolo).
/// La aggiorna in tempo reale l'osservatore della tab Tavolo dallo stato della partita
/// (o, prima dell'avvio, dal documento del party); i servizi la ricaricano con `TableService.loadLayout`.
class TableLayout {
  static Map<String, List<SectorType>> sectors = kDefaultSectors;

  /// Zone in gioco (l'Hub c'è sempre). null = tutte (es. partita avviata prima dei biomi, o dal vivo).
  static Set<String>? biomes;

  /// Mappa a esagoni della partita (lib/table/hexmap.dart). null = partita iniziata prima della mappa
  /// (valgono i vecchi collegamenti tra zone) o partita non avviata.
  static HexMap? hexMap;

  static int count(String zone) => kTableMode ? (sectors[zone] ?? kDefaultSectors[zone] ?? const []).length : kLiveSectors;

  /// Tipo del settore [n] (1..N) della zona; null dal vivo o se il settore non esiste.
  /// Titolo di un settore nei testi per i giocatori: il nome del punto del capopalestra
  /// (es. "Bordo del cratere"), altrimenti il tipo e il numero (es. "Cittadino 2").
  static String title(String zone, int n) {
    if (isGuild(zone, n)) return 'La Gilda';
    final gym = gymPlace(zone, n);
    if (gym != null) return gym;
    final t = typeOf(zone, n);
    return t == null ? 'settore $n' : '${t.label} $n';
  }

  /// Settore del capopalestra della zona: il primo del tipo scelto in [kZoneGyms] (se la disposizione
  /// del Master non ne ha, il settore 1). Null dal vivo o per zone senza capopalestra.
  static int? gymSector(String zone) {
    final g = kZoneGyms[zone];
    if (g == null || !kTableMode) return null;
    return firstOf(zone, g.sectorType) ?? 1;
  }

  /// La Gilda: il settore dell'Hub da cui partono tutti, con il rifornimento principale (Mercato centrale).
  /// È il primo settore cittadino dell'Hub che non è del capopalestra
  /// (con la disposizione di partenza il 2); se non ce n'è, il primo cittadino, altrimenti il settore 1.
  static int guildSector() {
    final list = sectors[kGuildZone] ?? kDefaultSectors[kGuildZone] ?? const [];
    final gym = gymSector(kGuildZone);
    for (var i = 0; i < list.length; i++) {
      if (list[i] == SectorType.cittadino && i + 1 != gym) return i + 1;
    }
    return firstOf(kGuildZone, SectorType.cittadino) ?? 1;
  }

  /// Il settore [n] di [zone] è la Gilda? (solo al tavolo)
  static bool isGuild(String zone, int n) => kTableMode && zone == kGuildZone && n == guildSector();

  /// Nome del punto se il settore [n] è quello del capopalestra.
  static String? gymPlace(String zone, int n) => gymSector(zone) == n ? kZoneGyms[zone]?.place : null;

  static SectorType? typeOf(String zone, int n) {
    if (!kTableMode) return null;
    final list = sectors[zone] ?? kDefaultSectors[zone] ?? const [];
    return n >= 1 && n <= list.length ? list[n - 1] : null;
  }

  /// Primo settore di quel tipo nella zona (es. il passaggio dove arrivano Biglietto, treno e traghetto).
  static int? firstOf(String zone, SectorType t) {
    final list = sectors[zone] ?? kDefaultSectors[zone] ?? const [];
    final i = list.indexOf(t);
    return i < 0 ? null : i + 1;
  }

  static bool inPlay(String zone) => !kTableMode || biomes == null || biomes!.contains(zone);

  static List<ZoneSpec> get zonesInPlay => [for (final z in kZones) if (inPlay(z.id)) z];

  // ---- conversione da/per Firestore: { zoneId: ['cittadino', ...] }
  static Map<String, List<SectorType>> parse(dynamic raw) {
    if (raw is! Map) return kDefaultSectors;
    final out = <String, List<SectorType>>{...kDefaultSectors};
    raw.forEach((k, v) {
      if (v is List && v.isNotEmpty) {
        out['$k'] = [for (final s in v) SectorType.values.firstWhere((t) => t.name == '$s', orElse: () => SectorType.cittadino)];
      }
    });
    return out;
  }

  static Map<String, List<String>> encode(Map<String, List<SectorType>> l) =>
      {for (final e in l.entries) e.key: [for (final t in e.value) t.name]};
}

/// Capipalestra del tavolo: uno per zona, del tipo della zona, nel suo punto più caratteristico.
/// Il settore è il primo del tipo indicato nella disposizione in uso; il nome del punto diventa il
/// titolo di quel settore.
class ZoneGym {
  final SectorType sectorType;
  final String place;
  const ZoneGym(this.sectorType, this.place);
}

const Map<String, ZoneGym> kZoneGyms = {
  'hub': ZoneGym(SectorType.cittadino, 'Piazza centrale'),
  'canyon': ZoneGym(SectorType.impervio, 'Gola del canyon'),
  'giungla': ZoneGym(SectorType.selvaggio, 'Albero millenario'),
  'neve': ZoneGym(SectorType.impervio, 'Ghiacciaio'),
  'vulcano': ZoneGym(SectorType.impervio, 'Bordo del cratere'),
  'campi': ZoneGym(SectorType.cittadino, 'La fattoria'),
  'isola': ZoneGym(SectorType.passaggio, 'Relitto del porto'),
  'colline': ZoneGym(SectorType.passaggio, 'Picco dei venti'),
};

