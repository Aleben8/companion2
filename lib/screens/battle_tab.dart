import 'dart:math' show max, min, pi;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../abilities.dart';
import '../constants.dart';
import '../families.dart';
import '../items.dart';
import '../mode.dart';
import 'inventory_screen.dart' show ItemImage;
import '../services/battle_service.dart';
import '../services/item_service.dart';
import '../services/session.dart';
import '../table/tournament.dart';
import '../theme.dart';
import '../widgets/battle_card.dart';
import '../widgets/common.dart';
import '../widgets/drop.dart';
import '../widgets/resonance.dart';
import '../widgets/game_popups.dart';
import '../widgets/popup_queue.dart';

/// Tab "Battaglia".
///
/// Ogni turno ha 3 fasi sempre visibili:
///  1. SCEGLI   – tocchi un'azione (si evidenzia, puoi cambiarla) e premi "Conferma";
///  2. ATTESA   – la scelta è inviata e bloccata, vedi se l'avversario ha scelto;
///  3. RISOLUZIONE – entrambi pronti: il turno viene calcolato e compare il resoconto.
class BattleTab extends StatefulWidget {
  /// Se valorizzato (sfida a un capopalestra) apre direttamente quella battaglia.
  final String? initialBattleId;

  /// Lotta finita: si torna al Tavolo (dal vivo alla mappa).
  final VoidCallback? onExit;

  /// In orizzontale (a tutto schermo): torna al Tavolo lasciando la lotta aperta.
  final VoidCallback? onHide;
  const BattleTab({super.key, this.initialBattleId, this.onExit, this.onHide});
  @override
  State<BattleTab> createState() => _BattleTabState();
}

/// A inizio lotta, se il tipo dell'avversario è tra le tue debolezze ([types]): propone uno strumento o un'abilità.
/// Restituisce 'items', 'abilities' o null (si combatte e basta). Senza niente da usare è solo un avviso.
Future<String?> showWeaknessPopup(BuildContext context, List<String> types, {required bool items, required bool abilities}) {
  final ask = items && abilities
      ? ', vuoi usare uno strumento o un’abilità?'
      : items
          ? ', vuoi usare uno strumento?'
          : abilities
              ? ', vuoi usare un’abilità?'
              : '.';
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: const Text('Attenzione alle debolezze'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Sembra che tu abbia una o più debolezze contro l’avversario$ask'),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final t in types) InfoChip(t, color: typeColors(t).first)]),
        const SizedBox(height: 6),
        Text('Le sue mosse di questo tipo ti fanno più male.', style: TextStyle(color: Pal.sub, fontSize: 12)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(items || abilities ? 'No, combatto' : 'Ho capito')),
        if (abilities) FilledButton(onPressed: () => Navigator.pop(ctx, 'abilities'), child: const Text('Abilità')),
        if (items) FilledButton(onPressed: () => Navigator.pop(ctx, 'items'), child: const Text('Strumenti')),
      ],
    ),
  );
}

/// Battaglia in corso nella tab: la Home la mostra come due strisce fissate in alto (vedi [BattleStripsHeader]).
final ValueNotifier<String?> kActiveBattle = ValueNotifier<String?>(null);

void _setActiveBattle(String? id) {
  if (kActiveBattle.value == id) return;
  // può cambiare durante il build: si aggiorna al frame successivo
  WidgetsBinding.instance.addPostFrameCallback((_) => kActiveBattle.value = id);
}

class _BattleTabState extends State<BattleTab> {
  String? _battleId;
  String? _processedKey;

  // selezione locale del turno (prima della conferma)
  String? _selAction; // attack | attackSpec | defense | dodge | potion
  String? _selMove;
  bool _sending = false;
  bool _boost = false; // boost per la mossa scelta (una volta per lotta)
  String _dodgeMove = 'stay'; // con la Schiva: away | closer | stay (pilot-2.md 1.4)
  // la sezione "Conferma" dell'azione scelta (una sola alla volta): dopo la scelta la si riporta in vista
  final _confirmKey = GlobalKey();
  int _turnSeen = -1;
  String? _liveSeen; // battaglia vista in corso: alla fine si apre il popup di vittoria o sconfitta

  static final Set<String> _weakSeen = {}; // lotte in cui il messaggio sulle debolezze è già uscito

  Session get _s => context.read<Session>();

  @override
  void initState() {
    super.initState();
    _battleId = widget.initialBattleId;
  }

