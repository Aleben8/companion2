import 'package:flutter/material.dart';

import '../items.dart';
import '../mode.dart';
import '../table/phases.dart';
import '../table/sectors.dart';
import '../theme.dart';

/// Manuale del tavolo: le regole di base in sezioni da aprire. I numeri vengono dalle costanti del gioco,
/// così restano giusti se si cambia una regola.
class GameManualButton extends StatelessWidget {
  const GameManualButton({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => showGameManual(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Pal.line, width: 2),
              ),
              child: const Row(children: [
                Icon(Icons.menu_book, color: Pal.sub), // icona provvisoria
                SizedBox(width: 10),
                Expanded(
                  child: Text('Come si gioca', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
                Text('il manuale', style: TextStyle(color: Pal.sub, fontSize: 12)),
                Icon(Icons.chevron_right, color: Pal.sub),
              ]),
            ),
          ),
        ),
      );
}

Future<void> showGameManual(BuildContext context) => showModalBottomSheet<void>(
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
            const Text('Come si gioca', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const Text('Tocca una sezione per aprirla.', style: TextStyle(color: Pal.sub)),
            const SizedBox(height: 12),
            for (final s in _sections) _Section(s.$1, s.$2, initiallyExpanded: s == _sections.first),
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
          color: Colors.white,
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
                    const Text('•  ', style: TextStyle(color: Pal.sub, height: 1.4)),
                    Expanded(child: Text(l, style: const TextStyle(height: 1.4))),
                  ]),
                ),
            ],
          ),
        ),
      );
}

