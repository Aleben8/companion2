/// Abilità dei Pokémon (progetto completo in abilita.md).
///
/// Ogni tipo ha 3 abilità: 2 attive e 1 passiva. Il Pokémon parte senza abilità e ne sblocca una a ogni
/// palestra vinta nella partita in corso (capopalestra di zona al tavolo, palestra GPS dal vivo), fino al
/// kit completo: [kMaxActives] attive e [kMaxPassives] passiva.
///
/// Le regole valgono identiche al tavolo e dal vivo: l'unità è il **giro** (al tavolo una fase del giorno,
/// dal vivo `roundMinutes` minuti), lo stesso contatore (`state.round`, `TableClock.round`) degli eventi di zona.
///
/// Stato sul documento del Pokémon (`Users/{uid}/Pokemon/{pk}`), azzerato a ogni nuova partita:
///   abilities          -> [chiave, ...]           abilità sbloccate
///   abilityOffer       -> [chiave, chiave]        le 2 estratte in attesa di scelta
///   abilityNotice      -> [chiave, ...]           sbloccate direttamente, da mostrare ("Hai sbloccato…")
///   abilityOfferNext   -> n                       badge vinti mentre c'era già una scelta in sospeso
///   abilityUsedRound   -> { chiave: giro }        ultimo uso di ogni attiva
///   abilityActiveUntil -> giro                    ultimo giro dell'effetto in corso (regola "una alla volta")
///   abilityActiveKey   -> chiave                  quale attiva è in corso
library;

import 'dart:math';

import 'families.dart';
import 'progress.dart';
import 'table/levels.dart';

// ---- Regole (modificale qui) --------------------------------------------------
const int kMaxActives = 2; // attive nel kit completo
const int kMaxPassives = 1; // passive nel kit completo
const int kAbilityChoices = 2; // abilità estratte a ogni "Nuova abilità"
const int kAbilityActionCost = 1; // al tavolo un'attiva costa 1 azione
const int kLiveAbilityWaitMinutes = 1; // dal vivo: attesa breve dopo un'attiva
const int kNextBattleRounds = 2; // "nella prossima lotta entro 2 giri"

class AbilityDef {
  final String key;
  final String type; // chiave del tipo come in constants.dart (kTypes), Tipi e PkmTypePrim/Sec
  final bool active;
  final String name;
  final String _text;
  final int cooldown; // ricarica in giri (2, 4 o 8); 0 per le passive
  final int duration; // giri dell'effetto (0 = immediata)
  final bool reaction; // di reazione: non costa azioni
  final bool nextBattle; // effetto "nella prossima lotta entro [kNextBattleRounds] giri"
  const AbilityDef(
    this.key,
    this.type,
    this.name,
    this._text, {
    this.active = true,
    this.cooldown = 0,
    this.duration = 0,
    this.reaction = false,
    this.nextBattle = false,
  });

  const AbilityDef.passive(this.key, this.type, this.name, this._text)
      : active = false,
        cooldown = 0,
        duration = 0,
        reaction = false,
        nextBattle = false;

  /// Cosa fa. Con le posizioni visibili alcune abilità cambiano o perdono la parte su tracce e avvisi.
  String get text => (kOpenPositions ? kOpenAbilityText[key] : null) ?? _text;

  /// Giri in cui dura l'effetto: per quelle "per la prossima lotta" la finestra di [kNextBattleRounds] giri.
  int get effectRounds => nextBattle ? kNextBattleRounds : duration;
}

/// Chiavi delle abilità (usate in Firestore).
class Ab {
  // Normale
  static const racimolare = 'racimolare', distrazione = 'distrazione', clienteAbituale = 'clienteAbituale';
  // Fuoco
  static const fiammata = 'fiammata', ardore = 'ardore', sangueCaldo = 'sangueCaldo';
  // Acqua
  static const pioggia = 'pioggia', idratazione = 'idratazione', nuotatore = 'nuotatore';
  // Erba
  static const sintesi = 'sintesi', rovi = 'rovi', fotosintesi = 'fotosintesi';
  // Elettro
  static const impulso = 'impulso', riflessi = 'riflessi', statico = 'statico';
  // Ghiaccio
  static const gelata = 'gelata', ibernazione = 'ibernazione', pelleSpessa = 'pelleSpessa';
  // Lotta
  static const pugnoDiFerro = 'pugnoDiFerro', sfida = 'sfida', tenacia = 'tenacia';
  // Veleno
  static const escaTossica = 'escaTossica', secrezione = 'secrezione', immunita = 'immunita';
  // Terra
  static const scavo = 'scavo', sismo = 'sismo', passoSicuro = 'passoSicuro';
  // Volante
  static const ricognizione = 'ricognizione', vedetta = 'vedetta', correnti = 'correnti';
  // Psico
  static const preveggenza = 'preveggenza', depistaggio = 'depistaggio', menteLucida = 'menteLucida';
  // Coleottero
  static const fiuto = 'fiuto', sciame = 'sciame', nido = 'nido';
  // Roccia
  static const barricata = 'barricata', rinforzo = 'rinforzo', corazza = 'corazza';
  // Spettro
  static const svanire = 'svanire', spavento = 'spavento', attraversamuri = 'attraversamuri';
  // Drago
  static const auraDrago = 'auraDrago', danzaDrago = 'danzaDrago', sangueAntico = 'sangueAntico';
  // Buio
  static const borseggio = 'borseggio', imboscata = 'imboscata', ombra = 'ombra';
  // Acciaio
  static const forgia = 'forgia', sonda = 'sonda', lega = 'lega';
  // Folletto
  static const benedizione = 'benedizione', incanto = 'incanto', fortuna = 'fortuna';
}

