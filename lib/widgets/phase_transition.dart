import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../table/phases.dart';

/// Il cambio di fase del giorno: un cerchio bianco con il bordo del colore della fase. La fase attuale sta in alto,
/// più grande (105 contro 75), le altre attorno come sul quadrante (a destra la prossima, in basso quella dopo, a
/// sinistra la precedente). Si apre con la fase di prima in alto, ruota di un quarto portando su quella nuova, resta
/// un attimo e vola, rimpicciolendo, verso l'icona della fase nella barra in alto a sinistra.

/// Colore di ogni fase (bordo del cerchio): Mattina, Pomeriggio, Sera, Notte.
const List<Color> kPhaseColors = [Color(0xFFE5866B), Color(0xFFF0A22E), Color(0xFFA8336E), Color(0xFF34307E)];

const Duration kPhaseRotate = Duration(milliseconds: 750);
const Duration kPhaseHold = Duration(milliseconds: 1400);
const Duration kPhaseFly = Duration(milliseconds: 380);

/// Dove sta l'icona della fase nella barra in alto (la registra [PhaseIcon] quando si disegna): il cerchio ci vola.
class PhaseAnchor {
  static BuildContext? context;

  static Rect? rect() {
    final c = context;
    if (c == null || !c.mounted) return null;
    final box = c.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }
}

/// Posizione dei 4 posti attorno al centro (frazioni del diametro): in alto, a destra, in basso, a sinistra.
const List<Offset> _slots = [Offset(0, -0.265), Offset(0.31, 0.115), Offset(0, 0.335), Offset(-0.31, 0.115)];
const double _bigIcon = 0.31, _smallIcon = 0.31 * 75 / 105;

/// Mostra la transizione da [fromRound] a [round] (senza [fromRound]: niente rotazione). Finisce quando il cerchio è
/// arrivato all'icona (o subito dopo un tocco, che fa partire il volo).
Future<void> showPhaseTransition(BuildContext context, {required int round, int? fromRound}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: phaseLabel(round),
    barrierColor: Colors.transparent, // lo sfondo scuro lo disegna il cerchio (così sparisce mentre vola)
    transitionDuration: const Duration(milliseconds: 220),
    transitionBuilder: (context, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)), child: child),
    ),
    pageBuilder: (ctx, _, __) => PhaseTransition(
      round: round,
      fromRound: fromRound,
      onDone: () {
        final route = ModalRoute.of(ctx);
        // si toglie solo il proprio popup (se intanto se n'è aperto un altro sopra, quello resta)
        if (route != null && route.isActive) Navigator.of(ctx).removeRoute(route);
      },
    ),
  );
}

class PhaseTransition extends StatefulWidget {
  final int round;
  final int? fromRound;
  final VoidCallback? onDone;
  const PhaseTransition({super.key, required this.round, this.fromRound, this.onDone});

  @override
  State<PhaseTransition> createState() => _PhaseTransitionState();
}

