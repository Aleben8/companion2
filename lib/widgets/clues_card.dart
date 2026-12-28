import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../items.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../mode.dart';
import '../services/clue_service.dart';
import '../services/item_service.dart';
import '../services/location_service.dart';
import '../services/party_service.dart';
import '../services/table_service.dart';
import '../screens/hex_map_view.dart' show zoneColor;
import '../table/paper_rules.dart' show kPaperSectorNames;
import '../table/sectors.dart';
import '../table/zones.dart';
import '../theme.dart';
import 'common.dart';
import 'drop.dart';

const _cluesColors = [Color(0xFF8E6BD8), Color(0xFFD08AE0)];

/// Indizi sulla mappa: piazzamento a inizio partita, ricerca, indizi trovati e dichiarati.
/// Funziona uguale dal vivo (posizione GPS) e al tavolo (zona e settore).
class CluesCard extends StatefulWidget {
  final String party;
  final String uid;
  const CluesCard({super.key, required this.party, required this.uid});
  @override
  State<CluesCard> createState() => _CluesCardState();
}

class _CluesCardState extends State<CluesCard> {
  bool _master = false;
  bool _busy = false;
  bool _editing = false;
  String? _target;
  final _ctrls = List.generate(kCluesPerPlayer, (_) => TextEditingController());
  final List<Map<String, dynamic>?> _places = List.filled(kCluesPerPlayer, null);
  String? _round; // piazzamento in corso (Party/players.cluePlacement): se cambia, il modulo si svuota

  @override
  void initState() {
    super.initState();
    PartyService.isMaster(widget.party, widget.uid).then((m) {
      if (mounted) setState(() => _master = m);
    });
    if (kTableMode) {
      TableService.loadLayout(widget.party).then((_) {
        if (mounted) setState(() {}); // regioni e settori della partita
      });
    }
  }

