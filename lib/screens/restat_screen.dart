import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants.dart';
import '../families.dart';
import '../progress.dart';
import '../services/battle_service.dart';
import '../services/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/start_ability_picker.dart';
import '../widgets/stats_editor.dart';

/// Personaggi creati prima del secondo pilot (pilot-2.md 1.1): le statistiche hanno nomi ed effetti nuovi e c'è la
/// Percezione. Al primo accesso si ridistribuiscono tutti i [kStatPointsTotal] punti (partendo da quelli di prima).
class RestatScreen extends StatefulWidget {
  const RestatScreen({super.key});

  /// Il Pokémon va aggiornato? (non ha ancora la Percezione o l'abilità iniziale)
  static bool needed(Map<String, dynamic>? pokemon) => needsStats(pokemon) || needsStartAbility(pokemon);
  static bool needsStats(Map<String, dynamic>? pokemon) => pokemon != null && pokemon['Per'] == null;
  static bool needsStartAbility(Map<String, dynamic>? pokemon) =>
      pokemon != null &&
      pokemon['startAbility'] == null &&
      StartAbilityPicker.options(familyOfType('${pokemon['PkmTypePrim'] ?? ''}')?.key).isNotEmpty;

  @override
  State<RestatScreen> createState() => _RestatScreenState();
}

class _RestatScreenState extends State<RestatScreen> {
  late final Map<String, int> _stats;
  late final bool _askStats, _askAbility;
  String? _family, _startAbility;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final pk = context.read<Session>().pokemon;
    _askStats = RestatScreen.needsStats(pk);
    _askAbility = RestatScreen.needsStartAbility(pk);
    _family = familyOfType('${pk?['PkmTypePrim'] ?? ''}')?.key;
    _stats = {
      for (final k in kStatLabels.keys) k: ((pk?[k] as num?)?.toInt() ?? kStatMin).clamp(kStatMin, kStatMax),
    };
  }

  Future<void> _save() async {
    final why = (_askStats ? StatsEditor.problem(_stats) : null) ??
        (_askAbility && _startAbility == null ? 'Scegli l’abilità iniziale' : null);
    if (why != null) {
      snack(context, why, error: true);
      return;
    }
    setState(() => _saving = true);
    final s = context.read<Session>();
    try {
      final pk = s.pokemon ?? const <String, dynamic>{};
      // i PS attuali non superano i nuovi PS massimi (20 + Costituzione)
      final newMax = maxHpOf({...pk, ..._stats});
      final hp = BattleService.startHp(pk);
      await s.pokemonRef.update({
        if (_askStats) ..._stats,
        if (_askStats && hp > newMax) 'currentHp': newMax,
        if (_askAbility) ...{
          'startAbility': _startAbility,
          'abilities': FieldValue.arrayUnion([_startAbility])
        },
      });
      await s.reload();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) snack(context, 'Errore: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: Scaffold(
          appBar: AppBar(
            title: Text(_askStats ? 'Nuove statistiche' : 'Abilità iniziale'),
            automaticallyImplyLeading: false,
          ),
          body: ListView(padding: const EdgeInsets.all(20), children: [
            if (_askStats) ...[
              Text(
                'Le statistiche hanno nomi nuovi e ognuna serve anche fuori dalla lotta. C’è una sesta statistica, la '
                'Percezione, e i punti sono $kStatPointsTotal (minimo $kStatMin per statistica). Partiamo dai valori che '
                'avevi: sposta i punti come vuoi e conferma.',
                style: TextStyle(color: Pal.sub, height: 1.4),
              ),
              const SizedBox(height: 16),
              StatsEditor(stats: _stats, onChanged: () => setState(() {})),
              const SizedBox(height: 20),
            ],
            if (_askAbility) ...[
              Text(
                'Ogni personaggio ora ha un’abilità iniziale: la ricevi subito e a ogni nuova partita. Scegline una.',
                style: TextStyle(color: Pal.sub, height: 1.4),
              ),
              const SizedBox(height: 12),
              StartAbilityPicker(
                  family: _family, value: _startAbility, onChanged: (k) => setState(() => _startAbility = k)),
              const SizedBox(height: 20),
            ],
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Conferma'),
            ),
          ]),
        ),
      );
}