  Future<void> _run(Future<void> Function() f, {String? ok}) async {
    try {
      await f();
      if (ok != null && mounted) snack(context, ok);
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
  }

  @override
  void dispose() {
    _setActiveBattle(null);
    super.dispose();
  }

  void _leave() {
    setState(() {
      _setActiveBattle(null);
      _battleId = null;
      _selAction = null;
      _selMove = null;
      _sending = false;
      _turnSeen = -1;
    });
    widget.onExit?.call(); // si torna al Tavolo (la lobby delle lotte con codice sta nella tab Party)
  }

  @override
  Widget build(BuildContext context) {
    // in orizzontale la tab ha un'altezza fissa (lo spazio che resta): quello che non è la lotta scorre
    Widget scroll(Widget w) => battleWide(context) ? SingleChildScrollView(child: w) : w;
    if (_battleId == null) return scroll(_lobby());
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: BattleService.watch(_battleId!),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
        }
        final data = snap.data!.data();
        if (data == null) {
          return scroll(DropCard(
            child: Column(children: [
              const Text('Battaglia non trovata'),
              TextButton(onPressed: _leave, child: const Text('Indietro')),
            ]),
          ));
        }
        final status = data['status'] as String? ?? 'pending';
        if (status == 'pending') return scroll(_waiting(_battleId!, data));
        _maybeProcess(data);
        return _arena(data);
      },
    );
  }

  /// Quando entrambi i giocatori sono pronti, un client risolve il turno.
  void _maybeProcess(Map<String, dynamic> d) {
    if (d['status'] != 'in_progress' || d['processing'] == true) return;
    final a = d['playerA'] as Map?;
    final b = d['playerB'] as Map?;
    if (a?['turn_ready'] == true && b?['turn_ready'] == true) {
      final key = '${_battleId}_${d['turn_number']}';
      if (_processedKey == key) return;
      _processedKey = key;
      final id = _battleId!;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final ok = await BattleService.processTurn(id);
        // non è riuscito (o un altro client ci sta lavorando): fra poco si riprova, se il turno è ancora fermo
        Future<void>.delayed(Duration(seconds: ok ? 6 : 2), () {
          if (!mounted || _processedKey != key) return;
          setState(() => _processedKey = null);
        });
      });
    }
  }

  // ------------------------------------------------------------- lobby

  /// Senza lotta aperta (di solito non succede: la tab si apre su una lotta): crea o unisciti con un codice.
  Widget _lobby() => BattleLobby(onBattle: (id) => setState(() => _battleId = id));

  Widget _waiting(String id, Map<String, dynamic> data) {
    return DropCard(
      colors: const [Pal.accent, Color(0xFF9C7BE0)],
      child: Column(children: [
        const SizedBox(height: 6),
        const Text('In attesa di un avversario…', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(color: Pal.bg, borderRadius: BorderRadius.circular(14)),
          child:
              SelectableText(id, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
        ),
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: id));
            snack(context, 'Codice copiato');
          },
          icon: const Icon(Icons.copy, size: 16),
          label: const Text('Copia codice'),
        ),
        const SizedBox(height: 8),
        const CircularProgressIndicator(strokeWidth: 5),
        const SizedBox(height: 18),
        _prefight(id, 'playerA', data['playerA'] as Map?),
        TextButton(onPressed: _leave, child: const Text('Esci')),
      ]),
    );
  }

  /// Strumenti da dichiarare prima del primo turno (Cristallo del potere).
  Widget _prefight(String id, String key, Map? mine, {bool tour = false}) {
    const items = {ItemId.caramella: 'candy'};
    return StreamBuilder<Map<String, dynamic>>(
      stream: ItemService.watchUserFields(_s.userName!, const ['inventory']),
      builder: (context, snap) {
        final inv = tour ? _tourBag(mine) : ItemService.readInventory(snap.data);
        final children = <Widget>[];
        items.forEach((item, field) {
          final def = itemDef(item);
          if (mine?[field] == true) {
            children.add(Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InfoChip('${def.name} attivo', color: def.colors.first, leading: ItemImage(def, size: 18)),
            ));
          } else if ((inv[item.name] ?? 0) > 0) {
            children.add(Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: DropButton(
                label: 'Usa ${def.name}  ×${inv[item.name]}',
                leading: ItemImage(def, size: 30),
                colors: def.colors,
                onTap: () => _run(
                  () => BattleService.declarePrefight(battleId: id, playerKey: key, uid: _s.userName!, item: item),
                  ok: '${def.name} dichiarato',
                ),
              ),
            ));
          }
        });
        if (children.isEmpty) return const SizedBox.shrink();
        return Column(children: children);
      },
    );
  }

  // ------------------------------------------------------------- arena

  void _select(String action, {String? move}) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selAction == action && _selMove == move) {
        _selAction = null; // secondo tocco = deseleziona
        _selMove = null;
      } else {
        _selAction = action;
        _selMove = move;
      }
      _boost = false;
      _dodgeMove = 'stay';
    });
    // Scegliendo, le schede grandi dei combattenti si riducono a strisce (280 ms) e tutto quello che c'è sotto sale:
    // finita l'animazione si scorre dolcemente fino a rimettere in vista la scelta e il suo "Conferma".
    if (_selAction != null) {
      Future.delayed(const Duration(milliseconds: 320), () {
        final c = _confirmKey.currentContext;
        if (!mounted || c == null) return;
        Scrollable.ensureVisible(c, alignment: 0.6, duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
      });
    }
  }

  Future<void> _confirm(String myKey, String me) async {
    if (_selAction == null || _sending) return;
    HapticFeedback.mediumImpact();
    setState(() => _sending = true);
    try {
      if (_selAction == 'item' && _selMove == ItemId.pokeball.name) {
        await BattleService.throwBall(battleId: _battleId!, playerKey: myKey, uid: me);
      } else if (_selAction == 'ability') {
        await BattleService.chooseAction(battleId: _battleId!, playerKey: myKey, action: 'ability', abilityKey: _selMove);
      } else if (_selAction == 'item') {
        await BattleService.useBattleItem(
            battleId: _battleId!, playerKey: myKey, uid: me, item: ItemId.values.byName(_selMove!));
      } else {
        await BattleService.chooseAction(
            battleId: _battleId!,
            playerKey: myKey,
            action: _selAction!,
            moveName: _selMove,
            boost: _boost,
            dodgeMove: _selAction == 'dodge' ? _dodgeMove : null);
      }
    } catch (e) {
      if (mounted) {
        snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
        setState(() => _sending = false);
      }
    }
  }

  /// Torneo: in lotta si usa la borsa del torneo (copiata sul combattente), non quella dell'Avventura.
  static Map<String, int> _tourBag(Map? mine) =>
      {for (final e in ((mine?['bag'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toInt()};

  Future<void> _flee(String myKey) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cristallo di fumo'),
        content: const Text('La battaglia termina subito e dovrete allontanarvi in una direzione casuale.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Fuggi')),
        ],
      ),
    );
    if (go == true) _run(() => BattleService.flee(battleId: _battleId!, playerKey: myKey));
  }

  Widget _arena(Map<String, dynamic> d) {
    final me = _s.userName!;
    final myKey = (d['playerA'] as Map?)?['uid'] == me ? 'playerA' : 'playerB';
    final oppKey = myKey == 'playerA' ? 'playerB' : 'playerA';
    final mine = Map<String, dynamic>.from(d[myKey] as Map);
    final opp = Map<String, dynamic>.from(d[oppKey] as Map);
    final status = d['status'] as String;
    final over = status != 'in_progress';
    final turn = (d['turn_number'] as num?)?.toInt() ?? 0;
    _setActiveBattle(over ? null : _battleId); // strisce fisse in alto finché la lotta è in corso
    if (!over) {
      _liveSeen = _battleId;
    } else if (_liveSeen == _battleId) {
      _liveSeen = null;
      final id = _battleId!;
      final exit = widget.onExit;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        // il popup con l'esito, poi si torna da soli al Tavolo
        await showBattleResultPopup(context, id, me);
        exit?.call();
      });
    }

    // Nuovo turno: la selezione riparte da zero.
    if (_turnSeen != turn) {
      _turnSeen = turn;
      _selAction = null;
      _selMove = null;
      _sending = false;
      _boost = false;
      _dodgeMove = 'stay';
    }
    final distance = battleDistance(d);
    // Rallentamento: per 3 turni la Schiva è grigia; se era già scelta si toglie
    final slowLeft = BattleService.slowTurnsLeft(mine);
    final noDodge = slowLeft > 0 ? 'Rallentato: ancora $slowLeft ${slowLeft == 1 ? 'turno' : 'turni'}' : null;
    if (noDodge != null && _selAction == 'dodge' && mine['turn_ready'] != true) _selAction = null;

    final mineReady = mine['turn_ready'] == true;
    final oppReady = opp['turn_ready'] == true;
    final locked = mineReady || _sending;
    final resolving = !over && mineReady && oppReady;
    final chosenAction = mineReady ? mine['last_action'] as String? : _selAction;
    final chosenMove = mineReady ? mine['last_move_used'] as String? : _selMove;
    final isNpc = d['npc'] == true;
    final oppLabel = isNpc ? 'Capopalestra' : 'Avversario';

    final moves =
        (mine['moveset_data'] as Map?)?.map((k, v) => MapEntry(k.toString(), Map<String, dynamic>.from(v as Map))) ??
            <String, Map<String, dynamic>>{};

    final myColors = typeColors(mine['type'] as String?);
    final oppColors = typeColors(opp['type'] as String?);

    final wide = battleWide(context);
    final header = _TurnHeader(
      turn: turn + 1,
      over: over,
      resolving: resolving,
      mineReady: mineReady || _sending,
      oppReady: oppReady,
      oppLabel: oppLabel,
    );
    final tour = d['tournament'] == true; // Torneo: borsa sua, abilità sue, non si fugge
    final board = d['wild'] != true && !tour ? BoardLine(battleId: _battleId!, me: me) : null; // "Sulla lavagna: 5 su di te, 2 contro"
    final log = _LogCard(log: (d['last_turn_log'] ?? '').toString(), turn: turn);

    final Widget choices;
    if (over) {
      choices = _ResultCard(data: d, me: me, onNew: _leave, onExit: widget.onExit);
    } else if (mine['cloverAsk'] != null) {
      choices = _CloverAsk(battleId: _battleId!, playerKey: myKey, me: me, roll: (mine['cloverAsk'] as num).toInt());
    } else if (d['catchPending'] is Map) {
      choices = _CatchWait(pending: Map<String, dynamic>.from(d['catchPending'] as Map), me: me);
    } else {
      choices = StreamBuilder<Map<String, dynamic>>(
        stream: ItemService.watchUserFields(me, const ['inventory']),
        builder: (context, snap) {
          final inv = tour ? _tourBag(mine) : ItemService.readInventory(snap.data);
          final energy = (mine['current_energies'] as num?)?.round() ?? 0;
          final hp = (mine['current_hp'] as num?)?.round() ?? 0;
          final maxHp = (mine['max_hp'] as num?)?.round() ?? kBaseHp;

          bool isSel(String a, [String? m]) => chosenAction == a && chosenMove == m;

          // Sezione che si apre sotto l'opzione selezionata: Conferma / stato dell'invio.
          // Boost: una volta per lotta, solo sulle mosse (costo doppio, danno doppio)
          final boostUsed = mine['used_boost'] == true;
          Widget? footer(bool sel, List<Color> cs, {int? moveCost, ({String value, ValueChanged<String>? set})? dodge}) =>
              sel
                  ? _ChoiceFooter(
                      dodge: dodge,
                      key: _confirmKey,
                      locked: locked,
                      sending: _sending && !mineReady,
                      resolving: resolving,
                      oppReady: oppReady,
                      oppLabel: oppLabel,
                      colors: cs,
                      onConfirm: () => _confirm(myKey, me),
                      boost: moveCost == null
                          ? null
                          : (
                              on: locked ? mine['boost'] == true : _boost,
                              cost: moveCost * kBoostCostFactor,
                              why: boostUsed
                                  ? 'già usato in questa lotta'
                                  : energy < moveCost * kBoostCostFactor
                                      ? 'servono ${moveCost * kBoostCostFactor} energie, ne hai $energy'
                                      : null,
                              toggle: (v) => setState(() => _boost = v),
                            ),
                    )
                  : null;

          // mosse, Difesa, Schiva e (contro un selvatico) il Prisma
          final actions = <Widget>[
            for (final e in moves.entries)
              Builder(builder: (_) {
                final dmg = (e.value['Dmg'] as num?)?.round() ?? 1;
                final cost = energyCostForDmg(dmg);
                final act = e.value['MoveTypo'] == 'Speciale' ? 'attackSpec' : 'attack';
                final sel = isSel(act, e.key);
                final noEnergy = energy < cost;
                return MoveCard(
                  move: e.value,
                  suggested: (act == 'attackSpec') == (distance != kNear),
                  typeMod: BattleService.ownTypeModifier(mine, '${e.value['MoveType'] ?? ''}'),
                  selected: sel,
                  dimmed: locked && !sel,
                  disabledReason: noEnergy ? 'Energia insufficiente (hai $energy, servono $cost)' : null,
                  expanded: footer(sel, typeColors(e.value['MoveType'] as String?), moveCost: cost),
                  onTap: locked
                      ? null
                      : () => noEnergy ? snack(context, 'Energia insufficiente per usare questa mossa') : _select(act, move: e.key),
                );
              }),
            _ActionTile(
              title: 'Difesa',
              subtitle: 'Danno dimezzato, +3 energie',
              icon: Icons.shield,
              image: const _ActionIcon('difesa', [Color(0xFF5BC236), Color(0xFFA6E08C)]),
              colors: const [Color(0xFF5BC236), Color(0xFFA6E08C)],
              selected: isSel('defense'),
              dimmed: locked && !isSel('defense'),
              expanded: footer(isSel('defense'), const [Color(0xFF5BC236), Color(0xFFA6E08C)]),
              onTap: locked ? null : () => _select('defense'),
            ),
            _ActionTile(
              title: 'Schiva',
              subtitle: noDodge ?? 'Evita i colpi non imbloccabili, +$kDodgeEnergy energia; se riesce scegli la distanza',
              icon: Icons.speed,
              image: const _ActionIcon('schiva', [Color(0xFF757575), Color(0xFFBDBDBD)]),
              colors: const [Color(0xFF757575), Color(0xFFBDBDBD)],
              selected: isSel('dodge'),
              dimmed: (locked && !isSel('dodge')) || noDodge != null,
              expanded: footer(isSel('dodge'), const [
                Color(0xFF757575),
                Color(0xFFBDBDBD)
              ], dodge: (
                value: mineReady ? '${mine['dodge_move'] ?? 'stay'}' : _dodgeMove,
                set: locked ? null : (v) => setState(() => _dodgeMove = v),
              )),
              onTap: locked ? null : () => noDodge != null ? snack(context, noDodge) : _select('dodge'),
            ),
            // cattura: contro un selvatico, in qualsiasi momento; la CD sono i suoi PS attuali
            if (d['wild'] == true && (inv[ItemId.pokeball.name] ?? 0) > 0 && ((opp['current_hp'] as num?)?.round() ?? 0) > 0)
              Builder(builder: (_) {
                final def = itemDef(ItemId.pokeball);
                final sel = isSel('item', ItemId.pokeball.name);
                return _ActionTile(
                  title: 'Lancia il Prisma: serve ${catchCd(opp)}  ×${inv[ItemId.pokeball.name]}',
                  subtitle: 'Cattura con d20 ≥ ${catchCd(opp)} (i suoi PS); se fallisce il Prisma è perso e il selvatico agisce',
                  icon: def.icon,
                  image: ItemImage(def, size: 40),
                  colors: def.colors,
                  selected: sel,
                  dimmed: locked && !sel,
                  expanded: footer(sel, def.colors),
                  onTap: locked ? null : () => _select('item', move: ItemId.pokeball.name),
                );
              }),
          ];

          // gli strumenti da usare in lotta (richiedono il turno); [onPick] al posto della selezione (pannello Oggetti)
          final usable = [for (final it in BattleService.kBattleConsumables) if ((inv[it.name] ?? 0) > 0) it];
          Widget itemTile(ItemId it, {VoidCallback? onPick}) {
            final def = itemDef(it);
            final qty = inv[it.name] ?? 0;
            final sel = isSel('item', it.name);
            final String? why = switch (it) {
              ItemId.pozione => hp >= maxHp ? 'I PS sono già al massimo' : null,
              ItemId.superPozione => hp >= maxHp ? 'I PS sono già al massimo' : null,
              ItemId.elisir =>
                energy >= ((mine['max_energies'] as num?)?.round() ?? energy) ? "L'energia è già al massimo" : null,
              ItemId.antidoto => mine['stato'] == null ? 'Nessuno status da rimuovere' : null,
              _ => null,
            };
            final sub = switch (it) {
              ItemId.pozione => '+$kPotionHeal PS, richiede il turno',
              ItemId.superPozione => '+$kSuperPotionHeal PS, richiede il turno',
              ItemId.elisir => '+$kEnergyElixir energie, richiede il turno',
              _ => 'Toglie veleno, rallentamento e indebolimento, richiede il turno',
            };
            return _ActionTile(
              title: '${def.name}  ×$qty',
              subtitle: sub,
              icon: def.icon,
              image: ItemImage(def, size: 40),
              colors: def.colors,
              selected: sel && onPick == null,
              dimmed: (locked && !sel) || why != null,
              expanded: onPick == null ? footer(sel, def.colors) : null,
              onTap: locked
                  ? null
                  : () => why != null
                      ? snack(context, why)
                      : (onPick ?? () => _select('item', move: it.name))(),
            );
          }

          final smoke = tour ? 0 : inv['repellente'] ?? 0;
          Widget smokeTile({VoidCallback? before}) => _ActionTile(
                title: 'Cristallo di fumo  ×$smoke',
                subtitle: 'Termina subito lo scontro',
                icon: Icons.logout,
                image: ItemImage(itemDef(ItemId.repellente), size: 40),
                colors: itemDef(ItemId.repellente).colors,
                dimmed: smoke <= 0,
                onTap: smoke <= 0
                    ? null
                    : () {
                        before?.call();
                        _flee(myKey);
                      },
              );

          // le abilità da lotta che hai sbloccato: una volta per lotta, richiedono il turno (ti lasciano allo scoperto)
          final myAbilities = [for (final k in ((mine['battle_abilities'] as List?) ?? const [])) '$k'];
          final pvp = BattleService.isPvp(d);
          Widget abilityTile(String key, {VoidCallback? onPick}) {
            final def = abilityDef(key)!;
            final why = inBattleAbilityBlock(key, mine, pvp: pvp);
            final sel = isSel('ability', key);
            final cs = typeColors(def.type);
            final fam = familyOfType(def.type);
            return _ActionTile(
              title: why == null ? def.name : '${def.name} · $why',
              subtitle: '${tour ? tourAbilityText(key) : kInBattleAbilityText[key]} Richiede il turno.',
              icon: Icons.auto_awesome,
              image: fam != null ? FamilyIcon(fam, size: 34) : TypeIcon(def.type, size: 34),
              colors: cs,
              selected: sel && onPick == null,
              dimmed: (locked && !sel) || why != null,
              expanded: onPick == null ? footer(sel, cs) : null,
              onTap: locked
                  ? null
                  : () => why != null ? snack(context, why) : (onPick ?? () => _select('ability', move: key))(),
            );
          }

          final exposedNote = 'Usarla richiede il turno: niente Difesa né Schiva, l’attacco dell’avversario ti prende pieno. '
              '${tour ? 'Una volta in tutto il torneo.' : 'Ognuna una volta per lotta.'}';

          // i pannelli con gli strumenti e le abilità: li aprono i bottoni in orizzontale e il messaggio a inizio lotta
          const crystals = {ItemId.caramella: 'candy'};
          final prefightCount = turn == 0
              ? crystals.entries.where((e) => mine[e.value] != true).fold<int>(0, (n, e) => n + (inv[e.key.name] ?? 0))
              : 0;
          final count = usable.fold<int>(0, (n, it) => n + (inv[it.name] ?? 0)) + smoke + prefightCount;
          void openItems() => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (sheet) => SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                      Text('Oggetti', style: TextStyle(color: Pal.ink, fontSize: 20, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      if (usable.isEmpty)
                        Text('Nessuno strumento da usare in lotta', style: TextStyle(color: Pal.sub))
                      else
                        for (final it in usable)
                          itemTile(it, onPick: () {
                            Navigator.of(sheet).pop();
                            if (!isSel('item', it.name)) _select('item', move: it.name);
                          }),
                      if (!tour || turn == 0) const SectionTitle('Uso immediato'),
                      if (turn == 0) _prefight(_battleId!, myKey, mine, tour: tour),
                      if (!tour) smokeTile(before: () => Navigator.of(sheet).pop()),
                    ]),
                  ),
                ),
              );

          void openAbilities() => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (sheet) => SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                      Text('Abilità', style: TextStyle(color: Pal.ink, fontSize: 20, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(exposedNote, style: TextStyle(color: Pal.sub, fontSize: 12)),
                      const SizedBox(height: 8),
                      for (final k in myAbilities)
                        abilityTile(k, onPick: () {
                          Navigator.of(sheet).pop();
                          if (!isSel('ability', k)) _select('ability', move: k);
                        }),
                    ]),
                  ),
                ),
              );
          final readyAbilities = myAbilities.where((k) => inBattleAbilityBlock(k, mine, pvp: pvp) == null).length;
          // inizio della lotta: se sei debole al tipo dell'avversario lo dice, una volta per lotta
          final weakTo = BattleService.weakAgainst(mine, opp);
          if (turn == 0 && weakTo.isNotEmpty && snap.hasData && !locked && _weakSeen.add('$_battleId:$me')) {
            final id = _battleId;
            WidgetsBinding.instance.addPostFrameCallback((_) async {
              if (!mounted) return;
              final pick = await showWeaknessPopup(context, weakTo, items: count > 0, abilities: readyAbilities > 0);
              if (!mounted || _battleId != id || _turnSeen != 0 || _sending) return;
              if (pick == 'items') openItems();
              if (pick == 'abilities') openAbilities();
            });
          }

          if (!wide) {
            return Column(children: [
              const SectionTitle('Scegli la tua azione'),
              Padding(
                padding: EdgeInsets.only(left: 4, bottom: 2),
                child: Text("Tocca un'azione: sotto si apre il pulsante Conferma.", style: TextStyle(color: Pal.sub, fontSize: 12)),
              ),
              _SuggestedKind(distance: distance),
              ...actions,
              for (final it in usable) itemTile(it),
              if (myAbilities.isNotEmpty) ...[
                const SectionTitle('Abilità'),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 4),
                  child: Text(exposedNote, style: TextStyle(color: Pal.sub, fontSize: 12)),
                ),
                for (final k in myAbilities) abilityTile(k),
              ],
              if (!tour || turn == 0) const SectionTitle('Uso immediato'),
              if (turn == 0) _prefight(_battleId!, myKey, mine, tour: tour),
              if (!tour) Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: smokeTile())]),
            ]);
          }

          // in orizzontale: tutto in una schermata. Le azioni in una griglia di schede compatte, gli strumenti dietro
          // il bottone Oggetti (con quanti ce ne sono), un solo Conferma in fondo
          final pickedItem = chosenAction == 'item' && chosenMove != null && chosenMove != ItemId.pokeball.name
              ? ItemId.values.where((i) => i.name == chosenMove).firstOrNull
              : null;
          // le scelte possibili: in griglia finché non scegli; poi la scelta si apre al centro e le altre diventano
          // rombi con la sola icona sul lato
          final opts = <_WideOpt>[];
          for (final e in moves.entries) {
            final dmg = (e.value['Dmg'] as num?)?.round() ?? 1;
            final cost = energyCostForDmg(dmg);
            final act = e.value['MoveTypo'] == 'Speciale' ? 'attackSpec' : 'attack';
            final type = cap((e.value['MoveType'] ?? 'Normale').toString());
            final fam = familyOfType(type);
            final noEnergy = energy < cost;
            final suggested = (act == 'attackSpec') == (distance != kNear);
            final typeMod = BattleService.ownTypeModifier(mine, type);
            final effect =
                BattleService.effectText(e.value['AltEffect'] as String?, dmg: dmg, stat: e.value['targetStat'] as String?);
            final perc = (e.value['AltStatusPerc'] as num?)?.toDouble() ?? 0;
            opts.add(_WideOpt(
              selected: isSel(act, e.key),
              title: (e.value['MoveName'] ?? e.key).toString(),
              subtitle: '${act == 'attackSpec' ? 'Magica' : 'Fisica'} · danno ${moveDamageRange(dmg, typeMod: typeMod)}${suggested ? ' · suggerita' : ''}',
              colors: typeColors(type),
              icon: fam != null ? FamilyIcon(fam, size: 26) : TypeIcon(type, size: 26),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                EnergyGlyph(height: 14, color: Colors.white),
                const SizedBox(width: 2),
                Text('$cost', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
              ]),
              dimmed: noEnergy,
              suggested: suggested,
              moveCost: cost,
              details: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  InfoChip(type, color: Colors.white),
                  InfoChip('Danno ${moveDamageRange(dmg, typeMod: typeMod)}', color: Colors.white),
                  InfoChip(act == 'attackSpec' ? 'Magica' : 'Fisica', color: Colors.white),
                  if (suggested) const InfoChip('Suggerita', color: Colors.white),
                  InfoChip('$cost', color: Colors.white, leading: EnergyGlyph(height: 14, color: Colors.white)),
                ]),
                const SizedBox(height: 8),
                Text(moveEnergyLine(dmg, have: energy),
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
                Text(moveDamageLine(dmg, typeMod: typeMod),
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
                Text(kMoveDamageNote, style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 12)),
                const SizedBox(height: 6),
                Text(
                  act == 'attackSpec'
                      ? 'Mossa magica: rende di più da Lontano.'
                      : 'Mossa fisica: rende di più da Vicino.',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
                if (effect != null) ...[
                  const SizedBox(height: 6),
                  Text(effect, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                  Text(BattleService.effectOdds(perc), style: const TextStyle(color: Colors.white, fontSize: 13)),
                ],
              ],
              onTap: () => noEnergy ? snack(context, 'Energia insufficiente (hai $energy, servono $cost)') : _select(act, move: e.key),
            ));
          }
          opts.add(_WideOpt(
            selected: isSel('defense'),
            title: 'Difesa',
            subtitle: 'Danno dimezzato, +3 energie',
            colors: const [Color(0xFF5BC236), Color(0xFFA6E08C)],
            icon: const _ActionGlyph('difesa', size: 26),
            details: const [
              Text('Questo turno prendi metà del danno e recuperi 3 energie.', style: TextStyle(color: Colors.white, fontSize: 13)),
            ],
            onTap: () => _select('defense'),
          ));
          opts.add(_WideOpt(
            selected: isSel('dodge'),
            title: 'Schiva',
            subtitle: noDodge ?? 'Evita i colpi non imbloccabili, +$kDodgeEnergy energia',
            dimmed: noDodge != null,
            colors: const [Color(0xFF757575), Color(0xFFBDBDBD)],
            icon: const _ActionGlyph('schiva', size: 26),
            details: [
              Text('Eviti i colpi che non sono imbloccabili e recuperi $kDodgeEnergy energia. Se riesce, scegli la distanza:',
                  style: const TextStyle(color: Colors.white, fontSize: 13)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final o in const [('away', 'Allontanati'), ('closer', 'Avvicinati'), ('stay', 'Resta')])
                  ChoiceChip(
                    label: Text(o.$2),
                    selected: (mineReady ? '${mine['dodge_move'] ?? 'stay'}' : _dodgeMove) == o.$1,
                    onSelected: locked ? null : (_) => setState(() => _dodgeMove = o.$1),
                  ),
              ]),
            ],
            onTap: () => noDodge != null ? snack(context, noDodge) : _select('dodge'),
          ));
          if (d['wild'] == true && (inv[ItemId.pokeball.name] ?? 0) > 0 && ((opp['current_hp'] as num?)?.round() ?? 0) > 0) {
            opts.add(_WideOpt(
              selected: isSel('item', ItemId.pokeball.name),
              title: 'Prisma ×${inv[ItemId.pokeball.name]}',
              subtitle: 'Cattura con d20 ≥ ${catchCd(opp)}',
              colors: itemDef(ItemId.pokeball).colors,
              icon: ItemImage(itemDef(ItemId.pokeball), size: 28),
              details: [
                Text(
                    'Cattura con d20 ≥ ${catchCd(opp)} (i suoi PS attuali). Se fallisce il Prisma è perso e il selvatico agisce.',
                    style: const TextStyle(color: Colors.white, fontSize: 13)),
              ],
              onTap: () => _select('item', move: ItemId.pokeball.name),
            ));
          }
          // Oggetti: apre il pannello; lo strumento scelto lì si apre al centro come le altre scelte
          opts.add(_WideOpt(
            selected: pickedItem != null,
            title: pickedItem != null ? itemDef(pickedItem).name : 'Oggetti',
            subtitle: pickedItem != null ? 'Tocca il rombo della borsa per cambiarlo' : 'Strumenti e Cristallo di fumo',
            colors: pickedItem != null ? itemDef(pickedItem).colors : const [Color(0xFF8D6E63), Color(0xFFBCAAA4)],
            icon: Image.asset('assets/images/icons/borsa.png', width: 26, height: 26, color: Colors.white),
            badge: count,
            details: [
              if (pickedItem != null)
                Text(
                    switch (pickedItem) {
                      ItemId.pozione => '+$kPotionHeal PS. Usarla richiede il turno.',
                      ItemId.superPozione => '+$kSuperPotionHeal PS. Usarla richiede il turno.',
                      ItemId.elisir => '+$kEnergyElixir energie. Usarlo richiede il turno.',
                      _ => 'Toglie veleno, rallentamento e indebolimento. Usarlo richiede il turno.',
                    },
                    style: const TextStyle(color: Colors.white, fontSize: 13)),
            ],
            onTap: openItems,
          ));
          // Abilità: come gli Oggetti, un pannello con quelle da lotta; la scelta si apre al centro
          if (myAbilities.isNotEmpty) {
            final picked = chosenAction == 'ability' ? chosenMove : null;
            final pdef = picked == null ? null : abilityDef(picked);
            opts.add(_WideOpt(
              selected: pdef != null,
              title: pdef?.name ?? 'Abilità',
              subtitle: pdef != null ? 'Tocca il rombo per cambiarla' : (tour ? 'Una volta in tutto il torneo' : 'Una volta per lotta, richiede il turno'),
              colors: pdef != null ? typeColors(pdef.type) : const [Color(0xFF5E35B1), Color(0xFF9575CD)],
              icon: const Icon(Icons.auto_awesome, color: Colors.white, size: 24),
              badge: readyAbilities,
              details: [
                if (picked != null) ...[
                  Text(tour ? tourAbilityText(picked) : kInBattleAbilityText[picked] ?? '', style: const TextStyle(color: Colors.white, fontSize: 13)),
                  const SizedBox(height: 6),
                ],
                Text(exposedNote, style: const TextStyle(color: Colors.white, fontSize: 13)),
              ],
              onTap: openAbilities,
            ));
          }
          // il racconto del turno: una scelta tra le altre (si legge in un popup), per lasciare spazio a sinistra
          final logText = (d['last_turn_log'] ?? '').toString().trim();
          if (logText.isNotEmpty) {
            opts.add(_WideOpt(
              selected: false,
              title: turn == 0 ? 'Inizio della lotta' : 'Racconto del turno $turn',
              subtitle: logText.split('\n').first,
              colors: const [Pal.accent, Color(0xFF9C7BE0)],
              icon: const Icon(Icons.notes, color: Colors.white, size: 24),
              info: true,
              onTap: () => showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(turn == 0 ? 'Inizio della lotta' : 'Turno $turn'),
                  content: SingleChildScrollView(child: Text(logText, style: const TextStyle(height: 1.4))),
                  actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Chiudi'))],
                ),
              ),
            ));
          }

          // la barra in fondo alla scheda aperta: boost, Conferma o lo stato della scelta
          final sel = opts.where((o) => o.selected).firstOrNull;
          final Widget bar;
          if (resolving) {
            bar = const _BarNote(text: '⚔️  Risoluzione del turno…', progress: true, light: true);
          } else if (locked) {
            bar = _BarNote(
                text: '${_sending && !mineReady ? 'Invio della scelta…' : 'Scelta inviata'} · '
                    '${oppReady ? '$oppLabel ha scelto' : '$oppLabel sta ancora scegliendo…'}',
                progress: true,
                light: true);
          } else {
            final mc = sel?.moveCost;
            final boostWhy = mc == null
                ? null
                : boostUsed
                    ? 'già usato in questa lotta'
                    : energy < mc * kBoostCostFactor
                        ? 'servono ${mc * kBoostCostFactor} energie'
                        : null;
            bar = Row(children: [
              // il boost al massimo metà della barra (il testo si taglia): Conferma resta sempre premibile
              if (mc != null)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      avatar: Icon(Icons.bolt, size: 18, color: _boost ? Pal.warn : Pal.sub),
                      label: Text(boostWhy == null ? 'Boost ×$kBoostDamageFactor (${mc * kBoostCostFactor})' : 'Boost: $boostWhy',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      selected: _boost && boostWhy == null,
                      onSelected: boostWhy == null ? (v) => setState(() => _boost = v) : null,
                    ),
                  ),
                ),
              Expanded(
                child: DropButton(
                  label: _boost && mc != null ? 'Conferma ×$kBoostDamageFactor' : 'Conferma',
                  icon: _boost && mc != null ? Icons.bolt : Icons.check,
                  colors: const [Color(0xFF2B2B3A), Color(0xFF55556A)],
                  height: 46,
                  onTap: () => _confirm(myKey, me),
                ),
              ),
            ]);
          }

          return _WideChoicePanel(
            opts: opts,
            bar: bar,
            locked: locked,
            hint: _suggestText(distance),
            onClose: () => setState(() {
              _selAction = null;
              _selMove = null;
              _boost = false;
            }),
          );
        },
      );
    }

    if (wide) {
      // in orizzontale, tutto in una schermata: a sinistra turno, distanza, i due combattenti (la scheda si illumina
      // quando ha scelto) e il racconto del turno (si apre toccandolo); a destra le azioni
      final special = over || mine['cloverAsk'] != null || d['catchPending'] is Map;
      final sideW = min(380.0, MediaQuery.sizeOf(context).width * 0.4);
      Widget card(Map<String, dynamic> p, bool glow) => BattleCard(
          player: p,
          glow: glow,
          statusText: p['stato'] is Map ? Combatant._statoText(p['stato'] as Map) : null,
          buffs: _buffs(p));
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: sideW,
          child: LayoutBuilder(builder: (context, box) {
            // le schede hanno le proporzioni del disegno; se lo schermo è basso si abbassano per starci tutte e due
            const headH = 40.0, pad = 10.0;
            final boardH = board == null ? 0.0 : 44.0;
            final free = (box.maxHeight - headH - boardH - BattleDistance.height - 3 * pad) / 2;
            final cardW = sideW - 2 * pad;
            final cardH = max(96.0, min(free, BattleCard.heightFor(cardW)));
            // scorre solo sugli schermi più bassi (o se la lavagna va a capo)
            return SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  height: headH,
                  child: Row(children: [
                    if (widget.onHide != null)
                      IconButton(
                        tooltip: 'Torna al Tavolo (la lotta resta aperta)',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.arrow_back),
                        onPressed: widget.onHide,
                      ),
                    Text(over ? 'Lotta finita' : 'Turno ${turn + 1}',
                        style: TextStyle(color: Pal.ink, fontSize: 16, fontWeight: FontWeight.w800)),
                  ]),
                ),
                if (board != null) board,
                Padding(
                  padding: const EdgeInsets.fromLTRB(pad, 4, pad, pad),
                  child: SizedBox(height: cardH, child: card(opp, !over && oppReady)),
                ),
                over ? const SizedBox(height: BattleDistance.height) : BattleDistance(near: distance == kNear),
                Padding(
                  padding: const EdgeInsets.fromLTRB(pad, 6, pad, pad),
                  child: SizedBox(height: cardH, child: card(mine, !over && (mineReady || _sending))),
                ),
              ]),
            );
          }),
        ),
        const SizedBox(width: 14),
        Expanded(child: special ? SingleChildScrollView(child: choices) : choices),
      ]);
    }

    return Column(
      children: [
        header,
        if (board != null) board,
        // mentre scegli l'azione i due combattenti si riducono a strisce (come la barra del Pokémon nella home);
        // a ogni nuovo turno tornano grandi per vedere com'è andata
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 280),
          sizeCurve: Curves.easeInOut,
          crossFadeState: !over && (chosenAction != null || mineReady || _sending)
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          firstChild: Column(children: [
            Combatant(player: opp, colors: oppColors, tag: oppLabel),
            Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Text('VS', style: TextStyle(color: Pal.sub, fontWeight: FontWeight.w800, letterSpacing: 2)),
            ),
            Combatant(player: mine, colors: myColors, tag: 'Tu'),
          ]),
          // le strisce stanno fissate in alto nella Home (BattleStripsHeader), con la distanza tra le due
          secondChild: const SizedBox(width: double.infinity),
        ),
        log,
        choices,
      ],
    );
  }
}

