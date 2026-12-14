import 'dart:math';

import 'package:companion2/abilities.dart';
import 'package:companion2/items.dart';
import 'package:companion2/constants.dart';
import 'package:companion2/families.dart';
import 'package:companion2/gyms.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('famiglie: 11, ogni tipo in una sola, ogni abilità in una famiglia', () {
    expect(kFamilies.length, 11);
    for (final t in kTypes) {
      expect(kFamilies.where((f) => f.types.contains(t)).length, 1, reason: t);
    }
    for (final f in kFamilies) {
      final l = abilitiesOfFamily(f.key);
      // le prime 3: attiva, attiva, passiva
      expect(l.take(3).map((a) => a.active), [true, true, false], reason: f.key);
    }
    for (final a in kAbilities) {
      expect(kFamilies.where((f) => f.abilities.contains(a.key)).length, 1, reason: a.key);
    }
    expect(kAbilities.map((a) => a.key).toSet().length, kAbilities.length);
  });

  test('riserva: le abilità delle famiglie di entrambi i tipi', () {
    final both = abilityPool({'PkmTypePrim': 'Fuoco', 'PkmTypeSec': 'Volante'});
    final fire = abilityPool({'PkmTypePrim': 'Fuoco'});
    final fly = abilityPool({'PkmTypePrim': 'Volante'});
    expect(both.map((a) => a.key).toSet(), {...fire.map((a) => a.key), ...fly.map((a) => a.key)});
    expect(abilityPool({'PkmTypePrim': 'Fuoco', 'PkmTypeSec': 'Fuoco'}).length, fire.length);
    expect(abilityPool({'PkmTypePrim': 'Coleottero'}).map((a) => a.key), contains(Ab.nido));
    expect(abilityPool({'PkmTypePrim': 'Coleottero'}).map((a) => a.key), familyDef(Fam.natura)!.abilities);
  });

  test('senza compagno: 2 carte, poi l’ultima sbloccata subito', () {
    final pk = <String, dynamic>{'PkmTypePrim': 'Acqua', 'abilities': <String>[]}; // Marea: 3 abilità
    for (var i = 0; i < 3; i++) {
      final r = badgeReward(pk, rnd: Random(i));
      if (i < 2) expect(r.offer.length, kAbilityChoices);
      final got = r.offer.isNotEmpty ? r.offer.first : r.unlock.first;
      pk['abilities'] = [...pk['abilities'] as List, got];
    }
    expect(kitComplete(pk), isTrue);
    expect(badgeReward(pk).offer, isEmpty);
    expect(badgeReward(pk).unlock, isEmpty);
  });

  test('catture: un\'attiva della famiglia, fuori dal kit, al massimo 2; il vecchio compagno conta come cattura', () {
    final pk = <String, dynamic>{'PkmTypePrim': 'Drago', 'abilities': <String>[]};
    final got = catchAbilityFor(pk, Fam.fiamma, rnd: Random(3))!;
    expect(abilityDef(got)!.active, isTrue);
    expect(familyDef(Fam.fiamma)!.abilities, contains(got));
    pk['catchAbilities'] = [got];
    expect(hasAbility(pk, got), isTrue);
    expect(kitAbilities(pk), isEmpty);
    // le catture non tolgono posto al kit: si completa comunque con 2 attive e 1 passiva delle proprie famiglie
    for (var i = 0; i < 5 && !kitComplete(pk); i++) {
      final r = badgeReward(pk, rnd: Random(i));
      final k = r.offer.isNotEmpty ? r.offer.first : r.unlock.first;
      pk['abilities'] = [...pk['abilities'] as List, k];
    }
    final kit = kitAbilities(pk).map((k) => abilityDef(k)!).toList();
    expect(kit.where((a) => a.active).length, kMaxActives);
    expect(kit.where((a) => !a.active).length, kMaxPassives);
    // tutte le attive della famiglia già prese: nessuna abilità
    final fireActives = [for (final a in abilitiesOfFamily(Fam.fiamma)) if (a.active) a.key];
    expect(catchAbilityFor({'catchAbilities': fireActives}, Fam.fiamma), isNull);
    // vecchio compagno: la sua abilità è una delle catture, non del kit
    final old = {'PkmTypePrim': 'Drago', 'abilities': [Ab.ardore, Ab.benedizione], 'companionAbility': Ab.ardore};
    expect(catchAbilitiesOf(old), [Ab.ardore]);
    expect(kitAbilities(old), [Ab.benedizione]);
    expect(catchAbilitiesOf({'catchAbilities': [Ab.ardore, Ab.fiammata, Ab.pioggia]}).length, kMaxCatchAbilities);
  });

  test('cattura: la CD è uguale ai PS del selvatico', () {
    expect(catchCd({'current_hp': 20}), 20);
    expect(catchCd({'current_hp': 12}), 12);
    expect(catchCd({'current_hp': 3}), 3);
    expect(kWildHp, 20);
  });

  test('selvatici: famiglia dalla tabella della zona, tipo della famiglia', () {
    final r = Random(7);
    for (var i = 0; i < 200; i++) {
      final w = pickWild('neve', rnd: r);
      expect(kWildFamilyOdds['neve']!.keys, contains(w.family));
      expect(familyDef(w.family)!.types, contains(w.type));
    }
    for (final o in kWildFamilyOdds.values) {
      expect(o.values.fold<double>(0, (a, b) => a + b), closeTo(1, 1e-9));
    }
  });

  test('ricarica, una alla volta, una per giro', () {
    final pk = <String, dynamic>{
      'abilities': [Ab.svanire, Ab.spavento],
      'abilityUsedRound': {Ab.svanire: 5},
      'abilityActiveUntil': 6,
      'abilityActiveKey': Ab.svanire,
    };
    expect(abilityBlock(pk, Ab.svanire, 5), isNotNull);
    expect(abilityBlock(pk, Ab.spavento, 6), 'Un’altra abilità è in corso');
    expect(abilityBlock(pk, Ab.spavento, 7), isNull);
    expect(abilityBlock(pk, Ab.svanire, 6), 'Pronta tra 1 giro');
    expect(abilityBlock(pk, Ab.svanire, 7), isNull);
    expect(abilityBlock(pk, Ab.racimolare, 7), 'Si sblocca con il prossimo badge');
    pk['abilityUsedRound'] = {Ab.svanire: 5, Ab.spavento: 7};
    pk['abilityActiveUntil'] = 6;
    expect(abilityBlock(pk, Ab.svanire, 7), 'Hai già usato un’abilità in questo giro');
  });

  test('Mobility: Fiammata, Gelata, Barricata, Sismo, Passo sicuro e immunità', () {
    final fx = [
      {'kind': Ab.fiammata, 'zone': 'vulcano', 'sector': null, 'owner': 'B'},
      {'kind': Ab.gelata, 'zone': 'hub', 'sector': 2, 'owner': 'B'},
      {'kind': Ab.barricata, 'zone': 'hub', 'sector': 3, 'owner': 'B'},
      {'kind': Ab.sismo, 'zone': 'canyon', 'sector': 1, 'owner': 'B'},
    ];
    final a = Mobility(uid: 'A', effects: fx);
    expect(a.abilityExtra('hub', 'vulcano', 1), 1); // entra nella zona rovente
    expect(a.abilityExtra('vulcano', 'vulcano', 2), 0); // già dentro
    expect(Mobility(uid: 'A', itemShield: 'vulcano', effects: fx).abilityExtra('hub', 'vulcano', 1), 0); // Tuta ignifuga
    expect(a.abilityExtra('hub', 'hub', 2), 1); // Gelata
    expect(Mobility(uid: 'B', effects: fx).abilityExtra('hub', 'hub', 2), 0); // il proprietario no
    expect(a.abilityBlocked('hub'), {3});
    expect(a.abilityBlocked('canyon'), {1});
    expect(Mobility(uid: 'A', passives: {Ab.corazza}, effects: fx).abilityBlocked('canyon'), isEmpty);
    expect(Mobility(passives: {Ab.nuotatore}).shielded('isola'), isTrue);
    expect(Mobility(passives: {Ab.passoSicuro}).sureFooted, isTrue);
    expect(bagLimitFor({Ab.lega}, 12), 14);
  });
}