  Future<void> _run(Future<void> Function() f, {String? ok}) async {
    setState(() => _busy = true);
    try {
      await f();
      if (ok != null && mounted) snack(context, ok);
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<bool> _confirm(String title, String text, String ok) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
        ],
      ),
    );
    return r == true;
  }

  String _placeLabel(Map? p) {
    if (p == null) return 'Dove?';
    if (p['zone'] != null) return '${zoneSpec('${p['zone']}').name} · ${_sectorName('${p['zone']}', (p['sector'] as num).toInt())}';
    return '${(p['lat'] as num).toStringAsFixed(5)}, ${(p['lng'] as num).toStringAsFixed(5)}';
  }

  Future<Map<String, dynamic>?> _pickPlace() async {
    if (!kTableMode) {
      final Position? p = await context.read<LocationService>().current();
      if (p == null) {
        if (mounted) snack(context, 'Posizione non disponibile: controlla il permesso', error: true);
        return null;
      }
      return {'lat': p.latitude, 'lng': p.longitude};
    }
    return null; // al tavolo il posto si sceglie sotto ogni indizio (_tablePlace)
  }

  /// Nome del settore: quello della scheda da stampare se la regione ha la disposizione di partenza,
  /// altrimenti il titolo della app (es. "Cittadino 2").
  static String _sectorName(String zone, int n) {
    final list = TableLayout.sectors[zone] ?? kDefaultSectors[zone] ?? const [];
    final def = kDefaultSectors[zone];
    final names = kPaperSectorNames[zone];
    final same = def != null && list.length == def.length && [for (var i = 0; i < def.length; i++) list[i] == def[i]].every((x) => x);
    return same && names != null && n <= names.length ? names[n - 1] : TableLayout.title(zone, n);
  }

  /// Al tavolo, come nella versione offline: prima la regione (i bottoni nel suo colore), poi il settore con nome e tipo.
  /// Niente Gilda e niente settori già usati dagli altri due indizi (`clueSectorBlock`).
  Widget _tablePlace(int i) {
    final zone = _places[i]?['zone'] as String?;
    final sector = (_places[i]?['sector'] as num?)?.toInt();
    final others = [for (var j = 0; j < kCluesPerPlayer; j++) if (j != i) _places[j]];
    Widget pill({required String text, String? sub, required Color color, required bool on, VoidCallback? onTap, bool region = false}) => Material(
          color: on ? color : Pal.card,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12), side: BorderSide(color: onTap == null ? Pal.line : color, width: 1.5)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _busy ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Opacity(
                opacity: onTap == null ? 0.4 : 1,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(text,
                      style: region // le regioni in Berkshire Swash, come nella versione offline
                          ? TextStyle(fontFamily: 'BerkshireSwash', fontSize: 17, color: on ? Colors.white : color)
                          : TextStyle(fontWeight: FontWeight.w700, color: on ? Colors.white : Pal.ink)),
                  if (sub != null)
                    Text(sub, style: TextStyle(fontSize: 11.5, color: on ? Colors.white70 : Pal.sub)),
                ]),
              ),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Regione', style: TextStyle(color: Pal.sub, fontSize: 12, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final z in TableLayout.zonesInPlay)
          pill(
            text: z.name,
            region: true,
            color: zoneColor(z.id),
            on: z.id == zone,
            onTap: () => setState(() => _places[i] = z.id == zone ? _places[i] : {'zone': z.id, 'sector': null}),
          ),
      ]),
      if (zone != null) ...[
        const SizedBox(height: 10),
        Text('Settore', style: TextStyle(color: Pal.sub, fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var n = 1; n <= zoneSpec(zone).sectors; n++)
            pill(
              text: _sectorName(zone, n),
              sub: TableLayout.typeOf(zone, n)?.label,
              color: zoneColor(zone),
              on: n == sector,
              onTap: clueSectorBlock(zone, n, others) == null ? () => setState(() => _places[i] = {'zone': zone, 'sector': n}) : null,
            ),
        ]),
        const SizedBox(height: 4),
        Text('I 3 indizi vanno in settori diversi. Alla Gilda no: si parte tutti da lì.',
            style: TextStyle(color: Pal.sub, fontSize: 11.5)),
      ],
    ]);
  }

  Future<void> _save() => _run(() async {
        await ClueService.placeClues(
          party: widget.party,
          uid: widget.uid,
          targetUid: _target ?? '',
          texts: [for (final c in _ctrls) c.text],
          places: [for (final p in _places) p ?? {}],
        );
        if (mounted) setState(() => _editing = false);
      }, ok: 'Indizi piazzati!');

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<String?>(
      stream: ClueService.watchPhase(widget.party),
      builder: (context, phSnap) {
        final phase = phSnap.data;
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: ClueService.watchClues(widget.party),
          builder: (context, cSnap) {
            final clues = <Map<String, dynamic>>[
              for (final d in cSnap.data?.docs ?? <QueryDocumentSnapshot<Map<String, dynamic>>>[]) {...d.data(), 'id': d.id},
            ];
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: PartyService.watchPlayers(widget.party),
              builder: (context, pSnap) {
                final players = pSnap.data?.docs ?? <QueryDocumentSnapshot<Map<String, dynamic>>>[];
                Map<String, dynamic>? mine;
                var ready = 0;
                for (final d in players) {
                  if (d.data()['cluesReady'] == true) ready++;
                  if (d.id == widget.uid) mine = d.data();
                }
                return DropCard(
                  colors: _cluesColors,
                  label: 'Indizi sulla mappa',
                  labelOnTop: true,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (phase == 'placing') ..._placing(clues, players, mine, ready)
                    else if (phase == 'playing') ..._playing(clues, mine, players)
                    else ..._notOpen(),
                  ]),
                );
              },
            );
          },
        );
      },
    );
  }

  List<Widget> _notOpen() => [
        Text('Il piazzamento degli indizi non è ancora aperto.', style: TextStyle(color: Pal.sub)),
        if (_master) ...[
          const SizedBox(height: 12),
          DropButton(
            label: 'Apri il piazzamento degli indizi',
            icon: Icons.flag,
            colors: _cluesColors,
            busy: _busy,
            onTap: () => _run(() => ClueService.openPlacement(widget.party), ok: 'Piazzamento aperto: ogni giocatore ha il suo simbolo'),
          ),
        ],
      ];

  /// "Modifica": il modulo riparte dagli indizi già piazzati.
  void _edit(List<Map<String, dynamic>> mineClues) => setState(() {
        _editing = true;
        _target = mineClues.isEmpty ? _target : mineClues.first['targetUid'] as String?;
        for (var i = 0; i < kCluesPerPlayer; i++) {
          final c = i < mineClues.length ? mineClues[i] : null;
          _ctrls[i].text = '${c?['text'] ?? ''}';
          _places[i] = c?['place'] is Map ? Map<String, dynamic>.from(c!['place'] as Map) : null;
        }
      });

  /// Nuovo piazzamento (partita riavviata o riaperto dal Master): via i dati del giro prima.
  void _resetFormIfNew(String key) {
    if (_round == key) return;
    final first = _round == null;
    _round = key;
    if (first) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _editing = false;
        _target = null;
        for (final c in _ctrls) {
          c.clear();
        }
        _places.fillRange(0, kCluesPerPlayer, null);
      });
    });
  }

  List<Widget> _placing(List<Map<String, dynamic>> clues, List<QueryDocumentSnapshot<Map<String, dynamic>>> players, Map<String, dynamic>? mine, int ready) {
    final symbol = (mine?['symbol'] ?? '?').toString();
    final isReady = mine?['cluesReady'] == true;
    final mineClues = clues.where((c) => c['ownerUid'] == widget.uid).toList()
      ..sort((a, b) => ((a['number'] as num?) ?? 0).compareTo((b['number'] as num?) ?? 0));
    if (!isReady && mineClues.isEmpty) _resetFormIfNew('${mine?['cluePlacement']}');
    final others = players.where((d) => d.id != widget.uid).toList();
    final santaFor = {for (final d in players) d.id: d.data()['santaFor'] as String?};
    String? why(String id) => ClueService.chooseBlock(santaFor, widget.uid, id);
    final target = _target != null && why(_target!) == null ? _target : null;
    return [
      Row(children: [
        Text('Il tuo simbolo: ', style: TextStyle(color: Pal.sub)),
        Text(symbol, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const Spacer(),
        InfoChip('$ready/${players.length} pronti', color: ready == players.length ? Pal.ok : Pal.warn),
      ]),
      const SizedBox(height: 10),
      if (isReady && !_editing) ...[
        const Text('Hai piazzato i tuoi indizi:', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        for (final c in mineClues)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _myClue(symbol, c),
          ),
        const SizedBox(height: 6),
        DropButton(
          label: 'Modifica i miei indizi',
          icon: Icons.edit,
          colors: Pal.neutral,
          height: 44,
          onTap: () => _edit(mineClues),
        ),
      ] else ...[
        // Babbo Natale segreto: scegli tu per chi sono (ognuno riceve da una sola persona), e resta segreto
        Text(
          'Scegli a chi sono destinati i tuoi indizi: sarai il suo Babbo Natale segreto. Nascondili sulla mappa (il testo è facoltativo); '
          'ogni indizio deve aiutare a trovare il successivo ($symbol' '1 → $symbol' '2 → $symbol' '3 → $symbol' '1). '
          'Non li vede nessun altro.',
          style: TextStyle(color: Pal.sub, fontSize: 12, height: 1.35),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: Pal.bg, borderRadius: BorderRadius.circular(14)),
          child: DropdownButton<String>(
            isExpanded: true,
            underline: const SizedBox(),
            value: target,
            hint: Text('Destinatario degli indizi', style: TextStyle(color: Pal.sub)),
            items: [
              for (final d in others)
                DropdownMenuItem(
                  value: d.id,
                  enabled: why(d.id) == null,
                  child: Text(why(d.id) == null ? d.id : '${d.id} · ${why(d.id)}',
                      style: TextStyle(color: why(d.id) == null ? null : Pal.sub)),
                ),
            ],
            onChanged: (v) => setState(() => _target = v),
          ),
        ),
        for (var i = 0; i < kCluesPerPlayer; i++) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _ctrls[i],
            maxLength: 90,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Indizio $symbol${i + 1} (testo facoltativo)',
              filled: true,
              fillColor: Pal.bg,
              counterText: '',
              border: const OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(14))),
            ),
          ),
          const SizedBox(height: 6),
          if (kTableMode) _tablePlace(i) else Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final p = await _pickPlace();
                      if (p != null && mounted) setState(() => _places[i] = p);
                    },
              icon: Icon(_places[i] == null ? Icons.add_location_alt_outlined : Icons.place, size: 18),
              label: Text(_places[i] == null ? 'Piazza qui (GPS)' : _placeLabel(_places[i])),
            ),
          ),
        ],
        const SizedBox(height: 12),
        DropButton(
          label: 'Conferma i miei indizi',
          icon: Icons.check,
          colors: _cluesColors,
          busy: _busy,
          onTap: (target == null || _places.any((p) => p == null || (kTableMode && p['sector'] == null))) ? null : _save, // il testo è facoltativo
        ),
      ],
      if (_master) ...[
        const SizedBox(height: 14),
        Divider(color: Pal.line),
        DropButton(
          label: 'Chiudi il piazzamento e inizia',
          icon: Icons.play_arrow,
          colors: Pal.gold,
          height: 44,
          busy: _busy,
          onTap: () => startCluesGame(context, widget.party,
              ready: ready, total: players.length, busy: (b) => mounted ? setState(() => _busy = b) : null),
        ),
      ],
    ];
  }

  /// Un tuo indizio: testo, per chi è e dove l'hai nascosto (lo vedi solo tu).
  Widget _myClue(String symbol, Map<String, dynamic> c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$symbol${c['number']}${'${c['text'] ?? ''}'.trim().isEmpty ? '' : ' · ${c['text']}'}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        if (c['nextHint'] != null) Text('${c['nextHint']}', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
        Text('📍 ${_placeLabel(c['place'] as Map?)}${c['moved'] == true ? ' (spostato da ${c['movedBy']})' : ''}  ·  per ${c['targetUid']}',
            style: TextStyle(fontSize: 12, color: Pal.sub)),
      ]);

  List<Widget> _playing(
      List<Map<String, dynamic>> clues, Map<String, dynamic>? mine, List<QueryDocumentSnapshot<Map<String, dynamic>>> players) {
    final symbol = (mine?['symbol'] ?? '?').toString();
    final placedByMe = clues.where((c) => c['ownerUid'] == widget.uid).toList()
      ..sort((a, b) => ((a['number'] as num?) ?? 0).compareTo((b['number'] as num?) ?? 0));
    // i tuoi indizi da trovare: hanno il simbolo del tuo Babbo Natale (chi sia lo scopri a fine partita)
    final forMe = clues.where((c) => c['targetUid'] == widget.uid).toList()
      ..sort((a, b) => ((a['number'] as num?) ?? 0).compareTo((b['number'] as num?) ?? 0));
    final santaSymbol = forMe.isEmpty ? null : '${forMe.first['symbol']}';
    final inHand = forMe.where((c) => ClueService.holderOf(c) == widget.uid).toList();
    final heldByOthers = forMe.where((c) => c['status'] == 'found' && ClueService.holderOf(c) != widget.uid).toList();
    final oldFound = clues.where((c) => c['foundBy'] == widget.uid && c['declared'] != true).toList(); // vecchie partite
    final declared = clues.where((c) => c['declared'] == true && c['targetUid'] != ClueService.holderOf(c)).toList();
    return [
      Text(
        kTableMode
            ? 'Per cercare gli indizi vai nella tab Tavolo, nella sezione Mappa.'
            : 'Per cercare gli indizi vai nella tab Mappa.',
        style: TextStyle(color: Pal.sub, fontSize: 12),
      ),
      const SizedBox(height: 12),
      // progressi pubblici: chi è vicino a vincere (si vede il numero, mai il simbolo)
      const Text('Chi è vicino a vincere', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final p in players)
          InfoChip('${p.id == widget.uid ? 'tu' : p.id} · ${ClueService.progress(clues, p.id)}/$kCluesPerPlayer',
              color: ClueService.progress(clues, p.id) >= kCluesPerPlayer ? Pal.ok : _cluesColors.first),
      ]),
      const SizedBox(height: 16),
      Text(santaSymbol == null ? 'I tuoi indizi da trovare' : 'I tuoi indizi da trovare: $santaSymbol',
          style: const TextStyle(fontWeight: FontWeight.w800)),
      Text('Li ha nascosti il tuo Babbo Natale segreto: chi sia lo scopri a fine partita.',
          style: TextStyle(color: Pal.sub, fontSize: 12)),
      const SizedBox(height: 6),
      for (final c in inHand)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Pal.bg, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${c['symbol']}${c['number']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            if ('${c['text'] ?? ''}'.trim().isNotEmpty) Text('${c['text']}', style: const TextStyle(fontStyle: FontStyle.italic)),
            if (c['nextHint'] != null) Text('${c['nextHint']}', style: TextStyle(color: Pal.sub, fontSize: 12)),
          ]),
        ),
      for (final c in heldByOthers)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${c['symbol']}${c['number']}: ce l’ha ${ClueService.holderOf(c)}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('Recuperalo con uno scambio o battendolo in una lotta.', style: TextStyle(color: Pal.sub, fontSize: 12)),
            const SizedBox(height: 4),
            DropButton(
              label: 'Proponi uno scambio',
              icon: Icons.swap_horiz,
              colors: Pal.gold,
              height: 40,
              busy: _busy,
              onTap: () => _offerClueTrade(c),
            ),
          ]),
        ),
      if (inHand.isEmpty && heldByOthers.isEmpty)
        Text('Non ne hai ancora trovato nessuno.', style: TextStyle(color: Pal.sub, fontSize: 12)),
      for (final c in oldFound)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DropButton(
            label: 'Dichiara ${c['symbol']}${c['number']}',
            icon: Icons.campaign,
            height: 40,
            colors: Pal.gold,
            onTap: _busy ? null : () => _run(() => ClueService.declare(widget.party, c['id'] as String, widget.uid)),
          ),
        ),
      if (declared.isNotEmpty) ...[
        const SizedBox(height: 12),
        const Text('Indizi presi da altri', style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final c in declared) InfoChip('${ClueService.holderOf(c)} · ${c['symbol']}${c['number']}', color: _cluesColors.first),
        ]),
      ],
      const SizedBox(height: 14),
      Divider(color: Pal.line),
      Text('Gli indizi che hai nascosto ($symbol)', style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      if (placedByMe.isEmpty)
        Text('Non hai nascosto indizi in questa partita.', style: TextStyle(color: Pal.sub, fontSize: 12)),
      for (final c in placedByMe)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _myClue(symbol, c)),
            InfoChip(
                c['status'] != 'found'
                    ? (c['moved'] == true ? 'Spostato' : 'Nascosto')
                    : (ClueService.holderOf(c) == c['targetUid'] ? 'Trovato' : 'Preso da ${ClueService.holderOf(c)}'),
                color: c['status'] == 'found' ? Pal.warn : Pal.sub),
          ]),
        ),
      if (_master) ...[
        const SizedBox(height: 14),
        Divider(color: Pal.line),
        DropButton(
          label: 'Fine partita',
          icon: Icons.emoji_events,
          colors: Pal.gold,
          height: 44,
          busy: _busy,
          onTap: () async {
            if (!await _confirm('Fine partita', 'Nessuno ha ancora completato una via? La classifica conta la percentuale '
                'nella via più avanzata di ciascuno, poi le medaglie, poi le monete; ognuno scopre il suo Babbo Natale '
                'segreto.', 'Chiudi la partita')) {
              return;
            }
            await _run(() => ClueService.endGame(widget.party), ok: 'Partita finita!');
          },
        ),
      ],
    ];
  }

  /// Chiedi indietro un tuo indizio a chi lo tiene, offrendo uno strumento (o niente).
  Future<void> _offerClueTrade(Map<String, dynamic> c) async {
    final me = await ItemService.userRef(widget.uid).get();
    final inv = ItemService.readInventory(me.data());
    final items = [
      for (final id in ItemId.values)
        if ((inv[id.name] ?? 0) > 0 && itemDef(id).tradable) id,
    ];
    if (!mounted) return;
    ItemId? give;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Scambio per ${c['symbol']}${c['number']}'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Cosa offri a ${ClueService.holderOf(c)} in cambio?'),
            const SizedBox(height: 8),
            DropdownButton<ItemId?>(
              isExpanded: true,
              value: give,
              items: [
                const DropdownMenuItem<ItemId?>(value: null, child: Text('Niente (glielo chiedi e basta)')),
                for (final id in items) DropdownMenuItem<ItemId?>(value: id, child: Text(itemDef(id).name)),
              ],
              onChanged: (v) => setS(() => give = v),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Proponi')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _run(
        () => ItemService.offerClueTrade(
            party: widget.party, from: widget.uid, holder: '${ClueService.holderOf(c)}', clueId: c['id'] as String, give: give),
        ok: 'Proposta inviata a ${ClueService.holderOf(c)}');
  }
}