/// Il pannello delle scelte in orizzontale: senza scelta tutte in griglia; con la scelta, al centro la scheda aperta
/// e a lato tutte le scelte come rombi (quella fatta più grande).
class _WideChoicePanel extends StatelessWidget {
  final List<_WideOpt> opts;
  final Widget bar;
  final bool locked;
  final String hint;
  final VoidCallback onClose;
  const _WideChoicePanel({required this.opts, required this.bar, required this.locked, required this.hint, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final sel = opts.where((o) => o.selected).firstOrNull;
    return LayoutBuilder(builder: (context, box) {
      const gap = 8.0;
      if (sel == null) {
        // nessuna scelta: tutte le schede in griglia, sotto il suggerimento
        const noteH = 48.0;
        final rows = (opts.length / 2).ceil();
        final rowH = min(80.0, (box.maxHeight - noteH - gap * rows) / rows).clamp(40.0, 80.0);
        Widget tile(_WideOpt o) => _CompactTile(
              title: o.title,
              subtitle: o.subtitle,
              colors: o.colors,
              leading: o.icon,
              trailing: o.trailing,
              badge: o.badge,
              suggested: o.suggested && !locked,
              dimmed: (locked && !o.info) || o.dimmed,
              onTap: locked && !o.info ? null : o.onTap,
            );
        return Column(children: [
          for (var r = 0; r < rows; r++)
            Padding(
              padding: const EdgeInsets.only(bottom: gap),
              child: SizedBox(
                height: rowH,
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: tile(opts[r * 2])),
                  const SizedBox(width: gap),
                  Expanded(child: r * 2 + 1 < opts.length ? tile(opts[r * 2 + 1]) : const SizedBox.shrink()),
                ]),
              ),
            ),
          // la nota in fondo prende lo spazio che resta: se il testo va a capo e non ci sta, si rimpicciolisce
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  width: box.maxWidth,
                  child: locked ? bar : _BarNote(text: 'Scegli una mossa o un’azione', hint: hint),
                ),
              ),
            ),
          ),
        ]);
      }
      // scelta fatta: al centro la scheda aperta, a lato le altre come rombi
      final others = opts; // anche la scelta fatta resta tra i rombi (un po' più grande)
      // ogni rombo ha la sua fascia; quello scelto (1,25 volte, ruotato: lato × 1,42) ci deve stare intero
      final slot = min(72.0, box.maxHeight / max(1, others.length));
      final dia = min(40.0, slot / (1.25 * 1.42 * 1.04));
      // la scheda aperta cresce dal punto della griglia dov'era la scelta toccata (solo all'apertura:
      // passando da un rombo all'altro la Row resta e l'animazione non riparte)
      final idx = opts.indexOf(sel);
      final rowsN = (opts.length / 2).ceil();
      final origin = Alignment(idx.isEven ? -0.6 : 0.6, rowsN <= 1 ? 0 : -1 + 2 * (idx ~/ 2) / (rowsN - 1));
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            builder: (context, v, child) => Opacity(
              opacity: v.clamp(0.0, 1.0),
              child: Transform.scale(scale: 0.4 + 0.6 * v, alignment: origin, child: child),
            ),
            child: _ChoiceCard(
            opt: sel,
            sealed: locked,
            bar: bar,
            onClose: locked ? null : onClose,
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: dia * 1.25 * 1.5,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < others.length; i++)
              SizedBox(
                height: slot,
                child: Center(
                  child: _SlideIn(index: i, child: _Diamond(
                    size: identical(others[i], sel) ? dia * 1.25 : dia,
                    colors: others[i].colors,
                    icon: others[i].icon,
                    badge: others[i].badge,
                    tooltip: others[i].title,
                    chosen: identical(others[i], sel),
                    sealed: locked,
                    suggested: others[i].suggested && !locked,
                    dimmed: (locked && !identical(others[i], sel) && !others[i].info) || others[i].dimmed,
                    onTap: locked && !others[i].info ? null : others[i].onTap,
                  )),
                ),
              ),
          ]),
        ),
      ]);
    });
  }
}

