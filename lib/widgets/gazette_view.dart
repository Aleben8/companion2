import 'package:flutter/material.dart';

import '../services/gazette_service.dart';
import '../table/gazette.dart';
import '../table/zones.dart';
import '../theme.dart';
import 'common.dart';
import 'drop.dart';

const List<Color> kGazetteColors = [Color(0xFFB8741F), Color(0xFFE3A64A)]; // l'oro della testata

/// La Gazzetta di Zenitia di un giorno: le notizie (uguali per tutti) e, per chi la compra, la notizia in più
/// dell'edizione completa.
class GazetteView extends StatefulWidget {
  final String party, uid;
  final int day;
  const GazetteView({super.key, required this.party, required this.uid, required this.day});
  @override
  State<GazetteView> createState() => _GazetteViewState();
}

class _GazetteViewState extends State<GazetteView> {
  late final Stream<Map<String, dynamic>?> _doc = GazetteService.watchDay(widget.party, widget.day);
  bool _busy = false;

  Future<void> _buy() async {
    setState(() => _busy = true);
    try {
      await GazetteService.buy(widget.party, widget.uid, widget.day);
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _item(GazetteNews n) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            [
              if (n.zone != null) zoneSpec(n.zone!).name.toUpperCase(),
              if (n.kind != GazetteKind.color) GazetteKind.label(n.kind).toUpperCase(),
            ].join(' · ').ifEmpty(GazetteKind.label(n.kind).toUpperCase()),
            style: TextStyle(color: kGazetteColors.first, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.8),
          ),
          const SizedBox(height: 2),
          Text(n.text, style: TextStyle(color: Pal.ink, fontSize: 15, height: 1.3, fontWeight: FontWeight.w600)),
        ]),
      );

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: _doc,
        builder: (context, snap) {
          final g = snap.data;
          final news = [for (final n in (g?['news'] as List? ?? const [])) GazetteNews.parse(n)].whereType<GazetteNews>();
          final extra = GazetteNews.parse(g?['extra']);
          final bought = (g?['buyers'] as List? ?? const []).contains(widget.uid);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Image.asset('assets/images/icons/gazzetta.png', width: 54, height: 54),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Gazzetta di Zenitia',
                      style: TextStyle(color: Pal.ink, fontSize: 20, fontWeight: FontWeight.w800, fontStyle: FontStyle.italic)),
                  Text('Giorno ${widget.day} · stampata a Corteluce, portata all’alba dai corrieri',
                      style: TextStyle(color: Pal.sub, fontSize: 11.5)),
                ]),
              ),
            ]),
            Divider(height: 22, color: kGazetteColors.first.withOpacity(0.4), thickness: 1.2),
            if (g == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('I corrieri non sono ancora passati.', style: TextStyle(color: Pal.sub)),
              )
            else ...[
              for (final n in news) _item(n),
              if (extra != null && bought) ...[
                Text('EDIZIONE COMPLETA',
                    style: TextStyle(color: kGazetteColors.first, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                const SizedBox(height: 6),
                _item(extra),
              ] else if (extra != null)
                DropButton(
                  label: 'Edizione completa · $kGazetteFullPrice 🪙',
                  icon: Icons.auto_stories,
                  colors: kGazetteColors,
                  height: 44,
                  busy: _busy,
                  onTap: _busy ? null : _buy,
                )
              else
                Text('Oggi l’edizione completa non ha altro da raccontare.', style: TextStyle(color: Pal.sub, fontSize: 12)),
            ],
          ]);
        },
      );
}

/// La Gazzetta in un pannello dal basso (dalla spilla della Gilda, per tutto il giorno).
Future<void> showGazette(BuildContext context, String party, String uid, int day) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: GazetteView(party: party, uid: uid, day: day),
        ),
      ),
    );

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
