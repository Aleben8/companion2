import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../abilities.dart';
import '../mode.dart';
import '../services/ability_service.dart';
import '../services/battle_service.dart';
import '../services/item_service.dart';
import '../services/live_service.dart';
import '../services/location_service.dart';
import '../services/party_service.dart';
import '../services/rival_service.dart';
import '../services/shared_stream.dart';
import '../services/session.dart';
import '../services/table_service.dart';
import '../services/victory_service.dart';
import '../table/council.dart';
import '../table/events.dart';
import '../table/levels.dart';
import '../services/tournament_service.dart';
import '../table/phases.dart';
import '../table/tournament.dart';
import '../widgets/tournament_view.dart';
import '../table/rivals.dart';
import '../table/sectors.dart';
import '../table/titles.dart';
import '../table/victory.dart';
import '../gyms.dart';
import '../table/zones.dart';
import 'dropped_sheet.dart';
import 'shop_sheet.dart';
import 'table_sheets.dart';
import '../theme.dart';
import '../widgets/open_positions.dart';
import '../table/signs.dart';
import '../widgets/sector_sign.dart';
import '../widgets/wild_popup.dart' show WildPopupCard;
import '../widgets/phase_transition.dart';
import '../widgets/council_view.dart';
import '../widgets/abilities_card.dart';
import '../widgets/common.dart';
import '../widgets/drop.dart';
import '../widgets/game_manual.dart';
import '../widgets/game_popups.dart';
import '../widgets/game_status.dart';
import 'here_sectors.dart';
import 'hex_map_editor.dart';
import '../widgets/resonance.dart';
import '../widgets/race_card.dart';
import '../widgets/rivals_card.dart';

int _i(dynamic v) => v is num ? v.toInt() : 0;

/// Un solo colore per tutti i bottoni della tab Tavolo (stato verde/grigio a parte).
const kTableButtonColors = [kTableDark, kTableDark];

/// Il colore scuro dei bottoni del Tavolo.
const kTableDark = Color(0xFF292D32);

/// Tab "Tavolo": turni, azioni, posizione, eventi di zona e mappa a settori.
class TableTab extends StatefulWidget {
  /// Chiamata quando si sfida un leggendario (apre la battaglia).
  final ValueChanged<String> onBattle;
  const TableTab({super.key, required this.onBattle});
  @override
  State<TableTab> createState() => _TableTabState();
}

class _TableTabState extends State<TableTab> {
  String? _party;
  bool _master = false;
  bool _loading = true;
  bool _busy = false;
  bool _manualNext = false; // modalità eventi scelta prima dell'avvio
  bool _masterOpen = false; // scheda Master aperta o chiusa
  // abilità: passive del tuo Pokémon ed effetti in corso sulla mappa (per i settori bloccati delle zone)
  StreamSubscription? _fxSub, _pkSub, _masterSub;
  List<Map<String, dynamic>> _effects = const [];
  Set<String> _passives = const {};