/// Il pannello delle scelte con [moves] mosse finte più Difesa, Schiva, Oggetti e il racconto (per i test degli
/// overflow): [selected] è l'indice della scelta aperta (null: la griglia).
@visibleForTesting
Widget debugWideChoicePanel({int moves = 4, int? selected, bool locked = false, bool prisma = true, bool abilities = true}) {
  final opts = <_WideOpt>[];
  void add(String title, String sub, {bool suggested = false, bool info = false, int? badge, int? cost}) => opts.add(_WideOpt(
        selected: opts.length == selected,
        title: title,
        subtitle: sub,
        colors: typeColors('Lotta'),
        icon: const Icon(Icons.flash_on, color: Colors.white),
        trailing: cost == null ? null : Text('$cost⚡', style: const TextStyle(color: Colors.white)),
        details: [Text('Una descrizione lunga della scelta, ' * 6, style: const TextStyle(color: Colors.white))],
        suggested: suggested,
        info: info,
        badge: badge,
        moveCost: cost,
        onTap: () {},
      ));
  for (var i = 0; i < moves; i++) {
    add('Mossa dal nome molto lungo numero ${i + 1}', 'Lotta · 18 danni · Fisica', suggested: i.isEven, cost: 3);
  }
  add('Difesa', 'Dimezza il danno');
  add('Schiva', 'Prova a evitare il colpo');
  if (prisma) add('Prisma', 'Lancia la sfera');
  add('Oggetti', 'Strumenti della borsa', badge: 12);
  if (abilities) add('Abilità', 'Una volta per lotta, richiede il turno', badge: 2);
  add('Racconto del turno 12', 'Machamp usa Sottomissione…', info: true);
  return _WideChoicePanel(
    opts: opts,
    locked: locked,
    hint: _suggestText(kNear),
    onClose: () {},
    bar: locked
        ? const _BarNote(text: 'Scelta inviata · Capopalestra sta ancora scegliendo…', progress: true, light: true)
        : Row(children: [
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  avatar: const Icon(Icons.bolt, size: 18),
                  label: const Text('Boost: servono 6 energie', maxLines: 1, overflow: TextOverflow.ellipsis),
                  selected: false,
                  onSelected: (_) {},
                ),
              ),
            ),
            Expanded(child: DropButton(label: 'Conferma', icon: Icons.check, colors: const [Color(0xFF2B2B3A), Color(0xFF55556A)], height: 46, onTap: () {})),
          ]),
  );
}

