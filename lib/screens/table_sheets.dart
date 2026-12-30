import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../abilities.dart';
import '../services/ability_service.dart';
import '../services/item_service.dart';
import '../services/noise_service.dart';
import '../services/session.dart';
import '../services/table_service.dart';
import '../table/council.dart';
import '../table/hexmap.dart';
import '../table/phases.dart';
import '../table/sectors.dart';
import '../table/zones.dart';
import '../theme.dart';
import '../widgets/open_positions.dart';
import '../widgets/search_button.dart';
import '../widgets/common.dart';
import '../widgets/drop.dart';
import 'here_sectors.dart';
import 'hex_map_view.dart';
import 'inventory_screen.dart';
import 'shop_sheet.dart';
import 'table_map.dart';

int _i(dynamic v) => v is num ? v.toInt() : 0;
int _phaseLeft(Map<String, dynamic> st, String me) => actionsLeft(st, me);

/// Campi di `Users/{uid}` che servono al Tavolo e ai suoi pannelli.
const List<String> kTableUserFields = [
  'pos', 'busyUntil', 'searchReadyAt', 'wildEncounter', 'spotted', 'inventory', 'localsInfo',
  'ticketReturn', 'lastKind', 'waitUntilAction', 'zoneMoves', 'freeAction', 'priority',
  // capopalestra (una fase nella zona, medaglie), Campione, il tuo leggendario, Titolo di Magnate
  'zoneSince', 'gameBadges', 'badges', 'myLegendary', 'coins',
];

/// Perché [me] non può fare un'azione di tipo [kind] adesso (null = può): con le fasi del giorno
/// le regole di [actBlock], con i turni "non è il tuo turno".
String? tableBlock(Map<String, dynamic>? st, Map<String, dynamic>? user, String me, String kind) {
  if (kTableTurns) {
    final mine = st?['order'] is List && List<String>.from(st!['order'] as List)[_i(st['idx'])] == me;
    return mine ? null : 'Non è il tuo turno';
  }
  return actBlock(state: st, user: user, uid: me, kind: kind);
}

/// I pannelli del Tavolo: Movimento, Borsa (strumenti), Cerca (solo strumenti), Indaga (solo Completo: tracce e locali).
enum TableSheet { movement, tools, explore, locals }

Future<void> showTableSheet(BuildContext context, TableSheet which, {required String party, required String me}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: which == TableSheet.explore ? 0.45 : 0.9, // Cerca ha un bottone solo
        child: switch (which) {
          TableSheet.movement => _MovementSheet(party: party, me: me),
          TableSheet.tools => _ToolsSheet(party: party, me: me),
          TableSheet.explore => _ExploreSheet(party: party, me: me),
          TableSheet.locals => _ExploreSheet(party: party, me: me, locals: true),
        },
      ),
    );

/// Stato della partita, eventi e giocatore sempre aggiornati (stream condivisi: nessun listener in più).
class _TableLive extends StatelessWidget {
  final String party, me;
  final Widget Function(BuildContext context, Map<String, dynamic> st, List<Map<String, dynamic>> events,
      Map<String, dynamic> user, Mobility mob) builder;
  const _TableLive({required this.party, required this.me, required this.builder});

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: TableService.watchState(party),
        builder: (context, stSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: TableService.watchEvents(party),
          builder: (context, evSnap) => StreamBuilder<Map<String, dynamic>>(
            stream: ItemService.watchUserFields(me, kTableUserFields),
            builder: (context, uSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: AbilityService.watchEffects(party),
              builder: (context, fxSnap) => StreamBuilder<Map<String, dynamic>?>(
                stream: AbilityService.watchPokemon(me, context.read<Session>().pokemonId!),
                builder: (context, pkSnap) {
                  final st = stSnap.data;
                  if (st == null || uSnap.data == null) {
                    return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
                  }
                  final events = <Map<String, dynamic>>[
                    for (final d in evSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                      {...d.data(), 'id': d.id},
                  ];
                  final round = _i(st['round']);
                  final mob = Mobility(
                    uid: me,
                    passives: passivesOf(pkSnap.data),
                    effects: [
                      for (final d in fxSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                        if (AbilityService.effectLive(d.data(), round)) {...d.data(), 'id': d.id},
                    ],
                    roadFree: councilRoadFree(st, me),
                  );
                  return builder(context, st, events, uSnap.data!, mob);
                },
              ),
            ),
          ),
        ),
      );
}

Widget _title(String t, String sub) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Pal.ink)),
        Text(sub, style: TextStyle(color: Pal.sub, fontSize: 12)),
      ]),
    );

