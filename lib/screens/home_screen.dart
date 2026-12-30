import 'dart:ui' show ImageFilter;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../constants.dart';
import '../progress.dart';
import '../mode.dart';
import '../services/ability_service.dart';
import '../services/battle_service.dart';
import '../services/item_service.dart';
import '../services/mode_service.dart';
import '../services/party_service.dart';
import '../services/pause_service.dart';
import '../services/table_service.dart';
import '../services/session.dart';
import '../table/phases.dart';
import '../theme.dart';
import '../widgets/stat_popup.dart';
import '../widgets/abilities_card.dart';
import '../widgets/level_card.dart';
import '../widgets/resonance.dart';
import '../widgets/badge_row.dart';
import '../widgets/catches_row.dart';
import '../widgets/common.dart';
import '../widgets/companion_bar.dart';
import '../widgets/companion_image.dart';
import '../widgets/drop.dart';
import '../widgets/game_manual.dart';
import '../widgets/gazette_view.dart';
import '../widgets/game_popups.dart';
import '../widgets/game_status.dart';
import '../widgets/titles_card.dart';
import '../widgets/paper_sheet_card.dart';
import '../widgets/draw_sheet.dart';
import 'battle_tab.dart';
import 'gyms_screen.dart';
import 'inventory_screen.dart';
import 'party_tab.dart';
import '../widgets/pause_view.dart';
import '../widgets/tournament_view.dart';
import 'restat_screen.dart';
import 'settings_screen.dart';
import 'table_tab.dart';

