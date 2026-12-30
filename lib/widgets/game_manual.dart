import 'package:flutter/material.dart';

import '../constants.dart';
import '../families.dart';
import '../abilities.dart';
import '../gyms.dart';
import '../items.dart';
import '../table/signs.dart';
import '../table/votes.dart';
import '../table/type_chart.dart';
import '../mode.dart';
import '../table/council.dart';
import '../table/gazette.dart' show kGazetteFullPrice;
import '../table/levels.dart';
import '../table/pause.dart';
import '../table/phases.dart';
import '../table/sectors.dart';
import '../table/titles.dart';
import '../table/tournament.dart';
import '../table/victory.dart';
import '../table/zones.dart';
import '../theme.dart';

/// Manuale del tavolo: le regole di base in sezioni da aprire. I numeri vengono dalle costanti del gioco,
/// così restano giusti se si cambia una regola.
class GameManualButton extends StatelessWidget {
  /// true = manuale della partita dal vivo (GPS, minuti), false = del tavolo (fasi, azioni).
  final bool live;
  const GameManualButton({super.key, this.live = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Material(
          color: Pal.card,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => showGameManual(context, live: live),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Pal.line, width: 2),
              ),
              child: Row(children: [
                Icon(Icons.menu_book, color: Pal.sub), // icona provvisoria
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('Come si gioca', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
                Text(live ? 'il manuale dal vivo' : 'il manuale', style: TextStyle(color: Pal.sub, fontSize: 12)),
                Icon(Icons.chevron_right, color: Pal.sub),
              ]),
            ),
          ),
        ),
      );
}

Future<void> showGameManual(BuildContext context, {bool live = false}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Pal.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.92,
        maxChildSize: 0.95,
        minChildSize: 0.5,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Pal.line, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 12),
            Text(live ? 'Come si gioca dal vivo' : 'Come si gioca',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            Text('Tocca una sezione per aprirla.', style: TextStyle(color: Pal.sub)),
            const SizedBox(height: 12),
            for (final (i, s) in (live ? _liveSections : manualFor(TableClock.state)).indexed)
              _Section(s.$1, s.$2, initiallyExpanded: i == 0),
          ],
        ),
      ),
    );

class _Section extends StatelessWidget {
  final String title;
  final List<String> lines;
  final bool initiallyExpanded;
  const _Section(this.title, this.lines, {this.initiallyExpanded = false});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Pal.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Pal.line, width: 2),
        ),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: initiallyExpanded,
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('•  ', style: TextStyle(color: Pal.sub, height: 1.4)),
                    Expanded(child: Text(l, style: const TextStyle(height: 1.4))),
                  ]),
                ),
            ],
          ),
        ),
      );
}

/// Il manuale della partita in corso: solo le regole del suo livello. Prima dell'avvio, i tre livelli e le regole del
/// livello Completo.
List<(String, List<String>)> manualFor(Map<String, dynamic>? st) => isTournament(st)
    ? tournamentManual()
    : st?['started'] == true
    ? tableManual(levelOf(st))
    : [
        (
          'I livelli di gioco',
          [
            for (final l in GameLevel.values) '${l.label}: ${l.text.replaceFirst(l.text[0], l.text[0].toLowerCase())}.',
            'Lo sceglie il Master a "Nuova partita" e a partita iniziata non si cambia. In Base e Avanzato tutti vedono dove '
                'sono gli altri; nel Completo no. Qui sotto trovi le regole del livello Completo: a partita avviata il '
                'manuale mostra solo quelle del livello scelto.',
          ],
        ),
        (
          'Avventura o Torneo',
          [
            'A "Nuova partita" il Master sceglie il tipo di partita. Avventura: si esplora la mappa di Zenitia. Torneo: solo '
                'lotte, da $kTourMinPlayers a $kTourMaxPlayers giocatori oppure in solitario, senza mappa.',
          ],
        ),
        ...tableManual(GameLevel.completo),
      ];

/// Pausa, cambio giocatore, Master e assenti: valgono in Avventura e nel Torneo.
(String, List<String>) _pauseSection({required bool tournament}) => (
      'Pausa e giocatori assenti',
      [
        'Dal menu del Tavolo chiunque può premere "Metti in pausa", anche durante una lotta. In pausa nessuno agisce e i conti '
            'alla rovescia si fermano. "Riprendi" lo preme chiunque.',
        'Cambia giocatore: nella pausa o nelle impostazioni. Serve a continuare da un altro telefono o a giocare in due sullo '
            'stesso. Compare "Tocca a…" quando l’altro deve fare qualcosa: toccalo e passagli il telefono.',
        'Se due persone sullo stesso telefono lottano tra loro, ognuno sceglie e poi passa il telefono: la mossa scelta non si '
            'vede.',
        'Se il Master non è collegato da più di $kMasterGoneMinutes minuti, un altro può premere "Diventa Master". Il Master '
            'può anche cedere il ruolo dalle impostazioni.',
        tournament
            ? 'Chi va via si segna come assente (lo fa il Master): il suo avversario vince. Con "Riprendi a giocare" rientra dal '
                'prossimo incontro con le vittorie che aveva.'
            : 'Chi va via si segna come assente (lo fa il Master): la partita non lo aspetta, le sue azioni diventano riposo, '
                'nessuno può sfidarlo e conserva tutto. Se stava lottando la lotta si annulla. Con "Riprendi a giocare" rientra '
                'dalla fase dopo.',
        if (!tournament) 'Se l’assente era il bersaglio di qualcuno, chi lo cercava ne riceve un altro e lo tiene.',
      ],
    );

