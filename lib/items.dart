import 'package:flutter/material.dart';

import 'mode.dart';
import 'table/phases.dart';

/// Identificatori degli strumenti (chiavi usate in Firestore: Users/{u}.inventory).
enum ItemId {
  // strumenti base
  repellente, caramella, fune, trappola, pozione, calmanella, revitalizzante, radar,
  // esplorazione
  lente, sensore, allarme, meteo, passoFelpato, clessidra, chiave,
  // battaglia
  elisir, superPozione, antidoto, amuleto, guanto,
  // protezioni di bioma (si comprano nell'emporio della zona)
  corda, bussola, tutaNeve, tutaIgnifuga, zattera, parafulmine,
  // trasporti
  biglietto,
  // mosse
  mt,
  // cattura (vie della vittoria: Maestro Pokémon)
  pokeball,
  // abilità (abilita.md): vale una "Nuova abilità"
  anima,
  // fortuna: ritira un dado dopo un fallimento
  quadrifoglio,
}

enum ItemCategory { esplorazione, battaglia, zona }

extension ItemCategoryX on ItemCategory {
  String get label => switch (this) {
        ItemCategory.esplorazione => 'Esplorazione',
        ItemCategory.battaglia => 'Battaglia',
        ItemCategory.zona => 'Protezioni di zona',
      };
}

class ItemDef {
  final ItemId id;
  final String name;
  final String tableDescription;
  final String tableUsage; // dove/come si usa
  final String? liveDescription; // testo dal vivo, se diverso da quello del tavolo
  final String? liveUsage;
  final List<Color> colors;
  final ItemCategory category;
  final int price; // monete all'emporio
  final IconData icon; // usata se manca lo sprite in assets/images/items/
  final bool tableOnly; // ha senso solo al tavolo (es. Biglietto: dal vivo non ci sono collegamenti)
  final int rarity; // 3 comune, 2 non comune, 1 raro (peso nei premi casuali)
  final String? zone; // protezione di bioma: zona che protegge
  final bool buyable; // in vendita all'emporio
  final bool random; // può uscire nei premi casuali (Cerca, Scavo, PvP, selvatici, eventi, leggendario, Fortuna)
  final bool tradable; // si può offrire o chiedere con "Scambia"
  final int? maxInBag; // quante se ne possono avere al massimo in borsa (null = nessun limite)
  const ItemDef(
    this.id,
    this.name,
    this.tableDescription,
    this.tableUsage,
    this.colors, {
    this.liveDescription,
    this.liveUsage,
    this.category = ItemCategory.esplorazione,
    this.price = 3,
    this.icon = Icons.inventory_2,
    this.tableOnly = false,
    this.rarity = 2,
    this.zone,
    this.buyable = true,
    this.random = true,
    this.tradable = true,
    this.maxInBag,
  });

  /// Testi della modalità corrente (il Master può cambiarla a partita in corso).
  String get description => kTableMode ? tableDescription : liveDescription ?? tableDescription;
  String get usage => kTableMode ? tableUsage : liveUsage ?? tableUsage;

  String get key => id.name;

  /// Sprite in assets/images/items/. Gli strumenti rinominati in pilot-2.md 4.4 (i cristalli e il Fiore della rinascita)
  /// usano l'icona provvisoria sul loro colore finché non arrivano le nuove immagini.
  String get asset => 'assets/images/items/$key.png';
  bool get hasArt => !_newArtPending.contains(id);

  /// Quando si usa (riga sotto il nome nella Borsa, pilot-2.md 4.4).
  String get when => switch (id) {
        ItemId.caramella || ItemId.guanto || ItemId.amuleto => 'Prima di una lotta',
        ItemId.pokeball => 'In lotta, contro un selvatico',
        ItemId.pozione || ItemId.superPozione || ItemId.elisir || ItemId.antidoto => 'In lotta o fuori',
        ItemId.repellente || ItemId.fune => 'Fuori dalla lotta, in lotta, in una Trappola',
        ItemId.revitalizzante => 'Dopo una sconfitta',
        ItemId.quadrifoglio => 'Dopo un tiro fallito',
        ItemId.trappola || ItemId.allarme => 'Fuori dalla lotta (si piazza)',
        _ => 'Fuori dalla lotta',
      };
}

