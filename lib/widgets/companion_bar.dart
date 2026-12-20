import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../constants.dart';
import '../progress.dart';
import '../services/battle_service.dart';
import '../services/item_service.dart';
import '../services/session.dart';
import '../theme.dart';
import 'companion_image.dart';

/// Barra in alto, primo sliver fissato della home: a sinistra [left] (fase del giorno, spilla della Gilda),
/// a destra [right] (obiettivi, impostazioni) e al centro il companion in un cerchio del colore del giocatore,
/// che scende sotto la barra in una gobba. Attorno al cerchio due archi che partono a destra (ore 3) e
/// scendono in senso orario: quello interno sono le energie, quello esterno i PS; pieni arrivano a sinistra
/// (ore 9). Scorrendo il cerchio si rimpicciolisce fino a rientrare nella barra e accanto compaiono nome,
/// PS ed energie (come la vecchia striscia).
class CompanionBarHeader extends SliverPersistentHeaderDelegate {
  final String name;
  final Color color;
  final List<Widget> left, right;
  final VoidCallback? onTapCompanion;
  final double topPadding; // barra di stato del telefono
  CompanionBarHeader({
    required this.name,
    required this.color,
    required this.topPadding,
    this.left = const [],
    this.right = const [],
    this.onTapCompanion,
  });

  static const double barHeight = 78; // la barra grigia
  static const double bumpRadius = 82; // la gobba sotto il cerchio (aperta)
  static const double centerY = 47; // centro del cerchio aperto, dall'alto della barra
  static const double circleSize = 75; // il cerchio aperto
  static const double minScale = 0.4; // il cerchio chiuso nella barra

  @override
  double get maxExtent => topPadding + centerY + bumpRadius + 4;
  @override
  double get minExtent => topPadding + barHeight;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final t = (shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0);
    return _CompanionBar(
      t: t,
      name: name,
      color: color,
      left: left,
      right: right,
      onTap: onTapCompanion,
      top: topPadding,
    );
  }

  @override
  bool shouldRebuild(CompanionBarHeader old) => true; // left/right sono widget nuovi a ogni build
}

class _CompanionBar extends StatefulWidget {
  final double t; // 0 = aperta (cerchio grande nella gobba), 1 = chiusa (tutto nella barra)
  final String name;
  final Color color;
  final List<Widget> left, right;
  final VoidCallback? onTap;
  final double top;
  const _CompanionBar({
    required this.t,
    required this.name,
    required this.color,
    required this.left,
    required this.right,
    required this.onTap,
    required this.top,
  });
  @override
  State<_CompanionBar> createState() => _CompanionBarState();
}

class _CompanionBarState extends State<_CompanionBar> {
  // stream creati una volta sola (non a ogni build né a ogni pixel di scorrimento)
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _pokemon;
  late final Stream<Map<String, dynamic>?> _user;

