import 'dart:math';

import 'package:flutter/material.dart';

import '../table/hexmap.dart';
import '../table/sectors.dart';
import '../table/zones.dart';
import '../theme.dart';

/// Colore di ogni regione sulla mappa a esagoni (le regioni dello stesso tipo devono restare distinguibili).
const Map<String, Color> kZoneColors = {
  'hub': Color(0xFF8D7B68),
  'canyon': Color(0xFFC0703A),
  'giungla': Color(0xFF3F9A4F),
  'neve': Color(0xFF6FB4D8),
  'vulcano': Color(0xFFD64535),
  'campi': Color(0xFFD9B23F),
  'isola': Color(0xFF2F6FBF),
  'colline': Color(0xFF8E6CC0),
};

Color zoneColor(String zone) => kZoneColors[zone] ?? const Color(0xFF9AA0A8);

/// La mappa a esagoni del Tavolo: un esagono per settore, colorato con la sua regione, con l'icona del tipo e il
/// numero. Si ingrandisce con due dita. Toccando un esagono si chiama [onTap] (anche sugli esagoni vuoti se
/// [showEmpty], per l'editor del Master).
class HexMapView extends StatelessWidget {
  final HexMap map;
  final Hex? selected;
  final String? hereZone;
  final int? hereSector;
  final bool Function(HexCell c)? reachable; // null = tutti colorati (editor)
  final Set<String> blocked; // 'zona#settore'
  final Set<String> legendary; // 'zona#settore'
  final bool showEmpty;
  final ValueChanged<Hex> onTap;

  /// Lotte sentite (rumore-lotte.md): con [HeardFight.tier] ≥ 1 il segno ⚔ sull'esagono della lotta; con 0 si
  /// illumina solo il lato del proprio esagono verso la lotta.
  final List<HeardFight> heard;
  final double maxHeight;

  const HexMapView({
    super.key,
    required this.map,
    required this.onTap,
    this.selected,
    this.hereZone,
    this.hereSector,
    this.reachable,
    this.blocked = const {},
    this.legendary = const {},
    this.showEmpty = false,
    this.maxHeight = 420,
    this.heard = const [],
  });

  static const double _size = 30; // lato dell'esagono (prima della scala)

  /// Esagoni da disegnare: quelli occupati e, nell'editor, un giro di vuoti intorno.
  List<Hex> get _drawn {
    final occupied = [for (final c in map.cells) c.at];
    if (!showEmpty) return occupied;
    return {
      ...occupied,
      for (final h in occupied) ...h.neighbors,
      if (occupied.isEmpty) const Hex(0, 0),
    }.toList();
  }

