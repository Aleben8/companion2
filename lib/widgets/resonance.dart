import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/battle_service.dart';
import '../services/ability_service.dart';
import '../services/item_service.dart';
import '../services/party_service.dart';
import '../services/resonance_service.dart';
import '../services/session.dart';
import '../services/table_service.dart';
import '../mode.dart';
import '../table/bets.dart';
import '../table/phases.dart';
import '../table/votes.dart';
import '../theme.dart';
import 'common.dart';
import 'drop.dart';
import '../services/council_service.dart';
import 'council_view.dart';
import 'gazette_view.dart';

int _i(dynamic v) => v is num ? v.toInt() : 0;
String _err(Object e) => '$e'.replaceFirst('Exception: ', '');

/// Colori della risonanza: turchese delle acque per l'alone, azzurro chiaro per il centro acceso.
const kResonanceGlow = Color(0xFF5FB8C9);
const kResonanceCore = Color(0xFFCFE6F7);
const kResonanceColors = [Color(0xFF3C8FA0), kResonanceGlow];
const _brass = Color(0xFFC9A54A);

/// Nome di un combattente: il giocatore, oppure l'allenatore o il Pokémon (capipalestra, Campione, leggendari).
String fighterName(Map? f) {
  if (f == null) return '?';
  final uid = '${f['uid']}';
  if (!uid.startsWith('gym:')) return uid;
  return '${f['trainer'] ?? f['pokemon'] ?? 'Capopalestra'}';
}