enum HomeTab { stats, party, battle, bag, map }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  HomeTab _tab = HomeTab.stats;
  bool _menu = false; // le pills di accesso rapido sopra il bottone Tavolo
  String? _openBattleId; // battaglia aperta dalla sfida a un capopalestra
  late final ModeService _modes;

  @override
  void initState() {
    super.initState();
    _modes = context.read<ModeService>()..bind(context.read<Session>().userName!, this);
    PopupCenter.instance.useFor(context.read<Session>().userName!);
    _reopenFight();
    // personaggi creati prima del secondo pilot: si ridistribuiscono le statistiche (c'è la Percezione)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && RestatScreen.needed(context.read<Session>().pokemon)) {
        Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const RestatScreen()));
      }
    });
  }

  /// App riaperta o giocatore cambiato a lotta in corso: si torna subito nella lotta (il Torneo lo fa TournamentWatcher).
  Future<void> _reopenFight() async {
    final uid = context.read<Session>().userName!;
    try {
      final party = await PartyService.actualParty(uid);
      if (party == null || !kTableMode) return;
      final id = ((await TableService.stateRef(party).get()).data()?['fighting'] as Map?)?[uid];
      if (id is! String || (await BattleService.battleRef(id).get()).data()?['status'] != 'in_progress') return;
      if (mounted && _openBattleId == null) _openBattle(id);
    } catch (e) {
      debugPrint('lotta in corso: $e');
    }
  }

  Future<void> _pause() async {
    final uid = context.read<Session>().userName!;
    try {
      final party = await PartyService.actualParty(uid);
      if (party == null) throw Exception('Entra prima in un party');
      await PauseService.pause(party, uid);
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
  }

  @override
  void dispose() {
    _modes.unbind(this);
    super.dispose();
  }

  /// Una pill di accesso rapido: le schede del Tavolo, il Party, la Borsa, la spilla della Gilda, la Gazzetta di oggi
  /// (al tavolo), il manuale.
  Future<void> _pick(_Quick q) async {
    setState(() => _menu = false);
    switch (q) {
      case _Quick.pause:
        await _pause();
      case _Quick.explore:
        setState(() => _tab = HomeTab.map);
      case _Quick.party:
        setState(() => _tab = HomeTab.party);
      case _Quick.bag:
        setState(() => _tab = HomeTab.bag);
      case _Quick.pin:
        if (kTournamentOn.value) return snack(context, 'Nel Torneo la bacheca della Gilda è chiusa');
        final party = await PartyService.actualParty(context.read<Session>().userName!);
        if (party != null && mounted) await showGuildBoard(context, party);
      case _Quick.manual:
        await showGameManual(context, live: !kTableMode);
      case _Quick.draw:
        await showDrawSheet(context); // estrazioni per giocare sulla carta, anche senza rete
      case _Quick.gazette:
        if (kTournamentOn.value) return snack(context, 'Nel Torneo la Gazzetta non esce');
        final uid = context.read<Session>().userName!;
        final party = await PartyService.actualParty(uid);
        final st = party == null ? null : (await TableService.stateRef(party).get()).data();
        if (!mounted) return;
        if (party == null || st?['started'] != true) {
          snack(context, 'La Gazzetta esce all’alba, a partita iniziata');
          return;
        }
        final round = st!['round'];
        await showGazette(context, party, uid, dayOf(round is num ? round.toInt() : 1));
    }
  }

  void _openBattle(String id) => setState(() {
        _openBattleId = id;
        _tab = HomeTab.battle;
      });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    // Il Master può cambiare modalità in qualsiasi momento: la home si ricostruisce da capo.
    final mode = context.watch<ModeService>().mode;
    final pk = s.pokemon ?? {};
    final name = (pk['PkmName'] ?? s.pokemonId ?? '').toString();
    final prim = (pk['PkmTypePrim'] ?? '').toString();
    final color = s.color;
    // lotta in orizzontale: a sinistra i combattenti, a destra le azioni, a tutta altezza (niente strisce fissate)
    final wideBattle = _tab == HomeTab.battle && battleWide(context);
    final battleTab = BattleTab(
      key: ValueKey(_openBattleId),
      initialBattleId: _openBattleId,
      onExit: () {
        if (!mounted) return;
        setState(() {
          _openBattleId = null;
          _tab = HomeTab.map;
        });
      },
      onHide: () => setState(() => _tab = HomeTab.map),
    );

    // in orizzontale la lotta sta tutta in una schermata: niente barra in alto né menu in basso
    if (wideBattle) {
      return Scaffold(
        body: SafeArea(
          child: Stack(children: [
            // i controlli di gioco restano attivi (popup, turni, fasi) ma non si vedono
            Offstage(
              child: Column(children: [
                const GameWatcher(),
                const TableWatcher(),
                const TurnBar(),
                const StatusBanner(),
                GamePopupsWatcher(onBattle: _openBattle),
                TournamentWatcher(me: s.userName!, onBattle: _openBattle),
                // PS, energie e PE che salgono: popup a barra
                if (context.read<Session>().pokemonId != null)
                  StatPopupsWatcher(uid: context.read<Session>().userName!, pokemonId: context.read<Session>().pokemonId!),
              ]),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(14, 6, 14, 8), child: battleTab),
            // qui non c'è il menu: la pausa si mette da questo bottone (icona provvisoria)
            if (kTableMode)
              Positioned(
                left: 0,
                bottom: 0,
                child: IconButton(
                    tooltip: 'Metti in pausa', onPressed: _pause, icon: Icon(Icons.pause_circle_outline, color: Pal.sub)),
              ),
          ]),
        ),
      );
    }

    return Scaffold(
      extendBody: true, // il contenuto scorre sotto il menu (che è di vetro)
      // copertina che si riduce scorrendo (resta una barra con nome e PS) e menu fisso in basso
      // Builder: il contesto dentro lo Scaffold conosce l'altezza del menu (extendBody), quello fuori no
      body: Stack(children: [
        Builder(builder: (inner) => CustomScrollView(
        key: ValueKey(mode),
        slivers: [
          // in alto: fase del giorno e spilla della Gilda a sinistra, il companion al centro (con PS ed energie
          // attorno), obiettivi e impostazioni a destra; scorrendo il cerchio rientra nella barra, che resta fissa
          SliverPersistentHeader(
            pinned: true,
            delegate: CompanionBarHeader(
              name: name,
              color: color,
              topPadding: MediaQuery.paddingOf(context).top,
              onTapCompanion: () => setState(() => _tab = HomeTab.stats),
              left: const [AdventureOnly(child: PhaseIcon()), AdventureOnly(child: GuildPin(size: 34))],
              right: [
                const AdventureOnly(child: TitlesCard(pin: true)), // i tuoi obiettivi: si aprono toccando il trofeo
                IconButton(
                  tooltip: 'Impostazioni',
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
                    if (context.mounted) context.read<Session>().reload();
                  },
                ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: AdventureOnly(child: ZoneEventsStrip())),
          // al tavolo la tab Tavolo ha già in cima dove sei e le tue tracce
          if (!(kTableMode && _tab == HomeTab.map)) const SliverToBoxAdapter(child: AdventureOnly(child: PositionStrip())),
          // copertina aperta solo in Statistiche: nelle altre sezioni si ritira (animata) come scorrendo
          ValueListenableBuilder<String?>(
            // in battaglia la barra del Pokémon mostra i valori della lotta (più spessa, con buff e debuff)
            valueListenable: kActiveBattle,
            builder: (context, battle, _) => TweenAnimationBuilder<double>(
              tween: Tween(end: _tab == HomeTab.stats ? 1.0 : 0.0),
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeInOut,
              builder: (context, open, _) => SliverPersistentHeader(
                // fissata solo in lotta (dove ha altezza fissa): una copertina fissata che si accorcia, sotto la barra
                // in alto che a sua volta si accorcia, verrebbe disegnata sopra i contenuti (e ne ruberebbe i tocchi)
                pinned: _tab == HomeTab.battle && battle != null,
                delegate: _HeroHeader(
                  hero: _Hero(color: color, name: name, prim: prim),
                  name: name,
                  color: color,
                  bg: Theme.of(context).scaffoldBackgroundColor,
                  open: open,
                  battleId: _tab == HomeTab.battle ? battle : null,
                  me: s.userName!,
                ),
              ),
            ),
          ),
          // in battaglia: le strisce dei due combattenti restano fisse in alto
          if (_tab == HomeTab.battle)
            ValueListenableBuilder<String?>(
              valueListenable: kActiveBattle,
              builder: (context, id, _) => id == null
                  ? const SliverToBoxAdapter(child: SizedBox.shrink())
                  : SliverPersistentHeader(
                      pinned: true,
                      delegate: BattleStripsHeader(
                        battleId: id,
                        me: s.userName!,
                        bg: Theme.of(context).scaffoldBackgroundColor,
                      ),
                    ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              // spazio sotto per non finire coperti dal menu di vetro
              // spazio in fondo = altezza del menu di vetro + margine: l'ultimo contenuto resta visibile
              padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.of(inner).padding.bottom),
              child: Column(children: [
                const GameWatcher(),
                AwayCards(me: s.userName!), // assente, Master non collegato
                const TableWatcher(), // turni al tavolo; orologio dei giri e zona GPS dal vivo
                const TurnBar(),
                const AdventureOnly(child: StatusBanner()),
                // salendo di livello: la scelta (statistica o abilità) resta in cima finché non scegli
                const AdventureOnly(child: LevelUpCard()),
                const AdventureOnly(child: AbilityOfferCard()),
                // eventi di gioco come popup (avvistamenti, sfide, fasi del giorno) e le schede che hai fissato
                GamePopupsWatcher(onBattle: _openBattle),
                TournamentWatcher(me: s.userName!, onBattle: _openBattle),
                // PS, energie e PE che salgono: popup a barra
                if (context.read<Session>().pokemonId != null)
                  StatPopupsWatcher(uid: context.read<Session>().userName!, pokemonId: context.read<Session>().pokemonId!),
                // la tab Battaglia non è nel menu: finché la lotta è aperta, da qui ci si torna
                if (_openBattleId != null && _tab != HomeTab.battle)
                  _BackToBattle(battleId: _openBattleId!, onTap: () => setState(() => _tab = HomeTab.battle))
                // app ricaricata a lotta in corso: la lotta si ritrova dallo stato del tavolo (chi sta lottando)
                else if (_openBattleId == null && _tab != HomeTab.battle && kTableMode)
                  _MyTableFight(me: s.userName!, onOpen: _openBattle),
                const PinnedPopups(),
                const SizedBox(height: 8),
                switch (_tab) {
                  HomeTab.stats => _StatsPanel(pk: pk, color: color, onBattle: _openBattle),
                  HomeTab.party => PartyTab(onBattle: _openBattle),
                  HomeTab.battle => battleTab,
                  HomeTab.bag => const AdventureOnly(instead: TourBagNote(), child: InventoryTab()),
                  HomeTab.map => kTableMode
                      ? TableTab(onBattle: _openBattle)
                      // dal vivo: mappa con palestre e zone, poi la partita a zone (eventi, empori, leggendario)
                      : Column(children: [
                          GymsTab(onBattle: _openBattle),
                          TableTab(onBattle: _openBattle),
                        ]),
                },
              ]),
            ),
          ),
        ],
      )),
        // pills di accesso rapido: un velo che le chiude toccando fuori, e le pills sopra il bottone Tavolo
        if (_menu)
          Positioned.fill(
            child: GestureDetector(
              onTap: () => setState(() => _menu = false),
              child: ColoredBox(color: Colors.black.withOpacity(0.18)),
            ),
          ),
        Positioned(
          right: 18,
          bottom: 92 + MediaQuery.of(context).padding.bottom,
          child: IgnorePointer(
            ignoring: !_menu,
            child: AnimatedSlide(
              offset: _menu ? Offset.zero : const Offset(0, 0.08),
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              child: AnimatedOpacity(
                opacity: _menu ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: _QuickPills(color: color, onPick: _pick),
              ),
            ),
          ),
        ),
      ]),
      // menu fisso in basso con effetto vetro: sfoca e schiarisce quello che ci scorre sotto
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Pal.card.withOpacity(0.55), Pal.card.withOpacity(0.35)],
                  ),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: Colors.white.withOpacity(0.7), width: 1.2),
                ),
                child: _Tabs(
                  color: color,
                  tab: _tab,
                  menuOpen: _menu,
                  onTab: (t) => setState(() {
                    _tab = t;
                    _menu = false;
                  }),
                  onMenu: () => setState(() => _menu = !_menu),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Copertina fissata in alto: grande all'inizio, scorrendo sparisce (il companion resta nella barra in alto).
/// In lotta si riduce alla barra con PS, energie, buff e debuff della battaglia.
class _HeroHeader extends SliverPersistentHeaderDelegate {
  final Widget hero;
  final String name;
  final Color color; // colore scelto dal giocatore
  final Color bg;
  final double open; // 1 = copertina aperta (Statistiche), 0 = solo la barra (altre sezioni)
  final String? battleId; // lotta in corso: la barra mostra PS, energie, buff e debuff della battaglia
  final String me;
  _HeroHeader({
    required this.hero,
    required this.name,
    required this.color,
    required this.bg,
    this.open = 1,
    this.battleId,
    this.me = '',
  });

  static const double _max = 352; // copertina (340) + margine sopra
  // fuori dalla lotta la barra con nome e PS non serve più: il companion è nella barra in alto
  double get _min => battleId == null ? 0 : CombatantStrip.height + 14;

  @override
  double get maxExtent => _min + (_max - _min) * open;
  @override
  double get minExtent => _min;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    // quanto è chiusa (0 = copertina intera, 1 = solo barra), per scorrimento o perché la sezione la ritira
    final extent = (maxExtent - shrinkOffset).clamp(_min, _max).toDouble();
    final t = (1 - (extent - _min) / (_max - _min)).clamp(0.0, 1.0);
    final bar = ((t - 0.6) / 0.4).clamp(0.0, 1.0);
    return Stack(clipBehavior: Clip.hardEdge, children: [
      // la copertina scorre via (e sfuma)
      Positioned(
        top: extent - _max,
        left: 0,
        right: 0,
        height: _max,
        child: Opacity(opacity: (1 - t * 1.4).clamp(0.0, 1.0), child: hero),
      ),
      if (bar > 0 && battleId != null)
        Positioned.fill(
          child: Opacity(
            opacity: bar,
            child: ColoredBox(
              color: bg,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                child: BattleSelfBar(battleId: battleId!, me: me, color: color),
              ),
            ),
          ),
        ),
    ]);
  }

  @override
  bool shouldRebuild(_HeroHeader old) =>
      old.name != name || old.color != color || old.bg != bg || old.hero != hero || old.open != open || old.battleId != battleId;
}

