/// Estrazioni per giocare senza rete (pill "Estrazione" del Tavolo): cosa trova chi cerca, quale selvatico compare,
/// quali carte abilità si pescano. Tutto qui è puro: niente Firestore, funziona anche offline.
///
/// Decisioni di Ale (27 dicembre 2026): Cerca con la Percezione (d20 come sulla scheda da stampare), del selvatico solo
/// il Pokémon, la nuova abilità dalla famiglia scelta (un telefono per tutto il tavolo).
library;

import 'dart:math';

import '../abilities.dart';
import '../families.dart';
import '../gyms.dart';
import '../items.dart';
import 'paper_rules.dart';

/// Cerca sul tavolo: trovi qualcosa con il d20 fino a 3 + metà Percezione (6 + metà Percezione nei settori impervi).
int paperSearchTarget(int perception, {required bool impervious}) => (impervious ? 6 : 3) + perception ~/ 2;

/// Strumenti che si possono trovare cercando nel gioco di carta (quelli della scheda, senza Prisma, Quadrifoglio e
/// Anima Zenit, che si ottengono in altri modi). Si estraggono con i pesi di rarità della app.
const List<ItemId> kPaperFindable = [
  ItemId.repellente, // Cristallo di fumo
  ItemId.caramella, // Cristallo del potere
  ItemId.guanto, // Cristallo del vigore
  ItemId.elisir, // Cristallo dell'energia
  ItemId.pozione,
  ItemId.superPozione,
  ItemId.revitalizzante, // Fiore della rinascita
  ItemId.trappola,
  ItemId.lente,
  ItemId.sensore, // Cristallo cercatore
  ItemId.passoFelpato, // Piuma del silenzio
  ItemId.radar, // Cristallo risonatore
  ItemId.clessidra, // Cristallo del tempo
  ItemId.biglietto,
  ItemId.mt, // Pergamena
];

/// Uno strumento a caso tra [kPaperFindable], con i pesi di rarità (3 comune, 2 non comune, 1 raro).
ItemId drawPaperItem(Random r) {
  final total = kPaperFindable.fold<int>(0, (a, id) => a + itemDef(id).rarity);
  var pick = r.nextInt(total);
  for (final id in kPaperFindable) {
    pick -= itemDef(id).rarity;
    if (pick < 0) return id;
  }
  return kPaperFindable.first;
}

class SearchDraw {
  final int roll, target;
  final ItemId? item;
  const SearchDraw(this.roll, this.target, this.item);
  bool get found => item != null;
}

/// Il tiro di Cerca: d20, e se riesce lo strumento trovato.
SearchDraw drawSearch({required int perception, required bool impervious, Random? rnd}) {
  final r = rnd ?? Random();
  final roll = 1 + r.nextInt(20);
  final target = paperSearchTarget(perception, impervious: impervious);
  return SearchDraw(roll, target, roll <= target ? drawPaperItem(r) : null);
}

/// Il selvatico incontrato in [zone]: famiglia e tipo con le probabilità della regione ([pickWild]), poi un Pokémon
/// di quel tipo.
({String family, String type, String pokemon}) drawWild(String zone, {Random? rnd}) {
  final r = rnd ?? Random();
  final w = pickWild(zone, rnd: r);
  final list = (kTypeProfiles[w.type] ?? kTypeProfiles['Normale']!).pokemon;
  return (family: w.family, type: w.type, pokemon: list[r.nextInt(list.length)]);
}

/// Le carte abilità delle famiglie [families] che esistono nel gioco di carta, senza quelle che il giocatore ha già.
List<AbilityDef> paperAbilityPool(Iterable<String> families, {Set<String> owned = const {}}) => [
      for (final f in families)
        for (final a in abilitiesOfFamily(f))
          if (kPaperAbilityText.containsKey(a.key) && !owned.contains(a.key)) a,
    ];

/// "Nuova abilità": [kAbilityChoices] carte a caso dal mazzo (tutte, se sono di meno).
List<AbilityDef> drawAbilities(List<AbilityDef> pool, {Random? rnd}) =>
    ([...pool]..shuffle(rnd ?? Random())).take(kAbilityChoices).toList();
