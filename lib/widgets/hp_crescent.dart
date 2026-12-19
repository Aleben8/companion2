import 'dart:math';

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

/// Il tuo Pokémon con i PS e le energie "a mezzaluna" (prova di design, dicembre 2026):
/// il disco è il Pokémon; sotto, l'arco interno sono i PS (si svuota verso destra) e quello esterno
/// le energie a tacche. Gli archi passano solo sotto, un po' spostati in basso a destra: sopra resta libero.
/// Toccandolo: PS ed energie in numeri.
class HpCrescent extends StatefulWidget {
  final double size; // larghezza (l'altezza è in proporzione)
  const HpCrescent({super.key, this.size = 104});
  @override
  State<HpCrescent> createState() => _HpCrescentState();
}

class _HpCrescentState extends State<HpCrescent> {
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
  Widget build(BuildContext context) {
    final name = (context.read<Session>().pokemon?['PkmName'] ?? context.read<Session>().pokemonId ?? '').toString();
    return StreamBuilder<Map<String, dynamic>?>(
      stream: _user,
      builder: (context, uSnap) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _pokemon,
        builder: (context, pSnap) {
          final pk = pSnap.data?.data() ?? const <String, dynamic>{};
          final ko = ItemService.isActive(uSnap.data?['koUntil']);
          final top = pSnap.hasData ? maxHpOf(pk) : 1;
          final hp = pSnap.hasData ? (ko ? 0 : BattleService.currentHp(pk, ko: ko)) : 0;
          final en = pSnap.hasData && !ko ? BattleService.startEnergy(pk) : 0;
          final w = widget.size, h = w * _CrescentPainter.boxH / _CrescentPainter.boxW;
          final k = w / _CrescentPainter.boxW;
          return GestureDetector(
            onTap: () =>
                snack(context, ko ? 'Esausto · energie 0/$kBaseEnergy' : 'PS $hp/$top · energie $en/$kBaseEnergy'),
            child: Semantics(
              label: 'PS $hp su $top, energie $en su $kBaseEnergy',
              child: SizedBox(
                width: w,
                height: h,
                child: Stack(children: [
                  Positioned.fill(
                    child: CustomPaint(
                        painter: _CrescentPainter(hp: hp / max(1, top), energy: en, maxEnergy: kBaseEnergy)),
                  ),
                  // il Pokémon nel disco bianco
                  Positioned(
                    left: (_CrescentPainter.discX - _CrescentPainter.discR) * k,
                    top: (_CrescentPainter.discY - _CrescentPainter.discR) * k,
                    child: Container(
                      width: _CrescentPainter.discR * 2 * k,
                      height: _CrescentPainter.discR * 2 * k,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 12, offset: const Offset(0, 6))
                        ],
                      ),
                      alignment: Alignment.center,
                      child: Opacity(
                        opacity: ko ? 0.4 : 1,
                        child: PokemonImage(name, size: _CrescentPainter.discR * 1.6 * k),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CrescentPainter extends CustomPainter {
  final double hp; // 0..1
  final int energy, maxEnergy;
  _CrescentPainter({required this.hp, required this.energy, required this.maxEnergy});

  // misure del disegno (riquadro 124 × 116), scalate alla grandezza vera
  static const boxW = 124.0, boxH = 116.0;
  static const discX = 60.0, discY = 50.0, discR = 34.0;
  static const _cx = 62.0, _cy = 53.0; // centro degli archi: un po' in basso a destra del disco
  static const _rIn = 42.0, _wIn = 7.0, _rOut = 55.0, _wOut = 8.0;
  static const _start = -15.0, _sweep = 180.0, _gap = 2.5; // gradi; 0 = ore 3, in senso orario

  static double _rad(double d) => d * pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / boxW;
    final c = Offset(_cx * k, _cy * k);
    Paint stroke(Color color, double w) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * k
      ..strokeCap = StrokeCap.butt;
    void arc(double r, double from, double sweep, Paint p) =>
        canvas.drawArc(Rect.fromCircle(center: c, radius: r * k), _rad(from), _rad(sweep), false, p);
    // ombra sotto gli archi
    final shadow = Paint()
      ..color = Colors.black.withOpacity(0.22)
      ..style = PaintingStyle.stroke
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    canvas.save();
    canvas.translate(0, 3 * k);
    arc(_rOut, _start, _sweep, shadow..strokeWidth = _wOut * k);
    arc(_rIn, _start, _sweep, shadow..strokeWidth = _wIn * k);
    canvas.restore();
    // binari bianchi
    final track = Colors.white.withOpacity(0.85);
    arc(_rOut, _start, _sweep, stroke(track, _wOut));
    arc(_rIn, _start, _sweep, stroke(track, _wIn));
    // energie a tacche
    final n = max(1, maxEnergy);
    final seg = (_sweep - _gap * (n - 1)) / n;
    for (var i = 0; i < energy.clamp(0, n); i++) {
      arc(_rOut, _start + i * (seg + _gap), seg, stroke(kTableDark, _wOut));
    }
    // PS: verde, arancio sotto metà, rosso sotto un quarto
    final f = hp.clamp(0.0, 1.0);
    if (f > 0) arc(_rIn, _start, _sweep * f, stroke(f <= 0.25 ? Pal.bad : (f <= 0.5 ? Pal.warn : Pal.ok), _wIn));
  }

  @override
  bool shouldRepaint(_CrescentPainter old) => old.hp != hp || old.energy != energy || old.maxEnergy != maxEnergy;
}

/// Il colore scuro dei bottoni del Tavolo (e delle energie nella mezzaluna).
const kTableDark = Color(0xFF292D32);
