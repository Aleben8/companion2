import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../abilities.dart';
import '../items.dart';
import '../mode.dart';
import '../screens/inventory_screen.dart' show ItemImage;
import '../services/battle_service.dart';
import '../services/item_service.dart';
import '../services/session.dart';
import '../services/table_service.dart';
import '../services/tournament_service.dart';
import '../table/pause.dart';
import '../table/tournament.dart';
import '../theme.dart';
import 'common.dart';
import 'drop.dart';
import 'game_popups.dart';

/// Torneo (torneo-app.md 6): la scheda Tavolo durante un Torneo, il podio e chi apre la lotta da sola.

/// Si sta giocando un Torneo? (lo aggiorna [TournamentWatcher]): nasconde quello che è dell'Avventura.
final ValueNotifier<bool> kTournamentOn = ValueNotifier(false);

/// Mostra [child] solo fuori dal Torneo.
class AdventureOnly extends StatelessWidget {
  final Widget child;
  final Widget instead;
  const AdventureOnly({super.key, required this.child, this.instead = const SizedBox.shrink()});
  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<bool>(valueListenable: kTournamentOn, builder: (_, on, __) => on ? instead : child);
}

int _i(dynamic v) => v is num ? v.toInt() : 0;
String _err(Object e) => '$e'.replaceFirst('Exception: ', '');
String _who(String? uid, String me) => uid == me ? 'Tu' : '$uid';

/// Chi sta dall'altra parte: il giocatore o il capopalestra.
String tourSide(Map m, String key, String me) =>
    m[key] is String ? _who(m[key] as String, me) : 'Capopalestra di tipo ${m['npc']}';

/// "Incontro 2 di 3" o "Finale".
String tourRoundLabel(int round) => round > kTourRounds ? 'Finale' : 'Incontro $round di $kTourRounds';

/// "Mancano 2 lotte" (vuoto se sono finite).
String missingFights(Map<String, dynamic> t) {
  final n = currentMatches(t).where((m) => !matchDone(m)).length;
  return n == 0 ? '' : (n == 1 ? 'Manca 1 lotta' : 'Mancano $n lotte');
}

/// Il risultato di una lotta del tabellone.
String matchResult(Map m, String me) {
  if (matchDone(m)) {
    final w = m['winner'];
    final pct = '(${_i(m['hpPct'])}% PS)';
    if (w == me) return 'Vinci tu $pct';
    return 'Vince ${w == kTourNpc ? 'il capopalestra' : w} $pct';
  }
  if (m['battleId'] != null) return 'In corso';
  final ready = humansOf(m).where((u) => (m['ready'] as Map?)?[u] == true).length;
  return ready == 0 ? 'Da cominciare' : 'In attesa';
}

/// Il podio, uguale nel popup e nella scheda Tavolo.
class TourPodium extends StatelessWidget {
  final Map<String, dynamic> t;
  final String me;
  const TourPodium({super.key, required this.t, required this.me});

  @override
  Widget build(BuildContext context) {
    final podium = [for (final u in (t['podium'] as List? ?? const [])) '$u'];
    final winner = podium.firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (winner != null)
        Text(winner == me ? 'Hai vinto il torneo!' : 'Ha vinto $winner', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
      const SizedBox(height: 10),
      for (final (i, u) in podium.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            '${i < 3 ? const ['🥇', '🥈', '🥉'][i] : '${i + 1}.'} ${_who(u, me)} · ${_wins(tourPlayer(t, u))}'
            '${(t['predictions'] as Map?)?[u] == winner && winner != null ? ' · pronostico giusto' : ''}',
            style: TextStyle(fontWeight: i < 3 ? FontWeight.w800 : FontWeight.w500, fontSize: i < 3 ? 16 : 14),
          ),
        ),
    ]);
  }
}

String _wins(Map p) => '${_i(p['wins'])} ${_i(p['wins']) == 1 ? 'vittoria' : 'vittorie'}';

/// La scheda Tavolo del Torneo: la tua lotta, il tabellone e gli strumenti del Master.
class TournamentView extends StatefulWidget {
  final String party, me;
  final bool master;
  final ValueChanged<String> onBattle;
  final VoidCallback onNewGame;
  const TournamentView(
      {super.key, required this.party, required this.me, required this.master, required this.onBattle, required this.onNewGame});
  @override
  State<TournamentView> createState() => _TournamentViewState();
}