/// "Teo ha vinto contro Marco · Sara +3, Giulia +2" oppure "La risonanza si è spenta: nessun vincitore".
String resonanceResult(Map<String, dynamic> d) {
  final side = d['winnerSide'];
  final a = fighterName(d['a'] as Map?), b = fighterName(d['b'] as Map?);
  if (side == null) return 'La risonanza si è spenta: nessun vincitore, puntate rimborsate';
  final w = side == 'A' ? a : b, l = side == 'A' ? b : a;
  final stakes = ResonanceService.stakesOf(d);
  final pay = ((d['payouts'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', _i(v)));
  final won = [
    for (final e in pay.entries)
      if (stakes[e.key]?.on == side) '${e.key} +${e.value - (stakes[e.key]?.amount ?? 0)}',
  ];
  final parts = [
    '$w ha vinto contro $l',
    if (won.isNotEmpty) won.join(', '),
    if (_i(d['toFighter']) > 0) '$w +${d['toFighter']} 🪙 dal piatto',
    if (stakes.isNotEmpty && won.isEmpty && _i(d['toFighter']) == 0)
      'nessuno aveva puntato su $w: metà delle puntate rimborsata',
  ];
  return parts.join(' · ');
}

/// Una lotta che risuona: i due combattenti con i PS, la lavagna e, se si può ancora, la puntata.
/// La usano il popup "Risonanza!", la scheda "Lotta in corso" e la lavagna della spilla.
class ResonanceCard extends StatefulWidget {
  final String party, battleId;
  final VoidCallback? close;
  const ResonanceCard({super.key, required this.party, required this.battleId, this.close});
  @override
  State<ResonanceCard> createState() => _ResonanceCardState();
}

class _ResonanceCardState extends State<ResonanceCard> {
  String? _side;
  int _amount = kBetMin;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final me = context.read<Session>().userName!;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: ResonanceService.watchOne(widget.party, widget.battleId),
      builder: (context, bs) {
        final d = bs.data?.data();
        if (d == null) return const SizedBox.shrink();
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: BattleService.watch(widget.battleId),
          builder: (context, bt) => _body(d, bt.data?.data(), me),
        );
      },
    );
  }

  Widget _body(Map<String, dynamic> d, Map<String, dynamic>? battle, String me) {
    final a = d['a'] as Map?, b = d['b'] as Map?;
    final fighter = a?['uid'] == me || b?['uid'] == me;
    final stakes = ResonanceService.stakesOf(d);
    final mine = stakes[me];
    final settled = d['settled'] == true;
    final open = !settled && d['open'] == true && battle?['status'] == 'in_progress' && _i(battle?['turn_number']) < 1;
    final canBet = open && !fighter && mine == null;
    int total(String side) => stakes.values.where((s) => s.on == side).fold(0, (x, s) => x + s.amount);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (d['label'] != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text('${fighterName(a)} ${d['label']}', style: TextStyle(color: Pal.sub, fontSize: 12)),
        ),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _fighter('A', a, battle?['playerA'] as Map?, d, total('A'), canBet)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 22),
          child: Text('vs', style: TextStyle(fontWeight: FontWeight.w800, color: Pal.sub)),
        ),
        Expanded(child: _fighter('B', b, battle?['playerB'] as Map?, d, total('B'), canBet)),
      ]),
      const SizedBox(height: 8),
      _board(stakes, a, b),
      const SizedBox(height: 8),
      if (settled)
        Text(resonanceResult(d), style: const TextStyle(fontWeight: FontWeight.w700))
      else if (fighter)
        Text(
            'Sulla lavagna: ${total(a?['uid'] == me ? 'A' : 'B')} su di te, ${total(a?['uid'] == me ? 'B' : 'A')} contro',
            style: const TextStyle(fontWeight: FontWeight.w700))
      else if (mine != null)
        CoinText('Hai puntato ${mine.amount} 🪙 su ${fighterName(mine.on == 'A' ? a : b)}',
            style: const TextStyle(fontWeight: FontWeight.w700))
      else if (!open)
        DropButton(
            label: 'Scommesse chiuse', icon: Icons.lock_outline, colors: [Pal.line, Pal.line], height: 44, onTap: null)
      else ...[
        Row(children: [
          const Text('Quante monete ', style: TextStyle(fontSize: 13)),
          for (var n = kBetMin; n <= kBetMax; n++)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: ChoiceChip(
                label: CoinText('$n 🪙'),
                selected: _amount == n,
                onSelected: (_) => setState(() => _amount = n),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        DropButton(
          label: _side == null
              ? 'Tocca su chi scommetti'
              : 'Conferma: $_amount 🪙 su ${fighterName(_side == 'A' ? a : b)}',
          icon: Icons.how_to_vote,
          colors: kResonanceColors,
          height: 46,
          busy: _busy,
          onTap: _side == null
              ? null
              : () async {
                  setState(() => _busy = true);
                  try {
                    await ResonanceService.bet(widget.party, widget.battleId, me, _side!, _amount);
                    if (mounted) snack(context, 'Gustaf scrive la tua puntata sulla lavagna');
                  } catch (e) {
                    if (mounted) snack(context, _err(e), error: true);
                  }
                  if (mounted) setState(() => _busy = false);
                },
        ),
        Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Fino alla fine del primo turno, non costa azioni. Puntare sul favorito rende metà del guadagno',
              style: TextStyle(color: Pal.sub, fontSize: 11)),
        ),
      ],
    ]);
  }

  Widget _fighter(String side, Map? f, Map? live, Map<String, dynamic> d, int onIt, bool canBet) {
    final hp = _i(live?['current_hp']), max = _i(live?['max_hp']);
    final selected = _side == side;
    final level = f?['level'];
    return GestureDetector(
      onTap: canBet ? () => setState(() => _side = side) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: selected ? Pal.tint(kResonanceCore) : Pal.soft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? kResonanceGlow : Pal.line, width: selected ? 2.5 : 1),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(fighterName(f),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(
              '${f?['pokemon'] ?? ''}${(f?['type'] ?? '') == '' ? '' : ' · ${f!['type']}'}${level == null ? '' : ' · Lv $level'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: Pal.sub)),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: max <= 0 ? 0 : (hp / max).clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: Pal.line,
              color: max > 0 && hp / max < 0.3 ? Pal.bad : Pal.ok,
            ),
          ),
          const SizedBox(height: 2),
          CoinText('${max <= 0 ? '?' : hp}/${max <= 0 ? '?' : max} PS · $onIt 🪙 su di lui',
              style: TextStyle(fontSize: 11, color: Pal.sub)),
          if (d['favorite'] == side)
            const Text('favorito', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Pal.warn)),
        ]),
      ),
    );
  }

  /// La lavagna di Gustaf, scritta col gesso: tutte le puntate sono pubbliche.
  Widget _board(Map<String, Stake> stakes, Map? a, Map? b) => Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(color: const Color(0xFF2E3B35), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('La lavagna di Gustaf',
              style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.4)),
          const SizedBox(height: 2),
          if (stakes.isEmpty)
            const Text('Ancora nessuna puntata', style: TextStyle(color: Colors.white, fontSize: 13))
          else
            for (final e in stakes.entries)
              Text('${e.key} · ${e.value.amount} su ${fighterName(e.value.on == 'A' ? a : b)}',
                  style: const TextStyle(color: Colors.white, fontSize: 13)),
        ]),
      );
}

/// Per chi combatte, in cima alla schermata di lotta: "Sulla lavagna: 5 su di te, 2 contro".
class BoardLine extends StatelessWidget {
  final String battleId, me;
  const BoardLine({super.key, required this.battleId, required this.me});

