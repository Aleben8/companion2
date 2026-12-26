import 'package:companion2/services/battle_service.dart';
import 'package:companion2/widgets/wild_popup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('il selvatico che attacca per primo', () {
    test('sceglie la mossa più forte che può pagare', () {
      final m = BattleService.ambushMove({
        'current_energies': 10, // Dmg 5 costa 9
        'moveset_data': {
          'Graffio': {'Dmg': 2, 'MoveTypo': 'Fisico'},
          'Lanciafiamme': {'Dmg': 5, 'MoveTypo': 'Speciale'},
          'Esplosione': {'Dmg': 12, 'MoveTypo': 'Fisico'}, // troppo cara
        },
      });
      expect(m?.name, 'Lanciafiamme');
      expect(m?.action, 'attackSpec');
    });
    test('senza energie per nessuna mossa non attacca', () {
      expect(BattleService.ambushMove({'current_energies': 0, 'moveset_data': {'Esplosione': {'Dmg': 12}}}), isNull);
    });
  });

  for (final w in [320.0, 400.0, 800.0]) {
    testWidgets('la scheda del selvatico sta in uno schermo largo $w', (t) async {
      t.view.physicalSize = Size(w, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var fought = false;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: WildPopupCard(
              name: 'Corviknight dal nome lungo',
              deadline: DateTime.now().add(const Duration(seconds: 30)),
              onFight: () => fought = true,
              onLater: () {},
              onFlee: () {},
            ),
          ),
        ),
      ));
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
      expect(find.textContaining('ti attacca tra'), findsOneWidget);
      await t.tap(find.text('Affronta'));
      expect(fought, isTrue);
      expect(find.text('Ci penso'), findsOneWidget);
    });
  }

  testWidgets('la scadenza condivisa: il conto alla rovescia compare appena arriva', (t) async {
    kWildDeadline.value = null;
    addTearDown(() => kWildDeadline.value = null);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: WildPopupCard(name: 'Eevee', width: 400, onFight: () {}, onFlee: () {})))));
    expect(find.textContaining('ti attacca tra'), findsNothing);
    expect(find.text('Ci penso'), findsNothing); // nella scheda del Tavolo
    kWildDeadline.value = DateTime.now().add(const Duration(seconds: 20));
    await t.pump();
    expect(find.textContaining('ti attacca tra'), findsOneWidget);
    kWildDeadline.value = null;
    await t.pump();
  });

  testWidgets('i secondi scendono da soli', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: WildCountdown(deadline: DateTime.now().add(const Duration(seconds: 20))))));
    final before = (t.widget(find.textContaining('ti attacca tra')) as Text).data;
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1300)));
    await t.pump(const Duration(milliseconds: 300));
    final after = (t.widget(find.textContaining('ti attacca tra')) as Text).data;
    expect(after, isNot(before));
  });

  testWidgets('allo scadere: "Ti attacca!"', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: WildCountdown(deadline: DateTime.now().subtract(const Duration(seconds: 1))))));
    expect(find.text('Ti attacca!'), findsOneWidget);
  });
}