// Le nuove immagini (dicembre 2026): Cristallo di fumo, del potere, del richiamo, risonatore, Fiore della rinascita,
// Pozione di cura, Trappola, Prisma; poi Cristallo dell'energia, del vigore, di guardia, Pozione di cura maggiore,
// Fiore purificante, MT, Anima Zenit; poi Lente, Cristallo cercatore, Allarme, Cristallo del cielo, Passo felpato,
// Cristallo del tempo, Chiave, Bussola, Biglietto. Qui gli strumenti che aspettano ancora la loro.
const Set<ItemId> _newArtPending = {};

// ---- Regole numeriche (modificale qui) -------------------------------------
const int kRepellentMinutes = 10; // durata del Cristallo di fumo
const int kTrapPenaltyMinutes = 5; // tempo perso se cadi in una Trappola
const int kKoMinutes = 5; // tempo di recupero dopo una sconfitta
const int kFleeBlockMinutes = 10; // dopo una fuga le due squadre non possono scontrarsi
const int kPotionHeal = 8; // PS curati dalla Pozione di cura
const int kCandyBonus = 4; // bonus al dado del Cristallo del potere
const double kTrapRadiusMeters = 30; // raggio di attivazione della Trappola

// ---- Economia e borsa -------------------------------------------------------
const int kBagLimit = 12; // oggetti massimi in borsa (somma delle quantità)
const int kStartingCoins = 5;
const int kCoinsPvpWin = 3; // vittoria contro un altro giocatore
const double kPvpCoinShare = 0.25; // ...e prendi il 25% delle monete dell'avversario (per difetto)...
const int kPvpCoinMax = 5; // ...al massimo 5
const int kCoinsGymWin = 5; // prima vittoria contro un capopalestra
const int kCoinsLegendary = 10;
const int kCoinsDeclare = 2; // dichiarare un indizio
const int kCoinsWild = 2; // vittoria contro un Pokémon selvatico (settore selvaggio)
const double kLeaveClueItemChance = 0.3; // indizio non tuo lasciato dov'era: tentativo gratis di uno strumento
const double kSearchItemChance = 0.15; // "Cerca" senza indizi: probabilità di trovare uno strumento
const double kPvpDropChance = 0.4; // vittoria PvP: probabilità di uno strumento

// ---- Nuovi effetti ---------------------------------------------------------------
const int kEnergyElixir = 5; // Cristallo dell’energia
const int kSuperPotionHeal = 15; // Pozione di cura maggiore
const int kGloveDamage = 2; // Cristallo del vigore
const double kSensorRadiusMeters = 50; // Cristallo cercatore dal vivo
const double kLensRadiusMeters = 50; // Lente di ricerca dal vivo
// pilot-2.md 8: la Lente di ricerca dà anche +3 Percezione per 2 giri (al tavolo)
const int kLensPerception = 3;
const int kLensRounds = 2;
// pilot-2.md 8: entrando in un settore trovi qualcosa con probabilità Percezione × 2% (i tuoi indizi a metà)
const double kPassiveFindPerPoint = 0.02;
// pilot-2.md 4.1: uno strumento lasciato in un settore si trova al 50% con Cerca (prima del tiro normale)
const double kDroppedFindChance = 0.5;
const int kLensMinutes = 20; // quanto vecchie possono essere le tracce (dal vivo)
const int kStealthMinutes = 5; // Piuma del silenzio dal vivo
const int kStealthRounds = 1; // Piuma del silenzio al tavolo (fino a fine giro)
const int kShieldRounds = 2; // protezione di zona: giro corrente + il successivo
const int kWeatherLookahead = 2; // Cristallo del cielo: giri guardati in avanti