  Session get _s => context.read<Session>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _party = await PartyService.actualParty(_s.userName!);
      if (_party != null) {
        // il Master può cambiare a partita in corso
        _masterSub = PartyService.watchPlayer(_party!, _s.userName!).listen((d) {
          final m = d.data()?['isMaster'] == true;
          if (mounted && m != _master) setState(() => _master = m);
        });
      }
      if (_party != null) {
        _fxSub = AbilityService.watchEffects(_party!).listen((q) {
          if (mounted) setState(() => _effects = [for (final d in q.docs) {...d.data(), 'id': d.id}]);
        });
      }
      _pkSub = AbilityService.watchPokemon(_s.userName!, _s.pokemonId!).listen((p) {
        if (mounted) setState(() => _passives = passivesOf(p));
      });
    } catch (e) {
      debugPrint('Errore caricamento tavolo: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _fxSub?.cancel();
    _pkSub?.cancel();
    _masterSub?.cancel();
    super.dispose();
  }

  Mobility get _mob => Mobility(
        uid: _s.userName,
        passives: _passives,
        effects: [for (final e in _effects) if (AbilityService.effectLive(e, TableClock.round)) e],
        roadFree: councilRoadFree(TableClock.state, _s.userName),
      );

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

  // ------------------------------------------------------------------ azioni

  Future<void> _start(bool started) async {
    if (kTableMode) return _startTable(started);
    final go = await _confirm(
      started ? 'Riavvia la partita' : 'Avvia la partita',
      started
          ? 'Giro, posizioni, trappole ed eventi ripartono da zero (i badge restano).'
          : 'Parte l’orologio dei giri (uno ogni ${await TableService.roundMinutes(_party!)} minuti) e vengono '
              'pianificati gli eventi di zona. La zona di ognuno la decide il GPS.',
      started ? 'Riavvia' : 'Avvia',
    );
    if (go) await _run(() => TableService.startGame(_party!, manualEvents: _manualNext), ok: 'Partita avviata!');
  }

  /// "Fine partita": la chiude il Master quando nessuno ha ancora vinto.
  Future<void> _endGame() async {
    final go = await _confirm(
      'Fine partita',
      kTableMode
          ? isBase(TableClock.state)
              ? 'Nessuno è ancora arrivato a $kBaseMedals medaglie? Vince chi ne ha di più, poi il livello più alto, poi chi ha più monete.'
              : 'Nessuno ha ancora completato tutti i suoi obiettivi? Vince chi ne ha completati di più, poi chi è più avanti in '
              'quello che gli manca, poi il livello più alto. Si svelano tutti i titoli.'
          : 'Nessuno ha ancora completato una via? La classifica conta la percentuale nella via più avanzata di ciascuno, '
              'poi le medaglie, poi le monete.',
      'Chiudi la partita',
    );
    if (!go) return;
    await _run(() async {
      final p = (await PartyService.party(_party!).get()).data();
      if (p?['gameOver'] != null) throw Exception('La partita è già finita');
      await VictoryService.endGame(_party!);
    }, ok: 'Partita finita!');
  }

  /// "Nuova partita": Avventura o Torneo (torneo-app.md 2).
  Future<String?> _pickGame(int players, bool started) => showDialog<String>(
        context: context,
        builder: (ctx) {
          final alone = players == 1;
          final few = !alone && players < kTourMinPlayers, many = players > kTourMaxPlayers;
          Widget option(String title, String text, String value, {String? off}) => Opacity(
                opacity: off == null ? 1 : 0.45,
                child: ListTile(
                  enabled: off == null,
                  contentPadding: EdgeInsets.zero,
                  title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(off ?? text),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(ctx, value),
                ),
              );
          return AlertDialog(
            title: const Text('Nuova partita'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              option('Avventura', 'Si esplora la mappa di Zenitia, si lotta e si seguono i propri obiettivi', kGameAdventure,
                  off: players > kMaxTablePlayers ? 'Si gioca al massimo in $kMaxTablePlayers' : null),
              option(
                  'Torneo',
                  alone
                      ? 'In solitario, contro $kTourSoloRivals rivali guidati dalla app: $kTourRounds incontri e una finale'
                      : 'Solo lotte: $kTourRounds incontri per tutti e una finale',
                  kGameTournament,
                  off: few
                      ? 'Servono almeno $kTourMinPlayers giocatori, oppure uno solo contro i rivali'
                      : many
                          ? 'Si gioca al massimo in $kTourMaxPlayers'
                          : null),
              const SizedBox(height: 8),
              Text(
                '${started ? 'La partita in corso finisce. ' : ''}Il Torneo parte subito: ognuno usa il proprio personaggio a '
                'livello 1, con la borsa del torneo.',
                style: TextStyle(fontSize: 12, color: Pal.sub),
              ),
            ]),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla'))],
          );
        },
      );

  /// Tavolo: "Nuova partita", Avventura. Il Master vede i biomi estratti (Hub + giocatori + 1) e può cambiarli.
  Future<void> _startTable(bool started) async {
    final players = (await PartyService.players(_party!).get()).docs.length;
    if (!mounted) return;
    final type = await _pickGame(players, started);
    if (type == null || !mounted) return;
    if (type == kGameTournament) {
      await _run(() => TournamentService.start(_party!), ok: 'Il torneo comincia!');
      return;
    }
    if (players > kMaxTablePlayers) {
      snack(context, 'Al tavolo si gioca al massimo in $kMaxTablePlayers (ora siete $players)', error: true);
      return;
    }
    final chosenMap = await TableService.partyHexMap(_party!); // regioni collegate: quelle che si toccano sulla mappa
    // da solo: partita in solitario con i rivali NPC, che contano come giocatori per i biomi
    final solo = players == 1;
    final table = players + (solo ? kSoloRivals : 0);
    var sel = TableService.drawBiomes(table).toSet();
    var perPhase = kDefaultActionsPerPlayer; // fasi del giorno: azioni di ogni giocatore per fase
    // vie della vittoria: quali sono in gioco e quante medaglie / catture servono (proposta ricalcolata sui biomi)
    final ways = {for (final w in kWinWays) w.id};
    int? badges, catches; // null = la proposta
    final swaps = await AbilityService.openSwaps(_party!); // abilità iniziali cambiate con le posizioni visibili
    var level = kDefaultLevel;
    var days = kDefaultGameDays; // titoli: durata indicativa in giorni (la partita la chiude il Master)
    if (!mounted) return;
    final biomes = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final isolated = TableService.unreachableBiomes(
            sel, TableService.hexMapFor(chosenMap, TableLayout.sectors, {'hub', ...sel}).links);
        return AlertDialog(
          title: Text(started ? 'Riavvia la partita' : (solo ? 'Partita in solitario' : 'Nuova partita')),
          content: SizedBox(
            width: 380,
            child: ListView(shrinkWrap: true, children: [
              Text(
                '${solo ? 'Partita in solitario: tu e $kSoloRivals rivali NPC, che girano per la mappa${level.openPositions ? '' : ', lasciano tracce'} e ti '
                    'sfidano quando vi trovate nello stesso settore. Le prove le tira la app; niente scommesse. ' : ''}'
                '${solo ? 'Corteluce più ${min(7, table + 1)}' : '$players giocatori: Corteluce più ${min(7, players + 1)}'} biomi estratti a caso. Puoi cambiarli. '
                '${started ? 'Giro, posizioni, trappole ed eventi ripartono da zero (i badge restano). ' : ''}'
                '${kTableTurns ? 'Tutti partono da Corteluce e l’ordine dei turni è sorteggiato.' : 'Tutti partono da Corteluce. Non ci sono turni: si gioca a fasi del giorno.'}',
                style: TextStyle(fontSize: 12, color: Pal.sub),
              ),
              if (!kTableTurns) ...[
                const SizedBox(height: 12),
                const Text('Azioni di ogni giocatore per fase', style: TextStyle(fontWeight: FontWeight.w800)),
                Row(children: [
                  IconButton(
                    onPressed: perPhase > kMinActionsPerPlayer ? () => set(() => perPhase--) : null,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text('$perPhase', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  IconButton(
                    onPressed: perPhase < kMaxActionsPerPlayer ? () => set(() => perPhase++) : null,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ]),
                Text(
                  'Ognuno ha $perPhase ${perPhase == 1 ? 'azione' : 'azioni'} per fase; quando tutti le hanno usate si passa '
                  'alla fase successiva (mattina → pomeriggio → sera → notte). Le azioni perse (Trappola, eventi) contano '
                  'come usate; chi non vuole fare nulla può "stare fermo" (+$kWaitHp PS, +$kWaitEnergy energie).',
                  style: TextStyle(fontSize: 12, color: Pal.sub),
                ),
              ],
              const SizedBox(height: 12),
              const Text('Livello di gioco', style: TextStyle(fontWeight: FontWeight.w800)),
              for (final l in GameLevel.values)
                RadioListTile<GameLevel>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.label, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(l.text, style: const TextStyle(fontSize: 12)),
                  value: l,
                  groupValue: level,
                  onChanged: (v) => set(() => level = v ?? level),
                ),
              Text(
                switch (level) {
                  GameLevel.base => 'Una medaglia per ogni capopalestra o giocatore battuto, una sola per avversario. '
                      'Tutti vedono dove sono gli altri e quante medaglie hanno.',
                  GameLevel.avanzato || GameLevel.completo => solo
                      ? 'Ricevi 2 titoli segreti di gruppi diversi (Lotta, Esplorazione, Astuzia) e la missione "Trova e '
                          'sconfiggi" (un rivale preciso da battere): vinci completando tutti e tre. '
                          'Scommettitore e Fantasma in solitario non escono.'
                      : 'Ognuno riceve 2 titoli segreti di gruppi diversi (Lotta, Esplorazione, Astuzia) e la missione "Trova e '
                          'sconfiggi" (giocatori precisi da battere in PvP): vince chi completa per primo tutti e tre. Fino a ${level.openPositions ? 4 : 5} '
                          'giocatori i titoli sono tutti diversi.${level.openPositions ? ' Tutti vedono dove sono gli altri; il titolo Fantasma non esce.' : ''}',
                },
                style: TextStyle(fontSize: 12, color: Pal.sub),
              ),
              if (level.openPositions && swaps.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Pal.warn.withOpacity(0.15), borderRadius: BorderRadius.circular(10)),
                  child: Text(
                    'Con le posizioni visibili queste abilità cambiano, solo per questa partita:\n'
                    '${[for (final s in swaps) '${s.uid}: ${s.from} → ${s.to}'].join('\n')}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              const SizedBox(height: 8),
              const Text('Durata (giorni)', style: TextStyle(fontWeight: FontWeight.w800)),
              Row(children: [
                IconButton(
                  onPressed: days > 1 ? () => set(() => days--) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text('$days', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                IconButton(onPressed: days < 14 ? () => set(() => days++) : null, icon: const Icon(Icons.add_circle_outline)),
              ]),
              Text(
                level == GameLevel.base
                    ? 'Indicativa: se nessuno arriva a $kBaseMedals medaglie, la chiudi tu con "Fine partita". Vince chi ne ha di '
                        'più, poi il livello più alto, poi chi ha più monete.'
                    : 'Indicativa: se nessuno completa tutto, la chiudi tu con "Fine partita". Vince chi ne ha completati '
                        'di più, poi chi è più avanti in quello che gli manca, poi il livello più alto.',
                style: TextStyle(fontSize: 12, color: Pal.sub),
              ),
              const SizedBox(height: 8),
              const Text('Zone in gioco', style: TextStyle(fontWeight: FontWeight.w800)),
              for (final z in kZones)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(z.name, style: const TextStyle(fontFamily: 'BerkshireSwash', fontSize: 17)),
                  subtitle: z.id == 'hub' ? const Text('C’è sempre') : null,
                  value: sel.contains(z.id),
                  onChanged: z.id == 'hub' ? null : (v) => set(() => v == true ? sel.add(z.id) : sel.remove(z.id)),
                ),
              if (isolated.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Pal.warn.withOpacity(0.15), borderRadius: BorderRadius.circular(10)),
                  child: Text(
                    '⚠️ Da Corteluce non si arriva a piedi in: ${isolated.map((z) => zoneSpec(z).name).join(', ')}. '
                    'Si potrà andarci solo con Biglietto, treno o traghetto (puoi avviare lo stesso, '
                    'oppure cambiare la Mappa a esagoni).',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => set(() => sel = TableService.drawBiomes(table).toSet()), child: const Text('Riestrai')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, sel.toList()), child: Text(started ? 'Riavvia' : 'Avvia')),
          ],
        );
      }),
    );
    if (biomes == null) return;
    final suggested = suggestedWinThreshold(biomes.length);
    await _run(
        () => TableService.startGame(_party!,
            manualEvents: _manualNext,
            biomes: biomes,
            actionsPerPlayer: perPhase,
            winWays: [for (final w in kWinWays) if (ways.contains(w.id)) w.id],
            winBadges: badges ?? suggested,
            winCatches: catches ?? suggested,
            gameDays: days,
            level: level),
        ok: 'Partita avviata!');
  }

  /// Master: tipo e numero dei settori di ogni zona.
  Future<void> _editSectors(Map<String, dynamic>? st) async {
    final partyDoc = (await PartyService.party(_party!).get()).data();
    final work = {for (final e in TableService.sectorsOf(st, partyDoc).entries) e.key: [...e.value]};
    if (!mounted) return;
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Settori delle zone'),
          content: SizedBox(
            width: 420,
            child: ListView(shrinkWrap: true, children: [
              Text(
                'Scegli quanti settori ha ogni zona e di che tipo sono (${work.values.fold<int>(0, (a, l) => a + l.length)} '
                'settori in tutto). Se togli dei settori a partita in corso, quello che c’era (giocatori, tracce, '
                'trappole) finisce nell’ultimo settore rimasto.',
                style: TextStyle(fontSize: 12, color: Pal.sub),
              ),
              for (final z in kZones) ...[
                Row(children: [
                  Expanded(child: Text(z.name, style: const TextStyle(fontFamily: 'BerkshireSwash', fontSize: 17))),
                  IconButton(
                    tooltip: 'Togli un settore',
                    onPressed: work[z.id]!.length <= kMinSectors ? null : () => set(() => work[z.id]!.removeLast()),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text('${work[z.id]!.length}'),
                  IconButton(
                    tooltip: 'Aggiungi un settore',
                    onPressed: work[z.id]!.length >= kMaxSectors ? null : () => set(() => work[z.id]!.add(SectorType.cittadino)),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ]),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (var i = 0; i < work[z.id]!.length; i++)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w700, color: Pal.sub)),
                      const SizedBox(width: 4),
                      DropdownButton<SectorType>(
                        value: work[z.id]![i],
                        isDense: true,
                        items: [
                          for (final t in SectorType.values)
                            DropdownMenuItem(
                              value: t,
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(t.icon, size: 16),
                                const SizedBox(width: 4),
                                Text(t.label, style: const TextStyle(fontSize: 13)),
                              ]),
                            ),
                        ],
                        onChanged: (t) => t == null ? null : set(() => work[z.id]![i] = t),
                      ),
                    ]),
                ]),
                const Divider(),
              ],
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => set(() {
                work
                  ..clear()
                  ..addAll({for (final e in kDefaultSectors.entries) e.key: [...e.value]});
              }),
              child: const Text('Proposta'),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salva')),
          ],
        ),
      ),
    );
    if (save == true) await _run(() => TableService.setSectorTypes(_party!, work), ok: 'Settori salvati');
  }

  /// Il messaggio dei locali (lo vede solo chi ha chiesto).
  Widget _localsCard(Map info, String me) {
    final ok = info['success'] == true;
    final lines = [for (final l in (info['lines'] as List? ?? [])) '$l'];
    return DropCard(
      colors: Pal.gold,
      // stessa scheda per i locali e per l'esito delle azioni di settore (titolo dell'azione)
      label: info['title'] == null ? 'I locali ti raccontano' : '${info['title']} · ${ok ? 'riuscito' : 'non riuscito'}',
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${info['place']}', style: TextStyle(color: Pal.sub, fontSize: 12)),
        // solitario: il d20 l'ha tirato la app
        if (info['roll'] is Map)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('🎲 La app ha tirato ${(info['roll'] as Map)['d20']} (serviva ${(info['roll'] as Map)['cd']} o più)',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        const SizedBox(height: 6),
        if (!ok) Text('${info['failText'] ?? 'I locali non sanno nulla (o non vogliono parlare).'}'),
        for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• $l')),
        const SizedBox(height: 6),
        DropButton(
          label: 'Ho letto',
          colors: Pal.neutral,
          height: 40,
          onTap: _busy ? null : () => _run(() => TableService.dismissLocals(me)),
        ),
      ]),
    );
  }

  /// Qualcuno nel settore ti ha notato entrando (è già stato avvisato): elùdilo con un'azione o un Cristallo di fumo.
  Widget _spottedCard(Map sp, int ropes) => DropCard(
        colors: spottedColors,
        label: 'Ti hanno notato!',
        labelOnTop: true,
        // stesse scelte del popup: eludere, fuggire con il Cristallo di fumo, restare allo scoperto
        child: SpottedActions(party: _party!, uid: _s.userName!, close: () {}),
      );

  /// Incontro selvatico (settore selvaggio): affrontarlo o fuggire.
  /// Sfida nella regione: scegli chi (non sai se c'è: l'azione si paga comunque), lui accetta o la evita.
  Future<void> _challengeInRegion(String me) async {
    final st = (await TableService.stateRef(_party!).get()).data();
    if (isSolo(st)) return _challengeRival(me, rivalsOf(st));
    if (openPositions(st)) return _challengeOpen(me);
    final players = [for (final d in (await PartyService.players(_party!).get()).docs) if (d.id != me) d.id];
    if (!mounted) return;
    if (players.isEmpty) {
      snack(context, 'Non ci sono altri giocatori');
      return;
    }
    final target = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Chi sfidi?'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
                'Costa $kRegionChallengeCost azione, anche se non è nella tua regione (o è nascosto dal Cristallo di fumo). '
                'Se lo trovi può accettare (si parte da Lontano) o evitarla perdendo $kDuelDeclineCost azione.',
                style: TextStyle(color: Pal.sub, fontSize: 12)),
          ),
          for (final p in players) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, p), child: Text(p)),
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx), child: Text('Annulla', style: TextStyle(color: Pal.sub))),
        ],
      ),
    );
    if (target == null || !mounted) return;
    await _run(() async {
      final msg = await TableService.challengeInRegion(_party!, me, target);
      if (mounted) snack(context, msg);
    });
  }

  /// Posizioni visibili: chi è nella tua regione; chi non si può sfidare è in grigio con il motivo.
  Future<void> _challengeOpen(String me) => _run(() async {
        final list = await TableService.challengeables(_party!, me);
        if (!mounted) return;
        if (list.isEmpty) return snack(context, 'Non c’è nessun altro giocatore nella tua regione');
        final target = await _pickOpponent('Chi sfidi?',
            'Costa $kRegionChallengeCost azione, solo se la sfida parte. Chi sfidi può accettare (si parte da Lontano) o evitarla '
            'perdendo $kDuelDeclineCost azione.', list);
        if (target == null || !mounted) return;
        final msg = await TableService.challengeInRegion(_party!, me, target);
        if (mounted) snack(context, msg);
      });

  Future<String?> _pickOpponent(String title, String text, List<({String uid, String? why})> list) => showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(title),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(text, style: TextStyle(color: Pal.sub, fontSize: 12)),
            ),
            for (final o in list)
              SimpleDialogOption(
                onPressed: o.why == null ? () => Navigator.pop(ctx, o.uid) : null,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(o.uid,
                      style: TextStyle(fontWeight: FontWeight.w700, color: o.why == null ? null : Pal.sub.withOpacity(0.6))),
                  if (o.why != null) Text(o.why!, style: TextStyle(color: Pal.sub, fontSize: 12)),
                ]),
              ),
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx), child: Text('Annulla', style: TextStyle(color: Pal.sub))),
          ],
        ),
      );

  /// Solitario: sfida un rivale NPC nella tua regione (1 azione anche se non c'è; se c'è la lotta parte subito).
  Future<void> _challengeRival(String me, List<String> rivals) async {
    if (!mounted) return;
    if (kOpenPositions) {
      return _run(() async {
        final list = await RivalService.challengeables(_party!, me);
        if (!mounted) return;
        if (list.isEmpty) return snack(context, 'Non c’è nessun rivale nella tua regione');
        final target = await _pickOpponent('Quale rivale sfidi?',
            'Costa $kRegionChallengeCost azione. La lotta parte subito, da Lontano.', list);
        if (target == null || !mounted) return;
        final res = await RivalService.challenge(_party!, me, target, region: true);
        if (!mounted) return;
        snack(context, res.msg);
        if (res.battleId != null) _goBattle(res.battleId!);
      });
    }
    final target = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Quale rivale sfidi?'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
                'Costa $kRegionChallengeCost azione, anche se non è nella tua regione. Se c’è, la lotta parte subito, da Lontano.',
                style: TextStyle(color: Pal.sub, fontSize: 12)),
          ),
          for (final r in rivals) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, r), child: Text(r)),
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx), child: Text('Annulla', style: TextStyle(color: Pal.sub))),
        ],
      ),
    );
    if (target == null || !mounted) return;
    await _run(() async {
      final res = await RivalService.challenge(_party!, me, target, region: true);
      if (!mounted) return;
      snack(context, res.msg);
      if (res.battleId != null) _goBattle(res.battleId!);
    });
  }

  Future<void> _wild(bool fight) => _run(() async {
        if (fight) {
          final id = await TableService.fightWild(party: _party!, uid: _s.userName!, pk: _s.pokemonId!);
          if (mounted) _goBattle(id);
        } else {
          final msg = await TableService.fleeWild(_party!, _s.userName!);
          if (mounted) snack(context, msg ?? 'Sei scappato');
        }
      });

  /// Master: la mappa a esagoni (le partite iniziate prima della mappa tengono i vecchi collegamenti tra zone).
  /// Prima dell'avvio si dispongono tutte le regioni; a partita in corso quelle in gioco, e vale subito.
  Future<void> _editMap(Map<String, dynamic>? st) async {
    final started = st != null && st['started'] == true;
    if (started && TableService.hexMapOf(st) == null) return _editLinks(st);
    final zones = [
      for (final z in kZones)
        if (!started || (TableService.biomesOf(st) ?? {z.id}).contains(z.id)) z.id,
    ];
    final initial = started
        ? TableService.hexMapOf(st)!
        : TableService.hexMapFor(await TableService.partyHexMap(_party!), TableLayout.sectors, zones);
    if (!mounted) return;
    final map = await showHexMapEditor(context, initial: initial, zones: zones);
    if (map != null) {
      await _run(() => TableService.setHexMap(_party!, map), ok: started ? 'Mappa salvata: vale da subito' : 'Mappa salvata');
    }
  }

  /// Master: decide quali zone sono collegate tra loro (solo partite iniziate prima della mappa a esagoni).
  Future<void> _editLinks(Map<String, dynamic>? st) async {
    final started = st != null && st['started'] == true;
    final current = started ? TableService.linksOf(st) : await TableService.partyLinks(_party!);
    final work = {...current};
    if (!mounted) return;
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Collegamenti tra zone'),
          content: SizedBox(
            width: 380,
            child: ListView(shrinkWrap: true, children: [
              Text(
                'Spunta le coppie di zone che confinano: ci si sposta solo tra zone collegate '
                '(altrimenti serve un Biglietto o un treno/traghetto).',
                style: TextStyle(fontSize: 12, color: Pal.sub),
              ),
              for (var i = 0; i < kZones.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(kZones[i].name, style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                for (var j = i + 1; j < kZones.length; j++)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('↔ ${kZones[j].name}'),
                    value: work.contains(TableService.linkKey(kZones[i].id, kZones[j].id)),
                    onChanged: (v) => set(() {
                      final k = TableService.linkKey(kZones[i].id, kZones[j].id);
                      v == true ? work.add(k) : work.remove(k);
                    }),
                  ),
              ],
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => set(() {
                work
                  ..clear()
                  ..addAll(TableService.defaultLinks);
              }),
              child: const Text('Proposta'),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salva')),
          ],
        ),
      ),
    );
    if (save == true) {
      await _run(() => TableService.setLinks(_party!, work), ok: 'Collegamenti salvati');
    }
  }

  /// Master, eventi manuali: sceglie l'evento della carta pescata (e la zona per il leggendario).
  Future<void> _addManualEvent() async {
    final defs = [...TableService.availableEvents, kLegendaryDef];
    final def = await showDialog<ZoneEventDef>(
      context: context,
      builder: (ctx) => SimpleDialog(title: const Text('Quale evento hai pescato?'), children: [
        for (final d in defs)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, d),
            child: Text(d.legendary ? d.name : '${d.name} · ${zoneSpec(d.zone).name}'),
          ),
      ]),
    );
    if (def == null || !mounted) return;
    String? zone;
    if (def.legendary) {
      // al tavolo compare in un settore impervio: si propongono i biomi in gioco che ne hanno uno
      zone = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(title: const Text('In quale zona?'), children: [
          for (final z in TableService.legendaryZones())
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, z), child: Text(zoneSpec(z).name)),
        ]),
      );
      if (zone == null || !mounted) return;
    }
    final now = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(def.name),
        content: const Text('Vuoi annunciarlo (parte quando lo attivi tu) o farlo partire subito?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuncia')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Attiva ora')),
        ],
      ),
    );
    if (now == null) return;
    await _run(() => TableService.createManualEvent(_party!, def.id, zone: zone, activateNow: now),
        ok: now ? 'Evento attivato' : 'Evento annunciato');
  }

  Future<void> _endTurn(Map<String, dynamic> st) async {
    final left = _i(st['actionsLeft']);
    if (left > 0) {
      final go = await _confirm('Fine turno', 'Hai ancora $left ${left == 1 ? 'azione' : 'azioni'}. Vuoi finire il turno?', 'Fine turno');
      if (!go) return;
    }
    await _run(() => TableService.endTurn(_party!, _s.userName!));
  }

  /// Master, dal vivo: centra la zona nella posizione GPS attuale.
  Future<void> _placeZoneHere(ZoneSpec z, LiveZone? cur) => _run(() async {
        final p = await context.read<LocationService>().current();
        if (p == null) throw Exception('Posizione non disponibile');
        await LiveService.setZone(_party!, z.id, p.latitude, p.longitude, cur?.radius ?? kDefaultZoneRadius);
      }, ok: '${z.name} posizionata qui');

  /// Dal vivo le schede zona sono solo informative: ci si sposta camminando.
  void _move(ZoneSpec z, int sector, Map<String, dynamic> st, List<Map<String, dynamic>> events, Map? pos) =>
      snack(context, 'Dal vivo ti sposti camminando: zona e settore li decide il GPS');

  // ---------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    }
    if (_party == null) {
      return Padding(
        padding: EdgeInsets.all(30),
        child: Center(child: Text('Entra prima in un party (tab Party)', style: TextStyle(color: Pal.sub))),
      );
    }
    final me = _s.userName!;
    return StreamBuilder<Map<String, dynamic>?>(
      stream: TableService.watchState(_party!),
      builder: (context, stSnap) {
        final st = stSnap.data;
        final started = st?['started'] == true;
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: TableService.watchEvents(_party!),
          builder: (context, evSnap) {
            final events = <Map<String, dynamic>>[
              for (final d in evSnap.data?.docs ?? <QueryDocumentSnapshot<Map<String, dynamic>>>[]) {...d.data(), 'id': d.id},
            ];
            return StreamBuilder<Map<String, dynamic>?>(
              stream: PartyService.watchParty(_party!),
              builder: (context, pSnap) => StreamBuilder<Map<String, dynamic>>(
              stream: ItemService.watchUserFields(me, kTableUserFields),
              builder: (context, uSnap) {
                final pos = uSnap.data?['pos'] as Map?;
                final table = kTableMode;
                if (table) {
                  // settori e biomi della partita (o, prima dell'avvio, quelli scelti per il party)
                  TableLayout.sectors = TableService.sectorsOf(st, pSnap.data);
                  TableLayout.biomes = started ? TableService.biomesOf(st) : null;
                  TableLayout.hexMap = started ? TableService.hexMapOf(st) : null;
                }
                TableClock.actions = _i(st?['actions']); // fasi del giorno: azioni del gruppo
                TableClock.state = st;
                if (table && started) return _tableView(st!, events, uSnap.data, pos, me);
                if (table && isTournament(st)) {
                  return Column(children: [
                    const SectionTitle('Torneo'),
                    const GameManualButton(live: false),
                    TournamentView(
                        party: _party!, me: me, master: _master, onBattle: widget.onBattle, onNewGame: () => _startTable(false)),
                  ]);
                }
                return Column(children: [
                  SectionTitle(table ? 'Tavolo' : 'Partita'),
                  GameManualButton(live: !table), // il manuale: regole di base, sempre in cima (tavolo o dal vivo)
                  // al tavolo gli strumenti del Master stanno in fondo (prima dell'avvio restano in cima)
                  if (_master && (!table || !started)) _masterTools(started, st, events),
                  if (!started)
                    Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'La partita non è ancora iniziata. Quando tutti sono nel party, chi ha il ruolo di Master la avvia da qui.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Pal.sub, height: 1.4),
                      ),
                    )
                  else ...[
                    // dal vivo (al tavolo la partita avviata è in _tableView)
                    ResonanceStrip(party: _party!, me: me), // lotte che risuonano adesso
                    RaceCard(party: _party!, me: me), // Corsa al titolo: le vie della vittoria di tutti
                    _clockCard(st!, uSnap.data),
                    _positionCard(pos, st: st, user: uSnap.data),
                    ..._eventCards(events, st, pos, me),
                    const SectionTitle('Zone'),
                    for (final z in kZones) _zoneCard(z, pos, events, st, me),
                  ],
                ]);
              },
            ),
            );
          },
        );
      },
    );
  }

  Widget _masterTools(bool started, Map<String, dynamic>? st, List<Map<String, dynamic>> events) {
    final manual = started ? TableService.isManual(st) : _manualNext;
    final live = events.where((e) => e['status'] == 'announced' || e['status'] == 'active').toList();
    return DropCard(
      colors: const [Pal.accent, Color(0xFF9C7BE0)],
      label: 'Master',
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Material(
          type: MaterialType.transparency,
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(_masterOpen ? 'Nascondi strumenti del Master' : 'Strumenti del Master',
                style: const TextStyle(fontWeight: FontWeight.w800)),
            trailing: Icon(_masterOpen ? Icons.expand_less : Icons.expand_more),
            onTap: () => setState(() => _masterOpen = !_masterOpen),
          ),
        ),
        if (_masterOpen) ...[
        Text(
          'Solo per preparare la partita: dopo l’avvio tutti giocano alla pari.',
          style: TextStyle(color: Pal.sub, fontSize: 12),
        ),
        const SizedBox(height: 8),
        // Material trasparente: la scheda ha uno sfondo che altrimenti nasconde il tocco (e in debug dà errore)
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Eventi di zona manuali', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            manual
                ? 'Pesca la carta dal mazzo e inserisci tu l’evento.'
                : 'La app pianifica e fa partire gli eventi da sola.',
            style: const TextStyle(fontSize: 12),
          ),
          value: manual,
          onChanged: _busy
              ? null
              : (v) => started
                  ? _run(() => TableService.setEventMode(_party!, manual: v),
                      ok: v ? 'Eventi manuali: li inserisci tu' : 'Eventi automatici ripianificati')
                  : setState(() => _manualNext = v),
        ),
        ),
        if (started && manual) ...[
          // titoli: il leggendario deve comparire almeno 2 volte (Cacciatore di leggende)
          if (st?['titleMode'] == true && !isBase(st))
            Builder(builder: (_) {
              final legends = events.where((e) => e['legendary'] == true).length;
              final days = (st?['gameDays'] as num?)?.toInt() ?? kDefaultGameDays;
              final half = dayOf((st?['round'] as num?)?.toInt() ?? 1) * 2 > days;
              if (legends >= kTitleLegendaries) return const SizedBox.shrink();
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: (half ? Pal.warn : Pal.line).withOpacity(half ? 0.2 : 0.5), borderRadius: BorderRadius.circular(10)),
                child: Text(
                  '${half ? '⚠️ Siete a metà partita: ' : ''}il leggendario è comparso $legends volte su $kTitleLegendaries. '
                  'Deve comparire almeno $kTitleLegendaries volte (serve al Cacciatore di leggende).',
                  style: const TextStyle(fontSize: 12),
                ),
              );
            }),
          DropButton(
            label: 'Inserisci evento (carta pescata)',
            icon: Icons.add_circle_outline,
            colors: Pal.gold,
            height: 44,
            onTap: _busy ? null : _addManualEvent,
          ),
          for (final e in live)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Expanded(
                  child: Text(
                    '${e['name']} · ${zoneSpec(e['zone'] as String).name} (${e['status'] == 'active' ? 'in corso' : 'annunciato'})',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                if (e['status'] != 'active')
                  TextButton(
                    onPressed: _busy ? null : () => _run(() => TableService.activateEvent(_party!, e['id'] as String)),
                    child: const Text('Attiva'),
                  ),
                TextButton(
                  onPressed: _busy ? null : () => _run(() => TableService.endEvent(_party!, e['id'] as String)),
                  child: Text(e['status'] == 'active' ? 'Termina' : 'Annulla'),
                ),
              ]),
            ),
        ],
        const SizedBox(height: 8),
        if (kTableMode) ...[
          DropButton(
            label: 'Mappa a esagoni',
            icon: Icons.hexagon_outlined,
            colors: Pal.neutral,
            height: 44,
            onTap: _busy ? null : () => _editMap(st),
          ),
          const SizedBox(height: 8),
          DropButton(
            label: 'Settori delle zone',
            icon: Icons.grid_view,
            colors: Pal.neutral,
            height: 44,
            onTap: _busy ? null : () => _editSectors(st),
          ),
        ] else
          _liveMasterTools(st),
        const SizedBox(height: 12),
        DropButton(
          label: started ? 'Riavvia la partita' : (kTableMode ? 'Nuova partita' : 'Avvia la partita'),
          icon: Icons.rocket_launch,
          busy: _busy,
          onTap: () => _start(started),
        ),
        if (started) ...[
          const SizedBox(height: 10),
          DropButton(
            label: 'Fine partita',
            icon: Icons.emoji_events,
            colors: Pal.gold,
            height: 44,
            onTap: _busy ? null : _endGame,
          ),
        ],
        const SizedBox(height: 10),
        DropButton(
          label: 'Carica i tipi nel database',
          icon: Icons.cloud_upload_outlined,
          colors: Pal.neutral,
          height: 44,
          onTap: _busy ? null : () => _run(TableService.seedTypesIfMissing, ok: 'Tipi pronti (se mancavano, sono stati creati)'),
        ),
        ],
      ]),
    );
  }

  /// Pokémon selvatico che ti sbarra la strada (resta finché non scegli).
  /// L'incontro selvatico nella tab Tavolo: la stessa scheda del popup (senza "Ci penso"), con il conto alla rovescia.
  /// Allo scadere la lotta parte da sola e il selvatico attacca per primo (lo fa partire GamePopupsWatcher).
  Widget _wildCard(Map wild) => Padding(
        padding: const EdgeInsets.fromLTRB(9, 4, 9, 14),
        child: LayoutBuilder(
          builder: (context, c) => WildPopupCard(
            name: '${wild['name']}',
            width: c.maxWidth,
            onFight: _busy ? null : () => _wild(true),
            onFlee: _busy ? null : () => _wild(false),
          ),
        ),
      );

  /// Master dal vivo: durata del giro e posizione delle zone sulla mappa.
  Widget _liveMasterTools(Map<String, dynamic>? st) {
    return StreamBuilder<Map<String, dynamic>?>(
      stream: PartyService.watchParty(_party!),
      builder: (context, snap) {
        final zones = LiveService.zonesOf(snap.data);
        final mins = (snap.data?['roundMinutes'] as num?)?.toInt() ?? kDefaultRoundMinutes;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Expanded(child: Text('Durata di un giro', style: TextStyle(fontWeight: FontWeight.w700))),
            DropdownButton<int>(
              value: kRoundMinuteChoices.contains(mins) ? mins : null,
              hint: Text('$mins min'),
              items: [for (final m in kRoundMinuteChoices) DropdownMenuItem(value: m, child: Text('$m min'))],
              onChanged: _busy ? null : (m) => m == null ? null : _run(() => TableService.setRoundMinutes(_party!, m)),
            ),
          ]),
          const SizedBox(height: 6),
          Text(
            'Zone sulla mappa (${zones.length}/${kZones.length}). Mettiti sul posto e premi "Qui", '
            'oppure tieni premuto sulla mappa qui sopra. I settori sono i 4 spicchi Nord, Est, Sud e Ovest.',
            style: TextStyle(color: Pal.sub, fontSize: 12),
          ),
          for (final z in kZones)
            Row(children: [
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: z.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(
                    text: zones[z.id] == null ? '  da posizionare' : '  ✓',
                    style: TextStyle(color: zones[z.id] == null ? Pal.warn : Pal.ok, fontSize: 12),
                  ),
                ])),
              ),
              if (zones[z.id] != null)
                DropdownButton<double>(
                  value: kZoneRadiusChoices.contains(zones[z.id]!.radius) ? zones[z.id]!.radius : null,
                  hint: Text('${zones[z.id]!.radius.round()} m'),
                  underline: const SizedBox.shrink(),
                  items: [for (final r in kZoneRadiusChoices) DropdownMenuItem(value: r, child: Text('${r.round()} m'))],
                  onChanged: _busy ? null : (r) => r == null ? null : _run(() => LiveService.setRadius(_party!, z.id, r)),
                ),
              TextButton(onPressed: _busy ? null : () => _placeZoneHere(z, zones[z.id]), child: const Text('Qui')),
            ]),
        ]);
      },
    );
  }

  /// Dal vivo: giro corrente e conto alla rovescia al prossimo, più l'eventuale attesa in corso.
  Widget _clockCard(Map<String, dynamic> st, Map<String, dynamic>? user) {
    final next = TableService.nextRoundAt(st);
    final busy = LiveService.left(user?['busyUntil']);
    final search = LiveService.left(user?['searchReadyAt']);
    return DropCard(
      colors: Pal.gold,
      label: 'Giro ${_i(st['round'])}',
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('Prossimo giro tra ', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          if (next != null) Countdown(next, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 4),
        Text('Un giro ogni ${_i(st['roundMinutes']) == 0 ? kDefaultRoundMinutes : _i(st['roundMinutes'])} minuti. '
            'Niente turni: si gioca tutti insieme.', style: TextStyle(color: Pal.sub, fontSize: 12)),
        if (busy != null || search != null) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (busy != null) InfoChip('In attesa: ${LiveService.fmt(busy)}', color: Pal.bad),
            if (search != null) InfoChip('Nuova ricerca tra ${LiveService.fmt(search)}', color: Pal.warn),
          ]),
        ],
      ]),
    );
  }

  // ------------------------------------------------------------ Tavolo (partita avviata)

  /// Navigatore del pannello aperto dal Tavolo (Lotta, Abilità): si chiude quando parte una lotta.
  NavigatorState? _sheetNav;

  /// Apre la lotta: prima chiude il pannello da cui è partita, se c'è.
  void _goBattle(String id) {
    final nav = _sheetNav;
    _sheetNav = null;
    if (nav != null && nav.mounted && nav.canPop()) nav.pop();
    widget.onBattle(id);
  }

  /// La tab Tavolo a partita avviata: dove sei, se puoi agire, le 6 schede delle azioni e poco altro.
  /// Le lotte in corso stanno nella spilla della Gilda (in alto, con il numero).
  Widget _tableView(
      Map<String, dynamic> st, List<Map<String, dynamic>> events, Map<String, dynamic>? user, Map? pos, String me) {
    final wild = user?['wildEncounter'] as Map?;
    final locals = user?['localsInfo'] as Map?;
    final spotted = user?['spotted'] as Map?;
    final ropes = ItemService.readInventory(user)['repellente'] ?? 0;
    return PawnsBuilder(party: _party!, state: st, builder: (context, pawns) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (isBase(st)) MedalsBar(pawns: pawns, me: me), // livello Base: le medaglie di tutti
      // prima quello che va risolto subito
      if (spotted != null) _spottedCard(spotted, ropes),
      if (wild != null) _wildCard(wild),
      if (locals != null) _localsCard(locals, me),
      _localsRequests(),
      CouncilBanner(state: st), // Consiglio della Gilda: l'effetto di oggi
      _placeHeader(pos, st, me, user),
      const SizedBox(height: 18),
      if (kTableTurns)
        (st['order'] is List ? _turnCard(st, me) : const SizedBox.shrink())
      else
        _statusRow(st, user, me),
      const SizedBox(height: 22),
      _actionGrid(st, user, pos, me),
      _placeButtons(pos, me),
      WhereCard(pawns: pawns, me: me), // posizioni visibili: dove sono tutti
      // solitario: i rivali NPC nel tuo settore (sfidali) e tutti i rivali con il livello
      if (isSolo(st))
        RivalsCard(
          party: _party!,
          me: me,
          pos: pos,
          round: max(1, _i(st['round'])),
          onChallenge: (name) => _run(() async {
            final res = await RivalService.challenge(_party!, me, name);
            if (!mounted) return;
            snack(context, res.msg);
            if (res.battleId != null) _goBattle(res.battleId!);
          }),
        ),
      if (!kTableTurns) ...[
        const SizedBox(height: 22),
        // le schede hanno 9 di margine ai lati: Ho concluso si allinea con loro
        Padding(padding: const EdgeInsets.symmetric(horizontal: 9), child: _concludeButton(st, user, me)),
      ],
      // eventi della tua zona e il Titolo alla Gilda
      if (pos != null) ...[
        ..._eventCards(events, st, pos, me, onlyHere: true, inCard: true),
        _title(pos, st, user),
      ],
      const SizedBox(height: 8),
      RaceCard(party: _party!, me: me), // Corsa al titolo: le vie della vittoria di tutti
      const SizedBox(height: 8),
      const GameManualButton(live: false),
      if (_master) ...[const SizedBox(height: 16), _masterTools(true, st, events)],
    ]));
  }

  /// In cima: la regione, il posto in cui sei e le tue tracce qui. Toccandola: regole del settore e tracce nella zona.
  Widget _placeHeader(Map? pos, Map<String, dynamic> st, String me, [Map<String, dynamic>? user]) {
    if (pos == null) {
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Pal.strip, borderRadius: BorderRadius.circular(22)),
        child: const Text('Non sei ancora sulla mappa',
            textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
      );
    }
    final z = zoneSpec('${pos['zone']}');
    final sector = _i(pos['sector']);
    final type = TableLayout.typeOf(z.id, sector);
    final colors = typeColors(z.type);
    final round = _i(st['round']);
    final place = TableLayout.isGuild(z.id, sector)
        ? 'Gilda'
        : TableLayout.gymPlace(z.id, sector) ?? type?.label ?? 'Settore $sector';
    // ambientazione del settore (per ora solo l'Hub): l'illustrazione al posto della sfumatura, scurita per i testi
    final scene = sectorScene(z.id, sector);
    const shade = [Shadow(color: Colors.black87, blurRadius: 6)];
    final soft = TextStyle(
        color: Colors.white.withOpacity(scene == null ? 0.8 : 0.95),
        fontSize: 12,
        fontWeight: FontWeight.w600,
        shadows: scene == null ? null : shade);
    return GestureDetector(
      onTap: () => _placeInfo(pos, st, me),
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        padding: EdgeInsets.fromLTRB(16, scene == null ? 16 : 28, 16, 14),
        decoration: BoxDecoration(
          gradient: scene == null ? LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
          color: scene == null ? null : Pal.strip,
          image: scene == null
              ? null
              : DecorationImage(
                  image: AssetImage(scene),
                  fit: BoxFit.cover,
                  colorFilter: ColorFilter.mode(Colors.black.withOpacity(0.42), BlendMode.darken),
                ),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [BoxShadow(color: colors.first.withOpacity(0.35), blurRadius: 14, offset: const Offset(0, 5))],
        ),
        child: Column(children: [
          Text(z.name,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontFamily: 'BerkshireSwash', fontSize: 26, letterSpacing: 0.5, shadows: scene == null ? null : shade)),
          Container(
            width: 150,
            height: 1.5,
            margin: const EdgeInsets.symmetric(vertical: 6),
            color: Colors.white.withOpacity(0.8),
          ),
          Text(place,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 0.5, shadows: scene == null ? null : shade)),
          Text(
              kTableTurns
                  ? 'Settore $sector'
                  : 'Settore $sector · giorno ${dayOf(round)}, ${phaseName(round).toLowerCase()}',
              style: soft),
          // segni nel settore: cosa è successo qui da poco, con il bottone dell'azione che porta alla risposta
          if (_signRow(pos, st, me, user) case final Widget row) row,
          if (!kOpenPositions) const SizedBox(height: 10),
          if (!kOpenPositions) Text('Le tue tracce qui', style: soft.copyWith(fontSize: 13, color: Colors.white)),
          if (!kOpenPositions) const SizedBox(height: 4),
          if (!kOpenPositions) FittedBox(child: _PawRow(party: _party!, me: me, pos: pos, round: round)),
        ]),
      ),
    );
  }

  /// La riga del segno nel settore (segni-settore.md), se il giocatore è ancora dove l'ha letto.
  Widget? _signRow(Map pos, Map<String, dynamic> st, String me, Map<String, dynamic>? user) {
    final sign = user?['sectorSign'] as Map?;
    if (!signStillHere(sign, pos)) return null;
    final kind = signKindOf(sign!['kind']);
    if (kind == null) return null;
    final pending = user?['wildEncounter'] is Map || user?['spotted'] is Map;
    final act = kind == SignKind.voci ? ActKind.locals : ActKind.tracks;
    final block = pending ? 'Prima risolvi quello che ti è successo' : tableBlock(st, user, me, act);
    return SectorSignRow(
      key: ValueKey(sign['factId']),
      kind: kind,
      text: signText(kind, '${pos['zone']}', _i(sign['strength'])),
      block: block,
      busy: _busy,
      onTap: () => kind == SignKind.voci ? _signLocals(me) : _signTracks(me),
    );
  }

  Future<void> _signTracks(String me) => _run(() async {
        final lines = await TableService.searchTracks(_party!, me);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(lines.isEmpty ? 'Nessuna traccia qui' : 'Tracce nel tuo settore'),
            content: lines.isEmpty
                ? const Text('Non si vedono tracce recenti di altri giocatori.')
                : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(l)),
                  ]),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Ok'))],
          ),
        );
      });

  Future<void> _signLocals(String me) => _run(() async {
        final msg = await TableService.requestLocals(_party!, me);
        if (mounted) snack(context, msg);
      });

  /// Dettagli del posto: regole del settore, emporio più vicino e le tue tracce nella zona.
  Future<void> _placeInfo(Map pos, Map<String, dynamic> st, String me) {
    final z = zoneSpec('${pos['zone']}');
    final sector = _i(pos['sector']);
    final t = TableLayout.typeOf(z.id, sector);
    final near = tableShopClosedReason(pos) == null ? null : nearestTableShop(pos);
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(TableLayout.title(z.id, sector)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (t != null)
              Text(
                  TableLayout.isGuild(z.id, sector)
                      ? 'La Gilda (${t.label.toLowerCase()}): qui partono tutti, Mercato centrale con tutti gli strumenti. ${t.rules}'
                      : '${t.label}: ${t.rules}',
                  style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            Text(
                tableShopClosedReason(pos) == null
                    ? 'Qui c’è l’emporio: pulsante Emporio sotto le azioni.'
                    : near == null
                        ? 'In questa regione non c’è un emporio aperto.'
                        : 'Emporio più vicino: ${near.label}.',
                style: TextStyle(fontSize: 12, color: Pal.sub)),
            MyTracesHere(party: _party!, me: me, pos: pos, round: _i(st['round'])),
          ]),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Ok'))],
      ),
    );
  }

  /// Sotto il posto: puoi agire o sei in attesa, le tue azioni della fase e Riposati.
  Widget _statusRow(Map<String, dynamic> st, Map<String, dynamic>? user, String me) {
    final per = actionsPerPlayer(st);
    final used = usedActions(st, me);
    final lostNext = lostNextActions(st, me);
    final others = waitingFor(st).where((p) => p != me).length;
    _healFights(st);
    final general = actBlock(state: st, user: user, uid: me, kind: '_');
    final canAct = general == null;
    final waitBlock = actBlock(state: st, user: user, uid: me, kind: ActKind.wait);
    final pending = user?['wildEncounter'] is Map || user?['spotted'] is Map;
    final restOn = waitBlock == null && !pending && !_busy;
    final edge = MediaQuery.of(context).size.width < 700; // su telefono attaccati ai bordi dello schermo
    const h = 38.0;
    final pill = GestureDetector(
      onTap: () => _statusInfo(st, user, me),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        height: h,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: canAct ? Pal.ok : Pal.neutral.first,
          borderRadius: edge
              ? const BorderRadius.horizontal(right: Radius.circular(14))
              : BorderRadius.circular(14),
        ),
        child: FittedBox(
          child: Text(canAct ? 'Puoi agire' : 'Sei in attesa…',
              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
        ),
      ),
    );
    final rest = Opacity(
      opacity: restOn ? 1 : 0.45,
      child: GestureDetector(
        onTap: !restOn
            ? (waitBlock == null ? null : () => snack(context, waitBlock))
            : () async {
                if (!await _confirm('Riposati?',
                    'Usi 1 azione per non fare nulla: recuperi $kWaitHp PS e $kWaitEnergy energie.', 'Mi riposo')) {
                  return;
                }
                await _run(() async {
                  final msg = await TableService.waitInPlace(_party!, me);
                  if (mounted) snack(context, msg);
                });
              },
        child: Container(
          height: h,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: kTableButtonColors),
            borderRadius:
                edge ? const BorderRadius.horizontal(left: Radius.circular(14)) : BorderRadius.circular(14),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Riposati', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800, height: 1.1)),
            FittedBox(
              child: Text('1 azione · +$kWaitHp PS, +$kWaitEnergy energie',
                  style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 9.5, height: 1.1)),
            ),
          ]),
        ),
      ),
    );
    final dots = GestureDetector(
      onTap: () => _statusInfo(st, user, me),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < per; i++)
          Container(
            width: 18,
            height: 18,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              // da usare: pallino vuoto; usate (anche quelle perse): grigio pieno
              color: i < per - used ? Colors.transparent : const Color(0xFFBDBDC7),
              border: i < per - used ? Border.all(color: kTableDark, width: 2) : null,
            ),
          ),
      ]),
    );
    final row = Row(children: [
      Expanded(child: pill),
      const SizedBox(width: 14),
      dots,
      const SizedBox(width: 14),
      Expanded(child: rest),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // "Azioni" sopra tutto, poi la riga: attesa · pallini · Riposati
      Text('Azioni',
          textAlign: TextAlign.center,
          style: TextStyle(color: Pal.sub, fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 1)),
      const SizedBox(height: 6),
      if (edge)
        // la pagina ha 16 di margine: la riga lo scavalca per toccare i bordi dello schermo
        SizedBox(
          height: h,
          child: OverflowBox(minWidth: 0, maxWidth: MediaQuery.of(context).size.width, child: row),
        )
      else
        row,
      if (!canAct && others > 0)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(others == 1 ? 'manca 1 giocatore' : 'mancano $others giocatori',
              style: TextStyle(color: Pal.sub, fontSize: 11, fontWeight: FontWeight.w600)),
        ),
      if (lostNext > 0)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Nella prossima fase perdi ancora $lostNext ${lostNext == 1 ? 'azione' : 'azioni'}',
              textAlign: TextAlign.center, style: const TextStyle(color: Pal.bad, fontSize: 12, fontWeight: FontWeight.w700)),
        ),
      if (lostActions(st, me) + lostNext > 0 && (ItemService.readInventory(user)['repellente'] ?? 0) > 0)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: DropButton(
            label: 'Cristallo di fumo: recupera le azioni perse',
            icon: Icons.logout,
            colors: const [Color(0xFFB5694F), Color(0xFFD9A07A)],
            height: 40,
            busy: _busy,
            onTap: () => _run(() => ItemService.useRopeOnTrap(me), ok: 'Sei fuggito dalla trappola: hai di nuovo le tue azioni'),
          ),
        ),
    ]);
  }

  /// Toccando "Puoi agire / Sei in attesa": la fase, le tue azioni, chi si aspetta e perché.
  Future<void> _statusInfo(Map<String, dynamic> st, Map<String, dynamic>? user, String me) {
    final round = max(1, _i(st['round']));
    final per = actionsPerPlayer(st);
    final used = usedActions(st, me);
    final lostNow = min(used, lostActions(st, me));
    final waiting = waitingFor(st);
    final hold = fightHold(st).where((p) => p != me).toList();
    final fighting = [for (final p in phasePlayers(st)) if (isFighting(st, p) && p != me) p];
    final general = actBlock(state: st, user: user, uid: me, kind: '_');
    final last = user?['lastKind'] as String?;
    final lastUid = st['lastUid'] as String?;
    final small = TextStyle(color: Pal.sub, fontSize: 12);
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Giorno ${dayOf(round)} · ${phaseName(round)}'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(general ?? 'Puoi agire',
              style: TextStyle(fontWeight: FontWeight.w800, color: general == null ? Pal.ok : Pal.ink)),
          const SizedBox(height: 6),
          Text('Le tue azioni: ${per - used} di $per${lostNow > 0 ? ' ($lostNow perse)' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Text(
            hold.isNotEmpty
                ? 'Aspetta: ${hold.join(', ')} ${hold.length == 1 ? 'è' : 'sono'} in lotta (intanto ognuno fa al massimo 1 azione)'
                : waiting.isEmpty
                    ? 'Tutti hanno finito: si passa a ${phaseName(round + 1).toLowerCase()}'
                    : 'Per passare a ${phaseName(round + 1).toLowerCase()} si aspetta: '
                        '${[for (final p in waiting) '${p == me ? 'tu' : p} (${actionsLeft(st, p) > 0 ? '${actionsLeft(st, p)} ${actionsLeft(st, p) == 1 ? 'azione' : 'azioni'}' : 'fermo'})'].join(', ')}',
            style: TextStyle(color: hold.isNotEmpty ? Pal.bad : Pal.ink, fontSize: 13),
          ),
          if (fighting.isNotEmpty && hold.isEmpty) Text('In lotta: ${fighting.join(', ')} (la fase non li aspetta)', style: small),
          if (user?['freeAction'] == true) Text('Cristallo del tempo: la prossima azione è libera', style: small),
          if (general == null && last != null && user?['freeAction'] != true)
            Text('Ora non puoi ${ActKind.label(last)}: l’hai appena fatto', style: small),
          if (lastUid != null) Text('Ultimo ad agire: ${lastUid == me ? 'tu' : lastUid}', style: small),
          const SizedBox(height: 8),
          Text('Cambiare regione costa $kRegionMoveCost azioni; spostarsi tra settori della regione $kMoveActionCost.',
              style: small),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Ok'))],
      ),
    );
  }

  /// Le 6 schede delle azioni. Icone provvisorie: da sostituire con quelle fornite.
  Widget _actionGrid(Map<String, dynamic> st, Map<String, dynamic>? user, Map? pos, String me) {
    const colors = kTableButtonColors;
    Widget tile(String label, String sub, Widget icon, VoidCallback onTap) => Expanded(
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              height: 94,
              margin: const EdgeInsets.symmetric(horizontal: 9),
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [BoxShadow(color: colors.first.withOpacity(0.35), blurRadius: 10, offset: const Offset(0, 4))],
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                SizedBox(height: 26, child: Center(child: icon)),
                const SizedBox(height: 4),
                FittedBox(
                  child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
                ),
                Text(sub,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withOpacity(0.88), fontSize: 10, height: 1.15)),
              ]),
            ),
          ),
        );
    Icon ic(IconData i) => Icon(i, color: Colors.white, size: 24);
    void sheet(TableSheet s) => showTableSheet(context, s, party: _party!, me: me);
    return Column(children: [
      Row(children: [
        tile('Movimento', 'settori e regioni', ic(Icons.directions_walk), () => sheet(TableSheet.movement)),
        tile('Borsa', 'i tuoi strumenti',
            Image.asset('assets/images/icons/borsa.png', width: 24, height: 24, color: Colors.white),
            () => sheet(TableSheet.tools)),
        tile('Lotta', 'sfide e capopalestra', ic(Icons.sports_mma), () => _openFight(me)),
      ]),
      const SizedBox(height: 18),
      Row(children: [
        tile('Cerca', 'strumenti in giro', ic(Icons.travel_explore), () => sheet(TableSheet.explore)),
        if (!kOpenPositions) tile('Indaga', 'tracce e locali', ic(Icons.record_voice_over), () => sheet(TableSheet.locals)),
        tile('Abilità', 'del tuo Pokémon', ic(Icons.auto_awesome), () => _openAbilities()),
      ]),
    ]);
  }

  /// "Ho concluso la fase": le azioni rimaste diventano riposo; chi è fermo lo preme quando ha finito.
  Widget _concludeButton(Map<String, dynamic> st, Map<String, dynamic>? user, String me) {
    final concluded = hasConcluded(st, me);
    final why = concludeBlock(st, me);
    return DropButton(
      label: concluded
          ? 'Hai concluso la tua fase'
          : why != null
              ? 'Ho concluso la fase · ${why.toLowerCase()}'
              : 'Ho concluso la fase',
      icon: Icons.check_circle_outline,
      colors: kTableButtonColors,
      height: 42,
      busy: _busy,
      onTap: why != null || user?['wildEncounter'] is Map || user?['spotted'] is Map
          ? null
          : () async {
              final left = actionsLeft(st, me);
              if (!await _confirm(
                  'Hai concluso la tua fase?',
                  left > 0
                      ? 'Ti ${left == 1 ? 'resta 1 azione: diventa' : 'restano $left azioni: diventano'} riposo '
                          '(+$kWaitHp PS e +$kWaitEnergy energie per ognuna). Fino alla prossima fase non potrai più agire.'
                      : 'Fino alla prossima fase non potrai più agire (Borsa e scambi restano).',
                  'Ho concluso')) {
                return;
              }
              await _run(() async {
                final msg = await TableService.concludePhase(_party!, me);
                if (mounted) snack(context, msg);
              });
            },
    );
  }

  /// Pannello dal basso aperto dal Tavolo; se da lì parte una lotta si chiude da solo.
  Future<void> _sheet(Widget Function(BuildContext ctx) body) {
    final f = showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        _sheetNav = Navigator.of(ctx);
        return FractionallySizedBox(heightFactor: 0.9, child: body(ctx));
      },
    );
    return f.whenComplete(() => _sheetNav = null);
  }

  Widget _sheetTitle(String t, String sub) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Pal.ink)),
          Text(sub, style: TextStyle(color: Pal.sub, fontSize: 12)),
        ]),
      );

  /// Se qui c'è la palestra della zona.
  bool _gymHere(Map? pos) {
    if (pos == null) return false;
    final sector = TableLayout.gymSector('${pos['zone']}');
    return sector != null && _i(pos['sector']) == sector;
  }

  /// Sotto le azioni: Emporio, Palestra, Riposare (rifugio) e Scalare (impervio), se sono nel tuo settore (non stanno più nella Borsa e nella Lotta).
  Widget _placeButtons(Map? pos, String me) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        // i tuoi strumenti lasciati in questo settore: il pulsante "Lasciati qui" (come l'emporio)
        stream: watchMyDropped(_party!, me),
        builder: (context, dSnap) => _placeButtonsRow(
            pos, me, [for (final d in dSnap.data?.docs ?? const []) if (droppedHere(d.data(), pos)) d].length),
      );

  Widget _placeButtonsRow(Map? pos, String me, int droppedHereCount) {
    final shop = pos != null && tableShopClosedReason(pos) == null;
    final gym = _gymHere(pos);
    final dropped = pos != null && droppedHereCount > 0;
    final type = pos == null ? null : TableLayout.typeOf('${pos['zone']}', _i(pos['sector']));
    final acts = [for (final id in const [SectorAction.rest, SectorAction.climb]) if (SectorAction.allowed(id, type)) id];
    if (!shop && !gym && !dropped && acts.isEmpty) return const SizedBox.shrink();
    Widget btn(String label, IconData icon, VoidCallback onTap) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: DropButton(label: label, icon: icon, colors: kTableButtonColors, height: 42, onTap: onTap),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Row(children: [
        if (shop) btn('Emporio', Icons.storefront, () => showShop(context, me)),
        if (gym) btn('Palestra', Icons.military_tech, () => _openGym(me)),
        for (final id in acts)
          btn(SectorAction.label(id), SectorAction.icon(id), () => showSectorAction(context, id, party: _party!, me: me)),
        if (dropped)
          btn('Lasciati qui ($droppedHereCount)', Icons.inventory_2_outlined,
              () => showDroppedSheet(context, party: _party!, uid: me, pos: pos)),
      ]),
    );
  }

  /// Palestra: il capopalestra della zona (pulsante sotto le azioni, quando sei nel suo settore).
  Future<void> _openGym(String me) => _sheet((ctx) => StreamBuilder<Map<String, dynamic>?>(
        stream: TableService.watchState(_party!),
        builder: (ctx, stSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: TableService.watchEvents(_party!),
          builder: (ctx, evSnap) => StreamBuilder<Map<String, dynamic>>(
            stream: ItemService.watchUserFields(me, kTableUserFields),
            builder: (ctx, uSnap) {
              final st = stSnap.data;
              final user = uSnap.data;
              if (st == null || user == null) {
                return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
              }
              final events = <Map<String, dynamic>>[
                for (final d in evSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                  {...d.data(), 'id': d.id},
              ];
              final pos = user['pos'] as Map?;
              return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
                _sheetTitle('Palestra', 'Il capopalestra di questa zona.'),
                if (pos != null) _zoneGym(pos, st, user, events),
              ]);
            },
          ),
        ),
      ));

  /// Lotta: sfida nella regione, capopalestra della zona, Campione, il tuo leggendario e i leggendari della zona.
  Future<void> _openFight(String me) => _sheet((ctx) => StreamBuilder<Map<String, dynamic>?>(
        stream: TableService.watchState(_party!),
        builder: (ctx, stSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: TableService.watchEvents(_party!),
          builder: (ctx, evSnap) => StreamBuilder<Map<String, dynamic>>(
            stream: ItemService.watchUserFields(me, kTableUserFields),
            builder: (ctx, uSnap) {
              final st = stSnap.data;
              final user = uSnap.data;
              if (st == null || user == null) {
                return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
              }
              final events = <Map<String, dynamic>>[
                for (final d in evSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                  {...d.data(), 'id': d.id},
              ];
              final pos = user['pos'] as Map?;
              final legends = [for (final e in events) if (eventDef(e['defId'] as String).legendary) e];
              return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
                _sheetTitle('Lotta', 'Sfida un altro giocatore o i capopalestra.'),
                DropButton(
                  label: isSolo(st) ? 'Sfida un rivale della regione' : 'Sfida un giocatore della regione',
                  icon: Icons.sports_mma,
                  colors: kTableButtonColors,
                  height: 46,
                  onTap: () => _challengeInRegion(me),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4),
                  child: Text(
                      kOpenPositions
                          ? '$kRegionChallengeCost azione, solo se la sfida parte. Chi sfidi può accettare (si parte da Lontano) o '
                              'evitarla perdendo $kDuelDeclineCost azione.'
                          : '$kRegionChallengeCost azione, anche se non lo trovi. Se c’è può accettare (si parte da Lontano) o evitarla '
                      'perdendo $kDuelDeclineCost azione.',
                      style: TextStyle(color: Pal.sub, fontSize: 12)),
                ),
                if (pos != null) ...[
                  // nel settore della palestra c'è il pulsante Palestra sotto le azioni
                  if (!_gymHere(pos)) _zoneGym(pos, st, user, events),
                  _champion(pos, st, user),
                  ..._eventCards(legends, st, pos, me, onlyHere: true, inCard: true),
                ],
                _myLegendary(user),
              ]);
            },
          ),
        ),
      ));

  /// Abilità del tuo Pokémon (prima erano una barra sempre visibile).
  Future<void> _openAbilities() => _sheet((ctx) => ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        _sheetTitle('Abilità', 'Le abilità del tuo Pokémon e quando tornano pronte.'),
        AbilitiesCard(onBattle: _goBattle),
      ]));

  final _healed = <String>{};

  /// Lotte segnate nello stato ma già finite (app chiusa a metà): si tolgono, una volta per lotta.
  void _healFights(Map<String, dynamic> st) {
    final f = (st['fighting'] as Map?) ?? const {};
    final key = f.entries.map((e) => '${e.key}:${e.value}').join(',');
    if (f.isEmpty || !_healed.add(key)) return;
    Future.delayed(const Duration(seconds: 5), () => TableService.healFights(_party!, st));
  }

  Widget _turnCard(Map<String, dynamic> st, String me) {
    final order = List<String>.from(st['order'] as List);
    final current = order[_i(st['idx'])];
    final mine = current == me;
    final left = _i(st['actionsLeft']);
    final per = _i(st['actionsPerTurn']);
    return DropCard(
      colors: mine ? Pal.gold : Pal.neutral,
      label: 'Giro ${_i(st['round'])}',
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(mine ? 'Tocca a te!' : 'Tocca a $current', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Row(children: [
          for (var i = 0; i < per; i++)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(i < left ? Icons.circle : Icons.circle_outlined, size: 20, color: i < left ? Pal.warn : Pal.line),
            ),
          const SizedBox(width: 6),
          Text('$left/$per azioni', style: TextStyle(color: Pal.sub, fontWeight: FontWeight.w700, fontSize: 13)),
        ]),
        const SizedBox(height: 12),
        if (mine)
          DropButton(label: 'Fine turno', icon: Icons.skip_next, height: 44, onTap: _busy ? null : () => _endTurn(st))
        else
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final p in order) InfoChip(p, color: p == current ? Pal.accent : Pal.sub),
          ]),
      ]),
    );
  }

  /// Capopalestra della zona: chi è, dove sta e "Sfida" (se sei nel suo settore da almeno una fase).
  /// Icona provvisoria (medaglia).
  /// Il Titolo alla Gilda (via delle Monete): comprarlo è la vittoria.
  Widget _title(Map pos, Map<String, dynamic> st, Map<String, dynamic>? user) {
    if (!TableService.atGuild(pos) || !activeWays(st).contains(Way.monete)) return const SizedBox.shrink();
    final block = VictoryService.titleBlock(st: st, user: user);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Pal.card.withOpacity(0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD08A00), width: 2),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const CoinText('🪙 Il Titolo di Magnate', style: TextStyle(fontWeight: FontWeight.w800)),
        Text('Costa $kTitlePrice monete e non costa azioni: chi lo compra vince la partita.',
            style: TextStyle(color: Pal.sub, fontSize: 12)),
        const SizedBox(height: 8),
        DropButton(
          label: block ?? 'Compra il Titolo ($kTitlePrice 🪙)',
          icon: block == null ? Icons.workspace_premium : null,
          colors: const [Color(0xFFD08A00), Color(0xFFF2C14E)],
          height: 44,
          onTap: _busy || block != null
              ? null
              : () async {
                  if (!await _confirm('Compra il Titolo', 'Spendi $kTitlePrice monete e vinci la partita come Magnate.', 'Compra')) {
                    return;
                  }
                  await _run(() => VictoryService.buyTitle(_party!, _s.userName!));
                },
        ),
      ]),
    );
  }

  /// Il tuo leggendario (via della Cattura completata): dove ti aspetta e, quando sei lì, la sfida. Non si cattura.
  Widget _myLegendary(Map<String, dynamic>? user) {
    final l = user?['myLegendary'];
    if (l is! Map) return const SizedBox.shrink();
    final block = TableService.myLegendaryBlock(user);
    final colors = typeColors('${l['type']}');
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Pal.card.withOpacity(0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.first, width: 2),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('🐉 Il tuo leggendario: ${l['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
        Text('Ti aspetta a ${TableService.myLegendaryPlace(l)}. Battilo per diventare Maestro Pokémon (non si cattura). '
            'Lo sai solo tu.', style: TextStyle(color: Pal.sub, fontSize: 12)),
        const SizedBox(height: 8),
        DropButton(
          label: block ?? 'Sfida il tuo leggendario',
          icon: block == null ? Icons.bolt : null,
          colors: colors,
          height: 44,
          onTap: _busy || block != null
              ? null
              : () => _run(() async {
                    final id = await TableService.challengeMyLegendary(party: _party!, uid: _s.userName!, pk: _s.pokemonId!);
                    if (mounted) _goBattle(id);
                  }),
        ),
      ]),
    );
  }

  /// Il Campione alla Gilda (via delle Palestre): si vede nella Gilda; si sfida con abbastanza medaglie della partita.
  Widget _champion(Map pos, Map<String, dynamic> st, Map<String, dynamic>? user) {
    if (!TableService.atGuild(pos) || !activeWays(st).contains(Way.palestre)) {
      return const SizedBox.shrink();
    }
    return StreamBuilder<Map<String, dynamic>?>(
      stream: TableService.watchChampion(_party!),
      builder: (context, snap) {
        final champ = snap.data;
        if (champ == null) return const SizedBox.shrink();
        final leader = champ['leader'] as Map? ?? const {};
        final type = '${leader['typePrim'] ?? champ['type']}';
        final block = TableService.championBlock(st: st, user: user);
        return Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Pal.card.withOpacity(0.7),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Pal.gold.first, width: 2),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.emoji_events, color: Pal.gold.first), // icona provvisoria
              const SizedBox(width: 6),
              const Expanded(child: Text('Il Campione', style: TextStyle(fontWeight: FontWeight.w800))),
            ]),
            Text('${leader['trainer'] ?? kChampionTrainer} con ${leader['pokemon'] ?? '?'} ($type) · chi lo batte vince la partita',
                style: TextStyle(color: Pal.sub, fontSize: 12)),
            const SizedBox(height: 8),
            DropButton(
              label: block ?? 'Sfida il Campione',
              icon: block == null ? Icons.emoji_events : null,
              colors: Pal.gold,
              height: 44,
              onTap: _busy || block != null
                  ? null
                  : () => _run(() async {
                        final id = await TableService.challengeChampion(party: _party!, uid: _s.userName!, pk: _s.pokemonId!);
                        if (mounted) _goBattle(id);
                      }),
            ),
          ]),
        );
      },
    );
  }

  Widget _zoneGym(Map pos, Map<String, dynamic> st, Map<String, dynamic>? user, List<Map<String, dynamic>> events) {
    final zone = '${pos['zone']}';
    final sector = TableLayout.gymSector(zone);
    if (sector == null) return const SizedBox.shrink();
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: TableService.watchZoneGyms(_party!),
      builder: (context, snap) {
        final docs = snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
        final gym = docs.where((d) => d.id == zone).map((d) => d.data()).firstOrNull;
        if (gym == null) return const SizedBox.shrink();
        final leader = gym['leader'] as Map? ?? const {};
        final badges = user?['badges'];
        final beaten = badges is Map && badges['zona-$zone'] != null;
        final block = TableService.zoneGymBlock(pos: pos, user: user, round: _i(st['round']));
        // eventi: palestra chiusa (bufera) e capopalestra nel suo elemento (+2 al dado)
        final closed = TableService.gymClosedReason(events, zone);
        final inElement = TableService.gymInElement(events, zone);
        return Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Pal.card.withOpacity(0.7),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: typeColors('${gym['type']}').first, width: 1.5),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.military_tech, color: typeColors('${gym['type']}').first),
              const SizedBox(width: 6),
              Expanded(
                child: Text('Capopalestra · ${gym['place']}',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              if (beaten) const InfoChip('Medaglia presa', color: Pal.ok),
            ]),
            Text(
              '${leader['trainer'] ?? 'Allenatore'} con ${leader['pokemon'] ?? '?'} (${gym['type']}) · '
              '${TableLayout.title(zone, sector)}',
              style: TextStyle(color: Pal.sub, fontSize: 12),
            ),
            if (closed != null)
              Text('🚫 $closed. Riapre quando finisce l’evento.',
                  style: const TextStyle(color: Pal.bad, fontSize: 12, fontWeight: FontWeight.w700))
            else if (inElement)
              const Text('⚡ C’è un evento nella zona: il capopalestra è nel suo elemento (+$kGymEventDice al dado).',
                  style: TextStyle(color: Pal.warn, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            DropButton(
              label: block ?? (beaten ? 'Sfida di nuovo' : 'Sfida il capopalestra'),
              icon: block == null ? Icons.military_tech : null,
              colors: typeColors('${gym['type']}'),
              height: 44,
              onTap: _busy || block != null
                  ? null
                  : () => _run(() async {
                        final id =
                            await TableService.challengeZoneGym(party: _party!, uid: _s.userName!, pk: _s.pokemonId!);
                        if (mounted) _goBattle(id);
                      }),
            ),
          ]),
        );
      },
    );
  }

  /// Prove da approvare (locali e azioni di settore): le approva un giocatore a rotazione, che vede solo chi tira e la CD
  /// ("Marco: serve 12 o più?"), niente azione, settore o modificatori. Le vecchie richieste senza approvatore le vede il Master.
  Widget _localsRequests() => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: TableService.watchLocalsRequests(_party!),
        builder: (context, snap) {
          final me = _s.userName!;
          final reqs = [
            for (final r in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
              if (r.data()['failed'] != true &&
                  // finché il tavolo vota la prova non si approva
                  (r.data()['voters'] is! List || r.data()['voteClosed'] == true) &&
                  (r.data()['approver'] == me || (r.data()['approver'] == null && _master)))
                r,
          ];
          if (reqs.isEmpty) return const SizedBox.shrink();
          return DropCard(
            colors: Pal.gold,
            label: 'Prove da approvare',
            labelOnTop: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final r in reqs) CheckAnswer(party: _party!, id: r.id, data: r.data(), me: me),
            ]),
          );
        },
      );

  /// "La tua posizione": dove sei, che settore è e tutto quello che puoi fare qui
  /// (cercare, emporio, eventi della zona con le loro azioni). Per spostarti c'è la mappa sotto.
  Widget _positionCard(Map? pos,
      {Map<String, dynamic>? st,
      List<Map<String, dynamic>> events = const [],
      String? me,
      Map<String, dynamic>? user,
      }) {
    final z = pos == null ? null : zoneSpec('${pos['zone']}');
    final table = kTableMode && st != null && me != null;
    return DropCard(
      colors: typeColors(z?.type),
      label: 'La tua posizione',
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // al tavolo solo la zona: il settore in cui sei è evidenziato nella lista dei settori qui sotto
        Text(
          z == null
              ? (kTableMode ? 'Non ancora sulla mappa' : 'Fuori dalle zone di gioco')
              : (kTableMode ? z.name : '${z.name} · ${LiveService.sectorLabel(z.id, pos!['sector'])}'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        if (!kTableMode) Text('La aggiorna il GPS mentre cammini.', style: TextStyle(color: Pal.sub, fontSize: 12)),
        if (table && z != null) ...[
          Builder(builder: (_) {
            final t = TableLayout.typeOf(z.id, _i(pos!['sector']));
            if (t == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(t.icon, size: 18, color: Pal.sub),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                      TableLayout.isGuild(z.id, _i(pos['sector']))
                          ? 'La Gilda (${t.label.toLowerCase()} ${pos['sector']}) · qui partono tutti: Mercato centrale con tutti gli '
                              'strumenti. ${t.rules}'
                          : '${t.label} ${pos['sector']} · ${t.rules}',
                      style: TextStyle(color: Pal.sub, fontSize: 12)),
                ),
              ]),
            );
          }),
          // l'emporio si trova subito (pilot-2.md 4.3): bottone grande se è qui, altrimenti dov'è il più vicino
          Builder(builder: (_) {
              if (tableShopClosedReason(pos) == null) {
                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: DropButton(
                    label: 'Emporio',
                    icon: Icons.storefront,
                    colors: Pal.gold,
                    height: 48,
                    onTap: () => showShop(context, me),
                  ),
                );
              }
              final near = nearestTableShop(pos);
              if (near == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: InkWell(
                  onTap: () => snack(context, 'L’emporio più vicino è nel ${near.label}: raggiungilo dalla mappa qui sotto.'),
                  child: Row(children: [
                    Icon(Icons.storefront, size: 16, color: Pal.sub),
                    const SizedBox(width: 6),
                    Expanded(
                        child: Text('Emporio più vicino: ${near.label}', style: TextStyle(color: Pal.sub, fontSize: 12))),
                  ]),
                ),
              );
            }),
          // sfida nella stessa regione (pilot-2.md 6.2)
          if (st['started'] == true)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: DropButton(
                label: isSolo(st) ? 'Sfida un rivale della regione' : 'Sfida un giocatore della regione',
                icon: Icons.sports_mma,
                colors: typeColors('Lotta'),
                height: 42,
                onTap: () => _challengeInRegion(me),
              ),
            ),
          // le tue tracce qui e nel resto della zona, sempre in vista
          MyTracesHere(party: _party!, me: me, pos: pos!, round: _i(st['round'])),
          // eventi della tua zona (con le loro azioni)
          ..._eventCards(events, st, pos, me, onlyHere: true, inCard: true),
          _zoneGym(pos, st, user, events),
          _champion(pos, st, user),
          _title(pos, st, user),
          _myLegendary(user),
        ] else if (!kTableMode) ...[
          const SizedBox(height: 10),
          DropButton(
            label: 'Emporio',
            icon: Icons.storefront,
            colors: Pal.gold,
            height: 44,
            onTap: () => showShop(context, _s.userName!),
          ),
          if (pos != null && st != null) _champion(pos, st, user), // dal vivo il Campione è nell'Hub centrale
          if (pos != null && st != null) _title(pos, st, user),
          _myLegendary(user),
        ],
      ]),
    );
  }

  /// Eventi di zona con le loro azioni (prendi uno strumento, sfida il leggendario).
  /// [onlyHere]: solo quelli della tua zona; [inCard]: riquadri semplici da mettere dentro "La tua posizione".
  List<Widget> _eventCards(List<Map<String, dynamic>> events, Map<String, dynamic> st, Map? pos, String me,
      {bool onlyHere = false, bool inCard = false}) {
    final round = _i(st['round']);
    final shown = events
        .where((e) => e['status'] == 'announced' || e['status'] == 'active')
        .where((e) => !onlyHere || e['zone'] == pos?['zone'])
        .toList()
      ..sort((a, b) => _i(a['startRound']).compareTo(_i(b['startRound'])));
    return [
      for (final e in shown)
        Builder(builder: (_) {
          final def = eventDef(e['defId'] as String);
          final z = zoneSpec(e['zone'] as String);
          final active = e['status'] == 'active';
          final text = (active ? def.active : def.announce).replaceAll('{zone}', z.name);
          final title = def.legendary && active ? 'Leggendario: ${e['legendaryName']}' : def.name;
          final blocked = [for (final b in (e['blocked'] as List? ?? [])) _i(b)];
          final here = pos?['zone'] == e['zone'];
          final claimed = (e['claimedBy'] as List? ?? []).contains(me);
          final defeated = e['defeatedBy'] != null;
          final when = kTableMode && !kTableTurns
              // fasi del giorno: "fino a stasera", "nel pomeriggio"
              ? (active
                  ? 'Dura ${untilLabel(_i(e['endRound']), round)}'
                  : (_i(e['startRound']) >= TableService.kManualStart
                      ? 'Il Master lo attiverà a breve'
                      : 'Arriva ${whenLabel(_i(e['startRound']), round)}'))
              : active
              ? 'Ancora ${_i(e['endRound']) - round + 1} ${_i(e['endRound']) - round + 1 == 1 ? 'giro' : 'giri'}'
              : (_i(e['startRound']) >= TableService.kManualStart
                  ? 'Il Master lo attiverà a breve'
                  : (_i(e['startRound']) - round <= 1 ? 'Parte al prossimo giro' : 'Parte tra ${_i(e['startRound']) - round} giri'));
          final body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (inCard)
                Text(active ? 'EVENTO IN CORSO' : 'EVENTO IN ARRIVO',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: active ? Pal.bad : Pal.warn)),
              Text(title, style: TextStyle(fontSize: inCard ? 16 : 18, fontWeight: FontWeight.w800)),
              Text('${z.name} · $when', style: TextStyle(color: Pal.sub, fontSize: 12)),
              const SizedBox(height: 8),
              Text(text, style: const TextStyle(height: 1.35)),
              if (active) ...[
                const SizedBox(height: 6),
                Text(def.table, style: TextStyle(color: Pal.sub, fontStyle: FontStyle.italic, fontSize: 12)),
              ],
              if (blocked.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final b in blocked)
                    InfoChip(
                      '${kTableMode ? 'Settore $b' : LiveService.sectorLabel(z.id, b).replaceFirst('settore', 'Settore')} bloccato',
                      color: Pal.bad,
                    ),
                ]),
              ],
              if (active && def.claimItem) ...[
                const SizedBox(height: 10),
                DropButton(
                  label: claimed ? 'Strumento già preso' : (here ? 'Prendi uno strumento' : 'Devi essere in ${z.name}'),
                  icon: Icons.card_giftcard,
                  height: 44,
                  onTap: (_busy || claimed || !here)
                      ? null
                      : () => _run(() async {
                            final name = await TableService.claimEventItem(_party!, e['id'] as String, me);
                            if (mounted) snack(context, 'Hai ottenuto: $name');
                          }),
                ),
              ],
              if (active && def.legendary) ...[
                const SizedBox(height: 10),
                Builder(builder: (_) {
                  // al tavolo il leggendario sta in un settore preciso (impervio)
                  final sec = kTableMode && e['sector'] != null ? _i(e['sector']) : null;
                  final there = here && (sec == null || _i(pos?['sector']) == sec);
                  return DropButton(
                  label: defeated
                      ? 'Già sconfitto'
                      : (there
                          ? 'Sfida ${e['legendaryName']}'
                          : 'Devi essere in ${z.name}${sec == null ? '' : ', settore $sec'}'),
                  icon: Icons.bolt,
                  colors: Pal.gold,
                  height: 44,
                  onTap: (_busy || defeated || !there)
                      ? null
                      : () => _run(() async {
                            final s = _s;
                            final id = await TableService.challengeLegendary(
                              party: _party!,
                              eventId: e['id'] as String,
                              uid: s.userName!,
                              pk: s.pokemonId!,
                              createBattle: (gym, extra) => BattleService.createGymBattle(
                                party: _party!,
                                gymId: 'legendary-${e['id']}',
                                gym: gym,
                                uid: s.userName!,
                                pk: s.pokemonId!,
                                extra: extra,
                              ),
                            );
                            if (mounted) _goBattle(id);
                          }),
                  );
                }),
              ],
            ]);
          if (inCard) {
            return Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Pal.card.withOpacity(0.7),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: active ? Pal.bad : Pal.warn, width: 1.5),
              ),
              child: body,
            );
          }
          return DropCard(
            colors: typeColors(z.type),
            label: active ? 'IN CORSO' : 'IN ARRIVO',
            labelOnTop: true,
            child: body,
          );
        }),
    ];
  }

  Widget _zoneCard(ZoneSpec z, Map? pos, List<Map<String, dynamic>> events, Map<String, dynamic> st, String me) {
    final colors = typeColors(z.type);
    final mineZone = pos?['zone'] == z.id;
    final blocked = TableService.blockedSectors(events, z.id, mob: _mob);
    final zoneEvents = events.where((e) => e['zone'] == z.id && (e['status'] == 'active' || e['status'] == 'announced')).toList();
    final links = TableService.linksOf(st);
    final linked = [
      for (final o in kZones)
        if (o.id != z.id && links.contains(TableService.linkKey(z.id, o.id))) o.name,
    ];
    return DropCard(
      colors: colors,
      label: mineZone ? '${z.name} · sei qui' : z.name,
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (kTableMode) ...[
          Text(
            linked.isEmpty ? 'Nessun collegamento diretto' : 'Collegata a: ${linked.join(', ')}',
            style: TextStyle(color: Pal.sub, fontSize: 12),
          ),
          const SizedBox(height: 6),
        ],
        if (zoneEvents.isNotEmpty) ...[
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in zoneEvents)
              InfoChip(
                e['status'] == 'active' ? eventDef(e['defId'] as String).name : 'In arrivo: ${eventDef(e['defId'] as String).name}',
                color: e['status'] == 'active' ? Pal.bad : Pal.warn,
              ),
          ]),
          const SizedBox(height: 10),
        ],
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (var s = 1; s <= z.sectors; s++) _sector(z, s, colors, mineZone && _i(pos!['sector']) == s, blocked.contains(s), st, events, pos),
        ]),
      ]),
    );
  }

  Widget _sector(ZoneSpec z, int s, List<Color> colors, bool here, bool blocked, Map<String, dynamic> st, List<Map<String, dynamic>> events, Map? pos) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        _move(z, s, st, events, pos);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 48,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: here ? LinearGradient(colors: colors) : null,
          color: here ? null : (blocked ? Pal.line : Pal.card),
          border: Border.all(color: blocked ? Pal.sub : colors.first, width: 2),
        ),
        child: here
            ? const Icon(Icons.person_pin_circle, color: Colors.white)
            : blocked
                ? Icon(Icons.block, color: Pal.sub, size: 20)
                : Text(
                    // dal vivo i settori sono i punti cardinali
                    !kTableMode && z.sectors == 4 ? const ['N', 'E', 'S', 'O'][s - 1] : '$s',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: colors.first),
                  ),
      ),
    );
  }
}

