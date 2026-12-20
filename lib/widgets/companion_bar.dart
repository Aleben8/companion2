import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../constants.dart';
import '../progress.dart';
import '../services/battle_service.dart';
import '../services/item_service.dart';
import '../services/session.dart';
import '../theme.dart';
import 'common.dart';

/// Barra in alto: a sinistra [left] (fase del giorno, spilla della Gilda), a destra [right]
/// (obiettivi, impostazioni) e al centro il companion in un cerchio del colore del giocatore,
/// che scende sotto la barra in una gobba. Attorno al cerchio due archi che partono a destra
/// (ore 3) e scendono in senso orario: quello interno sono le energie, quello esterno i PS;
/// pieni arrivano a sinistra (ore 9).
class CompanionTopBar extends StatelessWidget implements PreferredSizeWidget {
  final String name;
  final Color color;
  final List<Widget> left, right;
  final VoidCallback? onTapCompanion;
  const CompanionTopBar({
    super.key,
    required this.name,
    required this.color,
    this.left = const [],
    this.right = const [],
    this.onTapCompanion,
  });

  static const double barHeight = 78; // la barra grigia
  static const double bumpRadius = 82; // la gobba sotto il cerchio
  static const double centerY = 47; // centro del cerchio, dall'alto della barra
  static const double circleSize = 75;

  @override
  Size get preferredSize => const Size.fromHeight(centerY + bumpRadius + 4);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bar = Pal.dark ? Pal.card : const Color(0xFFF0F0F0);
    return SizedBox(
      height: top + preferredSize.height,
      child: Stack(clipBehavior: Clip.none, children: [
        // fondo: barra + gobba, con l'ombra sotto
        Positioned.fill(
          child: CustomPaint(painter: _BarPainter(color: bar, top: top)),
        ),
        // icone ai lati, centrate nella barra
        Positioned(
          top: top,
          left: 12,
          right: 12,
          height: barHeight,
          child: Row(children: [
            ...left,
            const Spacer(),
            // spazio per la gobba
            const SizedBox(width: bumpRadius * 2),
            const Spacer(),
            ...right,
          ]),
        ),
        Positioned(
          top: top + centerY - bumpRadius,
          left: 0,
          right: 0,
          height: bumpRadius * 2,
          child: Center(
            child: _CompanionDial(name: name, color: color, onTap: onTapCompanion),
          ),
        ),
      ]),
    );
  }
}

class _BarPainter extends CustomPainter {
  final Color color;
  final double top;
  _BarPainter({required this.color, required this.top});

  @override
  void paint(Canvas canvas, Size size) {
    final bar = Rect.fromLTWH(0, 0, size.width, top + CompanionTopBar.barHeight);
    final bump = Rect.fromCircle(
      center: Offset(size.width / 2, top + CompanionTopBar.centerY),
      radius: CompanionTopBar.bumpRadius,
    );
    final path = Path.combine(PathOperation.union, Path()..addRect(bar), Path()..addOval(bump));
    canvas.drawShadow(path, Colors.black.withOpacity(0.45), 4, false);
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.color != color || old.top != top;
}

/// Il cerchio del companion con gli archi di energie (dentro) e PS (fuori), dal vivo.
class _CompanionDial extends StatefulWidget {
  final String name;
  final Color color;
  final VoidCallback? onTap;
  const _CompanionDial({required this.name, required this.color, this.onTap});
  @override
  State<_CompanionDial> createState() => _CompanionDialState();
}

class _CompanionDialState extends State<_CompanionDial> {
  // stream creati una volta sola (non a ogni build)
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _pokemon;
  late final Stream<Map<String, dynamic>?> _user;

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
            final tip = [
              widget.name,
              ko ? 'Esausto' : 'PS $hp/$top',
              if (!ko) 'Energie $en/$kBaseEnergy',
              if (status != null) BattleService.statusLabel(status),
            ].join(' · ');
            const d = CompanionTopBar.bumpRadius * 2;
            return Tooltip(
              message: tip,
              child: GestureDetector(
                onTap: widget.onTap,
                child: SizedBox(
                  width: d,
                  height: d,
                  child: CustomPaint(
                    painter: _ArcsPainter(
                      hp: pSnap.hasData ? (hp / top).clamp(0.0, 1.0) : 0,
                      energy: (en / kBaseEnergy).clamp(0.0, 1.0),
                    ),
                    child: Center(
                      child: Container(
                        width: CompanionTopBar.circleSize,
                        height: CompanionTopBar.circleSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: ko ? Pal.sub : widget.color,
                          boxShadow: [
                            BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 6, offset: const Offset(-2, 4)),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: Opacity(
                          opacity: ko ? 0.5 : 1,
                          child: PokemonImage(widget.name, size: CompanionTopBar.circleSize * 0.82),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
}

class _ArcsPainter extends CustomPainter {
  final double hp, energy; // 0..1
  _ArcsPainter({required this.hp, required this.energy});

  static const _energyColor = Color(0xFFEE6A5A);
  static const _hpColor = Color(0xFF5E5E5E);

  void _arc(Canvas canvas, Offset c, double r, double frac, Color color) {
    if (frac <= 0) return;
    final rect = Rect.fromCircle(center: c, radius: r);
    // da ore 3 in senso orario verso il basso; pieno = mezzo giro (fino a ore 9)
    final sweep = math.pi * frac;
    final shadow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..color = Colors.black.withOpacity(0.22)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);
    canvas.drawArc(rect.shift(const Offset(-1.5, 2.5)), 0, sweep, false, shadow);
    canvas.drawArc(
      rect,
      0,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = color,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    _arc(canvas, c, 46, energy, _energyColor);
    _arc(canvas, c, 63, hp, _hpColor);
  }

  @override
  bool shouldRepaint(_ArcsPainter old) => old.hp != hp || old.energy != energy;
}
