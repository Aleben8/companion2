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
import '../services/clue_service.dart';
import '../services/item_service.dart';
import '../services/party_service.dart';
import '../services/resonance_service.dart';
import '../services/session.dart';
import '../services/table_service.dart';
import '../table/events.dart';
import '../table/phases.dart';
import '../table/sectors.dart';
import '../table/zones.dart';
import '../theme.dart';
import 'abilities_card.dart';
import 'common.dart';
import 'drop.dart';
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
  final Set<String> _shown = {};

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
/// "📌 Fissa sullo schermo" e "Chiudi".
Future<void> showGamePopup(
  BuildContext context, {
  required String key,
  required String title,
  required List<Color> colors,
  required PopupContent content,
  bool force = false,
}) async {
  final center = PopupCenter.instance;
  if (!force && !center.firstTime(key)) return;
  if (center.isPinned(key)) return;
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
  StreamSubscription? _userSub, _stateSub, _checksSub, _partySub, _playersSub, _betsSub;
  bool _master = false;
  String? _cluePhase;
  List<Map<String, dynamic>> _players = const [];
  String? _party;
  int? _lastRound;
  late final String _uid;

  @override
  void initState() {
    super.initState();
    _uid = context.read<Session>().userName!;
    _userSub = ItemService.watchUser(_uid).listen(_onUser);
  }

  @override
  void dispose() {
    _userSub?.cancel();
    _stateSub?.cancel();
    _checksSub?.cancel();
    _partySub?.cancel();
    _playersSub?.cancel();
    _betsSub?.cancel();
    super.dispose();
  }

  void _later(VoidCallback f) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) f();
      });

  void _onUser(Map<String, dynamic>? u) {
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
      _master = false;
      _cluePhase = null;
      _players = const [];
      if (party != null) {
        PartyService.isMaster(party, _uid).then((m) {
          _master = m;
          _checkAllReady(party);
        });
        _playersSub = PartyService.watchPlayers(party).listen((q) {
          _players = [for (final d in q.docs) d.data()];
          _checkAllReady(party);
        });
        // fine partita: classifica e Babbo Natale segreto svelato
        _partySub = PartyService.watchParty(party).listen((p) {
          _cluePhase = p?['cluePhase'] as String?;
          _checkAllReady(party);
          final go = p?['gameOver'];
          if (go is! Map) return;
          _later(() => showGamePopup(context,
              key: 'gameover:${go['winner']}:${[for (final r in (go['ranking'] as List? ?? const [])) '${(r as Map)['uid']}${r['clues']}'].join(',')}',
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
    if (!kTableMode || kTableTurns || st?['started'] != true) return;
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
    _later(() => showGamePopup(context,
        key: 'phase:$r', title: '${phaseIcon(r)} ${phaseLabel(r)}', colors: Pal.gold, content: _phase(_party!, r)));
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

  /// Al Master: tutti hanno nascosto i loro indizi e il piazzamento è ancora aperto → "Avvia la partita".
  void _checkAllReady(String party) {
    if (!_master || _cluePhase != 'placing' || _players.isEmpty) return;
    if (!_players.every((p) => p['cluesReady'] == true)) return;
    _later(() => showGamePopup(context,
        key: 'allready:${_players.first['cluePlacement']}:${_players.length}',
        title: 'Tutti hanno nascosto i loro indizi',
        colors: Pal.gold,
        content: (context, close) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text('Pronti: ${_players.length}/${_players.length}. Quando vuoi, avvia la partita: da lì gli indizi si cercano.'),
              _PopupButton(
                label: 'Avvia la partita',
                icon: Icons.play_arrow,
                colors: Pal.gold,
                close: close,
                action: () => ClueService.closePlacement(party),
              ),
            ])));
  }

  Widget _gameOver(Map go) {
    final winner = go['winner'] as String?;
    final santa = (go['santas'] as Map?)?[_uid];
    final rows = [for (final r in (go['ranking'] as List? ?? const [])) Map<String, dynamic>.from(r as Map)];
    if (go['titleMode'] == true) return _gameOverTitles(winner, santa, rows);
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
        Text('${i + 1}. ${rows[i]['uid'] == _uid ? 'tu' : rows[i]['uid']}'
            '${rows[i]['way'] == null ? '' : ' · ${rows[i]['way']}: ${rows[i]['wayLabel']} (${rows[i]['percent']}%)'}'
            ' · ${rows[i]['badges']} medaglie · ${rows[i]['coins']} 🪙'),
      if (santa != null) ...[
        const SizedBox(height: 12),
        Text('🎅 Il tuo Babbo Natale segreto era $santa', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      ],
    ]);
  }

  /// Fine partita con i titoli: classifica (titoli completati, avanzamento, livello) e tutti i titoli svelati.
  Widget _gameOverTitles(String? winner, dynamic santa, List<Map<String, dynamic>> rows) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(
            winner == null
                ? 'Il Master ha chiuso la partita: vince chi ha completato più titoli.'
                : winner == _uid
                    ? 'Hai vinto: hai completato entrambi i tuoi titoli!'
                    : 'Ha vinto $winner: ha completato entrambi i suoi titoli.',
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
        if (santa != null) ...[
          const SizedBox(height: 12),
          Text('🎅 Il tuo Babbo Natale segreto era $santa', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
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
        Text('${dr['from']} è nella tua regione (${zoneSpec('${dr['zone']}').name}) e ti sfida. Se accetti la lotta parte '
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

  /// Nuova fase del giorno: gli eventi di zona in corso e in arrivo.
  PopupContent _phase(String party, int round) => (context, close) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: TableService.watchEvents(party),
        builder: (context, snap) {
          final events = [
            for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
              if (d.data()['status'] == 'active' || d.data()['status'] == 'announced') d.data(),
          ];
          return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Text('Inizia una nuova fase del giorno. Chi è in un rifugio ha recuperato PS ed energie.'),
            const SizedBox(height: 8),
            if (events.isEmpty)
              Text('Nessun evento di zona in corso o in arrivo.', style: TextStyle(color: Pal.sub))
            else
              for (final e in events)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${e['status'] == 'active' ? '⚠️' : '🔜'} ${eventDef('${e['defId']}').name} · '
                    '${zoneSpec('${e['zone']}').name} · '
                    '${e['status'] == 'active' ? untilLabel(_i(e['endRound']), round) : (_i(e['startRound']) >= TableService.kManualStart ? 'in arrivo' : whenLabel(_i(e['startRound']), round))}',
                  ),
                ),
          ]);
        },
      );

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