/// Le 54 abilità (tabella di abilita.md, prima stesura da bilanciare).
const List<AbilityDef> kAbilities = [
  // ---- Normale
  AbilityDef(Ab.racimolare, 'Normale', 'Racimolare', 'Ricevi subito 3 monete.', cooldown: 2),
  AbilityDef(Ab.distrazione, 'Normale', 'Distrazione',
      'Per 1 giro gli altri giocatori nel tuo settore non possono usare Cerca.',
      cooldown: 4, duration: 1),
  AbilityDef.passive(Ab.clienteAbituale, 'Normale', 'Cliente abituale',
      'All’emporio ogni acquisto costa 1 moneta in meno (minimo 1).'),
  // ---- Fuoco
  AbilityDef(Ab.fiammata, 'Fuoco', 'Fiammata',
      'Per 1 giro la tua zona è "rovente": chi ci entra paga +1 azione.',
      cooldown: 8, duration: 1),
  AbilityDef(Ab.ardore, 'Fuoco', 'Ardore', 'Per 2 giri le tue mosse di tipo Fuoco fanno +1 danno (come l’eruzione di Fumaria).',
      cooldown: 4, duration: 2),
  AbilityDef.passive(Ab.sangueCaldo, 'Fuoco', 'Sangue caldo',
      'Gli effetti dell’eruzione di Fumaria non ti toccano; in lotta il tuo Danno nel tempo dura 1 turno in più.'),
  // ---- Acqua
  AbilityDef(Ab.pioggia, 'Acqua', 'Pioggia',
      'Tutte le tracce della tua zona tornano a forza 1 e per 1 giro il bonus Fuoco degli eventi lì è annullato.',
      cooldown: 4, duration: 1),
  AbilityDef(Ab.idratazione, 'Acqua', 'Idratazione', 'Subito +5 PS e via il tuo status alterato.', cooldown: 4),
  AbilityDef.passive(Ab.nuotatore, 'Acqua', 'Nuotatore',
      'Entri nei settori sommersi dalla marea; gli effetti dell’evento Isola non ti toccano.'),
  // ---- Erba
  AbilityDef(Ab.sintesi, 'Erba', 'Sintesi', 'Subito +10 PS e +3 energie (fuori dalla lotta).', cooldown: 8),
  AbilityDef(Ab.rovi, 'Erba', 'Rovi',
      'Per 2 giri nel tuo settore: chi entra perde 2 PS (mai sotto 1) e lascia una traccia evidente (forza 3).',
      cooldown: 8, duration: 2),
  AbilityDef.passive(Ab.fotosintesi, 'Erba', 'Fotosintesi',
      'A ogni nuovo giro +2 PS ovunque (si somma al rifugio); la nebbia di Altafronda non acceca il tuo Cristallo risonatore.'),
  // ---- Elettro
  AbilityDef(Ab.impulso, 'Elettro', 'Impulso', 'Come un Cristallo risonatore, ma solo sulla tua zona e senza consumare strumenti.',
      cooldown: 4),
  AbilityDef(Ab.riflessi, 'Elettro', 'Riflessi',
      'Nella prossima lotta entro 2 giri la tua prima Schiva riesce anche contro un attacco imbloccabile.',
      cooldown: 4, nextBattle: true),
  AbilityDef.passive(Ab.statico, 'Elettro', 'Statico',
      'Gli effetti della tempesta di Girovento non ti toccano; chi lotta contro di te parte con −2 energie.'),
  // ---- Ghiaccio
  AbilityDef(Ab.gelata, 'Ghiaccio', 'Gelata',
      'Per 2 giri il tuo settore è ghiacciato: chi ci entra paga +1 azione e tu ricevi un avviso segreto.',
      cooldown: 8, duration: 2),
  AbilityDef(Ab.ibernazione, 'Ghiaccio', 'Ibernazione',
      'Per 1 giro nessuno può sfidarti (né tu puoi sfidare) e recuperi $kHibernateHp PS, come in un rifugio.',
      cooldown: 4, duration: 1),
  AbilityDef.passive(Ab.pelleSpessa, 'Ghiaccio', 'Pelle spessa',
      'La bufera di Nevalta non ti tocca; in lotta il Rallentamento non ti colpisce.'),
  // ---- Lotta
  AbilityDef(Ab.pugnoDiFerro, 'Lotta', 'Pugno di ferro',
      'Nella prossima lotta entro 2 giri il primo attacco andato a segno conta almeno come Forte.',
      cooldown: 2, nextBattle: true),
  AbilityDef(Ab.sfida, 'Lotta', 'Sfida',
      'Un giocatore nel tuo settore deve lottare subito con te (non può rifiutare; non vale nei rifugi né contro chi ha il Cristallo di fumo).',
      cooldown: 2),
  AbilityDef.passive(Ab.tenacia, 'Lotta', 'Tenacia', 'Dopo una sconfitta vai comunque al rifugio, ma non resti fermo: riparti subito con metà PS.'),
  // ---- Veleno
  AbilityDef(Ab.escaTossica, 'Veleno', 'Esca tossica',
      'Per 2 giri nel tuo settore: il primo altro giocatore che entra ha il Pokémon avvelenato (Danno nel tempo).',
      cooldown: 4, duration: 2),
  AbilityDef(Ab.secrezione, 'Veleno', 'Secrezione',
      'Nella prossima lotta entro 2 giri il tuo primo attacco a segno avvelena sempre (Danno nel tempo), qualunque sia la mossa.',
      cooldown: 4, nextBattle: true),
  AbilityDef.passive(Ab.immunita, 'Veleno', 'Immunità', 'Il Danno nel tempo non ti colpisce.'),
  // ---- Terra
  AbilityDef(Ab.scavo, 'Terra', 'Scavo',
      'Cerchi uno strumento nel tuo settore con il 50% di trovarlo (non vale come "Cerca").',
      cooldown: 2),
  AbilityDef(Ab.sismo, 'Terra', 'Sismo',
      'Per 1 giro un altro settore della tua zona, a scelta, è bloccato come per la frana (non quello del leggendario).',
      cooldown: 8, duration: 1),
  AbilityDef.passive(Ab.passoSicuro, 'Terra', 'Passo sicuro', 'Il costo extra dei settori impervi non ti riguarda.'),
  // ---- Volante
  AbilityDef(Ab.ricognizione, 'Volante', 'Ricognizione',
      'Vedi in quali zone ci sono eventi in corso o annunciati e quanti giocatori ci sono in ogni zona (senza nomi).',
      cooldown: 2),
  AbilityDef(Ab.vedetta, 'Volante', 'Vedetta',
      'Per 2 giri ricevi un avviso segreto (con il nome) quando qualcuno entra nella tua zona.',
      cooldown: 2, duration: 2),
  AbilityDef.passive(Ab.correnti, 'Volante', 'Correnti ascensionali',
      'Gli effetti della tempesta di Girovento non ti toccano; il primo ingresso in una zona a ogni giro non lascia traccia.'),
  // ---- Psico
  AbilityDef(Ab.preveggenza, 'Psico', 'Preveggenza', 'Vedi gli eventi di zona previsti nei prossimi 2 giri.',
      cooldown: 2),
  AbilityDef(Ab.depistaggio, 'Psico', 'Depistaggio',
      'Per 2 giri chi ti trova con il Cristallo risonatore vede una zona a caso (dal vivo: distanza e direzione false).',
      cooldown: 4, duration: 2),
  AbilityDef.passive(Ab.menteLucida, 'Psico', 'Mente lucida', 'Ricevi un avviso segreto quando qualcuno usa un Cristallo risonatore e ti vede.'),
  // ---- Coleottero
  AbilityDef(Ab.fiuto, 'Coleottero', 'Fiuto', 'Leggi tutte le tracce del tuo settore come con la Lente di ricerca, senza averla.',
      cooldown: 2),
  AbilityDef(Ab.sciame, 'Coleottero', 'Sciame',
      'Per 1 giro nessuno nella tua zona (tranne te) può usare Cristallo risonatore o Lente di ricerca.',
      cooldown: 8, duration: 1),
  AbilityDef.passive(Ab.nido, 'Coleottero', 'Nido',
      'Dagli incontri selvatici fuggi senza costo; vincendo, la probabilità di uno strumento sale al 50%.'),
  // ---- Roccia
  AbilityDef(Ab.barricata, 'Roccia', 'Barricata',
      'Per 1 giro il tuo settore è bloccato per gli altri (come la frana); non nel settore di un capopalestra o del leggendario.',
      cooldown: 4, duration: 1),
  AbilityDef(Ab.rinforzo, 'Acciaio', 'Rinforzo',
      'Nella prossima lotta entro 2 giri il primo colpo che subisci è dimezzato, senza dover usare Difesa.',
      cooldown: 8, nextBattle: true),
  AbilityDef.passive(Ab.corazza, 'Roccia', 'Corazza',
      'La frana di Rocca D’Ocra non ti blocca; in lotta Difesa ti dà +2 energie in più.'),
  // ---- Spettro
  AbilityDef(Ab.svanire, 'Spettro', 'Svanire', 'Per 2 giri sei invisibile al Cristallo risonatore e non lasci tracce.',
      cooldown: 2, duration: 2),
  AbilityDef(Ab.spavento, 'Spettro', 'Spavento',
      'Un giocatore nel tuo settore perde 1 azione (dal vivo: 2 minuti di attesa).',
      cooldown: 8),
  AbilityDef.passive(Ab.attraversamuri, 'Spettro', 'Attraversamuri', 'Le Trappole non scattano su di te.'),
  // ---- Drago
  AbilityDef(Ab.auraDrago, 'Drago', 'Aura del drago',
      'Nella prossima lotta contro un altro giocatore entro 2 giri l’avversario parte con −2 energie '
          '(non vale contro capipalestra, selvatici e leggendario).',
      cooldown: 8, nextBattle: true),
  AbilityDef(Ab.danzaDrago, 'Drago', 'Danza del drago', 'Nella prossima lotta entro 2 giri +1 al dado per tutto lo scontro.',
      cooldown: 8, nextBattle: true),
  AbilityDef.passive(Ab.sangueAntico, 'Drago', 'Sangue antico',
      '+2 al dado contro il leggendario e il Campione; le vittorie sui capipalestra danno +2 monete.'),
  // ---- Buio
  AbilityDef(Ab.borseggio, 'Buio', 'Borseggio',
      'Un giocatore a caso nel tuo settore ti passa uno strumento a caso, oppure $kPickpocketCoins monete (scegli tu; se non '
      'c’è nessuno, l’uso è perso).',
      cooldown: 4),
  AbilityDef(Ab.imboscata, 'Buio', 'Imboscata',
      'Per 2 giri, se qualcuno entra nel tuo settore puoi sfidarlo subito (avviso a te, non può rifiutare) con +2 al dado '
          'nel primo turno. Non vale nei rifugi né contro chi ha il Cristallo di fumo.',
      cooldown: 4, duration: 2),
  AbilityDef.passive(Ab.ombra, 'Buio', 'Ombra',
      'Il Cristallo risonatore degli altri mostra solo la tua zona, non il settore né la distanza precisa.'),
  // ---- Acciaio
  AbilityDef(Ab.sonda, 'Acciaio', 'Sonda',
      'Disattivi nel tuo settore le Trappole e gli effetti di settore degli altri (Gelata, Rovi, Barricata…) e scopri di '
          'chi erano.',
      cooldown: 8),
  AbilityDef.passive(Ab.lega, 'Acciaio', 'Lega', 'La borsa contiene 2 oggetti in più (14); il Debuff non ti colpisce.'),
  // ---- Folletto
  AbilityDef(Ab.benedizione, 'Folletto', 'Benedizione',
      'Tu e tutti i giocatori nel tuo settore recuperate $kBlessingHp PS e perdete gli status alterati.',
      cooldown: 4),
  AbilityDef(Ab.incanto, 'Folletto', 'Incanto',
      'Nella prossima lotta entro 2 giri il primo status alterato che ricevi torna all’avversario.',
      cooldown: 4, nextBattle: true),
  AbilityDef.passive(Ab.fortuna, 'Folletto', 'Fortuna',
      'Quando trovi o vinci uno strumento, 25% di prenderne due (non vale per la Pergamena).'),
];

