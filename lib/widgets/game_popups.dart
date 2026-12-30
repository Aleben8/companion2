import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../abilities.dart';
import '../items.dart';
import '../mode.dart';
import '../screens/battle_tab.dart';
import '../screens/table_sheets.dart';
import '../services/ability_service.dart';
import '../services/item_service.dart';
import '../services/noise_service.dart';
import '../services/party_service.dart';
import '../services/resonance_service.dart';
import '../services/session.dart';
import '../services/table_service.dart';
import '../table/levels.dart';
import '../table/pause.dart';
import '../table/phases.dart';
import '../table/sectors.dart';
import '../table/votes.dart';
import '../table/zones.dart';
import '../theme.dart';
import 'abilities_card.dart';
import 'common.dart';
import 'council_view.dart';
import 'drop.dart';
import 'gazette_view.dart';
import 'phase_transition.dart';
import 'popup_queue.dart';
import 'wild_popup.dart';
import 'resonance.dart';

int _i(dynamic v) => v is num ? v.toInt() : 0;
String _err(Object e) => '$e'.replaceFirst('Exception: ', '');

/// Contenuto di un popup: lo stesso widget serve alla finestra e alla scheda fissata.
/// [close] chiude la finestra (o toglie la scheda fissata) dopo un'azione andata a buon fine.
typedef PopupContent = Widget Function(BuildContext context, VoidCallback close);

/// Scheda fissata da un popup.
class PinnedPopup {
  final String title;
  final List<Color> colors;
  final PopupContent content;
  const PinnedPopup(this.title, this.colors, this.content);
}

/// Popup degli eventi di gioco: ognuno si apre una volta sola e si può **fissare** (diventa una scheda in cima
/// alla Home finché non la togli) oppure chiudere. Gli stati restano in memoria solo per questa sessione.
class PopupCenter extends ChangeNotifier {
  static final instance = PopupCenter();
  final Map<String, PinnedPopup> _pinned = {};
  final Map<String, Set<String>> _shownBy = {}; // già aperti, per giocatore (due sullo stesso telefono)
  String _user = '';
  Set<String> get _shown => _shownBy.putIfAbsent(_user, () => {});

  /// Cambia il giocatore del telefono: le schede fissate dell'altro spariscono.
  void useFor(String uid) {
    if (_user == uid) return;
    _user = uid;
    _pinned.clear();
    notifyListeners();
  }

  Iterable<MapEntry<String, PinnedPopup>> get pinned => _pinned.entries;
  bool isPinned(String key) => _pinned.containsKey(key);

  /// true la prima volta che si chiede per [key] (il popup si apre una volta sola).
  bool firstTime(String key) => _shown.add(key);

  void pin(String key, String title, List<Color> colors, PopupContent content) {
    _pinned[key] = PinnedPopup(title, colors, content);
    notifyListeners();
  }

  void unpin(String key) {
    if (_pinned.remove(key) != null) notifyListeners();
  }

  /// Toglie le schede fissate il cui nome comincia con [prefix] (es. la fase precedente).
  void unpinWhere(bool Function(String key) test) {
    final before = _pinned.length;
    _pinned.removeWhere((k, _) => test(k));
    if (_pinned.length != before) notifyListeners();
  }
}

/// Apre il popup [key] (una volta sola, salvo [force]): titolo, contenuto con le azioni e, in fondo,
/// "📌 Fissa sullo schermo" e "Chiudi". Passa dalla coda ([PopupQueue]): compare quando tocca a lui secondo
/// [priority]; il Future finisce quando è stato chiuso.
Future<void> showGamePopup(
  BuildContext context, {
  required String key,
  required String title,
  required List<Color> colors,
  required PopupContent content,
  bool force = false,
  int priority = PopupPriority.game,
}) async {
  final center = PopupCenter.instance;
  if (!force && !center.firstTime(key)) return;
  if (center.isPinned(key)) return;
  await PopupQueue.instance.add(
    priority,
    () => _gameDialog(context, key: key, title: title, colors: colors, content: content),
    valid: () => context.mounted && !center.isPinned(key),
  );
}

Future<void> _gameDialog(
  BuildContext context, {
  required String key,
  required String title,
  required List<Color> colors,
  required PopupContent content,
}) async {
  final center = PopupCenter.instance;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      titlePadding: EdgeInsets.zero,
      title: Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 20)),
      ),
      content: SingleChildScrollView(child: content(ctx, () => Navigator.of(ctx).pop())),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.push_pin_outlined, size: 18),
          label: const Text('Fissa sullo schermo'),
          onPressed: () {
            center.pin(key, title, colors, content);
            Navigator.of(ctx).pop();
          },
        ),
        FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Chiudi')),
      ],
    ),
  );
}

/// Le schede fissate dai popup, in cima alla Home.
class PinnedPopups extends StatelessWidget {
  const PinnedPopups({super.key});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: PopupCenter.instance,
        builder: (context, _) => Column(children: [
          for (final e in PopupCenter.instance.pinned.toList())
            DropCard(
              colors: e.value.colors,
              label: e.value.title,
              labelOnTop: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                e.value.content(context, () => PopupCenter.instance.unpin(e.key)),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.push_pin, size: 16),
                    label: const Text('Togli'),
                    onPressed: () => PopupCenter.instance.unpin(e.key),
                  ),
                ),
              ]),
            ),
        ]),
      );
}

/// Bottone dentro un popup: esegue [action], mostra l'errore se va male, chiude se va bene.
class _PopupButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final List<Color> colors;
  final Future<void> Function() action;
  final VoidCallback? close;
  const _PopupButton({required this.label, this.icon, required this.colors, required this.action, this.close});
  @override
  State<_PopupButton> createState() => _PopupButtonState();
}

