import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/clue_service.dart';
import '../services/party_service.dart';
import '../services/table_service.dart';
import '../services/victory_service.dart';
import '../table/victory.dart';
import '../theme.dart';

/// "Corsa al titolo": per ogni giocatore l'avanzamento in ogni via in gioco ("Marco · Medaglie 1/4 · Indizi 2/3 ·
/// Titolo 50%..."). Tutti vedono chi è vicino a vincere e possono rallentarlo, senza sapere dove si trova.
class RaceCard extends StatelessWidget {
  final String party, me;
  const RaceCard({super.key, required this.party, required this.me});

  static const _colors = [Color(0xFFD08A00), Color(0xFFF2C14E)];

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: TableService.watchState(party),
        builder: (context, stSnap) {
          final st = stSnap.data;
          // al tavolo ci sono i titoli segreti (scheda "I tuoi titoli" in cima alla Home)
          if (st?['started'] != true || st?['titleMode'] == true) return const SizedBox.shrink();
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: PartyService.watchPlayers(party),
            builder: (context, pSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: VictoryService.watchPartyUsers(party),
              builder: (context, uSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: ClueService.watchClues(party),
                builder: (context, cSnap) {
                  final players = [for (final d in pSnap.data?.docs ?? const []) d.id];
                  if (players.isEmpty) return const SizedBox.shrink();
                  final users = <String, Map<String, dynamic>>{
                    for (final d in uSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.id: d.data(),
                  };
                  final clues = <Map<String, dynamic>>[
                    for (final d in cSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.data(),
                  ];
                  final rows = [
                    for (final p in players)
                      (
                        uid: p,
                        prog: progressOf(st, users[p], cluesInHand: ClueService.progress(clues, p), players: players.length),
                      ),
                  ]..sort((a, b) => (bestWay(b.prog)?.ratio ?? 0).compareTo(bestWay(a.prog)?.ratio ?? 0));
                  final lead = rows.first;
                  final leadBest = bestWay(lead.prog);
                  return Container(
                    margin: const EdgeInsets.only(top: 10),
                    decoration: BoxDecoration(
                      color: Pal.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Pal.line, width: 2),
                    ),
                    child: Theme(
                      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        title: const Text('Corsa al titolo', style: TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: leadBest == null || leadBest.ratio == 0
                            ? Text('Nessuno è ancora avanti', style: TextStyle(color: Pal.sub, fontSize: 12))
                            : Text('In testa: ${lead.uid == me ? 'tu' : lead.uid} · ${leadBest.label}',
                                style: TextStyle(color: Pal.sub, fontSize: 12)),
                        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final r in rows)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('${r.uid == me ? 'Tu' : r.uid} · Lv ${(users[r.uid]?['gameLevel'] as num?)?.toInt() ?? 1}',
                                    style: const TextStyle(fontWeight: FontWeight.w800)),
                                const SizedBox(height: 4),
                                Wrap(spacing: 6, runSpacing: 4, children: [
                                  for (final w in r.prog) _chip(w),
                                ]),
                              ]),
                            ),
                          Text(
                            [
                              for (final id in activeWays(st))
                                '${winWay(id).name}: ${winWay(id).title}'
                                    '${winWay(id).finalChallenge.isEmpty ? '' : ' (poi ${winWay(id).finalChallenge})'}',
                            ].join(' · '),
                            style: TextStyle(color: Pal.sub, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      );

  Widget _chip(WayProgress w) {
    final done = w.done;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        gradient: done ? const LinearGradient(colors: _colors) : null,
        color: done ? null : Pal.bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(w.label,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: done ? Colors.white : Pal.ink)),
    );
  }
}