class _TournamentViewState extends State<TournamentView> {
  bool _busy = false;
  String? _abilityFor; // la lotta per cui l'abilità "prima della lotta" è stata accesa
  Timer? _heal;
  Map<String, dynamic>? _last;

  @override
  void initState() {
    super.initState();
    // il Master rimette sul tabellone le lotte finite con l'app chiusa a metà: altrimenti l'incontro non si chiude
    _heal = Timer.periodic(const Duration(seconds: 20), (_) {
        final t = _last;
        if (widget.master && t != null && t['status'] != 'done') {
          TournamentService.heal(widget.party, t).catchError((Object e) => debugPrint('torneo: $e'));
        }
      });
  }

  @override
  void dispose() {
    _heal?.cancel();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f, {String? ok}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      if (ok != null && mounted) snack(context, ok);
    } catch (e) {
      if (mounted) snack(context, _err(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<bool> _confirm(String title, String text, String ok) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
          ],
        ),
      ) ==
      true;

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: TournamentService.watch(widget.party),
        builder: (context, snap) {
          final t = snap.data;
          _last = t;
          if (t == null) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
          final done = t['status'] == 'done';
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (done)
              DropCard(colors: Pal.gold, label: 'Podio', labelOnTop: true, child: TourPodium(t: t, me: widget.me))
            else
              _mine(t),
            if (t['status'] == 'final') _prediction(t),
            const SectionTitle('Tabellone'),
            _ranking(t),
            for (var r = _i(t['round']); r >= 1; r--) _round(t, r),
            if (widget.master) ...[const SectionTitle('Master'), _masterTools(t, done)],
          ]);
        },
      );

  // ---- la tua lotta

  Widget _mine(Map<String, dynamic> t) {
    final me = widget.me;
    final joined = (t['players'] as Map).containsKey(me);
    final p = tourPlayer(t, me);
    final i = myMatchIndex(t, me);
    final m = i < 0 ? null : tourMatches(t)[i];
    final missing = missingFights(t);
    final children = <Widget>[
      Text(tourRoundLabel(_i(t['round'])), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
      const SizedBox(height: 6),
    ];
    Text sub(String s) => Text(s, style: TextStyle(color: Pal.sub, fontSize: 13));
    if (m == null) {
      children.add(Text(p['left'] == true
          ? 'Hai lasciato il torneo. Il Master può farti rientrare dal prossimo incontro.'
          : t['status'] == 'final'
              ? 'Non sei in finale: guarda il tabellone.'
              : !joined && isSoloTour(t)
                  ? 'È un torneo in solitario: puoi guardare il tabellone.'
              : joined || _i(t['round']) < kTourRounds
                  ? 'Entri dal prossimo incontro.'
                  : 'Gli incontri sono finiti: guarda il tabellone.'));
      if (missing.isNotEmpty) children.add(sub(missing));
    } else {
      final opp = m['a'] == me ? tourSide(m, 'b', me) : tourSide(m, 'a', me);
      children.add(Text('Contro $opp', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)));
      if (tourCpu(t, opponentIn(m, me)) case final c?) children.add(sub('${c['pokemon']}, tipo ${c['typePrim']}'));
      if (matchDone(m)) {
        children.add(Text(matchResult(m, me)));
        children.add(sub(missing.isEmpty
            ? isSoloTour(t)
                ? 'Quando vuoi premi "${_i(t['round']) >= kTourRounds ? 'Vai alla finale' : 'Prossimo incontro'}" qui sotto.'
                : 'Tutte le lotte sono finite: il Master fa partire ${_i(t['round']) >= kTourRounds ? 'la finale' : 'il prossimo incontro'}.'
            : missing));
      } else if (m['battleId'] != null) {
        children.add(const SizedBox(height: 10));
        children.add(DropButton(
          label: 'Torna alla lotta',
          icon: Icons.sports_mma,
          colors: typeColors('Lotta'),
          onTap: () => widget.onBattle(m['battleId'] as String),
        ));
      } else {
        children.addAll(_prepare(t, m, p, i));
      }
    }
    return DropCard(
      colors: typeColors('Lotta'),
      label: 'La tua lotta',
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }

  List<Widget> _prepare(Map<String, dynamic> t, Map<String, dynamic> m, Map<String, dynamic> p, int i) {
    final me = widget.me;
    final items = (p['items'] as Map?) ?? const {};
    final ab = tourAbilityOf('${context.read<Session>().pokemon?['PkmTypePrim'] ?? ''}');
    final used = p['abilityUsed'] == true;
    final def = abilityDef(ab.$1);
    final ready = (m['ready'] as Map?)?[me] == true;
    final other = opponentIn(m, me);
    final otherReady = other != null && (m['ready'] as Map?)?[other] == true;
    final status = p['status'] as Map?;
    final id = '${t['id']}:$i';
    final before = ab.$2 == TourAbilityWhen.before && !used;
    return [
      const SizedBox(height: 10),
      const Text('I tuoi strumenti', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final it in kTourBag.keys)
          Opacity(
            opacity: _i(items[it.name]) > 0 ? 1 : 0.4,
            child: InfoChip('${itemDef(it).name} ×${_i(items[it.name])}',
                color: itemDef(it).colors.first, leading: ItemImage(itemDef(it), size: 18)),
          ),
      ]),
      const SizedBox(height: 10),
      Text(
        'Abilità: ${def?.name ?? ab.$1} · ${ab.$2 == TourAbilityWhen.always ? 'sempre attiva' : used ? 'già usata' : 'pronta'}',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      Text(tourAbilityText(ab.$1), style: TextStyle(color: Pal.sub, fontSize: 13)),
      if (ab.$2 == TourAbilityWhen.during && !used)
        Text('Si usa in lotta al posto della mossa, una volta in tutto il torneo.', style: TextStyle(color: Pal.sub, fontSize: 13)),
      if (before && !ready)
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Usala in questa lotta', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Una volta sola in tutto il torneo. L’avversario la vede quando la lotta comincia.'),
            value: _abilityFor == id,
            onChanged: _busy ? null : (v) => setState(() => _abilityFor = v ? id : null),
          ),
        ),
      if (ready && (m['pre'] as Map?)?[me] == true)
        Text('La usi in questa lotta', style: TextStyle(color: Pal.sub, fontSize: 13, fontWeight: FontWeight.w700)),
      if (status != null) ...[
        const SizedBox(height: 8),
        Text(
          'Status: ${BattleService.statusLabel(Map<String, dynamic>.from(status))}'
          '${_i(status['remaining_turns']) > 0 ? ' (ancora ${_i(status['remaining_turns'])} ${_i(status['remaining_turns']) == 1 ? 'turno' : 'turni'})' : ''}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ],
      const SizedBox(height: 8),
      Text('Cominci con PS ed energie al massimo.', style: TextStyle(color: Pal.sub, fontSize: 13)),
      const SizedBox(height: 10),
      if (ready)
        Text('Sei pronto: aspetti $other', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800))
      else ...[
        if (otherReady)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('$other è pronto', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        DropButton(
          label: 'Sono pronto',
          icon: Icons.check_circle_outline,
          colors: typeColors('Lotta'),
          busy: _busy,
          // la lotta la apre TournamentWatcher, appena il tabellone dice che è partita
          onTap: () => _run(() => TournamentService.ready(widget.party, me, ability: before && _abilityFor == id)),
        ),
      ],
    ];
  }

  // ---- pronostico

  Widget _prediction(Map<String, dynamic> t) {
    final f = currentMatches(t).firstOrNull;
    if (f == null || !(t['players'] as Map).containsKey(widget.me) || tourPlayer(t, widget.me)['left'] == true) {
      return const SizedBox.shrink();
    }
    if (fightersOf(f).contains(widget.me)) return const SizedBox.shrink();
    final mine = (t['predictions'] as Map?)?[widget.me];
    final open = f['battleId'] == null && !matchDone(f);
    return DropCard(
      colors: Pal.gold,
      label: 'Pronostico',
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(open
            ? 'Chi vincerà la finale? Se indovini hai una vittoria in più, solo per il terzo posto.'
            : mine == null
                ? 'La finale è cominciata: non hai fatto il pronostico.'
                : 'Hai detto che vince $mine.'),
        if (open)
          for (final u in fightersOf(f))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: DropButton(
                label: mine == u ? '$u (la tua scelta)' : u,
                icon: mine == u ? Icons.check : null,
                colors: mine == u ? Pal.gold : Pal.neutral,
                height: 44,
                onTap: _busy ? null : () => _run(() => TournamentService.predict(widget.party, widget.me, u)),
              ),
            ),
      ]),
    );
  }

  // ---- tabellone

  Widget _ranking(Map<String, dynamic> t) => DropCard(
        colors: Pal.gold,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, u) in tourRanking(t).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 28, child: Text('${i + 1}.', style: TextStyle(color: Pal.sub))),
                Expanded(
                  child: Text('${_who(u, widget.me)}${tourPlayer(t, u)['left'] == true ? ' (andato via)' : ''}',
                      style: TextStyle(fontWeight: u == widget.me ? FontWeight.w800 : FontWeight.w600)),
                ),
                Text(_wins(tourPlayer(t, u)), style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
        ]),
      );

  Widget _round(Map<String, dynamic> t, int r) {
    final ms = [for (final m in tourMatches(t)) if (_i(m['round']) == r) m];
    if (ms.isEmpty) return const SizedBox.shrink();
    return DropCard(
      colors: Pal.neutral,
      label: tourRoundLabel(r),
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final m in ms)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${tourSide(m, 'a', widget.me)} contro ${tourSide(m, 'b', widget.me)}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Row(children: [
                if (!matchDone(m) && m['battleId'] != null)
                  const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.sports_mma, size: 14, color: Color(0xFFC0563A))),
                Text(matchResult(m, widget.me), style: TextStyle(color: Pal.sub, fontSize: 13)),
              ]),
            ]),
          ),
      ]),
    );
  }

  // ---- Master

  Widget _masterTools(Map<String, dynamic> t, bool done) {
    final canNext = t['status'] == 'round' && roundDone(t);
    final toFinal = _i(t['round']) >= kTourRounds;
    return DropCard(
      colors: const [Pal.accent, Color(0xFF9C7BE0)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!done) ...[
          if (t['status'] == 'round') ...[
            DropButton(
              label: toFinal ? 'Vai alla finale' : 'Prossimo incontro',
              icon: Icons.skip_next,
              busy: _busy,
              onTap: canNext ? () => _run(() => TournamentService.nextRound(widget.party)) : null,
            ),
            if (!canNext)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(missingFights(t), textAlign: TextAlign.center, style: TextStyle(color: Pal.sub, fontSize: 13)),
              ),
            const SizedBox(height: 10),
          ],
          if (t['status'] == 'final' && currentMatches(t).any((m) => cpuOnly(m) && !matchDone(m))) ...[
            DropButton(
              label: 'Fai giocare la finale',
              icon: Icons.sports_mma,
              busy: _busy,
              onTap: () => _run(() => TournamentService.playCpuFinal(widget.party)),
            ),
            const SizedBox(height: 10),
          ],
          if (!isSoloTour(t)) ...[
          DropButton(
              label: 'Togli un giocatore',
              icon: Icons.person_remove_outlined,
              colors: Pal.neutral,
              height: 44,
              onTap: _busy ? null : () => _players(t)),
          const SizedBox(height: 10),
          ],
          DropButton(
            label: 'Fine partita',
            icon: Icons.emoji_events,
            colors: Pal.gold,
            height: 44,
            onTap: _busy
                ? null
                : () async {
                    if (await _confirm('Fine partita', 'Il torneo si chiude adesso, con la classifica di questo momento.',
                        'Chiudi il torneo')) {
                      await _run(() => TournamentService.finish(widget.party));
                    }
                  },
          ),
          const SizedBox(height: 10),
        ],
        DropButton(
          label: 'Nuova partita',
          icon: Icons.rocket_launch,
          colors: done ? const [Pal.accent, Color(0xFF9C7BE0)] : Pal.neutral,
          height: 44,
          onTap: _busy ? null : widget.onNewGame,
        ),
      ]),
    );
  }

  Future<void> _players(Map<String, dynamic> t) async {
    final uids = [for (final u in (t['players'] as Map).keys) '$u']..sort();
    final pick = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Togli un giocatore'),
        children: [
          for (final u in uids)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, u),
              child: Text(tourPlayer(t, u)['left'] == true ? '$u · fallo rientrare' : u),
            ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    if (tourPlayer(t, pick)['left'] == true) {
      await _run(() => TournamentService.comeBack(widget.party, pick), ok: '$pick rientra dal prossimo incontro');
      return;
    }
    if (await _confirm(
        'Togli $pick',
        'Se la sua lotta non è finita vince l’avversario con il $kTourWalkoverPct% dei PS. Se è in finale e la finale non è '
            'cominciata, il suo posto lo prende il terzo.',
        'Togli')) {
      await _run(() => TournamentService.remove(widget.party, pick), ok: '$pick non è più nel torneo');
    }
  }
}

