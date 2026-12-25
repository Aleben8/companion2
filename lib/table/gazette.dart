/// La Gazzetta di Zenitia (gazzetta.md, seconda versione): a ogni alba 1 notizia utile ("Dalla Gilda") e 2 di colore
/// ("Voci e curiosità"), da regioni diverse tra quelle in gioco quando si può.
///
/// Le utili sono sempre vere e vengono dai dati della partita: un tipo senza dati veri non esce. Hanno un titolo
/// ([GazetteNews.text]) e una riga piccola che dice cosa farne ([GazetteNews.hint]). Se non c'è nessun altro tipo
/// esce il ripiego "Selvatici", così ogni giorno ha una notizia utile. L'edizione completa ([kGazetteFullPrice]
/// monete) mostra, solo a chi la compra, una seconda notizia utile di tipo diverso; i Selvatici non si vendono e
/// senza una seconda notizia il bottone non c'è. Regole pure, senza Firestore.
///
/// Dati: `Party/{codice}/gazette/{giorno}` -> { day, news: [{kind, zone?, text, hint?, key?}], extra: {...}?,
/// buyers: [uid] } (la prima di `news` è quella utile); `state.zoneEntries` (ingressi da un'altra regione nel giorno,
/// si legge e si azzera all'alba); `Party/{codice}/chronicle` (lotte e scommesse, per la Cronaca);
/// `Party.gazetteEvent` (lampo della spilla).
library;

import 'dart:math';

import '../families.dart';
import 'events.dart';

const int kGazetteFullPrice = 2; // edizione completa
const int kGazetteColor = 2; // notizie di colore per edizione
const int kGazetteSoon = 4; // un evento automatico "in arrivo": parte entro un giorno (4 fasi)

class GazetteKind {
  static const color = 'colore',
      traffic = 'traffico',
      event = 'evento',
      legendary = 'leggendario',
      dropped = 'smarrito',
      chronicle = 'cronaca',
      wild = 'selvatici';

  /// Le notizie utili che si possono vendere con l'edizione completa (i Selvatici sono solo un ripiego).
  static const useful = [traffic, event, legendary, dropped, chronicle];

  static bool isUseful(String k) => k != color;

  static String label(String k) => switch (k) {
        traffic => 'Traffico',
        event => 'Evento in arrivo',
        legendary => 'Avvistamenti',
        dropped => 'Oggetti smarriti',
        chronicle => 'Cronaca',
        wild => 'Selvatici',
        _ => 'Voci',
      };
}

/// Una notizia: [zone] è la regione (null per la Cronaca); [hint] (solo le utili) dice cosa farne; [key] solo per
/// quelle di colore (per non ripeterle).
class GazetteNews {
  final String kind, text;
  final String? zone, key, hint;
  const GazetteNews(this.kind, this.text, {this.zone, this.key, this.hint});
  Map<String, dynamic> toJson() => {
        'kind': kind,
        'text': text,
        if (zone != null) 'zone': zone,
        if (hint != null) 'hint': hint,
        if (key != null) 'key': key,
      };
  static GazetteNews? parse(dynamic m) => m is Map
      ? GazetteNews('${m['kind']}', '${m['text']}',
          zone: m['zone'] as String?, key: m['key'] as String?, hint: m['hint'] as String?)
      : null;
}

/// Notizie di colore per regione (id delle zone). Chiave: "zona:indice". Solo queste: non se ne inventano altre.
const Map<String, List<String>> kGazetteColorNews = {
  'hub': [
    'Barca e carretto si contendono lo stesso ponte. Vince il gatto che ci dormiva sopra',
    'Bambino corriere consegna la lettera giusta alla persona sbagliata: ora si sposano',
    'Cartografo si perde tornando a casa',
  ],
  'neve': [
    'Gara dei bambini senza guanti: vince Olmo, che ora non riesce a ritirare il premio',
    'Il forno del paese compie gli anni. Nessuno ricorda quanti',
    'Forestiero chiede quando arriva l’estate. Il paese ride fino a sera',
  ],
  'vulcano': [
    'Record di cenere spazzata. Dieci minuti dopo, tutto come prima',
    'Teleferica, cent’anni di cigolii: "Se smette, preoccupatevi"',
    'Turista si addormenta alle terme. Le uova che cuoceva, intanto, sono sode',
  ],
  'giungla': [
    'Guida esperta si perde: "Il sentiero ieri era qui"',
    'Miele selvatico, raccolto ottimo. I raccoglitori, gonfi ma felici',
    'Nuovo ponte di corda: regge tutti, tranne chi guarda giù',
  ],
  'canyon': [
    'Mercante vende al primo prezzo: la famiglia è preoccupata',
    'Carovana in ritardo di due giorni: stavano contrattando sulla strada',
    'Venduto un tappeto "quasi volante". Il cliente è quasi soddisfatto',
  ],
  'campi': [
    'Pecora entra al caseificio e chiede, a modo suo, spiegazioni',
    'Regalo anonimo sulla porta: era firmato',
    'Gallo canta a mezzogiorno. "Lavoro in proprio", fa sapere',
  ],
  'colline': [
    'Cappello volato via lunedì è tornato giovedì, da ovest',
    'Aquilone più grande dell’anno: il costruttore è atterrato vicino ai campi',
    'Steso il bucato alle otto. Alle nove era del vicino',
  ],
  'isola': [
    'Pescatore misura il fondo della laguna: finita la corda, non il fondo',
    'Gabbiano ruba il pranzo al cuoco. Tornato per il dolce',
    'Gara di pesca annullata: tutti si erano addormentati',
  ],
};

