/// La Gazzetta di Zenitia (gazzetta.md): a ogni alba 3 notizie, 2 di colore e 1 utile, da regioni diverse tra quelle in
/// gioco. Le utili sono sempre vere (vengono dai dati della partita); quelle di colore sono storie del mondo e non danno
/// informazioni di gioco. L'edizione completa ([kGazetteFullPrice] monete) aggiunge una seconda notizia utile di tipo
/// diverso. Regole pure, senza Firestore.
///
/// Dati: `Party/{codice}/gazette/{giorno}` -> { day, news: [{kind, zone, text, key?}], extra: {kind, zone, text}?,
/// buyers: [uid] }; `state.zoneEntries` (ingressi per regione nel giorno, si azzera all'alba);
/// `Party/{codice}/chronicle` (lotte e scommesse, per la Cronaca); `Party.gazetteEvent` (lampo della spilla).
library;

import 'dart:math';

const int kGazetteFullPrice = 2; // edizione completa
const int kGazetteColor = 2; // notizie di colore per edizione
const int kGazetteSoon = 4; // un evento "in arrivo": parte entro un giorno (4 fasi)

class GazetteKind {
  static const color = 'colore',
      traffic = 'traffico',
      event = 'evento',
      legendary = 'leggendario',
      dropped = 'smarrito',
      chronicle = 'cronaca';

  /// Le notizie utili (tutte tranne quelle di colore).
  static const useful = [traffic, event, legendary, dropped, chronicle];

  static String label(String k) => switch (k) {
        traffic => 'Traffico',
        event => 'Dal territorio',
        legendary => 'Avvistamenti',
        dropped => 'Oggetti smarriti',
        chronicle => 'Cronaca',
        _ => 'Dal mondo',
      };
}

/// Una notizia: [zone] è la regione (null per la Cronaca), [key] solo per quelle di colore (per non ripeterle).
class GazetteNews {
  final String kind, text;
  final String? zone, key;
  const GazetteNews(this.kind, this.text, {this.zone, this.key});
  Map<String, dynamic> toJson() => {'kind': kind, 'text': text, if (zone != null) 'zone': zone, if (key != null) 'key': key};
  static GazetteNews? parse(dynamic m) =>
      m is Map ? GazetteNews('${m['kind']}', '${m['text']}', zone: m['zone'] as String?, key: m['key'] as String?) : null;
}

/// Notizie di colore per regione (id delle zone). Chiave: "zona:indice".
const Map<String, List<String>> kGazetteColorNews = {
  'hub': [
    'La campana della cattedrale ha suonato da sola. La Gilda: "Stiamo contando i presenti"',
    'Fontana della Spedizione, qualcuno ha lasciato fiori sul quinto posto vuoto',
    'Ritrovata una lanterna dell’anno scorso. Il desiderio era "una lanterna nuova"',
    'Gustaf finisce il gesso: scommesse ferme per ben quattro minuti',
    'Treno in orario. I viaggiatori, impreparati, lo perdono',
  ],
  'neve': [
    'Il ghiaccio del lago ha tremato di nuovo. Al tempio finite le candele',
    'Luci azzurre sui monti: il paese saluta, per sicurezza',
    'Gara dei bambini senza guanti: vince Olmo, che ora non riesce a ritirare il premio',
    'Il forno che non si spegne mai compie gli anni. Nessuno ricorda quanti',
    'Forestiero chiede quando arriva l’estate. Il paese ride fino a sera',
  ],
  'vulcano': [
    'Piccola eruzione all’alba: il paese festeggia, i tetti meno',
    'Record di cenere spazzata. Dieci minuti dopo, di nuovo tutto come prima',
    'Vetraio giura di avere la ricetta della Lente. È il settimo questo mese',
    'Teleferica, cent’anni di cigolii: "Se smette, preoccupatevi"',
    'Uova cotte nelle sorgenti: turista si addormenta alle terme e le trova sode',
  ],
  'giungla': [
    'Guida esperta si perde: "Il sentiero ieri era qui"',
    'Dorme tra le radici dell’Albero e sogna il futuro: "C’era zuppa"',
    'Ramo tagliato senza permesso. Il colpevole si è scusato con l’albero',
    'Miele selvatico, raccolto ottimo. I raccoglitori, gonfi ma felici',
    'Nuovo ponte di corda: regge tutti, tranne chi guarda giù',
  ],
  'canyon': [
    'Forziere morde esploratore. "Non gli avevo chiesto come stava"',
    'Il vento ha ululato tutta la notte. Il re, dicono, voleva solo parlare',
    'Mercante vende al primo prezzo: la famiglia è preoccupata',
    'Quattro nomi sulla roccia: ancora nessuno sa chi abbia retto la scala',
    'Carovana in ritardo di due giorni: stavano contrattando sulla strada',
  ],
  'campi': [
    'Lo spaventapasseri ha cambiato campo. Nessun testimone',
    'La scatola della moneta che non si consuma è chiusa anche quest’anno',
    'Regalo anonimo sulla porta: era firmato',
    'Pecora entra al caseificio e chiede, a modo suo, spiegazioni',
    'Previsioni del fattore: "Pioverà, oppure no". Applausi in piazza',
  ],
  'colline': [
    'Segreto sussurrato sul Picco dei venti: ora lo sanno tutti',
    'Il mulino che gira al contrario ha macinato qualcosa. Nessuno vuole assaggiare',
    'Cappello volato via lunedì è tornato giovedì, da ovest',
    'L’Osservatorio annuncia vento. Il paese ringrazia per la sorpresa',
    'Aquilone più grande dell’anno: il costruttore è atterrato vicino ai campi',
  ],
  'isola': [
    'Avvistata la nave fantasma. Persi in mare undici cappelli',
    'Stella del Sud, il diario di bordo si è sfogliato fino a pagina 40. Poi si è annoiato',
    'Pescatore misura il fondo della laguna: finita la corda, non il fondo',
    'Il fuoco del Faro è ancora acceso. La guardiana: "Come ieri"',
    'Al Polpo Allegro cena di tutto il quartiere. Il polpo, assente, è allegro',
  ],
};

