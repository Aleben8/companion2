import 'package:companion2/screens/battle_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final w in [380.0, 300.0, 240.0]) {
    for (final glow in [false, true]) {
      testWidgets('scheda del combattente senza overflow, larghezza $w glow=$glow', (t) async {
        await t.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: w,
                child: CombatantStrip(
                  player: const {'pokemon_name': 'Machamp', 'current_hp': 23, 'max_hp': 26, 'current_energies': 7, 'max_energies': 15},
                  colors: const [Colors.red, Colors.orange],
                  tag: 'Capopalestra',
                  showEnergy: true,
                  glow: glow,
                ),
              ),
            ),
          ),
        ));
        await t.pump();
        expect(t.takeException(), isNull);
      });
    }
  }
}
