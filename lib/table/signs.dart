/// Segni nel settore (segni-settore.md): entrando in un settore si può leggere una frase su cosa è successo lì da poco
/// (scompiglio, impronte, voci), con sotto il bottone dell'azione che porta alla risposta.
///
/// Decisioni di Ale (26 dicembre 2026): le proposte del documento come scritte, soglie della Percezione 6 e 10,
/// contano i fatti di un giorno (la fase in corso e le 3 prima), con la prova fallita i locali confermano la lotta.
/// Solo al tavolo, non dal vivo.
library;

/// Fatti che contano: quelli della fase in corso e delle [kSignRounds] - 1 precedenti (un giorno).
const int kSignRounds = 4;

/// Una lotta si nota solo se è stata almeno vivace (rumore-lotte.md).
const int kSignMinNoise = 2;

/// Percezione per notare le impronte chiare (forza 2) e quelle deboli (forza 1). Le evidenti (3) le notano tutti.
const int kSignPerClear = 6;
const int kSignPerFaint = 10;

/// Rumore da cui la lotta è stata "uno scontro violento".
const int kSignViolentNoise = 3;

enum SignKind { scompiglio, impronte, voci }

class SectorSign {
  final SignKind kind;
  final int? strength; // solo per le impronte
  final String factId;
  const SectorSign(this.kind, this.factId, [this.strength]);

  Map<String, dynamic> toMap(String zone, int sector) => {
        'kind': kind.name,
        if (strength != null) 'strength': strength,
        'factId': factId,
        'zone': zone,
        'sector': sector,
      };
}

int _i(dynamic v) => v is num ? v.toInt() : 0;

/// Il fatto del giro [r] conta ancora al giro [round]?
bool signFresh(dynamic r, int round) {
  final n = _i(r);
  return n <= round && n > round - kSignRounds;
}

/// Una lotta (battleMark) che si nota: finita da poco, abbastanza rumorosa, senza [uid] tra chi lottava.
bool fightCounts(Map m, String uid, int round) =>
    signFresh(m['round'], round) &&
    _i(m['noise']) >= kSignMinNoise &&
    !((m['uids'] as List?) ?? const []).contains(uid);

/// Con Percezione [perception] si nota un'impronta di forza [strength]?
bool footprintNoticed(int strength, int perception) => switch (strength) {
      >= 3 => true,
      2 => perception >= kSignPerClear,
      _ => perception >= kSignPerFaint,
    };

/// Il segno per [uid] che entra in [zone]/[sector] al giro [round], o null se non c'è nulla da dire.
/// [traces] e [marks] hanno anche `id` (l'id del documento); [seen] sono i fatti già mostrati a [uid].
SectorSign? pickSectorSign({
  required String uid,
  required String zone,
  required int sector,
  required int round,
  required int perception,
  required List<Map<String, dynamic>> traces,
  required List<Map<String, dynamic>> marks,
  Set<String> seen = const {},
}) {
  bool here(Map m) => m['zone'] == zone && _i(m['sector']) == sector;
  Map<String, dynamic>? latest(Iterable<Map<String, dynamic>> l) =>
      l.isEmpty ? null : l.reduce((a, b) => _i(b['round']) > _i(a['round']) ? b : a);

  final fights = marks.where((m) => m['zone'] == zone && fightCounts(m, uid, round)).toList();
  // 1. scompiglio: una lotta in questo settore
  final mess = latest(fights.where((m) => here(m) && !seen.contains('m:${m['id']}')));
  if (mess != null) return SectorSign(SignKind.scompiglio, 'm:${mess['id']}');
  // 2. impronte: la traccia più forte di un altro giocatore in questo settore (le lotte sono già scompiglio; le
  // tracce vecchie degli indizi mai, altrimenti si scoprirebbe dove sono nascosti)
  Map<String, dynamic>? best;
  for (final t in traces) {
    if (t['old'] == true || t['uid'] == uid || t['kind'] == 'fight' || !here(t)) continue;
    if (!signFresh(t['round'], round) || seen.contains('t:${t['id']}')) continue;
    final s = _i(t['strength']).clamp(1, 3);
    if (!footprintNoticed(s, perception)) continue;
    if (best == null || s > _i(best['strength']).clamp(1, 3)) best = t;
  }
  if (best != null) return SectorSign(SignKind.impronte, 't:${best['id']}', _i(best['strength']).clamp(1, 3));
  // 3. voci: una lotta in un altro settore della stessa regione
  final rumor = latest(fights.where((m) => !here(m) && !seen.contains('v:${m['id']}')));
  if (rumor != null) return SectorSign(SignKind.voci, 'v:${rumor['id']}');
  return null;
}

/// "decise", "leggere", "appena visibili".
String footprintWord(int strength) => switch (strength) { >= 3 => 'decise', 2 => 'leggere', _ => 'appena visibili' };

