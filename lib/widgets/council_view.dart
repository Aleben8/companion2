import 'package:flutter/material.dart';

import '../services/council_service.dart';
import '../table/council.dart';
import '../table/zones.dart';
import '../theme.dart';
import 'common.dart';

/// L'ambra del Consiglio (spilla e popup).
const List<Color> kCouncilColors = [Color(0xFFD9822B), Color(0xFFF2B65A)];

String councilZoneName(String z) => zoneSpec(z).name;

/// Icona della proposta (provvisoria, finché non arrivano quelle disegnate).
IconData councilIcon(String key) => switch (key) {
      Council.guaritori => Icons.healing,
      Council.mercato => Icons.storefront,
      Council.strade => Icons.alt_route,
      Council.tregua => Icons.handshake_outlined,
      Council.arena => Icons.sports_kabaddi,
      Council.appello => Icons.campaign_outlined,
      Council.caccia => Icons.catching_pokemon,
      _ => Icons.how_to_vote,
    };

/// Il Consiglio della Gilda di un giorno: le 3 proposte (un tocco per votare, si può cambiare), quanti hanno votato e,
/// a voto chiuso, la proposta vinta con chi ha votato cosa.
class CouncilView extends StatefulWidget {
  final String party, uid;
  final int day;
  const CouncilView({super.key, required this.party, required this.uid, required this.day});
  @override
  State<CouncilView> createState() => _CouncilViewState();
}

class _CouncilViewState extends State<CouncilView> {
  late final Stream<Map<String, dynamic>?> _doc = CouncilService.watchDay(widget.party, widget.day);
  bool _busy = false;

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _card(CouncilOption o, int i, {required bool mine, required bool won, required bool closed, int? votes}) {
    final hi = mine || won;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: hi ? Pal.tint(const Color(0xFFFFF1DE)) : Pal.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: closed || _busy ? null : () => _run(() => CouncilService.vote(widget.party, widget.uid, widget.day, i)),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: hi ? kCouncilColors.first : Pal.line, width: hi ? 2.4 : 1.2),
            ),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(shape: BoxShape.circle, color: kCouncilColors.first.withOpacity(0.15)),
                child: Icon(councilIcon(o.key), color: kCouncilColors.first, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(o.title(councilZoneName),
                      style: TextStyle(color: Pal.ink, fontSize: 16, fontWeight: FontWeight.w800, height: 1.2)),
                  const SizedBox(height: 3),
                  Text(o.text, style: TextStyle(color: Pal.sub, fontSize: 12.5, height: 1.3)),
                ]),
              ),
              if (votes != null) ...[
                const SizedBox(width: 8),
                Text('$votes', style: TextStyle(color: kCouncilColors.first, fontSize: 20, fontWeight: FontWeight.w900)),
              ] else if (mine) ...[
                const SizedBox(width: 8),
                Icon(Icons.check_circle, color: kCouncilColors.first),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: _doc,
        builder: (context, snap) {
          final c = snap.data;
          if (c == null) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('Oggi il Consiglio non si riunisce.', style: TextStyle(color: Pal.sub)),
            );
          }
          final options = [for (final o in (c['options'] as List? ?? const [])) CouncilOption.parse(o)]
              .whereType<CouncilOption>()
              .toList();
          final voters = (c['voters'] as List? ?? const []).map((e) => '$e').toList();
          final votes = Map<String, dynamic>.from(c['votes'] as Map? ?? const {});
          final closed = c['closed'] == true;
          final winner = c['winner'] is num ? (c['winner'] as num).toInt() : null;
          final mine = votes[widget.uid] is num ? (votes[widget.uid] as num).toInt() : null;
          int count(int i) => votes.values.where((v) => v is num && v.toInt() == i).length;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            if (!closed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Discutete ad alta voce e votate una proposta: vale per tutti fino all’alba di domani. '
                  'Puoi cambiare voto finché il Consiglio non decide.',
                  style: TextStyle(color: Pal.sub, fontSize: 13, height: 1.35),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  winner == null
                      ? 'Nessuno ha votato: oggi non cambia nulla.'
                      : 'Il Consiglio ha deciso: ${options[winner].title(councilZoneName)}',
                  style: TextStyle(color: Pal.ink, fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
            for (var i = 0; i < options.length; i++)
              _card(options[i], i,
                  mine: mine == i, won: closed && winner == i, closed: closed, votes: closed ? count(i) : null),
            if (!closed) ...[
              Text('Hanno votato ${votes.length} su ${voters.length}',
                  textAlign: TextAlign.center, style: TextStyle(color: Pal.ink, fontWeight: FontWeight.w700)),
              if (councilCanClose(votes, voters.length))
                TextButton(
                  onPressed: _busy ? null : () => _run(() => CouncilService.close(widget.party, widget.day)),
                  child: const Text('Chiudi il voto'),
                ),
            ] else
              Text(councilVoteLine(votes, voters, options, councilZoneName),
                  style: TextStyle(color: Pal.sub, fontSize: 12.5, height: 1.35)),
          ]);
        },
      );
}

/// Il Consiglio in un pannello dal basso (dalla lavagna della Gilda).
Future<void> showCouncil(BuildContext context, String party, String uid, int day) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text('Consiglio della Gilda · Giorno $day',
                style: TextStyle(color: Pal.ink, fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            CouncilView(party: party, uid: uid, day: day),
          ]),
        ),
      ),
    );

/// "Oggi: Tregua a Fumaria" in cima alla tab Tavolo, per tutto il giorno (niente se non c'è un effetto).
class CouncilBanner extends StatelessWidget {
  final Map<String, dynamic>? state;
  const CouncilBanner({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final e = councilEffect(state);
    final o = e == null ? null : CouncilOption.parse(e);
    if (o == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: kCouncilColors),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        Icon(councilIcon(o.key), color: Colors.white, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Oggi: ${o.title(councilZoneName)}',
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
            Text(o.text, style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.3)),
          ]),
        ),
      ]),
    );
  }
}
