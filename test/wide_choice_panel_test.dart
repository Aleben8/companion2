import 'package:companion2/screens/battle_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Il pannello delle scelte della lotta in orizzontale, alle misure che ha davvero (schermo meno la colonna di
/// sinistra, i margini e la zona sicura): niente overflow, nulla fuori dal pannello, rombi che non si sovrappongono,
/// anche a metà delle animazioni.
void main() {
  // larghezza × altezza dello schermo in orizzontale
  const screens = {
    'telefono piccolo': Size(600, 320),
    'telefono': Size(740, 360),
    'telefono grande': Size(932, 430),
    'tablet': Size(1024, 768),
    'tablet grande': Size(1366, 1024),
  };

  Size panelFor(Size s) {
    final left = (s.width * 0.4).clamp(0.0, 380.0);
    return Size(s.width - 28 - left - 14, s.height - 14);
  }

  for (final e in screens.entries) {
    final panel = panelFor(e.value);
    for (final prisma in [true, false]) {
      final n = 4 + 5 + (prisma ? 1 : 0); // mosse, Difesa, Schiva, Oggetti, Abilità, racconto (e il Prisma)
      for (final selected in <int?>[null, 0, 3, 5, n - 1]) {
        for (final locked in [false, true]) {
          testWidgets('${e.key}: prisma=$prisma scelta=$selected bloccata=$locked', (t) async {
            t.view.physicalSize = e.value;
            t.view.devicePixelRatio = 1;
            addTearDown(t.view.reset);
            final key = GlobalKey();
            await t.pumpWidget(MaterialApp(
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    key: key,
                    width: panel.width,
                    height: panel.height,
                    child: debugWideChoicePanel(selected: selected, locked: locked, prisma: prisma),
                  ),
                ),
              ),
            ));
            // a metà delle animazioni e alla fine (la luce gialla pulsa sempre: niente pumpAndSettle)
            for (var i = 0; i < 12; i++) {
              await t.pump(const Duration(milliseconds: 40));
              expect(t.takeException(), isNull);
            }
            await t.pump(const Duration(seconds: 1));
            expect(t.takeException(), isNull);

            final box = t.getRect(find.byKey(key));
            if (selected == null) {
              // griglia: tutte le schede dentro il pannello
              for (final txt in find.textContaining('Mossa dal nome').evaluate()) {
                final r = t.getRect(find.byWidget(txt.widget));
                expect(r.bottom <= box.bottom + 0.5 && r.right <= box.right + 0.5, isTrue, reason: '$r fuori da $box');
              }
            } else {
              // rombi: quadrati (non schiacciati), dentro il pannello, uno sotto l'altro senza toccarsi
              final rects = [for (final el in find.byWidgetPredicate((w) => w is Tooltip && w.message != 'Torna alle scelte').evaluate()) t.getRect(find.byWidget(el.widget))]
                ..sort((a, b) => a.top.compareTo(b.top));
              expect(rects.length, n);
              for (final r in rects) {
                expect((r.width - r.height).abs() < 0.5, isTrue, reason: 'rombo schiacciato $r');
                expect(r.top >= box.top - 0.5 && r.bottom <= box.bottom + 0.5, isTrue, reason: '$r fuori da $box');
              }
              for (var i = 1; i < rects.length; i++) {
                // il rombo ruotato occupa il quadrato intero solo sulle diagonali: basta che i quadrati non si sovrappongano
                expect(rects[i].top >= rects[i - 1].bottom - 0.5, isTrue, reason: '${rects[i - 1]} e ${rects[i]} si sovrappongono');
              }
              // la scheda aperta non finisce sotto i rombi
              final card = t.getRect(find.text('Conferma').evaluate().isEmpty
                  ? find.textContaining('Scelta inviata')
                  : find.text('Conferma'));
              expect(card.width > 20, isTrue, reason: 'Conferma schiacciato: $card');
              expect(card.right <= rects.map((r) => r.left).reduce((a, b) => a < b ? a : b), isTrue, reason: 'scheda $card, rombi $rects');
            }
          });
        }
      }
    }
  }
}