/// "Fisiche da Vicino, magiche da Lontano" (per la barra in fondo, in orizzontale).
String _suggestText(String distance) =>
    distance == kNear ? 'Da Vicino conviene una mossa fisica' : 'Da Lontano conviene una mossa magica';

/// Scheda compatta della lotta in orizzontale (mossa, Difesa, Schiva, Prisma, Oggetti).
class _CompactTile extends StatelessWidget {
  final String title, subtitle;
  final List<Color> colors;
  final Widget leading;
  final Widget? trailing;
  final int? badge;
  final bool dimmed;
  final VoidCallback? onTap;
  const _CompactTile({
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.leading,
    this.trailing,
    this.badge,
    this.dimmed = false,
    this.suggested = false,
    this.onTap,
  });

  final bool suggested;
  bool get selected => false;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: dimmed ? 0.45 : 1,
        child: Stack(clipBehavior: Clip.none, children: [
          if (suggested) Positioned.fill(child: _PulseGlow(radius: BorderRadius.circular(16))),
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: onTap,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [colors.first, lighten(colors.last, 0.15)]),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: selected ? Colors.white : Colors.transparent, width: 3),
                    boxShadow: [
                      if (selected) BoxShadow(color: colors.first.withOpacity(0.6), blurRadius: 14, spreadRadius: 1),
                    ],
                  ),
                  child: LayoutBuilder(builder: (context, c) => Row(children: [
                    SizedBox(width: 30, child: Center(child: leading)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
                        // schede basse (schermi piccoli): solo il titolo
                        if (c.maxHeight >= 36)
                          Text(subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 11.5)),
                      ]),
                    ),
                    if (trailing != null) trailing!,
                  ])),
                ),
              ),
            ),
          ),
          if (badge != null)
            Positioned(
              right: -4,
              top: -6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: badge! > 0 ? Pal.bad : Pal.neutral.first,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Text('$badge', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900)),
              ),
            ),
        ]),
      );
}

/// Una scelta della lotta in orizzontale: scheda in griglia, scheda aperta al centro o rombo a lato.
class _WideOpt {
  final bool selected, dimmed;
  final String title, subtitle;
  final List<Color> colors;
  final Widget icon;
  final Widget? trailing;
  final int? badge;
  final int? moveCost; // solo le mosse (per il boost)
  final bool suggested; // consigliata alla distanza attuale: luce gialla che pulsa
  final bool info; // non è un'azione (il racconto del turno): si apre anche dopo la conferma
  final List<Widget> details;
  final VoidCallback onTap;
  const _WideOpt({
    this.suggested = false,
    this.info = false,
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.icon,
    required this.onTap,
    this.details = const [],
    this.trailing,
    this.badge,
    this.moveCost,
    this.dimmed = false,
  });
}

/// La scelta aperta al centro: titolo, descrizione, opzioni e in fondo Conferma (o lo stato).
/// Cambiando scelta il contenuto sfuma nel nuovo; alla conferma ([sealed]) lampo bianco e bordo dorato.
class _ChoiceCard extends StatefulWidget {
  final _WideOpt opt;
  final Widget bar;
  final bool sealed; // scelta confermata (o in invio)
  final VoidCallback? onClose; // torna alla griglia (deseleziona)
  const _ChoiceCard({required this.opt, required this.bar, this.sealed = false, this.onClose});

  @override
  State<_ChoiceCard> createState() => _ChoiceCardState();
}

class _ChoiceCardState extends State<_ChoiceCard> with SingleTickerProviderStateMixin {
  late final AnimationController _flash =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 350), value: 1);

  @override
  void didUpdateWidget(_ChoiceCard old) {
    super.didUpdateWidget(old);
    if (widget.sealed && !old.sealed) _flash.forward(from: 0);
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opt = widget.opt;
    const gold = Color(0xFFFFD54F);
    final content = Column(
      key: ValueKey(opt.title),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          SizedBox(width: 34, child: Center(child: opt.icon)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(opt.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
          ),
          if (opt.trailing != null) opt.trailing!,
          if (widget.onClose != null)
            IconButton(
              tooltip: 'Torna alle scelte',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: widget.onClose,
            ),
        ]),
        const SizedBox(height: 6),
        Expanded(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(opt.subtitle, style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 12.5)),
              const SizedBox(height: 8),
              ...opt.details,
            ]),
          ),
        ),
      ],
    );
    return Stack(children: [
      Positioned.fill(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [opt.colors.first, lighten(opt.colors.last, 0.15)]),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: widget.sealed ? gold : Colors.white, width: 3),
            boxShadow: [
              BoxShadow(
                color: widget.sealed ? gold.withOpacity(0.55) : opt.colors.first.withOpacity(0.45),
                blurRadius: 16,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                layoutBuilder: (current, previous) =>
                    Stack(fit: StackFit.expand, children: [...previous, if (current != null) current]),
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(a),
                    child: child,
                  ),
                ),
                child: content,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: Pal.card, borderRadius: BorderRadius.circular(14)),
              child: widget.bar,
            ),
          ]),
        ),
      ),
      // il lampo della conferma
      Positioned.fill(
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _flash,
            builder: (context, _) => _flash.value >= 1
                ? const SizedBox.shrink()
                : DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.7 * (1 - Curves.easeOut.transform(_flash.value))),
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
          ),
        ),
      ),
    ]);
  }
}

/// Entrata di un rombo: scivola da destra crescendo, un poco dopo quello sopra (solo la prima volta).
class _SlideIn extends StatelessWidget {
  final int index;
  final Widget child;
  const _SlideIn({required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    final start = min(0.45, index * 0.06);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 340),
      curve: Interval(start, start + 0.55, curve: Curves.easeOutBack),
      builder: (context, v, child) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(40 * (1 - v), 0),
          child: Transform.scale(scale: 0.5 + 0.5 * v, child: child),
        ),
      ),
      child: child,
    );
  }
}

/// Una scelta ridotta a rombo con la sola icona (a lato della scelta aperta).
class _Diamond extends StatelessWidget {
  final double size;
  final List<Color> colors;
  final Widget icon;
  final int? badge;
  final String tooltip;
  final bool dimmed;
  final VoidCallback? onTap;
  const _Diamond({
    required this.size,
    required this.colors,
    required this.icon,
    required this.tooltip,
    this.badge,
    this.dimmed = false,
    this.chosen = false,
    this.sealed = false,
    this.suggested = false,
    this.onTap,
  });

  final bool sealed; // scelta confermata: il bordo della scelta fatta diventa dorato
  final bool chosen; // la scelta fatta: bordo bianco
  final bool suggested; // consigliata: luce gialla che pulsa

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween<double>(end: size),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutBack,
        builder: (context, s, _) => _build(s),
      );

  Widget _build(double size) => Tooltip(
        message: tooltip,
        child: Opacity(
          opacity: dimmed ? 0.45 : 1,
          child: GestureDetector(
            onTap: onTap,
            child: SizedBox(
              width: size * 1.42,
              height: size * 1.42,
              child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                Transform.rotate(
                  angle: pi / 4,
                  child: Stack(clipBehavior: Clip.none, children: [
                    if (suggested)
                      Positioned.fill(child: _PulseGlow(radius: BorderRadius.circular(size * 0.18))),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [colors.first, lighten(colors.last, 0.15)]),
                        borderRadius: BorderRadius.circular(size * 0.18),
                        border: Border.all(
                            color: chosen ? (sealed ? const Color(0xFFFFD54F) : Colors.white) : Colors.transparent, width: 3),
                        boxShadow: [
                          BoxShadow(color: colors.first.withOpacity(chosen ? 0.6 : 0.35), blurRadius: chosen ? 12 : 6, offset: const Offset(0, 2)),
                        ],
                      ),
                    ),
                  ]),
                ),
                SizedBox(width: size * 0.62, height: size * 0.62, child: FittedBox(child: icon)),
                if (badge != null)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: badge! > 0 ? Pal.bad : Pal.neutral.first,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Text('$badge', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      );
}

/// Una riga di stato al posto del Conferma (in orizzontale).
class _BarNote extends StatelessWidget {
  final String text;
  final String? hint;
  final bool progress;
  final bool light; // dentro la scheda aperta (fondo chiaro)
  const _BarNote({required this.text, this.hint, this.progress = false, this.light = false});

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(text, textAlign: TextAlign.center, style: TextStyle(color: Pal.ink, fontWeight: FontWeight.w800)),
        if (hint != null) Text(hint!, textAlign: TextAlign.center, style: TextStyle(color: Pal.sub, fontSize: 12)),
        if (progress) ...[const SizedBox(height: 6), const LinearProgressIndicator(minHeight: 4)],
      ]);
}

/// Luce gialla che pulsa dietro una scelta consigliata (fisica da Vicino, magica da Lontano).
class _PulseGlow extends StatefulWidget {
  final BorderRadius radius;
  const _PulseGlow({required this.radius});
  @override
  State<_PulseGlow> createState() => _PulseGlowState();
}

class _PulseGlowState extends State<_PulseGlow> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: widget.radius,
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFFFD54F).withOpacity(0.35 + 0.5 * _c.value),
                blurRadius: 8 + 12 * _c.value,
                spreadRadius: 1 + 4 * _c.value,
              ),
            ],
          ),
        ),
      );
}