class _PopupButtonState extends State<_PopupButton> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: DropButton(
          label: widget.label,
          icon: widget.icon,
          colors: widget.colors,
          height: 42,
          busy: _busy,
          onTap: () async {
            setState(() => _busy = true);
            try {
              await widget.action();
              widget.close?.call();
            } on _Cancelled {
              // annullato: niente da fare
            } catch (e) {
              if (context.mounted) snack(context, _err(e), error: true);
            }
            if (mounted) setState(() => _busy = false);
          },
        ),
      );
}

const spottedColors = [Color(0xFF5B6B8C), Color(0xFF9AA8C7)];

/// Ti hanno notato entrando in un settore: decidi tu per primo, prima che chi ti ha notato possa reagire.
///  - Eludi: resti nel settore ma ti nascondi (1 azione); chi ti ha notato perde l'occasione.
///  - Cristallo di fumo: scappi in un altro settore della zona (scegli quale).
///  - Resta: rimani allo scoperto e chi ti ha notato ottiene la priorità.
class SpottedActions extends StatelessWidget {
  final String party, uid;
  final VoidCallback close;
  const SpottedActions({super.key, required this.party, required this.uid, required this.close});

  Future<void> _rope(BuildContext context) async {
    final options = await TableService.escapeSectors(party, uid);
    if (options.isEmpty) throw Exception('Non ci sono altri settori liberi in cui fuggire');
    final pos = (await ItemService.userRef(uid).get()).data()?['pos'] as Map?;
    if (!context.mounted || pos == null) return;
    final zone = '${pos['zone']}';
    final to = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(title: const Text('Dove fuggi?'), children: [
        for (final s in options)
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, s), child: Text(TableLayout.title(zone, s))),
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx), child: Text('Annulla', style: TextStyle(color: Pal.sub))),
      ]),
    );
    if (to == null) throw const _Cancelled();
    await TableService.elude(party, uid, rope: true, toSector: to);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
        stream: ItemService.watchUser(uid),
        builder: (context, snap) {
          final u = snap.data;
          final sp = u?['spotted'] as Map?;
          if (u != null && sp == null) {
            return Text('Fatto: nessuno ti sta più osservando.', style: TextStyle(color: Pal.sub));
          }
          final ropes = ItemService.readInventory(u)['repellente'] ?? 0;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            if (sp != null) ...[
              Text('Entrando in ${zoneSpec('${sp['zone']}').name}, ${TableLayout.title('${sp['zone']}', _i(sp['sector']))}, '
                  'qualcuno ti ha visto.',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('Tiro ${sp['roll']} + destrezza = ${sp['total']}, serviva ${sp['cd']}.',
                  style: TextStyle(color: Pal.sub, fontSize: 12)),
            ],
            const SizedBox(height: 4),
            const Text('Decidi tu per primo: chi ti ha notato può reagire solo se resti allo scoperto.',
                style: TextStyle(fontSize: 12)),
            _PopupButton(
              label: 'Eludi ($kEludeCost azione) · resti qui, nascosto',
              icon: Icons.visibility_off,
              colors: spottedColors,
              close: close,
              action: () => TableService.elude(party, uid),
            ),
            _PopupButton(
              label: 'Cristallo di fumo ×$ropes · fuggi in un altro settore',
              icon: Icons.logout,
              colors: const [Color(0xFFB5694F), Color(0xFFD9A07A)],
              close: close,
              action: ropes <= 0 ? () async => throw Exception('Non hai Cristalli di fumo') : () => _rope(context),
            ),
            _PopupButton(
              label: 'Resta allo scoperto',
              colors: Pal.neutral,
              close: close,
              action: () => TableService.face(party, uid),
            ),
          ]);
        },
      );
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// Osservatore invisibile della Home: apre i popup degli eventi che riguardano il giocatore.
///  - hai notato qualcuno entrare nel tuo settore (priorità: sfida, abilità, strumento, lascia stare);
///  - ti hanno sfidato (Sfida dell'avversario) o la tua Imboscata è scattata;
///  - nuova fase del giorno (al tavolo).
/// Vittoria e sconfitta le apre la tab Battaglia ([showBattleResultPopup]).
class GamePopupsWatcher extends StatefulWidget {
  final ValueChanged<String> onBattle;
  const GamePopupsWatcher({super.key, required this.onBattle});
  @override
  State<GamePopupsWatcher> createState() => _GamePopupsWatcherState();
}

class _GamePopupsWatcherState extends State<GamePopupsWatcher> {
  StreamSubscription? _userSub, _stateSub, _checksSub, _partySub, _playersSub, _betsSub, _noiseSub;
  String? _party;
  int? _lastRound;
  late final String _uid;
  // Consiglio della Gilda: il popup del voto arriva dopo quello della Gazzetta
  int? _councilOpen, _councilDecided;
  bool _gazetteShowing = false, _councilShowing = false;

  void _maybeCouncil() {
    final party = _party, day = _councilOpen;
    if (party == null || day == null || _gazetteShowing || _councilShowing) return;
    _later(() async {
      _councilShowing = true;
      await showGamePopup(context,
          key: 'council:$day',
          priority: PopupPriority.council,
          title: 'Consiglio della Gilda',
          colors: kCouncilColors,
          content: (context, close) => CouncilView(party: party, uid: _uid, day: day));
      _councilShowing = false;
      _maybeCouncilEnd();
    });
  }

  /// L'esito, a tutti (chi aveva il voto aperto l'ha già visto lì).
  void _maybeCouncilEnd() {
    final party = _party, day = _councilDecided;
    if (party == null || day == null || _gazetteShowing || _councilShowing) return;
    _later(() => showGamePopup(context,
        key: 'councilEnd:$day',
        priority: PopupPriority.councilEnd,
        title: 'Il Consiglio ha deciso',
        colors: kCouncilColors,
        content: (context, close) => CouncilView(party: party, uid: _uid, day: day)));
  }