/// "a Fumaria", "ad Altafronda" ([cap]: a inizio frase).
String toZone(String zoneName, {bool cap = false}) {
  final p = zoneName.toLowerCase().startsWith('a') ? 'ad' : 'a';
  return '${cap ? p[0].toUpperCase() + p.substring(1) : p} $zoneName';
}

String _list(List<String> parts) =>
    parts.length <= 1 ? parts.join() : '${parts.sublist(0, parts.length - 1).join(', ')} e ${parts.last}';

// ---- Le notizie utili ------------------------------------------------------------

GazetteNews trafficNews(String zone, String zoneName) => GazetteNews(
      GazetteKind.traffic,
      'Ieri gran viavai ${toZone(zoneName)}',
      zone: zone,
      hint: 'È la regione più visitata: lì è più facile incontrare qualcuno',
    );

/// Titoli degli eventi in arrivo ({A}: "A Nevalta" a inizio frase, {z}: il nome).
const Map<String, String> kGazetteEventTitle = {
  'hub_mercato': '{A} i mercanti montano i banchi',
  'canyon_frana': '{A} le rocce scricchiolano',
  'giungla_nebbia': 'Le guide di {z} fiutano nebbia in arrivo',
  'neve_bufera': 'I vecchi di {z} sentono odore di bufera',
  'vulcano_eruzione': '{A} il vulcano brontola più del solito',
  'campi_raccolto': '{A} si affilano le falci',
  'isola_marea': '{A} i pescatori tirano in secca le barche',
  'hub_treno': 'Alla stazione di {z} si prepara un treno straordinario',
  'isola_traghetto': 'Al porto di {z} si scalda il traghetto',
  'colline_tempesta': 'Su {z} si addensano nubi cariche di elettricità',
};

/// Cosa farà l'evento, dai suoi effetti veri (la scheda in events.dart).
String eventHint(ZoneEventDef d) {
  final parts = <String>[
    if (d.moveExtra > 0) 'entrare nella regione costerà di più',
    if (d.blockSectors > 0) 'alcuni settori della regione saranno bloccati',
    if (d.actionPenalty > 0) 'chi è lì perderà ${d.actionPenalty == 1 ? 'un’azione' : '${d.actionPenalty} azioni'}',
    if (d.typeBonus.isNotEmpty) 'le mosse ${_list(d.typeBonus.keys.toList())} faranno più danno',
    if (d.hideRadar) 'il Cristallo risonatore non vedrà chi è lì',
    if (d.claimItem) 'chi è lì potrà prendere uno strumento',
    if (d.passage) 'da lì si potrà andare in qualsiasi regione senza Biglietto',
  ];
  return parts.isEmpty ? 'Presto succederà qualcosa nella regione' : 'Presto ${_list(parts)}';
}

GazetteNews eventNews(String defId, String zone, String zoneName) {
  final title = (kGazetteEventTitle[defId] ?? '{A} si aspetta qualcosa di grosso')
      .replaceAll('{A}', toZone(zoneName, cap: true))
      .replaceAll('{z}', zoneName);
  return GazetteNews(GazetteKind.event, title, zone: zone, hint: eventHint(eventDef(defId)));
}

/// Il leggendario: solo se la app l'ha già annunciato ([active]: è già comparso).
GazetteNews legendaryNews(String zone, String zoneName, {required bool active}) => active
    ? GazetteNews(GazetteKind.legendary, 'Strane luci ${toZone(zoneName)}', zone: zone, hint: 'È comparso un leggendario')
    : GazetteNews(GazetteKind.legendary, '${toZone(zoneName, cap: true)} gli animali sono inquieti',
        zone: zone, hint: 'Presto comparirà un leggendario');