// =============================================================================
//  Barra dei turni e osservatore (usati dalla home in modalità Tavolo)
// =============================================================================

/// Barra compatta sempre visibile: giro, chi gioca, azioni rimaste.
/// Al tavolo, nella barra in alto a sinistra di "Companion": l'icona della fase del giorno (toccandola: giorno e fase).
class PhaseIcon extends StatelessWidget {
  const PhaseIcon({super.key});

  @override
  Widget build(BuildContext context) {
    if (!kTableMode || kTableTurns) return const SizedBox.shrink();
    final uid = context.read<Session>().userName;
    if (uid == null) return const SizedBox.shrink();
    return StreamBuilder<String?>(
      stream: ItemService.watchActualParty(uid),
      builder: (context, ps) {
        final p = ps.data;
        if (p == null) return const SizedBox.shrink();
        return StreamBuilder<Map<String, dynamic>?>(
          stream: TableService.watchState(p),
          builder: (context, snap) {
            final st = snap.data;
            if (st == null || st['started'] != true) return const SizedBox.shrink();
            final round = _i(st['round']);
            // riquadro nello stile della striscia degli eventi in corso
            return Tooltip(
              message: phaseLabel(round),
              triggerMode: TooltipTriggerMode.tap,
              child: Container(
                margin: const EdgeInsets.only(right: 8),
                width: 38,
                height: 34,
                alignment: Alignment.center,
                // il cerchio del cambio di fase vola fin qui
                child: Builder(builder: (c) {
                  PhaseAnchor.context = c;
                  return Image.asset(phaseImage(round), fit: BoxFit.contain);
                }),
              ),
            );
          },
        );
      },
    );
  }
}