  @override
  void initState() {
    super.initState();
    _uid = context.read<Session>().userName!;
    _userSub = ItemService.watchUser(_uid).listen(_onUser);
  }

  @override
  void dispose() {
    _userSub?.cancel();
    _wildTimer?.cancel();
    _stateSub?.cancel();
    _checksSub?.cancel();
    _partySub?.cancel();
    _playersSub?.cancel();
    _betsSub?.cancel();
    _noiseSub?.cancel();
    for (final t in _voteTimers.values) {
      t.cancel();
    }
    super.dispose();
  }

  /// Il voto di una prova si chiude allo scadere del tempo: ogni telefono lo prova (la chiusura è una transazione).
  final Map<String, Timer> _voteTimers = {};
  final Map<String, DateTime> _voteEnds = {};
  void _scheduleVoteClose(String party, String id, Map<String, dynamic> r) {
    final until = voteUntilOf(r) ?? DateTime.now();
    if (_voteEnds[id] == until) return;
    _voteEnds[id] = until; // dopo una pausa la scadenza si sposta
    _voteTimers[id]?.cancel();
    final wait = until.difference(DateTime.now()) + const Duration(milliseconds: 600);
    _voteTimers[id] = Timer(wait.isNegative ? Duration.zero : wait, () {
      TableService.closeVote(party, id).catchError((Object e) => debugPrint('closeVote: $e'));
    });
  }

