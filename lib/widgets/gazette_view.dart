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

  /// Icona della notizia utile (provvisoria, finché non arrivano quelle disegnate).
  static IconData _icon(String kind) => switch (kind) {
        GazetteKind.traffic => Icons.directions_walk,
        GazetteKind.event => Icons.thunderstorm_outlined,
        GazetteKind.legendary => Icons.auto_awesome,
        GazetteKind.dropped => Icons.search,
        GazetteKind.chronicle => Icons.emoji_events_outlined,
        _ => Icons.pets,
      };

  static Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(title.toUpperCase(),
            style: TextStyle(color: kGazetteColors.first, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
      );

  /// "Dalla Gilda": icona, regione, titolo in evidenza e, sotto, una riga piccola che dice cosa farne.
  Widget _useful(GazetteNews n) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
        decoration: BoxDecoration(
          color: Pal.tint(const Color(0xFFFFF6E6)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kGazetteColors.last.withOpacity(0.6)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(shape: BoxShape.circle, color: kGazetteColors.first.withOpacity(0.14)),
            child: Icon(_icon(n.kind), color: kGazetteColors.first, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                [if (n.zone != null) zoneSpec(n.zone!).name, GazetteKind.label(n.kind)].join(' · ').toUpperCase(),
                style: TextStyle(color: kGazetteColors.first, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.8),
              ),
              const SizedBox(height: 3),
              Text(n.text, style: TextStyle(color: Pal.ink, fontSize: 16.5, height: 1.25, fontWeight: FontWeight.w800)),
              if (n.hint != null) ...[
                const SizedBox(height: 4),
                Text(n.hint!, style: TextStyle(color: Pal.sub, fontSize: 12.5, height: 1.3)),
              ],
            ]),
          ),
        ]),
      );

  /// "Voci e curiosità": più piccole e meno marcate, senza icona.
  Widget _color(GazetteNews n) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (n.zone != null)
            Text(zoneSpec(n.zone!).name.toUpperCase(),
                style: TextStyle(color: Pal.sub, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
          const SizedBox(height: 1),
          Text(n.text, style: TextStyle(color: Pal.ink.withOpacity(0.8), fontSize: 13.5, height: 1.3)),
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
              _section('Dalla Gilda'),
              for (final n in news.where((n) => GazetteKind.isUseful(n.kind))) _useful(n),
              if (extra != null && bought) _useful(extra),
              if (extra != null && !bought)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: DropButton(
                    label: 'Edizione completa · $kGazetteFullPrice 🪙',
                    icon: Icons.auto_stories,
                    colors: kGazetteColors,
                    height: 44,
                    busy: _busy,
                    onTap: _busy ? null : _buy,
                  ),
                ),
              const SizedBox(height: 14),
              _section('Voci e curiosità'),
              for (final n in news.where((n) => !GazetteKind.isUseful(n.kind))) _color(n),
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