/// In cima alla tab Tavolo finché il piazzamento degli indizi è aperto: al Master "Avvia la partita" (chiude il
/// piazzamento, come "Chiudi il piazzamento e inizia" nella tab Party), agli altri "In attesa che il Master avvii la
/// partita (pronti: 3/5)".
class PlacementBanner extends StatefulWidget {
  final String party, uid;
  final bool master;
  const PlacementBanner({super.key, required this.party, required this.uid, required this.master});
  @override
  State<PlacementBanner> createState() => _PlacementBannerState();
}

class _PlacementBannerState extends State<PlacementBanner> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) => StreamBuilder<String?>(
        stream: ClueService.watchPhase(widget.party),
        builder: (context, ph) {
          if (ph.data != 'placing') return const SizedBox.shrink();
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: PartyService.watchPlayers(widget.party),
            builder: (context, snap) {
              final players = snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
              final ready = players.where((d) => d.data()['cluesReady'] == true).length;
              final all = players.isNotEmpty && ready == players.length;
              return Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Pal.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: all ? Pal.ok : Pal.line, width: 2),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(
                    widget.master
                        ? (all
                            ? 'Tutti hanno nascosto i loro indizi (pronti: $ready/${players.length})'
                            : 'Piazzamento degli indizi in corso (pronti: $ready/${players.length})')
                        : 'In attesa che il Master avvii la partita (pronti: $ready/${players.length})',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (widget.master) ...[
                    const SizedBox(height: 8),
                    DropButton(
                      label: 'Avvia la partita',
                      icon: Icons.play_arrow,
                      colors: Pal.gold,
                      height: 44,
                      busy: _busy,
                      onTap: () => startCluesGame(context, widget.party, ready: ready, total: players.length,
                          busy: (b) => mounted ? setState(() => _busy = b) : null),
                    ),
                  ],
                ]),
              );
            },
          );
        },
      );
}

/// "Avvia la partita" / "Chiudi il piazzamento e inizia": chiude il piazzamento degli indizi (da qui si cercano).
/// Se non tutti sono pronti chiede conferma.
Future<void> startCluesGame(BuildContext context, String party,
    {required int ready, required int total, void Function(bool)? busy}) async {
  if (ready < total) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Non tutti sono pronti'),
        content: Text('Solo $ready su $total hanno piazzato gli indizi. Avviare comunque?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Avvia')),
        ],
      ),
    );
    if (ok != true) return;
  }
  busy?.call(true);
  try {
    await ClueService.closePlacement(party);
    if (context.mounted) snack(context, 'Piazzamento chiuso: ora si cerca!');
  } catch (e) {
    if (context.mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
  }
  busy?.call(false);
}
