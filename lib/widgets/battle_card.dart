import 'dart:math';

import 'package:flutter/material.dart';

import '../constants.dart';
import '../services/battle_service.dart';
import '../theme.dart';

/// La scheda di un combattente nella lotta in orizzontale (disegno di Ale, 30 dicembre 2026): a sinistra l'arco dei PS, a
/// destra quello delle energie, al centro chi è, in basso lo status alterato, con i suoi turni che si colorano uno alla volta.
/// Le misure sono quelle del disegno (scheda 691×313), scalate sull'altezza.
class BattleCard extends StatelessWidget {
  final Map<String, dynamic> player;
  final bool glow; // ha già scelto l'azione del turno
  final String? statusText; // lo status per intero (toccando i segmenti)
  final List<String> buffs; // "Nome: cosa fa"
  const BattleCard(
      {super.key, required this.player, this.glow = false, this.statusText, this.buffs = const []});

  static const double designW = 691, designH = 313;
  static const Color lime = Color(0xFFBEF04F);

  /// L'altezza di una scheda larga [width] con le proporzioni del disegno.
  static double heightFor(double width) => width * designH / designW;

  static Color hpColor(double f) => f <= 0.25 ? const Color(0xFFF07A6A) : (f <= 0.5 ? const Color(0xFFFFC94F) : lime);

  /// Titolo e dettaglio dello status, come nel disegno ("Debuff" / "Scudo magico").
  static (String, String) statusLabel(Map s) => switch (s['type']) {
        'debuff' => ('Debuff', '${kStatLabels[s['stat']] ?? s['stat']}'),
        'slow' => ('Rallentato', 'niente Schiva'),
        'dot' => ('Veleno', '−${(s['damage_per_turn'] as num?)?.round() ?? 2} PS a turno'),
        _ => (BattleService.statusLabel(s), ''),
      };

  /// A che turno è lo status e quanti ne dura: (1, 3) = "Turno 1" di 3. Il turno in cui il veleno colpisce è il primo.
  static ({int now, int total}) statusTurns(Map s) {
    int n(String k, int d) => (s[k] as num?)?.round() ?? d;
    final left = max(1, n('remaining_turns', 1));
    final total = max(left, n('total_turns', s['type'] == 'dot' ? 2 : BattleService.kStatusTurns));
    return (now: total - left + 1, total: total);
  }