AbilityDef? abilityDef(String key) {
  for (final a in kAbilities) {
    if (a.key == key) return a;
  }
  return null;
}

/// Abilità di un tipo della prima versione (2 attive e 1 passiva; usata solo per le abilità fuori dalle famiglie).
List<AbilityDef> abilitiesOfType(String type) => [for (final a in kAbilities) if (a.type == type) a];

/// Abilità di una famiglia (attiva A, attiva B, passiva).
List<AbilityDef> abilitiesOfFamily(String? family) => [for (final k in familyDef(family)?.abilities ?? const <String>[]) abilityDef(k)!];

// ---- posizioni visibili (posizioni-visibili.md 5) --------------------------------
/// Le abilità che servono solo a scoprire o nascondere le posizioni e quella che le sostituisce quando le posizioni si
/// vedono. La sostituzione si fa in lettura: sul personaggio resta sempre l'abilità originale. Attive con attive,
/// passive con passive.
const Map<String, String> kOpenAbilitySwap = {
  Ab.fiuto: Ab.sintesi,
  Ab.ricognizione: Ab.riflessi,
  Ab.depistaggio: Ab.incanto,
  Ab.menteLucida: Ab.attraversamuri,
  // non sono nella tabella del documento, ma parlano solo di posizioni segrete
  Ab.sciame: Ab.sintesi,
  Ab.vedetta: Ab.riflessi,
  Ab.svanire: Ab.incanto,
  Ab.ombra: Ab.immunita,
};