String _err(Object e) => '$e'.replaceFirst('Exception: ', '');

// ----------------------------------------------------------------------- Movimento

class _MovementSheet extends StatefulWidget {
  final String party, me;
  const _MovementSheet({required this.party, required this.me});
  @override
  State<_MovementSheet> createState() => _MovementSheetState();
}

class _MovementSheetState extends State<_MovementSheet> {
  bool _busy = false;
  Hex? _sel; // mappa a esagoni: il settore toccato

  void _pick(Hex h) => setState(() => _sel = _sel == h ? null : h);

  /// Sposta la pedina; se va a buon fine chiude il pannello.
  Future<void> _move(ZoneSpec z, int sector, {required bool ticket, required bool visibleTrace}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final msg = await TableService.moveTo(
        party: widget.party,
        uid: widget.me,
        zone: z.id,
        sector: sector,
        useTicket: ticket,
        visibleTrace: visibleTrace,
      );
      if (!mounted) return;
      Navigator.pop(context);
      snack(context, msg ?? 'Sei in ${z.name}, ${TableLayout.title(z.id, sector)}', error: msg != null);
      return;
    } catch (e) {
      if (mounted) snack(context, _err(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => _TableLive(
        party: widget.party,
        me: widget.me,
        builder: (context, st, events, user, mob) {
          final pos = user['pos'] as Map?;
          final pending = user['wildEncounter'] != null || user['spotted'] != null;
          final moveBlock = tableBlock(st, user, widget.me, ActKind.move);
          final zoneBlock = tableBlock(st, user, widget.me, ActKind.zone);
          // azioni che ti restano (a fasi: le tue di questa fase; prima qui valeva 99 e la mappa colorava regioni
          // che non potevi raggiungere)
          final actionsLeft = kTableTurns ? _i(st['actionsLeft']) : _phaseLeft(st, widget.me);
          final hex = TableService.hexMapOf(st);
          if (hex != null) {
            return _hexBody(hex, st, events, user, mob, pos, pending, moveBlock, zoneBlock, actionsLeft);
          }
          return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            _title('Movimento', 'Spostati in un altro settore della tua zona o in un’altra zona.'),
            if (pos != null)
              HereSectors(
                party: widget.party,
                me: widget.me,
                state: st,
                events: events,
                pos: pos,
                mob: mob,
                myTurn: moveBlock == null,
                blockReason: moveBlock,
                actionsLeft: actionsLeft,
                pending: pending,
                busy: _busy,
                onMove: _move,
              ),
            const SizedBox(height: 16),
            const Text('Altre zone', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            TableMap(
              state: st,
              events: events,
              pos: pos,
              mob: mob,
              myTurn: zoneBlock == null,
              blockReason: zoneBlock,
              actionsLeft: actionsLeft,
              wildPending: pending,
              ticketCount: ItemService.readInventory(user)['biglietto'] ?? 0,
              freeReturn: TableService.freeReturnZone(user['ticketReturn'] as Map?, pos),
              busy: _busy,
              onMove: _move,
            ),
          ]);
        },
      );
}

extension on _MovementSheetState {
  /// Movimento con la mappa a esagoni: la mappa, e sotto il pannello del settore toccato.
  Widget _hexBody(HexMap hex, Map<String, dynamic> st, List<Map<String, dynamic>> events, Map<String, dynamic> user,
      Mobility mob, Map? pos, bool pending, String? moveBlock, String? zoneBlock, int actionsLeft) {
    final active = [for (final e in events) if (e['status'] == 'active') e];
    final from = pos?['zone'] as String?;
    final tickets = ItemService.readInventory(user)['biglietto'] ?? 0;
    final freeReturn = TableService.freeReturnZone(user['ticketReturn'] as Map?, pos);
    final zones = {for (final c in hex.cells) c.zone};
    bool reachable(HexCell c) {
      final block = c.zone == from ? moveBlock : zoneBlock;
      return block == null &&
          !pending &&
          TableService.canReachSector(
              state: st, events: active, pos: pos, to: c.zone, sector: c.sector, actionsLeft: actionsLeft,
              tickets: tickets, mob: mob, freeReturn: freeReturn);
    }

    final cell = _sel == null ? null : hex.cellAt(_sel!);
    // a sinistra della mappa: il settore toccato (altrimenti quello dove sei), con l'immagine e cosa trovi
    final shown = cell ?? (from == null ? null : hex.cellOf(from, _i(pos?['sector'])));
    final blockedSet = {
      for (final z in zones)
        for (final b in TableService.blockedSectors(active, z, mob: mob)) '$z#$b',
    };
    final legendarySet = {
      for (final e in active)
        if (e['legendary'] == true && e['defeatedBy'] == null && e['sector'] != null) '${e['zone']}#${_i(e['sector'])}',
    };
    final gates = from == null
        ? const <String>[]
        : [
            for (final z in zones)
              if (z != from && hex.gatewaysTo(from, z).isNotEmpty) zoneSpec(z).name,
          ];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
      _title('Movimento', 'Tocca un settore sulla mappa.'),
      Text(
        'Colorati i settori dove puoi andare adesso. Nella tua regione vai dove vuoi; in un’altra regione '
        'entri a piedi solo da un settore che la tocca ($kRegionMoveCost azioni). Dal tuo settore di '
        'passaggio, con Biglietto, treno o traghetto, vai nel passaggio di qualsiasi altra regione.'
        '${gates.isEmpty ? '' : ' Dalla tua regione confini con: ${gates.join(', ')}.'}',
        style: TextStyle(color: Pal.sub, fontSize: 12),
      ),
      const SizedBox(height: 8),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (shown != null) ...[
          Expanded(
            flex: 2,
            child: _SectorScene(cell: shown, here: shown.zone == from && shown.sector == _i(pos?['sector'])),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          flex: 3,
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: NoiseService.watchMine(widget.party, widget.me),
        builder: (context, noiseSnap) => PawnsBuilder(party: widget.party, state: st, builder: (context, pawns) => HexMapView(
        maxHeight: _SectorScene.height,
        pawns: mapPawns(hex, pawns),
        heard: [
          ...openFights(hex, pawns),
          for (final d in noiseSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            if (d.data()['active'] == true)
              HeardFight(
                at: NoiseService.hexOf(d.data()),
                from: Hex(_i(d.data()['fromQ']), _i(d.data()['fromR'])),
                side: _i(d.data()['side']),
                tier: _i(d.data()['tier']),
              ),
        ],
        map: hex,
        selected: _sel,
        hereZone: from,
        hereSector: _i(pos?['sector']),
        reachable: reachable,
        blocked: blockedSet,
        legendary: legendarySet,
        onTap: (h) {
          _pick(h);
          final c = hex.cellAt(h);
          if (c == null || _sel != h) return;
          // settore sbiadito: il popup spiega perché non ci puoi andare
          final why = TableService.whyNotReach(
              state: st, events: active, pos: pos, to: c.zone, sector: c.sector, actionsLeft: actionsLeft,
              tickets: tickets, mob: mob, freeReturn: freeReturn,
              block: c.zone == from ? moveBlock : zoneBlock, pending: pending);
          if (why == null || why == 'Sei già qui.') return;
          showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text('Non puoi andare qui'),
              content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(hexLabel(c), style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Text(why),
              ]),
              actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Ho capito'))],
            ),
          );
        },
      ))),
        ),
      ]),
      if (shown != null) ...[
        const SizedBox(height: 10),
        PawnsBuilder(
          party: widget.party,
          state: st,
          builder: (context, pawns) => _SectorFinds(
            cell: shown,
            blocked: blockedSet.contains('${shown.zone}#${shown.sector}'),
            legendary: legendarySet.contains('${shown.zone}#${shown.sector}'),
            who: [for (final p in pawns) if (p.at(shown.zone, shown.sector)) p],
            me: widget.me,
          ),
        ),
      ],
      const SizedBox(height: 8),
      HexLegend(zones: [for (final z in kZones) if (zones.contains(z.id)) z.id], eventZones: {for (final e in active) '${e['zone']}'}),
      const SizedBox(height: 12),
      if (cell == null)
        Text('Tocca un settore per vedere cosa c’è e andarci.', style: TextStyle(color: Pal.sub, fontSize: 12))
      else if (pos != null && cell.zone == from)
        HereSectors(
          key: ValueKey('here:${cell.sector}'),
          party: widget.party,
          me: widget.me,
          state: st,
          events: events,
          pos: pos,
          mob: mob,
          myTurn: moveBlock == null,
          blockReason: moveBlock,
          actionsLeft: actionsLeft,
          pending: pending,
          busy: _busy,
          onMove: _move,
          only: cell.sector,
        )
      else
        TableMap(
          key: ValueKey('map:${cell.zone}:${cell.sector}'),
          state: st,
          events: events,
          pos: pos,
          mob: mob,
          myTurn: zoneBlock == null,
          blockReason: zoneBlock,
          actionsLeft: actionsLeft,
          wildPending: pending,
          ticketCount: tickets,
          freeReturn: freeReturn,
          busy: _busy,
          onMove: _move,
          only: cell.zone,
          onlySector: cell.sector,
        ),
    ]);
  }
}

