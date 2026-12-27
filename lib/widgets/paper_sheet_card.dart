import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/battle_service.dart';
import '../services/paper_sheet_service.dart';
import '../services/session.dart';
import '../theme.dart';
import 'common.dart';
import 'drop.dart';

/// "Scheda da stampare": il personaggio in PDF per il gioco da tavolo di carta (`PaperSheetService`).
class PaperSheetCard extends StatefulWidget {
  final Map<String, dynamic> pokemon;
  const PaperSheetCard({super.key, required this.pokemon});
  @override
  State<PaperSheetCard> createState() => _PaperSheetCardState();
}

class _PaperSheetCardState extends State<PaperSheetCard> {
  bool _busy = false;

  Future<void> _make() async {
    final s = context.read<Session>();
    setState(() => _busy = true);
    try {
      final moves = await BattleService.loadMoves(s.userName!, s.pokemonId!);
      await PaperSheetService.share(player: s.userName!, pokemon: widget.pokemon, moves: moves);
    } catch (e) {
      debugPrint('Scheda PDF: $e');
      if (mounted) snack(context, 'Non sono riuscito a creare il PDF', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => DropCard(
        label: 'Gioco da tavolo',
        labelOnTop: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Il tuo personaggio su un foglio A4, per giocare senza telefono.', style: TextStyle(color: Pal.sub, fontSize: 12)),
          const SizedBox(height: 10),
          DropButton(label: 'Scarica la scheda PDF', icon: Icons.print, busy: _busy, onTap: _busy ? null : _make),
        ]),
      );
}