/// I testi che cambiano con le posizioni visibili.
const Map<String, String> kOpenAbilityText = {
  Ab.impulso: 'Il tuo prossimo spostamento costa 1 azione in meno (anche 0).',
  Ab.pioggia: 'Recuperi $kOpenRainEnergy energie e per 1 giro il bonus Fuoco degli eventi nella tua zona è annullato.',
  Ab.rovi: 'Per 2 giri nel tuo settore: chi entra perde 2 PS (mai sotto 1).',
  Ab.gelata: 'Per 2 giri il tuo settore è ghiacciato: chi ci entra paga +1 azione.',
  Ab.correnti: 'Gli effetti della tempesta di Girovento non ti toccano.',
  Ab.fotosintesi: 'A ogni nuovo giro +2 PS ovunque (si somma al rifugio).',
};

/// L'abilità che vale al posto di [key] con le posizioni visibili (la stessa se non cambia).
String openAbilityKey(String key) => kOpenAbilitySwap[key] ?? key;

/// Le abilità di una famiglia nella partita in corso (con le posizioni visibili, già sostituite e senza doppioni).
List<AbilityDef> abilitiesInPlay(String? family) => !kOpenPositions
    ? abilitiesOfFamily(family)
    : [for (final k in {for (final a in abilitiesOfFamily(family)) openAbilityKey(a.key)}) abilityDef(k)!];

