# Via gli indizi dalla app (modalità Tavolo e Dal vivo)

Per Claude Code. Deciso da Ale il 29 dicembre 2026, dopo il terzo pilot: gli indizi e il Babbo Natale segreto escono da tutte le modalità. Questo file nasce dal README del 26 dicembre, senza vedere il codice: prima di toccare qualcosa cerca `clue`, `santa`, `indizi`, `symbol` in `lib/` e `test/` e controlla cosa c'è davvero.

## 1. Togliere
- **Piazzamento**: apertura e chiusura, scelta del destinatario, simboli, popup "Tutti hanno nascosto i loro indizi", `PlacementBanner`. "Avvia la partita" non aspetta più `cluesReady`.
- **Schermate**: scheda "Indizi sulla mappa" (tab Party), "I tuoi indizi" (`MyCluesStrip`), `clues_card.dart`, `clue_search.dart` per la parte indizi.
- **Ricerca**: prendere, lasciare, spostare e dichiarare un indizio; `kCoinsDeclare`, `kLeaveClueItemChance`, `kClueRadiusMeters`.
- **Ricerca passiva** (`passiveFind`): resta solo quella degli strumenti.
- **Scambi e PvP**: `ItemService.offerClueTrade` e l'indizio preso vincendo in PvP.
- **Tracce vecchie** (`old: true`) in Cerca tracce, Lente di ricerca, Fiuto, Seguire le tracce e locali.
- **Locali**: le frasi sugli indizi. Restano battaglie, passaggi ed eventi in arrivo.
- **Capopalestra sensore** (`gymSensorText`).
- **Cristallo cercatore**: via da emporio, premi casuali e dotazione. Togli `sensorUses` e `sensorMaxUses`. Chi lo ha già in borsa non deve avere errori: la chiave si ignora.
- **Fine partita**: svelamento del Babbo Natale (`gameOver.santas`).
- **Titolo Aiutante segreto**, se è già nel codice.
- **Manuale** (`game_manual.dart`), README e testi che nominano gli indizi.

## 2. Non togliere per sbaglio
- `ClueService` contiene anche gli **strumenti lasciati** (`dropItem`, `retakeDropped`, `takeDropped`) e la ricerca degli strumenti: spostali in un servizio con un nome adatto prima di cancellare il resto.
- "Cerca indizi qui" diventa **"Cerca"**: stesso costo e stesse probabilità di trovare uno strumento, Anima Zenit e Quadrifoglio compresi.
- Lente di ricerca e Fiuto continuano a leggere le tracce normali.
- `symbol` si toglie solo se non lo usa altro.

## 3. Da sistemare
- **Cacciatore di tesori** (titolo): se la condizione è ancora "i tuoi 3 indizi", diventa "trova o vinci strumenti; non contano quelli comprati o scambiati". Al tavolo sono 6. Se nella app la soglia non è già stata decisa, chiedila ad Ale.
- **Via del Tesoro** (vie della vittoria, dal vivo): esce, restano le altre.
- **Classifica e Corsa al titolo**: via la voce Indizi.
- **Partita in solitario**: era già senza indizi, controlla solo che parta.
- **Pagina "Zenitia al tavolo"** (telefono, senza rete): non toccarla. Serve alla versione di carta, in pausa dal 29 dicembre.

## 4. Dati
Non si leggono e non si scrivono più: `Party/{codice}/clues`, `cluePhase`, `players/{uid}.cluesReady`, `.santaFor`. Nessuna migrazione: i vecchi documenti si ignorano. Una partita iniziata prima deve aprirsi senza errori.

## 5. Controlli
1. `flutter analyze` e `flutter test`.
2. Nuova partita al tavolo e dal vivo: si parte senza passare dal piazzamento.
3. Cerca, strumenti lasciati, scambi, vittoria in PvP, Fine partita.
4. Nessun testo visibile nomina indizi o Babbo Natale segreto.