// Al tavolo le durate sono in GIRI (un giro = tutti i giocatori hanno giocato)
const int kRepellentRounds = 2;
const int kKoRounds = 1;
const int kFleeBlockRounds = 2;

/// Dotazione iniziale: ogni giocatore parte con tutti gli strumenti.
const Map<ItemId, int> kStartingInventory = {
  ItemId.repellente: 2, // Cristallo di fumo (fa anche da Fune di fuga)
  ItemId.caramella: 1,
  ItemId.trappola: 1,
  ItemId.pozione: 1,
  ItemId.calmanella: 1,
  ItemId.revitalizzante: 1,
  ItemId.radar: 1,
  ItemId.pokeball: kStartingPokeballs,
};

const int kStartingPokeballs = 3; // Prisma nella dotazione iniziale (e a ogni nuova partita chi ne ha meno arriva a 3)
/// Cattura (pilot-2.md 3.3): la difficoltà è uguale ai PS attuali del selvatico (a vita piena 20, a 3 PS serve 3).
/// Il Prisma si lancia in qualsiasi momento della lotta; un selvatico a 0 PS non si cattura più.
int catchCd(Map? wild) => ((wild?['current_hp'] as num?)?.toInt() ?? 20).clamp(1, 20);

/// Assortimento base di ogni emporio locale (più la protezione del suo bioma).
const List<ItemId> kBasicStock = [ItemId.pozione, ItemId.repellente, ItemId.antidoto, ItemId.elisir, ItemId.sensore, ItemId.pokeball];

/// Protezione venduta nell'emporio di ogni zona (hub e campi non hanno eventi dannosi).
const Map<String, ItemId> kZoneShield = {
  'canyon': ItemId.corda,
  'giungla': ItemId.bussola,
  'neve': ItemId.tutaNeve,
  'vulcano': ItemId.tutaIgnifuga,
  'isola': ItemId.zattera,
  'colline': ItemId.parafulmine,
};