  @override
  Widget build(BuildContext context) {
    final hexes = _drawn;
    var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
    for (final h in hexes) {
      final c = h.center(_size);
      minX = min(minX, c.x);
      minY = min(minY, c.y);
      maxX = max(maxX, c.x);
      maxY = max(maxY, c.y);
    }
    final w = maxX - minX + _size * sqrt(3) + 8, h = maxY - minY + _size * 2 + 8;
    final origin = Offset(-minX + _size * sqrt(3) / 2 + 4, -minY + _size + 4);
    return LayoutBuilder(builder: (context, box) {
      final scale = min(box.maxWidth / w, maxHeight / h);
      final canvas = Size(w * scale, h * scale);
      return Center(
        child: SizedBox(
          width: canvas.width,
          height: canvas.height,
          child: ClipRect(
            child: InteractiveViewer(
              maxScale: 3,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  final p = d.localPosition / scale - origin;
                  final hex = Hex.at(Point(p.dx, p.dy), _size);
                  if (map.cellAt(hex) != null || (showEmpty && hexes.contains(hex))) onTap(hex);
                },
                child: CustomPaint(
                  size: canvas,
                  painter: _HexPainter(this, hexes, origin, scale, Pal.ink),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Una lotta sentita, per la mappa.
class HeardFight {
  final Hex at; // esagono della lotta
  final Hex from; // il tuo esagono quando l'hai sentita
  final int side; // lato di [from] verso la lotta
  final int tier;
  const HeardFight({required this.at, required this.from, required this.side, required this.tier});
}

class _HexPainter extends CustomPainter {
  final HexMapView v;
  final List<Hex> hexes;
  final Offset origin;
  final double scale;
  final Color ink;
  _HexPainter(this.v, this.hexes, this.origin, this.scale, this.ink);

  static const _size = HexMapView._size;

  Path _hex(Offset c, double r) {
    final p = Path();
    for (var i = 0; i < 6; i++) {
      final a = pi / 180 * (60 * i - 30);
      final pt = c + Offset(r * cos(a), r * sin(a));
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  void _icon(Canvas canvas, IconData icon, Offset c, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(fontSize: size, fontFamily: icon.fontFamily, package: icon.fontPackage, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  void _text(Canvas canvas, String t, Offset c, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(scale);
    canvas.translate(origin.dx, origin.dy);
    for (final h in hexes) {
      final pt = h.center(_size);
      final c = Offset(pt.x, pt.y);
      final cell = v.map.cellAt(h);
      if (cell == null) {
        canvas.drawPath(
            _hex(c, _size - 2),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = ink.withOpacity(0.25));
        if (v.selected == h) {
          canvas.drawPath(_hex(c, _size - 2), Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = ink);
        }
        continue;
      }
      final key = '${cell.zone}#${cell.sector}';
      final here = cell.zone == v.hereZone && cell.sector == v.hereSector;
      final on = v.reachable == null || here || v.reachable!(cell);
      final base = zoneColor(cell.zone);
      final fill = on ? base : Color.lerp(base, const Color(0xFFD5D9DE), 0.72)!;
      canvas.drawPath(_hex(c, _size - 1.5), Paint()..color = fill);
      // bordo: spesso tra regioni diverse, sottile dentro la regione
      for (var i = 0; i < 6; i++) {
        final n = v.map.cellAt(h + Hex.dirs[i]);
        if (n != null && n.zone == cell.zone) continue;
        // il lato verso la direzione i (dirs: E, NE, NO, O, SO, SE) sta tra gli angoli i-1 e i (angoli a -30+60k)
        final a1 = pi / 180 * (-60 * i + 30), a0 = pi / 180 * (-60 * i - 30);
        canvas.drawLine(
          c + Offset((_size - 1.5) * cos(a0), (_size - 1.5) * sin(a0)),
          c + Offset((_size - 1.5) * cos(a1), (_size - 1.5) * sin(a1)),
          Paint()
            ..strokeWidth = 2.2
            ..color = Colors.black.withOpacity(on ? 0.35 : 0.15),
        );
      }
      final fg = on ? Colors.white : const Color(0xFF7A8088);
      final type = TableLayout.typeOf(cell.zone, cell.sector);
      final isBlocked = v.blocked.contains(key);
      final icon = isBlocked
          ? Icons.block
          : v.legendary.contains(key)
              ? Icons.bolt
              : TableLayout.isGuild(cell.zone, cell.sector)
                  ? Icons.shield
                  : TableLayout.gymSector(cell.zone) == cell.sector
                      ? Icons.emoji_events
                      : (type?.icon ?? Icons.place);
      _icon(canvas, icon, c - const Offset(0, 5), 20, fg);
      _text(canvas, '${cell.sector}', c + const Offset(0, 14), 10, fg);
      if (here) {
        canvas.drawPath(_hex(c, _size - 4), Paint()..style = PaintingStyle.stroke..strokeWidth = 3.5..color = Pal.accent);
        canvas.drawCircle(c + const Offset(14, -14), 7, Paint()..color = Pal.accent);
        _icon(canvas, Icons.person, c + const Offset(14, -14), 11, Colors.white);
      }
      if (v.selected == h) {
        canvas.drawPath(_hex(c, _size - 1.5), Paint()..style = PaintingStyle.stroke..strokeWidth = 3.5..color = ink);
      }
    }
    // lotte sentite: ⚔ sull'esagono della lotta, oppure il lato del tuo esagono verso il rumore
    const fightColor = Color(0xFFFF7A1A);
    for (final f in v.heard) {
      if (f.tier >= 1) {
        final pt = f.at.center(_size);
        final c = Offset(pt.x, pt.y);
        canvas.drawPath(_hex(c, _size - 3), Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = fightColor);
        canvas.drawCircle(c + const Offset(-14, -14), 9, Paint()..color = fightColor);
        _icon(canvas, Icons.sports_mma, c + const Offset(-14, -14), 12, Colors.white);
      } else {
        final pt = f.from.center(_size);
        final c = Offset(pt.x, pt.y);
        final a0 = pi / 180 * (-60 * f.side - 30), a1 = pi / 180 * (-60 * f.side + 30);
        const r = _size - 2;
        canvas.drawLine(
          c + Offset(r * cos(a0), r * sin(a0)),
          c + Offset(r * cos(a1), r * sin(a1)),
          Paint()
            ..strokeWidth = 5
            ..strokeCap = StrokeCap.round
            ..color = fightColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HexPainter old) => true;
}

/// Legenda sotto la mappa: un pallino colorato per regione (con ⚠️ se c'è un evento) e cosa vogliono dire i segni.
class HexLegend extends StatelessWidget {
  final Iterable<String> zones;
  final Set<String> eventZones;
  final bool markers; // anche i segni (tu, Gilda, capopalestra, bloccato, leggendario)
  const HexLegend({super.key, required this.zones, this.eventZones = const {}, this.markers = true});

  @override
  Widget build(BuildContext context) {
    Widget item(Widget lead, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          lead,
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        ]);
    Widget ic(IconData i) => Icon(i, size: 14, color: Pal.sub);
    return Wrap(spacing: 10, runSpacing: 4, children: [
      for (final z in zones)
        item(
          Container(width: 12, height: 12, decoration: BoxDecoration(color: zoneColor(z), shape: BoxShape.circle)),
          '${eventZones.contains(z) ? '⚠️ ' : ''}${zoneSpec(z).name}',
        ),
      if (markers) ...[
        item(const Icon(Icons.person, size: 14, color: Pal.accent), 'tu'),
        item(ic(Icons.shield), 'Gilda'),
        item(ic(Icons.emoji_events), 'capopalestra'),
        item(ic(Icons.block), 'bloccato'),
        item(ic(Icons.bolt), 'leggendario'),
        item(const Icon(Icons.sports_mma, size: 14, color: Color(0xFFFF7A1A)), 'lotta sentita'),
        for (final t in SectorType.values) item(ic(t.icon), t.label),
      ],
    ]);
  }
}
