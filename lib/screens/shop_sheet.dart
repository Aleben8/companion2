import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../progress.dart';
import '../geo.dart';
import '../gyms.dart';
import '../abilities.dart';
import '../items.dart';
import '../mode.dart';
import '../services/ability_service.dart';
import '../services/item_service.dart';
import '../services/session.dart';
import '../services/location_service.dart';
import '../table/zones.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/drop.dart';

/// Emporio e Forgia (crafting). Al tavolo l'emporio si apre dalla tab Tavolo (scheda "La tua posizione") e dalla
/// Borsa solo la Forgia ([craftOnly]); dal vivo resta anche nella Borsa. Si forgia solo nella Gilda
/// ([ItemService.forgeBlock]): altrove le ricette si vedono ma non si fanno.
///  - Al tavolo: ogni zona ha il suo emporio (assortimento base + la protezione del bioma);
///    l'Hub ha il mercato centrale con tutti gli strumenti.
///  - Dal vivo: dentro una zona come al tavolo, altrimenti vicino a una palestra (entro [kGymRadiusMeters]).
Future<void> showShop(BuildContext context, String uid, {bool craftOnly = false}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(heightFactor: 0.88, child: _ShopBody(uid: uid, craftOnly: craftOnly)),
    );

/// Emporio aperto qui? Al tavolo solo nei settori cittadini (null = aperto, altrimenti il motivo).
String? tableShopClosedReason(Map? pos) {
  final zone = pos?['zone'] as String?;
  if (zone == null) return 'Non sei ancora sulla mappa';
  final sector = (pos?['sector'] as num?)?.toInt() ?? 0;
  if (TableLayout.typeOf(zone, sector) == SectorType.cittadino) return null;
  final city = TableLayout.firstOf(zone, SectorType.cittadino);
  return city == null
      ? 'In ${zoneSpec(zone).name} non c’è un emporio'
      : 'Emporio nel settore cittadino $city';
}

class _ShopBody extends StatefulWidget {
  final String uid;
  final bool craftOnly;
  const _ShopBody({required this.uid, this.craftOnly = false});
  @override
  State<_ShopBody> createState() => _ShopBodyState();
}

class _ShopBodyState extends State<_ShopBody> {
  Future<Position?>? _pos;
  bool _busy = false;
  ItemId? _tradeIn; // strumento dato in cambio (vale metà del suo prezzo)

  @override
  void initState() {
    super.initState();
    if (!kTableMode && !widget.craftOnly) _pos = context.read<LocationService>().current();
  }

  Future<void> _do(Future<void> Function() f, String ok) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      if (mounted) snack(context, ok);
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  List<ItemDef> get _generalStock =>
      [for (final i in kItems) if (i.zone == null && i.buyable && (kTableMode || !i.tableOnly)) i];

