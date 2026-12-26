import 'package:companion2/constants.dart';
import 'package:companion2/progress.dart';
import 'package:companion2/widgets/stat_popup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Pokémon con Costituzione 10: 30 PS massimi
  Map<String, dynamic> pk({int? hp, int? en, int xpQ = 0}) =>
      {'Def': 10, if (hp != null) 'currentHp': hp, if (en != null) 'currentEnergy': en, 'gameXpQ': xpQ};

  group('recoveryPhase', () {
    test('riposo: PS ed energie nella stessa fase', () {
      final r = recoveryPhase(pk(hp: 12, en: 5), pk(hp: 15, en: 7))!;
      expect(r.map((b) => b.title), ['Punti Salute', 'Energie']);
      expect(r[0].label(15), '15 / 30');
      expect(r[1].label(7), '7 / $kBaseEnergy');
    });
    test('solo energie', () {
      expect(recoveryPhase(pk(hp: 12, en: 5), pk(hp: 12, en: 8))!.single.title, 'Energie');
    });
    test('una sconfitta (PS a 0) non è una cura', () {
      expect(recoveryPhase(pk(hp: 12, en: 5), pk(hp: 0, en: 0)), isNull);
    });
    test('il Fiore della rinascita dopo la sconfitta sì: da 0 al massimo', () {
      final r = recoveryPhase(pk(hp: 0, en: 0), pk(hp: 30, en: 0))!.single;
      expect([r.from, r.to, r.max], [0, 30, 30]);
    });
    test('niente che sale: nessuna fase', () {
      expect(recoveryPhase(pk(hp: 20, en: 9), pk(hp: 18, en: 9)), isNull);
    });
  });

  group('xpPhases', () {
    test('PE senza cambiare livello: una barra verso il livello dopo', () {
      final p = xpPhases(4 * 6, 4 * 8); // livello 2 (5..12)
      expect(p.length, 1);
      final b = p.single.single;
      expect(b.title, 'Esperienza');
      expect([b.min, b.from, b.to, b.max], [20, 24, 32, 48]);
      expect(b.label(32), '8 / 12 PE');
      expect(b.label(33), '8,25 / 12 PE');
    });
    test('salendo di livello: fino in fondo, poi "Livello N!" con il resto', () {
      final p = xpPhases(4 * 10, 4 * 14); // da livello 2 a 3
      expect(p.map((f) => f.single.title), ['Esperienza', 'Livello 3!']);
      expect(p[0].single.to, 48);
      expect([p[1].single.from, p[1].single.to, p[1].single.max], [48, 56, 84]);
    });
    test('due livelli in un colpo', () {
      final p = xpPhases(0, 4 * 13);
      expect(p.map((f) => f.single.title), ['Esperienza', 'Livello 2!', 'Livello 3!']);
    });
    test('giusto al passaggio: la barra nuova resta vuota', () {
      final p = xpPhases(4 * 4, 4 * 5);
      expect(p.map((f) => f.single.title), ['Esperienza', 'Livello 2!']);
      expect(p[1].single.from, p[1].single.to);
    });
    test('al livello massimo la barra è piena', () {
      final top = kLevelXp.last * 4;
      final p = xpPhases(top - 4, top + 4);
      expect(p.last.single.title, 'Livello $kMaxLevel!');
      expect(p.last.single.fraction(p.last.single.to), 1);
      expect(p.last.single.label(0), contains('livello massimo'));
    });
    test('nessun PE in più: nessuna fase', () => expect(xpPhases(8, 8), isEmpty));
  });

  group('titlePhases', () {
    test('un obiettivo che avanza: una barra, il valore nuovo a barra piena', () {
      final p = titlePhases(name: 'Campione', from: 0.25, to: 0.5, oldLabel: '1/4 medaglie', newLabel: '2/4 medaglie', completed: false);
      final b = p.single.single;
      expect(b.title, 'Campione');
      expect(b.label(0.3), '1/4 medaglie');
      expect(b.label(0.5), '2/4 medaglie');
    });
    test('completato: barra fino in fondo, poi "Titolo completato!"', () {
      final p = titlePhases(name: 'Campione', from: 0.75, to: 1, oldLabel: '3/4', newLabel: '4/4', completed: true);
      expect(p.map((f) => f.single.title), ['Campione', 'Titolo completato!']);
      expect(p.last.single.label(1), 'Campione');
    });
    test('la missione: "Missione completata!"', () {
      final p = titlePhases(name: 'Trova e sconfiggi', from: 0.5, to: 1, oldLabel: '1/2', newLabel: '2/2', completed: true, mission: true);
      expect(p.last.single.title, 'Missione completata!');
    });
  });

  for (final w in [320.0, 400.0, 800.0]) {
    testWidgets('il popup sta nello schermo largo $w (due barre, poi si chiude da solo)', (t) async {
      t.view.physicalSize = Size(w, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var done = false;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatPopupCard(
              phases: [
                ...titlePhases(
                    name: 'Cacciatore di leggende', from: 0, to: 1, oldLabel: '0/1', newLabel: '1/1', completed: true),
                ...xpPhases(4 * 10, 4 * 14),
                recoveryPhase(pk(hp: 3, en: 1), pk(hp: 30, en: 15))!,
              ],
              onDone: () => done = true,
            ),
          ),
        ),
      ));
      for (var i = 0; i < 70; i++) {
        await t.pump(const Duration(milliseconds: 100));
        expect(t.takeException(), isNull);
      }
      expect(done, isTrue);
    });
  }
}