/// Copertina con il Pokémon sul colore identificativo del giocatore.
class _Hero extends StatelessWidget {
  final Color color;
  final String name, prim;
  const _Hero({required this.color, required this.name, required this.prim});

  Widget _typePill(String t) => Container(
        padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
        decoration: BoxDecoration(color: Pal.card, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          TypeIcon(t, size: 22),
          const SizedBox(width: 6),
          Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final swirl = Colors.white.withOpacity(0.22);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      height: 340,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [color, lighten(color, 0.45)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(36),
        boxShadow: [BoxShadow(color: color.withOpacity(0.35), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(36),
        child: Stack(children: [
          Positioned(
            left: -34,
            top: 24,
            child: Image.asset('assets/images/flame2.png', height: 230, color: swirl, colorBlendMode: BlendMode.srcIn),
          ),
          Positioned(
            right: -34,
            top: 24,
            child: Transform.flip(
              flipX: true,
              child: Image.asset('assets/images/flame2.png', height: 230, color: swirl, colorBlendMode: BlendMode.srcIn),
            ),
          ),
          Positioned(
            top: 22,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                width: 200,
                height: 200,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(0.28)),
                child: Center(child: CompanionImage(name, size: 176)),
              ),
            ),
          ),
          Positioned(
            bottom: 18,
            left: 12,
            right: 12,
            child: Column(children: [
              Text(name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.center, children: [
                if (prim.isNotEmpty) _typePill(prim),
                // livello della partita, dal vivo (gameLevel)
                StreamBuilder<Map<String, dynamic>?>(
                  stream: AbilityService.watchPokemon(context.read<Session>().userName!, context.read<Session>().pokemonId!),
                  builder: (context, snap) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(color: Colors.black.withOpacity(0.22), borderRadius: BorderRadius.circular(20)),
                    child: Text('Livello ${levelOf(snap.data)}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                  ),
                ),
                const _HpPill(),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// PS attuali del Pokémon (restano tra uno scontro e l'altro), in tempo reale.
class _HpPill extends StatefulWidget {
  const _HpPill();
  @override
  State<_HpPill> createState() => _HpPillState();
}

class _HpPillState extends State<_HpPill> {
  // stream creati una volta sola (non a ogni build)
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _pokemon;
  late final Stream<Map<String, dynamic>?> _user;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    _pokemon = s.pokemonRef.snapshots();
    _user = ItemService.watchUser(s.userName!);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Map<String, dynamic>?>(
      stream: _user,
      builder: (context, uSnap) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _pokemon,
        builder: (context, pSnap) {
          if (!pSnap.hasData) return const SizedBox.shrink();
          final ko = ItemService.isActive(uSnap.data?['koUntil']);
          final hp = BattleService.currentHp(pSnap.data!.data(), ko: ko);
          final top = maxHpOf(pSnap.data!.data());
          final frac = hp / top;
          final color = ko || frac <= 0.25 ? Pal.bad : (frac <= 0.5 ? Pal.warn : Pal.ok);
          return Container(
            padding: const EdgeInsets.fromLTRB(8, 5, 12, 5),
            decoration: BoxDecoration(color: Pal.card, borderRadius: BorderRadius.circular(20)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              HpHeart(ko: ko, size: 16, color: color),
              const SizedBox(width: 6),
              Text(ko ? 'Esausto' : 'PS $hp/$top',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
              const SizedBox(width: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  width: 42,
                  height: 6,
                  child: LinearProgressIndicator(value: frac.clamp(0.0, 1.0), color: color, backgroundColor: Pal.line),
                ),
              ),
              // energie e status alterato: restano tra uno scontro e l'altro
              if (!ko) ...[
                const SizedBox(width: 8),
                const Icon(Icons.bolt, size: 15, color: Color(0xFFE0A100)),
                Text('${BattleService.startEnergy(pSnap.data!.data() ?? const {})}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                if (BattleService.startStatus(pSnap.data!.data() ?? const {}) != null) ...[
                  const SizedBox(width: 6),
                  Text(BattleService.statusLabel(BattleService.startStatus(pSnap.data!.data() ?? const {})),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Pal.bad)),
                ],
              ],
            ]),
          );
        },
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  final Color color;
  final HomeTab tab;
  final bool menuOpen;
  final ValueChanged<HomeTab> onTab;
  final VoidCallback onMenu;
  const _Tabs(
      {required this.color, required this.tab, required this.menuOpen, required this.onTab, required this.onMenu});

  /// [asset] per le icone dell'originale, [icon] per quelle Material. [sel] acceso, [onTap] cosa fa.
  Widget _btn(String label, {required bool sel, required VoidCallback onTap, String? asset, IconData? icon}) {
    final fg = sel ? Colors.white : Pal.ink;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
          height: 58,
          decoration: BoxDecoration(
            gradient: sel ? LinearGradient(colors: [color, lighten(color, 0.3)]) : null,
            color: sel ? null : Pal.card.withOpacity(0.35),
            border: sel ? null : Border.all(color: Colors.white.withOpacity(0.8), width: 1.5),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(22),
              bottomRight: Radius.circular(22),
              topRight: Radius.circular(8),
              bottomLeft: Radius.circular(8),
            ),
            boxShadow: sel ? [BoxShadow(color: color.withOpacity(0.35), blurRadius: 12, offset: const Offset(0, 5))] : null,
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (asset != null)
              Image.asset(asset, width: 24, height: 24, color: fg, errorBuilder: (_, __, ___) => const Icon(Icons.circle))
            else
              Icon(icon, size: 24, color: fg),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: fg)),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Row(children: [
        _btn('Statistiche', sel: tab == HomeTab.stats && !menuOpen, onTap: () => onTab(HomeTab.stats), asset: 'assets/images/stats.png'),
        _btn('Borsa', sel: tab == HomeTab.bag && !menuOpen, onTap: () => onTab(HomeTab.bag), asset: 'assets/images/icons/borsa.png'),
        // il Tavolo è un menu: apre le pills (Esplorazione, Party, Borsa, spilla, manuale)
        _btn(kTableMode ? 'Tavolo' : 'Mappa',
            sel: menuOpen || tab == HomeTab.map || tab == HomeTab.party,
            onTap: onMenu,
            icon: menuOpen ? Icons.close : (kTableMode ? Icons.casino_outlined : Icons.map_outlined)),
      ]);
}

enum _Quick { pause, explore, party, bag, pin, manual, gazette, draw }

/// Le pills di accesso rapido sopra il bottone Tavolo.
class _QuickPills extends StatelessWidget {
  final Color color;
  final ValueChanged<_Quick> onPick;
  const _QuickPills({required this.color, required this.onPick});

  Widget _pill(_Quick q, String label, Widget icon) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Material(
          color: Pal.card,
          elevation: 6,
          shadowColor: color.withOpacity(0.4),
          borderRadius: BorderRadius.circular(26),
          child: InkWell(
            borderRadius: BorderRadius.circular(26),
            onTap: () => onPick(q),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 18, 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: color.withOpacity(0.55), width: 1.6),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 30, height: 30, child: Center(child: icon)),
                const SizedBox(width: 10),
                Text(label, style: TextStyle(color: Pal.ink, fontSize: 15, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
        if (kTableMode) _pill(_Quick.pause, 'Metti in pausa', Icon(Icons.pause_circle_outline, color: color)), // icona provvisoria
        _pill(_Quick.manual, 'Come si gioca', Icon(Icons.menu_book, color: color)), // icona provvisoria
        if (kTableMode) _pill(_Quick.draw, 'Estrazione', Icon(Icons.shuffle, color: color)), // icona provvisoria
        if (kTableMode)
          _pill(_Quick.gazette, 'La Gazzetta', Image.asset('assets/images/icons/gazzetta.png', width: 30, height: 30)),
        _pill(_Quick.pin, 'La spilla', const IgnorePointer(child: GuildPin(size: 30))),
        _pill(_Quick.party, 'Party', Image.asset('assets/images/party.png', width: 26, height: 26, color: Pal.ink)),
        _pill(_Quick.bag, 'Borsa', Image.asset('assets/images/icons/borsa.png', width: 28, height: 28, color: Pal.ink)),
        _pill(_Quick.explore, kTableMode ? 'Esplorazione' : 'Mappa',
            Icon(kTableMode ? Icons.casino_outlined : Icons.map_outlined, color: color)), // icona provvisoria
      ]);
}

class _StatsPanel extends StatelessWidget {
  final Map<String, dynamic> pk;
  final Color color;
  final ValueChanged<String> onBattle;
  const _StatsPanel({required this.pk, required this.color, required this.onBattle});

  Widget _bar(int v, List<Color> cs) => LayoutBuilder(builder: (context, cons) {
        final w = cons.maxWidth * (v.clamp(0, kStatMax) / kStatMax);
        return SizedBox(
          height: 16,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
              top: 2,
              bottom: 2,
              child: Container(decoration: BoxDecoration(color: Pal.line, borderRadius: BorderRadius.circular(8))),
            ),
            Positioned(
              left: 0,
              top: 2,
              bottom: 2,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeOutCubic,
                width: w,
                decoration: BoxDecoration(gradient: LinearGradient(colors: cs), borderRadius: BorderRadius.circular(8)),
              ),
            ),
            if (v > 0)
              Positioned(
                left: (w - 8).clamp(0.0, cons.maxWidth < 16 ? 0.0 : cons.maxWidth - 16).toDouble(), // larghezza < 16 (durante un'animazione): niente errore
                top: 0,
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: cs.last, width: 3),
                  ),
                ),
              ),
          ]),
        );
      });

  Widget _types(String title, dynamic list, List<Color> cs) {
    final l = list is List ? list.map((e) => e.toString()).where((e) => e != 'N/A').toList() : <String>[];
    return DropCard(
      colors: cs,
      label: title,
      labelOnTop: true,
      child: l.isEmpty
          ? Text('Nessuna', style: TextStyle(color: Pal.sub))
          : Wrap(spacing: 8, runSpacing: 8, children: [
              for (final t in l)
                Container(
                  padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
                  decoration: BoxDecoration(
                    color: Pal.bg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Pal.line),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    TypeIcon(t, size: 24),
                    const SizedBox(width: 6),
                    Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
            ]),
    );
  }

  // Pokémon dal vivo: livello, PE e statistiche cambiano durante la partita (il pk della sessione è quello dell'accesso)
  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: AbilityService.watchPokemon(context.read<Session>().userName!, context.read<Session>().pokemonId!),
        builder: (context, snap) => _build(context, snap.data ?? pk),
      );

  Widget _build(BuildContext context, Map<String, dynamic> live) {
    final c = [color, lighten(color, 0.4)];
    return Column(children: [
      // sotto PS ed energie: livello e PE della partita, le abilità e le mosse
      ExperienceCard(pokemon: live),
      AbilitiesCard(onBattle: onBattle),
      const CatchesRow(),
      MyMoves(pokemon: live),
      // statistiche con i punti guadagnati salendo di livello (gameStatBonus)
      Builder(
        builder: (context) {
          final bonus = statBonusOf(live);
          return DropCard(
            colors: c,
            label: 'Statistiche',
            labelOnTop: true,
            child: Column(children: [
              for (final e in kStatLabels.entries) ...[
                Row(children: [
                  Text(e.value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  if ((bonus[e.key] ?? 0) > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text('+${bonus[e.key]} dai livelli',
                          style: TextStyle(fontSize: 11, color: Pal.ok, fontWeight: FontWeight.w700)),
                    ),
                  const Spacer(),
                  GradientText('${statWithBonus(live, e.key)}',
                      colors: kStatGradients[e.key]!, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(height: 4),
                _bar(statWithBonus(live, e.key), kStatGradients[e.key]!),
                const SizedBox(height: 12),
              ],
            ]),
          );
        },
      ),
      _types('Debolezze', live['Debolezze'], const [Pal.bad, Color(0xFFF3A0A0)]),
      _types('Resistenze', live['Resistenze'], const [Pal.ok, Color(0xFF9BDFA0)]),
      DropCard(colors: Pal.gold, label: 'Badge', labelOnTop: true, child: const BadgeRow()),
      PaperSheetCard(pokemon: live),
    ]);
  }
}

/// "Torna alla lotta": la lotta aperta (in attesa o in corso) quando sei in un'altra tab.
/// "Torna alla lotta" per la lotta in cui sei segnato al tavolo (`state.fighting`), anche dopo aver ricaricato l'app.
class _MyTableFight extends StatefulWidget {
  final String me;
  final ValueChanged<String> onOpen;
  const _MyTableFight({required this.me, required this.onOpen});
  @override
  State<_MyTableFight> createState() => _MyTableFightState();
}

class _MyTableFightState extends State<_MyTableFight> {
  late final Future<String?> _party = PartyService.actualParty(widget.me);

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: _party,
        builder: (context, ps) {
          final party = ps.data;
          if (party == null) return const SizedBox.shrink();
          return StreamBuilder<Map<String, dynamic>?>(
            stream: TableService.watchState(party),
            builder: (context, snap) {
              final id = (snap.data?['fighting'] as Map?)?[widget.me];
              if (id is! String) return const SizedBox.shrink();
              return _BackToBattle(battleId: id, onTap: () => widget.onOpen(id));
            },
          );
        },
      );
}

class _BackToBattle extends StatelessWidget {
  final String battleId;
  final VoidCallback onTap;
  const _BackToBattle({required this.battleId, required this.onTap});

  @override
  Widget build(BuildContext context) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: BattleService.watch(battleId),
        builder: (context, snap) {
          final st = snap.data?.data()?['status'];
          if (st != 'in_progress' && st != 'pending') return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: DropButton(
              label: st == 'pending' ? 'Torna alla lotta (in attesa dello sfidante)' : 'Torna alla lotta',
              icon: Icons.sports_mma,
              colors: typeColors('Lotta'),
              height: 46,
              onTap: onTap,
            ),
          );
        },
      );
}
