import 'package:flutter/material.dart';

import '../table/signs.dart';

/// Segni nel settore: la riga in evidenza nella scheda "La tua posizione" (icona, frase e bottone dell'azione).
/// Compare con una breve dissolvenza; se l'azione non si può fare il bottone è grigio e dice perché.
class SectorSignRow extends StatelessWidget {
  final SignKind kind;
  final String text;
  final String? block; // perché il bottone è grigio (null = si può usare)
  final bool busy;
  final VoidCallback onTap;
  const SectorSignRow(
      {super.key, required this.kind, required this.text, required this.onTap, this.block, this.busy = false});

  // TODO icone: segnaposto finché Ale non manda impronta, scintille e fumetto
  static IconData iconOf(SignKind k) => switch (k) {
        SignKind.impronte => Icons.pets,
        SignKind.scompiglio => Icons.flare,
        SignKind.voci => Icons.chat_bubble_outline,
      };

  @override
  Widget build(BuildContext context) {
    final on = block == null && !busy;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOut,
      builder: (context, t, child) =>
          Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 6 * (1 - t)), child: child)),
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.28),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withOpacity(0.45)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(iconOf(kind), color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700, fontStyle: FontStyle.italic)),
            ),
          ]),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: Material(
              color: on ? Colors.white : Colors.white.withOpacity(0.35),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: on ? onTap : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  child: Text(signAction(kind),
                      style: TextStyle(
                          color: on ? const Color(0xFF2B2B2B) : Colors.white.withOpacity(0.85),
                          fontSize: 13,
                          fontWeight: FontWeight.w800)),
                ),
              ),
            ),
          ),
          if (block != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(block!,
                  textAlign: TextAlign.right,
                  style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 11, fontWeight: FontWeight.w600)),
            ),
        ]),
      ),
    );
  }
}
