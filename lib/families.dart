/// Famiglie di elementi (abilita.md, seconda versione del 12 dicembre).
///
/// I 18 tipi restano (aspetto, mosse, debolezze e resistenze in lotta) ma sono raggruppati in 10 famiglie.
/// Le famiglie vengono dai tipi del Pokémon (`PkmTypePrim` e, con il tipo doppio, `PkmTypeSec`). Ogni famiglia ha
/// 2 attive e 1 passiva (più le abilità della prima versione dei suoi tipi). Le catture danno un'attiva della
/// famiglia del catturato (pilot-2.md 2).
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'abilities.dart';

class FamilyDef {
  final String key;
  final String name;
  final List<String> types; // tipi della famiglia (chiavi come in kTypes)
  final String? home; // zona di casa (id di kZones), null per Acciaio, Arcano e Notte
  final List<String> abilities; // attiva A, attiva B, passiva, poi quelle della prima versione del suo tipo
  final IconData icon; // di riserva, se manca l'immagine (vedi FamilyIcon)
  const FamilyDef(this.key, this.name, this.types, this.home, this.abilities, this.icon);
}

class Fam {
  static const fiamma = 'fiamma', marea = 'marea', gelo = 'gelo', natura = 'natura', terra = 'terra';
  static const tempesta = 'tempesta', acciaio = 'acciaio', arcano = 'arcano', notte = 'notte', comune = 'comune';
  static const spirito = 'spirito';
}

const List<FamilyDef> kFamilies = [
  FamilyDef(Fam.fiamma, 'Fiamma', ['Fuoco'], 'vulcano', [Ab.ardore, Ab.fiammata, Ab.sangueCaldo], Icons.local_fire_department),
  FamilyDef(Fam.marea, 'Marea', ['Acqua'], 'isola', [Ab.idratazione, Ab.pioggia, Ab.nuotatore], Icons.water_drop),
  FamilyDef(Fam.gelo, 'Gelo', ['Ghiaccio'], 'neve', [Ab.ibernazione, Ab.gelata, Ab.pelleSpessa], Icons.ac_unit),
  FamilyDef(Fam.natura, 'Natura', ['Erba', 'Coleottero'], 'giungla', [Ab.fiuto, Ab.rovi, Ab.fotosintesi, Ab.sintesi, Ab.sciame, Ab.nido], Icons.eco),
  FamilyDef(Fam.terra, 'Terra', ['Roccia', 'Terra'], 'canyon', [Ab.scavo, Ab.barricata, Ab.corazza, Ab.sismo, Ab.passoSicuro], Icons.landscape),
  FamilyDef(Fam.tempesta, 'Tempesta', ['Volante', 'Elettro'], 'colline', [Ab.ricognizione, Ab.impulso, Ab.correnti, Ab.riflessi, Ab.statico, Ab.vedetta],
      Icons.thunderstorm),
  FamilyDef(Fam.acciaio, 'Acciaio', ['Acciaio'], null, [Ab.sonda, Ab.rinforzo, Ab.lega], Icons.hardware),
  FamilyDef(Fam.arcano, 'Arcano', ['Folletto', 'Drago'], null,
      [Ab.benedizione, Ab.auraDrago, Ab.sangueAntico, Ab.danzaDrago, Ab.incanto, Ab.fortuna], Icons.auto_awesome),
  FamilyDef(Fam.spirito, 'Spirito', ['Psico', 'Spettro'], null,
      [Ab.depistaggio, Ab.spavento, Ab.menteLucida, Ab.preveggenza, Ab.svanire, Ab.attraversamuri], Icons.psychology),
  FamilyDef(Fam.notte, 'Notte', ['Veleno', 'Buio'], null, [Ab.secrezione, Ab.borseggio, Ab.immunita, Ab.escaTossica, Ab.imboscata, Ab.ombra], Icons.dark_mode),
  FamilyDef(Fam.comune, 'Comune', ['Normale', 'Lotta'], 'hub', [Ab.racimolare, Ab.sfida, Ab.clienteAbituale, Ab.distrazione, Ab.pugnoDiFerro, Ab.tenacia], Icons.groups),
];