  void _later(VoidCallback f) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) f();
      });

  // ---- incontro selvatico: il popup (una volta per incontro) e, allo scadere del tempo, la lotta che parte da sola
  Timer? _wildTimer;
  DateTime? _wildDeadline;
  String? _wildShownFor;
  BuildContext? _wildPopupCtx;

  void _onWild(Map? w) {
    final party = _party;
    if (w == null || party == null) {
      _wildTimer?.cancel();
      _wildTimer = null;
      _wildDeadline = null;
      _wildLeft = null;
      kWildDeadline.value = null;
      _wildShownFor = null;
      closeWildPopup(_wildPopupCtx);
      _wildPopupCtx = null;
      return;
    }
    final id = '${w['zone']}:${w['sector']}:${w['name']}';
    if (_wildShownFor == id) return;
    _wildShownFor = id;
    // in fila dopo cambio di fase, Gazzetta e Consiglio: i [kWildDecideSeconds] secondi partono quando compare
    PopupQueue.instance.add(
      PopupPriority.wild,
      () {
        _startWildClock(party);
        return showWildPopup(
          context,
          name: '${w['name']}',
          onOpen: (c) => _wildPopupCtx = c,
          onFight: () => _wildFight(party),
          onFlee: () => _wildFlee(party),
        );
      },
      valid: () => mounted && _wildShownFor == id,
    );
  }

  /// Parte il tempo per scegliere: allo scadere la lotta comincia da sola e il selvatico attacca per primo.
  void _startWildClock(String party) {
    if (_wildDeadline != null || _wildLeft != null) return;
    if (_paused) {
      _wildLeft = const Duration(seconds: kWildDecideSeconds);
      return;
    }
    _runWildClock(party, const Duration(seconds: kWildDecideSeconds));
  }

  /// Pausa: il conto alla rovescia si ferma e riparte dal tempo che mancava.
  bool _paused = false;
  Duration? _wildLeft;
  void _onPause(bool paused) {
    if (paused == _paused) return;
    _paused = paused;
    final d = _wildDeadline, party = _party;
    if (paused && d != null) {
      final left = d.difference(DateTime.now());
      _wildLeft = left.isNegative ? Duration.zero : left;
      _wildTimer?.cancel();
      _wildDeadline = null;
    } else if (!paused && _wildLeft != null && party != null) {
      final left = _wildLeft!;
      _wildLeft = null;
      if (_wildShownFor != null) _runWildClock(party, left);
    }
  }

  void _runWildClock(String party, Duration left) {
    final deadline = DateTime.now().add(left);
    _wildDeadline = deadline;
    kWildDeadline.value = deadline;
    _wildTimer?.cancel();
    _wildTimer = Timer(left, () => _wildFight(party, ambush: true));
  }

  Future<void> _wildFight(String party, {bool ambush = false}) async {
    final pk = context.read<Session>().pokemonId;
    if (!mounted || pk == null) return;
    _wildTimer?.cancel();
    closeWildPopup(_wildPopupCtx);
    try {
      final id = await TableService.fightWild(party: party, uid: _uid, pk: pk, ambush: ambush);
      if (!mounted) return;
      if (ambush) snack(context, 'Non hai scelto in tempo: il selvatico ti ha attaccato per primo!');
      widget.onBattle(id);
    } catch (e) {
      if (mounted && !ambush) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _wildFlee(String party) async {
    try {
      final msg = await TableService.fleeWild(party, _uid);
      if (mounted) snack(context, msg ?? 'Sei scappato');
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
  }

  void _onUser(Map<String, dynamic>? u) {
    final wild = u?['wildEncounter'];
    _later(() => _onWild(kTableMode && wild is Map ? wild : null));
    final p = u?['actualParty'];
    final party = p is String && p.isNotEmpty ? p : null;
    if (party != _party) {
      _party = party;
      _lastRound = null;
      _stateSub?.cancel();
      _checksSub?.cancel();
      _partySub?.cancel();
      _playersSub?.cancel();
      _betsSub?.cancel();
      _noiseSub?.cancel();
      if (party != null) {
        // rumore delle lotte vicine (rumore-lotte.md): un avviso per lotta, di nuovo solo se capisci di più
        if (kTableMode) {
          _noiseSub = NoiseService.watchMine(party, _uid).listen((q) {
            for (final d in q.docs) {
              final n = d.data();
              if (n['active'] != true) continue;
              _later(() => showGamePopup(context,
                  key: 'noise:${d.id}:${n['tier']}:${n['noise']}',
                  title: 'Rumori di lotta',
                  colors: const [Color(0xFF8D6E63), Color(0xFFBCAAA4)],
                  content: (context, close) => Text('${n['text']}\nSulla mappa (Movimento) trovi il segno ⚔.')));
            }
          });
        }
        _playersSub = PartyService.watchPlayers(party).listen((q) {
          // ricarica dei voti delle prove: finiti 👍 e 👎 la Gilda ne dà di nuovi
          final refill = _i(q.docs.where((d) => d.id == _uid).firstOrNull?.data()['votesRefill']);
          if (kTableMode && refill > 0) {
            _later(() => showGamePopup(context,
                key: 'votesRefill:$party:$refill',
                title: 'Nuovi voti',
                colors: kVoteColors,
                content: (context, close) =>
                    const Text('La Gilda ti ha dato nuovi voti: $kVotesRefill 👍 e $kVotesRefill 👎.')));
          }
        });
        // fine partita: la classifica
        _partySub = PartyService.watchParty(party).listen((p) {
          if (kTableMode) {
            _councilOpen = p?['councilOpen'] is num ? (p!['councilOpen'] as num).toInt() : null;
            final cd = p?['councilDecided'];
            final decided = cd is Map && cd['day'] is num ? (cd['day'] as num).toInt() : null;
            if (decided != null && decided != _councilDecided && _councilShowing) {
              PopupCenter.instance.firstTime('councilEnd:$decided'); // l'esito si vede già nel popup aperto
            }
            _councilDecided = decided;
            _maybeCouncil();
            _maybeCouncilEnd();
          }
          final go = p?['gameOver'];
          if (go is! Map) return;
          _later(() => showGamePopup(context,
              key: 'gameover:${go['id'] ?? '${go['winner']}:${[for (final r in (go['ranking'] as List? ?? const [])) '${(r as Map)['uid']}'].join(',')}'}',
              title: '🏆 Fine partita',
              colors: Pal.gold,
              content: (context, close) => _gameOver(go)));
        });
        _stateSub = TableService.watchState(party).listen(_onState);
        _betsSub = ResonanceService.watch(party).listen((q) => _onResonance(party, q));
        _checksSub = TableService.watchLocalsRequests(party).listen((q) {
          for (final r in q.docs) {
            // Quadrifoglio: la tua prova è fallita, puoi ritirare il dado
            if (r.data()['uid'] == _uid && r.data()['failed'] == true) {
              _later(() => showGamePopup(context,
                  key: 'clover:${r.id}',
                  title: '🍀 Prova fallita',
                  colors: itemDef(ItemId.quadrifoglio).colors,
                  content: (context, close) => CloverCheck(party: party, id: r.id, data: r.data(), me: _uid, close: close)));
              continue;
            }
            // voto del tavolo (prove-voto-timer.md 1): chi fa la prova racconta, gli altri votano; l'approvatore aspetta
            final voters = r.data()['voters'];
            if (voters is List && voters.isNotEmpty) {
              final rd = r.data();
              if (rd['uid'] == _uid) {
                _later(() => showGamePopup(context,
                    key: 'myvote:${r.id}',
                    title: 'Il tavolo vota',
                    colors: kVoteColors,
                    content: (context, close) => MyVotePanel(party: party, id: r.id, close: close)));
              } else if (voters.contains(_uid) && voteOpen(rd, DateTime.now()) && (rd['votes'] as Map?)?[_uid] == null) {
                _later(() => showGamePopup(context,
                    key: 'vote:${r.id}',
                    title: 'Prova: vota!',
                    colors: kVoteColors,
                    content: (context, close) => VotePanel(party: party, id: r.id, me: _uid, close: close)));
              }
              if (rd['voteClosed'] != true) {
                _scheduleVoteClose(party, r.id, rd);
                continue;
              }
            }
            if (r.data()['approver'] != _uid || r.data()['failed'] == true) continue;
            // tocca a te approvare una prova
            _later(() => showGamePopup(context,
                key: 'check:${r.id}:${r.data()['clover'] == true}',
                title: 'Prova da approvare',
                colors: Pal.gold,
                content: (context, close) => CheckAnswer(party: party, id: r.id, data: r.data(), me: _uid, close: close)));
          }
        });
      }
    }
    if (party == null) return;
    final sp = u?['spotted'];
    if (kTableMode && sp is Map) {
      // ti hanno notato entrando: decidi tu per primo (eludere, fuggire con il Cristallo di fumo, restare)
      _later(() => showGamePopup(context,
          key: 'spotted:${sp['zone']}:${sp['sector']}:${sp['roll']}:${sp['total']}',
          title: 'Ti hanno notato!',
          colors: spottedColors,
          content: (context, close) => SpottedActions(party: party, uid: _uid, close: close)));
    }
    final pr = u?['priority'];
    if (kTableMode && pr is Map && TableService.priorityValid(u)) {
      final key = 'priority:${pr['target']}:${pr['round']}:${pr['zone']}:${pr['sector']}';
      _later(() => showGamePopup(context,
          key: key, title: 'Hai notato ${pr['target']}!', colors: _spotColors, content: _priority(party, '${pr['target']}')));
    }
    final fb = u?['forcedBattle'];
    if (fb is Map) {
      _later(() => showGamePopup(context,
          key: 'forced:${fb['id']}', title: 'Sei stato sfidato!', colors: typeColors('Lotta'), content: _forced(fb)));
    }
    final dr = u?['duelRequest'];
    if (kTableMode && dr is Map) {
      _later(() => showGamePopup(context,
          key: 'duel:${dr['from']}:${dr['round']}',
          title: '${dr['from']} ti sfida!',
          colors: typeColors('Lotta'),
          content: _duel(party, dr)));
    }
    final am = u?['ambush'];
    if (am is Map) {
      _later(() => showGamePopup(context,
          key: 'ambush:${am['target']}:${am['round']}', title: 'Imboscata!', colors: typeColors('Buio'), content: _ambush(party, am)));
    }
  }

  void _onState(Map<String, dynamic>? st) {
    _onPause(isPaused(st));
    if (!kTableMode || kTableTurns || st?['started'] != true) return;
    TableClock.state = st; // per i prezzi (Consiglio della Gilda: Giorno di mercato) anche fuori dalla tab Tavolo
    // Appello della Gilda (pilot-2.md 5): la regione di ogni giocatore
    final ap = st!['appello'];
    if (ap is Map && _i(ap['round']) == _i(st['round'])) {
      final regions = Map<String, dynamic>.from(ap['regions'] as Map? ?? const {});
      _later(() => showGamePopup(context,
          key: 'appello:${ap['round']}',
          title: 'Appello della Gilda',
          colors: kResonanceColors,
          content: (context, close) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Le spille risuonano: la Gilda fa l’appello dei suoi membri. Ecco in che regione è ognuno.'),
                const SizedBox(height: 8),
                for (final e in regions.entries)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('${e.key == _uid ? 'Tu' : e.key}: ${e.value}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
              ])));
    }
    final r = _i(st['round']);
    final prev = _lastRound;
    _lastRound = r;
    if (prev == null || r <= prev) return;
    // la fase nuova sostituisce quella vecchia, anche se era fissata
    PopupCenter.instance.unpinWhere((k) => k.startsWith('phase:'));
    // in fila: prima il cerchio delle fasi (una volta per fase), poi all'alba la Gazzetta, il Consiglio, il selvatico...
    if (PopupCenter.instance.firstTime('phase:$r')) {
      PopupQueue.instance.add(PopupPriority.phase, () => showPhaseTransition(context, round: r, fromRound: r - 1),
          valid: () => mounted);
    }
    // all'alba: la Gazzetta di Zenitia (si rilegge dalla spilla per tutto il giorno)
    if (dayOf(r) != dayOf(prev)) {
      final party = _party!, day = dayOf(r);
      _gazetteShowing = true;
      _later(() async {
        await showGamePopup(context,
            key: 'gazette:$day',
            priority: PopupPriority.gazette,
            title: 'La Gazzetta del mattino',
            colors: kGazetteColors,
            content: (context, close) => GazetteView(party: party, uid: _uid, day: day));
        _gazetteShowing = false;
        _maybeCouncil(); // poi il Consiglio della Gilda
      });
    }
  }

  static const _spotColors = [Color(0xFFC0563A), Color(0xFFE89A6A)];

  /// Risonanza: una lotta importante comincia (popup con la puntata) o finisce (l'esito e le vincite).
  /// Solo a chi non combatte; chi è in un'altra lotta non viene interrotto (gli resta la spilla che pulsa).
  void _onResonance(String party, QuerySnapshot<Map<String, dynamic>> q) {
    bool fresh(dynamic t) => t is Timestamp && DateTime.now().difference(t.toDate()).inSeconds <= 60;
    bool fighter(Map d) => (d['a'] as Map?)?['uid'] == _uid || (d['b'] as Map?)?['uid'] == _uid;
    final busy = kActiveBattle.value != null || q.docs.any((d) => d.data()['settled'] != true && fighter(d.data()));
    for (final doc in q.docs) {
      final d = doc.data();
      if (!((d['to'] as List?) ?? const []).contains(_uid)) continue;
      final title = '${fighterName(d['a'] as Map?)} contro ${fighterName(d['b'] as Map?)}';
      if (d['settled'] == true) {
        PopupCenter.instance.unpin('res:${doc.id}');
        if (busy || !fresh(d['endedAt'])) continue;
        _later(() => showGamePopup(context,
            key: 'resEnd:${doc.id}',
            title: 'La risonanza si spegne',
            colors: kResonanceColors,
            content: (context, close) => Text(resonanceResult(d), style: const TextStyle(fontWeight: FontWeight.w700))));
      } else {
        if (busy || !fresh(d['at'])) continue;
        _later(() => showGamePopup(context,
            key: 'res:${doc.id}',
            title: 'Risonanza! $title',
            colors: kResonanceColors,
            content: (context, close) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Center(child: GuildPin(size: 48)),
                  const SizedBox(height: 8),
                  ResonanceCard(party: party, battleId: doc.id, close: close),
                ])));
      }
    }
  }

  Widget _gameOver(Map go) {
    final winner = go['winner'] as String?;
    final rows = [for (final r in (go['ranking'] as List? ?? const [])) Map<String, dynamic>.from(r as Map)];
    if (go['titleMode'] == true) return _gameOverTitles(winner, rows);
    if (go['baseMode'] == true) return _gameOverBase(winner, rows);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(
          winner == null
              ? 'Il tavolo ha chiuso la partita: vince chi è più avanti nella sua via.'
              : winner == _uid
                  ? 'Hai vinto${go['title'] == null ? '' : ': sei ${go['title']}'}!'
                  : 'Ha vinto $winner${go['title'] == null ? '' : ', ${go['title']}'}.',
          style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      for (var i = 0; i < rows.length; i++)
        CoinText('${i + 1}. ${rows[i]['uid'] == _uid ? 'tu' : rows[i]['uid']}'
            '${rows[i]['way'] == null ? '' : ' · ${rows[i]['way']}: ${rows[i]['wayLabel']} (${rows[i]['percent']}%)'}'
            ' · ${rows[i]['badges']} medaglie · ${rows[i]['coins']} 🪙'),
    ]);
  }

  /// Fine partita del livello Base: medaglie (e chi le ha date), poi livello e monete.
  Widget _gameOverBase(String? winner, List<Map<String, dynamic>> rows) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(
            winner == null
                ? 'Il Master ha chiuso la partita: vince chi ha più medaglie.'
                : winner == _uid
                    ? 'Hai vinto: sei arrivato per primo a $kBaseMedals medaglie!'
                    : 'Ha vinto $winner: è il primo ad avere $kBaseMedals medaglie.',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        for (var i = 0; i < rows.length; i++) ...[
          CoinText('${i + 1}. ${rows[i]['uid'] == _uid ? 'tu' : rows[i]['uid']} · ${rows[i]['medals']} '
              '${rows[i]['medals'] == 1 ? 'medaglia' : 'medaglie'} · livello ${rows[i]['level']} · ${rows[i]['coins']} 🪙',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          for (final f in (rows[i]['from'] as List? ?? const []))
            Text('   🏅 $f', style: TextStyle(color: Pal.sub, fontSize: 12)),
        ],
      ]);

  /// Fine partita con i titoli: classifica (titoli completati, avanzamento, livello) e tutti i titoli svelati.
  Widget _gameOverTitles(String? winner, List<Map<String, dynamic>> rows) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(
            winner == null
                ? 'Il Master ha chiuso la partita: vince chi ha completato più titoli.'
                : winner == _uid
                    ? 'Hai vinto: hai completato i tuoi titoli e la missione!'
                    : 'Ha vinto $winner: ha completato i suoi titoli e la missione.',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        for (var i = 0; i < rows.length; i++) ...[
          Text('${i + 1}. ${rows[i]['uid'] == _uid ? 'tu' : rows[i]['uid']} · ${rows[i]['done']}/2 titoli · '
              'livello ${rows[i]['level']}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          for (final t in (rows[i]['titles'] as List? ?? const []))
            Text('   ${(t as Map)['done'] == true ? '🏅' : '·'} ${t['name']}${t['done'] == true ? '' : ' (${t['label']})'}',
                style: TextStyle(color: Pal.sub, fontSize: 12)),
        ],
      ]);

  // ------------------------------------------------------------------ contenuti

  /// Hai notato qualcuno: con la priorità puoi sfidarlo, usare un'abilità o uno strumento, oppure lasciar stare.
  PopupContent _priority(String party, String target) => (context, close) => StreamBuilder<Map<String, dynamic>?>(
        stream: ItemService.watchUser(_uid),
        builder: (context, snap) {
          final u = snap.data;
          if (u != null && !TableService.priorityValid(u)) {
            return Text('Non hai più la priorità: l’occasione è passata.', style: TextStyle(color: Pal.sub));
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text('$target è entrato nel tuo settore, ti ha visto e non si è nascosto. Hai la priorità: puoi reagire '
                'subito, anche se hai appena agito.'),
            const SizedBox(height: 4),
            Text('La priorità vale finché $target non fa la sua prossima azione (o fino alla fine della fase).',
                style: TextStyle(color: Pal.sub, fontSize: 12)),
            _PopupButton(
              label: 'Sfida $target ($kPriorityChallengeCost azione)',
              icon: Icons.sports_mma,
              colors: _spotColors,
              close: close,
              action: () async => widget.onBattle(await TableService.priorityChallenge(party, _uid)),
            ),
            AbilitiesCard(compact: true, onBattle: (id) {
              close();
              widget.onBattle(id);
            }),
            _PopupButton(
              label: 'Usa uno strumento',
              icon: Icons.backpack_outlined,
              colors: Pal.gold,
              action: () => showTableSheet(context, TableSheet.tools, party: party, me: _uid),
            ),
            _PopupButton(
              label: 'Lascia stare',
              colors: Pal.neutral,
              close: close,
              action: () => TableService.dropPriority(_uid),
            ),
          ]);
        },
      );

  /// Sfida nella stessa regione (pilot-2.md 6.2): accetta (si parte da Lontano) o evitala perdendo 1 azione.
  PopupContent _duel(String party, Map dr) => (context, close) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(dr['npc'] == true
            ? 'Il rivale ${dr['from']} è nel tuo settore e ti sfida. Se accetti la lotta parte subito, da Lontano. '
                'Se la eviti perdi $kDuelDeclineCost azione.'
            : '${dr['from']} è nella tua regione (${zoneSpec('${dr['zone']}').name}) e ti sfida. Se accetti la lotta parte '
                'subito, da Lontano. Se la eviti perdi $kDuelDeclineCost azione.'),
        _PopupButton(
          label: 'Accetta',
          icon: Icons.sports_mma,
          colors: typeColors('Lotta'),
          close: close,
          action: () async {
            final id = await TableService.answerDuel(party, _uid, accept: true);
            if (id != null) widget.onBattle(id);
          },
        ),
        _PopupButton(
          label: 'Evita (perdi $kDuelDeclineCost azione)',
          colors: Pal.neutral,
          close: close,
          action: () async => TableService.answerDuel(party, _uid, accept: false),
        ),
      ]);

  /// Qualcuno ti ha sfidato (Sfida, Imboscata, priorità) o ha accettato la tua sfida: la lotta è già cominciata.
  PopupContent _forced(Map fb) => (context, close) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(fb['accepted'] == true
            ? '${fb['by']} ha accettato la tua sfida: la lotta è iniziata.'
            : '${fb['by']} ti ha sfidato: la lotta è già iniziata e non puoi rifiutare.'),
        _PopupButton(
          label: 'Vai alla lotta',
          icon: Icons.sports_mma,
          colors: typeColors('Lotta'),
          close: close,
          action: () async {
            await AbilityService.dismissForcedBattle(_uid);
            widget.onBattle('${fb['id']}');
          },
        ),
      ]);

  /// La tua Imboscata è scattata: sfida chi è entrato (non costa azioni) o lascia stare.
  PopupContent _ambush(String party, Map am) => (context, close) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${am['target']} è arrivato nel tuo settore (${zoneSpec('${am['zone']}').name}). Puoi sfidarlo subito con '
            '+$kAmbushDice al dado nel primo turno: non può rifiutare e non costa azioni.'),
        _PopupButton(
          label: 'Sfida ${am['target']}',
          icon: Icons.sports_mma,
          colors: typeColors('Buio'),
          close: close,
          action: () async => widget.onBattle(await AbilityService.ambushChallenge(party, _uid)),
        ),
        _PopupButton(
          label: 'Lascia stare',
          colors: Pal.neutral,
          close: close,
          action: () => AbilityService.dismissAmbush(_uid),
        ),
      ]);

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}