/// Lotta in orizzontale: schermo più largo che alto (e almeno 600 punti). A sinistra le schede dei combattenti,
/// a destra le azioni; gli strumenti dietro il bottone Oggetti.
bool battleWide(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return s.width > s.height && s.width >= 600;
}


// ======================================================================
//  Widget di supporto
// ======================================================================

/// Testata del turno: numero, fase e chi ha già scelto.
/// "Vicino / Lontano" tra il tuo Pokémon e quello avversario (pilot-2.md 1.4). Icone provvisorie.
class _DistanceBar extends StatelessWidget {
  final String distance;
  const _DistanceBar({required this.distance});

  static const double height = 34;

  @override
  Widget build(BuildContext context) {
    final near = distance == kNear;
    final c = near ? Pal.warn : Pal.sub;
    Widget line() => Expanded(child: Container(height: 2, color: c.withOpacity(0.35)));
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(children: [
        line(),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 8),
          padding: const EdgeInsets.fromLTRB(10, 3, 12, 3),
          decoration: BoxDecoration(
            color: Pal.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: c.withOpacity(0.6), width: 1.5),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(near ? Icons.compress : Icons.open_in_full, size: 16, color: c),
            const SizedBox(width: 6),
            Text(near ? 'Vicini' : 'Lontani', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
          ]),
        ),
        line(),
      ]),
    );
  }
}

/// Sotto "Scegli la tua azione": quale tipo di mossa conviene alla distanza attuale.
class _SuggestedKind extends StatelessWidget {
  final String distance;
  const _SuggestedKind({required this.distance});

  @override
  Widget build(BuildContext context) {
    final near = distance == kNear;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(0, 6, 0, 4),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: Pal.ok.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Pal.ok.withOpacity(0.4)),
      ),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(
              text: near ? 'Suggerita: mossa fisica. ' : 'Suggerita: mossa magica. ',
              style: const TextStyle(fontWeight: FontWeight.w800, color: Pal.ok)),
          TextSpan(
              text: near
                  ? 'Siete Vicini: le mosse magiche hanno −$kDistancePenalty al dado.'
                  : 'Siete Lontani: le mosse fisiche sono una carica, −$kDistancePenalty al dado e poi siete Vicini.'),
        ]),
        style: TextStyle(fontSize: 12.5, color: Pal.ink),
      ),
    );
  }
}

class _TurnHeader extends StatelessWidget {
  final int turn;
  final bool over, resolving, mineReady, oppReady;
  final String oppLabel;
  const _TurnHeader({
    required this.turn,
    required this.over,
    required this.resolving,
    required this.mineReady,
    required this.oppReady,
    required this.oppLabel,
  });

  Widget _pill(String who, bool ready, String waiting, String done) {
    final c = ready ? Pal.ok : Pal.warn;
    return Expanded(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: c.withOpacity(0.12), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          ready
              ? Icon(Icons.check_circle, size: 20, color: c)
              : SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2.5, color: c)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(who, style: TextStyle(fontSize: 11, color: Pal.sub, fontWeight: FontWeight.w700)),
              Text(ready ? done : waiting,
                  style: TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w700),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phase = over
        ? 'Scontro concluso'
        : resolving
            ? 'Risoluzione del turno…'
            : mineReady
                ? "Attendi l'avversario"
                : 'Tocca a te: scegli e conferma';
    return DropCard(
      leaf: false,
      margin: const EdgeInsets.only(top: 4, bottom: 6),
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        Row(children: [
          Text('Turno $turn', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(phase,
                  key: ValueKey(phase),
                  textAlign: TextAlign.right,
                  style: TextStyle(color: Pal.sub, fontWeight: FontWeight.w600, fontSize: 13)),
            ),
          ),
        ]),
        if (!over) ...[
          const SizedBox(height: 10),
          Row(children: [
            _pill('TU', mineReady, 'sta scegliendo…', 'ha scelto'),
            const SizedBox(width: 8),
            _pill(oppLabel.toUpperCase(), oppReady, 'sta scegliendo…', 'ha scelto'),
          ]),
        ],
      ]),
    );
  }
}

/// Scheda di un combattente: PS animati, energia a gocce, stato alterato.
class Combatant extends StatelessWidget {
  final Map<String, dynamic> player;
  final List<Color> colors;
  final String tag;
  const Combatant({super.key, required this.player, required this.colors, required this.tag});

  static String _statoText(Map s) {
    final turns = (s['remaining_turns'] as num?)?.round() ?? 0;
    switch (s['type']) {
      case 'dot':
        return 'Avvelenato, −${(s['damage_per_turn'] as num?)?.round() ?? 2} PS a fine turno · $turns t';
      case 'slow':
        return s['fresh'] == true ? 'Rallentato · dal prossimo turno' : 'Rallentato, niente Schiva · $turns t';
      case 'debuff':
        // il valore come lo legge la lotta: −3 (i Debuff delle lotte vecchie hanno già abbassato la statistica)
        final v = (s['value'] as num?)?.round() ?? BattleService.kDebuffValue;
        return '${kStatLabels[s['stat']] ?? s['stat']} ${v < 0 ? '−${-v}' : '+$v'}'
            '${s['fresh'] == true ? ' · dal prossimo turno' : ' · $turns t'}';
    }
    return '${s['type']} · $turns t';
  }

  @override
  Widget build(BuildContext context) {
    final hp = (player['current_hp'] as num?)?.round() ?? 0;
    final maxHp = (player['max_hp'] as num?)?.round() ?? kBaseHp;
    final en = (player['current_energies'] as num?)?.round() ?? 0;
    final maxEn = (player['max_energies'] as num?)?.round() ?? kBaseEnergy;
    final stato = player['stato'] as Map?;
    final name = (player['pokemon_name'] ?? '').toString();
    final trainer = player['trainer'];

    return DropCard(
      colors: colors,
      label: tag,
      child: Row(children: [
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(colors: [lighten(colors.first, 0.75), lighten(colors.last, 0.6)]),
          ),
          child: Center(child: PokemonImage(name, size: 68)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            if (trainer != null)
              Text('Capopalestra $trainer',
                  style: TextStyle(color: Pal.sub, fontStyle: FontStyle.italic, fontSize: 12)),
            const SizedBox(height: 8),
            HpBar(current: hp, max: maxHp),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$en', style: TextStyle(fontWeight: FontWeight.w800, color: colors.first)),
              const SizedBox(width: 6),
              Expanded(child: EnergyPips(current: en, max: maxEn, color: colors.first)),
            ]),
            if (stato != null || player['candy'] == true) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (stato != null) InfoChip(_statoText(stato), color: Pal.bad),
                if (player['candy'] == true)
                  InfoChip('+$kCandyBonus ai tiri',
                      color: itemDef(ItemId.caramella).colors.first,
                      leading: ItemImage(itemDef(ItemId.caramella), size: 18)),
              ]),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// Le due strisce dei combattenti fissate in alto nella Home mentre la lotta è in corso.
class BattleStripsHeader extends SliverPersistentHeaderDelegate {
  final String battleId;
  final String me;
  final Color bg;
  BattleStripsHeader({required this.battleId, required this.me, required this.bg});

  static const double height = _DistanceBar.height + CombatantStrip.height + 6;

  @override
  double get maxExtent => height;
  @override
  double get minExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => Container(
        // la fascia fissata deve occupare sempre la sua altezza (anche mentre la battaglia si carica)
        height: height,
        color: bg,
        child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: BattleService.watch(battleId),
          builder: (context, snap) {
            final d = snap.data?.data();
            if (d == null || d['playerA'] is! Map || d['playerB'] is! Map) return const SizedBox.shrink();
            final myKey = (d['playerA'] as Map)['uid'] == me ? 'playerA' : 'playerB';
            final oppKey = myKey == 'playerA' ? 'playerB' : 'playerA';
            final opp = Map<String, dynamic>.from(d[oppKey] as Map);
            final over = (d['status'] ?? 'in_progress') != 'in_progress';
            // la tua è la barra del Pokémon qui sopra (BattleSelfBar): qui la distanza e l'avversario
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Column(children: [
                over ? const SizedBox(height: _DistanceBar.height) : _DistanceBar(distance: battleDistance(d)),
                CombatantStrip(
                    player: opp,
                    colors: typeColors(opp['type'] as String?),
                    tag: d['npc'] == true ? 'Capopalestra' : 'Avversario',
                    margin: EdgeInsets.zero),
              ]),
            );
          },
        ),
      );

  @override
  bool shouldRebuild(BattleStripsHeader old) => old.battleId != battleId || old.me != me || old.bg != bg;
}

/// Effetti positivi del combattente (strumenti dichiarati e abilità in campo), per l'icona "buff".
List<String> _buffs(Map<String, dynamic> p) => [
      if (p['candy'] == true) 'Cristallo del potere: +$kCandyBonus ai tiri',
      for (final m in (p['mods'] as List? ?? const []))
        if (abilityDef('$m') != null) '${abilityDef('$m')!.name}: ${abilityDef('$m')!.text}',
    ];

/// Combattente ridotto a striscia (fissa in alto durante la lotta): Pokémon, nome, PS e, per te, le energie;
/// sotto, i buff e debuff attivi. La tua è la barra del Pokémon in cima alla Home (vedi [BattleSelfBar]).
class CombatantStrip extends StatelessWidget {
  final Map<String, dynamic> player;
  final List<Color> colors;
  final String tag;
  final bool showEnergy;
  final bool glow; // ha già scelto l'azione del turno: la scheda si illumina
  final EdgeInsets margin;
  const CombatantStrip({
    super.key,
    required this.player,
    required this.colors,
    required this.tag,
    this.showEnergy = false,
    this.glow = false,
    this.margin = const EdgeInsets.symmetric(vertical: 4),
  });

  static const double height = 86;

  Widget _pill(List<Widget> children) => Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
        decoration: BoxDecoration(color: Pal.card, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      );

