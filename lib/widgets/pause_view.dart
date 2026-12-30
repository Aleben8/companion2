import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../mode.dart';
import '../screens/battle_tab.dart' show kActiveBattle;
import '../services/battle_service.dart';
import '../services/council_service.dart';
import '../services/item_service.dart';
import '../services/mode_service.dart';
import '../services/party_service.dart';
import '../services/pause_service.dart';
import '../services/session.dart';
import '../services/table_service.dart';
import '../services/tournament_service.dart';
import '../table/pause.dart';
import '../table/tournament.dart';
import '../theme.dart';
import 'common.dart';
import 'drop.dart';
import 'popup_queue.dart';
import 'tournament_view.dart' show kTournamentOn;
import 'wild_popup.dart' show kWildDeadline;

/// Pausa, cambio giocatore, presenza e assenti: le schermate (pausa-cambio-giocatore.md).

final GlobalKey<NavigatorState> rootNavigator = GlobalKey<NavigatorState>();

/// A chi si sta passando il telefono: finché non preme "Sono Marco" lo schermo è coperto.
final ValueNotifier<String?> kPassingTo = ValueNotifier(null);

/// I giocatori usati su questo telefono in questo party.
final ValueNotifier<List<String>> kPhonePlayers = ValueNotifier(const []);

const _pauseColors = [Color(0xFF5B6C8F), Color(0xFF8FA3C8)];

String _err(Object e) => '$e'.replaceFirst('Exception: ', '');

/// Pulisce quello che il giocatore di prima ha lasciato in memoria: schermate, popup in fila o aperti, avvisi.
void clearPlayerMemory(BuildContext context) {
  rootNavigator.currentState?.popUntil((r) => r.isFirst);
  PopupQueue.instance.reset();
  kActiveBattle.value = null;
  kWildDeadline.value = null;
  kTournamentOn.value = false;
  ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
}

/// Sta sopra a tutta la app: la schermata della pausa, quella coperta del cambio giocatore e "Tocca a Marco".
/// Dice anche al party chi è collegato.
class PauseLayer extends StatefulWidget {
  final Widget child;
  const PauseLayer({super.key, required this.child});
  @override
  State<PauseLayer> createState() => _PauseLayerState();
}

class _PauseLayerState extends State<PauseLayer> with WidgetsBindingObserver {
  Timer? _beat;
  String? _me, _party;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _beat = Timer.periodic(const Duration(seconds: kSeenEverySeconds), (_) => _touch());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _beat?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _touch();
  }

  void _touch() {
    final me = _me, party = _party;
    if (me == null || party == null || !kTableMode) return;
    PauseService.touch(party, {me, ...kPhonePlayers.value});
  }

  /// Giocatore o party nuovo: si ricorda su questo telefono e si dice che è collegato.
  Future<void> _bind(String? me, String? party) async {
    if (me == _me && party == _party) return;
    _me = me;
    _party = party;
    if (me == null || party == null) {
      kPhonePlayers.value = const [];
      return;
    }
    final l = await Session.rememberOnPhone(party, me);
    if (_me != me || _party != party) return;
    kPhonePlayers.value = l;
    _touch();
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<Session>().userName;
    final modes = context.watch<ModeService>();
    final party = me == null ? null : modes.party;
    final table = modes.mode == kModeTable;
    WidgetsBinding.instance.addPostFrameCallback((_) => _bind(me, table ? party : null));
    return Stack(children: [
      widget.child,
      if (me != null && party != null && table)
        Positioned.fill(
          child: StreamBuilder<Map<String, dynamic>?>(
            stream: TableService.watchState(party),
            builder: (context, snap) => ValueListenableBuilder<String?>(
              valueListenable: kPassingTo,
              builder: (context, to, _) {
                final st = snap.data;
                if (to != null) return _own(ValueKey('to:$to'), (_) => PassPhoneScreen(to: to));
                if (isPaused(st)) return _own(const ValueKey('pausa'), (_) => PauseScreen(party: party, me: me));
                return Align(alignment: Alignment.bottomLeft, child: _TurnOfOther(party: party, me: me, st: st));
              },
            ),
          ),
        ),
    ]);
  }

  /// Un Navigator suo: i dialoghi della pausa si aprono sopra la pausa, non sotto.
  Widget _own(Key key, WidgetBuilder page) => Navigator(
        key: key,
        onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (context, _, __) => page(context), transitionDuration: Duration.zero),
      );
}

