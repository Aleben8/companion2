/// Consiglio della Gilda (consiglio-gilda.md, 25 dicembre): a ogni alba, dopo la Gazzetta, il tavolo vota **una cosa
/// sola che vale per tutti** fino all'alba dopo. Si vota con un tocco, senza azioni né monete, senza tempo: il voto si
/// chiude quando hanno votato tutti (o lo chiude qualcuno dopo che ha votato almeno la metà, o all'alba dopo).
/// Alla fine si vede chi ha votato cosa. Regole pure, senza Firestore.
///
/// Dati: `Party/{codice}/council/{giorno}` -> { day, options: [{key, zone?}], voters: [uid], votes: {uid: indice},
/// closed, winner: indice? }; `state.councilEffect` -> {key, zone?, day, used: [uid]} (l'effetto vinto, fino all'alba).
library;

import 'dart:math';

import 'phases.dart';

// ---- Valori (da tarare) ---------------------------------------------------------
const int kCouncilMinPlayers = 3; // con meno giocatori il Consiglio non si apre
const int kCouncilHeal = 3; // Guaritori in viaggio: PS a ogni nuova fase
const int kCouncilMarketDiscount = 1; // Giorno di mercato: monete in meno (prezzo minimo 1)
const int kCouncilRoadCost = 1; // Strade sgombre: il primo cambio di regione costa 1 azione
const int kCouncilArenaCoins = 3; // Arena: monete in più a chi batte un altro giocatore nella regione
const int kCouncilCatchBonus = 3; // Caccia aperta: + al lancio del Prisma
const int kCouncilRollCallPhase = 1; // Appello generale: nel pomeriggio (indice di kPhaseNames)

class Council {
  static const guaritori = 'guaritori',
      mercato = 'mercato',
      strade = 'strade',
      tregua = 'tregua',
      arena = 'arena',
      appello = 'appello',
      caccia = 'caccia';
}

class CouncilDef {
  final String key, group, title, text;
  final bool zone; // la app estrae una regione in gioco ({regione} nel titolo)
  const CouncilDef(this.key, this.group, this.title, this.text, {this.zone = false});
}

/// Le proposte in gioco, per gruppo: la app ne estrae una per gruppo.
const List<CouncilDef> kCouncilDefs = [
  CouncilDef(Council.guaritori, 'Aiuti', 'Guaritori in viaggio',
      'A ogni nuova fase tutti recuperano $kCouncilHeal PS, ovunque siano'),
  CouncilDef(Council.mercato, 'Aiuti', 'Giorno di mercato',
      'Negli empori tutto costa $kCouncilMarketDiscount moneta in meno'),
  CouncilDef(Council.strade, 'Viaggi', 'Strade sgombre',
      'Il tuo primo cambio di regione di oggi costa $kCouncilRoadCost azione invece di 2'),
  CouncilDef(Council.tregua, 'Viaggi', 'Tregua a {regione}', 'Oggi nella regione i giocatori non possono sfidarsi',
      zone: true),
  CouncilDef(Council.arena, 'Sfide', 'Arena a {regione}',
      'Chi batte un altro giocatore nella regione vince $kCouncilArenaCoins monete in più',
      zone: true),
  CouncilDef(Council.appello, 'Sfide', 'Appello generale',
      'Nel pomeriggio le spille mostrano in che regione si trova ognuno'),
  CouncilDef(Council.caccia, 'Sfide', 'Caccia aperta',
      'Per catturare un selvatico hai +$kCouncilCatchBonus al lancio del Prisma'),
];

const List<String> kCouncilGroups = ['Aiuti', 'Viaggi', 'Sfide'];

CouncilDef? councilDef(String? key) {
  for (final d in kCouncilDefs) {
    if (d.key == key) return d;
  }
  return null;
}

/// Una proposta: la chiave e, se serve, la regione.
class CouncilOption {
  final String key;
  final String? zone;
  const CouncilOption(this.key, {this.zone});
  Map<String, dynamic> toJson() => {'key': key, if (zone != null) 'zone': zone};
  static CouncilOption? parse(dynamic m) =>
      m is Map && councilDef('${m['key']}') != null ? CouncilOption('${m['key']}', zone: m['zone'] as String?) : null;