/// Dal vivo: giro, conto alla rovescia al prossimo e zona in cui ti trovi.
class TurnBar extends StatelessWidget {
  const TurnBar({super.key});

  /// Fasi del giorno: giorno, fase e azioni che mancano alla prossima.
  Widget _liveBar(Map<String, dynamic> st, Map<String, dynamic>? user) {
    final next = TableService.nextRoundAt(st);
    final pos = user?['pos'] as Map?;
    final busy = LiveService.left(user?['busyUntil']) != null;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: busy ? Pal.tint(const Color(0xFFFFE9E9)) : Pal.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: busy ? Pal.bad : Pal.line, width: 2),
      ),
      child: Row(children: [
        Icon(Icons.timer_outlined, color: Pal.sub),
        const SizedBox(width: 10),
        Text('Giro ${_i(st['round'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            pos == null ? 'Fuori dalle zone' : zoneSpec('${pos['zone']}').name,
            overflow: TextOverflow.ellipsis,
            style: pos == null
                ? TextStyle(fontWeight: FontWeight.w700, color: Pal.sub)
                : TextStyle(fontFamily: 'BerkshireSwash', fontSize: 16, color: Pal.sub),
          ),
        ),
        if (next != null) ...[
          Text('prossimo ', style: TextStyle(fontSize: 12, color: Pal.sub)),
          Countdown(next, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = context.read<Session>().userName!;
    return StreamBuilder<Map<String, dynamic>>(
      stream: ItemService.watchUserFields(uid, const ['actualParty', 'pos', 'busyUntil']),
      builder: (context, uSnap) {
        final p = uSnap.data?['actualParty'];
        if (p is! String || p.isEmpty) return const SizedBox.shrink();
        return StreamBuilder<Map<String, dynamic>?>(
          stream: TableService.watchState(p),
          builder: (context, snap) {
            final st = snap.data;
            if (st == null || st['started'] != true) return const SizedBox.shrink();
            if (!kTableMode) return _liveBar(st, uSnap.data);
            if (!kTableTurns) return const SizedBox.shrink(); // la fase è nell'icona in alto, accanto a "Companion"
            if (st['order'] is! List) return const SizedBox.shrink();
            final order = List<String>.from(st['order'] as List);
            final current = order[_i(st['idx'])];
            final mine = current == uid;
            return Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: mine ? Pal.tint(const Color(0xFFFFF4D6)) : Pal.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: mine ? Pal.warn : Pal.line, width: 2),
              ),
              child: Row(children: [
                Icon(Icons.casino_outlined, color: mine ? Pal.warn : Pal.sub),
                const SizedBox(width: 10),
                Text('Giro ${_i(st['round'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(mine ? 'Tocca a te!' : 'Tocca a $current',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w700, color: mine ? Pal.ink : Pal.sub)),
                ),
                Text('${_i(st['actionsLeft'])}/${_i(st['actionsPerTurn'])} azioni',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: Pal.sub)),
              ]),
            );
          },
        );
      },
    );
  }
}