/// "Partita in pausa": chi l'ha messa, chi è collegato, e cosa si può fare.
class PauseScreen extends StatelessWidget {
  final String party, me;
  const PauseScreen({super.key, required this.party, required this.me});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(20), children: [
                const Icon(Icons.pause_circle_outline, size: 72, color: Color(0xFF5B6C8F)), // icona provvisoria
                const SizedBox(height: 8),
                const Text('Partita in pausa',
                    textAlign: TextAlign.center, style: TextStyle(fontFamily: 'BerkshireSwash', fontSize: 32)),
                StreamBuilder<Map<String, dynamic>?>(
                  stream: TableService.watchState(party),
                  builder: (context, snap) {
                    final by = (snap.data?['paused'] as Map?)?['by'];
                    return Text(
                        by == null
                            ? 'È rimasto un solo giocatore'
                            : by == me
                                ? 'L’hai messa tu'
                                : 'L’ha messa $by',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Pal.sub));
                  },
                ),
                const SizedBox(height: 16),
                AwayCards(me: me, party: party),
                DropButton(
                  label: 'Riprendi',
                  icon: Icons.play_arrow,
                  onTap: () async {
                    try {
                      await PauseService.resume(party);
                    } catch (e) {
                      if (context.mounted) snack(context, _err(e), error: true);
                    }
                  },
                ),
                const SizedBox(height: 10),
                DropButton(
                    label: 'Cambia giocatore',
                    icon: Icons.switch_account_outlined,
                    colors: _pauseColors,
                    height: 46,
                    onTap: () => pickPlayer(context, party, me)),
                const SectionTitle('Giocatori'),
                PlayersPanel(party: party, me: me),
              ]),
            ),
          ),
        ),
      );
}

/// La schermata coperta: nessun dato finché il giocatore non dice di essere lui.
class PassPhoneScreen extends StatefulWidget {
  final String to;
  const PassPhoneScreen({super.key, required this.to});
  @override
  State<PassPhoneScreen> createState() => _PassPhoneScreenState();
}

class _PassPhoneScreenState extends State<PassPhoneScreen> {
  bool _busy = false;