/// Il tipo del Pokémon (uno solo: `PkmTypePrim`).
List<String> pokemonTypes(Map<String, dynamic>? pokemon) {
  return [
    for (final k in ['PkmTypePrim', 'PkmTypeSec'])
      if ('${pokemon?[k] ?? ''}'.trim().isNotEmpty) '${pokemon![k]}'.trim(),
  ];
}

/// Riserva del Pokémon: le abilità delle famiglie dei suoi tipi (tipo doppio: entrambe).
List<AbilityDef> abilityPool(Map<String, dynamic>? pokemon) =>
    {for (final f in familiesOfPokemon(pokemon)) ...abilitiesInPlay(f.key)}.toList();

/// Abilità delle catture tenute al massimo (pilot-2.md 2): non contano nel kit. Una sola (27 dicembre 2026): a ogni
/// cattura il giocatore sceglie se tenere la nuova (lasciando quella che aveva) o scartarla.
const int kMaxCatchAbilities = 1;

/// Abilità del kit (campo `abilities`: iniziale, livelli, Anima Zenit). Quella presa con il vecchio compagno
/// (`companionAbility`) conta come abilità di una cattura.
List<String> kitAbilities(Map<String, dynamic>? pokemon) {
  final comp = '${pokemon?['companionAbility'] ?? ''}';
  return {
    for (final k in (pokemon?['abilities'] as List? ?? const []))
      if (abilityDef(currentAbilityKey('$k')) != null && '$k' != comp) currentAbilityKey('$k'),
  }.toList();
}

/// Abilità delle catture (campo `catchAbilities`, più quella del vecchio compagno), al massimo [kMaxCatchAbilities].
List<String> catchAbilitiesOf(Map<String, dynamic>? pokemon) {
  final out = <String>[];
  for (final k in [...(pokemon?['catchAbilities'] as List? ?? const []), pokemon?['companionAbility']]) {
    if (k == null || abilityDef(currentAbilityKey('$k')) == null) continue;
    final key = currentAbilityKey('$k');
    if (!out.contains(key)) out.add(key);
  }
  return out.take(kMaxCatchAbilities).toList();
}

/// Tutte le abilità che il Pokémon può usare: kit più catture.
List<String> unlockedAbilities(Map<String, dynamic>? pokemon) =>
    {...kitAbilities(pokemon), ...catchAbilitiesOf(pokemon)}.toList();

/// Abilità che si ottiene catturando un Pokémon della famiglia [family]: un'attiva a caso tra quelle che non hai
/// (null = le hai già tutte).
String? catchAbilityFor(Map<String, dynamic>? pokemon, String? family, {Random? rnd}) {
  final have = unlockedAbilities(pokemon);
  final can = [for (final a in abilitiesInPlay(family)) if (a.active && !have.contains(a.key)) a.key];
  if (can.isEmpty) return null;
  return can[(rnd ?? Random()).nextInt(can.length)];
}