const List<ItemDef> kItems = [
  ItemDef(
    ItemId.repellente,
    'Cristallo di fumo',
    'Fuori dalla lotta: per $kRepellentRounds giri sei nascosto al Cristallo risonatore e nessuno ti può sfidare. '
        'In lotta o dentro una Trappola: fuggi subito (la lotta finisce e per un po’ non potete riaffrontarvi). '
        'Quando qualcuno ti nota entrando in un settore: fuggi in un altro settore della zona (nessuno vede dove). '
        'Si consuma in ogni caso.',
    'Si usa dalla Borsa (per nasconderti), in lotta (Fuggi), in una Trappola o quando ti notano.',
    [Color(0xFF74788C), Color(0xFFC6C9D9)],
    liveDescription: 'Fuori dalla lotta: per $kRepellentMinutes minuti sei nascosto e nessuno ti può sfidare. In lotta o '
        'dentro una Trappola: fuggi subito. Si consuma in ogni caso.',
    liveUsage: 'Si usa dalla Borsa (per nasconderti), in lotta (Fuggi) o in una Trappola.',
    price: 4, icon: Icons.cloud, rarity: 2,
  ),
  ItemDef(
    ItemId.caramella,
    'Cristallo del potere',
    'I tiri di un solo giocatore e per un solo scontro saranno aumentati di $kCandyBonus. '
        "L'utilizzo deve essere dichiarato prima dello scontro.",
    'Si usa in battaglia, prima del primo turno.',
    [Color(0xFFB8391E), Color(0xFFF2AC9D)],
    category: ItemCategory.battaglia, price: 4, icon: Icons.cake, rarity: 2,
  ),
  // Fune di fuga: unita al Cristallo di fumo (pilot-2.md 4.4). La chiave resta per le borse vecchie, che la leggono
  // come Cristallo di fumo (ItemService.readInventory); non si compra, non si trova e non si scambia.
  ItemDef(
    ItemId.fune,
    'Cristallo di fumo',
    'Vedi Cristallo di fumo.',
    'Vedi Cristallo di fumo.',
    [Color(0xFF74788C), Color(0xFFC6C9D9)],
    icon: Icons.cloud, buyable: false, random: false, tradable: false,
  ),
  ItemDef(
    ItemId.trappola,
    'Trappola',
    'Posizionala nel tuo settore. Il primo party avversario che entrerà nel settore dovrà usare '
        'un Cristallo di fumo o perderà 2 azioni (prima quelle della fase, poi della prossima).',
    'Si usa dalla borsa: la trappola viene piazzata nel settore in cui ti trovi.',
    [Color(0xFFB87334), Color(0xFFF2C69D)],
    liveDescription: 'Posizionala dove preferisci. Il primo party avversario che si avvicinerà alla zona dovrà usare '
        'un Cristallo di fumo o perderà $kTrapPenaltyMinutes minuti.',
    liveUsage: 'Si usa dallo zaino: la trappola viene piazzata nella tua posizione.',
    price: 3, icon: Icons.warning_amber, rarity: 3,
  ),
  ItemDef(
    ItemId.pozione,
    'Pozione di cura',
    'Il Pokémon bersaglio recupera $kPotionHeal punti vita. Se usata durante uno scontro, '
        "l'utilizzo richiede un turno.",
    'Si usa dalla borsa o in battaglia (richiede un turno).',
    [Color(0xFF36B88E), Color(0xFF9DF2D7)],
    category: ItemCategory.battaglia, price: 3, icon: Icons.local_pharmacy, rarity: 3,
  ),
  ItemDef(
    ItemId.calmanella,
    'Cristallo del richiamo',
    'Utilizzando il Cristallo del richiamo, rivelerai la tua zona e il tuo settore agli altri giocatori.',
    'Si usa dallo zaino.',
    [Color(0xFFB8811C), Color(0xFFF2D59D)],
    liveDescription: 'Utilizzando il Cristallo del richiamo, rivelerai la tua posizione attuale agli altri giocatori.',
    price: 2, icon: Icons.notifications, rarity: 3,
  ),
  ItemDef(
    ItemId.revitalizzante,
    'Fiore della rinascita',
    'Dopo una sconfitta annulla la fase da fermo e il rifugio: torni nel settore dove hai lottato, hai di nuovo le tue '
        'azioni e il Pokémon riparte pieno. Lo puoi usare subito dal popup della sconfitta.',
    'Si usa dallo zaino, quando il tuo Pokémon è esausto.',
    [Color(0xFFB84239), Color(0xFFF2A39D)],
    liveDescription: 'Il tuo Pokémon sconfitto recupera subito tutti i punti vita: non perdi i $kKoMinutes minuti di recupero.',
    category: ItemCategory.battaglia, price: 5, icon: Icons.favorite, rarity: 2,
  ),
  ItemDef(
    ItemId.radar,
    'Cristallo risonatore',
    'Ti viene fornita la zona e il settore in cui si trovano tutti gli altri party.',
    'Si usa dallo zaino.',
    [Color(0xFF347EB8), Color(0xFF9DCDF2)],
    liveDescription: 'Ti viene fornita la posizione attuale di tutti gli altri party.',
    price: 5, icon: Icons.radar, rarity: 2,
  ),

  // ---- Esplorazione --------------------------------------------------------
  ItemDef(
    ItemId.lente,
    'Lente di ricerca',
    'Analizza le tracce lasciate nei settori: mostra quali zone sono già state battute di recente e '
        'dove si stanno dirigendo i giocatori passati dal tuo settore. E per 2 giri hai +3 Percezione.',
    'Si usa dalla borsa.',
    [Color(0xFFB8853C), Color(0xFFF2D09D)],
    liveDescription: 'Analizza le tracce lasciate qui intorno: mostra chi ha cercato indizi nelle vicinanze di recente.',
    price: 4,
    icon: Icons.search,
    rarity: 2,
  ),
  ItemDef(
    ItemId.sensore,
    'Cristallo cercatore',
    'Ti dice quanti indizi nascosti ci sono nel tuo settore (esclusi i tuoi).',
    'Si usa dalla borsa, al massimo "zone in gioco − 3" volte a partita (almeno 1).',
    [Color(0xFF5F49B8), Color(0xFFAE9DF2)],
    liveDescription: 'Ti dice quanti indizi nascosti ci sono entro ${kSensorRadiusMeters ~/ 1} metri da te (esclusi i tuoi).',
    price: 6, // raddoppiato dopo il pilot (vie-della-vittoria.md 8)
    icon: Icons.sensors,
    rarity: 3,
  ),
  ItemDef(
    ItemId.allarme,
    'Campanella',
    'Si piazza come una Trappola, ma non blocca nessuno: ti avvisa in segreto quando un altro party entra nel settore.',
    'Si usa dalla borsa: viene piazzato dove ti trovi.',
    [Color(0xFFAE49B8), Color(0xFFEB9DF2)],
    liveDescription: 'Si piazza come una Trappola, ma non blocca nessuno: ti avvisa in segreto quando un altro party si avvicina.',
    price: 3,
    icon: Icons.notifications_active,
    rarity: 3,
  ),
  ItemDef(
    ItemId.meteo,
    'Cristallo del cielo',
    'Mostra gli eventi di zona previsti nei prossimi $kWeatherLookahead giri.',
    'Si usa dalla borsa.',
    [Color(0xFF4094B8), Color(0xFF9DD9F2)],
    price: 4,
    icon: Icons.thunderstorm,
    rarity: 2,
  ),
  ItemDef(
    ItemId.passoFelpato,
    'Piuma del silenzio',
    'Fino a fine ${kTableTurns ? 'giro' : 'fase'} ignori Trappole e Campanelle, non lasci tracce e sei invisibile al Cristallo risonatore.',
    'Si usa dalla borsa.',
    [Color(0xFF4951B8), Color(0xFF9DA3F2)],
    liveDescription: 'Per $kStealthMinutes minuti ignori Trappole e Campanelle, non lasci tracce e sei invisibile al Cristallo risonatore.',
    price: 5,
    icon: Icons.do_not_step,
    rarity: 1,
  ),
  ItemDef(
    ItemId.clessidra,
    'Cristallo del tempo',
    'Puoi agire subito, anche se hai appena agito o se è la stessa azione di prima '
        '(una volta).',
    'Si usa dalla borsa.',
    [Color(0xFF7D49B8), Color(0xFFC59DF2)],
    liveDescription: 'Azzera subito le attese: puoi cercare indizi, comprare e agire senza aspettare '
        '(anche dopo bufera ed eruzione).',
    liveUsage: 'Si usa dalla borsa, quando sei in attesa.',
    price: 6,
    icon: Icons.hourglass_bottom,
    rarity: 1,
  ),
  ItemDef(
    ItemId.chiave,
    'Chiave',
    'Sblocca per sempre un settore chiuso da una frana o dalla marea nella zona in cui ti trovi.',
    'Si usa dalla borsa, nella zona con il settore bloccato.',
    [Color(0xFF4994B8), Color(0xFF9DD7F2)],
    price: 5,
    icon: Icons.vpn_key,
    rarity: 1,
  ),

  // ---- Battaglia -------------------------------------------------------------
  ItemDef(
    ItemId.pokeball,
    'Prisma',
    'Cattura un Pokémon selvatico, in qualsiasi momento della lotta: serve un d20 pari o superiore ai suoi PS '
        '(a vita piena 20, a 3 PS basta 3). Al tavolo tiri il d20 e un altro giocatore approva. Se fallisce il Prisma è '
        'perso e il selvatico agisce. Catturandolo ottieni subito un’abilità della sua famiglia.',
    'Si lancia in lotta contro un selvatico. Il leggendario non si cattura.',
    [Color(0xFF3C4FB8), Color(0xFF9DABF2)],
    category: ItemCategory.battaglia,
    price: 2,
    icon: Icons.catching_pokemon,
    rarity: 3,
    random: false,
  ),
  ItemDef(
    ItemId.elisir,
    'Cristallo dell’energia',
    'Il Pokémon recupera $kEnergyElixir energie (le energie restano tra uno scontro e l\'altro). '
        'In battaglia richiede un turno.',
    'Si usa dalla borsa o in battaglia (richiede un turno).',
    [Color(0xFFB89645), Color(0xFFF2DA9D)],
    category: ItemCategory.battaglia,
    price: 4,
    icon: Icons.bolt,
    rarity: 3,
  ),
  ItemDef(
    ItemId.superPozione,
    'Pozione di cura maggiore',
    'Il Pokémon recupera $kSuperPotionHeal punti vita. In battaglia richiede un turno.',
    'Si usa dalla borsa o in battaglia (richiede un turno). Si compra al Mercato centrale della Gilda.',
    [Color(0xFF2FB881), Color(0xFF9DF2D0)],
    category: ItemCategory.battaglia,
    price: 7,
    icon: Icons.science,
    rarity: 2,
  ),
  ItemDef(
    ItemId.antidoto,
    'Fiore purificante',
    'Rimuove subito i danni nel tempo e gli altri status alterati (rallentamenti, malus) del tuo Pokémon. '
        'Gli status restano tra uno scontro e l\'altro finché non finiscono. In battaglia richiede un turno.',
    'Si usa dalla borsa o in battaglia (richiede un turno).',
    [Color(0xFF49B4B8), Color(0xFF9DEFF2)],
    category: ItemCategory.battaglia,
    price: 3,
    icon: Icons.healing,
    rarity: 3,
  ),
  ItemDef(
    ItemId.amuleto,
    'Cristallo di guardia',
    'Blocca il primo status alterato che subirai nello scontro. Va dichiarato prima del primo turno.',
    'Si usa in battaglia, prima del primo turno.',
    [Color(0xFF4985B8), Color(0xFF9DCBF2)],
    category: ItemCategory.battaglia,
    price: 5,
    icon: Icons.verified_user,
    rarity: 2,
  ),
  ItemDef(
    ItemId.guanto,
    'Cristallo del vigore',
    '+$kGloveDamage al danno di ogni tuo attacco andato a segno, per un solo scontro. '
        'Va dichiarato prima del primo turno.',
    'Si usa in battaglia, prima del primo turno.',
    [Color(0xFFB81D40), Color(0xFFF29DB1)],
    category: ItemCategory.battaglia,
    price: 5,
    icon: Icons.sports_mma,
    rarity: 2,
  ),

  // ---- Protezioni di bioma (emporio locale) -----------------------------------
  ItemDef(
    ItemId.biglietto,
    'Biglietto',
    'Ti permette di raggiungere una zona NON collegata alla tua (es. dalla Regione innevata all\'Isola dei relitti). '
        'Parti dal settore di passaggio della tua zona e arrivi in quello della zona scelta; il costo in azioni è '
        'quello normale dello spostamento. Il ritorno alla zona di partenza è gratis finché resti nella zona '
        'd\'arrivo. Si compra in ogni emporio (settori cittadini).',
    'Si usa spostandoti: dalla mappa scegli una zona non collegata (pulsante colorato con "Biglietto").',
    [Color(0xFFB84844), Color(0xFFF2A09D)],
    price: 5,
    icon: Icons.train,
    tableOnly: true,
    rarity: 2,
  ),
  ItemDef(
    ItemId.corda,
    'Corda da scalata',
    'Per $kShieldRounds giri ignori gli effetti dell’evento in corso a Rocca D’Ocra (costo di ingresso, settori bloccati).',
    'Si usa dalla borsa. Si compra nell’emporio di Rocca D’Ocra.',
    [Color(0xFFA9795A), Color(0xFFDDB596)],
    category: ItemCategory.zona,
    price: 4,
    icon: Icons.terrain,
    zone: 'canyon',
  ),
  ItemDef(
    ItemId.bussola,
    'Bussola',
    'Per $kShieldRounds giri ignori la nebbia della Giungla: il tuo Cristallo risonatore vede anche chi è nascosto là.',
    'Si usa dalla borsa. Si compra nell’emporio della Giungla.',
    [Color(0xFF21B823), Color(0xFF9DF29F)],
    category: ItemCategory.zona,
    price: 4,
    icon: Icons.explore,
    zone: 'giungla',
  ),
  ItemDef(
    ItemId.tutaNeve,
    'Tuta da neve',
    'Per $kShieldRounds giri ignori la bufera nella Regione innevata (nessun costo extra per entrare).',
    'Si usa dalla borsa. Si compra nell’emporio della Regione innevata.',
    [Color(0xFF6FB6D9), Color(0xFFBFE4F5)],
    category: ItemCategory.zona,
    price: 4,
    icon: Icons.ac_unit,
    zone: 'neve',
  ),
  ItemDef(
    ItemId.tutaIgnifuga,
    'Tuta ignifuga',
    'Per $kShieldRounds giri ignori l’eruzione del Vulcano: niente costo extra, azioni perse o bonus Fuoco.',
    'Si usa dalla borsa. Si compra nell’emporio del Vulcano.',
    [Color(0xFFE0603A), Color(0xFFF5A783)],
    category: ItemCategory.zona,
    price: 4,
    icon: Icons.local_fire_department,
    zone: 'vulcano',
  ),
  ItemDef(
    ItemId.zattera,
    'Zattera',
    'Per $kShieldRounds giri ignori l’alta marea all’Isola dei relitti: puoi entrare anche nei settori sommersi.',
    'Si usa dalla borsa. Si compra nell’emporio dell’Isola.',
    [Color(0xFF3C8FC9), Color(0xFF8FC8EC)],
    category: ItemCategory.zona,
    price: 4,
    icon: Icons.sailing,
    zone: 'isola',
  ),
  ItemDef(
    ItemId.parafulmine,
    'Parafulmine',
    'Per $kShieldRounds giri ignori la tempesta sulle Colline ventose: niente bonus di tipo negli scontri in zona.',
    'Si usa dalla borsa. Si compra nell’emporio delle Colline.',
    [Color(0xFFE0C23A), Color(0xFFF5E48A)],
    category: ItemCategory.zona,
    price: 4,
    icon: Icons.flash_on,
    zone: 'colline',
  ),

  // ---- Pergamena ------------------------------------------------------------------------
  // Solo come premio della prima vittoria su un capopalestra: niente prezzo, non esce nei premi casuali,
  // non si scambia, al massimo 1 in borsa. Sprite in assets/images/items/mt.png (la pergamena).
  ItemDef(
    ItemId.mt,
    'Pergamena',
    'Sovrascrivi una delle 2 mosse del tuo Pokémon e creane una nuova, di qualsiasi tipo, con le stesse regole della '
        'creazione (danno ed energia). Si consuma solo quando salvi la nuova mossa. Si ottiene solo battendo un '
        'capopalestra per la prima volta; non si compra e non si scambia (massimo 1 in borsa).',
    'Si usa dalla borsa, fuori dalla lotta: costa 1 azione.',
    [Color(0xFFB88849), Color(0xFFF2CE9D)],
    liveUsage: 'Si usa dalla borsa, fuori dalla lotta: poi aspetti 1 minuto.',
    category: ItemCategory.battaglia,
    price: 0,
    icon: Icons.album,
    rarity: 1,
    buyable: false,
    random: false,
    tradable: false,
    maxInBag: 1,
  ),

  // ---- Quadrifoglio ---------------------------------------------------------------
  // Non si compra, non esce nei premi casuali e non si scambia: si trova solo cercando indizi e tracce.
  ItemDef(
    ItemId.quadrifoglio,
    'Quadrifoglio',
    'Porta fortuna: ritiri un dado dopo un fallimento. In lotta, se il dado del tuo attacco esce sotto il $kCloverBelow, '
        'la app ti chiede se usarlo e tira di nuovo. Fuori dalla lotta, quando una prova al tavolo (locali, azioni di '
        'settore, Prisma) non riesce, puoi ritirare il d20 e chi approva giudica il nuovo tiro. Si trova solo cercando '
        'indizi e tracce ($kCloverFindPct%). Non si compra e non si scambia.',
    'Si usa da solo: te lo propone la app dopo un tiro fallito. Si consuma.',
    [Color(0xFF3F9A5B), Color(0xFF9BD8A6)],
    liveDescription: 'Porta fortuna: ritiri un dado dopo un fallimento. In lotta, se il dado del tuo attacco esce '
        'sotto il $kCloverBelow, la app ti chiede se usarlo e tira di nuovo. Si trova solo cercando indizi '
        '($kCloverFindPct%). Non si compra e non si scambia.',
    category: ItemCategory.battaglia,
    price: 0,
    icon: Icons.spa,
    rarity: 1,
    buyable: false,
    random: false,
    tradable: false,
  ),

  // ---- Anima Zenit ----------------------------------------------------------------
  // Un frammento di cristallo di richiamo che ha assorbito lo spirito di un Pokémon. Come la Pergamena: niente prezzo, non
  // esce nei premi casuali, non si scambia, al massimo 1 in borsa. Sprite: assets/images/items/anima.png.
  ItemDef(
    ItemId.anima,
    'Anima Zenit',
    'Un frammento di cristallo che ha assorbito lo spirito di un Pokémon. Vale come una "Nuova abilità": scegli tra '
        'le carte delle tue famiglie. Si trova di rado cercando o scavando nei settori impervi '
        '($kAnimaSearchPct%) e vincendo in PvP contro un giocatore di livello più alto ($kAnimaPvpPct%). Non si compra e '
        'non si scambia (massimo 1 in borsa).',
    'Si usa dalla borsa, fuori dalla lotta: costa 1 azione. Inutile con il kit completo.',
    [Color(0xFF7049B8), Color(0xFFBB9DF2)],
    liveDescription: 'Un frammento di cristallo che ha assorbito lo spirito di un Pokémon. Vale come una "Nuova '
        'abilità". Si ottiene vincendo in PvP contro un giocatore di livello più alto ($kAnimaPvpPct%). Non si compra e '
        'non si scambia (massimo 1 in borsa).',
    liveUsage: 'Si usa dalla borsa, fuori dalla lotta: poi aspetti 1 minuto. Inutile con il kit completo.',
    category: ItemCategory.battaglia,
    price: 0,
    icon: Icons.blur_circular,
    rarity: 1,
    buyable: false,
    random: false,
    tradable: false,
    maxInBag: 1,
  ),
];

/// Anima Zenit: probabilità di trovarla (Cerca e Scavo nei settori impervi, solo al tavolo; vittoria in PvP contro
/// un giocatore di livello più alto).
const double kAnimaSearchChance = 0.05;

// ---- Quadrifoglio ------------------------------------------------------------------
const int kCloverBelow = 10; // in battaglia: se il dado dell'attacco esce sotto il 10 puoi ritirarlo
const double kCloverFindChance = 0.08; // probabilità di trovarlo con Cerca (senza indizi) e con Cerca tracce
const int kCloverFindPct = 8;
const double kAnimaPvpChance = 0.25;
const int kAnimaSearchPct = 5;
const int kAnimaPvpPct = 25;

ItemDef itemDef(ItemId id) => kItems.firstWhere((i) => i.id == id);

/// L'[ItemId] con chiave [key] (null se non esiste).
ItemId? itemIdOf(String key) => ItemId.values.asNameMap()[key];