const Map<String, ({String impronte, String scompiglio, String voci})> kSignTexts = {
  'hub': (
    impronte: 'Impronte {forza} sul selciato bagnato',
    scompiglio: 'Casse rovesciate e una bancarella da rimettere in piedi',
    voci: 'Due mercanti discutono di una battaglia recente',
  ),
  'neve': (
    impronte: 'Impronte {forza} nella neve',
    scompiglio: 'La neve è tutta smossa e il ghiaccio è scheggiato',
    voci: 'Due sacerdoti parlano sottovoce di una battaglia',
  ),
  'vulcano': (
    impronte: 'Impronte {forza} nella cenere',
    scompiglio: 'Pietre annerite e cenere sparsa ovunque',
    voci: 'Due minatori discutono di una battaglia, a voce altissima',
  ),
  'giungla': (
    impronte: 'Impronte {forza} nel fango, tra le felci',
    scompiglio: 'Rami spezzati e foglie strappate',
    voci: 'Qualcuno bisbiglia di una battaglia tra gli alberi',
  ),
  'canyon': (
    impronte: 'Impronte {forza} nella sabbia',
    scompiglio: 'Rocce spaccate e sabbia smossa',
    voci: 'Due carovanieri litigano su chi abbia vinto una battaglia',
  ),
  'campi': (
    impronte: 'Impronte {forza} nella terra dei campi',
    scompiglio: 'Una staccionata abbattuta e il grano schiacciato',
    voci: 'Due contadini si lamentano di una battaglia recente',
  ),
  'colline': (
    impronte: 'Impronte {forza} nell’erba alta',
    scompiglio: 'Zolle strappate e una banderuola piegata',
    voci: 'Due mugnai raccontano di una battaglia, parlando veloce',
  ),
  'isola': (
    impronte: 'Impronte {forza} sulla sabbia chiara',
    scompiglio: 'Reti strappate e vasi in frantumi',
    voci: 'Due pescatori di perle parlano di una battaglia',
  ),
};

/// La frase del segno nella regione [zone].
String signText(SignKind kind, String zone, [int? strength]) {
  final t = kSignTexts[zone] ??
      (
        impronte: 'Impronte {forza} sul terreno',
        scompiglio: 'Qui intorno è tutto sottosopra',
        voci: 'Qualcuno parla di una battaglia recente',
      );
  return switch (kind) {
    SignKind.scompiglio => t.scompiglio,
    SignKind.impronte => t.impronte.replaceAll('{forza}', footprintWord(strength ?? 1)),
    SignKind.voci => t.voci,
  };
}

/// Il bottone sotto la frase.
String signAction(SignKind kind) => kind == SignKind.voci ? 'Parla con i locali' : 'Cerca tracce';

SignKind? signKindOf(dynamic name) => SignKind.values.where((k) => k.name == name).firstOrNull;

/// Il segno salvato in `Users/{uid}.sectorSign` vale ancora (il giocatore è ancora in quel settore)?
bool signStillHere(Map? sign, Map? pos) =>
    sign != null && pos != null && sign['zone'] == pos['zone'] && _i(sign['sector']) == _i(pos['sector']);

/// Un fatto passato visto dal giro [now]: "stamattina", "ieri sera", "giorno 2, notte".
String pastLabel(int round, int now) {
  const phases = 4;
  int day(int r) => r < 1 ? 1 : (r - 1) ~/ phases + 1;
  final i = round < 1 ? 0 : (round - 1) % phases;
  final dd = day(now) - day(round);
  if (dd <= 0) return const ['stamattina', 'oggi pomeriggio', 'stasera', 'stanotte'][i];
  if (dd == 1) return const ['ieri mattina', 'ieri pomeriggio', 'ieri sera', 'ieri notte'][i];
  return 'giorno ${day(round)}, ${const ['mattina', 'pomeriggio', 'sera', 'notte'][i]}';
}

/// Cerca tracce dopo una lotta in questo settore.
String searchFightLine(Map m, int now) =>
    '⚔️ Qui si è combattuto ${pastLabel(_i(m['round']), now)}'
    '${_i(m['noise']) >= kSignViolentNoise ? ': è stato uno scontro violento' : ''}';

/// Cosa si dice di un Pokémon di tipo [type] (riuscita di 5 o più).
String typeRumor(String type) => switch (type.trim().toLowerCase()) {
      'fuoco' => 'Uno sputava fuoco',
      'acqua' => 'Uno ha allagato mezza strada',
      'erba' => 'Uno faceva crescere le liane',
      'elettro' => 'Uno lanciava scintille',
      'ghiaccio' => 'Uno ha gelato tutto intorno',
      'lotta' => 'Uno menava pugni come un lottatore',
      'veleno' => 'Uno sputava qualcosa di velenoso',
      'terra' => 'Uno faceva tremare il terreno',
      'volante' => 'Uno attaccava dall’alto',
      'psico' => 'Uno spostava le cose senza toccarle',
      'coleottero' => 'Uno ronzava come un insetto',
      'roccia' => 'Uno scagliava sassi',
      'spettro' => 'Uno compariva e spariva',
      'drago' => 'Uno ruggiva come un drago',
      'buio' => 'Uno si muoveva nell’ombra',
      'acciaio' => 'Uno era duro come il ferro',
      'folletto' => 'Uno brillava di una luce rosa',
      _ => 'Uno era davvero strano',
    };

/// Il racconto dei locali sull'ultima lotta [m] della regione: con la prova fallita confermano solo che c'è stata,
/// riuscita dicono anche dove ([place]) e quando, riuscita di 5 o più anche il tipo di uno dei Pokémon ([type]).
/// Mai i nomi di chi ha combattuto.
String localsFightLine(Map m, int now, {required bool success, required String place, String? type}) {
  if (!success) return 'Sì, c’è stata una battaglia, ma non so dirti dove';
  final line = 'C’è stata una battaglia a $place, ${pastLabel(_i(m['round']), now)}';
  return type == null || type.isEmpty ? line : '$line. ${typeRumor(type)}';
}