  Future<void> _enter() async {
    setState(() => _busy = true);
    final session = context.read<Session>();
    try {
      clearPlayerMemory(context);
      await session.switchTo(widget.to);
      // un frame: sotto la copertura c'è già la Home nuova
      await WidgetsBinding.instance.endOfFrame;
      kPassingTo.value = null;
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      snack(context, _err(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.phonelink_lock, size: 72, color: Color(0xFF5B6C8F)), // icona provvisoria
                  const SizedBox(height: 16),
                  Text('Passa il telefono a ${widget.to}',
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 24),
                  DropButton(label: 'Sono ${widget.to}', icon: Icons.check, busy: _busy, onTap: _busy ? null : _enter),
                  const SizedBox(height: 8),
                  TextButton(onPressed: _busy ? null : () => kPassingTo.value = null, child: const Text('Annulla')),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// Sceglie a chi passare il telefono: prima chi ha già giocato qui, poi gli altri del party.
Future<void> pickPlayer(BuildContext context, String party, String me) async {
  final all = [for (final d in (await PartyService.players(party).get()).docs) d.id];
  final here = [for (final u in await Session.phonePlayers(party)) if (all.contains(u) && u != me) u];
  final others = [for (final u in all) if (u != me && !here.contains(u)) u]..sort();
  if (!context.mounted) return;
  final to = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => SimpleDialog(
        title: const Text('Cambia giocatore'),
        children: [
          if (here.isEmpty && others.isEmpty)
            const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: Text('Nel party ci sei solo tu')),
          for (final u in here)
            ListTile(
              leading: const Icon(Icons.smartphone),
              title: Text(u, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: const Text('Ha già giocato su questo telefono'),
              trailing: IconButton(
                tooltip: 'Togli da questo telefono',
                icon: const Icon(Icons.close),
                onPressed: () async {
                  kPhonePlayers.value = await Session.forgetOnPhone(party, u);
                  set(() {
                    here.remove(u);
                    others.add(u);
                  });
                },
              ),
              onTap: () => Navigator.pop(ctx, u),
            ),
          for (final u in others) ListTile(leading: const Icon(Icons.person_outline), title: Text(u), onTap: () => Navigator.pop(ctx, u)),
        ],
      ),
    ),
  );
  if (to != null) kPassingTo.value = to;
}

/// I giocatori del party: chi è collegato, chi è il Master, chi è assente. Il Master segna gli assenti e cede il ruolo.
class PlayersPanel extends StatelessWidget {
  final String party, me;
  final bool cede; // "Cedi il ruolo di Master" (nelle impostazioni)
  const PlayersPanel({super.key, required this.party, required this.me, this.cede = false});

  Future<void> _do(BuildContext context, Future<void> Function() f, {String? title, String? text, String? ok}) async {
    if (title != null) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text!),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok!)),
          ],
        ),
      );
      if (go != true || !context.mounted) return;
    }
    try {
      await f();
    } catch (e) {
      if (context.mounted) snack(context, _err(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: PartyService.watchPlayers(party),
        builder: (context, snap) {
          final docs = snap.data?.docs ?? const [];
          final by = {for (final d in docs) d.id: d.data()};
          final now = PauseService.seenOf(by[me]);
          final master = by[me]?['isMaster'] == true;
          return Material(
            type: MaterialType.transparency,
            child: Column(children: [
              for (final e in by.entries)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.circle,
                      size: 14,
                      color: e.value['absent'] == true
                          ? const Color(0xFF9AA0A8)
                          : e.key == me || isConnected(PauseService.seenOf(e.value), now)
                              ? const Color(0xFF3F9F72)
                              : const Color(0xFFD08A00)),
                  title: Text('${e.key == me ? 'Tu' : e.key}${e.value['isMaster'] == true ? ' · Master' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  subtitle: Text(e.value['absent'] == true
                      ? 'Assente'
                      : e.key == me || isConnected(PauseService.seenOf(e.value), now)
                          ? 'Collegato'
                          : 'Non collegato'),
                  trailing: !master
                      ? null
                      : Wrap(children: [
                          if (e.value['absent'] == true)
                            TextButton(
                                onPressed: () => _do(context, () => PauseService.setPresent(party, e.key)),
                                child: const Text('Fai riprendere'))
                          else if (by.length > 1)
                            TextButton(
                              onPressed: () => _do(context, () => PauseService.setAbsent(party, e.key, by: me),
                                  title: 'Segna ${e.key} come assente',
                                  text: 'La partita non lo aspetta più. Conserva tutto quello che ha e può riprendere quando '
                                      'vuole. Se sta lottando la lotta si annulla; nel Torneo vince l’avversario.',
                                  ok: 'Segna come assente'),
                              child: const Text('Segna come assente'),
                            ),
                          if (cede && e.key != me)
                            TextButton(
                              onPressed: () => _do(context, () => PauseService.cedeMaster(party, me, e.key),
                                  title: 'Cedi il ruolo di Master',
                                  text: 'Il nuovo Master sarà ${e.key}. Tu continui come gli altri giocatori.',
                                  ok: 'Cedi il ruolo'),
                              child: const Text('Cedi il ruolo di Master'),
                            ),
                        ]),
                ),
            ]),
          );
        },
      );
}

/// Nelle impostazioni: cambia giocatore, assenti, ruolo di Master.
class SettingsPlayersCard extends StatelessWidget {
  final String party, me;
  const SettingsPlayersCard({super.key, required this.party, required this.me});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(16),
        decoration:
            BoxDecoration(color: Pal.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: Pal.line, width: 2)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Giocatori', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          PlayersPanel(party: party, me: me, cede: true),
          const SizedBox(height: 8),
          DropButton(
              label: 'Cambia giocatore',
              icon: Icons.switch_account_outlined,
              colors: _pauseColors,
              height: 46,
              onTap: () => pickPlayer(context, party, me)),
        ]),
      );
}

/// In cima alla Home e nella pausa: "Sei segnato come assente" con "Riprendi a giocare", e "Il Master non è collegato"
/// con "Diventa Master".
class AwayCards extends StatelessWidget {
  final String me;
  final String? party; // null = quello corrente
  const AwayCards({super.key, required this.me, this.party});

