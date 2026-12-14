/// Palestre, profili dei capipalestra e regole di generazione.
///
/// I capipalestra NON sono personaggi fissi: quando il gioco viene avviato,
/// per ogni palestra viene pescato a caso un Pokémon, un allenatore, 2 mosse e
/// una distribuzione di statistiche, sempre coerenti con il tipo della palestra
/// (vedi [kTypeProfiles]).
library;

import 'table/type_chart.dart';

/// Raggio entro cui si può sfidare una palestra.
const double kGymRadiusMeters = 50;

/// Modalità prova: permette di sfidare le palestre da qualsiasi posizione.
/// Lasciala a `false` per il gioco reale.
const bool kGymTestMode = false;

/// Punti statistica dei capipalestra (i giocatori ne hanno 30).
const int kGymStatPoints = 30;
const int kChampionStatPoints = 36; // il Campione alla Gilda (via delle Palestre)
const String kChampionTrainer = 'Rosso'; // nome del Campione (si può cambiare qui)
const int kWildStatPoints = 20; // selvatici più deboli (vie della vittoria 2): 20 punti statistica...
const int kWildHp = 20; // ...e 20 PS (pilot-2.md 3.3: la CD della cattura è uguale ai PS)
const int kGymEventDice = 2; // durante un evento nella sua zona il capopalestra è nel suo elemento: +2 al dado

class GymSpec {
  final String id;
  final String name;
  final String type;
  final String address; // aiuta il Master a trovare il punto per calibrare
  final double lat;
  final double lng;
  const GymSpec(this.id, this.name, this.type, this.address, this.lat, this.lng);
}

/// ATTENZIONE: coordinate PROVVISORIE (stimate dal centro di Varese).
/// Il Master le calibra sul posto dalla schermata Palestre ("Imposta qui"),
/// oppure si sostituiscono qui con quelle prese da Google Maps (tasto destro > coordinate).
const List<GymSpec> kGyms = [
  GymSpec('biblioteca', 'Palestra della Biblioteca', 'Normale',
      'Biblioteca civica, Via Sacco 9 (Palazzo Estense)', 45.8172, 8.8250),
  GymSpec('giardini', 'Palestra dei Giardini Estensi', 'Erba',
      'Giardini Estensi (lato giardino)', 45.8165, 8.8240),
  GymSpec('montegrappa', 'Palestra di Piazza Montegrappa', 'Acqua',
      'Piazza Montegrappa', 45.8197, 8.8251),
  GymSpec('motta', 'Palestra di Piazza della Motta', 'Fuoco',
      'Piazza della Motta (il falò)', 45.8203, 8.8242),
  GymSpec('battistero', 'Palestra del Battistero', 'Volante',
      'Battistero di San Giovanni, Piazza Canonica', 45.8208, 8.8248),
  GymSpec('tribunale', 'Palestra del Tribunale', 'Roccia',
      'Tribunale, Piazza Cacciatori delle Alpi', 45.8202, 8.8286),
];

GymSpec gymSpec(String id) => kGyms.firstWhere((g) => g.id == id);

// --------------------------------------------------------------- profili tipo

class MoveTemplate {
  final String name;
  final bool special; // true = Speciale, false = Fisico
  final String description;
  const MoveTemplate(this.name, this.special, this.description);
}

/// Effetto alterato possibile per un tipo. `effect == null` = nessun effetto.
class EffectPref {
  final String? effect; // Danno | Rallentamento | Debuff
  final String? stat; // per Debuff: Atk, AtkSpec, Def, DefSpec
  const EffectPref(this.effect, [this.stat]);
}

class TypeProfile {
  final List<String> pokemon;
  final List<String> trainers;
  final List<MoveTemplate> moves;
  final List<EffectPref> effects;
  final Map<String, int> statWeights; // peso di ogni statistica nella distribuzione
  final double defenseChance; // probabilità di scegliere Difesa in un turno
  final double dodgeChance; // probabilità di scegliere Schiva in un turno
  const TypeProfile({
    required this.pokemon,
    required this.trainers,
    required this.moves,
    required this.effects,
    required this.statWeights,
    required this.defenseChance,
    required this.dodgeChance,
  });
}