/// Accanto alla mappa del Movimento: l'immagine del settore (o il colore della regione), con regione e nome.
class _SectorScene extends StatelessWidget {
  final HexCell cell;
  final bool here;
  const _SectorScene({required this.cell, required this.here});

  static const double height = 360;

  @override
  Widget build(BuildContext context) {
    final scene = sectorScene(cell.zone, cell.sector);
    final type = TableLayout.typeOf(cell.zone, cell.sector);
    final color = zoneColor(cell.zone);
    const shadow = [Shadow(color: Colors.black87, blurRadius: 8)];
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: height,
        child: Stack(fit: StackFit.expand, children: [
          if (scene != null)
            Image.asset(scene, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink())
          else
            DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [lighten(color, 0.35), color])),
              child: Center(child: Icon(type?.icon ?? Icons.place, size: 64, color: Colors.white.withOpacity(0.8))),
            ),
          // scurisce il fondo per leggere i nomi
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.45, 1],
                colors: [Colors.transparent, Color(0xB0000000)],
              ),
            ),
          ),
          if (here)
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 3, 10, 3),
                decoration: BoxDecoration(color: Pal.accent, borderRadius: BorderRadius.circular(12)),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.person, size: 14, color: Colors.white),
                  SizedBox(width: 4),
                  Text('Sei qui', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                ]),
              ),
            ),
          Positioned(
            left: 10,
            right: 10,
            bottom: 12,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(zoneSpec(cell.zone).name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontFamily: 'BerkshireSwash', fontSize: 24, shadows: shadow)),
              const SizedBox(height: 2),
              Text(TableLayout.title(cell.zone, cell.sector),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700, shadows: shadow)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// "Cosa trovi" nel settore mostrato accanto alla mappa: Gilda, palestra, emporio, regole del tipo, eventi.