  /// Un buff o un debuff sotto la striscia: icona dedicata e testo breve (toccandolo, il dettaglio).
  Widget _effect(bool buff, String short, String full) => Tooltip(
        message: full,
        triggerMode: TooltipTriggerMode.tap,
        child: Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.fromLTRB(4, 2, 8, 2),
          decoration: BoxDecoration(color: Pal.card.withOpacity(0.9), borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Image.asset(
              buff ? 'assets/images/icons/buff.png' : 'assets/images/icons/debuff.png',
              width: 18,
              height: 18,
              color: buff ? Pal.ok : Pal.bad,
              colorBlendMode: BlendMode.srcIn,
              errorBuilder: (_, __, ___) =>
                  Icon(buff ? Icons.trending_up : Icons.trending_down, size: 16, color: buff ? Pal.ok : Pal.bad),
            ),
            const SizedBox(width: 3),
            Text(short, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: buff ? Pal.ok : Pal.bad)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final hp = (player['current_hp'] as num?)?.round() ?? 0;
    final maxHp = (player['max_hp'] as num?)?.round() ?? kBaseHp;
    final en = (player['current_energies'] as num?)?.round() ?? 0;
    final maxEn = (player['max_energies'] as num?)?.round() ?? kBaseEnergy;
    final stato = player['stato'] as Map?;
    final name = (player['pokemon_name'] ?? '').toString();
    final buffs = _buffs(player);
    final frac = maxHp <= 0 ? 0.0 : hp / maxHp;
    final hpColor = frac <= 0.25 ? Pal.bad : (frac <= 0.5 ? Pal.warn : Pal.ok);
    final effects = <Widget>[
      if (stato != null) _effect(false, Combatant._statoText(stato), Combatant._statoText(stato)),
      for (final b in buffs) _effect(true, b.split(':').first, b),
    ];
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      margin: margin,
      height: height,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [colors.first, lighten(colors.last, 0.2)]),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: glow ? const Color(0xFFFFF3B0) : Colors.transparent, width: 3),
        boxShadow: [
          BoxShadow(color: colors.first.withOpacity(0.3), blurRadius: 10, offset: const Offset(0, 4)),
          if (glow) const BoxShadow(color: Color(0xCCFFD54F), blurRadius: 18, spreadRadius: 2),
        ],
      ),
      child: LayoutBuilder(builder: (context, box) {
        // scheda stretta (lotta in orizzontale): niente barretta dei PS, più spazio al nome
        final narrow = box.maxWidth < 330;
        return Column(children: [
        Expanded(
          child: Row(children: [
            PokemonImage(name, size: 40),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(glow ? '${tag.toUpperCase()} · HA SCELTO' : tag.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white.withOpacity(0.8),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1)),
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                  ]),
            ),
            // energie e PS: se non c'è spazio si rimpiccioliscono (niente overflow nelle schede strette)
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (showEnergy)
              _pill([
                EnergyGlyph(height: 16, color: colors.first),
                const SizedBox(width: 4),
                Text('$en/$maxEn', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
              ]),
            _pill([
              HpHeart(size: 15, color: hpColor),
              const SizedBox(width: 4),
              Text('$hp/$maxHp', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
              if (!narrow) ...[
                const SizedBox(width: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    width: 34,
                    height: 6,
                    child:
                        LinearProgressIndicator(value: frac.clamp(0.0, 1.0), color: hpColor, backgroundColor: Pal.line),
                  ),
                ),
              ],
            ]),
                ]),
              ),
            ),
          ]),
        ),
        // buff e debuff attivi
        SizedBox(
          height: 22,
          child: effects.isEmpty
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Nessun effetto attivo',
                      style:
                          TextStyle(color: Colors.white.withOpacity(0.75), fontSize: 11, fontWeight: FontWeight.w600)),
                )
              : ListView(scrollDirection: Axis.horizontal, children: effects),
        ),
      ]);
      }),
    );
  }
}

/// La tua barra in cima alla Home durante la lotta: i valori della battaglia (PS, energie, buff e debuff),
/// con il colore del giocatore.
class BattleSelfBar extends StatelessWidget {
  final String battleId;
  final String me;
  final Color color;
  const BattleSelfBar({super.key, required this.battleId, required this.me, required this.color});

  @override
  Widget build(BuildContext context) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: BattleService.watch(battleId),
        builder: (context, snap) {
          final d = snap.data?.data();
          if (d == null || d['playerA'] is! Map) return const SizedBox.shrink();
          final myKey = (d['playerA'] as Map)['uid'] == me ? 'playerA' : 'playerB';
          if (d[myKey] is! Map) return const SizedBox.shrink();
          return CombatantStrip(
            player: Map<String, dynamic>.from(d[myKey] as Map),
            colors: [color, lighten(color, 0.3)],
            tag: 'Tu',
            showEnergy: true,
            margin: EdgeInsets.zero,
          );
        },
      );
}

/// Sotto il danno di una mossa: cosa lo può cambiare.
const String kMoveDamageNote = 'Con 1 al dado il colpo è nullo. Debolezze e resistenze dell’avversario, eventi e abilità '
    'possono cambiare il danno.';

/// Scheda mossa. Può essere selezionabile (in battaglia) o solo informativa.
class MoveCard extends StatelessWidget {
  final Map<String, dynamic> move;
  final bool selected;
  final bool dimmed;
  final bool suggested; // fisica da Vicino, magica da Lontano
  final int typeMod; // bonus o malus per il tipo della mossa (BattleService.ownTypeModifier), già nel danno mostrato
  final String? disabledReason;
  final Widget? expanded;
  final VoidCallback? onTap;
  const MoveCard({
    super.key,
    required this.move,
    this.selected = false,
    this.suggested = false,
    this.typeMod = 0,
    this.dimmed = false,
    this.disabledReason,
    this.expanded,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final type = cap((move['MoveType'] ?? 'Normale').toString());
    final colors = typeColors(type);
    final dmg = (move['Dmg'] as num?)?.round() ?? 1;
    final cost = energyCostForDmg(dmg);
    final speciale = move['MoveTypo'] == 'Speciale';
    final effect = BattleService.effectText(move['AltEffect'] as String?, dmg: dmg, stat: move['targetStat'] as String?);
    final perc = (move['AltStatusPerc'] as num?)?.toDouble() ?? 0;

    return DropCard(
      colors: colors,
      label: type,
      selected: selected,
      expanded: expanded,
      dimmed: dimmed || disabledReason != null,
      onTap: onTap ?? (disabledReason != null ? () {} : null),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text((move['MoveName'] ?? '').toString(),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              InfoChip('Danno ${moveDamageRange(dmg, typeMod: typeMod)}', color: colors.first),
              InfoChip(speciale ? 'Magica' : 'Fisica', color: suggested ? Pal.ok : Pal.sub),
              if (suggested) const InfoChip('Suggerita', color: Pal.ok),
              InfoChip('$cost', color: colors.first, leading: EnergyGlyph(height: 14, color: colors.first)),
            ]),
            const SizedBox(height: 8),
            Text(moveEnergyLine(dmg), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            Text(moveDamageLine(dmg, typeMod: typeMod), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            if (selected) Text(kMoveDamageNote, style: TextStyle(fontSize: 12, color: Pal.sub)),
            if (effect != null) ...[
              const SizedBox(height: 6),
              Text(effect, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              Text(BattleService.effectOdds(perc), style: TextStyle(fontSize: 12, color: Pal.sub)),
            ],
            if (disabledReason != null) ...[
              const SizedBox(height: 6),
              Text(disabledReason!, style: const TextStyle(fontSize: 12, color: Pal.bad, fontWeight: FontWeight.w700)),
            ],
          ]),
        ),
        const SizedBox(width: 10),
        Container(
          width: 58,
          height: 58,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: colors)),
          // icona nuova della famiglia del tipo (dicembre 2026); se il tipo non ha famiglia, quella del tipo
          child: familyOfType(type) != null ? FamilyIcon(familyOfType(type)!, size: 38) : TypeIcon(type, size: 38),
        ),
      ]),
    );
  }
}

/// Riquadro azione (Difesa, Schiva, Pozione di cura, Cristallo del potere, Cristallo di fumo).
/// Icona di Difesa o Schiva (assets/images/icons/<nome>.png), bianca.
class _ActionGlyph extends StatelessWidget {
  final String name;
  final double size;
  const _ActionGlyph(this.name, {this.size = 24});
  @override
  Widget build(BuildContext context) => Image.asset('assets/images/icons/$name.png',
      width: size,
      height: size,
      color: Colors.white,
      colorBlendMode: BlendMode.srcIn,
      errorBuilder: (_, __, ___) => Icon(name == 'difesa' ? Icons.shield : Icons.speed, color: Colors.white, size: size));
}

/// L'icona sul cerchio sfumato, come quelle delle altre scelte.
class _ActionIcon extends StatelessWidget {
  final String name;
  final List<Color> colors;
  const _ActionIcon(this.name, this.colors);
  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: colors)),
        child: _ActionGlyph(name, size: 28),
      );
}

class _ActionTile extends StatelessWidget {
  final String title, subtitle;
  final IconData icon;
  final Widget? image; // immagine nuova (strumenti); se manca, l'icona su un cerchio
  final List<Color> colors;
  final bool selected, dimmed;
  final Widget? expanded;
  final VoidCallback? onTap;
  const _ActionTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    this.image,
    required this.colors,
    this.selected = false,
    this.dimmed = false,
    this.expanded,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => DropCard(
        colors: colors,
        leaf: false,
        expanded: expanded,
        selected: selected,
        dimmed: dimmed,
        onTap: onTap,
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          image ??
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: colors)),
                child: Icon(icon, color: Colors.white, size: 22),
              ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              Text(subtitle, style: TextStyle(color: Pal.sub, fontSize: 11)),
            ]),
          ),
        ]),
      );
}

/// Sezione che si apre sotto l'opzione scelta: pulsante "Conferma" e, dopo
/// l'invio, lo stato dell'attesa.
class _ChoiceFooter extends StatelessWidget {
  final bool locked, sending, resolving, oppReady;
  final String oppLabel;
  final List<Color> colors;
  final VoidCallback onConfirm;

  /// Solo per le mosse: il boost (attivo?, costo in energie, perché non si può, interruttore).
  final ({bool on, int cost, String? why, ValueChanged<bool> toggle})? boost;

  /// Solo per la Schiva: dove andare se riesce (Allontanati, Avvicinati, Resta).
  final ({String value, ValueChanged<String>? set})? dodge;
  const _ChoiceFooter({
    super.key,
    required this.locked,
    required this.sending,
    required this.resolving,
    required this.oppReady,
    required this.oppLabel,
    required this.colors,
    required this.onConfirm,
    this.boost,
    this.dodge,
  });

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (resolving) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: const [
        Text('⚔️  Risoluzione del turno…', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
        SizedBox(height: 8),
        LinearProgressIndicator(minHeight: 5),
      ]);
    } else if (locked) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.lock, size: 16, color: Pal.ok),
          const SizedBox(width: 6),
          Text(sending ? 'Invio della scelta…' : 'Scelta inviata',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Pal.ok)),
        ]),
        const SizedBox(height: 4),
        Text(oppReady ? '$oppLabel ha scelto' : '$oppLabel sta ancora scegliendo…',
            style: TextStyle(color: Pal.sub, fontSize: 12)),
        const SizedBox(height: 8),
        const LinearProgressIndicator(minHeight: 5),
      ]);
    } else {
      body = DropButton(
        label: boost?.on == true ? 'Conferma con boost ×$kBoostDamageFactor' : 'Conferma',
        icon: boost?.on == true ? Icons.bolt : Icons.check,
        colors: [colors.first, lighten(colors.first, 0.25)],
        height: 44,
        onTap: onConfirm,
      );
    }
    final b = boost;
    if (b != null && !resolving) {
      final can = b.why == null && !locked;
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(Icons.bolt, size: 18, color: b.on ? Pal.warn : Pal.sub),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              b.why == null
                  ? 'Boost: danno ×$kBoostDamageFactor, costa ${b.cost} energie (una volta per lotta)'
                  : 'Boost non disponibile: ${b.why}',
              style: TextStyle(fontSize: 12, color: b.why == null ? Pal.ink : Pal.sub, fontWeight: FontWeight.w700),
            ),
          ),
          Switch(value: b.on && b.why == null, onChanged: can ? b.toggle : null),
        ]),
        const SizedBox(height: 6),
        body,
      ]);
    }
    final dg = dodge;
    if (dg != null && !resolving) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final o in const [('away', 'Allontanati'), ('closer', 'Avvicinati'), ('stay', 'Resta')])
            ChoiceChip(
              label: Text(o.$2),
              selected: dg.value == o.$1,
              onSelected: dg.set == null ? null : (_) => dg.set!(o.$1),
            ),
        ]),
        const SizedBox(height: 8),
        body,
      ]);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Divider(height: 1, color: Pal.line),
        const SizedBox(height: 12),
        body,
      ]),
    );
  }
}

/// Resoconto dell'ultimo turno (con animazione quando cambia).
class _LogCard extends StatelessWidget {
  final String log;
  final int turn;
  const _LogCard({required this.log, required this.turn});