/// Osservatore invisibile: tiene aggiornato il giro corrente, avvisa quando
/// tocca a te e quando un evento di zona viene annunciato, parte o finisce.
/// Dal vivo fa anche avanzare l'orologio dei giri e ricava zona e settore dal GPS.
class TableWatcher extends StatefulWidget {
  const TableWatcher({super.key});
  @override
  State<TableWatcher> createState() => _TableWatcherState();
}

class _TableWatcherState extends State<TableWatcher> {
  StreamSubscription? _userSub, _stateSub, _evSub, _zoneSub, _partySub;
  Map<String, dynamic>? _lastState, _partyDoc;
  Timer? _clock;
  String? _party;
  String? _turnKey;
  int? _lastRound;
  bool _evFirst = true;
  bool _started = false;
  final Map<String, String> _statuses = {};
  Map<String, LiveZone> _zones = {};
  String? _posKey; // ultima zona/settore scritta dal GPS
  String? _startKey; // avvio della partita (per accorgersi di un riavvio)
  late final String _uid;

  @override
  void initState() {
    super.initState();
    _uid = context.read<Session>().userName!;
    _userSub = ItemService.watchUser(_uid).listen((u) {
      final p = u?['actualParty'];
      final party = p is String && p.isNotEmpty ? p : null;
      if (party != _party) _subscribe(party);
    });
    if (!kTableMode) {
      // dal vivo: chi ha la app aperta controlla l'orologio (lo fa avanzare uno solo, con una transazione)
      _clock = Timer.periodic(const Duration(seconds: 15), (_) => _tick());
    }
  }

