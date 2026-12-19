import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../abilities.dart';
import '../services/clue_service.dart';
import '../services/party_service.dart';
import '../services/shared_stream.dart';
import '../services/table_service.dart';
import '../table/sectors.dart';
import '../table/phases.dart';
import '../table/zones.dart';
import '../theme.dart';
import '../widgets/drop.dart';

int _i(dynamic v) => v is num ? v.toInt() : 0;

/// I settori della tua zona, dentro la scheda "La tua posizione": per ognuno tipo, stato
/// (eventi, settori bloccati, leggendario, avvistamenti, dove hai già cercato, le tue tracce,
/// i tuoi indizi, trappole e allarmi) e, se puoi andarci, il costo. Toccando un settore lo scegli
/// e lo confermi con un solo bottone.
class HereSectors extends StatefulWidget {
  final String party;
  final String me;
  final Map<String, dynamic> state;
  final List<Map<String, dynamic>> events; // tutti (con 'id')
  final Map pos;
  final Mobility mob; // protezioni, passive ed effetti delle abilità
  final bool myTurn; // puoi spostarti tra i settori adesso
  final String? blockReason; // se no, perché
  final int actionsLeft;
  final bool pending; // selvatico o "ti hanno notato" da risolvere
  final bool busy;
  final Future<void> Function(ZoneSpec zone, int sector, {required bool ticket, required bool visibleTrace}) onMove;

  /// Mappa a esagoni: solo il settore toccato sulla mappa (già scelto, se ci si può andare).
  final int? only;

  const HereSectors({
    super.key,
    required this.party,
    required this.me,
    required this.state,
    required this.events,
    required this.pos,
    required this.mob,
    required this.myTurn,
    this.blockReason,
    required this.actionsLeft,
    required this.pending,
    required this.busy,
    required this.onMove,
    this.only,
  });

  @override
  State<HereSectors> createState() => _HereSectorsState();
}

class _HereSectorsState extends State<HereSectors> {
  int? _sector;
  bool _visible = false;

  String get _zone => '${widget.pos['zone']}';
  int get _here => _i(widget.pos['sector']);
  List<Map<String, dynamic>> get _active => [for (final e in widget.events) if (e['status'] == 'active') e];

  Stream<QuerySnapshot<Map<String, dynamic>>> _mine(String col, {bool active = false}) => shared(
        'here:$col:${widget.party}:${widget.me}',
        () {
          Query<Map<String, dynamic>> q = PartyService.party(widget.party)
              .collection(col)
              .where(col == 'traces' ? 'uid' : 'ownerUid', isEqualTo: widget.me);
          if (active) q = q.where('active', isEqualTo: true);
          return q.snapshots();
        },
      );