/// Icona della famiglia (assets/images/icons/famiglie/<key>.png, dicembre 2026); se manca, l'icona di riserva.
class FamilyIcon extends StatelessWidget {
  final FamilyDef family;
  final double size;
  final Color? fallbackColor;
  const FamilyIcon(this.family, {super.key, this.size = 28, this.fallbackColor});

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/images/icons/famiglie/${family.key}.png',
        width: size,
        height: size,
        errorBuilder: (_, __, ___) => Icon(family.icon, size: size, color: fallbackColor),
      );
}

FamilyDef? familyDef(String? key) {
  for (final f in kFamilies) {
    if (f.key == key) return f;
  }
  return null;
}

/// Famiglia di un tipo.
FamilyDef? familyOfType(String? type) {
  final t = (type ?? '').trim().toLowerCase();
  for (final f in kFamilies) {
    if (f.types.any((x) => x.toLowerCase() == t)) return f;
  }
  return null;
}

/// Famiglia del Pokémon (dal tipo, `PkmTypePrim`).
FamilyDef? familyOfPokemon(Map<String, dynamic>? pokemon) => familyOfType('${pokemon?['PkmTypePrim'] ?? ''}');

/// Le famiglie del Pokémon: quella del tipo principale e, con il tipo doppio, quella del secondo (una sola se coincidono).
List<FamilyDef> familiesOfPokemon(Map<String, dynamic>? pokemon) {
  final out = <FamilyDef>[];
  for (final t in [pokemon?['PkmTypePrim'], pokemon?['PkmTypeSec']]) {
    final f = familyOfType('${t ?? ''}');
    if (f != null && !out.any((o) => o.key == f.key)) out.add(f);
  }
  return out;
}

/// Famiglia di un'abilità (null per quelle della prima versione che non stanno in nessuna famiglia).
FamilyDef? familyOfAbility(String key) {
  for (final f in kFamilies) {
    if (f.abilities.contains(key)) return f;
  }
  return null;
}

// ---- Selvatici ------------------------------------------------------------------

/// A ogni incontro si estrae la famiglia del selvatico con queste probabilità (per zona), poi un tipo a caso
/// della famiglia. Le zone senza voce usano quella del loro tipo di casa.
const Map<String, Map<String, double>> kWildFamilyOdds = {
  'neve': {Fam.gelo: 0.60, Fam.comune: 0.15, Fam.notte: 0.15, Fam.arcano: 0.05, Fam.spirito: 0.05},
  'giungla': {Fam.natura: 0.60, Fam.comune: 0.15, Fam.notte: 0.15, Fam.arcano: 0.05, Fam.spirito: 0.05},
  'isola': {Fam.marea: 0.60, Fam.comune: 0.15, Fam.notte: 0.15, Fam.arcano: 0.05, Fam.spirito: 0.05},
  'colline': {Fam.tempesta: 0.60, Fam.comune: 0.15, Fam.notte: 0.15, Fam.arcano: 0.05, Fam.spirito: 0.05},
  'canyon': {Fam.terra: 0.50, Fam.acciaio: 0.15, Fam.comune: 0.15, Fam.notte: 0.10, Fam.arcano: 0.05, Fam.spirito: 0.05},
  'vulcano': {Fam.fiamma: 0.50, Fam.acciaio: 0.15, Fam.comune: 0.15, Fam.notte: 0.10, Fam.arcano: 0.05, Fam.spirito: 0.05},
  'hub': {Fam.acciaio: 0.15, Fam.comune: 0.55, Fam.notte: 0.15, Fam.arcano: 0.075, Fam.spirito: 0.075},
  'campi': {Fam.comune: 0.70, Fam.notte: 0.15, Fam.arcano: 0.075, Fam.spirito: 0.075},
};

/// Famiglia e tipo di un selvatico incontrato in [zone].
({String family, String type}) pickWild(String zone, {Random? rnd}) {
  final r = rnd ?? Random();
  final odds = kWildFamilyOdds[zone] ?? const {Fam.comune: 1.0};
  var x = r.nextDouble() * odds.values.fold<double>(0, (a, b) => a + b);
  var fam = odds.keys.first;
  for (final e in odds.entries) {
    if (x < e.value) {
      fam = e.key;
      break;
    }
    x -= e.value;
  }
  final types = familyDef(fam)!.types;
  return (family: fam, type: types[r.nextInt(types.length)]);
}