  /// "Tregua a Fumaria" ([zoneName]: il nome della regione dall'id).
  String title(String Function(String zone) zoneName) {
    final t = councilDef(key)!.title;
    if (zone == null) return t;
    final n = zoneName(zone!);
    return t.replaceAll('a {regione}', n.toLowerCase().startsWith('a') ? 'ad $n' : 'a $n').replaceAll('{regione}', n);
  }

  String get text => councilDef(key)!.text;
}

/// Le 3 proposte dell'alba: una per gruppo, mai quella vinta ieri ([yesterday]). Tregua e Arena preferiscono le
/// regioni più visitate ieri ([entries], gli ingressi del Traffico), senza dire perché.
List<CouncilOption> pickCouncil({
  required List<String> zonesInPlay,
  Map<String, int> entries = const {},
  String? yesterday,
  Set<String> exclude = const {}, // proposte fuori da questa partita (posizioni visibili: l'Appello)
  Random? rnd,
}) {
  final r = rnd ?? Random();
  final zones = zonesInPlay.toSet().toList();
  String? busyZone() {
    if (zones.isEmpty) return null;
    final top = [for (final z in zones) entries[z] ?? 0].fold<int>(0, max);
    final best = top > 0 ? [for (final z in zones) if ((entries[z] ?? 0) == top) z] : zones;
    return best[r.nextInt(best.length)];
  }

  final out = <CouncilOption>[];
  for (final g in kCouncilGroups) {
    final pool = [
      for (final d in kCouncilDefs)
        if (d.group == g && d.key != yesterday && !exclude.contains(d.key) && !(d.zone && zones.isEmpty)) d
    ];
    if (pool.isEmpty) continue;
    final d = pool[r.nextInt(pool.length)];
    out.add(CouncilOption(d.key, zone: d.zone ? busyZone() : null));
  }
  return out;
}

/// Chi vince: la proposta con più voti; a pari merito la app estrae tra le prime. Null se non ha votato nessuno.
/// [votes]: uid -> indice della proposta.
int? councilWinner(Map votes, int options, {Random? rnd}) {
  final count = List<int>.filled(options, 0);
  for (final v in votes.values) {
    if (v is num && v >= 0 && v < options) count[v.toInt()]++;
  }
  final top = count.fold<int>(0, max);
  if (top == 0) return null;
  final best = [for (var i = 0; i < options; i++) if (count[i] == top) i];
  return best[(rnd ?? Random()).nextInt(best.length)];
}

/// Si può chiudere a mano: ha votato almeno la metà di chi può votare.
bool councilCanClose(Map votes, int voters) => voters > 0 && votes.length * 2 >= voters;

/// Hanno votato tutti: il voto si chiude da solo.
bool councilAllVoted(Map votes, List voters) => voters.isNotEmpty && voters.every((u) => votes.containsKey('$u'));

/// L'effetto del Consiglio in corso (vale fino all'alba dopo), o null.
Map? councilEffect(Map<String, dynamic>? state) {
  final e = state?['councilEffect'];
  if (e is! Map) return null;
  final round = state?['round'];
  final day = dayOf(round is num ? round.toInt() : 1);
  return (e['day'] is num && (e['day'] as num).toInt() == day) ? e : null;
}

/// L'effetto [key] è in corso (e, se [zone] non è null, riguarda quella regione)?
bool councilIs(Map<String, dynamic>? state, String key, {String? zone}) {
  final e = councilEffect(state);
  if (e == null || e['key'] != key) return false;
  return zone == null || e['zone'] == zone;
}

/// Strade sgombre: [uid] ha ancora il cambio di regione scontato di oggi?
bool councilRoadFree(Map<String, dynamic>? state, String? uid) =>
    uid != null && councilIs(state, Council.strade) && !((councilEffect(state)!['used'] as List?) ?? const []).contains(uid);

/// "Sara → Tregua a Fumaria, Luca → Caccia aperta, Giulia —": chi ha votato cosa (pubblico, a voto chiuso).
String councilVoteLine(Map votes, List voters, List<CouncilOption> options, String Function(String) zoneName) => [
      for (final u in voters)
        switch (votes['$u']) {
          num i when i >= 0 && i < options.length => '$u → ${options[i.toInt()].title(zoneName)}',
          _ => '$u —',
        },
    ].join(', ');