  Future<void> _tick() async {
    if (_party == null || !_started) return;
    try {
      await TableService.tickLive(_party!);
    } catch (e) {
      debugPrint('Errore orologio: $e');
    }
  }

  void _subscribe(String? party) {
    _stateSub?.cancel();
    _evSub?.cancel();
    _zoneSub?.cancel();
    _partySub?.cancel();
    _lastState = _partyDoc = null;
    _party = party;
    _turnKey = null;
    _lastRound = null;
    _evFirst = true;
    _posKey = null;
    _zones = {};
    _statuses.clear();
    TableClock.state = null; // livello e posizioni della partita di prima
    if (party == null) return;
    _stateSub = TableService.watchState(party).listen(_onState);
    _evSub = TableService.watchEvents(party).listen(_onEvents);
    // settori e biomi sempre aggiornati (servono anche fuori dalla tab Tavolo, es. all'Emporio)
    _partySub = PartyService.watchParty(party).listen((p) {
      _partyDoc = p;
      _syncLayout();
    });
    if (!kTableMode) {
      _zoneSub = LiveService.watchZones(party).listen((z) {
        _zones = z;
        _syncPos(context.read<LocationService>());
      });
    }
  }

  /// Dal vivo: zona e settore in base al GPS (null = fuori dalle zone).
  void _syncPos(LocationService loc) {
    final p = loc.position;
    if (kTableMode || _party == null || p == null) return;
    final pos = LiveService.locate(_zones, p.latitude, p.longitude);
    final key = pos == null ? '-' : '${pos['zone']}/${pos['sector']}';
    if (key == _posKey) return;
    final prevZone = _posKey?.split('/').first;
    _posKey = key;
    TableService.updateLivePos(_uid, pos, party: _started ? _party : null).catchError((e) {
      _posKey = null; // si riprova alla prossima posizione
      debugPrint('Errore posizione di zona: $e');
    });
    if (pos != null && prevZone != null && prevZone != pos['zone']) {
      // può essere chiamata durante il build: l'avviso va al frame successivo
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) snack(context, '📍 Sei entrato in ${zoneSpec('${pos['zone']}').name}');
      });
    }
  }

  void _syncLayout() {
    if (!kTableMode) return;
    TableLayout.sectors = TableService.sectorsOf(_lastState, _partyDoc);
    TableLayout.biomes = _lastState?['started'] == true ? TableService.biomesOf(_lastState) : null;
    TableLayout.hexMap = _lastState?['started'] == true ? TableService.hexMapOf(_lastState) : null;
  }

  void _onState(Map<String, dynamic>? st) {
    _lastState = st;
    _syncLayout();
    if (st == null) return;
    TableClock.round = _i(st['round']);
    TableClock.actions = _i(st['actions']);
    TableClock.state = st;
    _started = st['started'] == true;
    if (!_started) return;
    if (kTableMode && !kTableTurns) {
      // fasi del giorno: avviso al cambio di fase (niente "tocca a te")
      // il popup della nuova fase lo apre GamePopupsWatcher (lib/widgets/game_popups.dart)
      final r = _i(st['round']);
      if (_lastRound != null && r > _lastRound! && mounted) HapticFeedback.mediumImpact();
      _lastRound = r;
      return;
    }
    if (!kTableMode) {
      // (ri)avvio: la partita ha azzerato le posizioni, il GPS deve riscriverle
      final startKey = '${st['startedAt']}';
      if (startKey != _startKey) {
        _startKey = startKey;
        _posKey = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _syncPos(context.read<LocationService>());
        });
      }
      final r = _i(st['round']);
      if (_lastRound != null && r != _lastRound && mounted) snack(context, '⏱ Inizia il giro $r');
      _lastRound = r;
      return;
    }
    if (st['order'] is! List) return;
    final order = List<String>.from(st['order'] as List);
    final key = '${_i(st['round'])}_${_i(st['idx'])}';
    if (_turnKey != null && key != _turnKey && order[_i(st['idx'])] == _uid && mounted) {
      HapticFeedback.heavyImpact();
      snack(context, '🎲 Tocca a te! Hai ${_i(st['actionsLeft'])} azioni');
    }
    _turnKey = key;
  }

  void _onEvents(QuerySnapshot<Map<String, dynamic>> snap) {
    for (final d in snap.docs) {
      final e = d.data();
      final status = e['status'] as String? ?? 'scheduled';
      final prev = _statuses[d.id];
      _statuses[d.id] = status;
      if (_evFirst || prev == status || !mounted) continue;
      final def = eventDef(e['defId'] as String);
      final z = zoneSpec(e['zone'] as String).name;
      if (status == 'announced') {
        snack(context, '⚠️ ${def.announce.replaceAll('{zone}', z)}');
      } else if (status == 'active') {
        snack(context, '🌋 ${def.name}: ${def.active.replaceAll('{zone}', z)}');
      } else if (status == 'ended') {
        snack(context, 'L’evento “${def.name}” è terminato');
      }
    }
    _evFirst = false;
  }

  @override
  void dispose() {
    _userSub?.cancel();
    _stateSub?.cancel();
    _evSub?.cancel();
    _zoneSub?.cancel();
    _partySub?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // dal vivo si ricostruisce a ogni nuova posizione GPS
    if (!kTableMode) _syncPos(context.watch<LocationService>());
    return const SizedBox.shrink();
  }
}

