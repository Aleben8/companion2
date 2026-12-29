import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../screens/hex_map_view.dart';
import '../services/party_service.dart';
import '../services/rival_service.dart';
import '../services/title_service.dart';
import '../services/victory_service.dart';
import '../table/hexmap.dart';
import '../table/levels.dart';
import '../table/rivals.dart';
import '../table/zones.dart';
import '../theme.dart';
import 'drop.dart';

/// Colori delle pedine, nell'ordine dei giocatori della partita (poi i rivali in solitario).
const List<Color> kPawnColors = [
  Color(0xFF7B4FD6), Color(0xFFE2543A), Color(0xFF1F9D74), Color(0xFFE39A12), Color(0xFF2B7FD0), //
  Color(0xFFD0418F), Color(0xFF5D6B2F), Color(0xFF7A4B32), Color(0xFF3B3F4A), Color(0xFF18A2B8),
];

int _i(dynamic v) => v is num ? v.toInt() : 0;

/// Un giocatore (o un rivale) sulla mappa: tutto quello che con le posizioni visibili vedono tutti.
class TablePawn {
  final String name;
  final Color color;
  final Map? pos;
  final List<Medal> medals; // livello Base
  final bool fighting, npc, absent;
  const TablePawn(this.name, this.color,
      {this.pos, this.medals = const [], this.fighting = false, this.npc = false, this.absent = false});

  String get initial => name.isEmpty ? '?' : name.characters.first.toUpperCase();

  bool at(String zone, int sector) => pos != null && pos!['zone'] == zone && _i(pos!['sector']) == sector;

  String get place => pos == null ? 'non ancora sulla mappa' : '${zoneSpec('${pos!['zone']}').name}, ${TableLayout.title('${pos!['zone']}', _i(pos!['sector']))}';
}

/// Le pedine da mostrare: i giocatori nell'ordine della partita (chi è entrato dopo in fondo), poi i rivali.
/// [absent]: chi è segnato come assente (pedina grigia).
List<TablePawn> tablePawns(Map<String, dynamic>? st, Map<String, Map<String, dynamic>> users,
    {List<Map<String, dynamic>> rivals = const [], Set<String> absent = const {}}) {
  final order = [for (final p in (st?['order'] as List? ?? const [])) '$p'];
  final names = [
    for (final p in order) if (users.containsKey(p)) p,
    ...([for (final p in users.keys) if (!order.contains(p)) p]..sort()),
  ];
  final fighting = (st?['fighting'] as Map?) ?? const {};
  final base = isBase(st);
  Color c(int i) => kPawnColors[i % kPawnColors.length];
  return [
    for (final (i, n) in names.indexed)
      TablePawn(n, absent.contains(n) ? const Color(0xFF9AA0A8) : c(i),
          pos: users[n]?['pos'] as Map?,
          medals: base ? baseMedals(users[n]) : const [],
          fighting: fighting[n] != null,
          absent: absent.contains(n)),
    for (final (i, r) in rivals.indexed) TablePawn('${r['name']}', c(names.length + i), pos: r['pos'] as Map?, npc: true),
  ];
}

/// Le pedine sempre aggiornate (lista vuota se le posizioni sono nascoste).
class PawnsBuilder extends StatelessWidget {
  final String party;
  final Map<String, dynamic>? state;
  final Widget Function(BuildContext context, List<TablePawn> pawns) builder;
  const PawnsBuilder({super.key, required this.party, required this.state, required this.builder});

  @override
  Widget build(BuildContext context) {
    if (!openPositions(state)) return builder(context, const []);
    Map<String, Map<String, dynamic>> docs(AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> s) =>
        {for (final d in s.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.id: d.data()};
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: PartyService.watchPlayers(party),
      builder: (context, pSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: VictoryService.watchPartyUsers(party),
        builder: (context, uSnap) {
          final players = docs(pSnap);
          final users = {for (final e in docs(uSnap).entries) if (players.containsKey(e.key)) e.key: e.value};
          final absent = {for (final e in players.entries) if (e.value['absent'] == true) e.key};
          if (!isSolo(state)) return builder(context, tablePawns(state, users, absent: absent));
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: RivalService.watch(party),
            builder: (context, rSnap) =>
                builder(context, tablePawns(state, users, rivals: docs(rSnap).values.toList(), absent: absent)),
          );
        },
      ),
    );
  }
}