/// La borsa durante il Torneo: quella dell'Avventura resta chiusa.
class TourBagNote extends StatelessWidget {
  const TourBagNote({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(30),
        child: Text(
          'Nel Torneo usi la borsa del torneo: la trovi nella scheda Tavolo. Quella dell’Avventura resta com’è.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Pal.sub, height: 1.4),
        ),
      );
}

/// Nella home: apre da sola la tua lotta quando comincia (e riaprendo la app), la fa partire se il telefono
/// dell'avversario si è chiuso, mette sul tabellone i risultati rimasti indietro, mostra il podio.
class TournamentWatcher extends StatefulWidget {
  final String me;
  final ValueChanged<String> onBattle;
  const TournamentWatcher({super.key, required this.me, required this.onBattle});
  @override
  State<TournamentWatcher> createState() => _TournamentWatcherState();
}

class _TournamentWatcherState extends State<TournamentWatcher> {
  StreamSubscription? _user, _state, _tour;
  final Set<String> _opened = {}; // lotte già aperte da sole
  String? _party;
  bool _wasPaused = false; // finita la pausa parte la lotta di chi era già pronto

  @override
  void initState() {
    super.initState();
    if (!kTableMode) return;
    _user = ItemService.watchUserFields(widget.me, const ['actualParty']).listen((u) {
      final p = u['actualParty'];
      final party = p is String && p.isNotEmpty ? p : null;
      if (party == _party) return;
      _party = party;
      _state?.cancel();
      _stopTour();
      if (party != null) _state = TableService.watchState(party).listen(_onState);
    });
  }