/// Forgia è uscita con il crafting (pilot-2.md 4.2): chi l'aveva ha Rinforzo. Con le posizioni visibili vale la
/// sostituzione di [kOpenAbilitySwap].
String currentAbilityKey(String key) {
  final k = key == Ab.forgia ? Ab.rinforzo : key;
  return kOpenPositions ? openAbilityKey(k) : k;
}

bool hasAbility(Map<String, dynamic>? pokemon, String key) => unlockedAbilities(pokemon).contains(key);

/// Passive sbloccate del Pokémon.
Set<String> passivesOf(Map<String, dynamic>? pokemon) =>
    {for (final k in unlockedAbilities(pokemon)) if (abilityDef(k)?.active == false) k};

bool _fits(AbilityDef a, List<String> have) {
  final actives = have.where((k) => abilityDef(k)!.active).length;
  return a.active ? actives < kMaxActives : have.length - actives < kMaxPassives;
}

/// Abilità che si possono ancora sbloccare rispettando il kit massimo (anche quelle del compagno).
List<AbilityDef> unlockableAbilities(Map<String, dynamic>? pokemon) {
  final kit = kitAbilities(pokemon), all = unlockedAbilities(pokemon);
  return [for (final a in abilityPool(pokemon)) if (!all.contains(a.key) && _fits(a, kit)) a];
}

bool kitComplete(Map<String, dynamic>? pokemon) => unlockableAbilities(pokemon).isEmpty;

/// Cosa succede a una "Nuova abilità" (livello o Anima Zenit): [offer] = le carte da cui scegliere (2 delle tue
/// famiglie); [unlock] = sbloccata subito (una sola possibile).
({List<String> offer, List<String> unlock}) badgeReward(Map<String, dynamic>? pokemon, {Random? rnd}) {
  final r = rnd ?? Random();
  final can = unlockableAbilities(pokemon);
  if (can.isEmpty) return (offer: const [], unlock: const []);
  if (can.length == 1) return (offer: const [], unlock: [can.first.key]);
  final offer = ([for (final a in can) a.key]..shuffle(r)).take(kAbilityChoices).toList();
  return offer.length == 1 ? (offer: const [], unlock: offer) : (offer: offer, unlock: const []);
}

// ---- uso delle attive -----------------------------------------------------------

int _n(dynamic v, [int d = 0]) => v is num ? v.toInt() : d;

/// Giro dell'ultimo uso dell'attiva (null = mai usata).
int? usedRound(Map<String, dynamic>? pokemon, String key) {
  final m = pokemon?['abilityUsedRound'];
  return m is Map && m[key] is num ? (m[key] as num).toInt() : null;
}

/// L'attiva in corso (effetto non ancora finito) al giro [round], o null.
String? activeAbility(Map<String, dynamic>? pokemon, int round) {
  final until = _n(pokemon?['abilityActiveUntil'], -1);
  if (until < round) return null;
  final k = pokemon?['abilityActiveKey'];
  return k is String ? k : null;
}

/// Ricarica di un'attiva per questo Pokémon: con Magia 6 o più −1 giro, con 10 o più −2 (minimo 1 giro).
int cooldownFor(Map<String, dynamic>? pokemon, AbilityDef def) =>
    def.cooldown <= 0 ? 0 : max(1, def.cooldown - magicCooldownCut(pokemon));

/// Giri che mancano perché l'attiva sia di nuovo pronta (0 = pronta).
int cooldownLeft(Map<String, dynamic>? pokemon, String key, int round) {
  final used = usedRound(pokemon, key);
  final def = abilityDef(key);
  if (used == null || def == null) return 0;
  final left = cooldownFor(pokemon, def) - (round - used);
  return left > 0 ? left : 0;
}

/// Perché l'attiva [key] non si può usare adesso (null = si può). Le regole: deve essere sbloccata, non in
/// ricarica, nessun'altra attiva in corso e al massimo un'attiva per giro.
String? abilityBlock(Map<String, dynamic>? pokemon, String key, int round) {
  final def = abilityDef(key);
  if (def == null || !def.active) return 'Non è un’abilità attiva';
  if (!hasAbility(pokemon, key)) return 'Si sblocca con il prossimo badge';
  if (round < 1) return 'La partita non è ancora iniziata';
  final left = cooldownLeft(pokemon, key, round);
  if (left > 0) return left == 1 ? 'Pronta tra 1 giro' : 'Pronta tra $left giri';
  final running = activeAbility(pokemon, round);
  if (running != null) {
    return running == key ? 'È già in corso' : 'Un’altra abilità è in corso';
  }
  final m = pokemon?['abilityUsedRound'];
  if (m is Map && m.values.any((v) => _n(v, -99) == round)) return 'Hai già usato un’abilità in questo giro';
  return null;
}

