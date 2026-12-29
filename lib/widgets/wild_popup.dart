import 'dart:async';

import 'package:flutter/material.dart';

import '../gyms.dart' show kWildHp;
import '../items.dart' show kCoinsWild;
import '../table/levels.dart';
import '../table/sectors.dart' show kWildDecideSeconds, kWildFleeCost;

/// Quando scade il tempo per scegliere davanti al selvatico: lo aggiorna GamePopupsWatcher (appena il server scrive
/// l'ora dell'incontro; per gli incontri senza ora, da quando la app li vede). Popup e scheda del Tavolo lo ascoltano.
final ValueNotifier<DateTime?> kWildDeadline = ValueNotifier<DateTime?>(null);

/// Il popup dell'incontro con un Pokémon selvatico: scheda bianca, titolo "Selvatico" (Berkshire Swash), chi hai
/// incontrato, un riassunto, il conto alla rovescia e i bottoni Affronta / Ci penso / Scappa. L'impronta a destra,
/// tagliata a metà dal bordo. "Ci penso" (o un tocco fuori) chiude il popup: resta la scheda nella tab Tavolo, e allo
/// scadere del tempo la lotta parte da sola (il selvatico attacca per primo).
Future<void> showWildPopup(
  BuildContext context, {
  required String name,
  required Future<void> Function() onFight,
  required Future<void> Function() onFlee,
  void Function(BuildContext popupContext)? onOpen,
}) =>
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Chiudi',
      barrierColor: Colors.black45,
      transitionDuration: const Duration(milliseconds: 200),
      transitionBuilder: (context, a, _, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)), child: child),
      ),
      pageBuilder: (ctx, _, __) {
        onOpen?.call(ctx);
        return Center(
          child: WildPopupCard(
            name: name,
            onFight: () async {
              _closeOwn(ctx);
              await onFight();
            },
            onLater: () => _closeOwn(ctx),
            onFlee: () async {
              _closeOwn(ctx);
              await onFlee();
            },
          ),
        );
      },
    );

/// Toglie solo questo popup (se sopra se n'è aperto un altro, quello resta).
void _closeOwn(BuildContext ctx) {
  if (!ctx.mounted) return;
  final route = ModalRoute.of(ctx);
  if (route != null && route.isActive) Navigator.of(ctx).removeRoute(route);
}

/// Chiude il popup del selvatico aperto con [showWildPopup] (il contesto arriva da onOpen).
void closeWildPopup(BuildContext? ctx) {
  if (ctx != null) _closeOwn(ctx);
}

const Color _ink = Color(0xFF444444);

/// La scheda del selvatico: nel popup e, uguale, nella tab Tavolo (lì senza "Ci penso").
class WildPopupCard extends StatelessWidget {
  final String name;
  final DateTime? deadline; // se manca, quella di [kWildDeadline]
  final double? width; // se manca, il 90% dello schermo (al massimo 560)
  final VoidCallback? onFight, onFlee, onLater;
  const WildPopupCard({super.key, required this.name, this.deadline, this.width, this.onFight, this.onFlee, this.onLater});

  @override
  Widget build(BuildContext context) {
    final w = width ?? (MediaQuery.sizeOf(context).width * 0.9).clamp(260.0, 560.0).toDouble();
    final icon = w * 0.32;
    const spaced = TextStyle(color: _ink, letterSpacing: 1.6, height: 1.35);
    final gap = w * 0.035;
    return Material(
      color: Colors.transparent,
      child: Container(
        width: w,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(40),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 18, offset: Offset(0, 6))],
        ),
        child: Stack(children: [
          // l'impronta: la sua metà verticale coincide con il bordo destro
          Positioned(
            right: -icon / 2,
            top: 0,
            bottom: 0,
            child: Center(child: Image.asset('assets/images/icons/selvatico.png', width: icon, height: icon)),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(w * 0.07, 18, w * 0.07, 22),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Selvatico',
                    style: TextStyle(fontFamily: 'BerkshireSwash', color: _ink, fontSize: 46, height: 1.15)),
              ),
              const SizedBox(height: 4),
              Text('Hai incontrato un $name selvatico',
                  textAlign: TextAlign.center, style: spaced.copyWith(fontSize: 18)),
              const SizedBox(height: 14),
              Text(kOpenPositions
                      ? '$kWildHp PS · Fuga: d20 + Destrezza, con $kOpenFleeCd o più è gratis, sotto costa $kWildFleeCost azione'
                      : '$kWildHp PS · Scappare costa $kWildFleeCost ${kWildFleeCost == 1 ? 'azione' : 'azioni'}',
                  textAlign: TextAlign.center, style: spaced.copyWith(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text('Catturalo con un Prisma: +$kCoinsWild monete e un’abilità della sua famiglia',
                  textAlign: TextAlign.center, style: spaced.copyWith(fontSize: 12, color: const Color(0xFF777777))),
              ValueListenableBuilder<DateTime?>(
                valueListenable: kWildDeadline,
                builder: (context, shared, _) {
                  final dl = deadline ?? shared;
                  return dl == null
                      ? const SizedBox(height: 4)
                      : Padding(padding: const EdgeInsets.only(top: 12), child: WildCountdown(deadline: dl));
                },
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: _PillButton(label: 'Affronta', onTap: onFight)),
                SizedBox(width: gap),
                Expanded(child: _PillButton(label: 'Scappa', onTap: onFlee)),
              ]),
              // "Ci penso" sotto, al centro, largo come un bottone
              if (onLater != null) ...[
                const SizedBox(height: 14),
                FractionallySizedBox(widthFactor: 0.5, child: _PillButton(label: 'Ci penso', onTap: onLater)),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

/// "Ti attacca tra 23 s" con una barretta che si svuota (nel popup e nella scheda del Tavolo).
class WildCountdown extends StatefulWidget {
  final DateTime deadline;
  final bool compact;
  const WildCountdown({super.key, required this.deadline, this.compact = false});

  @override
  State<WildCountdown> createState() => _WildCountdownState();
}

class _WildCountdownState extends State<WildCountdown> {
  // creato subito (non "late": un campo late nascerebbe solo al primo uso, cioè mai, e i secondi resterebbero fermi)
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.deadline.difference(DateTime.now());
    final secs = left.isNegative ? 0 : (left.inMilliseconds / 1000).ceil();
    final frac = (left.inMilliseconds / (kWildDecideSeconds * 1000)).clamp(0.0, 1.0);
    final urgent = secs <= 10;
    final color = urgent ? const Color(0xFFD9534F) : const Color(0xFF4CAF50);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text(secs == 0 ? 'Ti attacca!' : 'Se non scegli, ti attacca tra $secs s',
          textAlign: TextAlign.center,
          style: TextStyle(
              color: urgent ? color : _ink,
              fontSize: widget.compact ? 12 : 13,
              fontWeight: FontWeight.w700,
              letterSpacing: widget.compact ? 0 : 1)),
      const SizedBox(height: 4),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(value: frac, minHeight: 5, color: color, backgroundColor: const Color(0xFFE0E0E0)),
      ),
    ]);
  }
}

class _PillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const _PillButton({required this.label, this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        elevation: 6,
        shadowColor: const Color(0x66000000),
        borderRadius: BorderRadius.circular(30),
        child: InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, style: const TextStyle(color: _ink, fontSize: 20, letterSpacing: 2)),
              ),
            ),
          ),
        ),
      );
}
