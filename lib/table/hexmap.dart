/// Mappa a esagoni del Tavolo (dicembre 2026): un'unica mappa del mondo, ogni settore è un esagono e ogni regione un
/// gruppo di esagoni. Due settori sono collegati se i loro esagoni si toccano.
///
/// Regole decise: dentro la tua regione ti muovi liberamente come prima; per entrare a piedi in un'altra regione devi
/// essere in un settore il cui esagono tocca quello d'arrivo. Due regioni sono collegate se hanno esagoni che si
/// toccano (sostituisce i "Collegamenti tra zone"). Biglietto, treno e traghetto restano come prima (da passaggio a
/// passaggio). La disposizione la propone la app ([generateHexMap]) e il Master la cambia.
///
/// Dati: `Party/{codice}.hexMap` (scelta del Master) e `TableState.hexMap` (quella della partita), entrambi una lista
/// di `{q, r, z, s}` (coordinate assiali, zona, settore). Senza `hexMap` nello stato (partite iniziate prima) valgono
/// i vecchi collegamenti tra zone.
library;

import 'dart:math';

import 'sectors.dart' show SectorTypeX;
import 'zones.dart';

/// Coordinate assiali di un esagono (con la punta in alto).
class Hex {
  final int q, r;
  const Hex(this.q, this.r);

  static const dirs = [Hex(1, 0), Hex(1, -1), Hex(0, -1), Hex(-1, 0), Hex(-1, 1), Hex(0, 1)];

  Hex operator +(Hex o) => Hex(q + o.q, r + o.r);
  List<Hex> get neighbors => [for (final d in dirs) this + d];
  int distance(Hex o) => ((q - o.q).abs() + (q + r - o.q - o.r).abs() + (r - o.r).abs()) ~/ 2;

  /// Centro in pixel per esagoni di lato [size].
  Point<double> center(double size) => Point(size * sqrt(3) * (q + r / 2), size * 1.5 * r);

  /// L'esagono che contiene il punto [p] (in pixel, lato [size]).
  static Hex at(Point<double> p, double size) {
    final fq = (sqrt(3) / 3 * p.x - p.y / 3) / size;
    final fr = (2 / 3 * p.y) / size;
    final fs = -fq - fr;
    var rq = fq.round(), rr = fr.round();
    final rs = fs.round();
    final dq = (rq - fq).abs(), dr = (rr - fr).abs(), ds = (rs - fs).abs();
    if (dq > dr && dq > ds) {
      rq = -rr - rs;
    } else if (dr > ds) {
      rr = -rq - rs;
    }
    return Hex(rq, rr);
  }

  @override
  bool operator ==(Object other) => other is Hex && other.q == q && other.r == r;
  @override
  int get hashCode => Object.hash(q, r);
  @override
  String toString() => '($q,$r)';
}

/// Un settore sulla mappa.
class HexCell {
  final Hex at;
  final String zone;
  final int sector;
  const HexCell(this.at, this.zone, this.sector);
  Map<String, dynamic> toJson() => {'q': at.q, 'r': at.r, 'z': zone, 's': sector};
}

class HexMap {
  final List<HexCell> cells;
  late final Map<Hex, HexCell> _byHex = {for (final c in cells) c.at: c};
  late final Map<String, HexCell> _bySector = {for (final c in cells) _k(c.zone, c.sector): c};
  HexMap(this.cells);

  static String _k(String zone, int sector) => '$zone#$sector';

  HexCell? cellAt(Hex h) => _byHex[h];
  HexCell? cellOf(String zone, int sector) => _bySector[_k(zone, sector)];
  List<HexCell> zoneCells(String zone) => [for (final c in cells) if (c.zone == zone) c];

  /// I settori che toccano il settore [sector] di [zone].
  List<HexCell> neighborsOf(String zone, int sector) {
    final c = cellOf(zone, sector);
    if (c == null) return const [];
    return [for (final h in c.at.neighbors) if (_byHex[h] != null) _byHex[h]!];
  }

  /// I due settori si toccano?
  bool touches(String zoneA, int sectorA, String zoneB, int sectorB) {
    final a = cellOf(zoneA, sectorA), b = cellOf(zoneB, sectorB);
    return a != null && b != null && a.at.distance(b.at) == 1;
  }

  /// Le due regioni hanno esagoni che si toccano?
  bool zonesTouch(String a, String b) {
    for (final c in zoneCells(a)) {
      for (final h in c.at.neighbors) {
        if (_byHex[h]?.zone == b) return true;
      }
    }
    return false;
  }