class _SectorFinds extends StatelessWidget {
  final HexCell cell;
  final bool blocked, legendary;
  final List<TablePawn> who; // chi c'è (posizioni visibili)
  final String me;
  const _SectorFinds(
      {required this.cell, required this.blocked, required this.legendary, this.who = const [], this.me = ''});

  @override
  Widget build(BuildContext context) {
    final z = cell.zone, n = cell.sector;
    final type = TableLayout.typeOf(z, n);
    final guild = TableLayout.isGuild(z, n);
    final gym = TableLayout.gymPlace(z, n);
    final rows = <(IconData, Color, String)>[
      if (who.isNotEmpty)
        (Icons.groups, Pal.accent, 'Qui: ${[for (final p in who) '${p.name == me ? 'tu' : p.name}${p.fighting ? ' (in lotta)' : ''}'].join(', ')}.'),
      if (guild) (Icons.shield, Pal.accent, 'La Gilda: qui partono tutti. Mercato centrale con tutti gli strumenti.'),
      if (gym != null) (Icons.emoji_events, Pal.warn, 'Palestra ($gym): qui sfidi il capopalestra della regione.'),
      if (!guild && type == SectorType.cittadino) (Icons.storefront, Pal.ok, 'Emporio: compri e vendi strumenti.'),
      if (type != null) (type.icon, Pal.sub, '${type.label}: ${type.rules}'),
      if (legendary) (Icons.auto_awesome, Pal.gold.first, 'Qui c’è il Pokémon leggendario.'),
      if (blocked) (Icons.block, Pal.bad, 'Settore bloccato da un evento: per ora non ci si entra.'),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: Pal.card, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Cosa trovi · ${TableLayout.title(z, n)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(height: 6),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(r.$1, size: 18, color: r.$2),
              const SizedBox(width: 8),
              Expanded(child: Text(r.$3, style: const TextStyle(fontSize: 13))),
            ]),
          ),
      ]),
    );
  }
}

