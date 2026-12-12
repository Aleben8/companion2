import 'package:cloud_firestore/cloud_firestore.dart';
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

const kCrystalPin = 'assets/images/icons/spilla_cristallo.png';

/// Le catture della partita (solo al tavolo): il compagno per primo, segnato dal cristallo.
/// Toccandone una si apre la scheda con la famiglia e "Stringi un legame" / "Sciogli il legame".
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
          final bonded = '${pk['companionCatchId'] ?? ''}';
          final list = [...cSnap.data ?? const <Map<String, dynamic>>[]]
            ..sort((a, b) => (a['id'] == bonded ? 0 : 1).compareTo(b['id'] == bonded ? 0 : 1));
          return DropCard(
            colors: const [Color(0xFF8FD3F4), Color(0xFF84A9F5)],
            label: 'Catture',
            labelOnTop: true,
            child: list.isEmpty
                ? Text('Nessuna cattura in questa partita. Cattura un selvatico di un’altra famiglia per stringere un legame: '
                    'ti darà una terza carta tra le nuove abilità.',
                    style: TextStyle(color: Pal.sub, fontSize: 12))
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final c in list) _CatchChip(c: c, companion: c['id'] == bonded, onTap: () => _sheet(context, ref, pk, c)),
                    ]),
                    if (bonded.isEmpty) ...[
                      const SizedBox(height: 8),
                      Text('Tocca una cattura per vedere le sue abilità e stringere un legame: potrai sbloccarne una.',
                          style: TextStyle(color: Pal.sub, fontSize: 12)),
                    ],
                  ]),
          );
        },
      ),
    );
  }

  static void _sheet(BuildContext context, DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> pk, Map<String, dynamic> c) {
    final fam = familyDef('${c['family'] ?? ''}') ?? familyOfType('${c['type'] ?? ''}');
    final mine = familyOfPokemon(pk);
    final isComp = pk['companionCatchId'] == c['id'];
    final locked = CompanionService.locked(pk);
    final same = fam != null && fam.key == mine?.key;
    final zone = c['zone'] is String ? zoneSpec(c['zone'] as String).name : null;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              if (isComp) ...[Image.asset(kCrystalPin, width: 28, height: 28), const SizedBox(width: 8)],
              if (c['type'] is String) ...[TypeIcon(c['type'] as String, size: 28), const SizedBox(width: 8)],
              Expanded(child: Text('${c['name']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
            ]),
            const SizedBox(height: 4),
            Text([if (fam != null) 'Famiglia ${fam.name}', if (zone != null) 'catturato in $zone'].join(' · '),
                style: TextStyle(color: Pal.sub, fontSize: 12)),
            const SizedBox(height: 12),
            if (!isComp && !same && !locked) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFF8FD3F4).withOpacity(0.18), borderRadius: BorderRadius.circular(12)),
                child: Text('🔗 Stringi un legame con ${c['name']} per sbloccare una di queste abilità: '
                    'alla prossima nuova abilità avrai una carta in più della sua famiglia.',
                    style: const TextStyle(fontSize: 12, height: 1.3, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 12),
            ],
            if (fam != null)
              for (final k in fam.abilities)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Opacity(
                    opacity: locked && pk['companionAbility'] != k && isComp ? 0.5 : 1,
                    child: AbilityTile(abilityDef(k)!),
                  ),
                ),
            const SizedBox(height: 4),
            if (isComp && locked)
              Text('Il legame è definitivo: hai preso ${abilityDef('${pk['companionAbility']}')?.name ?? 'un’abilità'} dal compagno.',
                  style: TextStyle(color: Pal.sub, fontSize: 12))
            else if (isComp)
              DropButton(
                label: 'Sciogli il legame',
                colors: [Pal.sub, Pal.sub],
                height: 44,
                onTap: () => _run(ctx, () => CompanionService.unbond(ref), 'Legame sciolto'),
              )
            else if (same)
              Text('È della tua stessa famiglia: non ti darebbe abilità nuove.', style: TextStyle(color: Pal.sub, fontSize: 12))
            else if (locked)
              Text('Hai già un legame definitivo con un altro compagno.', style: TextStyle(color: Pal.sub, fontSize: 12))
            else ...[
              Text(
                  pk['companionCatchId'] != null
                      ? 'Prende il posto del compagno attuale. Alla prossima nuova abilità avrai una terza carta della famiglia ${fam?.name ?? ''}.'
                      : 'Alla prossima nuova abilità avrai una terza carta della famiglia ${fam?.name ?? ''}. Non costa azioni.',
                  style: TextStyle(color: Pal.sub, fontSize: 12)),
              const SizedBox(height: 8),
              DropButton(
                label: 'Stringi un legame',
                colors: const [Color(0xFF8FD3F4), Color(0xFF84A9F5)],
                height: 44,
                onTap: () => _run(ctx, () => CompanionService.bond(ref, '${c['id']}'), 'Legame stretto con ${c['name']}'),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  static Future<void> _run(BuildContext ctx, Future<void> Function() f, String ok) async {
    final nav = Navigator.of(ctx);
    try {
      await f();
      nav.pop();
      if (ctx.mounted) snack(ctx, ok);
    } catch (e) {
      if (ctx.mounted) snack(ctx, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
  }
}

class _CatchChip extends StatelessWidget {
  final Map<String, dynamic> c;
  final bool companion;
  final VoidCallback onTap;
  const _CatchChip({required this.c, required this.companion, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final type = c['type'] is String ? c['type'] as String : null;
    final col = typeColors(type).first;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
        decoration: BoxDecoration(
          color: companion ? Pal.tint(lighten(col, 0.85)) : Pal.bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: companion ? col : Pal.line, width: companion ? 2 : 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (companion) ...[Image.asset(kCrystalPin, width: 22, height: 22), const SizedBox(width: 4)],
          if (type != null) TypeIcon(type, size: 22),
          const SizedBox(width: 6),
          Text('${c['name']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}
