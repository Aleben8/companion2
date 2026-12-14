import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../progress.dart';
import '../geo.dart';
import '../abilities.dart';
import '../mode.dart';
import '../items.dart';
import '../services/ability_service.dart';
import '../services/battle_service.dart';
import '../services/clue_service.dart';
import '../services/item_service.dart';
import '../services/location_service.dart';
import '../services/party_service.dart';
import '../services/session.dart';
import '../services/table_service.dart';
import '../table/zones.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/drop.dart';
import 'moves_screen.dart';
import 'shop_sheet.dart';

/// Borsa: elenco degli strumenti con quantità e pulsante "Usa" (tab della home).
class InventoryTab extends StatefulWidget {
  const InventoryTab({super.key});
  @override
  State<InventoryTab> createState() => _InventoryTabState();
}

class _InventoryTabState extends State<InventoryTab> {
  bool _busy = false;

  String get _uid => context.read<Session>().userName!;

  Future<bool> _confirm(String title, String text) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Usa')),
        ],
      ),
    );
    return ok == true;
  }

  Future<Position> _position() async {
    final p = await context.read<LocationService>().current();
    if (p == null) {
      throw Exception('Posizione non disponibile: controlla il permesso di localizzazione');
    }
    return p;
  }

  Future<String> _party() async {
    final p = await PartyService.actualParty(_uid);
    if (p == null) throw Exception('Entra prima in un party');
    return p;
  }

  Future<Position?> _maybePos() async => kTableMode ? null : await _position();

  Future<void> _info(String title, List<String> lines, {String empty = 'Niente da segnalare.'}) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: lines.isEmpty
              ? Text(empty)
              : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• $l')),
                ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Ok'))],
        ),
      );

  /// Lascia uno strumento nel settore: chi cerca qui (o lo nota entrando) lo può trovare; tu lo puoi riprendere.
  Future<void> _drop(ItemDef item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Lasciare ${item.name}?'),
        content: const Text('Resta in questo settore (non costa azioni). Chi ci cerca, scava o lo nota entrando lo può '
            'trovare; tu lo puoi riprendere finché nessuno l’ha preso. Sparisce a "Nuova partita".'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lascialo')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ClueService.dropItem(await _party(), _uid, item.id);
      if (mounted) snack(context, '${item.name} lasciato qui');
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''));
    }
  }

  /// Gli strumenti che hai lasciato nei settori, con "Riprendi" (solo se sei lì).
  Widget _myDropped() => FutureBuilder<String?>(
        future: PartyService.actualParty(_uid),
        builder: (context, party) => party.data == null
            ? const SizedBox.shrink()
            : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: ClueService.dropped(party.data!).where('owner', isEqualTo: _uid).snapshots(),
                builder: (context, snap) {
                  final docs = snap.data?.docs ?? const [];
                  if (docs.isEmpty) return const SizedBox.shrink();
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const SectionTitle('Lasciati nei settori'),
                    for (final d in docs)
                      if (itemIdOf('${d.data()['item']}') case final ItemId id)
                        ListTile(
                          dense: true,
                          leading: ItemImage(itemDef(id), size: 32),
                          title: Text(itemDef(id).name),
                          subtitle: Text(TableLayout.title('${d.data()['zone']}', (d.data()['sector'] as num).toInt())),
                          trailing: TextButton(
                            onPressed: () async {
                              try {
                                final txt = await ClueService.retakeDropped(party.data!, _uid, d.id);
                                if (context.mounted) snack(context, 'Hai ripreso: $txt');
                              } catch (e) {
                                if (context.mounted) snack(context, '$e'.replaceFirst('Exception: ', ''));
                              }
                            },
                            child: const Text('Riprendi'),
                          ),
                        ),
                  ]);
                },
              ),
      );

  Future<void> _use(ItemDef item) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      switch (item.id) {
        case ItemId.repellente:
          if (!await _confirm('Cristallo di fumo',
              'Sarai nascosto per ${kTableMode ? '$kRepellentRounds giri' : '$kRepellentMinutes minuti'}, ma non potrai combattere.')) {
            break;
          }
          await ItemService.useRepellent(_uid);
          if (mounted) snack(context, 'Cristallo di fumo attivato!');
        case ItemId.revitalizzante:
          if (!await _confirm('Fiore della rinascita', 'Il tuo Pokémon recupera subito tutti i PS.')) break;
          await ItemService.useRevive(_uid);
          if (mounted) snack(context, 'Pokémon rivitalizzato!');
        case ItemId.calmanella:
          if (!await _confirm('Cristallo del richiamo', 'Gli altri giocatori sapranno dove sei in questo momento.')) {
            break;
          }
          final partyB = await _party();
          await ItemService.useBell(_uid, partyB, await _maybePos());
          if (mounted) snack(context, '🔔 Hai rivelato la tua posizione');
        case ItemId.trappola:
          if (!await _confirm('Trappola', 'Verrà piazzata qui, nella tua posizione attuale.')) break;
          final partyT = await _party();
          await ItemService.placeTrap(_uid, partyT, await _maybePos());
          if (mounted) snack(context, 'Trappola piazzata!');
        case ItemId.allarme:
          if (!await _confirm(
              'Campanella', 'Verrà piazzata qui. Non blocca nessuno: ti avvisa in segreto quando qualcuno passa.')) {
            break;
          }
          final partyA = await _party();
          await ItemService.placeAlarm(_uid, partyA, await _maybePos());
          if (mounted) snack(context, 'Campanella piazzata!');
        case ItemId.radar:
          final partyR = await _party();
          final contacts = await ItemService.useRadar(_uid, partyR, await _maybePos());
          if (mounted) _showRadar(contacts);
        case ItemId.lente:
          final partyL = await _party();
          final rep = await ItemService.useLens(_uid, partyL, await _maybePos());
          if (!mounted) break;
          await _info(
              'Lente di ricerca',
              [
                if (kTableMode) 'Per 2 giri hai +$kLensPerception Percezione: noti di più entrando nei settori.',
                if (rep.searched.isNotEmpty) '— Già battuto —',
                ...rep.searched,
                if (rep.moves.isNotEmpty) '— Tracce di passaggio —',
                ...rep.moves,
              ],
              empty: 'Nessuna traccia recente da queste parti.');
        case ItemId.sensore:
          final partyS = await _party();
          final n = await ItemService.useSensor(_uid, partyS, await _maybePos());
          if (!mounted) break;
          await _info('Cristallo cercatore', [
            n == 0
                ? 'Nessun indizio nascosto qui.'
                : (n == 1 ? 'C’è 1 indizio nascosto qui.' : 'Ci sono $n indizi nascosti qui.'),
          ]);
        case ItemId.meteo:
          final partyM = await _party();
          final rows = await ItemService.useWeather(_uid, partyM);
          if (mounted) {
            await _info('Cristallo del cielo', rows,
                empty: 'Nessun evento previsto nei prossimi $kWeatherLookahead giri.');
          }
        case ItemId.passoFelpato:
          if (!await _confirm('Piuma del silenzio',
              'Ignori Trappole e Campanelle, non lasci tracce e sei invisibile al Cristallo risonatore finché dura.')) {
            break;
          }
          await ItemService.useStealth(_uid);
          if (mounted) snack(context, 'Piuma del silenzio attiva');
        case ItemId.clessidra:
          if (!await _confirm('Cristallo del tempo',
              kTableMode ? 'Ottieni subito altre azioni per questo turno.' : 'Azzeri subito tutte le attese.')) {
            break;
          }
          final partyC = await _party();
          await ItemService.useHourglass(_uid, partyC);
          if (mounted) snack(context, kTableMode ? '⏳ Azioni aggiunte al turno' : '⏳ Attese azzerate');
        case ItemId.chiave:
          final partyK = await _party();
          final pos = (await ItemService.userRef(_uid).get()).data()?['pos'] as Map?;
          final events = await TableService.activeEvents(partyK);
          final blocked = <int>{
            for (final e in events)
              if (e['zone'] == pos?['zone']) ...[for (final b in (e['blocked'] as List? ?? [])) (b as num).toInt()],
          }.toList()
            ..sort();
          if (blocked.isEmpty) throw Exception('Nella tua zona non ci sono settori bloccati');
          if (!mounted) break;
          final pick = await showDialog<int>(
            context: context,
            builder: (ctx) => SimpleDialog(title: const Text('Quale settore sblocchi?'), children: [
              for (final b in blocked)
                SimpleDialogOption(onPressed: () => Navigator.pop(ctx, b), child: Text('Settore $b')),
            ]),
          );
          if (pick == null) break;
          await ItemService.useKey(_uid, partyK, pick);
          if (mounted) snack(context, 'Settore $pick sbloccato!');
        case ItemId.corda:
        case ItemId.bussola:
        case ItemId.tutaNeve:
        case ItemId.tutaIgnifuga:
        case ItemId.zattera:
        case ItemId.parafulmine:
          if (!await _confirm(item.name, item.description)) break;
          await ItemService.useShield(_uid, item.id);
          if (mounted) snack(context, '${item.name} attivo');
        case ItemId.pozione:
        case ItemId.superPozione:
          // fuori dalla battaglia: cura il Pokémon (i PS restano tra uno scontro e l'altro)
          final pk = context.read<Session>().pokemonId!;
          if (!await _confirm(item.name,
              'Il tuo Pokémon recupera fino a ${item.id == ItemId.pozione ? kPotionHeal : kSuperPotionHeal} PS.')) {
            break;
          }
          final healed = await BattleService.healOutsideBattle(uid: _uid, pk: pk, item: item.id);
          if (mounted) snack(context, '💊 +$healed PS');
        case ItemId.elisir:
        case ItemId.antidoto:
          // energie e status restano tra uno scontro e l'altro: si sistemano anche fuori dalla battaglia
          final pk2 = context.read<Session>().pokemonId!;
          if (!await _confirm(
              item.name,
              item.id == ItemId.elisir
                  ? 'Il tuo Pokémon recupera fino a $kEnergyElixir energie.'
                  : 'Il tuo Pokémon perde lo status alterato.')) {
            break;
          }
          final msg = await BattleService.useOutsideBattle(uid: _uid, pk: pk2, item: item.id);
          if (mounted) snack(context, msg);
        case ItemId.pokeball:
          break; // si lancia in lotta contro un selvatico
        case ItemId.mt:
          // sovrascrivi una mossa: la Pergamena (e l'azione) si consumano solo al salvataggio della nuova mossa
          final partyMt = await _party();
          await ItemService.assertCanUseTm(_uid, partyMt);
          if (!mounted) break;
          final saved = await Navigator.of(context)
              .push<bool>(MaterialPageRoute(builder: (_) => MovesScreen(replaceWithTm: true, party: partyMt)));
          if (saved == true && mounted) snack(context, 'Nuova mossa salvata: la Pergamena è stata usata');
        case ItemId.anima:
          if (!await _confirm(item.name, 'Ricevi una nuova abilità: scegli tra le carte della tua famiglia.')) break;
          final msg = await ItemService.useAnima(_uid, await _party());
          if (mounted) snack(context, msg);
        case ItemId.biglietto:
        case ItemId.quadrifoglio:
        case ItemId.fune: // vecchia chiave: si legge come Cristallo di fumo
        case ItemId.caramella:
        case ItemId.amuleto:
        case ItemId.guanto:
          if (mounted) snack(context, item.usage);
      }
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  void _showRadar(List<RadarContact> contacts) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Cristallo risonatore', style: TextStyle(color: Pal.ink, fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          if (contacts.isEmpty)
            Text('Nessun altro party individuato.', style: TextStyle(color: Pal.sub))
          else
            for (final c in contacts)
              ListTile(
                leading: const Icon(Icons.radar, color: Color(0xFF7FBCD0)),
                title: Text(c.name, style: TextStyle(color: Pal.ink, fontWeight: FontWeight.w700)),
                subtitle: Text(c.place ?? '${formatDistance(c.distance)} verso ${c.direction}',
                    style: TextStyle(color: Pal.sub)),
                trailing:
                    c.place != null ? null : Text(formatAge(c.age), style: TextStyle(color: Pal.sub, fontSize: 12)),
              ),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------- scambi

  Future<void> _trade(Map<String, int> inv) async {
    try {
      final party = await _party();
      final players = [
        for (final d in (await PartyService.players(party).get()).docs)
          if (d.id != _uid) d.id
      ];
      if (players.isEmpty) throw Exception('Non ci sono altri giocatori nel party');
      if (!mounted) return;
      final owned = [
        for (final i in kItems)
          if ((inv[i.key] ?? 0) > 0 && i.tradable) i
      ];
      if (owned.isEmpty) throw Exception('Non hai strumenti da scambiare');
      String to = players.first;
      ItemId give = owned.first.id;
      ItemId? want;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
            title: const Text('Scambia uno strumento'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('A chi', style: TextStyle(fontWeight: FontWeight.w700)),
                DropdownButton<String>(
                  isExpanded: true,
                  value: to,
                  items: [for (final p in players) DropdownMenuItem(value: p, child: Text(p))],
                  onChanged: (v) => set(() => to = v ?? to),
                ),
                const SizedBox(height: 8),
                const Text('Offri', style: TextStyle(fontWeight: FontWeight.w700)),
                DropdownButton<ItemId>(
                  isExpanded: true,
                  value: give,
                  items: [
                    for (final i in owned) DropdownMenuItem(value: i.id, child: Text('${i.name}  ×${inv[i.key]}'))
                  ],
                  onChanged: (v) => set(() => give = v ?? give),
                ),
                const SizedBox(height: 8),
                const Text('In cambio di', style: TextStyle(fontWeight: FontWeight.w700)),
                DropdownButton<ItemId?>(
                  isExpanded: true,
                  value: want,
                  items: [
                    const DropdownMenuItem<ItemId?>(value: null, child: Text('Niente (regalo)')),
                    for (final i in kItems)
                      if ((kTableMode || !i.tableOnly) && i.tradable)
                        DropdownMenuItem<ItemId?>(value: i.id, child: Text(i.name)),
                  ],
                  onChanged: (v) => set(() => want = v),
                ),
                if (kTableMode)
                  Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Al tavolo dovete essere nella stessa zona.',
                        style: TextStyle(fontSize: 12, color: Pal.sub)),
                  ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Proponi')),
            ],
          ),
        ),
      );
      if (ok != true) return;
      await ItemService.offerTrade(party: party, from: _uid, to: to, give: give, want: want);
      if (mounted) snack(context, 'Proposta inviata a $to');
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
  }

  Widget _incomingTrades() {
    return FutureBuilder<String?>(
      future: PartyService.actualParty(_uid),
      builder: (context, ps) {
        final party = ps.data;
        if (party == null) return const SizedBox.shrink();
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: ItemService.watchIncomingTrades(party, _uid),
          builder: (context, snap) {
            final docs = snap.data?.docs ?? [];
            return Column(children: [
              for (final d in docs)
                Builder(builder: (_) {
                  final t = d.data();
                  final give = t['give'] == null ? null : itemDef(ItemId.values.byName(t['give'] as String)).name;
                  final want = t['want'] == null ? null : itemDef(ItemId.values.byName(t['want'] as String)).name;
                  final clue = t['wantClue'] == null ? null : '${t['wantClueLabel'] ?? 'un indizio'}';
                  Future<void> answer(bool accept) async {
                    try {
                      await ItemService.answerTrade(party, d.id, _uid, accept: accept);
                      if (mounted) snack(context, accept ? 'Scambio concluso!' : 'Offerta rifiutata');
                    } catch (e) {
                      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
                    }
                  }

                  return DropCard(
                    colors: Pal.gold,
                    label: 'Proposta di scambio',
                    labelOnTop: true,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(clue != null
                          ? (give == null
                              ? '${t['from']} ti chiede l’indizio $clue (è suo)'
                              : '${t['from']} ti offre $give in cambio dell’indizio $clue (è suo)')
                          : want == null
                              ? '${t['from']} ti regala: $give'
                              : '${t['from']} ti offre $give in cambio di $want'),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                            child: DropButton(
                                label: 'Accetta',
                                icon: Icons.check,
                                height: 40,
                                colors: Pal.gold,
                                onTap: () => answer(true))),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropButton(
                              label: 'Rifiuta',
                              icon: Icons.close,
                              height: 40,
                              colors: Pal.neutral,
                              onTap: () => answer(false)),
                        ),
                      ]),
                    ]),
                  );
                }),
            ]);
          },
        );
      },
    );
  }

  /// Scheda di un oggetto: immagine, nome, descrizione, come si usa e il bottone "Usa".
  Future<void> _details(ItemDef item, int qty) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                ItemImage(item, size: 72),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(item.name, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Pal.ink)),
                    Text('Ne hai $qty · ${item.when}',
                        style: TextStyle(color: item.colors.first, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              Text(item.description, style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 15, height: 1.35)),
              const SizedBox(height: 8),
              Text(item.usage, style: TextStyle(fontSize: 13, color: Pal.sub)),
              if (item.id == ItemId.sensore)
                FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  future: ItemService.userRef(_uid).get(),
                  builder: (context, u) => u.data == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'Cristallo cercatore: ancora ${ItemService.sensorUsesLeft(u.data!.data())} '
                            'di ${ItemService.sensorMaxUses()} usi in questa partita',
                            style: TextStyle(color: item.colors.first, fontWeight: FontWeight.w800),
                          ),
                        ),
                ),
              const SizedBox(height: 16),
              DropButton(
                label: _battleOnly(item) ? 'Si usa in battaglia' : 'Usa',
                icon: _battleOnly(item) ? Icons.sports_mma : Icons.check_circle_outline,
                colors: item.colors,
                height: 48,
                onTap: _battleOnly(item) || qty <= 0
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _use(item);
                      },
              ),
              // pilot-2.md 4.1: lasciarlo nel settore (regalo o esca), non costa azioni
              if (kTableMode && qty > 0)
                TextButton.icon(
                  icon: const Icon(Icons.place_outlined),
                  label: const Text('Lascialo in questo settore'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _drop(item);
                  },
                ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Map<String, dynamic>?>(
      // Lega: la borsa ha 2 posti in più
      stream: AbilityService.watchPokemon(_uid, context.read<Session>().pokemonId!),
      builder: (context, pkSnap) => StreamBuilder<Map<String, dynamic>>(
        stream: ItemService.watchUserFields(_uid, const ['inventory', 'coins']),
        builder: (context, snap) {
          final limit = bagLimitFor(passivesOf(pkSnap.data), bagBaseOf(pkSnap.data)); // 8 + metà della Forza
          if (!snap.hasData && snap.connectionState == ConnectionState.waiting) {
            return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
          }
          final inv = ItemService.readInventory(snap.data);
          final coins = ItemService.coinsOf(snap.data);
          final count = ItemService.bagCount(inv);
          final visible = [
            for (final i in kItems)
              if ((kTableMode || !i.tableOnly) && (inv[i.key] ?? 0) > 0) i
          ];
          return Column(children: [
            const SectionTitle('Borsa'),
            Row(children: [
              InfoChip('🎒 $count/$limit', color: count >= limit ? Pal.bad : Pal.accent),
              const SizedBox(width: 8),
              InfoChip('🪙 $coins', color: const Color(0xFFD08A00)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: DropButton(
                  // al tavolo l'emporio si apre dalla tab Tavolo (bottone in "La tua posizione")
                  label: 'Emporio',
                  icon: Icons.storefront,
                  height: 44,
                  colors: Pal.gold,
                  onTap: () => kTableMode
                      ? snack(context, 'L’emporio si apre dalla tab Tavolo, quando sei in un settore con l’emporio.')
                      : showShop(context, _uid),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropButton(
                  label: 'Scambia',
                  icon: Icons.swap_horiz,
                  height: 44,
                  colors: const [Pal.accent, Color(0xFF9C7BE0)],
                  onTap: () => _trade(inv),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            _incomingTrades(),
            if (kTableMode) _myDropped(),
            if (visible.isEmpty)
              Padding(
                padding: EdgeInsets.all(24),
                child: Text('La borsa è vuota: passa all’Emporio, cerca indizi o sfida una palestra.',
                    textAlign: TextAlign.center, style: TextStyle(color: Pal.sub)),
              ),
            // griglia: solo l'oggetto e la quantità; toccandolo si apre la scheda con descrizione e "Usa"
            for (final cat in ItemCategory.values)
              if (visible.any((i) => i.category == cat)) ...[
                SectionTitle(cat.label),
                SizedBox(
                  width: double.infinity, // la griglia parte da sinistra
                  child: Wrap(spacing: 12, runSpacing: 14, children: [
                    for (final item in visible.where((i) => i.category == cat))
                      ItemTile(item: item, qty: inv[item.key] ?? 0, onTap: () => _details(item, inv[item.key] ?? 0)),
                  ]),
                ),
              ],
          ]);
        },
      ),
    );
  }
}

/// Immagine dello strumento (o, se manca, l'icona su un cerchio con i suoi colori).
class ItemImage extends StatelessWidget {
  final ItemDef item;
  final double size;
  const ItemImage(this.item, {super.key, this.size = 56});

  Widget _placeholder() => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: item.colors)),
        child: Icon(item.icon, color: Colors.white, size: size * 0.55),
      );

  @override
  Widget build(BuildContext context) => !item.hasArt
      ? _placeholder()
      : Image.asset(
          item.asset,
          width: size,
          height: size,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _placeholder(),
        );
}

/// Casella della Borsa: solo l'oggetto e quante ne hai. Toccandola si apre la scheda con
/// descrizione e "Usa".
class ItemTile extends StatelessWidget {
  final ItemDef item;
  final int qty;
  final VoidCallback onTap;
  const ItemTile({super.key, required this.item, required this.qty, required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: '${item.name} · ${item.when}',
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox(
            width: 84,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _box(),
              const SizedBox(height: 4),
              Text(item.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, height: 1.15, fontWeight: FontWeight.w800, color: Pal.ink)),
              Text(item.when,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 9.5, height: 1.15, color: item.colors.first, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );

  Widget _box() => Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          color: Pal.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: item.colors.first, width: 2),
          boxShadow: [BoxShadow(color: item.colors.first.withOpacity(0.18), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        child: Stack(clipBehavior: Clip.none, children: [
          Center(child: ItemImage(item, size: 52)),
          Positioned(
            right: -6,
            top: -6,
            child: Container(
              constraints: const BoxConstraints(minWidth: 24),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: item.colors.first,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Text('$qty',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
            ),
          ),
        ]),
      );
}

/// Strumenti che si usano solo in battaglia (Pozione di cura e Pozione di cura maggiore curano anche fuori).
bool _battleOnly(ItemDef i) => const {
      ItemId.caramella,
      ItemId.amuleto,
      ItemId.guanto,
      ItemId.pokeball,
    }.contains(i.id);