// ---- effetti fuori dalla lotta ---------------------------------------------------

const int kGatherCoins = 3; // Racimolare
const int kHydrateHp = 5; // Idratazione
const int kSynthesisHp = 10, kSynthesisEnergy = 3; // Sintesi
const int kPhotosynthesisHp = 2; // Fotosintesi: PS a ogni nuovo giro
const int kBrambleDamage = 2, kBrambleTrace = 3; // Rovi
const double kDigChance = 0.5; // Scavo
const int kHibernateHp = 4; // Ibernazione (come un rifugio)
const int kBlessingHp = 8; // Benedizione
const int kLeagueBagBonus = 2; // Lega: borsa da 14
const int kPickpocketCoins = 3; // Borseggio: in alternativa a uno strumento, 3 monete
const double kLuckChance = 0.25; // Fortuna
const double kNestDropChance = 0.5; // Nido: strumento dopo un selvatico
const int kAmbushDice = 2; // Imboscata: +2 al dado nel primo turno

/// Passive che rendono immuni agli effetti dell'evento di una zona (come la protezione di bioma, ma per sempre).
const Map<String, String> kPassiveImmuneZone = {
  Ab.sangueCaldo: 'vulcano',
  Ab.nuotatore: 'isola',
  Ab.pelleSpessa: 'neve',
  Ab.statico: 'colline',
  Ab.correnti: 'colline',
  Ab.corazza: 'canyon',
  Ab.fotosintesi: 'giungla', // la nebbia non acceca il tuo Cristallo risonatore
};

Set<String> immuneZones(Set<String> passives) => {for (final p in passives) if (kPassiveImmuneZone[p] != null) kPassiveImmuneZone[p]!};

/// Effetti di [kind] in corso nella zona/settore (zona intera se l'effetto non ha settore), lasciati da altri.
Iterable<Map<String, dynamic>> effectsAt(List<Map<String, dynamic>> effects, String kind, String zone,
        {int? sector, String? notOwner}) =>
    effects.where((e) =>
        e['kind'] == kind &&
        e['zone'] == zone &&
        (sector == null || e['sector'] == null || _n(e['sector']) == sector) &&
        (notOwner == null || e['owner'] != notOwner));

/// Chi si sposta e cosa lo riguarda: protezioni di bioma (passive), Passo sicuro, Corazza e gli
/// effetti delle abilità in corso sulla mappa. Si passa a `TableService.moveCost`, `blockedSectors`, `canReach`.
class Mobility {
  final String? uid;
  final Set<String> passives;
  final List<Map<String, dynamic>> effects; // Party/{codice}/sectorEffects in corso
  final bool roadFree; // Consiglio della Gilda, Strade sgombre: il primo cambio di regione di oggi costa meno
  const Mobility({this.uid, this.passives = const {}, this.effects = const [], this.roadFree = false});

  static const none = Mobility();

  /// Zone i cui eventi non ti toccano (passive come Sangue caldo, Nuotatore...).
  Set<String> get shields => immuneZones(passives);
  bool shielded(String zone) => shields.contains(zone);
  bool get sureFooted => passives.contains(Ab.passoSicuro);

  /// Azioni in più per entrare: Fiammata (tutta la zona, entrando da fuori) e Gelata (settore).
  int abilityExtra(String? fromZone, String zone, int? sector) {
    var extra = 0;
    if (fromZone != zone && effectsAt(effects, Ab.fiammata, zone, notOwner: uid).isNotEmpty) extra++;
    if (sector != null && effectsAt(effects, Ab.gelata, zone, sector: sector, notOwner: uid).isNotEmpty) extra++;
    return extra;
  }

  /// Settori chiusi dalle abilità degli altri: Barricata e Sismo (Corazza passa anche il Sismo, come la frana).
  Set<int> abilityBlocked(String zone) => {
        for (final e in effectsAt(effects, Ab.barricata, zone, notOwner: uid))
          if (e['sector'] != null) _n(e['sector']),
        if (!passives.contains(Ab.corazza))
          for (final e in effectsAt(effects, Ab.sismo, zone, notOwner: uid))
            if (e['sector'] != null) _n(e['sector']),
      };
}

/// Limite della borsa con la passiva Lega.
int bagLimitFor(Set<String> passives, int base) => passives.contains(Ab.lega) ? base + kLeagueBagBonus : base;

// ---- effetti in lotta -----------------------------------------------------------