  // spazio tenuto per le icone ai lati quando la barra è chiusa
  static const double _leftReserve = 96, _rightReserve = 112;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    _pokemon = s.pokemonRef.snapshots();
    _user = ItemService.watchUser(s.userName!);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: _user,
        builder: (context, uSnap) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _pokemon,
          builder: (context, pSnap) {
            final pk = pSnap.data?.data() ?? const <String, dynamic>{};
            final ko = ItemService.isActive(uSnap.data?['koUntil']);
            final hp = pSnap.hasData ? BattleService.currentHp(pk, ko: ko) : 0;
            final top = math.max(1, maxHpOf(pk));
            final en = pSnap.hasData && !ko ? BattleService.startEnergy(pk) : 0;
            final status = ko ? null : BattleService.startStatus(pk);
            return LayoutBuilder(builder: (context, cons) => _build(
                  cons.maxWidth,
                  ko: ko,
                  hp: hp,
                  top: top,
                  en: en,
                  status: status,
                  loaded: pSnap.hasData,
                ));
          },
        ),
      );

  Widget _build(double w,
      {required bool ko, required int hp, required int top, required int en, Map? status, required bool loaded}) {
    const h = CompanionBarHeader.barHeight;
    final t = Curves.easeInOut.transform(widget.t);
    final y0 = widget.top;
    // il cerchio: dal centro della gobba a sinistra nella barra, rimpicciolendosi
    final scale = lerpDouble(1, CompanionBarHeader.minScale, t)!;
    final dial = CompanionBarHeader.bumpRadius * 2 * scale;
    final cx = lerpDouble(w / 2, _leftReserve + 26, t)!;
    final cy = y0 + lerpDouble(CompanionBarHeader.centerY, h / 2, t)!;
    final info = ((widget.t - 0.55) / 0.45).clamp(0.0, 1.0); // nome e PS compaiono alla fine
    final bar = Pal.dark ? Pal.card : const Color(0xFFF0F0F0);
    final tip = [
      widget.name,
      ko ? 'Esausto' : 'PS $hp/$top',
      if (!ko) 'Energie $en/$kBaseEnergy',
      if (status != null) BattleService.statusLabel(status),
    ].join(' · ');

    return Stack(clipBehavior: Clip.none, children: [
      // fondo: barra + gobba (che rientra nella barra chiudendosi), con l'ombra sotto
      Positioned.fill(
        child: CustomPaint(
          painter: _BarPainter(
            color: bar,
            bg: Theme.of(context).scaffoldBackgroundColor,
            barBottom: y0 + h,
            bump: Offset(cx, cy),
            bumpRadius: CompanionBarHeader.bumpRadius * scale,
          ),
        ),
      ),
      // icone ai lati, centrate nella barra
      Positioned(
        top: y0,
        left: 12,
        right: 12,
        height: h,
        child: Row(children: [...widget.left, const Spacer(), ...widget.right]),
      ),
      // a barra chiusa: nome, PS ed energie accanto al cerchio piccolo
      if (info > 0)
        Positioned(
          top: y0,
          height: h,
          left: _leftReserve + 58,
          right: _rightReserve,
          child: Opacity(
            opacity: info,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Pal.ink, fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(ko ? Icons.heart_broken : Icons.favorite, size: 13, color: _ArcsPainter.hpColor),
                  const SizedBox(width: 3),
                  Text(ko ? 'Esausto' : '$hp/$top',
                      style: TextStyle(color: Pal.ink, fontSize: 12, fontWeight: FontWeight.w700)),
                  if (!ko) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.bolt, size: 14, color: _ArcsPainter.energyColor),
                    Text('$en', style: TextStyle(color: Pal.ink, fontSize: 12, fontWeight: FontWeight.w700)),
                  ],
                  if (status != null) ...[
                    const SizedBox(width: 8),
                    Text(BattleService.statusLabel(status),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Pal.bad)),
                  ],
                ]),
              ),
            ]),
          ),
        ),
      // il cerchio del companion con gli archi
      Positioned(
        left: cx - dial / 2,
        top: cy - dial / 2,
        width: dial,
        height: dial,
        child: Tooltip(
          message: tip,
          child: GestureDetector(
            onTap: widget.onTap,
            child: CustomPaint(
              painter: _ArcsPainter(
                scale: scale,
                hp: loaded ? (hp / top).clamp(0.0, 1.0) : 0,
                energy: (en / kBaseEnergy).clamp(0.0, 1.0),
              ),
              child: Center(
                child: Container(
                  width: CompanionBarHeader.circleSize * scale,
                  height: CompanionBarHeader.circleSize * scale,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: ko ? Pal.sub : widget.color,
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withOpacity(0.3), blurRadius: 6 * scale, offset: Offset(-2 * scale, 4 * scale)),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Opacity(
                    opacity: ko ? 0.5 : 1,
                    child: CompanionImage(widget.name, size: CompanionBarHeader.circleSize * 0.82 * scale),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _BarPainter extends CustomPainter {
  final Color color, bg;
  final double barBottom, bumpRadius;
  final Offset bump;
  _BarPainter({required this.color, required this.bg, required this.barBottom, required this.bump, required this.bumpRadius});

  @override
  void paint(Canvas canvas, Size size) {
    // dietro la gobba il fondo della pagina: il contenuto che scorre non si vede ai lati
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final path = Path.combine(
      PathOperation.union,
      Path()..addRect(Rect.fromLTWH(0, 0, size.width, barBottom)),
      Path()..addOval(Rect.fromCircle(center: bump, radius: bumpRadius)),
    );
    canvas.drawShadow(path, Colors.black.withOpacity(0.45), 4, false);
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.color != color || old.bg != bg || old.barBottom != barBottom || old.bump != bump || old.bumpRadius != bumpRadius;
}

/// Archi attorno al cerchio: energie (dentro) e PS (fuori), da ore 3 in senso orario; pieni = mezzo giro.
class _ArcsPainter extends CustomPainter {
  final double hp, energy; // 0..1
  final double scale;
  _ArcsPainter({required this.hp, required this.energy, this.scale = 1});

  static const energyColor = Color(0xFFEE6A5A);
  static const hpColor = Color(0xFF5E5E5E);

  void _arc(Canvas canvas, Offset c, double r, double frac, Color color) {
    if (frac <= 0) return;
    final rect = Rect.fromCircle(center: c, radius: r * scale);
    final sweep = math.pi * frac;
    final stroke = math.max(2.5, 5 * scale);
    final shadow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = Colors.black.withOpacity(0.22)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2.5 * scale);
    canvas.drawArc(rect.shift(Offset(-1.5 * scale, 2.5 * scale)), 0, sweep, false, shadow);
    canvas.drawArc(
      rect,
      0,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = color,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    _arc(canvas, c, 46, energy, energyColor);
    _arc(canvas, c, 63, hp, hpColor);
  }

  @override
  bool shouldRepaint(_ArcsPainter old) => old.hp != hp || old.energy != energy || old.scale != scale;
}