  @override
  Widget build(BuildContext context) {
    final p = party ?? context.watch<ModeService>().party;
    if (p == null || !kTableMode) return const SizedBox.shrink();
    return StreamBuilder<Map<String, dynamic>?>(
      stream: TableService.watchState(p),
      builder: (context, stSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: PartyService.watchPlayers(p),
        builder: (context, snap) {
          final by = {for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.id: d.data()};
          final mine = by[me];
          if (mine == null) return const SizedBox.shrink();
          final now = PauseService.seenOf(mine);
          final masters = [for (final e in by.entries) if (e.value['isMaster'] == true) e];
          final gone = mine['isMaster'] != true &&
              masters.isNotEmpty &&
              masters.every((m) => masterGone(PauseService.seenOf(m.value), now));
          Widget card(String text, String label, Future<void> Function() f) => DropCard(
                colors: _pauseColors,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(text, style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  DropButton(
                    label: label,
                    height: 44,
                    colors: _pauseColors,
                    onTap: () async {
                      try {
                        await f();
                      } catch (e) {
                        if (context.mounted) snack(context, _err(e), error: true);
                      }
                    },
                  ),
                ]),
              );
          return Column(children: [
            if (mine['absent'] == true)
              card('Sei segnato come assente', 'Riprendi a giocare', () => PauseService.setPresent(p, me))
            else if (isComingBack(stSnap.data, me))
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('Rientri dalla prossima fase', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            if (gone) card('Il Master non è collegato', 'Diventa Master', () => PauseService.becomeMaster(p, me)),
          ]);
        },
      ),
    );
  }
}

/// "Tocca a Marco": un altro giocatore di questo telefono deve fare qualcosa. Non dice cosa.
class _TurnOfOther extends StatelessWidget {
  final String party, me;
  final Map<String, dynamic>? st;
  const _TurnOfOther({required this.party, required this.me, required this.st});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<String>>(
        valueListenable: kPhonePlayers,
        builder: (context, all, _) => SafeArea(
          child: Padding(
            // sopra il menu in basso
            padding: const EdgeInsets.only(left: 14, bottom: 92),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final u in all)
                if (u != me) _OtherWatcher(key: ValueKey(u), party: party, uid: u, st: st),
            ]),
          ),
        ),
      );
}

class _OtherWatcher extends StatelessWidget {
  final String party, uid;
  final Map<String, dynamic>? st;
  const _OtherWatcher({super.key, required this.party, required this.uid, required this.st});

  @override
  Widget build(BuildContext context) {
    final tournament = isTournament(st);
    if (!tournament && st?['started'] != true) return const SizedBox.shrink();
    return StreamBuilder<Map<String, dynamic>>(
      stream: ItemService.watchUserFields(uid, const [
        'duelRequest', 'spotted', 'wildEncounter', 'priority', 'freeAction', 'lastKind', 'koUntil', 'waitUntilAction', //
      ]),
      builder: (context, u) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: TableService.watchLocalsRequests(party),
        builder: (context, q) => _maybe<Map<String, dynamic>?>(
          tournament ? TournamentService.watch(party) : null,
          (tour) {
            String? fight = (st?['fighting'] as Map?)?[uid] as String?;
            if (tour != null) {
              final i = myMatchIndex(tour, uid);
              final m = i < 0 ? null : tourMatches(tour)[i];
              fight = m == null || matchDone(m) ? null : m['battleId'] as String?;
            }
            return _maybe<DocumentSnapshot<Map<String, dynamic>>>(
              fight == null ? null : BattleService.watch(fight),
              (b) => _maybe<Map<String, dynamic>?>(
                tournament ? null : PartyService.watchParty(party),
                (p) {
                  final day = p?['councilOpen'];
                  return _maybe<Map<String, dynamic>?>(
                    day is num ? CouncilService.watchDay(party, day.toInt()) : null,
                    (council) => _pill(needsAttention(uid,
                        st: st,
                        user: u.data,
                        requests: [for (final d in q.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.data()],
                        battle: b?.data(),
                        tour: tour,
                        council: council,
                        now: DateTime.now())),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _maybe<T>(Stream<T>? stream, Widget Function(T? v) f) =>
      stream == null ? f(null) : StreamBuilder<T>(stream: stream, builder: (_, s) => f(s.data));

  Widget _pill(bool on) => !on
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Material(
            color: _pauseColors.first,
            elevation: 6,
            borderRadius: BorderRadius.circular(24),
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => kPassingTo.value = uid,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Text('Tocca a $uid', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
              ),
            ),
          ),
        );
}