  /// I settori di [zone] da cui si entra a piedi in [other].
  List<int> gatewaysTo(String zone, String other) => [
        for (final c in zoneCells(zone))
          if (c.at.neighbors.any((h) => _byHex[h]?.zone == other)) c.sector,
      ]..sort();

  /// Collegamenti tra regioni (chiavi "a|b" ordinate, come i vecchi collegamenti).
  Set<String> get links {
    final out = <String>{};
    for (final c in cells) {
      for (final h in c.at.neighbors) {
        final o = _byHex[h];
        if (o != null && o.zone != c.zone) out.add(([c.zone, o.zone]..sort()).join('|'));
      }
    }
    return out;
  }

  List<Map<String, dynamic>> toJson() => [for (final c in cells) c.toJson()];

  static HexMap? parse(dynamic raw) {
    if (raw is! List) return null;
    final cells = <HexCell>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final q = e['q'], r = e['r'], z = e['z'], s = e['s'];
      if (q is num && r is num && z is String && s is num) cells.add(HexCell(Hex(q.toInt(), r.toInt()), z, s.toInt()));
    }
    return HexMap(cells);
  }

  /// Sposta il settore che sta in [from] in [to]: se [to] è occupato i due si scambiano (editor del Master).
  HexMap moved(Hex from, Hex to) {
    final a = cellAt(from);
    if (a == null || from == to) return this;
    final b = cellAt(to);
    return HexMap([
      for (final c in cells)
        if (identical(c, a))
          HexCell(to, c.zone, c.sector)
        else if (b != null && identical(c, b))
          HexCell(from, c.zone, c.sector)
        else
          c,
    ]);
  }
}

/// Ordine in cui si posano i settori di una regione: prima il passaggio (la porta verso l'Hub), poi i cittadini e il
/// resto, l'impervio per ultimo (il più lontano, all'interno: lì non si arriva da fuori).
int _placeOrder(SectorType? t) => switch (t) {
      SectorType.passaggio => 0,
      SectorType.cittadino => 1,
      SectorType.rifugio => 2,
      SectorType.selvaggio => 3,
      SectorType.impervio => 4,
      null => 5,
    };

/// La disposizione proposta: l'Hub al centro, le altre regioni intorno, ognuna attaccata all'Hub con il suo settore di
/// passaggio e cresciuta verso l'esterno.
HexMap generateHexMap(Map<String, List<SectorType>> sectors, Iterable<String> zones) {
  final inPlay = zones.toSet();
  final taken = <Hex, HexCell>{};
  // l'Hub: a spirale intorno al centro, la Gilda nel mezzo
  final hub = sectors[kGuildZone] ?? kDefaultSectors[kGuildZone] ?? const [];
  final spiral = <Hex>[const Hex(0, 0), for (final d in Hex.dirs) d];
  final hubOrder = [for (var s = 1; s <= hub.length; s++) s];
  final guild = TableLayout.guildSector();
  hubOrder.sort((a, b) => a == guild ? -1 : (b == guild ? 1 : a.compareTo(b)));
  if (inPlay.contains(kGuildZone)) {
    for (var i = 0; i < hubOrder.length; i++) {
      final h = i < spiral.length ? spiral[i] : _freeNear(taken, const Hex(0, 0));
      taken[h] = HexCell(h, kGuildZone, hubOrder[i]);
    }
  }
  final biomes = [for (final z in kZones) if (z.id != kGuildZone && inPlay.contains(z.id)) z.id];
  for (var i = 0; i < biomes.length; i++) {
    final zone = biomes[i];
    final list = sectors[zone] ?? kDefaultSectors[zone] ?? const [];
    final order = [for (var s = 1; s <= list.length; s++) s]
      ..sort((a, b) => _placeOrder(list[a - 1]).compareTo(_placeOrder(list[b - 1])));
    final angle = 2 * pi * i / max(1, biomes.length) - pi / 2;
    final dir = Point(cos(angle), sin(angle));
    double score(Hex h) {
      final p = h.center(1);
      final len = sqrt(p.x * p.x + p.y * p.y);
      if (len == 0) return -1e9;
      return (p.x * dir.x + p.y * dir.y) / len * 10 + len; // nella sua direzione, poi verso l'esterno
    }

    final mine = <Hex>[];
    for (final s in order) {
      // il primo esagono tocca la parte già posata (l'Hub); gli altri toccano la regione stessa
      final hubCells = [for (final c in taken.values) if (c.zone == kGuildZone) c.at];
      final base = mine.isNotEmpty ? mine : (hubCells.isNotEmpty ? hubCells : taken.keys);
      final options = {
        for (final c in base)
          for (final n in c.neighbors)
            if (!taken.containsKey(n)) n,
      }.toList();
      if (options.isEmpty && mine.isEmpty) {
        options.addAll({for (final c in taken.keys) for (final n in c.neighbors) if (!taken.containsKey(n)) n});
      }
      if (options.isEmpty) options.add(_freeNear(taken, mine.isEmpty ? const Hex(0, 0) : mine.last));
      // la porta: nella sua direzione; poi la regione cresce compatta (più vicini suoi), sempre verso la sua direzione
      double grow(Hex h) => mine.isEmpty ? score(h) : h.neighbors.where(mine.contains).length * 4 + score(h) / 5;
      options.sort((a, b) => grow(b).compareTo(grow(a)));
      // dopo la porta si cresce senza toccare altre regioni, se si può (resta una sola porta)
      final pick = mine.isEmpty
          ? options.first
          : options.firstWhere(
              (h) => h.neighbors.every((n) => taken[n] == null || taken[n]!.zone == zone),
              orElse: () => options.first,
            );
      taken[pick] = HexCell(pick, zone, s);
      mine.add(pick);
    }
  }
  return HexMap(taken.values.toList());
}

