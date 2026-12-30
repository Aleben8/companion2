import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../constants.dart';
import '../abilities.dart';
import '../mode.dart';
import '../table/levels.dart' show kOpenPositions;
import '../progress.dart';
import '../services/ability_service.dart';
import '../services/progress_service.dart';
import '../services/session.dart';
import '../theme.dart';
import 'common.dart';
import 'drop.dart';
import 'popup_queue.dart';

const _levelColors = [Color(0xFF3E8ED0), Color(0xFF8CC7F0)];

/// Nomi delle statistiche per la scelta del livello (con l'effetto fuori dalla lotta).
Map<String, String> get _statNames => {for (final e in kStatLabels.entries) e.key: '${e.value} (${kStatUses[e.key]!.$2})'};

/// "Sali di livello!": quando ci sono livelli da scegliere si apre il popup e, finché non scegli, la scheda resta in cima
/// alla Home. Due scelte: +2 a una statistica (al massimo +4 sulla stessa) o una nuova abilità (finché il kit non è
/// completo).
class LevelUpCard extends StatefulWidget {
  const LevelUpCard({super.key});
  @override
  State<LevelUpCard> createState() => _LevelUpCardState();
}

class _LevelUpCardState extends State<LevelUpCard> {
  StreamSubscription? _sub;
  String? _shown;
  bool _busy = false, _open = false;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    _sub = AbilityService.watchPokemon(s.userName!, s.pokemonId!).listen((pk) {
      final n = pendingLevelUps(pk);
      if (n <= 0) return;
      final key = '${levelOf(pk)}:$n';
      if (key == _shown || _open) return;
      _shown = key;
      PopupQueue.instance.add(PopupPriority.choice, _popup, valid: () => mounted); // dopo la barra dei PE
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _popup() async {
    if (!mounted) return;
    final s = context.read<Session>();
    _open = true;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sali di livello!'),
        content: SingleChildScrollView(
          child: StreamBuilder<Map<String, dynamic>?>(
            stream: AbilityService.watchPokemon(s.userName!, s.pokemonId!),
            builder: (context, snap) => _choices(snap.data, close: () => Navigator.of(ctx).pop()),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Più tardi'))],
      ),
    );
    _open = false;
  }

  Future<void> _run(Future<void> Function() f, {VoidCallback? close}) async {
    setState(() => _busy = true);
    try {
      await f();
      close?.call();
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Le due scelte. [close]: chiude il popup dopo la scelta (nella scheda non serve).
  Widget _choices(Map<String, dynamic>? pk, {VoidCallback? close}) {
    final uid = context.read<Session>().userName!;
    final n = pendingLevelUps(pk);
    if (n <= 0) return const Text('Fatto! Non hai altri livelli da scegliere.');
    final bonus = statBonusOf(pk);
    final kitDone = kitComplete(pk);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Sei al livello ${levelOf(pk)}${n > 1 ? ': hai $n scelte da fare' : ''}. Scegli come crescere.',
          style: TextStyle(color: Pal.sub, fontSize: 12)),
      const SizedBox(height: 10),
      Text('Migliora una statistica (+$kStatStep, al massimo +$kStatMaxBonus sulla stessa)',
          style: const TextStyle(fontWeight: FontWeight.w800)),
      for (final st in kLevelStats)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: DropButton(
            label: canRaiseStat(pk, st)
                ? '${_statNames[st]} +$kStatStep${(bonus[st] ?? 0) > 0 ? ' (ora +${bonus[st]})' : ''}'
                : '${_statNames[st]} · già +$kStatMaxBonus',
            colors: _levelColors,
            height: 40,
            busy: _busy,
            onTap: canRaiseStat(pk, st) ? () => _run(() => ProgressService.raiseStat(uid, st), close: n <= 1 ? close : null) : null,
          ),
        ),
      if (!kitDone) ...[
        const SizedBox(height: 12),
        const Text('Oppure una nuova abilità', style: TextStyle(fontWeight: FontWeight.w800)),
        Text('Si apre la scelta tra le abilità del tuo Pokémon ancora da sbloccare.',
            style: TextStyle(color: Pal.sub, fontSize: 12)),
        const SizedBox(height: 6),
        DropButton(
          label: 'Nuova abilità',
          colors: Pal.gold,
          height: 40,
          busy: _busy,
          onTap: () => _run(() async {
            final t = await ProgressService.chooseAbility(uid);
            if (mounted) snack(context, t);
          }, close: close),
        ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<Session>();
    return StreamBuilder<Map<String, dynamic>?>(
      stream: AbilityService.watchPokemon(s.userName!, s.pokemonId!),
      builder: (context, snap) {
        if (pendingLevelUps(snap.data) <= 0) return const SizedBox.shrink();
        return DropCard(colors: _levelColors, label: 'Sali di livello!', labelOnTop: true, child: _choices(snap.data));
      },
    );
  }
}

/// Scheda "Esperienza" (tab Statistiche): livello, PE verso il prossimo, statistiche aggiunte.
class ExperienceCard extends StatelessWidget {
  final Map<String, dynamic>? pokemon;
  const ExperienceCard({super.key, required this.pokemon});

  @override
  Widget build(BuildContext context) {
    final lv = levelOf(pokemon), xpQ = xpQOf(pokemon);
    final next = nextLevelXp(lv);
    final from = kLevelXp[lv - 1];
    final ratio = next == null ? 1.0 : ((xpQ / 4 - from) / (next - from)).clamp(0.0, 1.0);
    final bonus = statBonusOf(pokemon)..removeWhere((_, v) => v == 0);
    return DropCard(
      colors: _levelColors,
      label: 'Esperienza',
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('Livello $lv', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          // "Come si guadagnano i PE": la tabella completa (icona provvisoria)
          IconButton(
            tooltip: 'Come si guadagnano i PE',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.info_outline, size: 20, color: Pal.sub),
            onPressed: () => showXpTable(context),
          ),
          const Spacer(),
          Text(next == null ? '${xpLabel(xpQ)} PE · livello massimo' : '${xpLabel(xpQ)} / $next PE',
              style: TextStyle(color: Pal.sub, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: ratio, minHeight: 8, color: _levelColors.first, backgroundColor: Pal.bg),
        ),
        const SizedBox(height: 8),
        Text(
          bonus.isEmpty
              ? 'Nessuna statistica migliorata finora.'
              : 'Statistiche migliorate: ${bonus.entries.map((e) => '${e.key} +${e.value}').join(', ')}',
          style: TextStyle(color: Pal.sub, fontSize: 12),
        ),
        Text(
            kTableMode
                ? 'PE: lotte vinte o perse${kOpenPositions ? '' : ', locali, tracce'} e cambi di zona. Si azzerano a ogni nuova partita.'
                : 'PE: lotte vinte o perse e zone nuove. Si azzerano a ogni nuova partita.',
            style: TextStyle(color: Pal.sub, fontSize: 11)),
      ]),
    );
  }
}

/// Tabella "Come si guadagnano i PE" (dalla scheda Esperienza). I numeri vengono dalle costanti di lib/progress.dart.
Future<void> showXpTable(BuildContext context) {
  String q(int quarters) => xpLabel(quarters);
  Widget row(String what, String pe, [String? note]) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(what),
              if (note != null) Text(note, style: TextStyle(color: Pal.sub, fontSize: 11)),
            ]),
          ),
          const SizedBox(width: 8),
          Text(pe, style: TextStyle(fontWeight: FontWeight.w800, color: _levelColors.first)),
        ]),
      );
  Widget title(String t) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 2),
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      );
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Come si guadagnano i PE'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          title('Lotte (vinte o perse, contro chiunque)'),
          row('Selvatico battuto o catturato', '$kXpWild'),
          row('Giocatore mai battuto prima', '$kXpPvpNew', 'se non è di livello più basso del tuo'),
          row('Giocatore già battuto, o di livello più basso', '$kXpPvpAgain'),
          row('Bonus: giocatore di livello più alto', '+$kXpPvpHigherBonus'),
          row('Capopalestra, prima vittoria nella partita', '$kXpGymFirst'),
          row('Capopalestra già battuto', '$kXpGymAgain'),
          row('Leggendario, il tuo leggendario o il Campione', '$kXpLegend'),
          row('Sconfitta o pareggio', '$kXpDefeat'),
          row('Fuga', '0'),
          title('Esplorazione (anche se non trovi nulla)'),
          if (kTableMode) ...[
            if (!kOpenPositions) row('Parla con i locali', q(kXpExploreQ), 'una volta per zona al giorno, anche se la prova fallisce'),
            if (!kOpenPositions) row('Cerca tracce', q(kXpExploreQ), 'una volta per settore al giorno'),
            row('Cambio di zona', q(kXpExploreQ), 'al massimo 2 cambi di zona al giorno'),
          ] else
            row('Entrare in un’altra zona', q(kXpExploreQ), 'una volta per zona al giorno'),
          title('Livelli'),
          for (var i = 1; i < kLevelXp.length; i++) row('Livello ${i + 1}', '${kLevelXp[i]} PE'),
          const SizedBox(height: 8),
          Text('A ogni livello scegli: +$kStatStep a una statistica (al massimo +$kStatMaxBonus sulla stessa) oppure una '
              'nuova abilità. Tutto si azzera a ogni nuova partita.',
              style: TextStyle(color: Pal.sub, fontSize: 12)),
        ]),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Ok'))],
    ),
  );
}
