import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../mode.dart';
import '../services/location_service.dart';
import '../services/search_service.dart';
import 'common.dart';
import 'drop.dart';

/// Pulsante "Cerca": al tavolo costa 1 azione e cerca nel tuo settore; dal vivo cerca dove ti trovi, poi si aspetta.
class SearchButton extends StatefulWidget {
  final String party;
  final String uid;
  final String? disabledReason; // perché non si può cercare adesso (null = si può)
  const SearchButton({super.key, required this.party, required this.uid, this.disabledReason});

  @override
  State<SearchButton> createState() => _SearchButtonState();
}

class _SearchButtonState extends State<SearchButton> {
  bool _busy = false;

  Future<void> _search() async {
    setState(() => _busy = true);
    try {
      Position? pos;
      if (!kTableMode) pos = await context.read<LocationService>().current();
      final item = await SearchService.search(party: widget.party, uid: widget.uid, pos: pos);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(item == null ? 'Niente qui' : 'Hai trovato qualcosa!'),
          content: Text(item == null
              ? 'Non c’è niente da raccogliere in questo punto.'
              : '🎁 Frugando hai trovato uno strumento: $item'),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Ok'))],
        ),
      );
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 6),
        child: DropButton(
          label: widget.disabledReason == null ? 'Cerca' : 'Cerca · ${widget.disabledReason!.toLowerCase()}',
          icon: Icons.search,
          colors: const [Color(0xFF8E6BD8), Color(0xFFD08AE0)],
          busy: _busy,
          onTap: widget.disabledReason == null ? _search : null,
        ),
      );
}