Hex _freeNear(Map<Hex, HexCell> taken, Hex from) {
  for (var radius = 1; radius < 50; radius++) {
    for (var q = -radius; q <= radius; q++) {
      for (var r = -radius; r <= radius; r++) {
        final h = Hex(from.q + q, from.r + r);
        if (h.distance(from) == radius && !taken.containsKey(h)) return h;
      }
    }
  }
  return Hex(from.q + 50, from.r);
}

/// La mappa per la partita: solo le regioni in gioco e i settori che esistono; i settori che mancano (il Master ne ha
/// aggiunti) si posano accanto alla loro regione.
HexMap normalizeHexMap(HexMap map, Map<String, List<SectorType>> sectors, Iterable<String> zones) {
  final inPlay = zones.toSet();
  int count(String z) => (sectors[z] ?? kDefaultSectors[z] ?? const []).length;
  final taken = <Hex, HexCell>{};
  final seen = <String>{};
  for (final c in map.cells) {
    if (!inPlay.contains(c.zone) || c.sector < 1 || c.sector > count(c.zone)) continue;
    if (taken.containsKey(c.at) || !seen.add('${c.zone}#${c.sector}')) continue;
    taken[c.at] = c;
  }
  for (final z in inPlay) {
    for (var s = 1; s <= count(z); s++) {
      if (seen.contains('$z#$s')) continue;
      final own = [for (final c in taken.values) if (c.zone == z) c.at];
      final options = {
        for (final c in (own.isEmpty ? taken.keys : own))
          for (final n in c.neighbors)
            if (!taken.containsKey(n)) n,
      }.toList();
      final h = options.isEmpty ? _freeNear(taken, const Hex(0, 0)) : (options..sort((a, b) => b.distance(const Hex(0, 0)).compareTo(a.distance(const Hex(0, 0))))).first;
      taken[h] = HexCell(h, z, s);
      seen.add('$z#$s');
    }
  }
  return HexMap(taken.values.toList());
}

/// Le regioni senza nessun collegamento a piedi con le altre (avviso nell'editor del Master).
List<String> isolatedZones(HexMap map, Iterable<String> zones) => [
      for (final z in zones)
        if (!zones.any((o) => o != z && map.zonesTouch(z, o))) z,
    ];

/// Una regione divisa in pezzi che non si toccano (avviso nell'editor: dentro la regione ci si muove lo stesso).
bool zoneSplit(HexMap map, String zone) {
  final cells = map.zoneCells(zone).map((c) => c.at).toSet();
  if (cells.length <= 1) return false;
  final seen = <Hex>{cells.first};
  final todo = [cells.first];
  while (todo.isNotEmpty) {
    for (final n in todo.removeLast().neighbors) {
      if (cells.contains(n) && seen.add(n)) todo.add(n);
    }
  }
  return seen.length != cells.length;
}

/// Testo di un settore sulla mappa: "Altafronda · Rifugio 2".
String hexLabel(HexCell c) => '${zoneSpec(c.zone).name} · ${TableLayout.typeOf(c.zone, c.sector)?.label ?? 'settore'} ${c.sector}';
