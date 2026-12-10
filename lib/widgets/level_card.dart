import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../abilities.dart';
import '../progress.dart';
import '../services/ability_service.dart';
import '../services/progress_service.dart';
import '../services/session.dart';
import '../theme.dart';
import 'common.dart';
import 'drop.dart';

const _levelColors = [Color(0xFF3E8ED0), Color(0xFF8CC7F0)];

/// Nomi delle statistiche per la scelta del livello (con l'effetto fuori dalla lotta).
const Map<String, String> _statNames = {
  'Atk': 'Attacco',
  'AtkSpec': 'Attacco Speciale',
  'Def': 'Difesa',
  'DefSpec': 'Difesa Speciale (anche percezione: chi entra nel tuo settore)',
  'Vel': 'Velocità (anche destrezza: entrare senza farsi notare)',
};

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
      WidgetsBinding.instance.addPostFrameCallback((_) => _popup());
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
          style: const TextStyle(color: Pal.sub, fontSize: 12)),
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
        const Text('Si apre la scelta tra le abilità del tuo Pokémon ancora da sbloccare.',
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
          const Spacer(),
          Text(next == null ? '${xpLabel(xpQ)} PE · livello massimo' : '${xpLabel(xpQ)} / $next PE',
              style: const TextStyle(color: Pal.sub, fontWeight: FontWeight.w700)),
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
          style: const TextStyle(color: Pal.sub, fontSize: 12),
        ),
        const Text('PE: lotte vinte o perse, locali, tracce e cambi di zona. Si azzerano a ogni nuova partita.',
            style: TextStyle(color: Pal.sub, fontSize: 11)),
      ]),
    );
  }
}