/// Fascia scura in cima alla home (tavolo e dal vivo): eventi di zona in corso o annunciati,
/// con quanti giri mancano alla fine (in corso) o all'inizio (in arrivo).
class ZoneEventsStrip extends StatelessWidget {
  const ZoneEventsStrip({super.key});

  static String _giri(int n) => n == 1 ? '1 giro' : '$n giri';

  @override
  Widget build(BuildContext context) {
    final uid = context.read<Session>().userName!;
    return StreamBuilder<String?>(
      stream: ItemService.watchActualParty(uid),
      builder: (context, uSnap) {
        final p = uSnap.data;
        if (p == null) return const SizedBox.shrink();
        return StreamBuilder<Map<String, dynamic>?>(
          stream: TableService.watchState(p),
          builder: (context, stSnap) {
            final st = stSnap.data;
            if (st == null || st['started'] != true) return const SizedBox.shrink();
            final round = _i(st['round']);
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: TableService.watchEvents(p),
              builder: (context, evSnap) {
                final events = [
                  for (final d in evSnap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
                    if (d.data()['status'] == 'active' || d.data()['status'] == 'announced') d.data(),
                ]..sort((a, b) {
                    final byStatus = (a['status'] == 'active' ? 0 : 1).compareTo(b['status'] == 'active' ? 0 : 1);
                    return byStatus != 0 ? byStatus : _i(a['startRound']).compareTo(_i(b['startRound']));
                  });
                if (events.isEmpty) return const SizedBox.shrink();
                return Container(
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(color: Pal.strip, borderRadius: BorderRadius.circular(18)),
                  child: Column(children: [
                    for (var i = 0; i < events.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: Colors.white.withOpacity(0.12)),
                      _row(events[i], round),
                    ],
                  ]),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _row(Map<String, dynamic> e, int round) {
    final active = e['status'] == 'active';
    final zone = zoneSpec(e['zone'] as String? ?? '');
    final legendary = e['legendary'] == true;
    final name = legendary && active && e['legendaryName'] != null
        ? 'Leggendario: ${e['legendaryName']}'
        : (e['name'] as String? ?? eventDef(e['defId'] as String).name);
    final start = _i(e['startRound']);
    final String when;
    final phases = kTableMode && !kTableTurns;
    if (active) {
      when = phases ? untilLabel(_i(e['endRound']), round) : 'finisce tra ${_giri(_i(e['endRound']) - round + 1)}';
    } else if (start >= TableService.kManualStart) {
      when = 'inizio deciso dal Master';
    } else {
      when = phases ? whenLabel(start, round) : 'inizia tra ${_giri((start - round).clamp(1, 999))}';
    }
    final tagColor = active ? Pal.bad : Pal.warn;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Container(
          width: 78,
          padding: const EdgeInsets.symmetric(vertical: 4),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: tagColor.withOpacity(0.2), borderRadius: BorderRadius.circular(8)),
          child: Text(active ? 'IN CORSO' : 'IN ARRIVO',
              style: TextStyle(color: tagColor, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
            Text(zone.name, style: TextStyle(color: Colors.white.withOpacity(0.65), fontSize: 12)),
          ]),
        ),
        const SizedBox(width: 8),
        Text(when,
            textAlign: TextAlign.right,
            style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 12, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// Striscia in alto (come quella degli eventi): al tavolo dove sei (zona e settore) e le tracce che stai lasciando,
/// qui e nel resto della zona.
class PositionStrip extends StatelessWidget {
  const PositionStrip({super.key});

  @override
  Widget build(BuildContext context) {
    if (!kTableMode) return const SizedBox.shrink();
    final uid = context.read<Session>().userName!;
    return StreamBuilder<String?>(
      stream: ItemService.watchActualParty(uid),
      builder: (context, uSnap) {
        final p = uSnap.data;
        if (p == null) return const SizedBox.shrink();
        return StreamBuilder<Map<String, dynamic>?>(
          stream: TableService.watchState(p),
          builder: (context, stSnap) {
            final st = stSnap.data;
            if (st == null || st['started'] != true) return const SizedBox.shrink();
            return StreamBuilder<Map<String, dynamic>?>(
              stream: ItemService.watchUserFields(uid, const ['pos']),
              builder: (context, meSnap) {
                final pos = meSnap.data?['pos'] as Map?;
                if (pos == null) return const SizedBox.shrink();
                return _strip(p, uid, pos, _i(st['round']));
              },
            );
          },
        );
      },
    );
  }

  Widget _strip(String party, String uid, Map pos, int round) {
    final zone = zoneSpec('${pos['zone']}');
    final sector = _i(pos['sector']);
    final type = TableLayout.typeOf(zone.id, sector);
    final colors = typeColors(zone.type);
    final white = TextStyle(color: Colors.white.withOpacity(0.65), fontSize: 12);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: shared('here:traces:$party:$uid',
          () => PartyService.party(party).collection('traces').where('uid', isEqualTo: uid).snapshots()),
      builder: (context, snap) {
        final inZone = [
          for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
            if (d.data()['zone'] == zone.id && d.data()['old'] != true && traceVisible(d.data(), round)) d.data(),
        ];
        final here = [for (final t in inZone) if (_i(t['sector']) == sector) t];
        final others = {for (final t in inZone) if (_i(t['sector']) != sector) _i(t['sector'])}.length;
        final scene = sectorScene(zone.id, sector); // ambientazione del settore (per ora solo l'Hub)
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          padding: EdgeInsets.fromLTRB(14, scene == null ? 10 : 64, 14, 10),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Pal.strip,
            borderRadius: BorderRadius.circular(18),
            image: scene == null
                ? null
                : DecorationImage(
                    image: AssetImage(scene),
                    fit: BoxFit.cover,
                    alignment: const Alignment(0, 0.2),
                    // scurisce l'immagine perché i testi bianchi restino leggibili
                    colorFilter: ColorFilter.mode(Colors.black.withOpacity(0.18), BlendMode.darken),
                  ),
          ),
          child: Container(
           decoration: scene == null
               ? null
               : BoxDecoration(
                   color: Colors.black.withOpacity(0.45),
                   borderRadius: BorderRadius.circular(12),
                 ),
           padding: scene == null ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
           child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: colors.first, borderRadius: BorderRadius.circular(10)),
              child: Icon(type?.icon ?? Icons.place, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(zone.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontFamily: 'BerkshireSwash', fontSize: 17)),
                Text(
                    TableLayout.isGuild(zone.id, sector)
                        ? 'La Gilda · settore $sector'
                        : '${TableLayout.gymPlace(zone.id, sector) ?? type?.label ?? 'Settore'} · settore $sector',
                    overflow: TextOverflow.ellipsis,
                    style: white),
              ]),
            ),
            if (!kOpenPositions) const SizedBox(width: 8),
            if (!kOpenPositions) Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Text('Tracce qui ', style: white),
                here.isEmpty
                    ? const Text('nessuna', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))
                    : TraceMeter(strongestTrace(here), label: true),
              ]),
              Text(others == 0 ? 'nel resto della zona: nessuna' : 'nel resto della zona: $others ${others == 1 ? 'settore' : 'settori'}',
                  style: white),
            ]),
          ]),
          ),
        );
      },
    );
  }
}