/// Abilità che contano in lotta: si salvano sul combattente (`mods`) quando la battaglia parte.
const Set<String> kBattleAbilities = {
  Ab.pugnoDiFerro, Ab.ardore, Ab.riflessi, Ab.secrezione, Ab.rinforzo, Ab.auraDrago, Ab.danzaDrago, Ab.incanto,
  Ab.statico, Ab.sangueCaldo, Ab.pelleSpessa, Ab.immunita, Ab.lega, Ab.corazza, Ab.sangueAntico, Ab.tenacia,
};
const int kStaticEnergyMalus = 2; // Statico: chi lotta contro di te parte con −2 energie
const int kDragonAuraMalus = 2; // Aura del drago (solo contro giocatori)
const int kDragonDanceDice = 1; // Danza del drago: +1 al dado per tutto lo scontro
const int kAncientBloodDice = 2; // Sangue antico: +2 al dado contro il leggendario
const int kAncientBloodCoins = 2; // Sangue antico: +2 monete a ogni vittoria su un capopalestra
const int kArmorDefenseEnergy = 2; // Corazza: Difesa dà +2 energie in più
const int kArdorFireBonus = 1; // Ardore: +1 danno alle mosse Fuoco

// ---- abilità usate durante la lotta --------------------------------------------
// Usarne una richiede il turno (come uno strumento: niente Difesa né Schiva, l'attacco dell'avversario ti prende
// pieno). Ognuna una volta per lotta, senza toccare la ricarica fuori. Le cure e l'Aura del drago arrivano subito;
// gli effetti "da ora" valgono dal turno dopo, fino alla fine dello scontro.

/// Le attive che si possono usare in lotta, con cosa fanno lì.
const Map<String, String> kInBattleAbilityText = {
  Ab.idratazione: '+$kHydrateHp PS e via il tuo status alterato.',
  Ab.sintesi: '+$kSynthesisHp PS e +$kSynthesisEnergy energie.',
  Ab.benedizione: '+$kBlessingHp PS e via il tuo status alterato.',
  Ab.ibernazione: '+$kHibernateHp PS.',
  Ab.auraDrago: 'L’avversario perde subito $kDragonAuraMalus energie (solo contro un altro giocatore).',
  Ab.ardore: 'Dal turno dopo, fino alla fine dello scontro, le tue mosse di tipo Fuoco fanno +$kArdorFireBonus danno.',
  Ab.danzaDrago: 'Dal turno dopo, fino alla fine dello scontro, +$kDragonDanceDice al dado.',
  Ab.pugnoDiFerro: 'Dal turno dopo, il tuo primo attacco a segno conta almeno come Forte.',
  Ab.secrezione: 'Dal turno dopo, il tuo primo attacco a segno avvelena sempre (Danno nel tempo).',
  Ab.riflessi: 'Dal turno dopo, la tua prima Schiva riesce anche contro un attacco imbloccabile.',
  Ab.rinforzo: 'Dal turno dopo, il primo colpo che subisci è dimezzato.',
  Ab.incanto: 'Dal turno dopo, il primo status alterato che ricevi torna all’avversario.',
};

/// Le abilità da lotta che il Pokémon ha sbloccato (si salvano sul combattente quando la lotta parte).
List<String> inBattleAbilities(Map<String, dynamic>? pokemon) =>
    [for (final k in unlockedAbilities(pokemon)) if (kInBattleAbilityText.containsKey(k)) k];

/// Perché [key] non si può usare adesso in lotta (null = si può). [me]: il combattente; [pvp]: contro un altro giocatore.
String? inBattleAbilityBlock(String key, Map me, {required bool pvp}) {
  if (!kInBattleAbilityText.containsKey(key)) return 'Non si usa in lotta';
  if (!((me['battle_abilities'] as List?) ?? const []).contains(key)) return 'Non l’hai sbloccata';
  if (((me['abilities_used'] as List?) ?? const []).contains(key)) return 'Già usata in questa lotta';
  if (((me['mods'] as List?) ?? const []).contains(key)) return 'Già attiva in questa lotta';
  if (key == Ab.auraDrago && !pvp) return 'Solo contro un altro giocatore';
  final hp = (me['current_hp'] as num?)?.toInt() ?? 0, maxHp = (me['max_hp'] as num?)?.toInt() ?? hp;
  final hasStatus = me['stato'] != null;
  return switch (key) {
    Ab.idratazione || Ab.benedizione => hp >= maxHp && !hasStatus ? 'PS al massimo e nessuno status' : null,
    Ab.ibernazione => hp >= maxHp ? 'I PS sono già al massimo' : null,
    Ab.sintesi => hp >= maxHp && ((me['current_energies'] as num?)?.toInt() ?? 0) >= ((me['max_energies'] as num?)?.toInt() ?? 0)
        ? 'PS ed energie già al massimo'
        : null,
    _ => null,
  };
}