/// Le pedine per la mappa a esagoni ([me] non si ripete: ha già il suo segno, ma con gli altri si vede lo stesso).
List<MapPawn> mapPawns(HexMap map, List<TablePawn> pawns) => [
      for (final p in pawns)
        if (p.pos != null)
          if (map.cellOf('${p.pos!['zone']}', _i(p.pos!['sector'])) case final HexCell c)
            MapPawn(at: c.at, color: p.color, initial: p.initial, medals: p.medals.length),
    ];

/// Le lotte in corso sulla mappa (posizioni visibili): il segno ⚔ sul settore di chi lotta.
List<HeardFight> openFights(HexMap map, List<TablePawn> pawns) => [
      for (final h in {
        for (final p in pawns)
          if (p.fighting && p.pos != null)
            if (map.cellOf('${p.pos!['zone']}', _i(p.pos!['sector'])) case final HexCell c) c.at,
      })
        HeardFight(at: h, from: h, side: 0, tier: 1),
    ];

/// Pallino colorato con l'iniziale (come sulla mappa). Provvisorio finché non ci sono le immagini delle pedine.
class PawnDot extends StatelessWidget {
  final TablePawn pawn;
  final double size;
  const PawnDot(this.pawn, {super.key, this.size = 26});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: pawn.color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)),
        child: Text(pawn.initial,
            style: TextStyle(color: Colors.white, fontSize: size * 0.5, height: 1, fontWeight: FontWeight.w800)),
      );
}

/// Livello Base, in cima alla scheda Tavolo: le medaglie di tutti ("Marco 2 · Sara 1"). Toccando: chi le ha date.
class MedalsBar extends StatelessWidget {
  final List<TablePawn> pawns;
  final String me;
  const MedalsBar({super.key, required this.pawns, required this.me});

  @override
  Widget build(BuildContext context) {
    final rows = [for (final p in pawns) if (!p.npc) p]..sort((a, b) => b.medals.length.compareTo(a.medals.length));
    if (rows.isEmpty) return const SizedBox.shrink();
    return GestureDetector(
      onTap: () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Medaglie'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Vince chi arriva per primo a $kBaseMedals. Una per ogni capopalestra, giocatore${pawns.any((p) => p.npc) ? ' o rivale' : ''} battuto.',
                  style: TextStyle(color: Pal.sub, fontSize: 12)),
              for (final p in rows) ...[
                const SizedBox(height: 10),
                Text('${p.name == me ? 'Tu' : p.name} · ${p.medals.length}', style: const TextStyle(fontWeight: FontWeight.w800)),
                for (final m in p.medals) Text('🏅 ${TitleService.medalFrom(m)}', style: const TextStyle(fontSize: 13)),
              ],
            ]),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Ok'))],
        ),
      ),
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(color: Pal.strip, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          const Text('🏅', style: TextStyle(fontSize: 16)),
          const SizedBox(width: 8),
          Expanded(
            child: Text([for (final p in rows) '${p.name == me ? 'Tu' : p.name} ${p.medals.length}'].join(' · '),
                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
          ),
          Text('su $kBaseMedals', style: TextStyle(color: Colors.white.withOpacity(0.65), fontSize: 12)),
        ]),
      ),
    );
  }
}

/// Dove sono tutti: regione e settore di ognuno (posizioni visibili).
class WhereCard extends StatelessWidget {
  final List<TablePawn> pawns;
  final String me;
  const WhereCard({super.key, required this.pawns, required this.me});

  @override
  Widget build(BuildContext context) {
    final others = [for (final p in pawns) if (p.name != me) p];
    if (others.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: DropCard(
        colors: Pal.neutral,
        label: 'Dove sono',
        labelOnTop: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final p in others)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                PawnDot(p),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${p.name}${p.npc ? ' · rivale' : ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text('${p.place}${p.absent ? ' · assente' : ''}', style: TextStyle(color: Pal.sub, fontSize: 12)),
                  ]),
                ),
                if (p.fighting)
                  const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.sports_mma, size: 15, color: Color(0xFFFF7A1A)),
                    SizedBox(width: 4),
                    Text('in lotta', style: TextStyle(color: Color(0xFFFF7A1A), fontSize: 12, fontWeight: FontWeight.w800)),
                  ]),
              ]),
            ),
        ]),
      ),
    );
  }
}
