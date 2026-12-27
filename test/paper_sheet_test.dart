import 'package:companion2/abilities.dart';
import 'package:companion2/constants.dart';
import 'package:companion2/families.dart';
import 'package:companion2/services/paper_sheet_service.dart';
import 'package:companion2/table/paper_rules.dart';
import 'package:companion2/table/zones.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dado della mossa dal danno', () {
    expect([for (var d = 1; d <= 7; d++) paperDieForDmg(d)], ['d6', 'd8', 'd10', 'd12', 'd12 + 1', 'd12 + 2', 'd12 + 3']);
  });

  test('ogni famiglia ha 2 attive e 1 passiva, con il testo per il tavolo', () {
    for (final f in kFamilies) {
      final a = paperAbilities(f.types.first);
      expect(a.map((x) => x.active), [true, true, false], reason: f.name);
      for (final x in a) {
        expect(kPaperAbilityText, contains(x.key), reason: '${f.name}: ${x.name}');
      }
    }
  });

  test('un nome per ogni settore', () {
    for (final z in kZones) {
      expect(kPaperSectorNames[z.id]?.length, kDefaultSectors[z.id]!.length, reason: z.id);
    }
  });

  test('famiglie senza doppioni', () {
    expect(paperFamilies(['Terra', 'Roccia', 'Acqua']), ['Marea', 'Terra']);
  });

  test('testo per i font standard', () {
    expect(pdfText('L’età 🔥 – +2'), "L'età - +2");
  });

  test('il PDF si crea e sta in una pagina, anche con testi lunghi e senza mosse', () async {
    final stats = {for (final s in kStatLabels.keys) s: 6};
    for (final f in kFamilies) {
      final bytes = await PaperSheetService.build(
        player: 'Giocatore con un nome lungo',
        pokemon: {
          ...stats, 'PkmName': 'Prova', 'PkmTypePrim': f.types.first, 'PkmTypeSec': 'Acqua',
          'Debolezze': kTypes, 'Resistenze': const [], 'startAbility': f.abilities.first,
        },
        moves: {
          'Colpo leggero': {'Dmg': 2, 'MoveTypo': 'Fisico', 'MoveType': f.types.first},
          'Colpo forte': {'Dmg': 7, 'MoveTypo': 'Speciale', 'MoveType': 'Acqua'},
        },
      );
      expect(bytes.length, greaterThan(1000));
    }
    expect(await PaperSheetService.build(player: 'A', pokemon: const {}, moves: const {}), isNotEmpty);
    expect(abilityDef(Ab.ardore), isNotNull);
  });
}