/// Una prova da approvare: "Marco: serve 12 o più?" con No / Sì (e, per i locali, "di 5 o più").
class CheckAnswer extends StatelessWidget {
  final String party, id, me;
  final Map<String, dynamic> data;
  final VoidCallback? close;
  const CheckAnswer({super.key, required this.party, required this.id, required this.data, required this.me, this.close});

  @override
  Widget build(BuildContext context) {
    final who = '${data['uid']}';
    final cd = (data['cd'] as num?)?.toInt();
    final locals = data['kind'] == null || data['kind'] == 'locals';
    Future<void> answer(bool ok, {bool great = false}) =>
        TableService.answerCheck(party, id, success: ok, great: great, by: me);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(
            data['kind'] == 'capture'
                ? '$who lancia un Prisma contro ${data['place'] ?? 'il selvatico'}: serve $cd o più?'
                : cd == null
                    ? '$who: ha superato la prova?'
                    : '$who: serve $cd o più?',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        Text(
            data['clover'] == true
                ? '🍀 Ha usato un Quadrifoglio: guarda il nuovo tiro al tavolo e rispondi.'
                : 'Guarda il suo tiro al tavolo e rispondi.',
            style: TextStyle(color: Pal.sub, fontSize: 12)),
        if (data['voteMod'] is num)
          Text('Voti del tavolo: ${modLabel((data['voteMod'] as num).toInt())} (già nella CD)',
              style: TextStyle(color: Pal.sub, fontSize: 12)),
        _PopupButton(label: 'No', icon: Icons.close, colors: const [Color(0xFF8C8C8C), Color(0xFFBDBDBD)], close: close, action: () => answer(false)),
        _PopupButton(label: cd == null ? 'Sì' : 'Sì, $cd o più', icon: Icons.check, colors: Pal.gold, close: close, action: () => answer(true)),
        if (locals && cd != null)
          _PopupButton(
              label: 'Sì, ${cd + 5} o più', icon: Icons.done_all, colors: const [Color(0xFF3F9A5B), Color(0xFF8BD0A0)], close: close,
              action: () => answer(true, great: true)),
      ]),
    );
  }
}


