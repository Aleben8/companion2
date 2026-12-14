import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../abilities.dart';
import '../families.dart';
import '../mode.dart';
import '../services/ability_service.dart';
import '../services/companion_service.dart';
import '../services/session.dart';
import '../table/zones.dart';
import '../theme.dart';
import 'abilities_card.dart';
import 'common.dart';
import 'drop.dart';

/// Le catture della partita (solo al tavolo) e le abilità ottenute catturando (pilot-2.md 2: al massimo
/// [kMaxCatchAbilities], non contano nel kit). Toccando una cattura si apre la scheda con la sua famiglia.
class CatchesRow extends StatelessWidget {
  const CatchesRow({super.key});

  @override
  Widget build(BuildContext context) {
    if (!kTableMode) return const SizedBox.shrink();
    final s = context.read<Session>();
    final ref = s.pokemonRef;
    return StreamBuilder<Map<String, dynamic>?>(
      stream: AbilityService.watchPokemon(s.userName!, s.pokemonId!),
      builder: (context, pSnap) => StreamBuilder<List<Map<String, dynamic>>>(
        stream: CompanionService.watch(ref),
        builder: (context, cSnap) {
          final pk = pSnap.data ?? const <String, dynamic>{};
          final list = cSnap.data ?? const <Map<String, dynamic>>[];
          final got = [for (final k in catchAbilitiesOf(pk)) abilityDef(k)!];
          return DropCard(
            colors: const [Color(0xFF8FD3F4), Color(0xFF84A9F5)],
            label: 'Catture',
            labelOnTop: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (list.isEmpty)
                Text(
                    'Nessuna cattura in questa partita. Catturando un selvatico ottieni subito un’abilità attiva della sua '
                    'famiglia (al massimo $kMaxCatchAbilities, oltre al tuo kit).',
                    style: TextStyle(color: Pal.sub, fontSize: 12))
              else
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final c in list) _CatchChip(c: c, onTap: () => _sheet(context, pk, c)),
                ]),
              if (got.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('Abilità delle catture (${got.length}/$kMaxCatchAbilities)',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                for (final d in got) Padding(padding: const EdgeInsets.only(top: 6), child: AbilityTile(d, dense: true)),
              ],
            ]),
          );
        },
      ),
    );
  }

  static void _sheet(BuildContext context, Map<String, dynamic> pk, Map<String, dynamic> c) {
    final fam = familyDef('${c['family'] ?? ''}') ?? familyOfType('${c['type'] ?? ''}');
    final zone = c['zone'] is String ? zoneSpec(c['zone'] as String).name : null;
    final got = c['ability'] is String ? abilityDef(c['ability'] as String) : null;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              if (c['type'] is String) ...[TypeIcon(c['type'] as String, size: 28), const SizedBox(width: 8)],
              Expanded(child: Text('${c['name']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
            ]),
            const SizedBox(height: 4),
            Text([if (fam != null) 'Famiglia ${fam.name}', if (zone != null) 'catturato in $zone'].join(' · '),
                style: TextStyle(color: Pal.sub, fontSize: 12)),
            const SizedBox(height: 12),
            Text(got != null ? 'Catturandolo hai ottenuto ${got.name}.' : 'Avevi già tutte le attive della sua famiglia.',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            if (fam != null)
              for (final k in fam.abilities)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Opacity(opacity: k == got?.key ? 1 : 0.55, child: AbilityTile(abilityDef(k)!)),
                ),
          ]),
        ),
      ),
    );
  }
}

class _CatchChip extends StatelessWidget {
  final Map<String, dynamic> c;
  final VoidCallback onTap;
  const _CatchChip({required this.c, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final type = c['type'] is String ? c['type'] as String : null;
    final got = c['ability'] is String ? abilityDef(c['ability'] as String) : null;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
        decoration: BoxDecoration(
          color: Pal.bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Pal.line),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (type != null) TypeIcon(type, size: 22),
          const SizedBox(width: 6),
          Text('${c['name']}${got != null ? ' · ${got.name}' : ''}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}