  @override
  Widget build(BuildContext context) => StreamBuilder<String?>(
        stream: ItemService.watchActualParty(me),
        builder: (context, ps) {
          final party = ps.data;
          if (party == null) return const SizedBox.shrink();
          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: ResonanceService.watchOne(party, battleId),
            builder: (context, snap) {
              final d = snap.data?.data();
              if (d == null) return const SizedBox.shrink();
              final mySide = (d['a'] as Map?)?['uid'] == me ? 'A' : 'B';
              final stakes = ResonanceService.stakesOf(d).values;
              final onMe = stakes.where((s) => s.on == mySide).fold<int>(0, (x, s) => x + s.amount);
              final against = stakes.where((s) => s.on != mySide).fold<int>(0, (x, s) => x + s.amount);
              return GestureDetector(
                onTap: () => showGuildBoard(context, party),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: const Color(0xFF2E3B35), borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    const GuildPin(size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          'Sulla lavagna: $onMe su di te, $against contro${d['open'] == true ? ' · scommesse aperte' : ''}',
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                    ),
                  ]),
                ),
              );
            },
          );
        },
      );
}

/// In cima alla tab Tavolo: le lotte che risuonano adesso (non la tua), con PS, lavagna e puntata.
class ResonanceStrip extends StatelessWidget {
  final String party, me;
  const ResonanceStrip({super.key, required this.party, required this.me});

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: ResonanceService.watch(party),
        builder: (context, snap) {
          final live = [
            for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
              if (d.data()['settled'] != true &&
                  (d.data()['a'] as Map?)?['uid'] != me &&
                  (d.data()['b'] as Map?)?['uid'] != me)
                d,
          ];
          if (live.isEmpty) return const SizedBox.shrink();
          return Column(children: [
            for (final d in live)
              DropCard(
                colors: kResonanceColors,
                label:
                    'Lotta in corso: ${fighterName(d.data()['a'] as Map?)} contro ${fighterName(d.data()['b'] as Map?)}',
                labelOnTop: true,
                child: ResonanceCard(party: party, battleId: d.id),
              ),
          ]);
        },
      );
}

/// La lavagna della Gilda (toccando la spilla): le lotte in corso e le ultime 5 finite.
Future<void> showGuildBoard(BuildContext context, String party) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (context, scroll) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: ResonanceService.watch(party),
          builder: (context, snap) {
            final docs = snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
            final live = [
              for (final d in docs)
                if (d.data()['settled'] != true) d
            ];
            final done = [
              for (final d in docs)
                if (d.data()['settled'] == true) d
            ].take(5).toList();
            return ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              // la Gazzetta di oggi, da rileggere per tutto il giorno
              _GazetteButton(party: party),
              _CouncilButton(party: party), // il Consiglio della Gilda di oggi (voto o esito)
              const Text('La lavagna della Gilda', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text('Gustaf, il vecchio carovaniere, segna col gesso le lotte che fanno risuonare le spille',
                  style: TextStyle(color: Pal.sub, fontSize: 12)),
              const SizedBox(height: 12),
              if (live.isEmpty)
                Text('Nessuna lotta in corso: le spille tacciono', style: TextStyle(color: Pal.sub))
              else
                for (final d in live)
                  DropCard(
                    colors: kResonanceColors,
                    label: '${fighterName(d.data()['a'] as Map?)} contro ${fighterName(d.data()['b'] as Map?)}',
                    labelOnTop: true,
                    child: ResonanceCard(party: party, battleId: d.id),
                  ),
              const SizedBox(height: 16),
              const Text('Ultime lotte', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              if (done.isEmpty) Text('Ancora nessuna', style: TextStyle(color: Pal.sub)),
              for (final d in done)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('• ${resonanceResult(d.data())}', style: const TextStyle(fontSize: 13)),
                ),
            ]);
          },
        ),
      ),
    );

enum _PinState { off, open, closed, fighting }

/// La spilla della Gilda: rosa dei venti (nel colore del giocatore) con il cristallo che pulsa quando una lotta risuona.
/// Spenta: cristallo opaco. Scommesse aperte: battito veloce (1 s), con il numero di lotte se più di una.
/// Scommesse chiuse: battito lento (2,5 s). Fine lotta: un lampo. Combatti tu: cristallo acceso fisso.
/// Toccandola si apre la lavagna della Gilda. La rosa dei venti ha il colore identificativo scelto dal giocatore.
class GuildPin extends StatelessWidget {
  final double size;
  const GuildPin({super.key, this.size = 34});