  @override
  Widget build(BuildContext context) {
    // stato dei settori raccolto da più fonti: ognuna aggiunge righe di testo a un settore
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _mine('traces'),
      builder: (context, tr) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _mine('traps', active: true),
        builder: (context, tp) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _mine('alarms', active: true),
          builder: (context, al) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: ClueService.watchClues(widget.party),
            builder: (context, cl) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: TableService.watchSightings(widget.party, widget.me),
              builder: (context, si) => _body(
                traces: [for (final d in tr.data?.docs ?? const []) d.data()],
                traps: [for (final d in tp.data?.docs ?? const []) d.data()],
                alarms: [for (final d in al.data?.docs ?? const []) d.data()],
                clues: [
                  for (final d in cl.data?.docs ?? const [])
                    if (d.data()['ownerUid'] == widget.me) d.data(),
                ],
                sightings: [
                  for (final d in si.data?.docs ?? const [])
                    if (d.data()['type'] == 'spotted') d.data(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body({
    required List<Map<String, dynamic>> traces,
    required List<Map<String, dynamic>> traps,
    required List<Map<String, dynamic>> alarms,
    required List<Map<String, dynamic>> clues,
    required List<Map<String, dynamic>> sightings,
  }) {
    final z = zoneSpec(_zone);
    final round = _i(widget.state['round']);
    final blocked = TableService.blockedSectors(_active, _zone, mob: widget.mob);
    bool at(Map m, int s) => m['zone'] == _zone && _i(m['sector']) == s;
    bool atPlace(Map c, int s) {
      final p = c['place'];
      return p is Map && p['zone'] == _zone && _i(p['sector']) == s;
    }

    String blockerName(int s) => [
          for (final e in _active)
            if (e['zone'] == _zone && (e['blocked'] as List? ?? []).map(_i).contains(s)) '${e['name']}',
          for (final e in widget.mob.effects)
            if ((e['kind'] == Ab.barricata || e['kind'] == Ab.sismo) && e['zone'] == _zone && _i(e['sector']) == s)
              '${abilityDef('${e['kind']}')!.name} di ${e['owner']}',
        ].join(', ');

    List<String> notes(int s) {
      final out = <String>[];
      if (blocked.contains(s)) out.add('⛔ Bloccato: ${blockerName(s)}');
      if (TableLayout.gymSector(_zone) == s) out.add('🏅 Qui c’è il capopalestra (${z.type})');
      for (final e in _active) {
        if (e['zone'] == _zone && e['legendary'] == true && e['defeatedBy'] == null && _i(e['sector']) == s) {
          out.add('⚡ Qui c’è ${e['legendaryName'] ?? 'il leggendario'}');
        }
      }
      for (final x in sightings) {
        if (at(x, s) && _i(x['round']) >= round - 1) out.add('👀 Hai visto ${x['uid']} (${roundRef(x['round'])})');
      }
      final searched = traces.where((t) => t['kind'] == 'search' && at(t, s)).map((t) => _i(t['round'])).toList()..sort();
      if (searched.isNotEmpty) out.add('🔍 Hai già cercato qui (${roundRef(searched.last)})');
      final mineClues = [for (final c in clues) if (atPlace(c, s)) '${c['symbol']}${c['number']}'];
      if (mineClues.isNotEmpty) out.add('🧩 Hai nascosto qui: ${mineClues.join(', ')}');
      if (traps.any((t) => at(t, s))) out.add('🪤 La tua Trappola è qui');
      if (alarms.any((a) => at(a, s))) out.add('🚨 La tua Campanella è qui');
      // le tue abilità sulla mappa (quelle degli altri restano segrete, salvo i costi e i blocchi)
      for (final e in widget.mob.effects) {
        if (e['owner'] != widget.me || e['zone'] != _zone || (e['sector'] != null && _i(e['sector']) != s)) continue;
        out.add('✨ La tua ${abilityDef('${e['kind']}')?.name ?? e['kind']} è qui · ${untilLabel(_i(e['untilRound']), round)}');
      }
      return out;
    }

    int cost(int s) => TableService.moveCost(_active, _zone, _zone, mob: widget.mob, sector: s);
    String? reason(int s) {
      if (s == _here) return null;
      if (blocked.contains(s)) return 'bloccato';
      if (!widget.myTurn) return null;
      if (widget.pending) return null;
      if (cost(s) > widget.actionsLeft) return 'azioni insufficienti';
      return null;
    }

    bool canGo(int s) => s != _here && widget.myTurn && !widget.pending && !blocked.contains(s) && cost(s) <= widget.actionsLeft;

    final pick = widget.only ?? _sector;
    final sel = pick != null && canGo(pick) ? pick : null;
    final colors = typeColors(z.type);
    // le tue tracce ancora visibili in questa zona (ingressi, ricerche, lotte, emporio, locali)
    final myZoneTraces = [for (final t in traces) if (t['zone'] == _zone && t['old'] != true && traceVisible(t, round)) t];
    List<Map<String, dynamic>> mineAt(int s) => [for (final t in myZoneTraces) if (_i(t['sector']) == s) t];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(widget.only != null ? '${z.name} · la tua regione' : 'Dove puoi andare in ${z.name}', style: const TextStyle(fontWeight: FontWeight.w800)),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: myZoneTraces.isEmpty
            ? Text('Non hai lasciato tracce visibili in questa zona.', style: TextStyle(color: Pal.sub, fontSize: 12))
            : Row(children: [
                Text('Le tue tracce in ${z.name}: ', style: const TextStyle(fontSize: 12)),
                TraceMeter(_strongest(myZoneTraces)),
                Flexible(
                  child: Text(
                      ' · ${myZoneTraces.length} ${myZoneTraces.length == 1 ? 'traccia' : 'tracce'} in '
                      '${{for (final t in myZoneTraces) _i(t['sector'])}.length} '
                      '${{for (final t in myZoneTraces) _i(t['sector'])}.length == 1 ? 'settore' : 'settori'}',
                      style: TextStyle(fontSize: 12, color: Pal.sub),
                      overflow: TextOverflow.ellipsis),
                ),
              ]),
      ),
      if (!widget.myTurn && widget.blockReason != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(widget.blockReason!, style: TextStyle(color: Pal.sub, fontSize: 12)),
        ),
      const SizedBox(height: 6),
      for (var s = 1; s <= z.sectors; s++)
        if (widget.only == null || widget.only == s) _row(s, notes(s), canGo(s), sel == s, cost(s), reason(s), colors, mineAt(s), round),
      if (sel != null) ...[
        Material(
          type: MaterialType.transparency,
          child: CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Lascia una traccia ben visibile', style: TextStyle(fontSize: 13)),
            value: _visible,
            onChanged: (v) => setState(() => _visible = v ?? false),
          ),
        ),
        // anteprima della traccia che lascerai entrando
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            const Text('Entrando lascerai una traccia ', style: TextStyle(fontSize: 12)),
            TraceMeter(traceStrength(TableLayout.typeOf(_zone, sel), visible: _visible), label: true),
            Expanded(
              child: Text(' (nessuna con Piuma del silenzio o Svanire)',
                  style: TextStyle(fontSize: 11, color: Pal.sub), overflow: TextOverflow.ellipsis),
            ),
          ]),
        ),
        DropButton(
          label: 'Vai: ${TableLayout.typeOf(_zone, sel)?.label ?? ''} $sel · ${cost(sel)} ${cost(sel) == 1 ? 'azione' : 'azioni'}',
          icon: Icons.directions_walk,
          colors: colors,
          height: 46,
          busy: widget.busy,
          onTap: () async {
            await widget.onMove(z, sel, ticket: false, visibleTrace: _visible);
            if (mounted) setState(() => _sector = null);
          },
        ),
      ],
    ]);
  }

  static int _strongest(List<Map<String, dynamic>> ts) => strongestTrace(ts);
  Widget _traceLine(List<Map<String, dynamic>> mine, int round) =>
      Padding(padding: const EdgeInsets.only(top: 3), child: myTraceLine(mine, round));

  Widget _row(int s, List<String> notes, bool can, bool selected, int cost, String? reason, List<Color> colors,
      List<Map<String, dynamic>> mine, int round) {
    final type = TableLayout.typeOf(_zone, s);
    final here = s == _here;
    final grey = !here && !can;
    return GestureDetector(
      onTap: can ? () => setState(() => _sector = selected ? null : s) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: here ? colors.first.withOpacity(0.15) : (grey ? Pal.soft : Pal.card),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? Pal.ink : (here ? colors.first : (grey ? Pal.line : colors.first.withOpacity(0.6))),
            width: selected || here ? 2.5 : 1.2,
          ),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // numero (serve al tavolo per indizi, trappole, leggendario) e icona del tipo
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: grey ? Pal.line : colors.first),
            child: Text('$s', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: grey ? Pal.sub : Colors.white)),
          ),
          const SizedBox(width: 6),
          Icon(type?.icon ?? Icons.place, size: 22, color: grey ? Pal.sub : colors.first),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  // il settore del capopalestra ha il nome del suo punto (es. "Bordo del cratere")
                  child: Text(TableLayout.gymPlace(_zone, s) ?? type?.label ?? '$s',
                      style: TextStyle(fontWeight: FontWeight.w800, color: grey ? Pal.sub : Pal.ink)),
                ),
                if (here)
                  _chip('Sei qui', Pal.accent)
                else if (can)
                  _chip('$cost az.', Pal.ok)
                else if (reason != null)
                  _chip(reason, Pal.sub),
              ]),
              if (here && type != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(type.rules, style: TextStyle(fontSize: 12, color: Pal.sub, height: 1.25)),
                ),
              if (mine.isNotEmpty) _traceLine(mine, round),
              for (final n in notes)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(n, style: const TextStyle(fontSize: 12, height: 1.25)),
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _chip(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8)),
        child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
      );
}

