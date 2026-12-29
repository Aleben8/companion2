import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/item_service.dart';
import '../services/rival_service.dart';
import '../mode.dart';
import '../table/levels.dart';
import '../table/titles.dart' show kTitlePvp;
import '../table/sectors.dart' show kRegionChallengeCost;
import '../theme.dart';
import 'common.dart';
import 'drop.dart';

/// Partita in solitario: i rivali NPC. Se uno è nel tuo settore lo puoi sfidare ([onChallenge], 1 azione); sotto, tutti
/// i rivali con Pokémon, livello e se li hai già battuti (dove sono non si vede: vanno trovati con tracce e locali).
class RivalsCard extends StatefulWidget {
  final String party, me;
  final Map? pos;
  final int round;
  final ValueChanged<String> onChallenge;
  const RivalsCard({
    super.key,
    required this.party,
    required this.me,
    required this.pos,
    required this.round,
    required this.onChallenge,
  });
  @override
  State<RivalsCard> createState() => _RivalsCardState();
}

class _RivalsCardState extends State<RivalsCard> {
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _rivals = RivalService.watch(widget.party);
  late final Stream<Map<String, dynamic>?> _user = ItemService.watchUser(widget.me);

  static int _i(dynamic v) => v is num ? v.toInt() : 0;

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: _user,
        builder: (context, uSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _rivals,
          builder: (context, snap) {
            final all = [for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.data()];
            if (all.isEmpty) return const SizedBox.shrink();
            final beaten = {for (final b in (uSnap.data?['pvpBeaten'] as List? ?? const [])) '$b'};
            bool hereOf(Map r) {
              final p = r['pos'] as Map?;
              return widget.pos != null &&
                  p?['zone'] == widget.pos!['zone'] &&
                  _i(p?['sector']) == _i(widget.pos!['sector']);
            }

            final here = [for (final r in all) if (hereOf(r)) r];
            return Padding(
              padding: const EdgeInsets.only(top: 18),
              child: DropCard(
                colors: typeColors('Lotta'),
                label: 'Rivali',
                labelOnTop: true,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final r in here) ...[
                    Text(
                      RivalService.resting(r, widget.round)
                          ? '${r['name']} è qui, al rifugio a curarsi: ora non si può sfidare.'
                          : '${r['name']} è qui, con ${(r['leader'] as Map?)?['pokemon'] ?? 'il suo Pokémon'}.',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (!RivalService.resting(r, widget.round))
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 10),
                        child: DropButton(
                          label: 'Sfida ${r['name']} ($kRegionChallengeCost azione)',
                          icon: Icons.sports_mma,
                          colors: typeColors('Lotta'),
                          height: 42,
                          onTap: () => widget.onChallenge('${r['name']}'),
                        ),
                      ),
                  ],
                  for (final r in all)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(children: [
                        PokemonImage('${(r['leader'] as Map?)?['pokemon'] ?? ''}', size: 32),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('${r['name']} · ${(r['leader'] as Map?)?['pokemon'] ?? ''} · Lv ${_i(r['level'])}',
                              style: const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        if (beaten.contains('${r['name']}'))
                          Text('battuto ✓', style: TextStyle(color: Pal.ok, fontSize: 12, fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      kOpenPositions
                          ? 'Si spostano a ogni fase e sulla mappa vedi dove sono. Quando vi trovate nello stesso settore ti '
                              'sfidano.${isBase(TableClock.state) ? ' Ogni rivale battuto vale una medaglia.' : ' Battere $kTitlePvp rivali diversi vale il titolo Duellante.'}'
                          : 'Si spostano a ogni fase e lasciano tracce: per trovarli cerca tracce e parla con i locali. Quando vi '
                              'trovate nello stesso settore ti sfidano. Battere $kTitlePvp rivali diversi vale il titolo Duellante.',
                      style: TextStyle(color: Pal.sub, fontSize: 12),
                    ),
                  ),
                ]),
              ),
            );
          },
        ),
      );
}
