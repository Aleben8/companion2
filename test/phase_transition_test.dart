import 'package:companion2/widgets/phase_transition.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final s in const [Size(320, 560), Size(800, 600), Size(1366, 1024)]) {
    for (final from in [4, 5, null]) {
      testWidgets('cerchio delle fasi su ${s.width.round()}×${s.height.round()} da $from: ruota, resta e vola via', (t) async {
        t.view.physicalSize = s;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        var done = false;
        await t.pumpWidget(MaterialApp(home: PhaseTransition(round: 5, fromRound: from, onDone: () => done = true)));
        for (var i = 0; i < 40; i++) {
          await t.pump(const Duration(milliseconds: 100));
          expect(t.takeException(), isNull);
        }
        expect(done, isTrue);
      });
    }
  }

  testWidgets('un tocco lo fa volare subito', (t) async {
    var done = false;
    await t.pumpWidget(MaterialApp(home: PhaseTransition(round: 2, fromRound: 1, onDone: () => done = true)));
    await t.pump(const Duration(milliseconds: 100));
    await t.tapAt(const Offset(400, 300));
    await t.pump(const Duration(milliseconds: 16)); // il volo parte al frame dopo
    await t.pump(kPhaseFly + const Duration(milliseconds: 50));
    expect(done, isTrue);
    await t.pump(const Duration(seconds: 3));
  });
}