final List<(String, List<String>)> _sections = [
  (
    'Lo scopo: il Babbo Natale segreto',
    [
      'Prima di iniziare ognuno sceglie a chi nascondere 3 indizi e li nasconde sulla mappa: diventa il suo Babbo Natale '
          'segreto. Chi nasconde i tuoi indizi resta segreto fino alla fine.',
      'I tuoi indizi hanno il simbolo del tuo Babbo Natale (▲1, ▲2, ▲3) e formano una catena: ognuno aiuta a trovare il '
          'successivo. Al tavolo ti dicono anche il tipo di settore del prossimo.',
      'Vince chi ha per primo in mano tutti e 3 i suoi indizi. Se nessuno ci arriva, il Master chiude la partita: '
          'classifica per indizi in mano, poi badge, poi monete. A fine partita scopri chi era il tuo Babbo Natale.',
      'Quanti indizi ha in mano ognuno è pubblico ("Marco · 2/3"): puoi rallentare chi è vicino a vincere.',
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
      'Cambi di zona: al massimo $kZoneMovesPerDay al giorno, e distanziati: se cambi zona la sera, la notte e la mattina '
          'dopo no, dal pomeriggio sì.',
      'Uno spostamento costa $kMoveActionCost azione; entrare in un settore impervio +$kImperviousExtraCost.',
      'La Clessidra ti fa agire subito una volta, anche di fila.',
    ],
  ),
  (
    '"Stai fermo" e "Ho concluso"',
    [
      'Stai fermo: usi 1 azione per non fare nulla e recuperi $kWaitHp PS e $kWaitEnergy energie.',
      'Ho concluso: chiudi la tua fase. Le azioni che ti restano diventano "stare fermo", con il recupero per ognuna.',
      'Chi ha usato tutte le azioni ha finito da solo. Chi ne ha perse (è fermo) deve premere "Ho concluso": la fase lo '
          'aspetta, così ha tempo per Borsa, scambi e crafting.',
    ],
  ),
  (
    'Le azioni perse',
    [
      'Trappola: $kTrapWaitActions azioni. Spavento ed eruzione: 1. Sconfitta: le azioni che ti restano. Eludere o fuggire '
          'senza azioni: 1, nella fase dopo.',
      'Si perdono prima quelle rimaste nella fase, poi quelle della fase dopo; al massimo $kMaxLostPerPhase per fase, le '
          'altre si scartano.',
      'La Fune di fuga contro la Trappola (e il Revitalizzante dopo una sconfitta) te le restituisce.',
    ],
  ),
  (
    'Zone e settori',
    [
      'Cittadino: c’è l’emporio, niente selvatici, i locali parlano più volentieri.',
      'Selvaggio: entrando, ${(kWildEncounterChance * 100).round()}% di incontrare un Pokémon selvatico. Lo affronti o '
          'fuggi ($kWildFleeCost azione).',
      'Impervio: entrare costa di più, le tracce si vedono meglio, cercando trovi strumenti più spesso. Qui compare il '
          'leggendario.',
      'Rifugio: a ogni nuova fase recuperi $kRefugeHp PS e $kRefugeEnergy energie. Qui nessuno combatte contro altri '
          'giocatori.',
      'Passaggio: da qui partono e arrivano Biglietto, treno e traghetto.',
      'Ogni spostamento e ogni ricerca lasciano una traccia che gli altri possono trovare.',
    ],
  ),
  (
    'Esplorare e cercare indizi',
    [
      'Cerca indizi (1 azione): un tuo indizio lo prendi e lo leggi.',
      'Un indizio non tuo lo vedi solo come simbolo e numero, mai il testo. Puoi lasciarlo (e hai una possibilità di '
          'trovare uno strumento), spostarlo in un altro settore della zona (1 azione, una volta sola) o prenderlo: lo '
          'sapranno tutti e ricevi monete e uno strumento.',
      'Un tuo indizio preso da un altro lo recuperi con uno scambio o battendolo in lotta.',
      'Cerca tracce (1 azione): chi è passato di qui. Le tracce vecchie, lasciate da chi ha nascosto i tuoi indizi, le vedi '
          'solo tu.',
      'Parla con i locali (1 azione): tiri il dado al tavolo; se superi la CD ti raccontano chi è passato, gli eventi in '
          'arrivo e se hanno visto il simbolo dei tuoi indizi in zona.',
      'Le prove (locali e azioni di settore) le approva un altro giocatore a rotazione: vede solo "Marco: serve 12 o più?".',
    ],
  ),
  (
    'Farsi notare',
    [
      'Quando entri in un settore dove c’è qualcuno, la app tira per te: se fallisci, chi è lì ti nota.',
      'Decidi tu per primo: eludere ($kEludeCost azione, resti dove sei), fuggire con la Fune in un altro settore, o '
          'restare allo scoperto.',
      'Se resti allo scoperto, chi ti ha notato ha la priorità: può sfidarti, usare un’abilità o uno strumento anche se ha '
          'appena agito. Dura fino alla tua prossima azione, una volta per coppia per fase.',
    ],
  ),
  (
    'Le lotte',
    [
      'Ogni turno scegli una mossa, Difesa o Schiva. Ogni attacco tira un d20: la statistica aiuta poco, conta di più come '
          'gestisci le energie.',
      'Difesa: danno dimezzato e +3 energie. Schiva: eviti i colpi che non sono imbloccabili.',
      'PS ed energie restano tra una lotta e l’altra: si recuperano nei rifugi, stando fermi o con gli strumenti.',
      'Chi è in lotta non blocca la fase: se gli altri finiscono si va avanti, e finché la lotta continua gli altri fanno '
          'al massimo 1 azione.',
      'Sconfitta: vai subito nel rifugio della zona e resti fermo per una fase (puoi usare Borsa, scambi e crafting). Poi '
          'riparti con PS pieni.',
    ],
  ),
  (
    'Capipalestra, badge e abilità',
    [
      'In ogni zona c’è un capopalestra del tipo della zona. Lo sfidi dal suo settore, dopo essere rimasto nella zona per '
          'una fase intera.',
      'La prima vittoria dà $kCoinsGymWin monete, la medaglia e la MT (cambia una mossa).',
      'Ogni badge della partita sblocca un’abilità del tuo Pokémon: scegli tra quelle proposte nel popup.',
    ],
  ),
  (
    'Strumenti, monete ed emporio',
    [
      'Si parte con $kStartingCoins monete. Si guadagnano vincendo lotte, trovando e prendendo indizi.',
      'L’emporio si apre solo in un settore cittadino. La borsa tiene al massimo $kBagLimit oggetti.',
      'Gli strumenti si scambiano con chi è nella tua stessa zona; nella Borsa c’è anche il crafting.',
    ],
  ),
  (
    'Popup e avvisi',
    [
      'Quello che richiede una scelta o va notato si apre in un popup: avvistamenti, sfide, cambio di fase, esito delle '
          'lotte, prove da approvare.',
      '"Fissa sullo schermo" lascia il popup come scheda in cima alla Home finché non lo togli; "Chiudi" lo chiude.',
    ],
  ),
];