  /// (titolo, assortimento, motivo per cui è chiuso)
  ({String title, List<ItemDef> stock, String? closed}) _shop(Map<String, dynamic>? user, Position? pos) {
    final zone = (user?['pos'] as Map?)?['zone'] as String?;
    // emporio di zona: al tavolo sempre, dal vivo quando il GPS ti mette in una zona
    if (kTableMode || zone != null) {
      if (zone == null) return (title: 'Emporio', stock: const [], closed: 'Non sei ancora sulla mappa.');
      final spec = zoneSpec(zone);
      if (kTableMode) {
        // al tavolo l'emporio sta nei settori cittadini
        final sector = ((user?['pos'] as Map?)?['sector'] as num?)?.toInt() ?? 0;
        if (TableLayout.typeOf(zone, sector) != SectorType.cittadino) {
          final city = TableLayout.firstOf(zone, SectorType.cittadino);
          return (
            title: 'Emporio · ${spec.name}',
            stock: const [],
            closed: city == null
                ? 'In ${spec.name} non ci sono settori cittadini: qui non c’è un emporio.'
                : 'L’emporio è nei settori cittadini: spostati nel settore $city di ${spec.name}.',
          );
        }
      }
      // il rifornimento principale: al tavolo nella Gilda, dal vivo in tutto l'Hub
      final sector = ((user?['pos'] as Map?)?['sector'] as num?)?.toInt() ?? 0;
      if (zone == kGuildZone && (!kTableMode || TableLayout.isGuild(zone, sector))) {
        return (title: kTableMode ? 'Mercato centrale · La Gilda' : 'Mercato centrale · ${spec.name}', stock: _generalStock, closed: null);
      }
      final local = <ItemId>[
        ...kBasicStock,
        if (kZoneShield[zone] != null) kZoneShield[zone]!,
        if (kTableMode) ItemId.biglietto, // per le zone non collegate: in vendita in ogni emporio
      ];
      return (title: 'Emporio · ${spec.name}', stock: [for (final id in local) itemDef(id)], closed: null);
    }
    if (kGymTestMode) return (title: 'Emporio (modalità prova)', stock: _generalStock, closed: null);
    if (pos == null) return (title: 'Emporio', stock: const [], closed: 'Posizione non disponibile.');
    GymSpec? nearest;
    var best = double.infinity;
    for (final g in kGyms) {
      final d = distanceMeters(pos.latitude, pos.longitude, g.lat, g.lng);
      if (d < best) {
        best = d;
        nearest = g;
      }
    }
    if (nearest != null && best <= kGymRadiusMeters) {
      return (title: 'Emporio · ${nearest.name}', stock: _generalStock, closed: null);
    }
    return (
      title: 'Emporio',
      stock: const [],
      closed: 'Gli empori sono nelle zone di gioco e presso le palestre. '
          'La palestra più vicina (${nearest?.name}) è a ${formatDistance(best)}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Position?>(
      future: _pos,
      builder: (context, posSnap) {
        return StreamBuilder<Map<String, dynamic>?>(
          stream: ItemService.watchUser(widget.uid),
          builder: (context, snap) => StreamBuilder<Map<String, dynamic>?>(
            // passive del Pokémon: Cliente abituale (prezzi) e Lega (borsa)
            stream: AbilityService.watchPokemon(widget.uid, context.read<Session>().pokemonId!),
            builder: (context, pkSnap) {
            final passives = passivesOf(pkSnap.data);
            final user = snap.data;
            final inv = ItemService.readInventory(user);
            final coins = ItemService.coinsOf(user);
            final limit = bagLimitFor(passives, bagBaseOf(pkSnap.data));
            final full = ItemService.bagCount(inv) >= limit;
            final waiting = !kTableMode && !widget.craftOnly && posSnap.connectionState != ConnectionState.done;
            final shop = _shop(user, posSnap.data);
            final showShop = !widget.craftOnly;
            return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              Text(showShop ? shop.title : 'La Forgia', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Pal.ink)),
              const SizedBox(height: 8),
              Row(children: [
                InfoChip('🪙 $coins', color: const Color(0xFFD08A00)),
                const SizedBox(width: 8),
                InfoChip('🎒 ${ItemService.bagCount(inv)}/$limit', color: full ? Pal.bad : Pal.accent),
                if (ItemService.bargainActive(user)) ...[
                  const SizedBox(width: 8),
                  const InfoChip('🤝 Sconto attivo', color: Pal.ok),
                ],
              ]),
              if (kTableMode && showShop && shop.closed == null)
                Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('Al tavolo comprare lascia una traccia debole nel settore (non si vede cosa compri).',
                      style: TextStyle(color: Pal.sub, fontSize: 12)),
                ),
              const SizedBox(height: 12),
              if (!showShop)
                const SizedBox.shrink()
              else if (waiting)
                const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
              else if (shop.closed != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(shop.closed!, style: TextStyle(color: Pal.sub)),
                )
              else ...[
                _tradeInPicker(inv),
                for (final item in shop.stock)
                  _row(item, inv, coins, full && _tradeIn == null,
                      ItemService.priceWithTradeIn(ItemService.priceFor(item, user, passives: passives), _tradeIn)),
              ],
              if (!showShop)
                Text('L’emporio si apre dalla tab Tavolo, quando sei in un settore cittadino.',
                    style: TextStyle(color: Pal.sub, fontSize: 12)),
              const SizedBox(height: 16),
              Text('La Forgia (crafting)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Pal.ink)),
              const SizedBox(height: 4),
              Text(
                  ItemService.forgeBlock(user) == null
                      ? 'Unisci strumenti che hai già in borsa.'
                      : '${ItemService.forgeBlock(user)}: solo lì puoi unire gli strumenti. Le ricette sono queste.',
                  style: TextStyle(color: Pal.sub, fontSize: 12)),
              const SizedBox(height: 8),
              for (final r in kRecipes) _recipe(r, inv, forge: ItemService.forgeBlock(user) == null),
              const SizedBox(height: 16),
              const Text('Come guadagnare monete e strumenti', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                'Vittorie contro altri giocatori (+$kCoinsPvpWin 🪙), capipalestra (+$kCoinsGymWin 🪙), '
                'leggendari (+$kCoinsLegendary 🪙), indizi dichiarati (+$kCoinsDeclare 🪙). '
                'Cercando indizi puoi trovare strumenti, e puoi scambiarli con gli altri giocatori.',
                style: TextStyle(color: Pal.sub, fontSize: 12, height: 1.4),
              ),
            ]);
            },
          ),
        );
      },
    );
  }

  /// "Dai in cambio": uno strumento della borsa, che l'emporio prende per metà del suo prezzo.
  Widget _tradeInPicker(Map<String, int> inv) {
    final opts = ItemService.tradeInOptions(inv);
    if (_tradeIn != null && !opts.contains(_tradeIn)) _tradeIn = null;
    if (opts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<ItemId?>(
        value: _tradeIn,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Dai in cambio',
          helperText: 'L’emporio lo prende per metà del suo prezzo, scalata da quello che compri',
          border: OutlineInputBorder(),
        ),
        items: [
          const DropdownMenuItem<ItemId?>(value: null, child: Text('Niente: paghi tutto in monete')),
          for (final id in opts)
            DropdownMenuItem<ItemId?>(
              value: id,
              child: Text('${itemDef(id).name} (×${inv[id.name]}) · vale ${ItemService.tradeInValue(id)} 🪙'),
            ),
        ],
        onChanged: (v) => setState(() => _tradeIn = v),
      ),
    );
  }

  Widget _row(ItemDef item, Map<String, int> inv, int coins, bool full, int price) {
    final can = coins >= price && !full && !_busy;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Pal.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: item.colors.first, width: 2),
      ),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: item.colors)),
          child: Icon(item.icon, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${item.name}  ×${inv[item.key] ?? 0}', style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(item.description,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: Pal.sub)),
          ]),
        ),
        const SizedBox(width: 8),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: item.colors.first, visualDensity: VisualDensity.compact),
          onPressed: can
              ? () {
                  final give = _tradeIn;
                  _do(() async {
                    await ItemService.buy(widget.uid, item.id, tradeIn: give);
                    if (mounted) setState(() => _tradeIn = null);
                  }, give == null ? '${item.name} acquistato' : '${item.name} preso in cambio di ${itemDef(give).name}');
                }
              : null,
          child: Text(price < item.price ? '$price 🪙 (era ${item.price})' : '$price 🪙'),
        ),
      ]),
    );
  }

  Widget _recipe(Recipe r, Map<String, int> inv, {bool forge = true}) {
    final ok = forge && r.inputs.entries.every((e) => (inv[e.key.name] ?? 0) >= e.value) && !_busy;
    final out = itemDef(r.output);
    final ins = r.inputs.entries.map((e) => '${e.value}× ${itemDef(e.key).name}').join(' + ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Pal.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Pal.line, width: 2),
      ),
      child: Row(children: [
        Icon(out.icon, color: out.colors.first),
        const SizedBox(width: 10),
        Expanded(child: Text('$ins  →  ${out.name}', style: const TextStyle(fontWeight: FontWeight.w700))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: out.colors.first, visualDensity: VisualDensity.compact),
          onPressed: ok ? () => _do(() => ItemService.craft(widget.uid, r), '${out.name} creato') : null,
          child: const Text('Crea'),
        ),
      ]),
    );
  }
}
