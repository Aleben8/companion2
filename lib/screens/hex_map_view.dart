import 'dart:math';

import 'package:flutter/material.dart';

import '../mode.dart';
import '../table/council.dart';
import '../table/hexmap.dart';
import '../table/levels.dart';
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

  /// Posizioni visibili: le pedine di tutti, affiancate nel loro settore.
  final List<MapPawn> pawns;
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
    this.pawns = const [],
  });

  static const double _size = 30; // lato dell'esagono (prima della scala)
  static const double _tilt = 0.72; // schiacciamento verticale: la mappa è vista un po' di sbieco
  static const double _depth = 9; // spessore delle tessere

  /// Centro dell'esagono sulla tela (prima della scala), con l'inclinazione.
  static Offset centerOf(Hex h) {
    final p = h.center(_size);
    return Offset(p.x, p.y * _tilt);
  }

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
      final c = centerOf(h);
      minX = min(minX, c.dx);
      minY = min(minY, c.dy);
      maxX = max(maxX, c.dx);
      maxY = max(maxY, c.dy);
    }
    // in alto un po' di spazio per la pedina
    const top = 18.0;
    final w = maxX - minX + _size * sqrt(3) + 8, h = maxY - minY + _size * 2 * _tilt + _depth + 8 + top;
    final origin = Offset(-minX + _size * sqrt(3) / 2 + 4, -minY + _size * _tilt + 4 + top);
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
                  final hex = Hex.at(Point(p.dx, p.dy / _tilt), _size);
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

/// La pedina di un giocatore sulla mappa: colore, iniziale e, nel livello Base, le medaglie.
class MapPawn {
  final Hex at;
  final Color color;
  final String initial;
  final int medals;
  const MapPawn({required this.at, required this.color, required this.initial, this.medals = 0});
}

/// Una lotta sentita, per la mappa.
class HeardFight {
  final Hex at; // esagono della lotta
  final Hex from; // il tuo esagono quando l'hai sentita
  final int side; // lato di [from] verso la lotta
  final int tier;
  const HeardFight({required this.at, required this.from, required this.side, required this.tier});
}

/// La mappa disegnata a tessere: esagoni inclinati con lo spessore, una trama per tipo di settore, la pedina dove
/// sei (bordo viola) e le frecce verso dove puoi andare.
class _HexPainter extends CustomPainter {
  final HexMapView v;
  final List<Hex> hexes;
  final Offset origin;
  final double scale;
  final Color ink;
  _HexPainter(this.v, this.hexes, this.origin, this.scale, this.ink);

  static const _size = HexMapView._size;
  static const _tilt = HexMapView._tilt;
  static const _depth = HexMapView._depth;
  static const _glow = Color(0xFFFFE07A); // bordo dei settori raggiungibili

  /// Vertice [i] (angoli −30 + 60·i: 0 alto-destra, 1 basso-destra, 2 basso, 3 basso-sinistra, 4 alto-sinistra, 5 alto).
  Offset _v(Offset c, double r, int i) {
    final a = pi / 180 * (60 * i - 30);
    return c + Offset(r * cos(a), r * sin(a) * _tilt);
  }