  @override
  Widget build(BuildContext context) {
    if (log.isEmpty) return const SizedBox.shrink();
    return DropCard(
      colors: const [Pal.accent, Color(0xFF9C7BE0)],
      label: turn == 0 ? 'Inizio' : 'Turno $turn',
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 400),
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(position: Tween(begin: const Offset(0, 0.15), end: Offset.zero).animate(a), child: c),
        ),
        child: Align(
          key: ValueKey('$turn$log'),
          alignment: Alignment.centerLeft,
          child: Text(log, style: const TextStyle(fontSize: 14, height: 1.4)),
        ),
      ),
    );
  }
}

/// Esito dello scontro.
/// Popup di fine lotta (vittoria, sconfitta, pareggio, fuga) con il premio; si può fissare sullo schermo.
/// Il premio arriva un attimo dopo il risultato: il contenuto si aggiorna da solo.
Future<void> showBattleResultPopup(BuildContext context, String battleId, String me) async {
  final d = (await BattleService.battleRef(battleId).get()).data();
  if (d == null || !context.mounted) return;
  final r = _resultLook(d, me);
  await showGamePopup(
    context,
    key: 'result:$battleId',
    priority: PopupPriority.result,
    title: '${r.emoji} ${r.title}',
    colors: r.colors,
    content: (context, close) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: BattleService.watch(battleId),
      builder: (context, snap) {
        final data = snap.data?.data() ?? d;
        final opp = (data['playerA'] as Map?)?['uid'] == me ? data['playerB'] : data['playerA'];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(
              data['gymName'] != null
                  ? 'Contro ${data['gymName']}'
                  : 'Contro ${(opp as Map?)?['pokemon_name'] ?? 'l’avversario'}',
              style: TextStyle(color: Pal.sub)),
          if (data['badgeEarned'] != null) ...[
            const SizedBox(height: 8),
            InfoChip('🏅 Badge ottenuto: ${data['badgeEarned']}', color: const Color(0xFFD08A00)),
          ],
          if (data['rewardText'] != null && (data['rewardFor'] == null || data['rewardFor'] == me)) ...[
            const SizedBox(height: 8),
            InfoChip('🎁 ${data['rewardText']}', color: const Color(0xFFD08A00)),
          ],
          if ((data['xpText'] as Map?)?[me] != null) ...[
            const SizedBox(height: 8),
            InfoChip('✨ ${(data['xpText'] as Map)[me]}', color: const Color(0xFF3E8ED0)),
          ],
          if (data['tournament'] == true) ...[
            const SizedBox(height: 8),
            const Text('Il risultato è sul tabellone. Prima della prossima lotta PS ed energie tornano al massimo.',
                style: TextStyle(fontSize: 12)),
          ] else if (data['cancelled'] == true) ...[
            const SizedBox(height: 8),
            Text('${data['last_turn_log']} PS ed energie tornano come prima della lotta.', style: const TextStyle(fontSize: 12)),
          ] else if (r.title == 'Sconfitta') ...[
            const SizedBox(height: 8),
            Text(
                data['defeatFor'] == me && data['defeatText'] != null
                    ? '${data['defeatText']}.'
                    : kTableMode
                        ? 'Sei stato sconfitto: torni al rifugio e resti fermo per una fase.'
                        : 'Il tuo Pokémon è esausto: aspetta il recupero.',
                style: const TextStyle(fontSize: 12)),
          ],
        ]);
      },
    ),
  );
}

({String title, String emoji, List<Color> colors}) _resultLook(Map<String, dynamic> data, String me) {
  final status = data['status'] as String?;
  if (status == 'fled') {
    return (
      title: data['fledBy'] == me ? 'Sei fuggito!' : "L'avversario è fuggito!",
      emoji: '🏃',
      colors: const [Color(0xFFB5694F), Color(0xFFD9A07A)],
    );
  }
  if (data['cancelled'] == true) return (title: 'Lotta annullata', emoji: '🤝', colors: Pal.neutral);
  if (status == 'draw') return (title: 'Pareggio!', emoji: '🤝', colors: Pal.neutral);
  if (data['winnerUid'] == me) return (title: 'Vittoria!', emoji: '🏆', colors: Pal.gold);
  return (title: 'Sconfitta', emoji: '💤', colors: const [Color(0xFF6B6B80), Color(0xFFB0B0C0)]);
}

class _ResultCard extends StatelessWidget {
  final Map<String, dynamic> data;
  final String me;
  final VoidCallback onNew;
  final VoidCallback? onExit;
  const _ResultCard({required this.data, required this.me, required this.onNew, this.onExit});

  @override
  Widget build(BuildContext context) {
    final (:title, :emoji, :colors) = _resultLook(data, me);
    return DropCard(
      colors: colors,
      margin: const EdgeInsets.only(top: 14, bottom: 6),
      child: Column(children: [
        Text(emoji, style: const TextStyle(fontSize: 44)),
        Text(title, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
        if (data['badgeEarned'] != null) ...[
          const SizedBox(height: 8),
          InfoChip('🏅 Badge ottenuto: ${data['badgeEarned']}', color: const Color(0xFFD08A00)),
        ],
        if (data['rewardText'] != null && (data['rewardFor'] == null || data['rewardFor'] == me)) ...[
          const SizedBox(height: 8),
          InfoChip('🎁 ${data['rewardText']}', color: const Color(0xFFD08A00)),
        ],
        if ((data['xpText'] as Map?)?[me] != null) ...[
          const SizedBox(height: 8),
          InfoChip('✨ ${(data['xpText'] as Map)[me]}', color: const Color(0xFF3E8ED0)),
        ],
        const SizedBox(height: 14),
        DropButton(
            label: kTableMode ? 'Torna al tavolo' : 'Torna alla mappa',
            icon: Icons.map_outlined,
            colors: colors,
            onTap: onNew),
      ]),
    );
  }
}

/// Lotte con codice (nella tab Party, sezione "Battaglia"): crea una lotta e passa il codice, oppure unisciti.
class BattleLobby extends StatefulWidget {
  final ValueChanged<String> onBattle;
  const BattleLobby({super.key, required this.onBattle});
  @override
  State<BattleLobby> createState() => _BattleLobbyState();
}

class _BattleLobbyState extends State<BattleLobby> {
  final _joinCtrl = TextEditingController();
  bool _busy = false;

  Session get _s => context.read<Session>();

  @override
  void dispose() {
    _joinCtrl.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String> Function() f) async {
    setState(() => _busy = true);
    try {
      final id = await f();
      if (mounted) widget.onBattle(id);
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final c = [s.color, lighten(s.color)];
    return Column(children: [
      DropCard(
        colors: c,
        label: 'Crea',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Inizia una nuova battaglia', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('Riceverai un codice da dare al tuo sfidante.',
              style: TextStyle(color: Pal.sub, fontStyle: FontStyle.italic, fontSize: 13)),
          const SizedBox(height: 14),
          DropButton(
              label: 'Crea battaglia',
              icon: Icons.add,
              colors: c,
              busy: _busy,
              onTap: () => _run(() => BattleService.createBattle(_s.userName!, _s.pokemonId!))),
        ]),
      ),
      DropCard(
        colors: const [Color(0xFF2845F5), Color(0xFF64B5F6)],
        label: 'Unisciti',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Hai un codice?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          TextField(
            controller: _joinCtrl,
            decoration: InputDecoration(
              hintText: 'es. Selfenid-k4b-1121',
              filled: true,
              fillColor: Pal.bg,
              border: const OutlineInputBorder(
                  borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(14))),
            ),
          ),
          const SizedBox(height: 12),
          DropButton(
            label: 'Unisciti',
            icon: Icons.login,
            colors: const [Color(0xFF2845F5), Color(0xFF64B5F6)],
            busy: _busy,
            onTap: () {
              final id = _joinCtrl.text.trim();
              if (id.isEmpty) {
                snack(context, 'Inserisci il codice della battaglia');
                return;
              }
              _run(() async {
                await BattleService.joinBattle(id, _s.userName!, _s.pokemonId!);
                return id;
              });
            },
          ),
        ]),
      ),
    ]);
  }
}

/// Le mosse del tuo Pokémon (tab Statistiche, sotto le abilità).
class MyMoves extends StatelessWidget {
  final Map<String, dynamic> pokemon; // per il bonus o malus di tipo nel danno
  const MyMoves({super.key, required this.pokemon});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final me = {
      'uid': s.userName,
      'type': pokemon['PkmTypePrim'] ?? pokemon['typePrim'],
      'type2': pokemon['PkmTypeSec'],
      'debolezze': pokemon['Debolezze'],
    };
    return Column(children: [
      const SectionTitle('Le tue mosse'),
      StreamBuilder<Map<String, Map<String, dynamic>>>(
        stream: BattleService.watchMoves(s.userName!, s.pokemonId!),
        builder: (context, snap) => Column(children: [
          for (final m in (snap.data ?? {}).values)
            MoveCard(move: m, typeMod: BattleService.ownTypeModifier(me, '${m['MoveType'] ?? ''}')),
        ]),
      ),
    ]);
  }
}

/// Cattura al tavolo: chi ha lanciato il Prisma tira il d20, un altro giocatore approva.
class _CatchWait extends StatelessWidget {
  final Map<String, dynamic> pending;
  final String me;
  const _CatchWait({required this.pending, required this.me});

  @override
  Widget build(BuildContext context) {
    final mine = pending['by'] == me;
    final who = pending['approver'] as String?;
    return DropCard(
      colors: const [Color(0xFFE84A4A), Color(0xFFF59C9C)],
      label: 'Prisma',
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(mine ? 'Tira il d20 al tavolo!' : 'Cattura in corso',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
            mine
                ? 'Serve ${pending['cd'] ?? 'quanto i suoi PS'} o più. ${who ?? 'Un altro giocatore'} guarda il tiro e approva la cattura.'
                : 'In attesa che ${who ?? 'un altro giocatore'} approvi il tiro.',
            style: TextStyle(color: Pal.sub, fontSize: 13)),
        const SizedBox(height: 10),
        const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
      ]),
    );
  }
}

/// Quadrifoglio in lotta: il dado del tuo attacco è uscito sotto il [kCloverBelow]. Lo ritiri (e il Quadrifoglio si
/// consuma) o tieni il tiro? Finché non rispondi il turno aspetta.
class _CloverAsk extends StatefulWidget {
  final String battleId, playerKey, me;
  final int roll;
  const _CloverAsk({required this.battleId, required this.playerKey, required this.me, required this.roll});
  @override
  State<_CloverAsk> createState() => _CloverAskState();
}

class _CloverAskState extends State<_CloverAsk> {
  bool _busy = false;

  Future<void> _answer(bool use) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await BattleService.answerClover(
          battleId: widget.battleId, playerKey: widget.playerKey, uid: widget.me, use: use);
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final def = itemDef(ItemId.quadrifoglio);
    return DropCard(
      colors: def.colors,
      label: '🍀 Quadrifoglio',
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Il dado del tuo attacco è ${widget.roll}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text('È sotto il $kCloverBelow. Vuoi usare il Quadrifoglio per ritirarlo? Si consuma e vale il nuovo tiro.',
            style: TextStyle(color: Pal.sub, fontSize: 13)),
        const SizedBox(height: 10),
        DropButton(
            label: 'Usa il Quadrifoglio', colors: def.colors, height: 44, onTap: _busy ? null : () => _answer(true)),
        const SizedBox(height: 8),
        DropButton(
            label: 'Tieni il tiro', colors: [Pal.sub, Pal.sub], height: 44, onTap: _busy ? null : () => _answer(false)),
      ]),
    );
  }
}