/// Quadrifoglio dopo una prova fallita: ritiri il d20 (si consuma e chi approva giudica il nuovo tiro) o accetti il fallimento.
class CloverCheck extends StatelessWidget {
  final String party, id, me;
  final Map<String, dynamic> data;
  final VoidCallback? close;
  const CloverCheck({super.key, required this.party, required this.id, required this.data, required this.me, this.close});

  @override
  Widget build(BuildContext context) {
    final cd = (data['cd'] as num?)?.toInt();
    final def = itemDef(ItemId.quadrifoglio);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(
          data['kind'] == 'capture'
              ? '${data['approver'] ?? 'Chi approva'} dice che il Prisma non ha preso ${data['place'] ?? 'il selvatico'}.'
              : '${data['approver'] ?? 'Chi approva'} dice che la prova non è riuscita.',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      Text('Hai un Quadrifoglio: puoi ritirare il d20${cd == null ? '' : ' (serve $cd o più)'}. Si consuma.',
          style: TextStyle(color: Pal.sub, fontSize: 12)),
      _PopupButton(
          label: 'Usa il Quadrifoglio e ritira', icon: Icons.casino, colors: def.colors, close: close,
          action: () => TableService.answerCheckClover(party, id, me, use: true)),
      _PopupButton(
          label: 'Accetta il fallimento', icon: Icons.close, colors: const [Color(0xFF8C8C8C), Color(0xFFBDBDBD)], close: close,
          action: () => TableService.answerCheckClover(party, id, me, use: false)),
    ]);
  }
}