  Path _hex(Offset c, double r) {
    final p = Path()..moveTo(_v(c, r, 0).dx, _v(c, r, 0).dy);
    for (var i = 1; i < 6; i++) {
      final pt = _v(c, r, i);
      p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  Path _poly(List<Offset> pts) {
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final pt in pts.skip(1)) {
      p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  void _icon(Canvas canvas, IconData icon, Offset c, double size, Color color, {bool shadow = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
          shadows: shadow ? const [Shadow(color: Colors.black45, blurRadius: 3)] : null,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  void _text(Canvas canvas, String t, Offset c, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
          text: t,
          style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w800,
              color: color,
              shadows: const [Shadow(color: Colors.black38, blurRadius: 2)])),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  /// Trama leggera del tipo di settore (erba, rocce, onde, selciato, tende), sempre uguale per lo stesso esagono.
  void _texture(Canvas canvas, Offset c, Hex h, SectorType? type, Color color) {
    final rnd = Random(h.q * 7919 + h.r * 104729);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.clipPath(_hex(c, _size - 3));
    for (var k = 0; k < 7; k++) {
      final p = c + Offset((rnd.nextDouble() - 0.5) * _size * 1.6, (rnd.nextDouble() - 0.5) * _size * 1.5 * _tilt);
      switch (type) {
        case SectorType.selvaggio: // ciuffi d'erba
          canvas.drawLine(p, p + const Offset(-2, -4), paint);
          canvas.drawLine(p, p + const Offset(0, -5), paint);
          canvas.drawLine(p, p + const Offset(2, -4), paint);
        case SectorType.impervio: // rocce
          canvas.drawPath(_poly([p + const Offset(-4, 2), p + const Offset(0, -4), p + const Offset(4, 2)]), paint);
        case SectorType.passaggio: // onde
          canvas.drawArc(Rect.fromCenter(center: p, width: 7, height: 4), pi, pi, false, paint);
          canvas.drawArc(Rect.fromCenter(center: p + const Offset(7, 0), width: 7, height: 4), pi, pi, false, paint);
        case SectorType.cittadino: // selciato
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: p, width: 6, height: 3.5), const Radius.circular(1)), paint);
        case SectorType.rifugio: // tende
          canvas.drawPath(_poly([p + const Offset(-3, 2), p + const Offset(0, -3), p + const Offset(3, 2)]), paint..style = PaintingStyle.fill);
          paint.style = PaintingStyle.stroke;
        case null:
          canvas.drawCircle(p, 1.2, paint);
      }
    }
    canvas.restore();
  }

  /// Una tessera: spessore (due facce in ombra), faccia superiore con sfumatura e trama, bordo.
  void _tile(Canvas canvas, Offset c, Color base, {double lift = 0}) {
    final top = c - Offset(0, lift);
    const d = Offset(0, _depth);
    const r = _size - 1.2;
    final right = [_v(top, r, 0), _v(top, r, 1), _v(top, r, 2), _v(top, r, 2) + d, _v(top, r, 1) + d, _v(top, r, 0) + d];
    final left = [_v(top, r, 2), _v(top, r, 3), _v(top, r, 4), _v(top, r, 4) + d, _v(top, r, 3) + d, _v(top, r, 2) + d];
    canvas.drawPath(_poly(right), Paint()..color = Color.lerp(base, Colors.black, 0.32)!);
    canvas.drawPath(_poly(left), Paint()..color = Color.lerp(base, Colors.black, 0.45)!);
    final face = _hex(top, r);
    canvas.drawPath(
      face,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(base, Colors.white, 0.22)!, base],
        ).createShader(Rect.fromCenter(center: top, width: r * 2, height: r * 2 * _tilt)),
    );
  }

  /// Freccia da [a] verso [b] (accorciata alle due estremità).
  void _arrow(Canvas canvas, Offset a, Offset b, Color color, {double width = 3.5}) {
    final dir = b - a;
    final len = dir.distance;
    if (len < 1) return;
    final u = dir / len;
    final s = a + u * min(16.0, len * 0.3), e = b - u * min(12.0, len * 0.25);
    final n = Offset(-u.dy, u.dx);
    final head = [e, e - u * 9 + n * 6, e - u * 9 - n * 6];
    for (final (col, w) in [(Colors.black.withOpacity(0.45), width + 2.5), (color, width)]) {
      canvas.drawLine(s, e - u * 6, Paint()..color = col..strokeWidth = w..strokeCap = StrokeCap.round);
    }
    canvas.drawPath(_poly(head), Paint()..color = Colors.black.withOpacity(0.45)..style = PaintingStyle.stroke..strokeWidth = 2.5..strokeJoin = StrokeJoin.round);
    canvas.drawPath(_poly(head), Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(scale);
    canvas.translate(origin.dx, origin.dy);
    // dal fondo verso chi guarda: le tessere davanti coprono lo spessore di quelle dietro
    final order = [...hexes]..sort((a, b) {
        final ca = HexMapView.centerOf(a), cb = HexMapView.centerOf(b);
        return ca.dy != cb.dy ? ca.dy.compareTo(cb.dy) : ca.dx.compareTo(cb.dx);
      });
    Hex? hereHex;
    for (final h in order) {
      final c = HexMapView.centerOf(h);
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
      if (here) hereHex = h;
      final reach = v.reachable != null && !here && v.reachable!(cell);
      final on = v.reachable == null || here || reach;
      final base0 = zoneColor(cell.zone);
      final base = on ? base0 : Color.lerp(base0, const Color(0xFFCDD1D6), 0.7)!;
      // le tessere dove puoi andare (e la tua) sono un po' più alte
      final lift = (here || reach) ? 3.0 : 0.0;
      _tile(canvas, c, base, lift: lift);
      final top = c - Offset(0, lift);
      final type = TableLayout.typeOf(cell.zone, cell.sector);
      _texture(canvas, top, h, type, Colors.white.withOpacity(on ? 0.22 : 0.3));
      // bordo: spesso tra regioni diverse, sottile dentro la regione
      const r = _size - 1.2;
      for (var i = 0; i < 6; i++) {
        final n = v.map.cellAt(h + Hex.dirs[i]);
        final same = n != null && n.zone == cell.zone;
        // il lato verso la direzione i (dirs: E, NE, NO, O, SE...) sta tra i vertici (6-i)%6 e (7-i)%6
        final p0 = _v(top, r, (6 - i) % 6), p1 = _v(top, r, (7 - i) % 6);
        canvas.drawLine(
          p0,
          p1,
          Paint()
            ..strokeWidth = same ? 1 : 2.2
            ..color = same ? Colors.white.withOpacity(0.35) : Colors.black.withOpacity(on ? 0.35 : 0.15),
        );
      }
      if (reach) {
        canvas.drawPath(_hex(top, r - 1.5), Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = _glow.withOpacity(0.9));
      }
      final fg = on ? Colors.white : const Color(0xFF7A8088);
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
      _icon(canvas, icon, top - const Offset(0, 3), 17, fg, shadow: on);
      _text(canvas, '${cell.sector}', top + const Offset(0, 11), 9, fg);
      if (here) {
        canvas.drawPath(_hex(top, r - 2), Paint()..style = PaintingStyle.stroke..strokeWidth = 3.5..color = Pal.accent);
      }
      if (v.selected == h) {
        canvas.drawPath(_hex(top, r), Paint()..style = PaintingStyle.stroke..strokeWidth = 3.5..color = ink);
      }
    }
    // le frecce sopra a tutto
    if (hereHex != null) {
      final c = HexMapView.centerOf(hereHex) - const Offset(0, 3);
      final sel = v.selected == null ? null : v.map.cellAt(v.selected!);
      final selReach = sel != null && sel.at != hereHex && v.reachable != null && v.reachable!(sel);
      if (selReach) {
        // dove stai andando
        _arrow(canvas, c, HexMapView.centerOf(sel.at) - const Offset(0, 3), Colors.white, width: 4);
      } else if (v.reachable != null) {
        // i passi possibili intorno a te
        for (final n in hereHex.neighbors) {
          final nc = v.map.cellAt(n);
          if (nc != null && v.reachable!(nc)) {
            final to = HexMapView.centerOf(n) - const Offset(0, 3);
            _arrow(canvas, c, c + (to - c) * 0.95, Colors.white, width: 3);
          }
        }
      }
    }
    // pedine: affiancate in alto nel settore, su due file se sono tante
    final byHex = <Hex, List<MapPawn>>{};
    for (final p in v.pawns) {
      (byHex[p.at] ??= []).add(p);
    }
    byHex.forEach((h, list) {
      final c = HexMapView.centerOf(h) - const Offset(0, 17);
      final perRow = list.length <= 4 ? list.length : (list.length / 2).ceil();
      for (final (i, p) in list.indexed) {
        final row = i ~/ perRow, col = i % perRow;
        final inRow = min(perRow, list.length - row * perRow);
        final step = inRow <= 3 ? 14.0 : 11.0;
        final o = c + Offset((col - (inRow - 1) / 2) * step, row * 11.0);
        canvas.drawCircle(o, 7.6, Paint()..color = Colors.white);
        canvas.drawCircle(o, 6.4, Paint()..color = p.color);
        _text(canvas, p.initial, o, 8, Colors.white);
        if (p.medals > 0) {
          final b = o + const Offset(5.5, -5.5);
          canvas.drawCircle(b, 4.2, Paint()..color = const Color(0xFFD08A00));
          _text(canvas, '${p.medals}', b, 6, Colors.white);
        }
      }
    });
    // lotte sentite: ⚔ sull'esagono della lotta, oppure il lato del tuo esagono verso il rumore
    const fightColor = Color(0xFFFF7A1A);
    for (final f in v.heard) {
      if (f.tier >= 1) {
        final c = HexMapView.centerOf(f.at);
        canvas.drawPath(_hex(c, _size - 3), Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = fightColor);
        canvas.drawCircle(c + const Offset(-14, -10), 9, Paint()..color = fightColor);
        _icon(canvas, Icons.sports_mma, c + const Offset(-14, -10), 12, Colors.white);
      } else {
        final c = HexMapView.centerOf(f.from);
        const r = _size - 2;
        final p0 = _v(c, r, (6 - f.side) % 6), p1 = _v(c, r, (7 - f.side) % 6);
        canvas.drawLine(
          p0,
          p1,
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
    // Consiglio della Gilda: la regione dell'effetto di oggi ha un piccolo segno
    final councilZone = kTableMode ? (councilEffect(TableClock.state)?['zone']) : null;
    return Wrap(spacing: 10, runSpacing: 4, children: [
      for (final z in zones)
        item(
          Container(width: 12, height: 12, decoration: BoxDecoration(color: zoneColor(z), shape: BoxShape.circle)),
          '${eventZones.contains(z) ? '⚠️ ' : ''}${zoneSpec(z).name}${z == councilZone ? ' 🏛️' : ''}',
        ),
      if (markers) ...[
        item(const Icon(Icons.person, size: 14, color: Pal.accent), 'tu'),
        item(ic(Icons.shield), 'Gilda'),
        item(ic(Icons.emoji_events), 'capopalestra'),
        item(ic(Icons.block), 'bloccato'),
        item(ic(Icons.bolt), 'leggendario'),
        item(const Icon(Icons.sports_mma, size: 14, color: Color(0xFFFF7A1A)), kOpenPositions ? 'lotta in corso' : 'lotta sentita'),
        for (final t in SectorType.values) item(ic(t.icon), t.label),
      ],
    ]);
  }
}