const Map<String, TypeProfile> kTypeProfiles = {
  'Normale': TypeProfile(
    pokemon: ['Snorlax', 'Eevee', 'Kangaskhan', 'Tauros', 'Lopunny', 'Furret'],
    trainers: ['Livia', 'Bruno', 'Gina', 'Ettore', 'Ada'],
    moves: [
      MoveTemplate('Corposcontro', false, 'Si lancia con tutto il peso contro il bersaglio.'),
      MoveTemplate('Colpo Rapido', false, 'Un attacco veloce e preciso.'),
      MoveTemplate('Sgranocchio', false, 'Un morso deciso.'),
      MoveTemplate('Iper Raggio', true, 'Un raggio di energia pura.'),
    ],
    effects: [EffectPref(null), EffectPref(null), EffectPref('Debuff', 'Atk'), EffectPref('Rallentamento')],
    statWeights: {'Atk': 3, 'AtkSpec': 2, 'Def': 3, 'DefSpec': 3, 'Vel': 3},
    defenseChance: 0.15,
    dodgeChance: 0.15,
  ),
  'Erba': TypeProfile(
    pokemon: ['Venusaur', 'Roserade', 'Tangela', 'Leafeon', 'Sceptile', 'Bulbasaur'],
    trainers: ['Flora', 'Silvio', 'Edera', 'Ortensia', 'Basilio'],
    moves: [
      MoveTemplate('Foglielama', false, 'Foglie affilate come rasoi.'),
      MoveTemplate('Gigassorbimento', true, 'Assorbe energia dal bersaglio.'),
      MoveTemplate('Frustata', false, 'Liane che colpiscono più volte.'),
      MoveTemplate('Raggiosolare', true, 'Concentra la luce del sole in un raggio.'),
    ],
    effects: [EffectPref('Danno'), EffectPref('Debuff', 'Atk'), EffectPref('Rallentamento'), EffectPref(null)],
    statWeights: {'Atk': 2, 'AtkSpec': 4, 'Def': 2, 'DefSpec': 4, 'Vel': 2},
    defenseChance: 0.20,
    dodgeChance: 0.10,
  ),
  'Acqua': TypeProfile(
    pokemon: ['Blastoise', 'Vaporeon', 'Gyarados', 'Lapras', 'Starmie', 'Squirtle'],
    trainers: ['Marina', 'Nereo', 'Delfina', 'Corrado', 'Sorgente'],
    moves: [
      MoveTemplate('Pistolacqua', true, 'Un getto d’acqua a pressione.'),
      MoveTemplate('Idropulsar', true, 'Bolle d’acqua che rallentano chi le subisce.'),
      MoveTemplate('Cascata', false, 'Si abbatte sul bersaglio come un’onda.'),
      MoveTemplate('Surf', true, 'Un’onda enorme travolge tutto.'),
    ],
    effects: [EffectPref('Rallentamento'), EffectPref('Debuff', 'Atk'), EffectPref(null)],
    statWeights: {'Atk': 2, 'AtkSpec': 4, 'Def': 3, 'DefSpec': 4, 'Vel': 2},
    defenseChance: 0.20,
    dodgeChance: 0.10,
  ),
  'Fuoco': TypeProfile(
    pokemon: ['Arcanine', 'Ninetales', 'Flareon', 'Typhlosion', 'Rapidash', 'Charmander'],
    trainers: ['Vulcano', 'Ardea', 'Fiammetta', 'Scintilla', 'Falò'],
    moves: [
      MoveTemplate('Lanciafiamme', true, 'Un getto di fuoco intenso.'),
      MoveTemplate('Braciere', true, 'Piccole fiamme che bruciano il bersaglio.'),
      MoveTemplate('Fuocobomba', true, 'Una palla di fuoco devastante.'),
      MoveTemplate('Zannate Ardenti', false, 'Un morso infuocato.'),
    ],
    effects: [EffectPref('Danno'), EffectPref('Danno'), EffectPref('Debuff', 'Def'), EffectPref(null)],
    statWeights: {'Atk': 3, 'AtkSpec': 5, 'Def': 1, 'DefSpec': 2, 'Vel': 3},
    defenseChance: 0.08,
    dodgeChance: 0.12,
  ),
  'Volante': TypeProfile(
    pokemon: ['Pidgeot', 'Staraptor', 'Altaria', 'Swellow', 'Noivern', 'Talonflame'],
    trainers: ['Aquilino', 'Zefiro', 'Vera', 'Falco', 'Brezza'],
    moves: [
      MoveTemplate('Aeroassalto', false, 'Piomba in picchiata sul bersaglio.'),
      MoveTemplate('Raffica', true, 'Un vento fortissimo che sbilancia.'),
      MoveTemplate('Alacciaio', false, 'Ali dure come l’acciaio.'),
      MoveTemplate('Becco Trivella', false, 'Un colpo di becco rotante.'),
    ],
    effects: [EffectPref('Rallentamento'), EffectPref('Debuff', 'Def'), EffectPref(null)],
    statWeights: {'Atk': 4, 'AtkSpec': 2, 'Def': 1, 'DefSpec': 2, 'Vel': 5},
    defenseChance: 0.08,
    dodgeChance: 0.25,
  ),
  'Ghiaccio': TypeProfile(
    pokemon: ['Glaceon', 'Abomasnow', 'Weavile', 'Walrein', 'Glalie', 'Mamoswine'],
    trainers: ['Brina', 'Gelsomino', 'Nevio', 'Cristalla', 'Borea'],
    moves: [
      MoveTemplate('Geloraggio', true, 'Un raggio di freddo intenso.'),
      MoveTemplate('Gelopugno', false, 'Un pugno ricoperto di ghiaccio.'),
      MoveTemplate('Bora', true, 'Un vento gelido che rallenta tutto.'),
      MoveTemplate('Cristalloscudo', false, 'Schegge di ghiaccio affilate.'),
    ],
    effects: [EffectPref('Rallentamento'), EffectPref('Rallentamento'), EffectPref('Debuff', 'Atk'), EffectPref(null)],
    statWeights: {'Atk': 2, 'AtkSpec': 4, 'Def': 3, 'DefSpec': 4, 'Vel': 2},
    defenseChance: 0.20,
    dodgeChance: 0.10,
  ),
  'Roccia': TypeProfile(
    pokemon: ['Onix', 'Golem', 'Rhyperior', 'Tyranitar', 'Aerodactyl', 'Omastar'],
    trainers: ['Petra', 'Sasso', 'Rocco', 'Pietro', 'Selce'],
    moves: [
      MoveTemplate('Pietrataglio', false, 'Schegge di roccia affilatissime.'),
      MoveTemplate('Frana', false, 'Fa crollare massi sul bersaglio.'),
      MoveTemplate('Forzantica', true, 'Una potenza antica risveglia le rocce.'),
      MoveTemplate('Tombaroccia', false, 'Rocce che rallentano i movimenti.'),
    ],
    effects: [EffectPref('Rallentamento'), EffectPref('Debuff', 'Atk'), EffectPref('Debuff', 'Def'), EffectPref(null)],
    statWeights: {'Atk': 4, 'AtkSpec': 1, 'Def': 5, 'DefSpec': 3, 'Vel': 1},
    defenseChance: 0.25,
    dodgeChance: 0.05,
  ),
  'Coleottero': TypeProfile(
    pokemon: ['Scizor', 'Heracross', 'Pinsir', 'Scyther', 'Butterfree', 'Volcarona'],
    trainers: ['Ape', 'Grillo', 'Vespa', 'Lucilla', 'Formica'],
    moves: [
      MoveTemplate('Forbice X', false, 'Due tagli incrociati.'),
      MoveTemplate('Ronzio', true, 'Un ronzio che fa vibrare l’aria.'),
      MoveTemplate('Morso Insetto', false, 'Un morso rapido.'),
      MoveTemplate('Ragnatela', false, 'Fili appiccicosi che rallentano.'),
    ],
    effects: [EffectPref('Rallentamento'), EffectPref('Danno'), EffectPref(null)],
    statWeights: {'Atk': 4, 'AtkSpec': 2, 'Def': 2, 'DefSpec': 2, 'Vel': 4},
    defenseChance: 0.1,
    dodgeChance: 0.2,
  ),
  'Terra': TypeProfile(
    pokemon: ['Garchomp', 'Excadrill', 'Rhydon', 'Sandslash', 'Marowak', 'Diglett'],
    trainers: ['Argilla', 'Duna', 'Terrence', 'Fango', 'Zolla'],
    moves: [
      MoveTemplate('Terremoto', false, 'La terra trema sotto il bersaglio.'),
      MoveTemplate('Fossa', false, 'Scava e riemerge colpendo.'),
      MoveTemplate('Fangobomba', true, 'Una palla di fango che sporca la vista.'),
      MoveTemplate('Battiterra', true, 'Fango scagliato con forza.'),
    ],
    effects: [EffectPref('Debuff', 'Atk'), EffectPref('Rallentamento'), EffectPref(null)],
    statWeights: {'Atk': 5, 'AtkSpec': 1, 'Def': 4, 'DefSpec': 2, 'Vel': 2},
    defenseChance: 0.2,
    dodgeChance: 0.08,
  ),
  'Elettro': TypeProfile(
    pokemon: ['Pikachu', 'Raichu', 'Jolteon', 'Ampharos', 'Luxray', 'Electabuzz'],
    trainers: ['Volta', 'Ampère', 'Scintilla', 'Tuono', 'Lampo'],
    moves: [
      MoveTemplate('Fulmine', true, 'Una scarica potente.'),
      MoveTemplate('Tuonoshock', true, 'Una scossa che paralizza.'),
      MoveTemplate('Tuonopugno', false, 'Un pugno elettrico.'),
      MoveTemplate('Sprizzalampo', false, 'Si lancia carico di elettricità.'),
    ],
    effects: [EffectPref('Rallentamento'), EffectPref('Rallentamento'), EffectPref(null)],
    statWeights: {'Atk': 2, 'AtkSpec': 5, 'Def': 1, 'DefSpec': 2, 'Vel': 5},
    defenseChance: 0.08,
    dodgeChance: 0.2,
  ),
  'Acciaio': TypeProfile(
    pokemon: ['Steelix', 'Skarmory', 'Metagross', 'Lucario', 'Magnezone', 'Aggron'],
    trainers: ['Ferro', 'Bronzo', 'Lega', 'Rame', 'Cobalto'],
    moves: [
      MoveTemplate('Ferrartigli', false, 'Artigli duri come metallo.'),
      MoveTemplate('Cannonflash', true, 'Un raggio di luce metallica.'),
      MoveTemplate('Codacciaio', false, 'Una frustata d’acciaio.'),
      MoveTemplate('Metaltestata', false, 'Una testata di metallo.'),
    ],
    effects: [EffectPref('Debuff', 'Def'), EffectPref(null), EffectPref(null)],
    statWeights: {'Atk': 4, 'AtkSpec': 2, 'Def': 5, 'DefSpec': 4, 'Vel': 1},
    defenseChance: 0.3,
    dodgeChance: 0.05,
  ),
  'Psico': TypeProfile(
    pokemon: ['Alakazam', 'Espeon', 'Gardevoir', 'Slowbro', 'Hypno', 'Abra'],
    trainers: ['Mente', 'Visione', 'Sibilla', 'Oracolo', 'Psiche'],
    moves: [
      MoveTemplate('Psichico', true, 'Un’onda della mente.'),
      MoveTemplate('Psicotaglio', false, 'Lame di energia psichica.'),
      MoveTemplate('Confusione', true, 'Disorienta il bersaglio.'),
      MoveTemplate('Psicoraggio', true, 'Un raggio che confonde.'),
    ],
    effects: [EffectPref('Debuff', 'DefSpec'), EffectPref('Rallentamento'), EffectPref(null)],
    statWeights: {'Atk': 1, 'AtkSpec': 5, 'Def': 2, 'DefSpec': 4, 'Vel': 4},
    defenseChance: 0.12,
    dodgeChance: 0.18,
  ),
  'Spettro': TypeProfile(
    pokemon: ['Gengar', 'Mismagius', 'Chandelure', 'Banette', 'Dusknoir', 'Gastly'],
    trainers: ['Ombra', 'Fioca', 'Lumino', 'Eco', 'Nebbia'],
    moves: [
      MoveTemplate('Palla Ombra', true, 'Una sfera di ombra.'),
      MoveTemplate('Ombrartigli', false, 'Artigli che escono dal buio.'),
      MoveTemplate('Leccata', false, 'Un tocco spettrale che paralizza.'),
      MoveTemplate('Fuocofatuo', true, 'Fiammelle che bruciano piano.'),
    ],
    effects: [EffectPref('Danno'), EffectPref('Debuff', 'Atk'), EffectPref(null)],
    statWeights: {'Atk': 2, 'AtkSpec': 5, 'Def': 2, 'DefSpec': 3, 'Vel': 4},
    defenseChance: 0.1,
    dodgeChance: 0.22,
  ),
  'Folletto': TypeProfile(
    pokemon: ['Sylveon', 'Clefable', 'Togekiss', 'Granbull', 'Azumarill', 'Mawile'],
    trainers: ['Fata', 'Lucciola', 'Incanto', 'Rugiada', 'Stella'],
    moves: [
      MoveTemplate('Forza Lunare', true, 'La luce della luna colpisce.'),
      MoveTemplate('Magibrillio', true, 'Una luce abbagliante.'),
      MoveTemplate('Carineria', false, 'Un attacco dolce ma deciso.'),
      MoveTemplate('Vento di Fata', true, 'Una brezza fatata.'),
    ],
    effects: [EffectPref('Debuff', 'AtkSpec'), EffectPref('Debuff', 'Atk'), EffectPref(null)],
    statWeights: {'Atk': 2, 'AtkSpec': 4, 'Def': 3, 'DefSpec': 4, 'Vel': 2},
    defenseChance: 0.18,
    dodgeChance: 0.12,
  ),
  'Drago': TypeProfile(
    pokemon: ['Dragonite', 'Salamence', 'Haxorus', 'Flygon', 'Kingdra', 'Dratini'],
    trainers: ['Drago', 'Squama', 'Vortice', 'Fiammadrago', 'Ascanio'],
    moves: [
      MoveTemplate('Dragartigli', false, 'Artigli di drago.'),
      MoveTemplate('Dragospiro', true, 'Un soffio di energia draconica.'),
      MoveTemplate('Oltraggio', false, 'Si scatena con furia.'),
      MoveTemplate('Dragopulsar', true, 'Un’onda d’urto dalla bocca.'),
    ],
    effects: [EffectPref('Rallentamento'), EffectPref(null), EffectPref(null)],
    statWeights: {'Atk': 4, 'AtkSpec': 4, 'Def': 2, 'DefSpec': 2, 'Vel': 3},
    defenseChance: 0.12,
    dodgeChance: 0.12,
  ),
  'Veleno': TypeProfile(
    pokemon: ['Arbok', 'Muk', 'Weezing', 'Toxicroak', 'Crobat', 'Nidoking'],
    trainers: ['Cicuta', 'Belladonna', 'Vipera', 'Assenzio', 'Ortica'],
    moves: [
      MoveTemplate('Fangobomba', true, 'Fango tossico scagliato forte.'),
      MoveTemplate('Velenodenti', false, 'Un morso velenoso.'),
      MoveTemplate('Acido', true, 'Uno spruzzo corrosivo.'),
      MoveTemplate('Velenpuntura', false, 'Un aculeo velenoso.'),
    ],
    effects: [EffectPref('Danno'), EffectPref('Danno'), EffectPref('Debuff', 'DefSpec')],
    statWeights: {'Atk': 3, 'AtkSpec': 3, 'Def': 3, 'DefSpec': 3, 'Vel': 2},
    defenseChance: 0.15,
    dodgeChance: 0.12,
  ),
  'Buio': TypeProfile(
    pokemon: ['Umbreon', 'Houndoom', 'Absol', 'Honchkrow', 'Zoroark', 'Sneasel'],
    trainers: ['Corvo', 'Notturno', 'Lupo', 'Scuro', 'Eclisse'],
    moves: [
      MoveTemplate('Sgranocchio', false, 'Un morso che spezza.'),
      MoveTemplate('Neropulsar', true, 'Un’onda di oscurità.'),
      MoveTemplate('Finta', false, 'Un colpo che non si vede arrivare.'),
      MoveTemplate('Basso Colpo', false, 'Un colpo a tradimento.'),
    ],
    effects: [EffectPref('Debuff', 'Def'), EffectPref(null), EffectPref(null)],
    statWeights: {'Atk': 5, 'AtkSpec': 2, 'Def': 2, 'DefSpec': 2, 'Vel': 4},
    defenseChance: 0.08,
    dodgeChance: 0.2,
  ),
  'Lotta': TypeProfile(
    pokemon: ['Machamp', 'Hitmonlee', 'Hitmonchan', 'Lucario', 'Conkeldurr', 'Breloom'],
    trainers: ['Bruno', 'Karate', 'Pugno', 'Dojo', 'Tempra'],
    moves: [
      MoveTemplate('Colpo Karate', false, 'Un colpo di taglio.'),
      MoveTemplate('Breccia', false, 'Rompe le difese.'),
      MoveTemplate('Forzasfera', true, 'Una sfera di energia vitale.'),
      MoveTemplate('Calcio Basso', false, 'Un calcio alle gambe che rallenta.'),
    ],
    effects: [EffectPref('Debuff', 'Def'), EffectPref('Rallentamento'), EffectPref(null)],
    statWeights: {'Atk': 5, 'AtkSpec': 1, 'Def': 3, 'DefSpec': 2, 'Vel': 3},
    defenseChance: 0.15,
    dodgeChance: 0.12,
  ),
};

/// Debolezze/resistenze di riserva se in Firestore (collezione "Tipi") manca il documento.
const Map<String, List<String>> kFallbackWeak = kTypeWeak;
const Map<String, List<String>> kFallbackResist = kTypeResist;