// ------------------------------------------------- voto del tavolo sulle prove (prove-voto-timer.md 1)

const kVoteColors = [Color(0xFF6750A4), Color(0xFFB3A3E0)];

/// Il nome della prova per il voto ("Parla con i locali", "Seguire le tracce"…): non rivela il luogo.
String checkLabel(Map<String, dynamic> r) {
  final k = r['kind'] as String?;
  return k == null || k == 'locals' ? 'Parla con i locali' : SectorAction.label(k);
}

/// Si ridisegna ogni secondo (per il tempo del voto che scende).
class _Ticking extends StatefulWidget {
  final WidgetBuilder builder;
  const _Ticking({required this.builder});
  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 1), (_) {
    if (mounted) setState(() {});
  });
  @override
  void initState() {
    super.initState();
    _t;
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// La prova [id] dal vivo (null quando è finita e cancellata).
Widget _requestLive(String party, String id, Widget Function(BuildContext, Map<String, dynamic>?) builder) =>
    StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: TableService.watchLocalsRequests(party),
      builder: (context, snap) {
        if (!snap.hasData) return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
        final d = snap.data!.docs.where((d) => d.id == id).firstOrNull;
        return builder(context, d?.data());
      },
    );

/// Secondi rimasti e barra del tempo.
Widget _voteClock(Map<String, dynamic> r) => _Ticking(builder: (context) {
      final until = voteUntilOf(r);
      final left = until == null ? 0 : until.difference(DateTime.now()).inMilliseconds / 1000;
      final secs = left.clamp(0, kVoteSeconds).ceil();
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
                value: (left / kVoteSeconds).clamp(0.0, 1.0).toDouble(), minHeight: 6, color: kVoteColors.first),
          ),
          const SizedBox(height: 2),
          Text(secs > 0 ? '$secs s' : 'tempo scaduto', textAlign: TextAlign.right, style: TextStyle(color: Pal.sub, fontSize: 11)),
        ]),
      );
    });