/// Le regole del Torneo.
List<(String, List<String>)> tournamentManual() => [
      (
        'Il torneo: come si vince',
        [
          '$kTourRounds incontri e una finale. In ogni incontro lottano tutti: nessuno è eliminato.',
          'I primi due per vittorie fanno la finale. Chi la vince vince il torneo.',
          'Classifica: vittorie, poi i PS che ti restano nelle lotte vinte (in percentuale), poi a sorte.',
          'Dal secondo incontro affronti chi ha le tue stesse vittorie. Se siete dispari uno affronta un capopalestra: '
              'batterlo vale come le altre vittorie.',
          'Pronostico: prima della finale chi non la gioca dice chi vincerà. Se indovina ha una vittoria in più, solo per il '
              'terzo posto.',
          'Il Torneo non dà monete, punti esperienza o medaglie, e il personaggio dell’Avventura non cambia.',
        ],
      ),
      (
        'Le lotte del torneo',
        [
          'La lotta parte quando avete premuto tutti e due "Sono pronto". Ognuno usa il proprio personaggio a livello 1; si '
              'parte da Lontano.',
          'Prima di ogni lotta PS ed energie tornano al massimo. Gli strumenti usati no, e uno status alterato resta per i '
              'turni che mancano.',
          'Al massimo $kTourTurnLimit turni: poi vince chi ha la percentuale di PS più alta. A pari merito, o se andate al '
              'tappeto insieme, si tira a sorte. Non c’è mai un pareggio e non si può fuggire.',
          'Ogni turno scegli una mossa, Difesa o Schiva. Difesa: danno dimezzato e +3 energie. Schiva: eviti i colpi che non '
              'sono imbloccabili, recuperi $kDodgeEnergy energia e scegli la distanza.',
          'Le mosse fisiche da Lontano hanno −$kDistancePenalty al dado e poi siete Vicini; quelle magiche hanno '
              '−$kDistancePenalty da Vicino.',
          'Boost, una volta per lotta: paghi il doppio delle energie e raddoppi il danno.',
        ],
      ),
      (
        'Strumenti e abilità del torneo',
        [
          'La borsa è uguale per tutti e deve bastare per tutto il torneo: '
              '${[for (final e in kTourBag.entries) '${e.value} ${itemDef(e.key).name}'].join(', ')}.',
          'Hai una sola abilità, quella della famiglia del tuo tipo principale. Si usa una volta in tutto il torneo.',
          for (final f in kFamilies)
            if (kTourAbility[f.key] case final a?)
              '${f.name}, ${abilityDef(a.$1)!.name}: ${tourAbilityText(a.$1)}'
                  '${switch (a.$2) {
                TourAbilityWhen.always => '',
                TourAbilityWhen.before => ' Si attiva prima della lotta.',
                TourAbilityWhen.during => ' Si usa in lotta, al posto della mossa.',
              }}',
        ],
      ),
      (
        'Il torneo in solitario',
        [
          'Se nel party ci sei solo tu giochi contro $kTourSoloRivals rivali guidati dalla app, ognuno con il suo Pokémon. '
              'Incontri, classifica e finale sono gli stessi.',
          'I rivali non hanno strumenti né abilità. Le lotte tra di loro le gioca la app: i risultati sono sul tabellone.',
          'Se in finale vanno due rivali fai il pronostico e poi premi "Fai giocare la finale".',
        ],
      ),
      (
        'Chi arriva e chi va via',
        [
          'Chi entra nel party a torneo iniziato gioca dal prossimo incontro, con 0 vittorie.',
          'Se qualcuno va via il Master lo toglie: il suo avversario vince con il $kTourWalkoverPct% dei PS. Se era in finale '
              'e la finale non è cominciata, il suo posto lo prende il terzo.',
          'Chi torna rientra dal prossimo incontro con le vittorie che aveva.',
        ],
      ),
      _pauseSection(tournament: true),
    ];