// ----------------------------------------------------------------------- Strumenti

class _ToolsSheet extends StatelessWidget {
  final String party, me;
  const _ToolsSheet({required this.party, required this.me});

  @override
  Widget build(BuildContext context) => _TableLive(
        party: party,
        me: me,
        builder: (context, st, events, user, mob) {
          final closed = tableShopClosedReason(user['pos'] as Map?);
          final near = closed == null ? null : nearestTableShop(user['pos'] as Map?);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            _title('Borsa', 'I tuoi strumenti.'),
            // l'emporio del settore ha il suo pulsante sotto le azioni: qui solo dov'è il più vicino
            if (closed != null)
              Row(children: [
                Icon(Icons.storefront, size: 16, color: Pal.sub),
                const SizedBox(width: 6),
                Expanded(
                    child: Text('Emporio chiuso qui · $closed${near == null ? '' : '. Il più vicino: ${near.label}'}',
                        style: TextStyle(color: Pal.sub, fontSize: 12))),
              ]),
            const InventoryTab(),
          ]);
        },
      );
}

// -------------------------------------------------------------------- Esplorazione

/// Bottone di un'azione con il motivo per cui non si può fare (se non si può) e cosa fa.
Widget _actionButton(String label, IconData icon, List<Color> colors, String? block, VoidCallback onTap, String help,
        {required bool busy, Widget? trace}) =>
    Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropButton(
          label: block == null ? label : '$label · ${block.toLowerCase()}',
          icon: icon,
          colors: colors,
          height: 48,
          busy: busy,
          onTap: block == null ? onTap : null,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, left: 4),
          child: Text(help, style: TextStyle(color: Pal.sub, fontSize: 12)),
        ),
        if (trace != null) trace,
      ]),
    );

/// Il motivo per cui [me] non può fare un'azione [kind] adesso (null = può).
String? _exploreBlock(Map<String, dynamic> st, Map<String, dynamic> user, String me, String kind) =>
    user['wildEncounter'] != null || user['spotted'] != null
        ? 'Prima risolvi quello che ti è successo'
        : tableBlock(st, user, me, kind);

const String _waitCheck = 'in attesa della risposta';

/// Una prova alla volta: finché chi approva non risponde le altre aspettano.
bool _checkPending(QuerySnapshot<Map<String, dynamic>>? q, String me) =>
    (q?.docs ?? const []).any((d) => d.data()['uid'] == me);

/// Le azioni di settore [ids], solo quelle che si possono fare nel settore in cui sei. Ognuna sta dove serve: Contrattare
/// nell'emporio, Riposare e Scalare nel loro bottone sotto le schede, quelle sulle tracce in Indaga.
class SectorActions extends StatefulWidget {
  final String party, me;
  final List<String> ids;
  const SectorActions({super.key, required this.party, required this.me, required this.ids});
  @override
  State<SectorActions> createState() => _SectorActionsState();
}

class _SectorActionsState extends State<SectorActions> {
  bool _busy = false;