  @override
  Widget build(BuildContext context) {
    int n(String k, int d) => (player[k] as num?)?.round() ?? d;
    final hp = max(0, n('current_hp', 0)), maxHp = n('max_hp', kBaseHp);
    final en = max(0, n('current_energies', 0)), maxEn = n('max_energies', kBaseEnergy);
    final hpF = maxHp <= 0 ? 0.0 : (hp / maxHp).clamp(0.0, 1.0);
    final enF = maxEn <= 0 ? 0.0 : (en / maxEn).clamp(0.0, 1.0);
    final stato = player['stato'] is Map ? player['stato'] as Map : null;
    final ink = Pal.dark ? Pal.ink : const Color(0xFF4D4B4B);
    TextStyle swash(double size, {Color? c}) =>
        TextStyle(fontFamily: 'BerkshireSwash', fontSize: size, color: c ?? ink, letterSpacing: size * 0.05, height: 1.1);

    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final h = box.hasBoundedHeight ? box.maxHeight : heightFor(w);
      final s = h / designH;
      final arc = 160 * s; // quanto entra l'arco nella scheda
      final gs = max(s * 1.12, 0.5); // i segmenti non scendono sotto una misura leggibile
      final radius = BorderRadius.circular(44 * s);
      Widget value(String t) => SizedBox(
            width: 100 * s,
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(t, style: swash(max(13, 28 * s)))),
          );
      return AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: Pal.card,
          borderRadius: radius,
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(Pal.dark ? 0.7 : 0.42), blurRadius: 10 * s, offset: Offset(0, 9 * s)),
            if (glow) const BoxShadow(color: Color(0xCCFFD54F), blurRadius: 14, spreadRadius: 3),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(children: [
            _Gauge(value: hpF, color: hpColor(hpF), scale: s, mark: 'assets/images/icons/vita.png', markDx: 142),
            Transform.flip(
              flipX: true,
              child: _Gauge(
                  value: enF, color: lime, scale: s, mark: 'assets/images/icons/scheda/energia_filigrana.png', markDx: 143, flipMark: true),
            ),
            Positioned(left: 5 * s, top: 0, bottom: 0, child: Center(child: value('$hp / $maxHp'))),
            Positioned(right: 5 * s, top: 0, bottom: 0, child: Center(child: value('$en / $maxEn'))),
            // chi è
            Positioned(
              left: arc + 6,
              right: arc + 6,
              top: 6 * s,
              bottom: 106 * gs,
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (buffs.isNotEmpty)
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [for (final b in buffs) _buff(b)]),
                    ),
                  ),
                FittedBox(fit: BoxFit.scaleDown, child: Text('${player['pokemon_name'] ?? ''}', style: swash(max(18, 36 * s)))),
                // il posto c'è sempre, così il nome non si sposta quando uno sceglie
                Text(glow ? 'ha scelto' : '',
                    style: TextStyle(fontSize: max(10.5, 17 * s), color: Pal.sub, fontWeight: FontWeight.w700)),
              ]),
            ),
            // lo status alterato
            Positioned(
              left: 0,
              right: 0,
              bottom: 0, // i blocchetti partono dal bordo della scheda
              child: Center(
                child: Tooltip(
                  message: statusText ?? 'Nessuno status alterato',
                  triggerMode: TooltipTriggerMode.tap,
                  child: SizedBox(
                    width: 206 * gs,
                    height: 104 * gs,
                    child: CustomPaint(
                      painter: _TurnsPainter(
                        turns: stato == null ? (now: 0, total: 3) : statusTurns(stato),
                        on: ink,
                        off: stato == null ? Pal.line : const Color(0xFFBBC7B9),
                        fill: Pal.card,
                        scale: gs,
                      ),
                      child: stato == null
                          ? null
                          : Align(
                              alignment: const Alignment(0, 0.78),
                              child: SizedBox(
                                width: 98 * gs,
                                height: 32 * gs,
                                child: FittedBox(
                                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                                    Text(statusLabel(stato).$1, style: swash(13)),
                                    Text(statusLabel(stato).$2, style: swash(12, c: Pal.sub)),
                                  ]),
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
      );
    });
  }

  Widget _buff(String text) => Tooltip(
        message: text,
        triggerMode: TooltipTriggerMode.tap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Image.asset('assets/images/icons/buff.png',
              width: 22,
              height: 22,
              color: Pal.ok,
              colorBlendMode: BlendMode.srcIn,
              errorBuilder: (_, __, ___) => const Icon(Icons.trending_up, size: 20, color: Pal.ok)),
        ),
      );
}