  @override
  Widget build(BuildContext context) {
    final s = context.read<Session>();
    final uid = s.userName!;
    final pk = s.pokemonId;
    if (pk == null) return _pin(context, uid, s.color);
    // colore dal vivo: se lo cambi nelle impostazioni la spilla si aggiorna subito
    return StreamBuilder<Map<String, dynamic>?>(
      stream: AbilityService.watchPokemon(uid, pk),
      builder: (context, snap) => _pin(context, uid, Session.parseColor(snap.data?['Color']) ?? s.color),
    );
  }

  Widget _pin(BuildContext context, String uid, Color color) {
    return StreamBuilder<String?>(
      stream: ItemService.watchActualParty(uid),
      builder: (context, ps) {
        final party = ps.data;
        if (party == null) return const SizedBox.shrink();
        return StreamBuilder<Map<String, dynamic>?>(
          // titoli: quando qualcuno ne completa uno la spilla risuona (un lampo) per tutti
          stream: PartyService.watchParty(party),
          builder: (context, pSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            // voto di una prova in corso: la spilla pulsa come con le scommesse aperte (prove-voto-timer.md 1.6)
            stream: TableService.watchLocalsRequests(party),
            builder: (context, vSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: ResonanceService.watch(party),
            builder: (context, snap) {
              final voting = (vSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                  .any((d) => voteOpen(d.data(), DateTime.now()));
              final te = pSnap.data?['titleEvent'];
              final titleKey = te is Map ? 'title:${te['uid']}:${te['count']}' : null;
              // all'alba esce la Gazzetta: un lampo bianco
              final gz = pSnap.data?['gazetteEvent'];
              final dawnKey = gz is Map ? 'gazette:${gz['day']}' : null;
              // Consiglio della Gilda: durante il voto la spilla pulsa in ambra
              final council = kTableMode && pSnap.data?['councilOpen'] != null;
              final ap = pSnap.data?['appelloEvent'];
              final appelloKey = ap is Map ? 'appello:${ap['round']}' : null;
              final docs = snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
              final live = [
                for (final d in docs)
                  if (d.data()['settled'] != true) d.data()
              ];
              bool mineIn(Map d) => (d['a'] as Map?)?['uid'] == uid || (d['b'] as Map?)?['uid'] == uid;
              final state = live.any(mineIn)
                  ? _PinState.fighting
                  : live.any((d) => d['open'] == true) || voting || council
                      ? _PinState.open
                      : live.isNotEmpty
                          ? _PinState.closed
                          : _PinState.off;
              // l'ultima lotta finita: un lampo quando cambia
              final lastEnded = [
                for (final d in docs)
                  if (d.data()['settled'] == true) d.id
              ].firstOrNull;
              final flash = [
                if (lastEnded != null) lastEnded,
                if (titleKey != null) titleKey,
                if (appelloKey != null) appelloKey,
              ].join('|');
              return GestureDetector(
                onTap: () => showGuildBoard(context, party),
                child: Tooltip(
                  message: 'La spilla della Gilda',
                  child: _AnimatedPin(
                      state: state,
                      count: live.length + (voting ? 1 : 0),
                      size: size,
                      flashKey: flash.isEmpty ? null : flash,
                      dawnKey: dawnKey,
                      amber: council && !live.any(mineIn),
                      color: color),
                ),
              );
            },
          ),
          ),
        );
      },
    );
  }
}

class _AnimatedPin extends StatefulWidget {
  final _PinState state;
  final int count;
  final double size;
  final String? flashKey;
  final String? dawnKey; // la Gazzetta del mattino: lampo bianco
  final bool amber; // Consiglio della Gilda: voto aperto, il cristallo pulsa in ambra
  final Color color; // colore della rosa dei venti (quello scelto dal giocatore)
  const _AnimatedPin(
      {required this.state,
      required this.count,
      required this.size,
      this.flashKey,
      this.dawnKey,
      this.amber = false,
      this.color = _brass});
  @override
  State<_AnimatedPin> createState() => _AnimatedPinState();
}

class _AnimatedPinState extends State<_AnimatedPin> with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this);
  late final AnimationController _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late final AnimationController _dawn = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  String? _seenFlash, _seenDawn;
  bool _first = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _apply();
  }

  @override
  void didUpdateWidget(_AnimatedPin old) {
    super.didUpdateWidget(old);
    if (widget.flashKey != null && widget.flashKey != _seenFlash) {
      if (!_first) _flash.forward(from: 0);
      _seenFlash = widget.flashKey;
    }
    if (widget.dawnKey != null && widget.dawnKey != _seenDawn) {
      if (!_first) _dawn.forward(from: 0);
      _seenDawn = widget.dawnKey;
    }
    _apply();
  }

  void _apply() {
    if (_first) {
      _seenFlash = widget.flashKey;
      _seenDawn = widget.dawnKey;
      _first = false;
    }
    final still = MediaQuery.of(context).disableAnimations;
    final period = switch (widget.state) {
      _PinState.open => const Duration(milliseconds: 1000),
      _PinState.closed => const Duration(milliseconds: 2500),
      _ => null,
    };
    if (period == null || still) {
      _pulse.stop();
      _pulse.value = widget.state == _PinState.off ? 0 : 1;
    } else if (_pulse.duration != period || !_pulse.isAnimating) {
      _pulse.duration = period ~/ 2;
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    _flash.dispose();
    _dawn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return AnimatedBuilder(
      animation: Listenable.merge([_pulse, _flash, _dawn]),
      builder: (context, _) {
        final flash = _flash.isAnimating ? (1 - (_flash.value - 0.3).abs() / 0.7).clamp(0.0, 1.0) : 0.0;
        final weak = widget.state == _PinState.closed;
        final level = switch (widget.state) {
          _PinState.off => 0.0,
          _PinState.fighting => 1.0,
          _ => (weak ? 0.35 : 0.5) + (weak ? 0.35 : 0.5) * _pulse.value,
        };
        final glow = (level + flash).clamp(0.0, 1.0);
        final dawn = _dawn.isAnimating ? (1 - (_dawn.value - 0.3).abs() / 0.7).clamp(0.0, 1.0) : 0.0;
        final core = widget.amber ? kCouncilColors.last : kResonanceCore;
        final halo = widget.amber ? kCouncilColors.first : kResonanceGlow;
        final crystal = Color.lerp(Color.lerp(const Color(0xFF9DB3BF), core, glow)!, Colors.white, dawn)!;
        return SizedBox(
          width: s,
          height: s,
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            // alone sfocato attorno al cristallo
            Container(
              width: s * 0.5,
              height: s * 0.5,
              decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                if (glow > 0)
                  BoxShadow(
                      color: halo.withOpacity(0.75 * glow),
                      blurRadius: 4 + 12 * glow,
                      spreadRadius: 1 + 4 * glow),
              ]),
            ),
            Image.asset('assets/images/icons/spilla.png',
                width: s, height: s, color: widget.color, colorBlendMode: BlendMode.srcIn),
            Image.asset('assets/images/icons/spilla_cristallo.png',
                width: s * 0.62, height: s * 0.62, color: crystal, colorBlendMode: BlendMode.srcIn),
            if (widget.count > 1)
              Positioned(
                right: -4,
                top: -4,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(color: kResonanceGlow, shape: BoxShape.circle),
                  child: Text('${widget.count}',
                      style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800)),
                ),
              ),
          ]),
        );
      },
    );
  }
}