/// Le regole del tavolo per un livello di gioco.
List<(String, List<String>)> tableManual(GameLevel level) {
  final open = level.openPositions, base = level == GameLevel.base;
  return [
  if (base)
    (
      'Le medaglie: come si vince',
      [
        'Vince chi arriva per primo a $kBaseMedals medaglie: la partita finisce subito.',
        'Una medaglia per ogni capopalestra e per ogni giocatore che batti, una sola per avversario: rivincere contro lo '
            'stesso non ne dà un’altra. Selvatici e leggendario non danno medaglie.',
        'Le medaglie non si perdono mai, neanche perdendo una lotta.',
        'Le medaglie di tutti sono in cima alla scheda Tavolo: toccale per vedere chi le ha date. Quando a qualcuno ne manca '
            'una sola, lo sanno tutti.',
        'La durata in giorni è indicativa: se nessuno ci arriva, il Master chiude la partita. Vince chi ha più medaglie, poi '
            'il livello più alto, poi chi ha più monete.',
      ],
    ),
  if (open)
    (
      'Le posizioni si vedono',
      [
        'Sulla mappa (Movimento) c’è la pedina di ogni giocatore, con il suo colore e l’iniziale: toccando il settore leggi i '
            'nomi. Sotto le azioni, "Dove sono" dice regione e settore di ognuno. Si vede anche dove si lotta.',
        'Restano segreti la borsa, le monete e le abilità${base ? '' : ', i titoli e la missione'}. Anche le Trappole: chi ci '
            'entra lo scopre lì.',
        'Non ci sono tracce, furtività né rumori delle lotte, e gli strumenti che servivano solo a quello.',
        'Le abilità che servivano a cercare o nascondere le posizioni ne hanno un’altra al loro posto, solo per questa '
            'partita. Impulso: il prossimo spostamento costa 1 azione in meno. Pioggia: anche +$kOpenRainEnergy energie.',
      ],
    ),
  if (!base) (
    'I titoli segreti: come si vince',
    [
      'A inizio partita ognuno riceve 2 titoli segreti di gruppi diversi e la missione "Trova e sconfiggi". Vince chi '
          'completa per primo tutti e tre. Li vedi nella scheda "I tuoi obiettivi" in cima alla Home, con l’avanzamento.',
      'Trova e sconfiggi: la app ti assegna dei giocatori precisi da battere in PvP (in qualsiasi lotta tra giocatori). '
          'Sono segreti: loro non sanno che li cerchi. Quanti: metà dei giocatori per difetto meno 1, almeno 1 '
          '(3-5 giocatori: 1; 6-7: 2; 8: 3). Ognuno è cercato dallo stesso numero di avversari.',
      'Lotta: Campione ($kTitleBadges medaglie), Duellante (batti $kTitlePvp giocatori diversi), Cacciatore di leggende '
          '(batti un leggendario: compare almeno $kTitleLegendaries volte a partita).',
      'Esplorazione: Domatore (catture di $kTitleFamilies famiglie diverse, almeno una rara: Arcano, Acciaio, Notte o '
          'Spirito), Cacciatore di tesori ($kTitleItems strumenti trovati o vinti: '
          'non contano quelli comprati, scambiati o rubati), Esploratore (tutte le regioni in gioco'
          '${open ? '' : ' e i locali in almeno $kTitleLocalsZones; conta anche se la prova fallisce'}).',
      'Astuzia: Magnate ($kTitleCoins monete in tasca nello stesso momento), Scommettitore ($kTitleBetNet monete vinte con '
          'le scommesse, al netto delle puntate perse), '
          '${open ? '' : 'Fantasma (entra $kTitleStealth volte senza farti notare in un settore con un altro giocatore; con la '
              'Piuma del silenzio non conta), '}Sapiente (livello $kTitleLevel).',
      '${open ? '' : 'Nessuno riceve due titoli difficili insieme (Cacciatore di leggende e Fantasma). '}Fino a ${open ? 4 : 5} giocatori i titoli sono '
          'tutti diversi; da ${open ? 5 : 6} in su un titolo può toccare a due giocatori, che diventano rivali.',
      'Degli altri vedi solo quanti titoli hanno completato: quando qualcuno ne completa uno la spilla della Gilda '
          'risuona per tutti. Vincendo in PvP scopri un titolo dell’avversario (la missione no). A fine partita si svela tutto.',
      'La durata in giorni è indicativa: se nessuno completa tutto, il Master chiude la partita. Vince chi ne ha '
          'completati di più, poi chi è più avanti in quello che gli manca, poi il livello più alto.',
    ],
  ),
  (
    'Le fasi del giorno',
    [
      'Non ci sono turni: chiunque agisce quando vuole. Il giorno ha 4 fasi: ${kPhaseNames.join(' → ')}, poi si ricomincia.',
      'Ogni giocatore ha le sue azioni per fase (le sceglie il Master, di solito $kDefaultActionsPerPlayer). La fase passa '
          'quando tutti hanno finito le loro.',
      'Tutto ciò che dura "N giri" dura N fasi. Gli eventi delle zone si annunciano per fase ("nel pomeriggio", "fino a '
          'stasera").',
      'La scheda in cima alla tab Tavolo dice in che fase siamo, quante azioni ti restano, chi deve ancora finire e se '
          'puoi agire (e perché no).',
    ],
  ),
  (
    'Le regole per agire',
    [
      'Mai due volte di fila: dopo una tua azione deve agire qualcun altro (se qualcuno ha ancora azioni).',
      'Mai due azioni uguali di fila (per esempio "cerca" dopo "cerca"). Spostarsi tra i settori della stessa zona e '
          'stare fermo sono liberi.',
      'Cambiare regione costa sempre $kRegionMoveCost azioni (a piedi, treno, traghetto o Biglietto), senza limiti al '
          'giorno: con 2 azioni per fase occupa la fase intera. Si arriva nel settore di passaggio o in un settore normale.',
      'La mappa a esagoni (Movimento): ogni esagono è un settore e ogni colore una regione. Nella tua regione vai in '
          'qualsiasi settore; a piedi entri in un’altra regione solo da un settore che tocca il suo esagono, e arrivi in '
          'quello. Biglietto, treno e traghetto invece vanno da passaggio a passaggio, anche tra regioni lontane. '
          'La disposizione la propone la app e la cambia il Master.',
      'Dentro la regione uno spostamento costa $kMoveActionCost azione; i costi extra si pagano qui: settore impervio '
          '+$kImperviousExtraCost, e +1 a ogni spostamento finché nella regione c’è una bufera, un’eruzione, una Fiammata '
          'o (nel settore) una Gelata.',
      'Il Cristallo del tempo ti fa agire subito una volta, anche di fila.',
    ],
  ),
  (
    '"Riposati" e "Ho concluso la fase"',
    [
      'Riposati (in alto a destra nella tab Tavolo): usi 1 azione per non fare nulla e recuperi $kWaitHp PS e '
          '$kWaitEnergy energie.',
      'Ho concluso la fase (sotto le schede delle azioni): chiudi la tua fase. Le azioni che ti restano diventano riposo, '
          'con il recupero per ognuna.',
      'In alto a sinistra: verde "Puoi agire", grigio "Sei in attesa…". Toccalo per sapere chi si aspetta.',
      'Chi ha usato tutte le azioni ha finito da solo. Chi ne ha perse (è fermo) deve premere "Ho concluso": la fase lo '
          'aspetta, così ha tempo per Borsa e scambi.',
    ],
  ),
  (
    'Le azioni perse',
    [
      'Trappola: $kTrapWaitActions azioni. Spavento ed eruzione: 1. Sconfitta: le azioni che ti restano. ${open ? 'Fuggire' : 'Eludere o fuggire'} '
          'senza azioni: 1, nella fase dopo.',
      'Si perdono prima quelle rimaste nella fase, poi quelle della fase dopo; al massimo $kMaxLostPerPhase per fase, le '
          'altre si scartano.',
      'Il Cristallo di fumo contro la Trappola te le restituisce.',
    ],
  ),
  (
    'Zone e settori',
    [
      'Cittadino: c’è l’emporio${open ? '' : ', i locali parlano più volentieri'}.',
      'Selvaggio: entrando, ${(kWildEncounterChance * 100).round()}% di incontrare un Pokémon selvatico. Lo affronti o '
          '${open ? 'provi a fuggire: d20 + Destrezza, con $kOpenFleeCd o più è gratis, sotto costa $kWildFleeCost azione (tira la app)' : 'fuggi ($kWildFleeCost azione)'}.',
      'Con la via della Cattura in gioco i selvatici si incontrano quasi ovunque: cittadino '
          '${((kWildChanceBySector[SectorType.cittadino] ?? 0) * 100).round()}%, selvaggio '
          '${((kWildChanceBySector[SectorType.selvaggio] ?? 0) * 100).round()}%, impervio '
          '${((kWildChanceBySector[SectorType.impervio] ?? 0) * 100).round()}%, passaggio '
          '${((kWildChanceBySector[SectorType.passaggio] ?? 0) * 100).round()}% (mai nei rifugi e nella Gilda).',
      'I selvatici hanno $kWildHp PS. Il Prisma si lancia quando vuoi durante la lotta: la difficoltà è uguale ai PS del '
          'selvatico (a vita piena 20, a 3 PS basta 3). Tiri il d20 al tavolo e un altro giocatore approva. '
          'Se li abbatti prendi solo i punti esperienza.',
      'Impervio: entrare costa di più, ${open ? '' : 'le tracce si vedono meglio, '}cercando trovi strumenti più spesso. Qui compare il '
          'leggendario.',
      'Rifugio: a ogni nuova fase recuperi $kRefugeHp PS e $kRefugeEnergy energie. Qui nessuno combatte contro altri '
          'giocatori.',
      'Passaggio: da qui partono e arrivano Biglietto, treno e traghetto.',
      'La Gilda, a Corteluce: si parte tutti da qui. C’è il rifornimento principale (Mercato centrale, con tutti gli '
          'strumenti in vendita, anche la Pozione di cura maggiore).',
      if (!open) 'Ogni spostamento e ogni ricerca lasciano una traccia che gli altri possono trovare. Anche comprare all’emporio e '
          'parlare con i locali lasciano una traccia debole. Una lotta lascia una traccia forte quanto l’attacco più forte '
          'lanciato, che resta visibile almeno un giorno.',
    ],
  ),
  (
    'Esplorare e cercare',
    [
      'Cerca (1 azione): frughi nel tuo settore e a volte trovi uno strumento (più spesso negli impervi).',
      'Contrattare (1 azione, prova con CD $kBargainCd): si fa nell’emporio. Se riesci, per il resto della fase ogni acquisto costa '
          '$kBargainDiscount moneta in meno (minimo 1).',
      'Riposare (1 azione, senza prova): bottone sotto le schede quando sei in un rifugio. +$kRestHp PS, +$kRestEnergy energie e via gli '
          'status alterati.',
      'Scalare (1 azione, prova con CD $kClimbCd): bottone sotto le schede quando sei in un settore impervio. Se riesci, il '
          'prossimo spostamento costa 1 azione in meno.',
      if (!open) 'Cerca tracce (1 azione, in Indaga): chi è passato di qui.',
      if (!open) 'Parla con i locali (1 azione, in Indaga): tiri il dado al tavolo; se superi la CD ti raccontano chi è passato e gli eventi in '
          'arrivo. Parlano anche dell’ultima battaglia della '
          'regione: se fallisci confermano solo che c’è stata, se riesci dicono dove e quando, di 5 o più anche il tipo di '
          'uno dei Pokémon. Mai chi ha combattuto.',
      if (!open) 'Segni nel settore: entrando, nella scheda "La tua posizione" può comparire una frase su cosa è successo lì nell’ultimo '
          'giorno: scompiglio (una lotta qui), impronte (un altro giocatore è passato: le evidenti le notano tutti, le '
          'chiare con Percezione $kSignPerClear, le deboli con $kSignPerFaint; la Lente aiuta) o voci (una lotta altrove nella '
          'regione). Sotto c’è il bottone per saperne di più: Cerca tracce o Parla con i locali. Lo stesso fatto non te lo '
          'ripete, e i tuoi non contano.',
      'Lasciare uno strumento: dalla Borsa (scheda dello strumento) lo lasci nel settore dove sei, senza spendere azioni. '
          'Chi ci cerca o scava lo trova al 50% (prima del tiro normale), o lo nota entrando con la Percezione. Tu lo '
          'riprendi dalla Borsa quando sei lì. Sparisce a "Nuova partita".',
      'Le prove (${open ? '' : 'locali e '}azioni di settore) le approva un altro giocatore a rotazione: vede solo "Marco: serve 12 o più?".',
      'Prima del tiro racconti ad alta voce, in una frase, cosa fai${open ? '' : ' (senza dire dove sei)'} e gli altri votano entro $kVoteSeconds '
          'secondi: ogni 👍 vale +1 al dado, ogni 👎 −1 (in tutto da −$kVoteModMax a +$kVoteModMax). Chi è in lotta non vota. '
          'I voti sono pubblici e pochi: $kVotesStartUp 👍 e $kVotesStartDown 👎 a inizio partita; finiti tutti, la Gilda ne dà '
          '$kVotesRefill e $kVotesRefill. La CD che vede chi approva comprende già i voti.',
    ],
  ),
  (
    'Le statistiche',
    [
      'Sono 6, con $kStatPointsTotal punti da distribuire (da $kStatMin a $kStatMax ciascuna). Ognuna serve anche fuori '
          'dalla lotta: azzerarne una ha un prezzo.',
      'Forza: colpi delle mosse fisiche. Fuori: posti nella Borsa = 8 + metà della Forza; con Scalare metà della Forza '
          'abbassa la CD.',
      'Magia: colpi delle mosse magiche. Fuori: ricarica delle abilità −1 giro con Magia 6 o più, −2 con 10 o più '
          '(minimo 1 giro).',
      'Costituzione: resiste alle mosse fisiche (sopra 6 i colpi fisici che ricevi sono più deboli, sotto più forti). '
          'PS massimi = 20 + Costituzione.',
      'Scudo magico: resiste alle mosse magiche (come la Costituzione, contro la magia). Fuori: 5% a punto di evitare gli effetti degli altri su di te '
          '(Trappola, Rovi, Esca tossica, Borseggio, Spavento).',
      open
          ? 'Destrezza: fuggire dai selvatici senza spendere azioni (in lotta non conta).'
          : 'Destrezza: entrare in un settore senza farsi notare (in lotta non conta).',
      '${open ? 'Percezione: entrando in un settore, notare' : 'Percezione: accorgersi di chi entra nel tuo settore. E, entrando in un settore, notare'} qualcosa senza spendere '
          'azioni: Percezione × 2% di trovare uno strumento (prima quelli lasciati da altri).'
          '${open ? '' : ' La Lente di ricerca dà +$kLensPerception Percezione per $kLensRounds giri.'}',
      if (!open) 'Rumore delle lotte: ogni lotta fa rumore da 1 (normale) a 3 (furiosa: mossa con danno 6 o più, colpo Forte e '
          'imbloccabile o un KO; vivace con danno 4 o più o un colpo Forte). La senti senza tiri se Percezione + rumore × 2 '
          'arriva a 6 + 2 per ogni settore di distanza sulla mappa. Più superi la soglia, più capisci: la direzione, poi '
          'distanza e intensità, poi il tipo della mossa (mai chi combatte). Sulla mappa compare il segno ⚔ finché la lotta '
          'dura. Chi combatte non sa di essere stato sentito: con mosse leggere si resta più nascosti.',
      'Salendo di livello puoi alzarle tutte, Percezione compresa.',
    ],
  ),
  if (!open) (
    'Farsi notare',
    [
      'Quando entri in un settore dove c’è qualcuno, la app tira per te: d20 + la tua Destrezza contro 10 + il tipo di '
          'settore + la Percezione del più attento. Se fallisci, chi è lì ti nota.',
      'Decidi tu per primo: eludere ($kEludeCost azione, resti dove sei), fuggire con il Cristallo di fumo in un altro settore, o '
          'restare allo scoperto.',
      'Se resti allo scoperto, chi ti ha notato ha la priorità: può sfidarti, usare un’abilità o uno strumento anche se ha '
          'appena agito. Dura fino alla tua prossima azione, una volta per coppia per fase.',
      'Distrazione: se entrando ti ingaggia un selvatico, chi è nel settore si nasconde senza costo. Finito l’incontro '
          '(lotta o fuga) ti accorgi che è passato un allenatore, ma non chi.',
    ],
  ),
  (
    'Le lotte',
    [
      'Ogni turno scegli una mossa, Difesa o Schiva. Ogni attacco tira un d20: la statistica aiuta poco, conta di più come '
          'gestisci le energie.',
      'Difesa: danno dimezzato e +3 energie. Schiva: eviti i colpi che non sono imbloccabili e recuperi $kDodgeEnergy '
          'energia.',
      'Difese: la Costituzione rende più deboli i colpi fisici che ricevi, lo Scudo magico quelli magici (6 è neutro).',
      'Effetti delle mosse (dal turno dopo, e non con un colpo Nullo): Rallenta (Rallentamento), per 3 turni '
          'niente Schiva; Indebolisce (Debuff), per 3 turni −3 a una statistica, poi torna normale; Avvelena (Danno nel '
          'tempo), PS persi a fine turno. Il dettaglio della mossa dice cosa fa e ogni quanto scatta.',
      'Distanza: in cima all’arena c’è scritto Vicino o Lontano. Le mosse magiche funzionano sempre, ma da Vicino hanno '
          '−$kDistancePenalty al dado. Le mosse fisiche da Vicino vanno normali; da Lontano sono una carica: '
          '−$kDistancePenalty al dado, e poi siete Vicini (anche se manchi il colpo).',
      'Con la Schiva scegli anche Allontanati, Avvicinati o Resta: se la Schiva riesce (cioè se non ti arriva addosso un '
          'colpo imbloccabile) la distanza la decidi tu, anche contro una carica.',
      'Si parte da Vicino nelle sfide nello stesso settore, nelle Imboscate${open ? '' : ' e dopo un avvistamento'}; da Lontano con '
          'capipalestra, selvatici, leggendario e Campione.',
      'Boost, una volta per lotta: scegliendo una mossa puoi pagare il doppio delle energie per raddoppiare il danno.',
      'PS ed energie restano tra una lotta e l’altra: si recuperano nei rifugi, stando fermi o con gli strumenti.',
      'Chi è in lotta non blocca la fase: se gli altri finiscono si va avanti, e finché la lotta continua gli altri fanno '
          'al massimo 1 azione.',
      'Sconfitta contro capipalestra, selvatici o leggendario: vai subito nel rifugio della zona e resti fermo per una '
          'fase (puoi usare Borsa e scambi). Poi riparti con PS pieni.',
      'Sconfitta contro un altro giocatore: vai al rifugio con metà PS, ma non resti fermo.'
          '${open ? ' Fino alla fine della prossima fase nessun giocatore può sfidarti.' : ''}',
      if (open) 'Sfida nella regione: dalla scheda Lotta scegli tra i giocatori della tua regione (chi è al rifugio, sta '
          'lottando o è protetto dal Cristallo di fumo è in grigio, con il motivo). Costa $kRegionChallengeCost azione, solo '
          'se la sfida parte. Chi sfidi può accettare, e la lotta parte da Lontano, o evitarla perdendo $kDuelDeclineCost azione.',
      if (!open) 'Sfida nella regione: dalla scheda Lotta puoi sfidare un giocatore che è nella tua stessa regione (non serve '
          'lo stesso settore). Costa $kRegionChallengeCost azione anche se non lo trovi (chi ha il Cristallo di fumo attivo '
          'non si trova; nei rifugi non si combatte). Lui può accettare, e la lotta parte da Lontano, o evitarla perdendo '
          '$kDuelDeclineCost azione.',
    ],
  ),
  (
    'La Gazzetta e il Consiglio della Gilda',
    [
      'A ogni alba esce la Gazzetta di Zenitia: in alto "Dalla Gilda", una notizia utile e sempre vera, con sotto cosa '
          'farne; in basso "Voci e curiosità", storie del mondo. L’edizione completa ($kGazetteFullPrice '
          'monete) aggiunge una seconda notizia utile, quando c’è. Si rilegge dalla spilla o dal menu del Tavolo.',
      'Dopo la Gazzetta, con almeno $kCouncilMinPlayers giocatori, si riunisce il Consiglio della Gilda: 3 proposte, una '
          'per gruppo (Aiuti, Viaggi, Sfide). Discutete ad alta voce e votate con un tocco: non costa azioni né monete e '
          'il voto si cambia finché il Consiglio non decide. Si chiude quando hanno votato tutti (o lo chiude qualcuno '
          'quando ha votato almeno la metà). Vince la proposta con più voti (a pari merito decide la app) e vale per tutti '
          'fino all’alba dopo; alla fine si vede chi ha votato cosa. Durante il voto la spilla pulsa in ambra.',
    ],
  ),
  (
    'Risonanza e scommesse',
    [
      if (!open) 'Appello della Gilda: una volta al giorno, in una fase a caso, le spille di tutti risuonano da sole e mostrano in che '
          'regione è ogni giocatore (non il settore). Chi ha il Cristallo di fumo attivo risulta "Nascosto".',
      'Quando comincia una lotta importante (tra giocatori, con un capopalestra, un leggendario o il Campione; mai con i '
          'selvatici) le spille della Gilda di tutti risuonano: chi non combatte vede chi lotta, con Pokémon, livello e PS, '
          '${open ? 'e sulla mappa anche dove' : 'ma non dove (per capipalestra, Campione e leggendario dell’evento si sa)'}.',
      'Puoi scommettere da 1 a 3 monete su uno dei due, fino alla fine del primo turno: una sola puntata, non costa azioni. '
          'Le puntate sono pubbliche, sulla lavagna di Gustaf.',
      'Chi ha puntato sul vincitore si divide il piatto in proporzione; se il vincitore era il favorito (aveva una mossa '
          'superefficace e l’altro no) il guadagno si dimezza. Se nessuno ha puntato sul vincitore il piatto va a lui; se '
          'ha vinto un capopalestra, il Campione o un leggendario ognuno riprende metà della sua puntata. Senza vincitore '
          '(fuga, pareggio) tutti rimborsati.',
      'La spilla in alto pulsa quando una lotta risuona (veloce: scommesse aperte; lenta: chiuse); toccala per la lavagna '
          'e le ultime lotte.',
    ],
  ),
  (
    'Esperienza e livelli',
    [
      'Ogni lotta, vinta o persa, dà punti esperienza (PE): selvatico 1, giocatore 3 (1 se già battuto o più debole, +1 se '
          'più forte), capopalestra 3 la prima volta poi 1, leggendario o Campione 4, sconfitta 1. La fuga non dà niente.',
      'Anche esplorare dà PE: 0,25 per ${open ? 'ogni cambio di zona' : 'Parla con i locali, Cerca tracce e cambio di zona (una volta al giorno per zona o '
          'settore)'}.',
      'Livelli: 2 a 5 PE, 3 a 12, 4 a 21, 5 a 32, 6 a 45. A ogni livello scegli: +2 a una statistica (al massimo +4 sulla '
          'stessa) oppure una nuova abilità.',
      'La scheda Esperienza nella tab Statistiche mostra livello e PE. Tutto si azzera a ogni nuova partita.',
    ],
  ),
  (
    'Famiglie, abilità e catture',
    [
      'Ogni tipo sta in una delle 11 famiglie (Fiamma, Marea, Gelo, Natura, Terra, Tempesta, Acciaio, Arcano, Spirito, '
          'Notte, Comune). Ogni famiglia ha le sue abilità, attive e passive.',
      'Il personaggio si crea in una schermata sola: famiglia e tipo, un secondo tipo facoltativo, statistiche, 2 mosse, '
          'abilità iniziale e colore.',
      'Tipo doppio: prendi debolezze e resistenze di entrambi i tipi (se uno è debole e l’altro resiste, si annullano) '
          'e le abilità delle famiglie di entrambi.',
      'Abilità iniziale: alla creazione scegli una tra 2 attive della tua famiglia. Ce l’hai subito e a ogni nuova '
          'partita, e conta nel kit. Nuova abilità: scegli tra 2 carte delle tue famiglie. Il kit completo è 2 attive e '
          '1 passiva.',
      'Le mosse si creano solo dei tuoi tipi. Una Pergamena insegna una mossa di qualsiasi tipo: del tuo tipo fa '
          '+$kSameTypeMoveBonus danno, di un altro tipo −$kOtherTypeMoveMalus, di un tipo a cui sei debole '
          '−$kWeakTypeMoveMalus (minimo 1). Le mosse di altri tipi create prima restano, come Pergamene.',
      'Catturando un selvatico (Prisma) ti viene offerta un’attiva a caso della sua famiglia, tra quelle che non hai: '
          'scegli se tenerla o scartarla. L’abilità delle catture non conta nel kit, ma ne tieni una sola: se ne avevi '
          'già una e tieni la nuova, lasci quella vecchia. Le catture sono nella scheda Catture della tab Statistiche e si azzerano a ogni nuova '
          'partita.',
      'Le attive sono nella scheda Abilità della tab Tavolo: "Pronta" o "Tra 2 giri". '
          'Tieni premuto un bottone per leggere cosa fa. Vale sempre: un’attiva per giro, ricarica, 1 azione.',
      'In lotta: le attive che contano nello scontro (Idratazione, Sintesi, Benedizione, Ibernazione, Aura del drago, '
          'Ardore, Danza del drago, Pugno di ferro, Secrezione, Riflessi, Rinforzo, Incanto) si usano anche durante la '
          'lotta, dalla scelta Abilità. Usarne una richiede il turno e ti lascia allo scoperto: niente Difesa né Schiva, '
          'l’attacco dell’avversario ti prende pieno. Le cure e l’Aura arrivano subito, gli altri effetti valgono dal '
          'turno dopo fino alla fine dello scontro. Ognuna una volta per lotta; la ricarica fuori non cambia.',
      'Anima Zenit: vale una Nuova abilità. Si trova di rado cercando o scavando nei settori impervi ($kAnimaSearchPct%) '
          'e vincendo in PvP contro un giocatore di livello più alto ($kAnimaPvpPct%). Si usa dalla borsa (1 azione).',
      'Quadrifoglio: ritiri un dado dopo un fallimento. In lotta, se il dado del tuo attacco esce sotto il $kCloverBelow, '
          'la app ti chiede se usarlo. Fuori dalla lotta, quando chi approva dice che la prova (${open ? '' : 'locali, '}azioni di settore, '
          'Prisma) non è riuscita, puoi ritirare il d20 e lui giudica il nuovo tiro. Si trova solo con Cerca${open ? '' : ' e Cerca tracce'} '
          '($kCloverFindPct%); non si compra e non si scambia.',
    ],
  ),
  (
    'Capipalestra, badge e abilità',
    [
      'In ogni zona c’è un capopalestra del tipo della zona. Lo sfidi dal suo settore, con il pulsante Palestra sotto le azioni: arrivando nella regione prenoti la '
          'sfida, e resti lì una fase intera prima di poterlo affrontare.',
      'La prima vittoria dà $kCoinsGymWin monete, la medaglia e la Pergamena (cambia una mossa).',
      'Durante un evento nella sua zona il capopalestra è nel suo elemento (+$kGymEventDice al dado); con la bufera la '
          'palestra è chiusa, e anche se il suo settore è bloccato da frana o marea. Riapre quando '
          'finisce l’evento.',
      'Le palestre danno punti esperienza (3 la prima volta, poi 1), monete, la medaglia e la Pergamena.',
    ],
  ),
  (
    'Strumenti, monete ed emporio',
    [
      'Si parte con $kStartingCoins monete. Si guadagnano vincendo lotte.',
      'L’emporio si apre solo in un settore cittadino: lì sotto le azioni c’è il pulsante Emporio; altrove una riga nella Borsa '
          'ti dice dov’è il più vicino (anche toccando il nome del posto in cima alla tab Tavolo). La borsa tiene 8 oggetti più metà della tua Forza.',
      'Il Cristallo di fumo fa due cose: fuori dalla lotta ${open ? 'per 2 giri' : 'ti nasconde per 2 giri e'} nessuno ti può sfidare; in lotta '
          '${open ? 'o in una Trappola' : ', in una Trappola o quando ti notano'} ti fa fuggire. Si consuma in ogni caso.',
      'All’emporio puoi dare in cambio uno strumento della borsa: vale metà del suo prezzo (per difetto), che si scala '
          'dal prezzo di quello che compri. Non si danno resti.',
      'Gli strumenti si scambiano con chi è nella tua stessa zona.',
      'Nella Borsa, sotto il nome di ogni strumento, c’è scritto quando si usa (prima di una lotta, in lotta, fuori '
          'dalla lotta).',
    ],
  ),
  (
    'Popup e avvisi',
    [
      'Quello che richiede una scelta o va notato si apre in un popup: ${open ? '' : 'avvistamenti, '}sfide, cambio di fase, esito delle '
          'lotte, prove da approvare.',
      '"Fissa sullo schermo" lascia il popup come scheda in cima alla Home finché non lo togli; "Chiudi" lo chiude.',
    ],
  ),
  _pauseSection(tournament: false),
  ];
}