/// L'arco a sinistra della scheda, pieno per [value] (0-1) dal basso, con il simbolo in filigrana.
class _Gauge extends StatelessWidget {
  final double value, scale, markDx;
  final Color color;
  final String mark;
  final bool flipMark; // la scheda è specchiata: il simbolo no
  const _Gauge(
      {required this.value, required this.color, required this.scale, required this.mark, required this.markDx, this.flipMark = false});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOut,
        builder: (context, v, _) => Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _ArcPainter(v, color, scale))),
          Positioned.fill(
            child: ClipPath(
              clipper: _RingClipper(scale),
              child: Stack(children: [
                Positioned(
                  left: (markDx - 66) * scale,
                  top: (156.5 - 66) * scale,
                  width: 132 * scale,
                  height: 132 * scale,
                  child: Transform.flip(
                    flipX: flipMark,
                    child: Image.asset(mark,
                        color: Color.lerp(color, Colors.black, 0.16)!.withOpacity(v < 0.5 ? 0.35 : 0.6),
                        colorBlendMode: BlendMode.srcIn,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      );
}

const double _rOut = 160, _rIn = 114; // raggi dell'arco, col centro sul bordo della scheda
const double _capX = 21; // dove finisce l'arco: la punta tonda resta dentro la scheda

class _ArcPainter extends CustomPainter {
  final double value, scale;
  final Color color;
  const _ArcPainter(this.value, this.color, this.scale);

  @override
  void paint(Canvas canvas, Size size) {
    const r = (_rOut + _rIn) / 2;
    final rect = Rect.fromCircle(center: Offset(0, size.height / 2), radius: r * scale);
    final half = acos(_capX / r);
    Paint p(Color c) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (_rOut - _rIn) * scale
      ..color = c;
    canvas.drawArc(rect, -half, 2 * half, false, p(color.withOpacity(0.2)));
    if (value <= 0) return;
    // l'alone chiaro del disegno
    canvas.drawArc(rect, half, -2 * half * value, false,
        p(color.withOpacity(0.35))..maskFilter = MaskFilter.blur(BlurStyle.normal, 7 * scale));
    canvas.drawArc(rect, half, -2 * half * value, false, p(color));
  }

  @override
  bool shouldRepaint(_ArcPainter o) => o.value != value || o.color != color || o.scale != scale;
}

class _RingClipper extends CustomClipper<Path> {
  final double scale;
  const _RingClipper(this.scale);
  @override
  Path getClip(Size size) {
    final c = Offset(0, size.height / 2);
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: c, radius: _rOut * scale))
      ..addOval(Rect.fromCircle(center: c, radius: _rIn * scale));
  }

  @override
  bool shouldReclip(_RingClipper o) => o.scale != scale;
}

/// I turni dello status: un blocchetto per turno, ad arco sul bordo inferiore. Pieni, con scritto "Turno 1", quelli già
/// cominciati: l'ultimo pieno è il turno in corso.
class _TurnsPainter extends CustomPainter {
  final ({int now, int total}) turns;
  final Color on, off, fill;
  final double scale;
  const _TurnsPainter({required this.turns, required this.on, required this.off, required this.fill, required this.scale});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height);
    final out = 101 * scale, inn = 69 * scale;
    const gap = 0.09;
    final sweep = (pi - (turns.total - 1) * gap) / turns.total;
    for (var i = 0; i < turns.total; i++) {
      final a = pi + i * (sweep + gap);
      final full = i < turns.now;
      final path = Path()
        ..arcTo(Rect.fromCircle(center: c, radius: out), a, sweep, true)
        ..arcTo(Rect.fromCircle(center: c, radius: inn), a + sweep, -sweep, false)
        ..close();
      if (!full) {
        canvas.drawPath(path.shift(Offset(0, 2 * scale)),
            Paint()..color = Colors.black.withOpacity(0.16)..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 * scale));
      }
      canvas.drawPath(path, Paint()..color = full ? on : fill);
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = (full ? 4 : 2.5) * scale
            ..color = full ? on : off);
      if (!full) continue;
      // il testo al centro del blocchetto, inclinato come lui
      final mid = a + sweep / 2;
      final text = TextPainter(
        text: TextSpan(
            text: 'Turno ${i + 1}',
            style: TextStyle(fontFamily: 'BerkshireSwash', fontSize: 17 * scale, color: fill, height: 1)),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas
        ..save()
        ..translate(c.dx + cos(mid) * (out + inn) / 2, c.dy + sin(mid) * (out + inn) / 2)
        ..rotate(mid + pi / 2);
      text.paint(canvas, Offset(-text.width / 2, -text.height / 2));
      canvas.restore();
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(_TurnsPainter o) => o.turns != turns || o.on != on || o.off != off || o.scale != scale || o.fill != fill;
}

/// La distanza tra le due schede: "Vicino" o "Lontano" su una linea.
class BattleDistance extends StatelessWidget {
  final bool near;
  const BattleDistance({super.key, required this.near});

  static const double height = 40;

  @override
  Widget build(BuildContext context) {
    Widget line() => Expanded(child: Container(height: 1.5, color: Pal.ink));
    return SizedBox(
      height: height,
      child: Row(children: [
        const Spacer(),
        line(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
          decoration: BoxDecoration(
            color: Pal.card,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 5, offset: const Offset(0, 4))],
          ),
          child: Text(near ? 'Vicino' : 'Lontano',
              style: TextStyle(fontSize: 14, letterSpacing: 1.2, fontWeight: FontWeight.w500, color: Pal.ink)),
        ),
        line(),
        const Spacer(),
      ]),
    );
  }
}
