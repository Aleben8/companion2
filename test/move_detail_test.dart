import 'dart:math';

import 'package:companion2/constants.dart';
import 'package:companion2/screens/battle_tab.dart';
import 'package:companion2/services/battle_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Il dettaglio della mossa dice quante energie servono e quanto danno fa.
void main() {
  test('energie e danno in parole', () {
    expect(moveEnergyLine(1), 'Energie: ne serve 1');
    expect(moveEnergyLine(3, have: 9), 'Energie: ne servono 4 (ne hai 9)');
    expect(moveDamageLine(3), 'Danno: 3 con un colpo debole, 5 medio, 6 forte');
    expect(moveDamageRange(3, typeMod: 1), '4–7');
    expect(moveDamage(1, typeMod: -2), (weak: 1, medium: 1, strong: 2)); // un colpo a segno fa almeno 1
  });

  test('il danno detto è quello dei tiri della lotta', () {
    final seen = <String, Set<int>>{};
    for (var i = 0; i < 500; i++) {
      final a = BattleService.rollAttack(
          altEffect: null, altPerc: 0, targetStat: null, atk: 6, atkSpec: 6, dmg: 4, targetWeak: const [],
          moveType: 'Fuoco', action: 'attack', targetRes: const [], rnd: Random(i));
      (seen[a.category] ??= {}).add(4 + a.bonus);
    }
    final d = moveDamage(4);
    expect(seen['Debole'], {d.weak});
    expect(seen['Medio'], {d.medium});
    expect(seen['Forte'], {d.strong});
    expect(seen['Forte e Imbloccabile'], {d.strong});
  });

  test('tipo della mossa: +1 del tuo tipo, −1 di un altro, −2 se sei debole, niente per i selvatici', () {
    final me = {'uid': 'ale', 'type': 'Fuoco', 'type2': '', 'debolezze': ['Acqua']};
    expect(BattleService.ownTypeModifier(me, 'Fuoco'), 1);
    expect(BattleService.ownTypeModifier(me, 'Erba'), -1);
    expect(BattleService.ownTypeModifier(me, 'Acqua'), -2);
    expect(BattleService.ownTypeModifier({...me, 'uid': 'gym:x'}, 'Fuoco'), 0);
  });

  test('effetto in parole, con i nomi nuovi delle statistiche', () {
    expect(BattleService.effectText(null, dmg: 2), isNull);
    expect(BattleService.effectText('Rallentamento', dmg: 2, stat: 'Vel'), contains('non può usare Schiva, per 3 turni'));
    expect(BattleService.effectText('Danno', dmg: 2, stat: 'PkmLife'), contains('perde 1 PS a fine turno'));
    final names = {'Atk': 'Forza', 'AtkSpec': 'Magia', 'Def': 'Costituzione', 'DefSpec': 'Scudo magico'};
    for (final e in names.entries) {
      final s = BattleService.effectText('Debuff', dmg: 2, stat: e.key)!;
      expect(s, contains('−3 ${e.value} per 3 turni ('));
      expect(s, isNot(contains(e.key)));
    }
  });

  test('ogni quanto scatta, senza percentuali', () {
    String odds(int dmg) => BattleService.effectOdds(altStatusChanceForDmg(dmg));
    expect(odds(1), startsWith('Scatta 4 volte su 5 '));
    expect(odds(2), startsWith('Scatta 1 volta su 2 '));
    expect(odds(3), startsWith('Scatta circa 1 volta su 3 '));
    expect(odds(4), startsWith('Scatta 1 volta su 5 '));
    expect(odds(5), startsWith('Non scatta mai'));
  });

  test('debolezze contro l’avversario: conta anche il secondo tipo, non se sei anche resistente', () {
    final me = {'debolezze': ['Acqua', 'Terra'], 'resistenze': ['Terra']};
    expect(BattleService.weakAgainst(me, {'type': 'Erba', 'type2': 'Acqua'}), ['Acqua']);
    expect(BattleService.weakAgainst(me, {'type': 'Terra', 'type2': ''}), isEmpty);
    expect(BattleService.weakAgainst({'debolezze': ['N/A']}, {'type': 'Acqua'}), isEmpty);
  });

  testWidgets('messaggio a inizio lotta: strumento, abilità o solo avviso (anche in orizzontale)', (t) async {
    t.view.physicalSize = const Size(640, 320);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => (ctx = c, const Scaffold()).$2)));
    var got = showWeaknessPopup(ctx, ['Acqua'], items: true, abilities: true);
    await t.pumpAndSettle();
    expect(find.textContaining('vuoi usare uno strumento o un’abilità?'), findsOneWidget);
    await t.tap(find.text('Strumenti'));
    await t.pumpAndSettle();
    expect(await got, 'items');
    got = showWeaknessPopup(ctx, ['Acqua'], items: false, abilities: false);
    await t.pumpAndSettle();
    expect(find.text('Strumenti'), findsNothing);
    await t.tap(find.text('Ho capito'));
    await t.pumpAndSettle();
    expect(await got, isNull);
    expect(t.takeException(), isNull);
  });

  testWidgets('la scheda della mossa mostra energie e danno, anche su un telefono stretto', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: MoveCard(
            move: {'MoveName': 'Braciere', 'MoveType': 'Fuoco', 'MoveTypo': 'Speciale', 'Dmg': 3, 'AltEffect': 'Debuff', 'targetStat': 'DefSpec', 'AltStatusPerc': 0.35},
            typeMod: 1,
            selected: true,
          ),
        ),
      ),
    ));
    expect(find.text('Energie: ne servono 4'), findsOneWidget);
    expect(find.text('Danno: 4 con un colpo debole, 6 medio, 7 forte'), findsOneWidget);
    expect(find.textContaining('−3 Scudo magico'), findsOneWidget);
    expect(find.textContaining('circa 1 volta su 3'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