/// In cima alla lavagna: "La Gazzetta di oggi" (al tavolo, quando è uscita).
class _GazetteButton extends StatelessWidget {
  final String party;
  const _GazetteButton({required this.party});

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: TableService.watchState(party),
        builder: (context, snap) {
          final st = snap.data;
          if (!kTableMode || st?['started'] != true) return const SizedBox.shrink();
          final day = dayOf(st!['round'] is num ? (st['round'] as num).toInt() : 1);
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: DropButton(
              label: 'La Gazzetta di oggi · Giorno $day',
              leading: Image.asset('assets/images/icons/gazzetta.png', width: 26, height: 26),
              colors: kGazetteColors,
              height: 46,
              onTap: () => showGazette(context, party, context.read<Session>().userName!, day),
            ),
          );
        },
      );
}

/// Sotto la Gazzetta: il Consiglio della Gilda di oggi (al tavolo, se si è riunito): il voto o l'esito.
class _CouncilButton extends StatelessWidget {
  final String party;
  const _CouncilButton({required this.party});

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: TableService.watchState(party),
        builder: (context, snap) {
          final st = snap.data;
          if (!kTableMode || st?['started'] != true) return const SizedBox.shrink();
          final day = dayOf(st!['round'] is num ? (st['round'] as num).toInt() : 1);
          return StreamBuilder<Map<String, dynamic>?>(
            stream: CouncilService.watchDay(party, day),
            builder: (context, cSnap) {
              final c = cSnap.data;
              if (c == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: DropButton(
                  label: c['closed'] == true ? 'Il Consiglio di oggi' : 'Consiglio della Gilda · vota',
                  icon: Icons.how_to_vote,
                  colors: kCouncilColors,
                  height: 46,
                  onTap: () => showCouncil(context, party, context.read<Session>().userName!, day),
                ),
              );
            },
          );
        },
      );
}