/// A fine voto: chi ha votato cosa e il modificatore.
Widget _voteResult(Map<String, dynamic> r) {
  final mod = (r['voteMod'] as num?)?.toInt() ?? voteModOf(r['votes'] as Map?);
  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text(voteLine(r), style: const TextStyle(fontWeight: FontWeight.w700)),
    Text('Modificatore: ${modLabel(mod)}', style: TextStyle(color: Pal.sub, fontSize: 12)),
  ]);
}

/// Chi vota: "Marco fa una prova: Parla con i locali", 👍 / 👎 / Passa e i voti che ti restano.
class VotePanel extends StatelessWidget {
  final String party, id, me;
  final VoidCallback? close;
  const VotePanel({super.key, required this.party, required this.id, required this.me, this.close});

  @override
  Widget build(BuildContext context) => _requestLive(party, id, (context, r) {
        if (r == null) return const Text('La prova è già conclusa.');
        final mine = (r['votes'] as Map?)?[me];
        final open = voteOpen(r, DateTime.now());
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('${r['uid']} fa una prova: ${checkLabel(r)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          Text('Ascolta cosa racconta e vota: 👍 +1 al suo dado, 👎 −1. I voti sono pubblici.',
              style: TextStyle(color: Pal.sub, fontSize: 12)),
          if (open) _voteClock(r),
          if (!open) ...[
            const SizedBox(height: 8),
            _voteResult(r),
          ] else if (mine != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  'Hai ${switch (mine) { num n when n > 0 => 'votato 👍', num n when n < 0 => 'votato 👎', _ => 'passato' }}. '
                  'Aspetta gli altri.',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            )
          else
            StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: PartyService.watchPlayer(party, me),
              builder: (context, ps) {
                final p = ps.data?.data() ?? const {};
                final up = _iOr(p['votesUp'], kVotesStartUp), down = _iOr(p['votesDown'], kVotesStartDown);
                Future<void> vote(int v) => TableService.castVote(party, id, me, v);
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                        child: _PopupButton(
                            label: '👍', colors: const [Color(0xFF3F9A5B), Color(0xFF8BD0A0)], action: up > 0 ? () => vote(1) : _noVote(true))),
                    const SizedBox(width: 8),
                    Expanded(
                        child: _PopupButton(
                            label: '👎', colors: const [Color(0xFFC9473A), Color(0xFFEE9A8F)], action: down > 0 ? () => vote(-1) : _noVote(false))),
                    const SizedBox(width: 8),
                    Expanded(
                        child: _PopupButton(label: 'Passa', colors: const [Color(0xFF8C8C8C), Color(0xFFBDBDBD)], action: () => vote(0))),
                  ]),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('Ti restano $up 👍 e $down 👎', textAlign: TextAlign.center, style: TextStyle(color: Pal.sub, fontSize: 12)),
                  ),
                ]);
              },
            ),
        ]);
      });

  static Future<void> Function() _noVote(bool up) =>
      () async => throw Exception(up ? 'Non hai più voti positivi' : 'Non hai più voti negativi');
}

int _iOr(dynamic v, int d) => v is num ? v.toInt() : d;

/// Chi fa la prova: racconta, guarda i voti arrivare con i nomi, poi "Modificatore: +2. Tira il dado: serve 10 o più".
class MyVotePanel extends StatelessWidget {
  final String party, id;
  final VoidCallback? close;
  const MyVotePanel({super.key, required this.party, required this.id, this.close});

  @override
  Widget build(BuildContext context) => _requestLive(party, id, (context, r) {
        if (r == null) return const Text('La prova è conclusa.');
        final open = voteOpen(r, DateTime.now());
        final votes = r['votes'] as Map? ?? const {};
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(checkLabel(r), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          if (open) ...[
            Text('Racconta ad alta voce, in una frase, cosa fai. Non dire dove sei!',
                style: TextStyle(color: Pal.sub, fontSize: 12)),
            _voteClock(r),
            for (final u in (r['voters'] as List? ?? const []))
              Text('$u ${switch (votes['$u']) { num n when n > 0 => '👍', num n when n < 0 => '👎', 0 => '—', _ => '…' }}'),
          ] else ...[
            const SizedBox(height: 6),
            _voteResult(r),
            const SizedBox(height: 8),
            Text('Tira il dado: serve ${r['cd']} o più.', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            Text('${r['approver'] ?? 'Un altro giocatore'} ti dirà se l’hai fatto.', style: TextStyle(color: Pal.sub, fontSize: 12)),
          ],
        ]);
      });
}
