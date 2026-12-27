import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../items.dart';
import '../mode.dart';
import '../services/clue_service.dart';
import '../services/location_service.dart';
import '../theme.dart';
import 'common.dart';
import 'drop.dart';

/// Pulsante "Cerca indizi qui", da mettere nella sezione dei movimenti.
/// Al tavolo costa 1 azione e cerca nel tuo settore; dal vivo cerca entro [kClueRadiusMeters].
class ClueSearchButton extends StatefulWidget {
  final String party;
  final String uid;
  final bool enabled; // es. al tavolo solo quando puoi agire
  final String? disabledReason; // perché non si può cercare adesso (fasi del giorno)
  const ClueSearchButton({super.key, required this.party, required this.uid, this.enabled = true, this.disabledReason});

  @override
  State<ClueSearchButton> createState() => _ClueSearchButtonState();
}

class _ClueSearchButtonState extends State<ClueSearchButton> {
  bool _busy = false;

  Future<void> _search() async {
    setState(() => _busy = true);
    try {
      Position? pos;
      if (!kTableMode) pos = await context.read<LocationService>().current();
      final res = await ClueService.search(party: widget.party, uid: widget.uid, pos: pos);
      final found = res.clues;
      if (!mounted) return;
      if (found.isNotEmpty || res.foreign.isEmpty) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(found.isEmpty
                ? (res.item != null ? 'Hai trovato qualcosa!' : 'Nessun indizio qui')
                : 'Hai trovato ${found.length == 1 ? 'un tuo indizio' : '${found.length} tuoi indizi'}!'),
            content: found.isEmpty
                ? Text(res.item != null
                    ? '🎁 Frugando hai trovato uno strumento: ${res.item}'
                    : 'Non c’è niente da raccogliere in questo punto.')
                : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final c in found) ...[
                      Text('${c['symbol']}${c['number']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                      if ('${c['text'] ?? ''}'.trim().isNotEmpty)
                        Text('${c['text']}', style: const TextStyle(fontStyle: FontStyle.italic)),
                      if (c['nextHint'] != null) Text('${c['nextHint']}', style: const TextStyle(fontSize: 12)),
                      if (kTableMode)
                        Text('Prendi la carta ${c['symbol']}${c['number']} dal tavolo.',
                            style: TextStyle(color: Pal.sub, fontSize: 12)),
                      const SizedBox(height: 10),
                    ],
                    CoinText('+$kCoinsDeclare 🪙 per indizio. Li ritrovi nella tab Party.', style: TextStyle(color: Pal.sub, fontSize: 12)),
                  ]),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Ok'))],
          ),
        );
      }
      for (final c in res.foreign) {
        if (!mounted) return;
        await _foreignChoice(c);
      }
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Un indizio non tuo: vedi solo simbolo e numero (mai il testo) e scegli cosa farne.
  Future<void> _foreignChoice(Map<String, dynamic> c) async {
    final label = '${c['symbol']}${c['number']}';
    final moved = c['moved'] == true;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('Hai trovato l’indizio $label'),
        content: const Text('Non è tuo: non puoi leggerlo. Cosa ne fai?'),
        actionsAlignment: MainAxisAlignment.start,
        actionsOverflowDirection: VerticalDirection.down,
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'leave'), child: const Text('Lascialo e cerca ancora (30% di uno strumento)')),
          if (kTableMode)
            TextButton(
                onPressed: moved ? null : () => Navigator.pop(ctx, 'move'),
                child: Text(moved ? 'Spostalo (già spostato una volta)' : 'Spostalo in un altro settore della zona (1 azione)')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, 'take'),
              child: const CoinText('Prendilo: lo vedranno tutti (+$kCoinsDeclare 🪙 e uno strumento)')),
        ],
      ),
    );
    try {
      switch (choice) {
        case 'leave':
          final item = await ClueService.leaveClue(widget.party, widget.uid, '${c['id']}');
          if (mounted) snack(context, item == null ? 'Lo lasci dov’era. Frugando non trovi altro.' : '🎁 Frugando trovi: $item');
        case 'move':
          final targets = await ClueService.moveTargets(widget.party, widget.uid);
          if (!mounted) return;
          final sector = await showDialog<int>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: Text('Dove nascondi $label?'),
              children: [
                for (final n in targets) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, n), child: Text('Settore $n')),
              ],
            ),
          );
          if (sector == null) {
            if (mounted) snack(context, 'L’hai lasciato dov’era');
            return;
          }
          await ClueService.moveClue(widget.party, widget.uid, '${c['id']}', sector);
          if (mounted) snack(context, '$label ora è nascosto nel settore $sector');
        case 'take':
          final item = await ClueService.takeClue(widget.party, widget.uid, '${c['id']}');
          if (mounted) snack(context, '📣 Hai preso $label: lo sanno tutti. +$kCoinsDeclare 🪙${item.isEmpty ? '' : ' e $item'}');
      }
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<String?>(
      stream: ClueService.watchPhase(widget.party),
      builder: (context, snap) {
        final phase = snap.data;
        if (phase != 'playing' && phase != 'placing') return const SizedBox.shrink();
        final playing = phase == 'playing';
        final label = !playing
            ? 'Cerca indizi (piazzamento in corso)'
            : !widget.enabled
                ? 'Cerca indizi (${widget.disabledReason?.toLowerCase() ?? 'non è il tuo turno'})'
                : (kTableMode ? 'Cerca indizi qui (1 azione)' : 'Cerca indizi qui');
        return Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 6),
          child: DropButton(
            label: label,
            icon: Icons.search,
            colors: const [Color(0xFF8E6BD8), Color(0xFFD08AE0)],
            busy: _busy,
            onTap: (playing && widget.enabled) ? _search : null,
          ),
        );
      },
    );
  }
}
