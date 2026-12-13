import 'package:flutter/material.dart';

import '../abilities.dart';
import '../families.dart';
import '../theme.dart';
import 'abilities_card.dart';
import 'drop.dart';

/// L'abilità iniziale (pilot-2.md 2): alla creazione si sceglie una delle 2 attive della famiglia del tipo principale.
/// Si salva in `startAbility` sul Pokémon e si riceve a ogni nuova partita.
class StartAbilityPicker extends StatelessWidget {
  final String? family;
  final String? value;
  final ValueChanged<String> onChanged;
  const StartAbilityPicker({super.key, required this.family, required this.value, required this.onChanged});

  /// Le 2 attive tra cui scegliere (le prime due della famiglia).
  static List<AbilityDef> options(String? family) =>
      [for (final k in familyDef(family)?.abilities ?? const <String>[]) if (abilityDef(k)?.active == true) abilityDef(k)!]
          .take(2)
          .toList();

  @override
  Widget build(BuildContext context) {
    final opts = options(family);
    if (opts.isEmpty) {
      return Text('Scegli prima la famiglia', style: TextStyle(color: Pal.sub, fontSize: 12));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final d in opts)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onChanged(d.key),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: value == d.key ? Pal.tint(lighten(typeColors(d.type).first, 0.85)) : Pal.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: value == d.key ? typeColors(d.type).first : Pal.line, width: value == d.key ? 2.5 : 1),
              ),
              child: Row(children: [
                Expanded(child: AbilityTile(d)),
                Icon(value == d.key ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: value == d.key ? typeColors(d.type).first : Pal.sub),
              ]),
            ),
          ),
        ),
      Text('L’altra attiva e le altre abilità arrivano salendo di livello.', style: TextStyle(color: Pal.sub, fontSize: 11)),
    ]);
  }
}