/// Indicatore della forza di una traccia: tre orme, piene fino alla forza (debole 1, chiara 2, evidente 3).
class TraceMeter extends StatelessWidget {
  final int strength;
  final bool label; // anche la parola (debole, chiara, evidente)
  const TraceMeter(this.strength, {super.key, this.label = false});

  static const _colors = [Color(0xFF8BC34A), Color(0xFFFFA000), Color(0xFFE53935)];

  @override
  Widget build(BuildContext context) {
    final s = strength.clamp(1, kTraceMaxStrength);
    final c = _colors[s - 1];
    return Tooltip(
      message: 'Traccia ${traceStrengthLabel(s)}',
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= kTraceMaxStrength; i++)
          Icon(Icons.pets, size: 13, color: i <= s ? c : Pal.line),
        if (label) ...[
          const SizedBox(width: 3),
          Text(traceStrengthLabel(s), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c)),
        ],
      ]),
    );
  }
}

int strongestTrace(List<Map<String, dynamic>> ts) =>
    ts.fold(0, (m, t) => _i(t['strength']) > m ? _i(t['strength']) : m).clamp(1, kTraceMaxStrength);

const _kindIcons = {'move': '👣', 'search': '🔍', 'fight': '⚔️', 'shop': '🛒', 'locals': '💬'};