/// Dal vivo: niente fasi né azioni, si gioca camminando. Il tempo scorre in minuti e le azioni diventano attese.
final List<(String, List<String>)> _liveSections = [
  (
    'Le vie della vittoria',
    [
      'Si vince in uno di quattro modi (il Master sceglie quali sono in gioco). Puoi cambiare via durante la partita: vince '
          'chi ne completa una per primo.',
      'Cattura (Maestro Pokémon): per ora solo al tavolo (dal vivo non si incontrano selvatici).',
      'Palestre (Campione): N medaglie della partita, poi batti il Campione alla Gilda (dopo una fase intera a Corteluce).',
      'Monete (Magnate): compri il Titolo alla Gilda per $kTitlePrice monete. Chi ti batte in lotta ti prende il 25% delle '
          'monete (al massimo $kPvpCoinMax), e il Borseggio può rubarne $kPickpocketCoins.',
      'Lotta (Il più temuto): batti in lotta $kWinBeatenPlayers giocatori diversi (o tutti gli altri, se siete meno).',
      'La scheda "Corsa al titolo" mostra a tutti come va ognuno; quando qualcuno sblocca una sfida finale arriva un '
          'avviso. Se il Master chiude la partita senza vincitore conta la percentuale nella via più avanzata, poi le '
          'medaglie, poi le monete.',
    ],
  ),
  (
    'Il tempo: giri di minuti',
    [
      'Non ci sono turni né fasi: il giro avanza da solo ogni N minuti (li sceglie il Master, di solito '
          '$kDefaultRoundMinutes).',
      'Tutto ciò che dura "N giri" dura N giri di minuti: eventi delle zone, Cristallo di fumo, effetti delle abilità.',
      'L’orologio va avanti finché qualcuno ha la app aperta; se la chiudono tutti si ferma e alla riapertura recupera.',
    ],
  ),
  (
    'Zone e posizione',
    [
      'Le zone sono cerchi sulla mappa che il Master posiziona prima di iniziare. Ogni zona ha $kLiveSectors settori: '
          'gli spicchi Nord, Est, Sud e Ovest del cerchio.',
      'Dove sei lo dice il GPS: tieni la app aperta e la posizione attiva. Fuori dai cerchi non sei in nessuna zona.',
      'Ci si sposta a piedi: dal vivo non ci sono Biglietto, treno e traghetto.',
      'Gli eventi delle zone (bufera, eruzione, nebbia…) valgono anche dal vivo e si vedono in cima alla Home.',
    ],
  ),
  (
    'Le attese al posto delle azioni',
    [
      'Cerca: una volta ogni $kLiveSearchCooldownMinutes minuti.',
      'Entrare in una zona con un evento che costa di più: $kLiveEnterWaitMinutes minuto di attesa per ogni azione in più.',
      'Azioni perse (per esempio un’eruzione con te nella zona): $kLivePenaltyMinutes minuti per ognuna.',
      'Un’abilità attiva o la Pergamena: $kLiveAbilityWaitMinutes minuto di attesa.',
      'Durante un’attesa non cerchi, non compri e non prendi gli strumenti degli eventi. Il Cristallo del tempo le azzera.',
    ],
  ),
  (
    'Cercare',
    [
      'Cerca (dal tab Mappa): frughi dove ti trovi e a volte trovi uno strumento. Poi aspetti qualche minuto prima di '
          'riprovare.',
    ],
  ),
  (
    'Le lotte',
    [
      'Contro un altro giocatore: uno crea la lotta dalla sezione Battaglia della tab Party e l’altro si unisce con il codice.',
      'Ogni turno scegli una mossa, Difesa o Schiva. Ogni attacco tira un d20: la statistica aiuta poco, conta di più come '
          'gestisci le energie.',
      'Difesa: danno dimezzato e +3 energie. Schiva: eviti i colpi che non sono imbloccabili e recuperi $kDodgeEnergy '
          'energia.',
      'Difese: la Costituzione rende più deboli i colpi fisici che ricevi, lo Scudo magico quelli magici (6 è neutro).',
      'Effetti delle mosse (dal turno dopo, e non con un colpo Nullo): Rallenta (Rallentamento), per 3 turni '
          'niente Schiva; Indebolisce (Debuff), per 3 turni −3 a una statistica, poi torna normale; Avvelena (Danno nel '
          'tempo), PS persi a fine turno. Il dettaglio della mossa dice cosa fa e ogni quanto scatta.',
      'Distanza (Vicino o Lontano, in cima all’arena): le mosse magiche da Vicino hanno −$kDistancePenalty al dado; le '
          'fisiche da Lontano sono una carica (−$kDistancePenalty al dado, poi siete Vicini). Con la Schiva scegli '
          'Allontanati, Avvicinati o Resta: se riesce, la distanza la decidi tu. Le lotte partono da Lontano.',
      'Boost, una volta per lotta: scegliendo una mossa puoi pagare il doppio delle energie per raddoppiare il danno.',
      'PS ed energie restano tra una lotta e l’altra: si recuperano con gli strumenti (Pozioni di cura, Cristallo dell’energia) dalla Borsa.',
      'Sconfitta: il Pokémon è esausto per $kKoMinutes minuti.',
      'Dopo una fuga con il Cristallo di fumo, per $kFleeBlockMinutes minuti non potete affrontarvi di nuovo.',
    ],
  ),
  (
    'Risonanza e scommesse',
    [
      'Quando comincia una lotta importante (tra giocatori, con un capopalestra, un leggendario o il Campione; mai con i '
          'selvatici) le spille della Gilda di tutti risuonano: chi non combatte vede chi lotta, con Pokémon, livello e PS, '
          'ma non dove (per capipalestra, Campione e leggendario dell’evento si sa).',
      'Puoi scommettere da 1 a 3 monete su uno dei due, fino alla fine del primo turno: una sola puntata, non costa azioni. '
          'Le puntate sono pubbliche, sulla lavagna di Gustaf.',
      'Chi ha puntato sul vincitore si divide il piatto in proporzione; se il vincitore era il favorito (aveva una mossa '
          'superefficace e l’altro no) il guadagno si dimezza. Se nessuno ha puntato sul vincitore il piatto va a lui; se '
          'ha vinto un capopalestra, il Campione o un leggendario ognuno riprende metà della sua puntata. Senza vincitore '
          '(fuga, pareggio) tutti rimborsati.',
      'La spilla in alto pulsa quando una lotta risuona (veloce: scommesse aperte; lenta: chiuse); toccala per la lavagna '
          'e le ultime lotte.',
    ],
  ),
  (
    'Esperienza e livelli',
    [
      'Ogni lotta, vinta o persa, dà punti esperienza (PE): selvatico 1, giocatore 3 (1 se già battuto o più debole, +1 se '
          'più forte), capopalestra 3 la prima volta poi 1, leggendario o Campione 4, sconfitta 1. La fuga non dà niente.',
      'Anche esplorare dà PE: 0,25 entrando in un’altra zona (una volta per zona al giorno).',
      'Livelli: 2 a 5 PE, 3 a 12, 4 a 21, 5 a 32, 6 a 45. A ogni livello scegli: +2 a una statistica (al massimo +4 sulla '
          'stessa) oppure una nuova abilità.',
      'La scheda Esperienza nella tab Statistiche mostra livello e PE. Tutto si azzera a ogni nuova partita.',
    ],
  ),
  (
    'Famiglie e abilità',
    [
      'Ogni tipo sta in una delle 11 famiglie, ognuna con le sue abilità, attive e passive. Con il tipo doppio hai '
          'debolezze, resistenze e abilità di entrambi i tipi.',
      'Abilità iniziale: scelta alla creazione tra 2 attive della famiglia; ce l’hai a ogni nuova partita. Nuova '
          'abilità: scegli tra 2 carte delle tue famiglie (kit completo: 2 attive e 1 passiva).',
      'Le mosse si creano solo dei tuoi tipi; una Pergamena insegna una mossa di qualsiasi tipo: del tuo tipo fa '
          '+$kSameTypeMoveBonus danno, di un altro tipo −$kOtherTypeMoveMalus, di un tipo a cui sei debole '
          '−$kWeakTypeMoveMalus (minimo 1).',
      'Anima Zenit: vale una Nuova abilità. Si ottiene vincendo in PvP contro un giocatore di livello più alto '
          '($kAnimaPvpPct%). Si usa dalla borsa (1 minuto di attesa).',
      'Quadrifoglio: in lotta, se il dado del tuo attacco esce sotto il $kCloverBelow, la app ti chiede se usarlo per '
          'ritirarlo. Si trova solo con Cerca ($kCloverFindPct%); non si compra e non si scambia.',
    ],
  ),
  (
    'Palestre, badge e abilità',
    [
      'Le palestre sono sulla mappa. Per sfidarne una devi essere entro ${kGymRadiusMeters.round()} metri.',
      'La prima vittoria dà $kCoinsGymWin monete, la medaglia e la Pergamena (cambia una mossa).',
      'Durante un evento nella sua zona il capopalestra è nel suo elemento (+$kGymEventDice al dado); con la bufera la '
          'palestra è chiusa, e anche se il suo settore è bloccato da frana o marea. Riapre quando '
          'finisce l’evento.',
      'Le palestre danno punti esperienza (3 la prima volta, poi 1), monete, la medaglia e la Pergamena.',
    ],
  ),
  (
    'Strumenti, monete ed emporio',
    [
      'Si parte con $kStartingCoins monete. Si guadagnano vincendo lotte.',
      'Dentro una zona l’emporio è quello della zona; fuori dalle zone c’è quello delle palestre. La borsa tiene al '
          'massimo $kBagLimit oggetti.',
      'Gli strumenti si scambiano dalla Borsa.',
    ],
  ),
  (
    'Popup e avvisi',
    [
      'Quello che richiede una scelta o va notato si apre in un popup: sfide, esito delle lotte, nuova abilità.',
      '"Fissa sullo schermo" lascia il popup come scheda in cima alla Home finché non lo togli; "Chiudi" lo chiude.',
    ],
  ),
];