GazetteNews droppedNews(String zone, String zoneName) => GazetteNews(
      GazetteKind.dropped,
      'Smarrito un oggetto ${toZone(zoneName)}',
      zone: zone,
      hint: 'Cerca nei settori della regione per trovarlo',
    );

/// Cronaca: la lotta più notevole di ieri ([upset]: ha vinto chi non era favorito), chi ha vinto di più alle
/// scommesse e quante lotte ci sono state ([fights]). Mai il luogo.
GazetteNews chronicleNews(
    {required String winner, required String loser, bool upset = false, String? bettor, int bet = 0, int fights = 1}) {
  final title = upset ? '$winner batte il favorito' : '$winner batte $loser';
  final hint = bettor != null && bet > 0
      ? '$bettor ha vinto $bet monete con le scommesse'
      : upset
          ? 'Ha perso $loser, che era dato per vincente'
          : fights > 1
              ? 'Ieri si sono giocate $fights lotte'
              : 'È stata l’unica lotta di ieri';
  return GazetteNews(GazetteKind.chronicle, title, hint: hint);
}

/// Ripiego "Selvatici": la famiglia più probabile dei selvatici della regione (dalle probabilità di [pickWild]).
GazetteNews wildNews(String zone, String zoneName) {
  final odds = kWildFamilyOdds[zone] ?? const {Fam.comune: 1.0};
  final top = odds.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  return GazetteNews(
    GazetteKind.wild,
    '${toZone(zoneName, cap: true)} si incontrano soprattutto Pokémon della famiglia ${familyDef(top)?.name ?? top}',
    zone: zone,
    hint: 'Utile se vuoi catturarne uno',
  );
}

// ---- L'edizione ------------------------------------------------------------------

/// L'edizione del giorno. Notizia utile: a caso tra le [useful] (una per tipo), evitando il tipo di ieri
/// ([yesterday]) se ce n'è un altro; senza nessuna, il ripiego [wild]. [extra] (edizione completa): una seconda
/// utile di tipo diverso, mai i Selvatici. Di colore: [kGazetteColor], non già uscite ([usedKeys]), da regioni
/// diverse tra loro e da quella della notizia utile quando si può.
({List<GazetteNews> news, GazetteNews? extra}) pickGazette({
  required List<String> zonesInPlay,
  required List<GazetteNews> useful,
  GazetteNews? wild,
  String? yesterday,
  Set<String> usedKeys = const {},
  Random? rnd,
}) {
  final r = rnd ?? Random();
  final pool = [...useful]..shuffle(r);
  final fresh = pool.where((n) => n.kind != yesterday).toList();
  final main = fresh.isNotEmpty ? fresh.first : (pool.isNotEmpty ? pool.first : wild);
  final others = [for (final n in pool) if (main != null && n.kind != main.kind) n];
  final extra = main == null || main.kind == GazetteKind.wild || others.isEmpty ? null : others.first;

  // di colore: tutte quelle non ancora uscite delle regioni in gioco, poi si scelgono regioni diverse
  final cands = <GazetteNews>[
    for (final z in zonesInPlay.toSet())
      for (var i = 0; i < (kGazetteColorNews[z]?.length ?? 0); i++)
        if (!usedKeys.contains('$z:$i')) GazetteNews(GazetteKind.color, kGazetteColorNews[z]![i], zone: z, key: '$z:$i'),
  ]..shuffle(r);
  final color = <GazetteNews>[];
  void take(bool Function(GazetteNews n, Set<String?> seen) ok) {
    for (final n in cands) {
      if (color.length >= kGazetteColor) return;
      if (!color.contains(n) && ok(n, {for (final c in color) c.zone})) color.add(n);
    }
  }

  take((n, seen) => n.zone != main?.zone && !seen.contains(n.zone)); // regioni nuove e diverse dalla utile
  take((n, seen) => !seen.contains(n.zone)); // poi anche la regione della utile
  take((_, __) => true); // poi, se proprio non ce ne sono, anche una regione già usata
  return (news: [if (main != null) main, ...color], extra: extra);
}

/// Traffico: la regione con più ingressi ieri (a pari merito una a caso), o null se nessuno è entrato in una regione.
String? busiestZone(Map<String, int> entries, {Random? rnd}) {
  final top = entries.values.fold<int>(0, max);
  if (top <= 0) return null;
  final best = [for (final e in entries.entries) if (e.value == top) e.key];
  return best[(rnd ?? Random()).nextInt(best.length)];
}