/// "Evento in arrivo": una frase per evento (id dell'evento), con il nome della regione.
const Map<String, String> kGazetteEventText = {
  'hub_mercato': 'A {z} i mercanti montano i banchi: presto si fa mercato',
  'canyon_frana': 'A {z} le rocce scricchiolano: si teme una frana',
  'giungla_nebbia': 'Le guide di {z} fiutano nebbia in arrivo',
  'neve_bufera': 'I vecchi di {z} sentono odore di bufera',
  'vulcano_eruzione': 'A {z} il vulcano brontola più del solito',
  'campi_raccolto': 'A {z} si affilano le falci: il raccolto è vicino',
  'isola_marea': 'A {z} i pescatori tirano in secca le barche: arriva l’alta marea',
  'hub_treno': 'Alla stazione di {z} si prepara un treno straordinario',
  'isola_traghetto': 'Al porto di {z} si scalda il traghetto',
  'colline_tempesta': 'Su {z} si addensano nubi cariche di elettricità',
};

String trafficText(String zoneName) => 'Ieri gran viavai a $zoneName';
String eventText(String defId, String zoneName) =>
    (kGazetteEventText[defId] ?? 'A {z} si aspetta qualcosa di grosso').replaceAll('{z}', zoneName);
String legendaryText(String zoneName, {required bool active}) => active
    ? 'Strane luci a $zoneName: chi è passato giura di aver visto una creatura leggendaria'
    : 'A $zoneName gli animali sono inquieti: si parla di una creatura leggendaria in arrivo';
String droppedText(String zoneName) => 'Smarrito un oggetto a $zoneName. Chi lo trova, se lo tiene';

/// Cronaca: la lotta più notevole di ieri ([upset]: ha vinto chi non era favorito) e, se c'è, chi ha vinto di più alle
/// scommesse.
String chronicleText({required String winner, required String loser, bool upset = false, String? bettor, int bet = 0}) {
  final fight = upset ? '$winner batte il favorito $loser' : '$winner batte $loser';
  return bettor != null && bet > 0 ? '$fight, $bettor vince $bet monete' : fight;
}

/// L'edizione del giorno: la notizia utile (a caso tra le [useful] disponibili, una per tipo) e [kGazetteColor] di colore
/// da regioni diverse, non già uscite ([usedKeys]) e, se si può, diverse da quella della notizia utile. Senza notizie
/// utili ne esce una terza di colore. [extra]: per l'edizione completa una seconda utile di tipo diverso (o null).
({List<GazetteNews> news, GazetteNews? extra}) pickGazette({
  required List<String> zonesInPlay,
  required List<GazetteNews> useful,
  Set<String> usedKeys = const {},
  Random? rnd,
}) {
  final r = rnd ?? Random();
  final pool = [...useful]..shuffle(r);
  final main = pool.isEmpty ? null : pool.first;
  GazetteNews? extra;
  for (final n in pool.skip(1)) {
    if (n.kind != main!.kind) {
      extra = n;
      break;
    }
  }
  final want = kGazetteColor + (main == null ? 1 : 0);
  final zones = [for (final z in zonesInPlay) if (_hasFreshColor(z, usedKeys)) z]..shuffle(r);
  // prima le regioni diverse da quella della notizia utile
  zones.sort((a, b) => (a == main?.zone ? 1 : 0).compareTo(b == main?.zone ? 1 : 0));
  final color = <GazetteNews>[];
  for (final z in zones) {
    if (color.length >= want) break;
    final list = kGazetteColorNews[z]!;
    final fresh = [for (var i = 0; i < list.length; i++) if (!usedKeys.contains('$z:$i')) i];
    final i = fresh[r.nextInt(fresh.length)];
    color.add(GazetteNews(GazetteKind.color, list[i], zone: z, key: '$z:$i'));
  }
  return (news: [if (main != null) main, ...color], extra: extra);
}

bool _hasFreshColor(String zone, Set<String> used) {
  final list = kGazetteColorNews[zone];
  if (list == null) return false;
  for (var i = 0; i < list.length; i++) {
    if (!used.contains('$zone:$i')) return true;
  }
  return false;
}

/// Traffico: la regione con più ingressi ieri (a pari merito una a caso), o null se nessuno si è mosso.
String? busiestZone(Map<String, int> entries, {Random? rnd}) {
  final top = entries.values.fold<int>(0, max);
  if (top <= 0) return null;
  final best = [for (final e in entries.entries) if (e.value == top) e.key];
  return best[(rnd ?? Random()).nextInt(best.length)];
}