/// Le tue tracce nel settore in cui sei: un'orma per ogni livello (debole, chiara, evidente), piene fino alla più forte.
class _PawRow extends StatelessWidget {
  final String party, me;
  final Map pos;
  final int round;
  const _PawRow({required this.party, required this.me, required this.pos, required this.round});

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: shared('here:traces:$party:$me',
            () => PartyService.party(party).collection('traces').where('uid', isEqualTo: me).snapshots()),
        builder: (context, snap) {
          final here = [
            for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
              if (d.data()['zone'] == pos['zone'] &&
                  _i(d.data()['sector']) == _i(pos['sector']) &&
                  d.data()['old'] != true &&
                  traceVisible(d.data(), round))
                d.data(),
          ];
          final s = here.isEmpty ? 0 : strongestTrace(here);
          return Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 1; i <= kTraceMaxStrength; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Opacity(
                  opacity: i <= s ? 1 : 0.35,
                  child: Image.asset(
                    'assets/images/icons/orma.png',
                    width: 28,
                    height: 28,
                    // vuote: in bianco trasparente
                    color: i <= s ? null : Colors.white,
                    colorBlendMode: i <= s ? null : BlendMode.srcIn,
                  ),
                ),
              ),
            const SizedBox(width: 6),
            Text(s == 0 ? 'nessuna' : traceStrengthLabel(s),
                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800)),
          ]);
        },
      );
}