/// Le tue tracce in un posto: forza (la più forte), cosa le ha lasciate e per quanto si vedono ancora.
Widget myTraceLine(List<Map<String, dynamic>> mine, int round, {String lead = 'La tua traccia '}) {
  final left = mine.map((t) => traceRounds(t) - (round - _i(t['round']))).reduce((a, b) => a > b ? a : b);
  final kinds = {for (final t in mine) _kindIcons[t['kind']] ?? '👣'}.join(' ');
  return Row(children: [
    Text(lead, style: const TextStyle(fontSize: 12)),
    TraceMeter(strongestTrace(mine), label: true),
    Flexible(
      child: Text(' · $kinds · ancora ${left <= 0 ? 'per questa fase' : '$left ${left == 1 ? 'fase' : 'fasi'}'}',
          style: TextStyle(fontSize: 12, color: Pal.sub), overflow: TextOverflow.ellipsis),
    ),
  ]);
}

/// Riquadro "Le tue tracce" della scheda "La tua posizione": la traccia che hai lasciato nel settore in cui sei
/// e quelle ancora visibili nel resto della zona. Gli altri le trovano con Cerca tracce, la Lente di ricerca e i locali.
class MyTracesHere extends StatelessWidget {
  final String party, me;
  final Map pos;
  final int round;
  const MyTracesHere({super.key, required this.party, required this.me, required this.pos, required this.round});

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: shared('here:traces:$party:$me',
            () => PartyService.party(party).collection('traces').where('uid', isEqualTo: me).snapshots()),
        builder: (context, snap) {
          final zone = '${pos['zone']}', sector = _i(pos['sector']);
          final inZone = [
            for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
              if (d.data()['zone'] == zone && d.data()['old'] != true && traceVisible(d.data(), round)) d.data(),
          ];
          final here = [for (final t in inZone) if (_i(t['sector']) == sector) t];
          final elsewhere = [for (final t in inZone) if (_i(t['sector']) != sector) t];
          final sectors = {for (final t in elsewhere) _i(t['sector'])}.length;
          return Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(color: Pal.tint(const Color(0xFFF6F3EC)), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Le tue tracce', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              const SizedBox(height: 3),
              if (here.isEmpty)
                Text('Qui non hai lasciato tracce visibili.', style: TextStyle(fontSize: 12, color: Pal.sub))
              else
                myTraceLine(here, round, lead: 'Qui: '),
              const SizedBox(height: 2),
              if (elsewhere.isEmpty)
                Text('Nel resto di ${zoneSpec(zone).name}: nessuna.', style: TextStyle(fontSize: 12, color: Pal.sub))
              else
                Row(children: [
                  Text('Nel resto di ${zoneSpec(zone).name}: ', style: const TextStyle(fontSize: 12)),
                  TraceMeter(strongestTrace(elsewhere)),
                  Flexible(
                    child: Text(' in $sectors ${sectors == 1 ? 'settore' : 'settori'}',
                        style: TextStyle(fontSize: 12, color: Pal.sub), overflow: TextOverflow.ellipsis),
                  ),
                ]),
            ]),
          );
        },
      );
}

/// Quanto lascia un'azione: "Traccia: 🐾○○ debole" oppure "Nessuna traccia".
class TraceImpact extends StatelessWidget {
  final int? strength; // null = nessuna traccia
  final String? note;
  const TraceImpact(this.strength, {super.key, this.note});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3, left: 4),
        child: Row(children: [
          Text(strength == null ? 'Nessuna traccia' : 'Lascia una traccia ',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          if (strength != null) TraceMeter(strength!, label: true),
          if (note != null)
            Flexible(
              child: Text(' · $note', style: TextStyle(fontSize: 11, color: Pal.sub), overflow: TextOverflow.ellipsis),
            ),
        ]),
      );
}