  void _stopTour() {
    _tour?.cancel();
    _tour = null;
    _set(false);
  }

  void _set(bool on) => WidgetsBinding.instance.addPostFrameCallback((_) => kTournamentOn.value = on);

  void _onState(Map<String, dynamic>? st) {
    final party = _party;
    if (party == null || !isTournament(st)) return _stopTour();
    if (_wasPaused && !isPaused(st)) {
      TournamentService.startReady(party, widget.me).then<void>((_) {}, onError: (Object e) => debugPrint('torneo: $e'));
    }
    _wasPaused = isPaused(st);
    TableClock.state = st; // il manuale e gli altri controlli sanno che è un Torneo anche fuori dalla scheda Tavolo
    _set(true);
    _tour ??= TournamentService.watch(party).listen((t) => _onTour(party, t));
  }

  void _onTour(String party, Map<String, dynamic>? t) {
    if (t == null || !mounted) return;
    if (t['status'] == 'done') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showGamePopup(context,
            key: 'podio:${t['id']}',
            title: 'Fine del torneo',
            colors: Pal.gold,
            content: (context, close) => TourPodium(t: t, me: widget.me));
      });
      return;
    }
    final i = myMatchIndex(t, widget.me);
    if (i < 0) return;
    final m = tourMatches(t)[i];
    if (matchDone(m)) return;
    final id = m['battleId'];
    if (id is String) {
      if (_opened.add(id)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onBattle(id);
        });
      }
      // se era già finita (app chiusa sull'ultimo turno) il risultato va sul tabellone
      TournamentService.recordBattle(party, id).catchError((Object e) => debugPrint('torneo: $e'));
    } else if (allReady(m)) {
      TournamentService.startReady(party, widget.me).then<void>((_) {}, onError: (Object e) => debugPrint('torneo: $e'));
    }
  }

  @override
  void dispose() {
    _user?.cancel();
    _state?.cancel();
    _tour?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