  Future<void> _do(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final msg = await TableService.sectorAction(widget.party, widget.me, id);
      if (mounted) snack(context, msg);
    } catch (e) {
      if (mounted) snack(context, _err(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => _TableLive(
        party: widget.party,
        me: widget.me,
        builder: (context, st, events, user, mob) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: TableService.watchLocalsRequests(widget.party),
          builder: (context, snap) {
            final waiting = _checkPending(snap.data, widget.me);
            final pos = user['pos'] as Map?;
            final type = pos == null ? null : TableLayout.typeOf('${pos['zone']}', _i(pos['sector']));
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final id in widget.ids)
                if (SectorAction.allowed(id, type))
                  _actionButton(
                    SectorAction.needsCheck(id)
                        ? '${SectorAction.label(id)} · ${SectorAction.fixedCd(id) == null ? 'CD dalle tracce' : 'CD ${SectorAction.fixedCd(id)}'}'
                        : SectorAction.label(id),
                    SectorAction.icon(id),
                    const [Color(0xFF3F9F72), Color(0xFF8CD0A8)],
                    SectorAction.needsCheck(id) && waiting ? _waitCheck : _exploreBlock(st, user, widget.me, id),
                    () => _do(id),
                    '1 azione. ${SectorAction.help(id)}',
                    busy: _busy,
                    trace: const TraceImpact(null),
                  ),
            ]);
          },
        ),
      );
}

/// Il pannello di un'azione del posto (Riposare al rifugio, Scalare negli impervi).
Future<void> showSectorAction(BuildContext context, String id, {required String party, required String me}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.4,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          _title(SectorAction.label(id), 'Si può fare solo in un settore come questo.'),
          SectorActions(party: party, me: me, ids: [id]),
        ]),
      ),
    );

/// Cerca (strumenti e basta) oppure, con [locals], Indaga: tracce e locali (solo nel Completo).
class _ExploreSheet extends StatefulWidget {
  final String party, me;
  final bool locals;
  const _ExploreSheet({required this.party, required this.me, this.locals = false});
  @override
  State<_ExploreSheet> createState() => _ExploreSheetState();
}

class _ExploreSheetState extends State<_ExploreSheet> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) snack(context, _err(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _tracks() => _run(() async {
        final lines = await TableService.searchTracks(widget.party, widget.me);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(lines.isEmpty ? 'Nessuna traccia qui' : 'Tracce nel tuo settore'),
            content: lines.isEmpty
                ? const Text('Non si vedono tracce recenti di altri giocatori.')
                : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(l)),
                  ]),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Ok'))],
          ),
        );
      });

  Future<void> _locals() => _run(() async {
        final msg = await TableService.requestLocals(widget.party, widget.me);
        if (mounted) snack(context, msg);
      });

  @override
  Widget build(BuildContext context) => _TableLive(
        party: widget.party,
        me: widget.me,
        builder: (context, st, events, user, mob) {
          String? block(String kind) => _exploreBlock(st, user, widget.me, kind);
          const hidden = 'niente con Piuma del silenzio o Svanire';
          if (!widget.locals) {
            final pos = user['pos'] as Map?;
            return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              _title('Cerca', 'Fruga nel settore in cui ti trovi.'),
              SearchButton(party: widget.party, uid: widget.me, disabledReason: block(ActKind.search)),
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text('1 azione: a volte trovi uno strumento, più spesso nei settori impervi.',
                    style: TextStyle(color: Pal.sub, fontSize: 12)),
              ),
              TraceImpact(traceStrength(pos == null ? null : TableLayout.typeOf('${pos['zone']}', _i(pos['sector']))),
                  note: hidden),
            ]);
          }
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: TableService.watchLocalsRequests(widget.party),
            builder: (context, snap) => ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              _title('Indaga', 'Scopri chi è passato e cosa succede nel settore in cui ti trovi.'),
              _actionButton('Cerca tracce', Icons.pets, const [Color(0xFF6B7A8F), Color(0xFFADB9C9)], block(ActKind.tracks),
                  _tracks, '1 azione: chi è passato da questo settore di recente, da dove è arrivato e dove è andato.',
                  busy: _busy, trace: const TraceImpact(null, note: 'guardare non si nota')),
              _actionButton(
                'Parla con i locali',
                Icons.record_voice_over,
                Pal.gold,
                _checkPending(snap.data, widget.me) ? _waitCheck : block(ActKind.locals),
                _locals,
                '1 azione: tiri il dado al tavolo e un altro giocatore ti dice se hai superato la CD; se sì i locali ti raccontano '
                'chi è passato e gli eventi in arrivo.',
                busy: _busy,
                trace: const TraceImpact(kTraceBaseStrength, note: hidden),
              ),
              SectorActions(party: widget.party, me: widget.me, ids: const [SectorAction.follow, SectorAction.erase]),
            ]),
          );
        },
      );
}