class _PhaseTransitionState extends State<PhaseTransition> with TickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(vsync: this, duration: kPhaseRotate);
  late final AnimationController _fly = AnimationController(vsync: this, duration: kPhaseFly);
  bool _flying = false;

  int get _from => widget.fromRound ?? widget.round;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    await Future<void>.delayed(const Duration(milliseconds: 260));
    if (!mounted || _flying) return;
    if (phaseIndex(_from) != phaseIndex(widget.round)) {
      await _turn.forward().orCancel.catchError((_) {});
    } else {
      _turn.value = 1;
    }
    await Future<void>.delayed(kPhaseHold);
    _close();
  }

  Future<void> _close() async {
    if (!mounted || _flying) return;
    _flying = true;
    _turn.value = 1;
    await _fly.forward().orCancel.catchError((_) {});
    if (mounted) widget.onDone?.call();
  }

  @override
  void dispose() {
    _turn.dispose();
    _fly.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final d = (math.min(screen.width, screen.height) * 0.82).clamp(240.0, 460.0).toDouble();
    final target = PhaseAnchor.rect();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _close,
      child: AnimatedBuilder(
        animation: Listenable.merge([_turn, _fly]),
        builder: (context, _) {
          final t = Curves.easeInOutCubic.transform(_turn.value);
          final f = Curves.easeInCubic.transform(_fly.value);
          // il volo: dal centro dello schermo al centro dell'icona, fino alla sua misura
          final center = Offset(screen.width / 2, screen.height / 2);
          final to = target?.center ?? Offset(28, MediaQuery.paddingOf(context).top + 28);
          final endScale = ((target?.shortestSide ?? 34) / d).clamp(0.02, 1.0);
          final shift = (to - center) * f;
          final scale = lerpDouble(1, endScale, f)!;
          final opacity = (1 - math.max(0.0, (_fly.value - 0.55) / 0.45)).clamp(0.0, 1.0).toDouble();
          return Stack(children: [
            Positioned.fill(child: ColoredBox(color: Colors.black.withOpacity(0.45 * (1 - f)))),
            Center(
              child: Transform.translate(
                offset: shift,
                child: Transform.scale(
                  scale: scale,
                  child: Opacity(opacity: opacity, child: _dial(d, t)),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }

  /// Il quadrante a metà della rotazione [t] (0 = fase di prima in alto, 1 = fase nuova in alto).
  Widget _dial(double d, double t) {
    final cur = phaseIndex(widget.round), prev = phaseIndex(_from);
    final steps = (cur - prev) % 4; // quasi sempre 1: ruota di un quarto in senso antiorario
    final color = Color.lerp(kPhaseColors[prev], kPhaseColors[cur], t)!;
    final title = t < 0.5 ? _from : widget.round;
    final titleFade = (t < 0.5 ? 1 - t * 2 : t * 2 - 1).clamp(0.0, 1.0);
    const ink = Color(0xFF444444);
    final w = Container(
      width: d,
      height: d,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 5),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8))],
      ),
      child: Stack(clipBehavior: Clip.none, children: [
        for (var i = 0; i < 4; i++) _icon(d, i, prev, steps, t),
        Center(
          child: Opacity(
            opacity: titleFade,
            child: SizedBox(
              width: d * 0.4,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(phaseName(title),
                      maxLines: 1,
                      style: TextStyle(
                          fontFamily: 'GrenzeGotisch',
                          fontVariations: const [FontVariation('wght', 700)],
                          fontWeight: FontWeight.w700,
                          color: ink,
                          fontSize: d * 0.085,
                          height: 1.1)),
                ),
                Text('Giorno ${dayOf(title)}',
                    style: TextStyle(
                        fontFamily: 'GrenzeGotisch',
                        fontVariations: const [FontVariation('wght', 700)],
                        fontWeight: FontWeight.w700,
                        color: ink,
                        fontSize: d * 0.042)),
              ]),
            ),
          ),
        ),
      ]),
    );
    return w;
  }

  /// L'icona della fase [i]: si sposta dal suo posto di prima a quello nuovo (e cresce o cala).
  Widget _icon(double d, int i, int prev, int steps, double t) {
    final s0 = (i - prev) % 4;
    final s1 = (s0 - steps) % 4;
    // passa per i posti intermedi (con più passi, uno dopo l'altro)
    final pos = steps == 0 ? _slots[s0] : _along(s0, steps, t);
    double size(int s) => s == 0 ? _bigIcon : _smallIcon;
    final sz = d * (steps == 0 ? size(s0) : lerpDouble(size(s0), size(s1), t)!);
    final c = Offset(d / 2, d / 2) + pos * d;
    return Positioned(
      left: c.dx - sz / 2,
      top: c.dy - sz / 2,
      width: sz,
      height: sz,
      child: Image.asset('assets/images/icons/fasi/${kPhaseImages[i]}.png', fit: BoxFit.contain),
    );
  }

  /// Lungo il quadrante, in senso antiorario: angolo e distanza dal centro dei posti si interpolano (così le icone
  /// girano attorno al titolo invece di tagliare per il centro).
  Offset _along(int from, int steps, double t) {
    const pivot = Offset(0, 0.055);
    final x = t * steps;
    final k = math.min(x.floor(), steps - 1);
    final a = _slots[(from - k) % 4] - pivot, b = _slots[(from - k - 1) % 4] - pivot;
    final a0 = a.direction;
    var a1 = b.direction;
    while (a1 > a0) {
      a1 -= 2 * math.pi; // sempre in senso antiorario
    }
    final f = x - k;
    final ang = lerpDouble(a0, a1, f)!, r = lerpDouble(a.distance, b.distance, f)!;
    return pivot + Offset.fromDirection(ang, r);
  }

}
