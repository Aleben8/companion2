# Companion (ricostruito)

Companion app multigiocatore per un gioco di ruolo "alla Pokémon", scritta in Flutter
(web + mobile) con Firebase Firestore come backend.

Il codice è stato **ricostruito dalla build compilata** (`main.dart.js`) del repository
`Aleben8/companion2`: la logica di gioco, i nomi delle collezioni/campi Firestore e i testi
sono quelli dell'originale; il layout è ricreato dagli screenshot.

## Installazione (la prima volta)

Questa cartella è già il progetto completo, pronta da usare come repository (`web/`, `.github/`, `assets/`, `lib/` inclusi).
Mancano solo `android/` e `ios/`, che si generano con Flutter:

```bash
sh setup.sh              # genera android/ios, scarica le dipendenze
flutter run -d chrome    # prova in locale
```

Se hai già un progetto con `android/` e `ios/` generati, copia sopra `lib/`, `assets/`, `web/`, `.github/`,
`pubspec.yaml` e `analysis_options.yaml`, poi `flutter pub get`.

## Due modalità: Tavolo e Dal vivo (le sceglie il Master)

Un'unica app e un unico deploy. La modalità è una proprietà del **party**: il Master la sceglie in
*Impostazioni > Gestione Party > Modalità di gioco* (`Party/{codice}.mode` = `tavolo` | `live`) e la app di tutti i
giocatori del party passa subito all'altra modalità. Si può cambiare **anche a partita in corso**: la partita si adatta
(verso il live l'orologio riparte dal giro corrente e trappole/azioni perse diventano attese; verso il tavolo si crea
l'ordine dei turni e chi non è in una zona torna all'Hub).

Finché il Master non sceglie, vale la modalità predefinita della build:

```bash
flutter run -d chrome                                  # predefinita: TAVOLO
flutter run -d chrome --dart-define=MODE=live          # predefinita: DAL VIVO
flutter build web --release --base-href /companion2/   # build del deploy.yml
```

### Firestore (uno solo)
Entrambe le modalità usano lo stesso progetto Firebase (`lib/firebase_options.dart`), quindi non c'è nulla da configurare.
- I dati della partita stanno tutti sotto `Party/{codice}/...`: per giocare in parallelo un tavolo e un gioco dal vivo
  usa due party diversi (per esempio `TAVOLO1` e `SecretBB`).
- I giocatori (`Users/...`) e le loro mosse sono in comune. Il tavolo aggiunge ai giocatori i campi `pos`, `trappedSkip` e `actionPenalty`.
  All'avvio di una partita gli effetti temporanei vengono azzerati.
- **Chi crea il party ne diventa il Master**: il primo che entra con un codice nuovo riceve `isMaster: true` in
  `Party/{codice}/players/{nome}` (e il party segna `createdBy`). Per cambiarlo, o nei party creati prima, si imposta dalla
  console. Poi gioca come tutti.
- La collezione `Tipi` esiste già; se mancasse, la app la crea all'avvio della partita.

### Come funziona il tavolo
- **Manuale nella app.** In cima alla tab Tavolo (dal vivo alla tab Partita, con un manuale apposta: giri di minuti, zone
  GPS, attese al posto delle azioni, palestre), "Come si gioca" apre il manuale a sezioni (scopo, fasi, regole per agire,
  Stai fermo / Ho concluso, azioni perse, zone e settori, esplorazione, farsi notare, lotte, capipalestra, strumenti, popup).
  I numeri vengono dalle costanti del gioco. Testo in `lib/widgets/game_manual.dart`: se cambi una regola, aggiorna anche lì.
- **Fasi del giorno (niente turni).** Chiunque agisce quando vuole. Ogni giocatore ha **N azioni per fase** (le sceglie il
  Master a "Nuova partita", di base `kDefaultActionsPerPlayer` = 2) e la fase passa alla successiva quando **tutti** hanno
  finito la loro: 🌅 Mattina → ☀️ Pomeriggio → 🌇 Sera → 🌙 Notte → mattina del giorno dopo. Il "giro" del resto del
  regolamento **è la fase**: gli eventi si annunciano per fase ("nel pomeriggio", "fino a stasera") e al cambio di fase
  avanzano gli eventi e chi è in un rifugio recupera PS. Regole per agire (`lib/table/phases.dart`, `actBlock`):
  1. **mai due volte di fila**: dopo una tua azione deve agire qualcun altro, se qualcun altro ha ancora azioni in questa fase;
  2. **mai due azioni uguali di fila** (es. "cerca" dopo "cerca"); gli **spostamenti tra settori della stessa zona** e lo
     **stare fermo** sono liberi;
  3. **cambi di zona**: al massimo 2 al giorno e distanziati: se cambi zona la sera, la notte e la mattina dopo no, dal
     pomeriggio sì (`kZoneMovesPerDay`, `kZoneMoveGap`);
  4. le azioni costano quello che costano (settore impervio, eventi): servono abbastanza azioni rimaste nella fase.
  La **Cristallo del tempo** ti fa agire subito una volta, anche di fila.
- **Azioni perse.** Trappola 2, eruzione 1, Spavento 1, sconfitta (le azioni che ti restano), eludere o fuggire dal
  selvatico senza azioni (1): contano come usate. Prima si perdono quelle rimaste nella fase, poi quelle della fase dopo, e
  **al massimo `kMaxLostPerPhase` (2) per fase**: quelle in più si scartano, non passano oltre. Il Cristallo di fumo contro la
  Trappola te le restituisce. Stato: `lost` (questa fase) e `lostNext` (la prossima).
- **"Riposati" (era "Stai fermo") e "Ho concluso la fase".** Riposarsi è un'azione: recuperi `kWaitHp` (3) PS e `kWaitEnergy` (2) energie. Entrambi i bottoni chiedono conferma.
  **Ho concluso la fase** (sotto le schede delle azioni) chiude la tua fase: le azioni che ti restano diventano "stare fermo", con il
  recupero per ognuna. Chi ha usato tutte le azioni ha finito da solo; chi ne ha **perse** (è fermo: sconfitta, Trappola…)
  deve premere "Ho concluso": la fase lo aspetta, così ha il tempo di usare la Borsa o scambiare. Quando manca
  una sola persona la scheda lo dice agli altri ("Si aspetta Marco"). Stato: `done`.
- **Lotta e cambio di fase.** Chi è in lotta (capopalestra, leggendario, selvatico o PvP) non blocca la fase: se tutti gli
  altri hanno finito, si passa alla successiva senza di lui, e le azioni che non ha usato sono perse (senza recupero e senza
  contare nel limite delle perse). Nella fase nuova, finché la sua lotta non finisce, ogni altro giocatore fa **al massimo 1
  azione** e poi aspetta ("Aspetta: Marco è in lotta"); a lotta finita si torna alle regole normali. Se lottano tutti, la
  fase aspetta. Stato: `fighting` {uid: lotta} (scritto all'inizio e alla fine di ogni lotta, `TableService.setFighting`;
  le lotte rimaste segnate per un'app chiusa a metà si tolgono da sole) e `fightCarry`.
- **Sconfitta (contro chiunque).** Vai subito nel **rifugio della zona** (se la zona non ne ha uno, in quello dell'Hub),
  senza pagare azioni né lasciare tracce, e **resti fermo per una fase**: perdi le azioni che ti restano, o se non ne hai
  quelle della fase dopo (con il limite di 2). Da fermo puoi usare la Borsa (strumenti che non costano azioni) e scambiare;
  non puoi muoverti, cercare, usare attive né lottare. Poi riparti con PS pieni e senza status.
  **Tenacia**: vai al rifugio ma senza la fase da fermo, con metà PS. `TableService.onDefeat`, `Users/{uid}.koUntil` = ultima fase da fermo.
- La scheda in cima alla tab Tavolo dice giorno, fase, le tue azioni (in rosso quelle perse, e quelle che perderai nella
  prossima), chi deve ancora finire, chi è in lotta e se puoi agire (e perché no).
  Stato: `state.actionsPerPlayer`, `used`, `lost`, `lostNext`, `done`, `fighting`, `fightCarry`, `priorityPairs`
  (per giocatore, questa fase), `actions` (contatore del gruppo), `lastUid`; per giocatore `lastKind`, `zoneMoves`,
  `freeAction`, `priority`, `koUntil`.
  Icone dei tre pulsanti provvisorie (Strumenti usa già `assets/images/borsa.png`).
- **Mappa.** Un pulsante per ogni zona in gioco, con le miniature dei suoi settori (icona del tipo e numero; settori
  bloccati barrati, ⚡ dove c'è il leggendario, bordo sul settore dove sei) e, sotto il nome, gli eventi della zona
  ("⚠️ Frana nel Canyon · ancora 2 giri", "🔜 In arrivo: …"). Sono **colorate** le zone dove puoi andare adesso
  (puoi agire, hai le azioni e, per Biglietto/treno/traghetto, sei nel settore di passaggio), **grigie** e non
  selezionabili le altre. Sul pulsante: "Tu", il costo in azioni oppure "Biglietto" / "Treno/traghetto", e un'icona per gli
  eventi in corso. Codice: `lib/screens/table_map.dart`, regola in `TableService.canReach`.
- **Minuti -> giri.** Cristallo di fumo 2 giri, divieto di riaffrontarsi dopo una fuga 2 giri, Trappola = 2 azioni perse (con i
  turni: si salta il turno successivo), sconfitta = rifugio e una fase da fermo (vedi sopra; con i turni: recupero 1 giro)
  (valori in `lib/items.dart`).
- **Strumenti.** Cristallo risonatore mostra zona e settore degli altri, Trappola si piazza nel tuo settore e scatta
  quando qualcuno ci entra, Cristallo di fumo la annulla.
- **Eventi di zona** (`lib/table/events.dart`). All'avvio ne vengono estratti 5 più un leggendario e sono pianificati dal giro 3, uno ogni
  2 giri, in ordine casuale. Ogni evento è **annunciato un giro prima**, poi è **in corso** per qualche giro e infine termina. La app dice
  cosa mettere sul tabellone. Effetti: Vulcano (entrata +1 azione, Fuoco +1 danno, chi è lì perde 1 azione), Canyon (2 settori bloccati),
  Giungla (nebbia: invisibili al Cristallo risonatore), Nevalta (entrata +1 azione), Isola (2 settori sommersi), Colline (Elettro +2, Volante +1),
  Hub e Campi (una volta sola si prende uno strumento a caso). **Il leggendario** compare in un **settore impervio** di una zona
  in gioco (che ne abbia uno) con un Pokémon più forte dei capi: per sfidarlo bisogna essere in quel settore; il primo che lo
  batte vince 2 strumenti.
- **Battaglie.** Funzionano come prima (codice da condividere). Gli eventi attivi nella zona di chi crea la battaglia danno il bonus di danno.
- Le palestre GPS di Varese esistono solo nella modalità dal vivo.

### Eventi di zona: automatici o manuali

Nel riquadro Master della tab Tavolo c'è l'interruttore **Eventi di zona manuali** (si sceglie prima dell'avvio e si può cambiare durante la partita).
- **Automatici**: la app pianifica e fa partire gli eventi (come prima). Passando ad automatico a partita in corso, i nuovi eventi vengono pianificati dal giro corrente.
- **Manuali**: la app non pianifica nulla. Dopo aver pescato la carta, il Master tocca *Inserisci evento*, sceglie l'evento (e la zona per il leggendario) e decide se **annunciarlo** (poi lo fa partire con *Attiva*) o **attivarlo subito**. *Termina* chiude un evento in corso, *Annulla* ritira uno annunciato. Effetti e durata in giri restano quelli di `lib/table/events.dart`; Preveggenza in manuale vede solo gli eventi già annunciati con una data.

### Mappa a esagoni, collegamenti e viaggi speciali

Al tavolo il mondo è **un'unica mappa a esagoni** (`lib/table/hexmap.dart`, vista `lib/screens/hex_map_view.dart`): ogni settore è un esagono, ogni regione un gruppo di esagoni colorati (`kZoneColors`). La scheda **Movimento** mostra la mappa: i settori dove puoi andare adesso sono colorati, gli altri sbiaditi; toccandone uno compare sotto il suo pannello (note e "Vai").
- **Dentro la tua regione** ti muovi in qualsiasi settore, come prima (gli esagoni non contano).
- **Per entrare a piedi in un'altra regione** devi essere in un settore che **tocca** un suo esagono, e arrivi in quello (`TableService.arrivalBlock` con `fromSector`); nell'impervio non si entra da fuori. Due regioni sono **collegate** se hanno esagoni che si toccano (`HexMap.links`, usati da `linksOf`).
- **Disposizione**: la app propone l'Hub al centro e ogni regione attaccata all'Hub con il suo settore di passaggio, l'impervio verso l'esterno (`generateHexMap`). Il Master la cambia dal riquadro Master, bottone **Mappa a esagoni** (tocca un settore e poi un altro per scambiarli, o un esagono vuoto per spostarlo; "Proposta" rifà la disposizione; avvisa se una regione non tocca nessun'altra). La scelta sta in `Party/{codice}.hexMap`; a "Nuova partita" viene adattata ai biomi e ai settori in gioco (`normalizeHexMap`) e copiata in `state.hexMap` (con `state.links`). Se il Master la cambia a partita in corso vale subito.
- Le partite iniziate prima della mappa (senza `state.hexMap`) tengono i vecchi **collegamenti tra zone** (bottone "Mappa a esagoni" → spunte delle coppie, `kDefaultLinks`) e la mappa a pulsanti.

Per andare in una zona **non collegata** (es. Neve → Canyon) non si va a piedi:
- **Biglietto** (strumento solo tavolo) o **eventi di passaggio**: *Treno straordinario* (Hub) e *Traghetto dei relitti* (Isola); finché sono attivi, chi è in quella zona raggiunge qualsiasi zona senza Biglietto.
- In tutti e tre i casi si parte **solo da un settore di passaggio** e si arriva **nel settore di passaggio** della zona di destinazione (il settore non si sceglie). Il costo in azioni è quello normale.
- Dal settore di passaggio il Biglietto (o treno e traghetto) porta nel passaggio di **qualsiasi** altra regione, anche di una che tocca la tua quando da lì a piedi non ci arrivi (sulla mappa a esagoni i passaggi raggiungibili si colorano).
- **Ritorno gratis**: chi arriva in una zona con il Biglietto può tornare alla zona di partenza senza un altro Biglietto
  (paga solo le azioni), finché resta nella zona d'arrivo; se ne esce in un altro modo il ritorno gratis si perde
  (`Users/{uid}.ticketReturn`). Sulla mappa il pulsante della zona di partenza dice "Ritorno gratis".

### Biomi in gioco

A **Nuova partita** il Master vede i biomi estratti: l'Hub c'è sempre, poi **giocatori + 1** biomi a caso tra gli altri 7 (al massimo tutti). Può cambiarli con le spunte (o "Riestrai") prima di avviare. Se sulla mappa a esagoni l'Hub non raggiunge a piedi uno dei biomi scelti, la app lo avvisa (si può avviare lo stesso). La scelta sta in `state.biomes`: mappa, collegamenti, Biglietto, eventi (anche il leggendario) ed emporio usano solo i biomi in gioco. Dal vivo i biomi non ci sono.

### Settori e loro tipo

Ogni settore ha un tipo (`SectorType` in `lib/table/zones.dart`, regole e costanti in `lib/table/sectors.dart`). Il Master cambia tipo e numero dei settori dal riquadro Master, bottone **Settori delle zone** ("Proposta" torna alla disposizione di partenza); si salva in `Party/{codice}.sectorTypes` e viene copiato in `state.sectors` all'avvio. Se a partita in corso una zona perde settori, giocatori, tracce, trappole, allarmi e settori bloccati che stavano nei settori spariti finiscono nell'ultimo rimasto.

Distribuzione di partenza (30 settori):

| Zona | Settori | Cittadino | Rifugio | Passaggio | Selvaggio | Impervio |
|---|---|---|---|---|---|---|
| Hub | 5 | 3 | 1 | 1 | 0 | 0 |
| Altafronda | 4 | 1 | 1 | 1 | 1 | 0 |
| Canyon | 4 | 1 | 1 | 1 | 0 | 1 |
| Nevalta | 4 | 1 | 1 | 1 | 0 | 1 |
| Fumaria | 4 | 1 | 1 | 1 | 0 | 1 |
| Campi | 3 | 1 | 1 | 1 | 0 | 0 |
| Colline | 3 | 1 | 1 | 1 | 0 | 0 |
| Calabianca | 3 | 1 | 1 | 1 | 0 | 0 |

| Tipo | Effetti |
|---|---|
| **Cittadino** | Qui c'è l'emporio (l'Emporio si apre solo in un settore cittadino). Nessun incontro selvatico. Locali: CD −2. Tracce: forza −1 (minimo 1). |
| **Selvaggio** | Entrando, 25% di incontrare un Pokémon selvatico del tipo della zona (60% con la via della Cattura: vedi "Le vie della vittoria"). Si sceglie: affrontarlo (abbatterlo dà solo 1 PE; catturarlo dà `kCoinsWild` monete e 1 PE; con Nido, dopo ogni lotta vinta con un selvatico, il 50% di uno strumento) o fuggire (1 azione; se non ne hai, la perdi nella fase dopo). Finché non scegli non puoi muoverti né cercare. |
| **Impervio** | Entrare nel settore costa +1 azione. Tracce: forza +1. *Cerca* trova uno strumento al 30% invece del 15%. Qui compare il leggendario. Locali: CD +2. |
| **Rifugio** | A ogni nuova fase del giorno chi è qui recupera 4 PS e 2 energie. Nessuno può sfidarlo a battaglia (né lui può combattere contro altri giocatori da qui); il Cristallo risonatore lo vede comunque. Locali: CD −1. |
| **Passaggio** | Da qui partono e qui arrivano Biglietto, treno e traghetto. Tracce: forza +1. |


**La Gilda.** Uno dei settori dell'Hub è **La Gilda**: tutti i giocatori partono da qui. È il rifornimento principale del
gioco (il **Mercato centrale**, con tutti gli strumenti). È il primo
settore cittadino dell'Hub che non è del capopalestra (con la disposizione di partenza il **settore 2**: il settore 1 resta la
Piazza centrale del capopalestra); nei testi si chiama "La Gilda". `kGuildZone`, `TableLayout.guildSector` in
`lib/table/zones.dart`.
### Capipalestra del tavolo

Uno per zona in gioco, del tipo della zona, nel suo punto più caratteristico (`kZoneGyms` in `lib/table/zones.dart`). Il nome
del punto diventa il titolo di quel settore nei testi ("Ash è passato da Bordo del cratere"):

| Zona | Tipo | Settore | Punto |
|---|---|---|---|
| Hub centrale | Normale | Cittadino 1 | Piazza centrale |
| Canyon | Roccia | Impervio 4 | Gola del canyon |
| Altafronda | Erba | Selvaggio 4 | Albero millenario |
| Nevalta | Ghiaccio | Impervio 4 | Ghiacciaio |
| Fumaria | Fuoco | Impervio 4 | Bordo del cratere |
| Spigadoro | Normale | Cittadino 1 | La fattoria |
| Calabianca | Acqua | Passaggio 3 | Relitto del porto |
| Girovento | Volante | Passaggio 3 | Picco dei venti |

(Se il Master cambia i settori si usa il primo del tipo indicato, altrimenti il settore 1.) A ogni "Nuova partita" i
capipalestra vengono generati di nuovo (Pokémon, allenatore e mosse casuali del tipo), in `Party/{codice}/zoneGyms`.
**Si sfidano solo dal loro settore e dopo essere rimasti nella zona per una fase intera**: bisogna esserci già all'inizio della
fase in corso (`Users/{uid}.zoneSince`, aggiornato a ogni cambio di zona); chi arriva al pomeriggio lo sfida dalla sera.
Il bottone "Sfida il capopalestra" sta nella scheda "La tua posizione". Vittoria: monete e medaglia della palestra
(`badges.zona-<zona>`, la prima volta), come dal vivo. Sfidarlo non costa azioni (come il leggendario).


**Eventi e palestre** (vie della vittoria, punto 4). Durante un evento attivo nella sua zona il capopalestra è **nel suo
elemento: +`kGymEventDice` (2) al dado** per tutta la lotta. Con la **bufera** (Nevalta) la palestra è **chiusa**
finché dura; è chiusa anche se una **frana** o la **marea** blocca il suo settore. Le passive che proteggono dalla zona
(Pelle spessa a Nevalta...) annullano il bonus e aprono la palestra; per gli altri riapre quando finisce l'evento. `TableService.gymClosedReason`, `gymInElement`; il capopalestra ha `eventDice` nel combattente.

**Il Campione** (finale della via delle Palestre) sta alla **Gilda** (dal vivo in tutto l'Hub centrale): **36 punti statistica**
(`kChampionStatPoints`), 30 PS, 3 mosse forti (Dmg 3–5), tipo a caso, allenatore **Rosso** (`kChampionTrainer` in
`lib/gyms.dart`), generato a ogni nuova partita in `Party/{codice}/table/champion`. Si sfida con le medaglie della partita
richieste (`winBadges`) dopo una fase intera nell'Hub, come i capipalestra. Chi lo batte **vince la partita**; chi perde segue
le regole della sconfitta e può riprovare. `TableService.championBlock`, `challengeChampion`; la lotta ha `champion: true`.
### Azioni di settore (Esplorazione)

Come "Parla con i locali": costano **1 azione**, il giocatore tira il dado al tavolo e l'**approvatore di turno** (vedi sotto)
risponde "Sì" o "No" a "Marco: serve 12 o più?"; se è sì la app applica l'effetto. L'esito lo vede solo il
giocatore, in una scheda con il titolo dell'azione. Se la prova fallisce si perde solo l'azione. Una prova alla volta.

| Azione | Settore | CD | Se riesce |
|---|---|---|---|
| **Contrattare** | cittadino | 12 | Per il resto della fase ogni acquisto all'emporio costa 1 moneta in meno (minimo 1). |
| **Seguire le tracce** | selvaggio | max(8, 16 − 2 × forza totale delle tracce visibili nel settore) | Leggi la traccia più forte di chi è già **ripartito** da qui: debole = "qualcuno è passato", chiara = anche dove è andato, evidente = anche chi era e da dove veniva. |
| **Cancellare le tracce** | tutti tranne cittadino | 12 | La tua traccia più recente nel settore (ingresso o lotta) torna a forza 1; quella di una lotta non dura più un giorno intero. |
| **Scalare** | impervio | 13 | Il prossimo spostamento costa 1 azione in meno (anche 0): `Users/{uid}.moveDiscount`, consumato da `moveTo`. |
| **Riposare** | rifugio | nessuna prova | Subito: +8 PS, +3 energie e via gli status alterati. |

Dove stanno (30 dicembre 2026): **Contrattare** nell'emporio, **Riposare** e **Scalare** in un bottone sotto le schede quando sei
in un rifugio o in un impervio, quelle sulle tracce in **Indaga** (solo Completo). *Cerca* serve solo a trovare strumenti.
Il bottone è sempre `SectorActions` in `lib/screens/table_sheets.dart`.

Costanti e testi in `lib/table/sectors.dart` (`SectorAction`, `kMinDc`, `followCd`…); codice in
`TableService.sectorAction` e `answerCheck` (richieste in `Party/{codice}/localsRequests` con `kind` e `cd`).

### PS, energie e status restano tra uno scontro e l'altro

Alla fine di ogni battaglia (o fuggendo) il Pokémon si porta dietro **PS**, **energie** e l'eventuale **status alterato**
con i turni rimasti (`currentHp`, `currentEnergy`, `currentStatus` sul documento del Pokémon). Dopo una sconfitta, finita la
fase da fermo (al tavolo) o il recupero (dal vivo), riparte pieno e senza status. In Home, accanto ai PS, ci sono le energie (⚡) e lo status. Pozione di cura e Pozione di cura maggiore
(PS), **Cristallo dell’energia** (energie) e **Fiore purificante** (status) si usano anche dalla Borsa; il rifugio ricarica PS ed energie a ogni fase;
Riposare fa di più. Capipalestra, selvatici e leggendari partono sempre pieni.

### Furtività: entrare in un settore dove c'è qualcuno

**Distrazione**: il tiro del selvatico si fa prima della furtività. Se esce un selvatico e nel settore c'è qualcuno, il
selvatico ha la precedenza: niente tiro di furtività, chi è nel settore si nasconde gratis (riceve un avviso con il nome di
chi è entrato) e chi è entrato ha `Users/{uid}.trainerSeen`. Finito l'incontro (fine della lotta in `_fightOver` o
`fleeWild`) riceve l'avviso "hai notato il passaggio di un allenatore" (`TableService.trainerSeenNotice`), senza nome. Se
il selvatico non può uscire (trappola o altri avvisi all'ingresso) la furtività si tira come sempre.

Quando ti sposti in un settore dove ci sono altri giocatori la app tira **d20 + destrezza** contro una CD:

- **destrezza** = Velocità del tuo Pokémon attivo × 0,5 (per ora; poi potrà essere una statistica dedicata);
- **CD** = 10 + modificatore del settore + **percezione** del più attento nel settore (Difesa Speciale × 0,5, per ora);
- modificatori del settore: cittadino −2 (folla), selvaggio −1 e impervio −1 (ripari), rifugio +2, passaggio +1.

Se riesci non succede nulla (e non sai se c'era qualcuno: non arriva nessun avviso). Se fallisci, chi è nel settore riceve
l'avviso "Hai notato X entrare nel tuo settore" e a te si apre il popup **"Ti hanno notato!"** (anche come scheda nella tab
Tavolo): non puoi muoverti né cercare finché non decidi. **Decidi tu per primo**:
- **Eludi** (1 azione; se non ne hai, la perdi nella fase dopo): resti nel settore ma ti nascondi, e chi ti ha
  notato perde l'occasione;
- **Cristallo di fumo**: scappi in un altro settore libero della zona, a scelta (nessuno vede dove);
- **Resta allo scoperto**: chi ti ha notato ottiene la **priorità** e gli si apre il popup "Hai notato X!": può sfidarti
  (lotta obbligata, 1 azione), usare un'abilità o uno strumento, anche se ha appena agito, oppure lasciar stare. La priorità
  vale **fino alla prossima azione di chi è stato notato** (o fino alla fine della fase) e **una volta per coppia per fase**:
  se in questa fase hai già avuto la priorità su di lui e lo noti di nuovo, lo vedi entrare ma senza priorità (e lui non deve
  decidere nulla). `Users/{uid}.priority` (`target`, `round`, `targetUsed`), `state.priorityPairs`, regola in
  `priorityActive`. Con la Piuma del silenzio attivo nessuno ti nota. Solo al tavolo. Costanti in `lib/table/sectors.dart` (`kStealthBaseCd`, `kDexterityMultiplier`,
`kPerceptionMultiplier`, `kEludeCost`), codice in `TableService._checkSpotted` / `elude`.

### Tracce e informazioni dai locali

- **Forza delle tracce.** Ogni spostamento e ogni ricerca lascia una traccia di forza 1–3: base 1, **+1 con la spunta "Lascia una traccia ben visibile"** (nel pannello di spostamento), più il modificatore del settore. La Lente di ricerca vede una traccia per *forza × 2* giri e ne dice la forza (debole, chiara, evidente). Costanti in `lib/table/sectors.dart` (`traceRounds`, `traceVisible`).
- **Altre azioni che lasciano tracce** (al tavolo):
  - **Lotta** (`kind: 'fight'`, in `BattleService._fightOver`): ogni giocatore che ha lottato lascia una traccia nel suo settore, forte quanto **l'attacco più forte lanciato** nella lotta (Nullo/Debole = debole, Medio = chiara, Forte e Forte e Imbloccabile = evidente; `fightTraceStrength`, il massimo è salvato nella lotta in `maxAtkCat`) e visibile **almeno un giorno** (`kFightTraceMinRounds` = 4 fasi, campo `minRounds`). Si lascia anche con la Piuma del silenzio o Svanire e anche fuggendo. Cerca tracce: "⚔️ X ha lottato qui (contro Y)"; contro selvatici e palestre solo chi ha lottato. Pioggia e Cancellare le tracce la riportano a forza 1 senza il minimo di un giorno.
  - **Emporio** (`kind: 'shop'`, in `ItemService.buy`): traccia di forza 1, senza dire cosa è stato comprato ("🛒 X ha comprato qualcosa qui").
  - **Parla con i locali** (`kind: 'locals'`, in `TableService.requestLocals`): traccia di forza 1 ("💬 X ha parlato con i locali qui").
  - **Striscia della posizione** in alto (`PositionStrip`, sotto quella degli eventi, solo al tavolo e a partita iniziata): zona, settore (Gilda / punto del capopalestra / tipo) e le tracce che stai lasciando, qui (forza) e nel resto della zona (in quanti settori).
  - **Riquadro "Le tue tracce"** nella scheda "La tua posizione" (`MyTracesHere`): la tua traccia nel settore in cui sei (forza, cosa l'ha lasciata, per quante fasi si vede) e la più forte nel resto della zona.
  - **Impatto in tracce delle azioni** (`TraceImpact`): nella scheda Esplorazione sotto ogni azione (Cerca: forza del settore; Parla con i locali: debole; Cerca tracce e azioni di settore: nessuna) e all'emporio ("comprare lascia una traccia debole").
  - **Le tue tracce si vedono** anche nella lista dei settori di "Movimento" (`HereSectors`): in alto la traccia più forte che hai ancora in questa zona (tre orme: debole verde, chiara arancio, evidente rossa; `TraceMeter`) e in quanti settori; in ogni settore la tua traccia più forte, cosa l'ha lasciata (👣 🔍 ⚔️ 🛒 💬) e per quante fasi si vede ancora; scegliendo dove andare, l'anteprima della traccia che lascerai entrando (cambia con "Lascia una traccia ben visibile").
  - Emporio e locali seguono le regole normali (Piuma del silenzio e Svanire non le lasciano). Tutte e tre contano per la CD di *Seguire le tracce* e compaiono ai locali.
- **Segni nel settore** (`segni-settore.md`, `lib/table/signs.dart`, solo al tavolo). Entrando in un settore
  (`TableService.sectorSign`, alla fine di `moveTo`) può comparire **una riga nella scheda "La tua posizione"**, sotto il
  nome del settore, con icona, frase e bottone (`SectorSignRow`, dissolvenza breve; non è un popup). Una sola frase per
  ingresso, la prima in quest'ordine:
  - **Scompiglio**: una lotta finita in questo settore → **Cerca tracce**;
  - **Impronte**: la traccia più forte di un altro giocatore in questo settore (non di lotta) che noti: evidente tutti,
    chiara con Percezione **6**, debole con **10** (`kSignPerClear`, `kSignPerFaint`; la Lente di ricerca +3 vale) → **Cerca tracce**;
  - **Voci**: una lotta in un altro settore della stessa regione → **Parla con i locali**.
  Contano i fatti della fase in corso e delle 3 prima (`kSignRounds` = 4, un giorno); le lotte con rumore **2 o più**
  (selvatici, capipalestra, leggendario e fughe compresi); mai i propri fatti; chi
  non lascia tracce (Piuma del silenzio, Correnti ascensionali) non lascia impronte. La frase non ha mai nomi, luoghi
  o numeri; la vede solo chi entra, resta finché non lasci il settore o usi il bottone (Cerca tracce o Parla con i
  locali la tolgono). Lo stesso fatto non si ripete: `Users/{uid}.signsSeen` (id `m:`/`t:`/`v:` + documento). Dati:
  `Users/{uid}.sectorSign` = `{kind, strength?, factId, zone, sector}`; alla fine di ogni lotta
  `Party/{codice}/battleMarks/{battleId}` = `{zone, sector, round, uids, types, noise}` (`BattleService._fightOver`).
  `sectorSign`, `signsSeen` e `battleMarks` si cancellano a "Nuova partita". Testi per regione in `kSignTexts`.
  *Cerca tracce* aggiunge "⚔️ Qui si è combattuto stamattina" (e ": è stato uno scontro violento" con rumore 3).
- **Parla con i locali** (Esplorazione, 1 azione, in **qualsiasi** settore). La CD dipende dal settore (`kLocalsBaseCd` più
  cittadino −2, rifugio −1, selvaggio 0, impervio +2, passaggio 0); il tiro si fa al tavolo e l'approvatore di turno risponde
  **No**, **Sì** o **Sì, di 5 o più**. Il racconto dei locali lo vede **solo il giocatore**, in una scheda nella sua tab
  Tavolo: l'ultima battaglia della regione nell'ultimo giorno (`_localsFight`: con la prova fallita "Sì, c'è stata una
  battaglia, ma non so dirti dove"; riuscita anche settore e fase; di 5 o più anche il tipo di uno dei Pokémon; mai i
  nomi, a chiunque chieda), chi è passato nella zona di recente con la forza della traccia e gli eventi in arrivo.
- **Approvatore delle prove a rotazione** (locali e azioni di settore). Non approva il Master: la prova va al **successivo
  nell'ordine del party** dopo l'ultimo approvatore, saltando chi l'ha chiesta e chi è in lotta o fermo
  (`TableService._pickApprover`, `state.approverIdx`). All'approvatore si apre il popup "Prova da approvare" (e la scheda in
  cima alla tab Tavolo) con **solo** "Marco: serve 12 o più?": niente azione, niente settore, niente modificatori, così nessuno,
  Master compreso, ricava le posizioni degli altri. Il Master resta per la preparazione, gli eventi manuali e la fine della
  partita.
  Codice: `TableService.requestLocals`, `sectorAction`, `answerCheck` (richieste in `Party/{codice}/localsRequests`, risposta su
  `Users/{uid}.localsInfo`).
- **Racconto e voto del tavolo** (`prove-voto-timer.md` 1, dicembre 2026; solo al tavolo, dal vivo per ora no). Prima
  dell'approvazione chi fa la prova racconta in una frase cosa fa (senza dire dove si trova) e gli altri votano entro
  **15 secondi** 👍 (+1 al dado), 👎 (−1) o Passa; il totale va da −3 a +3. Non votano chi fa la prova e chi è in lotta;
  nessuna ricompensa per chi vota. I voti sono **pubblici** ("Sara 👍, Luca 👎, Giulia —") e sono **gettoni**: 6 👍 e 3 👎
  a inizio partita, finiti tutti e due la Gilda ne dà 4 e 4 (popup "Nuovi voti"). La spilla pulsa durante il voto.
  Codice: costanti e regole in `lib/table/votes.dart`; la richiesta ha `voters`, `votes: {uid: 1|-1|0}`, `voteUntil`
  (millisecondi), poi `voteClosed`, `voteMod`, `baseCd` e `cd` già corretta (`TableService._openVote`, `castVote`,
  `closeVote`: transazioni, il gettone si scala al voto). I gettoni stanno in `Party/{codice}/players/{uid}.votesUp`,
  `votesDown`, `votesRefill` (contatore delle ricariche), scritti a "Nuova partita". L'approvatore riceve il popup solo a
  voto chiuso (`answerCheck` rifiuta prima); il voto si chiude quando hanno votato tutti o allo scadere del tempo (ogni
  telefono prova a chiuderlo). Popup: `VotePanel` (chi vota), `MyVotePanel` (chi fa la prova), in `game_popups.dart`.

### Rumore delle lotte (rumore-lotte.md)

Al tavolo, con la mappa a esagoni, ogni lotta (anche con selvatici, capipalestra e leggendario) ha un **rumore** da 1 a 3 che sale e non scende (`Battles/{id}.noise`, calcolato in `computeTurn`): 2 con una mossa con danno ≥ 4 o un colpo Forte, 3 con danno ≥ 6, un colpo Forte e Imbloccabile o un KO (`lib/table/noise.dart`). Il tipo della mossa più rumorosa sta in `noiseType`. Quando sale, `NoiseService.notify` controlla chi non combatte: lo sente se **Percezione + rumore × 2 ≥ 6 + distanza × 2** (distanza in esagoni, stesso esagono escluso, Lente compresa). Il margine decide cosa capisce: 0–2 la direzione, 3–5 anche distanza e intensità, 6+ anche il tipo della mossa (mai il nome). Un documento per giocatore e lotta in `Party/{codice}/noises/{battleId}_{uid}` (aggiornato solo se capisce di più): popup "Rumori di lotta" e, nella mappa del Movimento, ⚔ sull'esagono della lotta (o, col margine basso, il lato del proprio esagono verso la lotta) finché la lotta dura. Solo al tavolo; dal vivo per ora no. Nota: il documento proponeva gli eventi di `Party/{codice}/events`, ma quella raccolta contiene gli eventi di zona: i rumori stanno in una raccolta a parte.

### Proposta per il futuro: una mappa con più settori (in parte fatta: mappa a esagoni)

Oggi le zone hanno 3–5 settori e la mappa è un disegno semplice. Per le versioni successive:
1. **Settori come caselle sulla mappa.** Ogni settore diventa una casella con le sue coordinate (`kSectorMapPos`), e i collegamenti si definiscono anche *tra settori* (non solo tra zone): ci si sposta da un settore a uno adiacente, anche di un'altra zona, se confinano.
2. **Più settori per zona** (es. 6–9), con un costo di movimento per casella invece che per zona, così le distanze contano davvero.
3. **Immagine del tabellone** come sfondo, con le caselle sovrapposte e un editor del Master per trascinarle al punto giusto.
4. I tipi di settore restano gli stessi: aumentando i settori si possono aggiungere più selvaggi e impervi senza togliere città e rifugi.
5. Dati: `sectorTypes` diventa una lista di oggetti `{type, x, y, links[]}`; serve una migrazione che converta le partite in corso.

Tutti gli eventi di zona ora durano 2 giri.

## Il tavolo dal vivo

Tutto quello che c'è al tavolo (zone, settori, eventi di zona, empori di zona,
leggendario, fascia eventi in cima alla home) funziona anche dal vivo. Cambia solo come si traducono
posizione, tempo e azioni. Codice: `lib/services/live_service.dart`, regole in fondo a `lib/mode.dart`.

- **Zone = cerchi sulla mappa.** Il Master le posiziona dalla tab **Mappa**: tiene premuto sulla mappa e sceglie
  zona e raggio, oppure va sul posto e preme **Qui** nel riquadro Master. Il raggio si cambia da lì (predefinito 80 m).
  Dati: `Party/{codice}.liveZones`. Per avviare la partita servono tutte le 8 zone.
- **Settori = 4 spicchi** del cerchio: 1 Nord, 2 Est, 3 Sud, 4 Ovest. Zona e settore li ricava il GPS e li scrive
  in `Users/{uid}.pos`, lo stesso campo del tavolo (fuori dai cerchi `pos` non c'è).
- **Giri = minuti.** Il giro avanza da solo ogni N minuti (`roundMinutes`, il Master sceglie 5–30, predefinito 10).
  Lo fa avanzare il primo telefono aperto che si accorge della scadenza (transazione: uno solo). Se nessuno ha la app
  aperta l'orologio si ferma e alla riapertura recupera i giri persi. Gli effetti "in giri" valgono in entrambe le modalità.
- **Niente turni, le azioni diventano attese** (`busyUntil`, `searchReadyAt` su `Users/{uid}`):
  - *Cerca*: una volta ogni `kLiveSearchCooldownMinutes` (2) minuti; non si cerca in un settore bloccato.
  - *Entrare* in una zona con bufera/eruzione: `kLiveEnterWaitMinutes` (1) minuto di attesa per ogni azione extra.
  - *Azioni perse* (eruzione con te nella zona): `kLivePenaltyMinutes` (2) minuti per azione.
  - Durante un'attesa non si cerca, non si compra e non si prendono gli strumenti degli eventi. La **Cristallo del tempo** le azzera.
- **Collegamenti tra zone, Biglietto, Treno e Traghetto non esistono dal vivo** (ci si sposta a piedi).
- **Emporio**: dentro una zona è quello della zona (Hub = mercato centrale), fuori dalle zone resta quello delle palestre.
- **Nebbia**: il Cristallo risonatore non vede chi è (secondo il GPS) nella Giungla con la nebbia.

## Statistiche (pilot-2.md 1.1)

Sei statistiche, **34 punti** (da `kStatMin` 2 a `kStatMax` 15 ciascuna), con nomi da gioco di ruolo: cambiano solo i nomi
mostrati (`kStatLabels`), i campi su Firestore restano. Ognuna serve anche fuori dalla lotta (`lib/progress.dart`):

| Campo | Nome | In lotta | Fuori dalla lotta |
|---|---|---|---|
| `Atk` | Forza | mosse fisiche | Borsa = 8 + Forza/2 (`bagBaseOf`, +2 con Lega); Scalare: CD − Forza/2 (`strengthCheckBonus`) |
| `AtkSpec` | Magia | mosse magiche | ricarica delle attive −1 giro con 6+, −2 con 10+, minimo 1 (`cooldownFor`) |
| `Def` | Costituzione | alza le soglie delle fisiche ricevute (6 neutro) | PS massimi = 20 + Costituzione (`maxHpOf`; senza statistiche 30) |
| `DefSpec` | Scudo magico | alza le soglie delle magiche ricevute (6 neutro) | ×5% di evitare Trappola, Rovi, Esca tossica, Borseggio, Spavento (`AbilityService.shieldSaves`) |
| `Vel` | Destrezza | — (il Rallentamento toglie la Schiva, non la Destrezza) | furtività: d20 + Destrezza |
| `Per` | Percezione | — | CD della furtività = 10 + settore + Percezione del più attento |

Tutte contano anche i punti dei livelli (`kLevelStats` comprende `Per`). La creazione usa `StatsEditor`
(`lib/widgets/stats_editor.dart`), che sotto ogni statistica dice a cosa serve. I personaggi creati prima (senza `Per`)
al primo accesso aprono `RestatScreen` e ridistribuiscono i 34 punti partendo da quelli di prima. Le mosse "speciali"
nei testi sono **magiche** (`MoveTypo` resta `Speciale`). I capipalestra hanno solo le 5 statistiche di lotta
(`kBattleStats`). Gelata non è coperta dallo Scudo: è un costo di movimento calcolato prima di entrare.

## Creazione, tipo doppio, mosse e abilità iniziale (pilot-2.md 1.2–2)

- **Una schermata sola** (`create_character_screen.dart`): famiglia e tipo, secondo tipo facoltativo, `StatsEditor`,
  2 mosse (`MoveEditor`, `lib/widgets/move_editor.dart`), abilità iniziale (`StartAbilityPicker`), colore.
- **Tipo doppio**: torna `PkmTypeSec`. `weakResistOf(tipi)` (`type_chart.dart`) unisce debolezze e resistenze, che si
  annullano a vicenda; `moveTypeModifier(..., second:)` in lotta (il combattente ha `type2`); `familiesOfPokemon` dà le
  famiglie di entrambi i tipi per la riserva delle abilità (`abilityPool`) e per il compagno.
- **Mosse**: si creano solo dei propri tipi (`moves_screen.dart`, `saveMoves`); la Pergamena (Pergamena) permette qualsiasi tipo.
  Le mosse di altri tipi create prima restano, come se fossero Pergamene.
- **Abilità iniziale**: una delle prime 2 attive della famiglia del tipo principale (`StartAbilityPicker.options`),
  salvata in `startAbility`. `TableService.startGame` la rimette in `abilities` a ogni nuova partita; conta nel kit.
  I personaggi senza `startAbility` la scelgono al primo accesso in `RestatScreen` (insieme alle statistiche, se servono).

## Distanza in lotta (pilot-2.md 1.4)

- Campo `distance` (`near` | `far`) su `Battles/{id}`; `battleDistance()` (`constants.dart`) tratta le lotte vecchie
  come Lontano. Partenza: `createForcedBattle` (stesso settore, Imboscata, priorità) Vicino; `createGymBattle`
  (capipalestra, selvatici, leggendario, Campione) e `createBattle` (PvP dal vivo) Lontano.
- `computeTurn`: `distancePenalty` dà −2 al dado alla magia da Vicino e alla fisica da Lontano; la fisica da Lontano
  è una carica e porta a Vicino. La Schiva recupera `kDodgeEnergy` (1) energia e, se riesce (non c'è un colpo
  imbloccabile che la batte; anche senza attacchi), applica `dodge_move` (`away` | `closer` | `stay`), che vince sulla
  carica. Due Schive in conflitto: la distanza non cambia.
- `npcDecision(..., distance:)` sceglie in carattere: più Forza che Magia → Schiva per avvicinarsi, più Magia →
  per allontanarsi; le mosse con la penalità pesano la metà.
- Interfaccia (`battle_tab.dart`): `_DistanceBar` in cima all'arena (icone provvisorie), scelte Allontanati /
  Avvicinati / Resta sotto la Schiva prima del Conferma.
- `test/distance_test.dart`: regole e simulazione tutto Magia contro tutto Forza (il mago vince circa il 35%).

## Strumenti dopo il secondo pilot (pilot-2.md 4)

- **Nuovi nomi** (cambiano i nomi mostrati, non le chiavi `ItemId`, così le borse restano valide): Guanto → Cristallo del
  vigore, Caramella Rara → Cristallo del potere, Revitalizzante → Fiore della rinascita, Pozione → Pozione di cura, Super
  Pozione → Pozione di cura maggiore, Radar → Cristallo risonatore, Elisir → Cristallo dell’energia, Antidoto → Fiore
  purificante, Amuleto → Cristallo di guardia, Allarme → Campanella, Calmanella → Cristallo del richiamo, Lente → Lente di
  ricerca, Radar meteo → Cristallo del cielo, Passo felpato → Piuma del silenzio, Clessidra
  → Cristallo del tempo, Poké Ball → **Prisma**, MT → Pergamena. Ogni cristallo ha un colore diverso.
- **Pulizia del 29 dicembre 2026**: tolti Cristallo del richiamo, Fiore della rinascita, Campanella, Cristallo del cielo,
  Chiave, Cristallo di guardia e Cristallo del vigore (più il Cristallo cercatore, uscito con gli indizi). Restano: lotta
  (Pozione di cura, Pozione di cura maggiore, Cristallo dell’energia, Fiore purificante, Cristallo del potere), mappa
  (Cristallo di fumo, Trappola, Cristallo risonatore, Lente di ricerca, Piuma del silenzio, Cristallo del tempo,
  Biglietto), cattura (Prisma) e i rari che non si comprano (Pergamena, Anima Zenit, Quadrifoglio). Nelle borse vecchie
  spariscono alla lettura (`kRemovedItems`). Cercatore, vigore e Fiore della rinascita restano definiti solo per il gioco
  di carta (`kPaperFindable`).
- **Cristallo di fumo** (chiave `repellente`): Repellente e Fune di fuga in uno. Fuori dalla lotta nasconde per 2 giri e
  nessuno ti sfida; in lotta, in una Trappola o quando ti notano fai fuggire. `ItemService.readInventory` somma le vecchie
  `fune` nel Cristallo di fumo (la chiave `fune` resta, non si compra, non si trova, non si scambia). Dotazione: 2.
- **Riga "quando usarlo"** (`ItemDef.when`) sotto il nome di ogni strumento nella Borsa e nella sua scheda.
- **Via il crafting**: niente ricette, niente Forgia (`kRecipes`, `ItemService.craft/forgeBlock` tolti). Pozione di cura
  maggiore si compra al Mercato centrale della Gilda.
- **Rinforzo** prende il posto dell'abilità Forgia nella famiglia Acciaio; chi aveva Forgia ha Rinforzo
  (`currentAbilityKey`).
- **Emporio**: bottone grande in "La tua posizione" quando sei in un settore con l'emporio, altrimenti "Emporio più
  vicino" (per ora rimanda alla mappa; con la mappa nuova del passo 6 la aprirà su quel settore).
- Immagini: gli sprite vecchi di Repellente, Fune, Caramella, Calmanella, Radar e Revitalizzante non si usano più
  (`ItemDef.hasArt`): icona provvisoria sul colore dello strumento finché non arrivano quelle nuove.

## Cattura e abilità dalle catture (pilot-2.md 2 e 3.3)

- **Cattura con CD = PS**: i selvatici hanno `kWildHp` 20 PS; la CD è `catchCd(selvatico)` = i PS attuali (a vita piena
  20, a 3 PS basta 3). Il Prisma si lancia in qualsiasi momento della lotta ("Lancia il Prisma: serve 12"); se fallisce
  è perso e il selvatico agisce; a 0 PS non si cattura più. Al tavolo la richiesta all'approvatore porta la CD
  (`requestCatch(cd:)`, `catchPending.cd`). Spariscono `kCatchMaxHp` e `kCatchRoll`.
- **Abilità dalle catture**: `AbilityService.grantCatchAbility` dà un'attiva a caso della famiglia del catturato tra
  quelle che non hai (`catchAbilityFor`; nessuna se le hai tutte), proposta in
  `pendingCatchAbility`: la scheda Abilità chiede se tenerla o scartarla (`resolveCatchAbility`). Se ne tieni una è
  in `catchAbilities`, **una sola** (`kMaxCatchAbilities` 1 dal 27 dicembre 2026, prima 2; non conta nel kit:
  `kitAbilities` vs `unlockedAbilities`): tenendo la nuova lasci quella vecchia. Chi ne aveva due tiene la prima. La cattura in
  `gameCatches` ricorda l'abilità ottenuta (`ability`). Si azzerano a ogni nuova partita.
- **Esce il compagno**: niente legame né terza carta (`companionPool`, `isCompanionAbility`, bond/unbond tolti). Chi
  aveva preso un'abilità dal compagno la tiene come abilità di una cattura (`companionAbility` letto da
  `catchAbilitiesOf`, escluso da `kitAbilities`).
- **Barra delle abilità** (tab Tavolo, sotto "La tua posizione"; `AbilitiesCard(compact: true)`): un bottone grande per
  ogni attiva con icona, nome e stato ("Pronta", "Tra 2 giri", "In corso" o il motivo); tenendo premuto si legge cosa
  fa; brilla quando è pronta finché non la usi o la apri (`abilitySeen` sul Pokémon). Le passive come etichette.

## Movimento: cambiare regione costa 2 azioni (pilot-2.md 3.1)

- Al tavolo `TableService.moveCost` restituisce sempre `kRegionMoveCost` (2) per un cambio di regione (a piedi, treno,
  traghetto, Biglietto): i costi extra non si sommano all'arrivo. Dentro la regione: 1 + eventi della regione (bufera,
  eruzione: `moveExtra`), + impervio, + Fiammata (regione) e Gelata (settore), salvo le passive di zona e Passo sicuro.
- A piedi si arriva nel settore di passaggio o in un settore normale: non nell'impervio (`arrivalBlock`), che si
  raggiunge poi dall'interno. Treno, traghetto e Biglietto arrivano sempre nel passaggio.
- Spariscono `kZoneMovesPerDay` e `kZoneMoveGap`: nessun limite di cambi al giorno.
- Capopalestra: resta la fase intera nella regione, presentata come "prenotazione" della sfida.
- Dal vivo i costi restano come prima. La mappa vera (3.2) aspetta l'immagine della mappa del mondo.

## Interazione tra giocatori (pilot-2.md 5 e 6)

- **Sfida nella regione** (`TableService.challengeInRegion`, bottone in "La tua posizione"): costa
  `kRegionChallengeCost` (1) azione anche se il bersaglio non è nella regione o ha il Cristallo di fumo attivo
  (stesso messaggio: "non l'hai trovato"), così la posizione non si scopre gratis. Niente rifugi né Ibernazione.
  Il bersaglio riceve `Users.duelRequest` (popup): **Accetta** → `answerDuel` crea la lotta obbligata con
  `distance: far` e avvisa lo sfidante con `forcedBattle.accepted`; **Evita** → perde `kDuelDeclineCost` (1) azione.
- **Sconfitta più leggera in PvP** (solo tavolo): al rifugio con metà PS, senza fase da fermo (`onDefeat(pvp: true)`,
  come Tenacia). Contro NPC resta tutto come prima.
- **Appello della Gilda** (`_guildRollCall` in `_newPhase`): una fase a caso al giorno (`appelloPlan` sullo stato del
  tavolo) scrive `appello` = regione di ogni giocatore ("Nascosto" con il Cristallo di fumo attivo); popup a tutti e la
  spilla lampeggia (`Party.appelloEvent`).

## Cerca, Percezione, strumenti lasciati (pilot-2.md 4.1, 8)

- **Cerca** (`SearchService.search` in `lib/services/search_service.dart`, bottone in `lib/widgets/search_button.dart`): al
  tavolo 1 azione nel tuo settore, dal vivo ogni `kLiveSearchCooldownMinutes` minuti. Si tirano in ordine: Anima Zenit (solo
  impervi al tavolo), uno strumento lasciato da altri, il Quadrifoglio, uno strumento a caso (`kSearchItemChance`, 15%; negli
  impervi `kImperviousSearchItemChance`, 30%). Basta che la partita sia avviata: vale anche in solitario.
- **Strumenti lasciati** (`Party/{code}/dropped`: owner, item, zone, sector): `SearchService.dropItem` dalla scheda
  dello strumento in Borsa (gratis, solo tavolo), `retakeDropped` dal pulsante "Lasciati qui" sotto le azioni del Tavolo (scheda come l'emporio, `lib/screens/dropped_sheet.dart`; non più nella Borsa) (solo chi l'ha
  lasciato e solo se è nel settore). Cerca e Scavo li trovano al `kDroppedFindChance` (50%) prima del tiro normale
  (`takeDropped`, uno a caso tra quelli degli altri). La collezione si svuota a `startGame`.
- **Ricerca passiva** (`SearchService.passiveFind`, chiamata in fondo a `moveTo`): probabilità = Percezione ×
  `kPassiveFindPerPoint` (2%) di trovare uno strumento (prima un lasciato, altrimenti `randomDrop`, senza Fortuna).
  `TableService.perception` = Percezione del Pokémon attivo con i livelli + `kLensPerception` se `lensUntil` è attivo;
  la usa anche la furtività.
- **Lente di ricerca**: oltre alle tracce, al tavolo scrive `lensUntil` = +3 Percezione per `kLensRounds` (2) giri.

## Punti esperienza e livelli

Dopo il pilot del 10 dicembre (`esperienza-livelli.md`). Regole pure in `lib/progress.dart`, servizio in
`lib/services/progress_service.dart`, interfaccia in `lib/widgets/level_card.dart`.

- **PE delle lotte** (a fine lotta, a chi vince e a chi perde, contro chiunque): vittoria su un selvatico (abbattuto o
  catturato) **1**; su un giocatore **3** se non l'avevi mai battuto e non è di livello più basso, altrimenti **1**, con **+1**
  se ha un livello più alto del tuo; su un capopalestra **3** la prima volta nella partita, poi **1**; su un leggendario, il tuo
  leggendario o il Campione **4**; **sconfitta o pareggio 1**. La fuga non dà PE. Il popup di fine lotta li mostra.
- **PE dell'esplorazione** (anche se non trovi nulla): **0,25** per Parla con i locali (una volta per zona al giorno, anche se la
  prova fallisce), Cerca tracce (una volta per settore al giorno) e cambio di zona (al tavolo già limitato a 2 al giorno; dal
  vivo una volta per zona al giorno). `xpExploreLog` sul Pokémon.
- **Livelli** (`kLevelXp`): si parte dal 1, il 2 a 5 PE, il 3 a 12, il 4 a 21, il 5 a 32, il **6** (massimo) a 45.
- **Sali di livello!**: popup (e scheda in cima alla Home finché non scegli; se sali di due livelli scegli due volte):
  **+2 a una statistica** (Atk, AtkSpec, Def, DefSpec, Vel; al massimo **+4 sulla stessa** per partita; fuori dalla lotta Vel
  è anche la destrezza e DefSpec la percezione) oppure **una nuova abilità** (finché il kit non è completo).
- **Dati** sul documento del Pokémon: `gameXpQ` (PE in quarti: 1 PE = 4), `gameLevel`, `gameStatBonus` ({Atk: 2, Vel: 4},
  sommato alle statistiche base in lotta e nella furtività: `BattleService.withLevelStats`), `levelUpPending`, `xpExploreLog`;
  il livello è copiato su `Users/{uid}.gameLevel` (Corsa al titolo, PvP). Tutto si azzera a ogni nuova partita (anche dal vivo).
  `PkmLv` e `PkmExp` restano com'erano (storico).
- **Dove si vedono**: scheda **Esperienza** nella tab Statistiche (livello, barra dei PE, statistiche migliorate; l'icona ⓘ
  accanto al livello apre la tabella **"Come si guadagnano i PE"**, con i valori presi dalle costanti), "Lv 3" accanto al nome
  nella Corsa al titolo, e la sezione "Esperienza e livelli" del manuale.

## Risonanza e scommesse

Da `risonanza-scommesse.md` (10 dicembre), al tavolo e dal vivo. Regole pure in `lib/table/bets.dart` (test in
`test/bets_test.dart`), servizio in `lib/services/resonance_service.dart`, interfaccia in `lib/widgets/resonance.dart`.

- **Quando**: all'inizio di ogni lotta con un giocatore tranne i selvatici (PvP da codice, Sfida, Imboscata, priorità;
  capipalestra di zona e palestre GPS; leggendario dell'evento e personale; Campione). `ResonanceService.start` è chiamato
  da `createForcedBattle`, `joinBattle` e `createGymBattle`.
- **Dati**: un documento per lotta, `Party/{codice}/bets/{battleId}`: combattenti (`a`, `b`: uid, Pokémon, tipo, livello),
  `label` (contro chi, mai il luogo di una lotta tra giocatori o con il leggendario personale), `favorite`, `to` (chi non
  combatte), `stakes`, `open`, `settled` e l'esito (`winnerSide`, `payouts`, `toFighter`, `toBank`). Fa da risonanza e da
  lavagna insieme (al posto degli eventi `resonance` / `resonanceEnd` del documento). Si cancella a ogni nuova partita
  (le monete si azzerano comunque).
- **Popup "Risonanza!"** (`GamePopupsWatcher`, fissabile) a chi non combatte e non è in un'altra lotta (non si interrompe:
  gli resta la spilla), con i due combattenti, i PS dal vivo, la lavagna e la puntata. A fine lotta "La risonanza si
  spegne" con l'esito.
- **Scommesse**: da `kBetMin` (1) a `kBetMax` (3) monete, una per lotta, solo chi non combatte, non costa azioni, da
  qualsiasi posto. Aperte fino alla fine del primo turno (`turn_number` ≥ 1; `processTurn` mette `open: false`, e la
  transazione di `ResonanceService.bet` controlla anche la lotta). Le monete si tolgono subito.
- **Totalizzatore** (`settleBets`, chiamato da `BattleService._fightOver` in transazione con `settled`):
  - chi ha puntato sul vincitore si divide il piatto in proporzione, per difetto; il resto al combattente vincitore se è
    un giocatore, altrimenti resta a Gustaf;
  - **favorito dimezzato**: il favorito è chi ha almeno una mossa superefficace sull'avversario quando l'altro non ne ha
    (`favoriteSide`, fissato all'inizio); se vince, chi ha puntato su di lui prende metà del guadagno (per difetto);
  - nessuno sul vincitore: se è un giocatore prende tutto il piatto; se ha vinto un capopalestra, il Campione o un
    leggendario ognuno riprende **metà** della puntata, per eccesso (decisione del 12 dicembre);
  - senza vincitore (Cristallo di fumo, pareggio): tutti rimborsati.
- **Dove si vede**: scheda "Lotta in corso" in cima alla tab Tavolo (`ResonanceStrip`, non per chi combatte); riga
  "Sulla lavagna: 5 su di te, 2 contro" nella schermata di lotta (`BoardLine`); la **spilla della Gilda** (`GuildPin`)
  nella barra in alto, a sinistra, accanto al riquadro della fase del giorno (`PhaseIcon`), visibile da ogni tab: spenta, pulsa veloce (scommesse aperte, 1 s), lenta
  (chiuse, 2,5 s), un lampo a fine lotta, accesa fissa se combatti tu; con `disableAnimations` niente pulsazione.
  Toccandola si apre la lavagna della Gilda (`showGuildBoard`): lotte in corso e ultime 5 finite.
- **Icone**: `assets/images/icons/spilla.png` (rosa dei venti, colorata con il colore identificativo del giocatore, `Color` del Pokémon) e `spilla_cristallo.png` (la stella,
  sfondo reso trasparente, colorata dal grigio-azzurro all'azzurro acceso).
- Scommettere non dà PE.

## Abilità dei Pokémon

Progetto completo (regole, famiglie, note di bilanciamento) in [`abilita.md`](abilita.md). Le regole valgono
identiche al tavolo e dal vivo: l'unità è il **giro** (al tavolo una fase del giorno, dal vivo `roundMinutes` minuti), lo
stesso contatore (`state.round`) degli eventi di zona. Definizioni e regole in `lib/abilities.dart`, Firestore in
`lib/services/ability_service.dart`, interfaccia in `lib/widgets/abilities_card.dart`.

- **Famiglie** (`lib/families.dart`, seconda versione di `abilita.md`): 11 famiglie (`kFamilies`: Psico e Spettro formano la famiglia Spirito, separata da Arcano), ogni tipo in una sola.
  Ogni famiglia ha 3 abilità principali (2 attive e 1 passiva) più quelle della prima versione dei suoi tipi. Il Pokémon ha **un solo tipo** (`PkmTypePrim`): alla creazione si
  sceglie la famiglia e poi il tipo; `PkmTypeSec` non si scrive più e al login viene tolto ai Pokémon che lo avevano
  (`Session.reload`). **Riserva** (`abilityPool`): tutte quelle della famiglia, più quelle del compagno (`companionPool`, al massimo
  una presa). **Kit completo**: al massimo `kMaxActives` (2) attive e `kMaxPassives` (1) passiva.
- **Compagno** (solo al tavolo, `CompanionService`): ogni cattura riuscita va in
  `Users/{uid}/Pokemon/{pk}/gameCatches/{id}` (`name`, `type`, `family`, `zone`, `round`), cancellate a ogni nuova partita.
  Nella tab Statistiche la scheda **Catture** (`widgets/catches_row.dart`): toccando una cattura di un'altra famiglia si
  stringe un legame (`companionCatchId`, `companionFamily` sul Pokémon; non costa azioni). Da allora `badgeReward` aggiunge
  alle 2 carte della famiglia una **terza carta** del compagno (bordo azzurro e cristallo); presa quella
  (`companionAbility`) il legame è definitivo.
- **Creazione**: per ogni famiglia si vedono solo le passive (le attive si scoprono in gioco) e debolezze e resistenze
  dei suoi tipi (`kTypeWeak`/`kTypeResist`); le statistiche si danno con uno slider 0–`kStatMax` per statistica (totale
  `kStatPointsTotal`).
- **Tipo delle mosse** (`moveTypeModifier`, `lib/table/type_chart.dart`): qualsiasi tipo, anche con la Pergamena. In lotta, solo
  per i giocatori, +`kSameTypeMoveBonus` (1) al danno se la mossa è del tipo del Pokémon, −`kOtherTypeMoveMalus` (1) se è di
  un altro tipo, −`kWeakTypeMoveMalus` (2) se è di un tipo a cui il Pokémon è debole (`Debolezze`); minimo 1.
- **Selvatici per famiglia**: `pickWild(zone)` estrae la famiglia da `kWildFamilyOdds` e poi un tipo della famiglia
  (`wildEncounter.family`/`type`); i profili dei 18 tipi sono in `kTypeProfiles` (`lib/gyms.dart`).
- **Anima Zenit** (`ItemId.anima`): vale una "Nuova abilità" (`AbilityService.onBadge`). Non si compra, non si scambia, non
  esce nei premi casuali, massimo 1 in borsa. Si trova con `ItemService.tryAnima`: `kAnimaSearchChance` (5%) nella Cerca e
  nello Scavo dei settori impervi (solo al tavolo, tirato prima dello strumento normale) e `kAnimaPvpChance` (25%) vincendo
  in PvP contro un giocatore di livello più alto. Si usa dalla borsa (`useAnima`: 1 azione, dal vivo un'attesa); con il kit
  completo dà "Kit completo".
- **Quadrifoglio** (`ItemId.quadrifoglio`): ritira un dado dopo un fallimento. Non si compra, non si scambia, non esce nei
  premi casuali: si trova solo con `ItemService.tryClover` (`kCloverFindChance`, 8%) nella Cerca e in Cerca
  tracce. In lotta: chi ne ha uno tira il dado dell'attacco già in `chooseAction` (`playerX.preDice`); sotto
  `kCloverBelow` (10) scrive `cloverAsk` e `processTurn` aspetta la risposta (`answerClover`: ritira e consuma, oppure
  tieni il tiro); `rollAttack(forcedRaw:)` usa quel dado. Fuori dalla lotta: se l'approvatore dice "No" a una prova
  (`answerCheck`) e chi ha tirato ha un Quadrifoglio, la richiesta resta con `failed: true`; il giocatore sceglie
  (`answerCheckClover`): ritira (`clover: true`, torna all'approvatore, una volta per prova) o accetta il fallimento.
- **Sblocco salendo di livello** (`esperienza-livelli.md`, al posto dello sblocco con i badge). A ogni passaggio di livello si
  apre il popup **"Sali di livello!"**: oltre a "Migliora una statistica" c'è **"Nuova abilità"**, che apre la scelta tra
  `kAbilityChoices` (2) abilità ancora sbloccabili della famiglia (più la terza del compagno); se ne resta una sola si
  sblocca subito. A kit completo resta solo la statistica. Le palestre non sbloccano più abilità.
- **Badge della partita**: `Users/{uid}.gameBadges` (lista delle palestre vinte in questa partita), aggiornato alla vittoria su
  un capopalestra di zona o una palestra GPS. Si azzera a ogni avvio della partita (al tavolo "Nuova partita", dal vivo
  "Avvia/Riavvia la partita"), insieme a monete, tracce e stato delle abilità. Il personaggio riparte come appena creato: dalla Gilda, con la borsa di partenza (`startingInventory`, gli strumenti della partita prima spariscono), PV ed energie piene e nessuno status (`currentHp`, `currentEnergy`, `currentStatus` cancellati). `Users/{uid}.badges` resta lo storico.
- **Stato sul documento del Pokémon**: `abilities` (sbloccate), `abilityOffer` (le 2 in attesa di scelta), `abilityNotice`
  ("Hai sbloccato…"), `abilityOfferNext` (badge vinti con una scelta già in sospeso), `abilityUsedRound` (chiave → giro
  dell'ultimo uso), `abilityActiveUntil` / `abilityActiveKey` (effetto in corso).
- **Uso delle attive**: al tavolo costa 1 azione (passa da `actBlock` come le altre azioni, tipo `ability`), dal vivo un'attesa
  di `kLiveAbilityWaitMinutes` (1) minuto; quelle "di reazione" non costano nulla. Non si può usare se è in ricarica (giro
  attuale − ultimo uso < ricarica: 2, 4 o 8 giri), se un'altra attiva è ancora in corso o se ne hai già usata una in questo
  giro (`abilityBlock`).
- **Dove**: nella Home (tab Statistiche, subito sotto PS ed energie) la scheda **Abilità** con i bottoni delle attive (grigi
  con il motivo: "Pronta tra 2 giri", "Un'altra abilità è in corso"), le passive con il loro testo e gli slot vuoti
  ("Si sblocca con il prossimo badge"); al tavolo gli stessi bottoni anche nella scheda "La tua posizione". Icone provvisorie:
  quelle dei tipi.
- **Effetti delle abilità sulla mappa**: `Party/{codice}/sectorEffects/{id}` → `{kind, zone, sector, owner, untilRound,
  active}` (Gelata, Esca tossica, Rovi, Barricata, Sismo e gli altri effetti che gli altri devono "vedere"); si leggono negli
  stessi punti di trappole, allarmi e settori bloccati e si cancellano a ogni nuova partita.

### Abilità fuori dalla lotta (dove agiscono)

Gli effetti sono raggruppati per punto del codice. Chi usa l'abilità ne è sempre escluso; tutte rispettano rifugi e Cristallo di fumo.
Al tavolo "+1 azione" si paga nello spostamento, dal vivo diventa `kLiveEnterWaitMinutes` minuti di attesa (`updateLivePos`).

| Dove | Abilità |
|---|---|
| **Spostamenti e ingressi** (`moveCost`, `blockedSectors`, `canReach`, `moveTo`, `updateLivePos`; regole in `Mobility`, `lib/abilities.dart`; cosa succede entrando in `AbilityService.onEnter`) | **Fiammata** (zona rovente: +1 azione entrando), **Gelata** (+1 azione nel settore e avviso segreto al proprietario), **Barricata** e **Sismo** (settore bloccato per 1 giro; dal vivo lì non si cerca), **Rovi** (−2 PS, minimo 1, e traccia evidente), **Esca tossica** (il primo che entra è avvelenato: `currentStatus`), **Passo sicuro** (niente costo extra degli impervi), **Nuotatore** (settori sommersi), **Corazza** (frana e Sismo). Le passive **Sangue caldo** (Vulcano), **Nuotatore** (Isola), **Pelle spessa** (Neve), **Statico** e **Correnti ascensionali** (Colline), **Corazza** (Canyon) e **Fotosintesi** (nebbia della Giungla) proteggono per sempre dall'evento di quella zona (`kPassiveImmuneZone`): costo di ingresso, settori bloccati, azioni perse, bonus di tipo, nebbia per il tuo Cristallo risonatore. |
| **Cristallo risonatore, Lente di ricerca** (`ItemService.radarScan`, `useLens`, `weatherRows`) | **Impulso** (Cristallo risonatore sulla tua zona, senza strumento), **Svanire** (invisibile al Cristallo risonatore), **Depistaggio** (chi ti trova vede una zona a caso; dal vivo un punto falso a 100–400 m), **Sciame** (nella zona nessun altro usa Cristallo risonatore, Lente di ricerca, Impulso, Fiuto), **Ombra** (gli altri vedono solo la tua zona), **Mente lucida** (avviso segreto quando un Cristallo risonatore ti vede), **Fiuto** (Lente di ricerca sul tuo settore, senza strumento), **Preveggenza** (eventi di zona dei prossimi 2 giri), **Ricognizione** (eventi e numero di giocatori per zona, senza nomi), **Vedetta** (avviso con il nome quando qualcuno entra nella tua zona). |
| **Tracce** (`ItemService.addTrace`, `moveTo`) | **Pioggia** (tracce della zona a forza 1 e per 1 giro niente bonus Fuoco degli eventi; dal vivo le tracce di ricerca ora hanno anche la zona), **Svanire** (nessuna traccia), **Correnti ascensionali** (il primo ingresso in una zona a ogni giro non lascia traccia: `Users/{uid}.updraftRound`), **Rovi** (traccia di forza 3, anche con la Piuma del silenzio). |
| **Ricerca, strumenti, emporio, monete** | **Racimolare** (+3 monete), **Scavo** (50% di uno strumento, non è un "Cerca"), **Distrazione** (per 1 giro nel tuo settore gli altri non possono usare Cerca), **Fortuna** (25% di un secondo strumento uguale: Cerca, Scavo, PvP, selvatici, eventi, leggendario, palestre; mai la Pergamena; `ItemService.luckyDrops`), **Cliente abituale** (−1 moneta a ogni acquisto, si somma a Contrattare, minimo 1: `priceFor`), **Lega** (borsa da 14: `ItemService.bagLimit`), **Borseggio** (uno strumento a caso, Pergamena esclusa, oppure 3 monete, a scelta, da un giocatore a caso nel tuo settore), **Benedizione** (+8 PS e niente status a te e a chi è nel tuo settore), **Idratazione**, **Sintesi**, **Fotosintesi** (+2 PS a ogni nuovo giro, tavolo e dal vivo). |
| **Trappole** | **Attraversamuri** (non scattano su di te, tavolo e dal vivo), **Sonda** (disattiva nel tuo settore Trappole, Gelata ed Esca tossica degli altri e dice di chi erano; dal vivo usa il settore GPS di ogni trappola). |
| **Sfide tra giocatori** | **Sfida** (lotta obbligata con un giocatore del tuo settore: `BattleService.createForcedBattle`, al bersaglio si apre il popup "Sei stato sfidato!"), **Imboscata** (chi entra nel tuo settore fa aprire il popup **Imboscata** con il bottone *Sfida*: non costa azioni, +2 al dado nel primo turno; `Users/{uid}.ambush`), **Ibernazione** (per 1 giro nessuna lotta tra giocatori per te, +5 PS), **Spavento** (il bersaglio perde 1 azione; dal vivo 2 minuti). |
| **Selvatici** | **Nido** (fuga gratis, 50% di strumento vincendo). |

Gli avvisi segreti (Gelata, Vedetta, Mente lucida, Imboscata, Borseggio, Spavento, Benedizione, Sfida) sono eventi
`Party/{codice}/events` con `type: 'notice'` e `to: [uid]`: compaiono a comparsa solo a chi sono destinati (`GameWatcher`).
Le schermate di movimento (pannello Movimento, mappa) usano la stessa `Mobility` dei servizi, così costi e settori bloccati
mostrati sono quelli veri; nei tuoi settori compare anche "✨ La tua Gelata è qui".

### Abilità in lotta

Quando la lotta parte davvero (`createGymBattle`, `joinBattle`, `createForcedBattle` in `battle_service.dart`) per ogni
giocatore si salvano sul combattente i **modificatori attivi** (`mods`, da `AbilityService.battleMods`): le passive che contano
in lotta, **Ardore** se è in corso e l'effetto "per la prossima lotta entro 2 giri", che lì **si consuma** (oppure scade dopo
2 giri). **Aura del drago** vale solo contro un altro giocatore: contro capipalestra, selvatici e leggendario non si consuma.
Il motore dei turni (`computeTurn`) li applica così (costanti in fondo a `lib/abilities.dart`):

| Abilità | In lotta |
|---|---|
| **Statico** (passiva) e **Aura del drago** | l'avversario parte con −2 energie (`applyStartMods`) |
| **Danza del drago** | +1 al dado per tutto lo scontro |
| **Sangue antico** (passiva) | +2 al dado contro il leggendario; +2 monete a ogni vittoria su un capopalestra |
| **Pugno di ferro** | il primo attacco andato a segno (Debole o Medio) conta come Forte |
| **Ardore** | per 2 giri le mosse Fuoco fanno +1 danno (in tutte le lotte) |
| **Riflessi** | la prima Schiva riesce anche contro un attacco imbloccabile |
| **Rinforzo** | il primo colpo subito è dimezzato anche senza Difesa |
| **Secrezione** | il primo attacco a segno avvelena sempre (Danno nel tempo) |
| **Incanto** | il primo status alterato che ricevi torna all'avversario |
| **Sangue caldo** (passiva) | il tuo Danno nel tempo dura 1 turno in più |
| **Immunità**, **Pelle spessa**, **Lega** (passive) | niente Danno nel tempo / Rallentamento / Debuff (anche quello portato da uno scontro precedente) |
| **Corazza** (passiva) | Difesa dà +2 energie in più (+5 invece di +3) |
| **Tenacia** (passiva) | dopo una sconfitta vai comunque al rifugio, ma senza la fase da fermo: riparti subito con metà PS |
| **Imboscata** | chi tende l'imboscata ha +2 al dado nel primo turno (`firstTurnDice`) |

Gli effetti "la prima volta" segnano sul combattente `used_pugno`, `used_riflessi`, `used_secrezione`, `used_rinforzo`,
`used_incanto`. Tutto finisce nel resoconto del turno. Test: `test/battle_abilities_test.dart`.

### Abilità: scelte di implementazione (da confermare dopo le prime partite)

Dove `abilita.md` lasciava spazio a interpretazioni:
- chi usa un'abilità di settore o di zona non ne subisce gli effetti (Gelata, Fiammata, Barricata, Sismo, Rovi, Esca, Distrazione, Sciame);
- **Corazza** passa anche il **Sismo** ("bloccato come per la frana");
- **Sciame** blocca anche **Impulso** e **Fiuto** (sono un Cristallo risonatore e una Lente di ricerca senza strumento);
- **Distrazione** blocca solo "Cerca": lo **Scavo** non è un "Cerca" e resta permesso;
- **Rovi** lascia la traccia evidente anche a chi ha la Piuma del silenzio e non porta mai sotto 1 PS;
- **Esca tossica** non scatta su chi ha **Immunità** (resta per il prossimo);
- **Spavento** al tavolo fa perdere 1 azione al bersaglio (conta nel limite di 2 azioni perse per fase; con i turni: un'azione in meno al prossimo);
- **Rinforzo** dimezza il primo colpo anche se è imbloccabile; la **Schiva** continua a evitare sempre lo status, come prima;
- **Tenacia** dopo la sconfitta toglie anche lo status alterato;
- nessuna attiva ha il flag "di reazione": la reazione gratuita è il bottone *Sfida* dell'**Imboscata**;
- la **Pergamena** resta legata al primo badge "storico" di quella palestra (`badges`, come lo strumento di oggi), lo sblocco delle
  abilità ai badge della partita (`gameBadges`);
- lo stato delle abilità si azzera con "Nuova partita" / "Avvia o Riavvia la partita" (anche dal vivo); "Rigenera
  capipalestra" nella schermata Palestre non lo tocca.

## Livelli di gioco e posizioni visibili (29 dicembre 2026)

Documenti: `livelli-di-gioco.md` e `posizioni-visibili.md`. Regole pure in `lib/table/levels.dart`. A "Nuova partita" il Master
sceglie il livello (`state.level`, proposto Base; se manca, nelle partite già iniziate, vale Completo). A partita iniziata non
si cambia e le posizioni dipendono solo dal livello. Dal vivo i livelli non ci sono.

| Livello | Come si vince | Posizioni |
|---|---|---|
| **Base** | primo a `kBaseMedals` (3) medaglie | visibili |
| **Avanzato** | 2 titoli segreti + Trova e sconfiggi, senza Fantasma | visibili |
| **Completo** | 2 titoli segreti + Trova e sconfiggi | nascoste (il gioco di prima, invariato) |

- **Base.** Una medaglia per ogni capopalestra (`gameBadges`) e giocatore (`pvpBeaten`, in solitario i rivali) battuto, una per
  avversario; selvatici e leggendario non ne danno; non si perdono. `TitleService.check` conta le medaglie: a una dalla fine
  avvisa tutti ("A Marco manca una medaglia", una volta: `players/{uid}.medalsTold`), a 3 chiude la partita in transazione, così
  il vincitore è uno solo. Con "Fine partita": medaglie, livello, monete. In cima alla scheda Tavolo c'è la barra delle
  medaglie (`MedalsBar`; toccandola si vede chi le ha date). Se la prima partita dura meno di 45 minuti provare con 4.
- **Avanzato.** I titoli restano 9: sono tutti diversi fino a 4 giocatori, da 5 qualcuno si ripete (`assignTitles`).
- **Posizioni visibili** (`openPositions(state)`, `kOpenPositions`; `lib/widgets/open_positions.dart`). Pedine colorate con
  l'iniziale sulla mappa, "Dove sono" sotto le azioni, segno ⚔ dove si lotta. Restano segreti borsa, monete, abilità, titoli.
  - **Spenti** (il codice resta, serve al Completo): furtività e priorità, tracce e segni nel settore, rumore delle lotte,
    Appello (anche come proposta del Consiglio), notizia sul Traffico, Cristallo risonatore, Lente di ricerca, Piuma del silenzio.
  - **Cristallo di fumo**: per 2 fasi nessuno ti può sfidare, ma si vede dove sei. **Sfida nella regione**: elenco di chi si
    può sfidare davvero, gli altri in grigio con il motivo; l'azione si paga solo se la sfida parte. Chi perde contro un
    giocatore non si può sfidare fino alla fine della fase dopo (`pvpRestUntil`). **Cerca tracce e Parla con
    i locali non ci sono** (30 dicembre 2026): il titolo Esploratore chiede solo tutte le regioni in gioco
    (`TitleContext.locals`). **Fuga dal selvatico**: d20 + Destrezza, da `kOpenFleeCd` (15) gratis, sotto 1 azione.
  - **Abilità** (`kOpenAbilitySwap`, sostituite in lettura: sul personaggio resta l'originale): Fiuto → Sintesi, Ricognizione →
    Riflessi, Depistaggio → Incanto, Mente lucida → Attraversamuri; fuori dal documento anche Sciame → Sintesi, Vedetta →
    Riflessi, Svanire → Incanto, Ombra → Immunità. Impulso: prossimo spostamento −1 azione. Pioggia: anche +4 energie. Prima
    dell'avvio il Master vede chi ha l'abilità iniziale sostituita, e chi la ha riceve un avviso.
- Il **manuale** (`manualFor`) mostra solo le regole del livello della partita. Test: `test/levels_test.dart`.

## Torneo (29 dicembre 2026)

Documento: `torneo-app.md`. A "Nuova partita" il Master sceglie **Avventura** o **Torneo** (`state.gameType`, manca = avventura).
Il Torneo è una partita di sole lotte per 4-16 giocatori (o uno solo, vedi sotto): `kTourRounds` (3) incontri in cui lottano tutti e una finale tra i
primi due. Regole pure e valori da tarare in `lib/table/tournament.dart`, Firestore in `lib/services/tournament_service.dart`,
schermata in `lib/widgets/tournament_view.dart`.

- **Dati**: un solo documento `Party/{codice}/tournament/current` (giocatori, lotte, pronostici, podio), cambiato solo in
  transazione. `state.started` resta `false`: mappa, fasi, Gazzetta, Consiglio ed eventi dell'Avventura restano spenti.
- **Abbinamenti** (`drawRound`): a caso, poi tra chi ha le stesse vittorie; niente rivincite se si può evitare; con i giocatori
  dispari uno affronta un capopalestra, mai due volte la stessa persona.
- **Lotte**: stesso motore, con `tournament: true` nel documento della lotta. Personaggio a livello 1, PS ed energie pieni,
  borsa del torneo (`bag`), una sola abilità per famiglia (`kTourAbility`), niente fuga, premi o rifugio. Dopo
  `kTourTurnLimit` (20) turni vince la % di PS più alta; mai un pareggio.
- L'id della lotta è deciso dal torneo (`torneo-{party}-{id}-{n}`): due telefoni insieme ne creano una sola. Il risultato si
  scrive una volta sola (`recordBattle`); `TournamentWatcher` apre la lotta da sola e recupera quelle rimaste a metà.
- **Chi va via**: `leaveTour`. Un finalista è sostituito dal terzo solo se la finale non è cominciata (i pronostici ripartono);
  altrimenti vince l'altro finalista.
- Niente dell'Avventura cambia: monete, PE, medaglie, borsa, abilità, PS, energie e status restano com'erano.
- **In solitario** (30 dicembre 2026): con un solo giocatore nel party si gioca contro `kTourSoloRivals` (7) rivali guidati
  dalla app, creati come quelli dell'Avventura in solitario (`players.{nome}.cpu`), senza strumenti né abilità. La lotta
  contro un rivale funziona come quella contro un capopalestra; quelle tra rivali si giocano in memoria con lo stesso motore
  (`TournamentService.playCpuMatches`) appena si abbina l'incontro. Finale tra due rivali: prima il pronostico, poi "Fai
  giocare la finale". Chi entra nel party a torneo iniziato guarda soltanto.
- Test e simulazioni: `test/tournament_test.dart` (stampa la durata delle lotte e le vittorie per famiglia).

## Schede della lotta in orizzontale (30 dicembre 2026)

Disegno di Ale. Nella lotta in orizzontale la parte sinistra ha due schede (`BattleCard` in `lib/widgets/battle_card.dart`) con la
distanza in mezzo (`BattleDistance`). A sinistra l'arco dei PS (lime, giallo da metà, rosso da un quarto), a destra quello delle
energie, anche dell'avversario; si svuotano dall'alto. In basso lo status alterato, un blocchetto per ogni turno che dura (`BattleCard.statusTurns`): si
colorano uno alla volta, con scritto "Turno 1", "Turno 2"… (toccandoli, il testo intero). Al centro il nome del Pokémon (in alto l'avversario, in basso tu), con sopra i buff attivi. La scheda di chi ha già scelto si illumina. Le misure sono quelle del
disegno (691×313) scalate sull'altezza: sugli schermi bassi le schede si abbassano per starci tutte e due. In verticale e in cima
alla Home restano le strisce (`CombatantStrip`).

## Pausa, cambio giocatore, Master e assenti (30 dicembre 2026)

Documento: `pausa-cambio-giocatore.md`. Solo al tavolo, in Avventura e nel Torneo. Regole pure in `lib/table/pause.dart`,
Firestore in `lib/services/pause_service.dart`, schermate in `lib/widgets/pause_view.dart` (`PauseLayer` sta sopra tutta la app,
anche sopra i popup).

- **Pausa**: `state.paused` = {by, at}. Ogni azione di gioco comincia con `PauseService.check` (o `checkUser`): **una nuova azione
  deve farlo anche lei** (l'elenco è controllato da `test/pause_test.dart`). In più `actBlock`, `concludeBlock` e `settle`
  guardano la pausa. Alla ripresa `voteUntil` si sposta del tempo passato e il conto del selvatico riparte da dov'era. Un turno
  con tutte e due le scelte già inviate si risolve anche in pausa.
- **Presenza**: `players/{uid}.lastSeen` (ora del server) ogni 30 secondi, per tutti i giocatori del telefono. "Collegato" =
  visto da meno di 90 secondi, confrontando con la propria `lastSeen`: gli orologi dei telefoni non contano. Costa letture:
  con 9 telefoni circa 10.000 all'ora.
- **Cambia giocatore**: `Session.switchTo`, schermata coperta `PassPhoneScreen`, giocatori del telefono in
  `phone.players.{party}` (sul browser). A ogni cambio la Home riparte da capo e si puliscono popup, coda e avvisi
  (`clearPlayerMemory`). "Tocca a Marco": `needsAttention`.
- **Stesso giocatore su due telefoni**: la scelta del turno è una transazione (`choiceBlock`); uno strumento in lotta prenota
  prima il turno (`_claimTurn`); risposte alle sfide e alle prove valgono una volta sola.
- **Master**: `becomeMaster` (dopo 3 minuti) e `cedeMaster`; `Party.masterChanges` fa da serratura, il Master è uno solo.
- **Assenti**: `players/{uid}.absent` e `state.absent` {uid: true | 'back'}. `phasePlayers` li esclude: niente attesa, voto,
  approvazione. La lotta in corso si annulla (`cancelBattle`: PS ed energie come prima, scommesse rimborsate, gli strumenti
  usati restano usati). Chi riprende rientra dalla fase dopo (`settle`), subito se non c'è più nessuno in gioco. Una partita
  nuova comincia con tutti.

## I titoli segreti (al tavolo)

Dopo il secondo pilot (`pilot-2.md`, sezione 0) al tavolo le vie della vittoria sono sostituite dai **titoli segreti**
(dal vivo restano le vie, sotto). Regole pure in `lib/table/titles.dart`, servizio in `lib/services/title_service.dart`,
scheda "I tuoi titoli" in `lib/widgets/titles_card.dart` (in cima alla Home).

- **Trova e sconfiggi** (dicembre 2026): oltre ai 2 titoli ognuno riceve una missione, il terzo obiettivo: battere in PvP
  (qualsiasi lotta tra giocatori) dei giocatori precisi, segreti. Quanti: metà dei giocatori per difetto meno 1, almeno 1
  (`huntTargetsCount`: 3-5 → 1, 6-7 → 2, 8 → 3). Assegnati a rotazione (`assignHunts`): ognuno è cercato dallo stesso
  numero di avversari. Sta in `titles` come terza chiave `caccia` (`kHuntTitle`), i bersagli in `huntTargets`; si
  completa con `Users/{uid}.pvpBeaten`. Per vincere servono tutti e tre gli obiettivi. Non si svela vincendo in PvP.

- A "Nuova partita" (`TableService.startGame`, stato `titleMode: true`) ognuno riceve 2 titoli (`assignTitles`): di
  gruppi diversi (Lotta, Esplorazione, Astuzia), al massimo uno difficile (Cacciatore di leggende, Fantasma); fino a 5
  giocatori tutti diversi, da 6 in su ogni titolo al massimo a 2. Su `Party/{codice}/players/{uid}`: `titles`,
  `titlesDone`, `titlesRevealed`. Il Master sceglie anche la durata in giorni (`gameDays`, indicativa: la partita la
  chiude lui con "Fine partita").
- Contatori su `Users/{uid}` (azzerati a ogni partita, `TitleService.resetUserFields`): `catchFamilies` (catture, al
  tavolo), `legendaryBeaten`, `zonesVisited` (`moveTo`), `localsZones` (`requestLocals`, anche se la prova fallisce),
  `betNet` (`ResonanceService.settle`: vincite meno puntata), `stealthWins` (`_checkSpotted` riuscito con altri nel
  settore), `itemsFound` (sotto). Medaglie (`gameBadges`), `pvpBeaten`, monete e `gameLevel` esistevano già.
- **Cacciatore di tesori** (dal 29 dicembre 2026): trova o vinci `kTitleItems` (**4**) strumenti. Contano quelli entrati in
  borsa da Cerca, Cerca tracce, Percezione, Scavo, lotte (PvP, rivali, capipalestra, leggendario, Nido) ed eventi; non
  contano quelli comprati, scambiati, presi con Borseggio o ripresi dopo averli lasciati. Il contatore si scrive con la
  borsa (`ItemService.grant`, `foundFields`), poi `checkFound` controlla il titolo.
- `TitleService.check(party, uid)` (anche via `VictoryService.check`, e dalla scheda "I tuoi titoli" quando vede un titolo
  completato): segna `titlesDone` in transazione, avvisa ("ha completato un titolo", senza dire quale) e scrive
  `Party.titleEvent`, che fa lampeggiare la spilla della Gilda di tutti. Con entrambi completati la partita è vinta.
- Vittoria in PvP: `TitleService.revealOnPvp` svela un titolo a caso dell'avversario.
- Fine partita (`TitleService.endGame`): titoli completati, poi percentuale nel migliore dei titoli che mancano, poi
  livello; si svelano tutti i titoli (popup di fine partita). Il Master la chiude con **Fine partita** negli strumenti
  del Master (tab Tavolo); una nuova partita cancella `Party/{codice}.gameOver`.
- Escono al tavolo (`activeWays` vuoto con `titleMode`): Corsa al titolo, Campione alla Gilda, leggendario personale,
  Titolo da comprare. Le catture restano sempre possibili (servono al Domatore). Il leggendario degli eventi compare
  `kTitleLegendaries` (2) volte; con gli eventi manuali la scheda del Master avvisa finché non è comparso 2 volte.

## La Gazzetta di Zenitia (gazzetta.md)

Al tavolo (anche in solitario), a ogni alba esce la Gazzetta: **1 notizia utile** ("Dalla Gilda") e **2 di colore**
("Voci e curiosità"), da regioni diverse tra quelle in gioco quando si può. Regole pure in `lib/table/gazette.dart`, servizio
in `lib/services/gazette_service.dart`, pagina in `lib/widgets/gazette_view.dart`.

- **Quando**: `GazetteService.publish` in `_newPhase` quando cambia il giorno, e a "Nuova partita" per il giorno 1. Scritta
  una volta sola (transazione) in `Party/{codice}/gazette/{giorno}`, uguale per tutti; `Party.gazetteEvent` fa fare un lampo
  bianco alla spilla. Si apre con un popup dopo quello del cambio di fase e si rilegge dalla lavagna della Gilda ("La
  Gazzetta di oggi") e dalla pill "La Gazzetta" del menu del Tavolo.
- **Pagina**: due sezioni con titolo. "Dalla Gilda" in alto: icona, regione, titolo in evidenza e una riga piccola (`hint`)
  che dice cosa farne. "Voci e curiosità" sotto: più piccole, senza icona.
- **Notizie utili, sempre vere** (un tipo senza dati veri non esce; a caso tra quelli disponibili, evitando il tipo di ieri
  se ce n'è un altro):
  - *Traffico* (dal secondo giorno): la regione con più ingressi ieri, a pari merito una a caso. Gli ingressi da un'altra
    regione si contano in `state.zoneEntries` (in `moveTo` e, in solitario, anche quelli dei rivali), si leggono e si
    azzerano all'alba. Mai nomi, numeri o settori.
  - *Evento in arrivo*: un evento automatico che parte entro `kGazetteSoon` fasi o uno manuale già annunciato dal Master.
    Titolo per evento in `kGazetteEventTitle`, riga dagli effetti veri della scheda (`eventHint`).
  - *Leggendario*: solo se già annunciato a tutti o già comparso (e non ancora battuto). Solo la regione.
  - *Strumento lasciato*: solo la regione, mai il settore né chi l'ha lasciato.
  - *Cronaca* (dal secondo giorno): le lotte di ieri da `Party/{codice}/chronicle` (fine delle scommesse e lotte con i
    rivali): prima chi ha battuto il favorito; sotto chi ha vinto di più alle scommesse. Mai il luogo.
  - *Selvatici* (ripiego): la famiglia più probabile dei selvatici di una regione (`kWildFamilyOdds`). Esce solo se non c'è
    nessun altro tipo, così ogni giorno ha una notizia utile (il primo giorno quasi sempre).
  - *Capopalestra*: non c'è, perché i capipalestra non cambiano settore.
- **Notizie di colore**: 3 per regione (`kGazetteColorNews`), mai due volte nella stessa partita.
- **Edizione completa**: `kGazetteFullPrice` (2) monete, una seconda notizia utile di tipo diverso, solo per chi la compra
  (`buyers`, in transazione: comprando due volte si paga una volta). I Selvatici non si vendono; se non c'è una seconda
  notizia il bottone non compare.
- **Nuova partita** cancella le Gazzette e la cronaca (le notizie già uscite si leggono da lì) e azzera `zoneEntries`.

## Consiglio della Gilda (consiglio-gilda.md, 25 dicembre)

Al tavolo, con almeno `kCouncilMinPlayers` (3) giocatori, a ogni alba (dal primo giorno) dopo la Gazzetta il tavolo vota
**una cosa sola che vale per tutti** fino all'alba dopo. Regole pure in `lib/table/council.dart`, servizio in
`lib/services/council_service.dart`, popup, banner e pannello in `lib/widgets/council_view.dart`. Non in solitario né dal vivo.

- **Apertura**: `CouncilService.open` dentro `GazetteService.publish` (stessa alba, con gli ingressi di ieri prima di
  azzerarli). Scrive `Party/{codice}/council/{giorno}` in transazione: `options` (3, una per gruppo, mai quella vinta ieri),
  `voters` (i giocatori del party), `votes` {uid: indice}, `closed`, `winner`. `Party.councilOpen` = giorno: la spilla
  pulsa in ambra e, chiusa la Gazzetta, si apre il popup. Si rivede dalla lavagna della Gilda.
- **Voto**: un tocco, senza azioni né monete né tempo; si cambia finché è aperto. Durante il voto si vede solo quanti hanno
  votato. Si chiude da solo quando hanno votato tutti, a mano ("Chiudi il voto") quando ha votato almeno la metà, o
  all'alba dopo (senza effetto). Vince la proposta con più voti, a pari merito a caso; senza voti non cambia nulla.
  Alla fine `Party.councilDecided` fa vedere a tutti l'esito con chi ha votato cosa.
- **Effetto**: `state.councilEffect` = {key, zone?, day, used}; vale solo se `day` è il giorno in corso (`councilEffect`),
  si toglie all'alba e a "Nuova partita" (che cancella anche `council`). In cima alla tab Tavolo ("Oggi: ...") e un segno
  🏛️ accanto alla regione nella legenda della mappa.
- **Proposte in gioco** (le altre 5 del documento sono rimandate):
  - *Aiuti*: `guaritori` (+`kCouncilHeal` PS a ogni nuova fase, `_newPhase`), `mercato` (−`kCouncilMarketDiscount` in
    `ItemService.priceFor`, minimo 1, si somma a Contrattare e Cliente abituale).
  - *Viaggi*: `strade` (il primo cambio di regione costa `kCouncilRoadCost`: `Mobility.roadFree` in `moveCost`, poi
    `councilEffect.used`), `tregua` (nella regione niente sfide tra giocatori: `assertCanChallenge` e `challengeInRegion`,
    quindi anche Sfida, priorità e imboscata; capipalestra, selvatici e leggendario restano).
  - *Sfide*: `arena` (+`kCouncilArenaCoins` a chi batte un giocatore nella regione), `appello` (nel pomeriggio, o subito se
    il voto si chiude più tardi, l'appello della regione di ognuno; chi ha il Cristallo di fumo risulta "Nascosto"),
    `caccia` (+`kCouncilCatchBonus` al lancio del Prisma: la difficoltà scende, minimo 1).
  - Tregua e Arena prendono la regione più visitata ieri (a pari merito una a caso), senza dire perché.

## Partita in solitario (dicembre 2026)

Per i test e per far provare il gioco a chi è nuovo. Al tavolo, se nel party c'è un solo giocatore, "Nuova partita"
diventa **Partita in solitario** (`state.solo`, `state.rivals`). Regole pure in `lib/table/rivals.dart`, servizio in
`lib/services/rival_service.dart`, scheda `lib/widgets/rivals_card.dart`.

- **Rivali NPC** (`kSoloRivals` = 3) in `Party/{codice}/rivals/{nome}`: nome da allenatore, Pokémon di tipo a caso con
  `kStatPointsTotal` punti (come un giocatore), 2 mosse come i capipalestra, livello 1. Partono in un esagono a caso fuori
  da Corteluce. Contano come giocatori per i biomi estratti (Hub + giocatori + rivali + 1).
- **A ogni fase** (`RivalService.onNewPhase` in `_newPhase`): con `kRivalMoveChance` (67%) vanno in un esagono vicino della
  mappa (regioni in gioco, settori non bloccati) e lasciano una **traccia** di movimento (`npc: true`), che si legge con Cerca
  tracce, Seguire le tracce, i locali e la Lente. A ogni **nuovo giorno** salgono di un livello (+2 a una statistica, fino al 6).
- **Ti sfidano sempre** quando vi trovate nello stesso settore (entrando tu o arrivando loro): `duelRequest` con `npc: true`,
  accetti (lotta da Lontano) o la eviti perdendo `kDuelDeclineCost` azione. Non nei rifugi, non mentre lotti o sei fermo.
  Li sfidi tu nel settore o con "Sfida un rivale della regione": `kRegionChallengeCost` azione anche se non li trovi.
- **La lotta** è una lotta NPC (`createGymBattle`, `gymId: rival-<nome>`, `rival: nome`) che vale come PvP: monete e
  strumento del PvP, PE di `pvpWinXp` con il livello del rivale, `pvpBeaten` (Duellante, missione); perdendo vale la
  sconfitta del PvP (rifugio con metà PS). Niente scommesse. Il rivale sconfitto va al rifugio della sua regione e per
  `kRivalRestPhases` fase non si sfida.
- **Obiettivi**: 2 titoli senza Scommettitore e Fantasma (il Cacciatore di tesori c'è) (`kSoloExcludedTitles`); Duellante = 3 rivali
  diversi; la missione "Trova e sconfiggi" ha per bersagli dei rivali (`assignSoloHunt`, con 3 rivali uno).
- **Prove**: non c'è chi approva, il d20 lo tira la app (`TableService._soloRoll`) e la scheda dell'esito mostra il tiro; il
  Quadrifoglio ritira subito. Niente voto del tavolo e scommesse.

## Le vie della vittoria

Dopo il primo pilot (`vie-della-vittoria.md`) si vince in uno di quattro modi (la via del Tesoro è uscita con gli
indizi il 29 dicembre 2026); ognuno può cambiare via durante la partita e
**vince con la prima via che completa** (la partita finisce lì). Regole pure in `lib/table/victory.dart`, servizio in
`lib/services/victory_service.dart`.

| Via | Titolo | Condizione | Sfida finale | Stato |
|---|---|---|---|---|
| Cattura | Maestro Pokémon | catture in `winCatches` zone diverse (`Users/{uid}.catches`) | il suo leggendario | pronta (solo al tavolo) |
| Palestre | Campione | `winBadges` medaglie della partita (`gameBadges`) | il Campione alla Gilda | pronta |
| Monete | Magnate | comprare il Titolo alla Gilda (`kTitlePrice`, proposta 40) | nessuna (paga) | pronta |
| Lotta | Il più temuto | battere in PvP `kWinBeatenPlayers` (3) giocatori diversi, o tutti gli altri se siete meno (`Users/{uid}.pvpBeaten`) | nessuna | pronta |

- **Nuova partita (tavolo)**: il Master spunta le vie in gioco (di base tutte) e vede quante **medaglie** e **catture** servono:
  la proposta è **zone in gioco − 2, al massimo 4** (Hub compreso; si ricalcola se cambia i biomi) e la può cambiare con + e −.
  Dal vivo per ora valgono le scelte di base (tutte le vie, soglia proposta su 8 zone = 4). Stato: `state.winWays`,
  `winBadges`, `winCatches`; a ogni nuova partita si azzerano `catches`, `pvpBeaten` e `finalUnlocked`.
- **Corsa al titolo**: in cima alla tab Tavolo una scheda da aprire mostra per ogni giocatore
  l'avanzamento in ogni via ("Medaglie 1/4 · Titolo 50% · Vittorie 1/3"; il Titolo è la percentuale del prezzo,
  per difetto al 25%), in verde le vie completate, e in testa chi è più avanti. Non dice dove si trova nessuno
  (`lib/widgets/race_card.dart`).
- **Sfida finale sbloccata**: quando qualcuno completa Cattura o Palestre arriva a tutti l'avviso "Marco può sfidare il
  Campione" (una volta, `Users/{uid}.finalUnlocked`), così gli altri possono reagire.
- **Fine partita senza vincitore**: classifica per percentuale nella via più avanzata di ciascuno, a pari merito le medaglie,
  poi le monete. Il popup mostra il titolo di chi vince e, per tutti, la via più avanzata.
- **Monete (Magnate)**: alla **Gilda** (dal vivo nell'Hub) la scheda **"Il Titolo di Magnate"** in "La tua posizione": costa
  **`kTitlePrice` (40) monete**, non costa azioni, chi lo compra **vince** (`VictoryService.buyTitle`). Contromosse:
  vincendo in **PvP** prendi anche il **25% delle monete** dell'avversario (per difetto, al massimo **5**; `kPvpCoinShare`,
  `kPvpCoinMax`) oltre a `kCoinsPvpWin`; il **Borseggio** può rubare **3 monete** invece di uno strumento (scegli tu quando lo
  usi; `kPickpocketCoins`). Il prezzo di 40 è una proposta da tarare con le monete viste nei pilot.
- **Cattura (Maestro Pokémon)**, solo al tavolo (dal vivo non ci sono incontri selvatici):
  - **Incontri**: con la via in gioco, entrando in un settore: cittadino **30%**, selvaggio **60%**, impervio **40%**,
    passaggio **10%**, rifugio e Gilda mai (`kWildChanceBySector`); senza la via resta il 25% dei soli selvaggi.
  - **Selvatici più deboli** (sempre): **15 PS** (`kWildHp`), **20 punti statistica** (`kWildStatPoints`), **2 mosse leggere**
    (Dmg 1–3), tipo della zona. **Abbattuto dà solo 1 PE** (niente monete; con Nido, dopo ogni lotta vinta con un selvatico, anche una cattura, il 50% di uno strumento).
  - **Prisma** (2 monete, in tutti gli empori, 3 nella dotazione iniziale, che a ogni nuova partita torna intera):
    quando il selvatico ha **4 PS o meno** in lotta compare **"Lancia Prisma"** al posto della mossa; riesce con
    **d20 ≥ 15** (`kCatchMaxHp`, `kCatchRoll`). Il d20 lo tira il giocatore al tavolo: la richiesta (`localsRequests`,
    `kind: 'capture'`, `TableService.requestCatch`) va a un altro giocatore a rotazione come le prove dei locali; intanto
    la lotta mostra "Tira il d20 al tavolo" (`battle.catchPending`). La risposta (`answerCheck` → `BattleService.resolveCatch`)
    scrive `catch_ok` sul combattente e il turno si risolve con quell'esito. Se non c'è nessun altro giocatore il dado lo
    tira la app. Riuscita: la lotta finisce, monete del selvatico, niente strumento, una
    cattura per la zona (`catches.{zona}`). Fallita: la palla è persa e il selvatico agisce. `BattleService.throwBall`.
  - **Il tuo leggendario**: con le catture complete compare in un **settore impervio a caso** di una zona in gioco
    (`Users/{uid}.myLegendary`); lo sai solo tu (gli altri ricevono l'avviso, non il posto). Stessa forza del leggendario
    dell'evento, **non si cattura**: batterlo è la vittoria. La scheda "Il tuo leggendario" sta in "La tua posizione".
  - **Simulazione** (`test/battle_length_test.dart`, 800 lotte, giocatore medio da 30 punti con le scelte dei capipalestra):
    vince circa l'82% delle volte perdendo in media circa 12 PS su 30. Contro un selvatico senza tipo superefficace vince
    circa il 95% delle volte, e in circa 7 casi su 10 perde al massimo metà dei PS; con un tipo superefficace (circa 1
    selvatico su 4) vince molto meno spesso.

## Indizi e Babbo Natale segreto: tolti

Il 29 dicembre 2026, dopo il terzo pilot, sono usciti da tutte le modalità (`via-indizi.md`): piazzamento, ricerca, scambi e
PvP degli indizi, tracce vecchie, capopalestra sensore, Cristallo cercatore. Restano solo nella versione di carta (pagina
offline, scheda PDF, Estrazione), in pausa. Nessuna migrazione: `Party/{codice}/clues`, `cluePhase`, `players/{uid}.symbol`,
`.cluesReady`, `.santaFor`, gli scambi con `wantClue`, le tracce con `old: true` e la via `tesoro` in `winWays` delle partite
vecchie si ignorano. Il Cristallo cercatore nelle borse vecchie sparisce alla lettura (`kRemovedItems`).

## Pubblicazione su GitHub Pages (come l'originale)

Il file `.github/workflows/deploy.yml` è già incluso: a ogni `git push` su `main` GitHub ricompila e pubblica il sito
(in Settings > Pages imposta Source = GitHub Actions). In alternativa, a mano:

```bash
flutter build web --release --base-href /companion2/
# copia il contenuto di build/web nella radice del repo companion2 (branch main) e fai push
```

## Struttura

```
lib/
  main.dart                       avvio Firebase + routing login/home
  firebase_options.dart           config web (progetto pokemoncompanion-cc8dc)
  constants.dart                  costanti di gioco, colori dei tipi, costi energia
  services/
    session.dart                  utente + Pokémon attivo
    party_service.dart            party, giocatori, Master
    battle_service.dart           creazione/ingresso battaglia + motore dei turni
    item_service.dart             inventario, effetti, trappole, Cristallo risonatore
    location_service.dart         posizione GPS
    gym_service.dart              generazione capipalestra, avvio, calibrazione, badge
  screens/
    login_screen.dart             Nome Utente + Pokémon
    create_character_screen.dart  crea giocatore e Pokémon (30 punti stat)
    moves_screen.dart             configurazione delle 2 mosse
    home_screen.dart              arco con le 3 tab + statistiche
    party_tab.dart                codice del party, giocatori, lotte con codice
    battle_tab.dart               lobby, attesa, arena
    settings_screen.dart          Gestione Party (Master), cambio party, colore
    inventory_screen.dart         zaino con gli 8 strumenti
    gyms_screen.dart              mappa, lista palestre, avvio gioco e calibrazione (Master)
  widgets/common.dart             icone tipo, immagini Pokémon, snackbar
  widgets/drop.dart               componenti grafici a goccia (DropCard, DropButton, HpBar...)
  theme.dart                      palette e tema chiaro
  widgets/game_status.dart        effetti attivi, osservatore delle trappole e degli avvisi
  items.dart                      definizione e regole degli strumenti
  gyms.dart                       palestre, profili dei tipi, parametri
  widgets/badge_row.dart          badge delle palestre
  mode.dart                       modalità (tavolo/live), regole del tavolo e del live
  services/mode_service.dart      segue la modalità scelta dal Master per il party
  services/live_service.dart      zone GPS, settori, attese del live
  table/                          zone, settori e loro tipi (sectors.dart), eventi di zona, tabella dei tipi
  screens/table_map.dart          mappa a pulsanti del Tavolo e pannello dei settori
  services/table_service.dart     turni, spostamenti, eventi, leggendario
  services/search_service.dart    Cerca, ricerca passiva, strumenti lasciati nei settori
  abilities.dart                  abilità dei Pokémon: le 54 definizioni e le regole (riserva, sblocco, ricariche)
  services/ability_service.dart   abilità: sblocco con i badge, scelta, uso, effetti di settore
  widgets/abilities_card.dart     finestra "Nuova abilità" e bottoni delle abilità
  widgets/game_popups.dart        popup di gioco (avvistamenti, priorità, sfide, cambio di fase, esito della lotta), fissabili
  widgets/search_button.dart      bottone "Cerca"
  screens/table_tab.dart          tab Tavolo, barra dei turni, osservatore
  geo.dart                        distanza e direzione
assets/images/...                 sprite e icone originali
```

## Modello dati Firestore (invariato rispetto all'originale)

- `Users/{UserName}` → `{UserName, actualParty, parties[]}`
  - `Pokemon/{PokemonDocumentID}` → `PkmName, PkmTypePrim, PkmTypeSec, Atk, AtkSpec, Def, DefSpec, Vel, PkmLv, PkmExp, PkmInitialLife, PkmLife, Resistenze[], Debolezze[], Color`
    - `MoveSet/{MoveName}` → `MoveName, MoveType, MoveTypo (Fisico|Speciale), Dmg, Description, AltEffect (Rallentamento|Danno|Debuff), targetStat, AltDmg, AltStatusPerc, altStatus, altStatusName`
- `Tipi/{Tipo}` → `Resistenze[], Debolezze[], altStatus, altStatusName`
- `Party/{codice}` → `{riddleView}`; `players/{userId}` → `{userId, number, joinedAt, numberVisibility, assignedNumber, riddle, isMaster}`
- `Battles/{utente-xxx-HHmm}` → `status (pending|in_progress|playerA_win|playerB_win|draw), turn_number, playerA, playerB, last_turn_log, winnerUid, processing, rewardUnlocked`

## Regole di battaglia (come nel codice originale)

- PS: massimo **30** (`kBaseHp`; erano 40, ridotti dopo il pilot per lotte più brevi: vale anche per capipalestra,
  leggendari e selvatici). **I PS restano tra uno scontro e l'altro** (`currentHp` sul documento del Pokémon): si entra in
  battaglia con i PS con cui si è finito lo scontro precedente (anche dopo una fuga). Dopo una sconfitta il Pokémon è
  esausto a 0 PS e, finita la fase da fermo al tavolo o il recupero dal vivo, riparte pieno. Pozione di cura e Pozione di cura maggiore curano anche
  fuori dalla battaglia, dalla Borsa. La home mostra i PS attuali. Capipalestra e leggendari partono sempre pieni.
- Partenza: 15 energie. Tiro d20 per ogni attacco; la statistica (Atk o AtkSpec) × 0,3
  abbassa le soglie: 1 = Nullo, poi Debole (+0), Medio (+2), Forte (+3), Forte e Imbloccabile (+3, ignora difesa/schivata).
- **La difesa conta** (correzioni-lotta.md, 27 dicembre): le soglie si alzano di (difesa − 6) × 0,15 (`kNeutralDefense`,
  `kDefenseWeight`), con la Costituzione contro le mosse fisiche e lo Scudo magico contro le magiche. Con 6 (o 0, dati vecchi)
  le soglie sono quelle di prima; i massimi passano a 12 / 17 / 19 (erano 9 / 14 / 18), così la difesa alta conta anche contro
  un attacco basso.
- Danno = Dmg mossa + bonus categoria + modificatore elementale (+categoria se debolezza, −categoria se resistenza).
- **Dettaglio della mossa** (`MoveCard` e scheda in orizzontale): dice quante energie servono e il danno con un colpo
  debole, medio e forte, con il bonus o malus di tipo già contato (`moveEnergyLine`, `moveDamageLine` in `constants.dart`,
  `BattleService.ownTypeModifier`). Debolezze e resistenze dell'avversario, eventi e abilità non sono contati.
- **Effetto della mossa in parole** (`BattleService.effectText`, `effectOdds`): cosa fa all'avversario, con i nomi nuovi delle
  statistiche, e "Scatta circa 1 volta su 3 quando colpisci" al posto della percentuale. Le regole non cambiano.
- **Messaggio sulle debolezze**: al primo turno, se un tipo dell'avversario è tra le tue debolezze
  (`BattleService.weakAgainst`), un popup lo dice e propone Strumenti o Abilità (`showWeaknessPopup`, una volta per lotta).
- Costo energia per Dmg 1..7: 1, 2, 4, 7, 9, 10, 11. Difesa: danno dimezzato e +3 energie. Schiva: evita i colpi non imbloccabili.
- **Boost** (al posto della terza mossa proposta in `vie-della-vittoria.md` 7): **una volta per lotta**, scegliendo una mossa
  puoi attivare l'interruttore "Boost": paghi il **doppio delle energie** (`kBoostCostFactor`) e il **danno finale** del colpo
  (dopo categoria, tipo, bonus di zona, Ardore) **raddoppia** (`kBoostDamageFactor`); la Difesa avversaria poi lo
  dimezza come sempre, un colpo Nullo o schivato spreca il boost. Se al momento del colpo non hai più energie per il boost,
  parte il colpo normale. Per ora solo i giocatori (capipalestra, leggendari e selvatici no). Campi `boost` / `used_boost` del
  combattente; regola in `BattleService.computeTurn`.
- **Durata delle lotte** (`test/battle_length_test.dart`): simulazione di 600 lotte tra Pokémon da 30 punti statistica con le
  scelte dei capipalestra. Turni medi: 40 PS ≈ 20, 30 PS ≈ 14 (circa il 28–30% più corte), 30 PS con il boost ≈ 12,5 (circa il
  37% più corte).
- Effetti (probabilità per Dmg ≤1: 0,8 · 2: 0,5 · 3: 0,35 · 4: 0,2 · ≥5: 0): Danno nel tempo; **Rallentamento**: per 3 turni
  niente Schiva (`isSlowed`: la scelta è grigia, `chooseAction` la rifiuta, l'NPC si difende, una Schiva arrivata lo stesso vale
  come Difesa); **Debuff**: per 3 turni −3 a una statistica (`kDebuffValue`, minimo 1), poi torna normale. Le statistiche del
  combattente non si toccano più: il malus si legge dallo status (`battleStat`). Lo status nasce `fresh` e vale dal turno
  dopo (il colpo di A si calcola prima di quello di B: senza, il Debuff di A peserebbe già su B nello stesso turno); a fine
  lotta si salva senza `fresh`. Lo stesso status già attivo (per il Debuff: sulla stessa statistica) rinnova solo la durata,
  senza ripartire `fresh`. Un colpo **Nullo** non dà effetti; Schiva li evita, Difesa no. Lotte vecchie: un Debuff con valore
  diverso da −3 aveva già abbassato la statistica e non si conta di nuovo; uno `slow` con `value` non dà errori.
- **Dado ed energie (deciso, da rivalutare dopo le prime partite).** Il d20 resta com'è: il peso delle statistiche è basso
  (Attacco 12 contro 6: 57% contro 38% sul singolo tiro), ma l'abilità del giocatore sta nella **gestione delle energie**:
  quale mossa usare, quando difendersi, quando schivare.



## Grafica

Stile ispirato alle schede degli strumenti: sfondo chiaro, schede bianche con bordo sfumato, etichetta verticale a sinistra,
foglia/goccia all'angolo e pulsanti "a foglia" (angoli opposti arrotondati). Colori e font in `lib/theme.dart`;
componenti riutilizzabili in `lib/widgets/drop.dart` (`DropCard`, `DropButton`, `HpBar`, `EnergyDrops`, `InfoChip`, `SectionTitle`).
Per cambiare lo stile dell'intera app basta toccare questi due file.

**Etichette delle schede.** Nella home (Statistiche, Debolezze, Resistenze, Badge) l'etichetta sta in alto sopra il contenuto
(`DropCard(labelOnTop: true)`); nelle altre schermate resta verticale a sinistra (`labelOnTop: false`, il valore predefinito).

**Battaglia: come si capisce chi ha cliccato.** Ogni turno ha tre fasi sempre visibili:
1. *Scegli*: tocchi un'azione (mossa, Difesa, Schiva, Pozione di cura). La scheda si evidenzia (bordo spesso, alone, spunta) e **sotto di
   essa si apre una piccola sezione con il pulsante "Conferma"**. Un secondo tocco sulla scheda la deseleziona. Non succede nulla
   finché non premi Conferma.
2. *Attesa*: dopo la conferma le altre opzioni si sbiadiscono, la tua resta evidenziata e la sezione sotto mostra "Scelta inviata"
   e se l'avversario ha già scelto. In alto due indicatori mostrano chi ha scelto.
3. *Risoluzione*: quando entrambi sono pronti compare "Risoluzione del turno…", poi il resoconto e le barre PS si animano.
Le mosse senza energia sono sbiadite con il motivo scritto.

**Battaglia: strisce in alto.** A inizio turno si vedono le schede grandi dei due combattenti; mentre scegli le mosse si
rimpiccioliscono e l'avversario diventa una **striscia fissata in alto** (resta visibile scorrendo: `BattleStripsHeader`,
`CombatantStrip` in `screens/battle_tab.dart`) con PS e l'effetto attivo (icona `assets/images/icons/buff.png` /
`debuff.png`). Il tuo Pokémon non ha una striscia: la barra in alto della Home diventa più spessa (`BattleSelfBar`) e mostra
PS, le tue energie e sotto il buff/debuff attivo. A fine lotta si apre il popup di **vittoria** o **sconfitta**. Cristallo del potere e Cristallo di fumo restano a uso immediato.
La selezione non sposta le schede: il bordo ha spessore fisso e l'evidenziazione è un anello esterno (ombra), che non occupa spazio.

**Energia.** Ogni punto di energia è il glifo angolare `assets/images/energy_full.png` (pieno) o `energy_empty.png` (vuoto),
tinto del colore del tipo. Per cambiarlo basta sostituire quei due PNG (sfondo trasparente, forma nera); il widget è `EnergyPips` in `widgets/drop.dart`.

**Popup di gioco.** Gli eventi che chiedono una scelta o vanno notati si aprono come popup (`widgets/game_popups.dart`,
`GamePopupsWatcher`): "Ti hanno notato!" (Eludi / Cristallo di fumo / Resta allo scoperto), "Hai notato X!" (la priorità:
sfida, abilità, strumenti, lascia stare), "Sei stato sfidato!", Imboscata, cambio di fase del giorno (con gli eventi della
fase), vittoria o sconfitta, nuova abilità. Ogni popup ha **📌 Fissa sullo schermo**: resta come scheda in cima alla Home finché non la
togli (solo per questa sessione); "Chiudi" lo chiude e non si riapre. Al cambio di fase la scheda della fase precedente si
toglie da sola.

**Home.** Cinque pulsanti: Statistiche, Party, Battaglia, Borsa, Mappa.

## Strumenti (zaino)

Ogni giocatore parte con **tutti e 8 gli strumenti, 1 copia ciascuno** (`kStartingInventory` in `lib/items.dart`).
Gli utenti già esistenti ricevono la dotazione al primo accesso. La borsa è il tab **Borsa** della home.
Tutte le durate e i valori sono costanti in `lib/items.dart`.

| Strumento | Dove si usa | Effetto nella app |
|---|---|---|
| Cristallo di fumo | zaino | per 10 min sei nascosto al Cristallo risonatore e non puoi creare/unirti a scontri né essere sfidato |
| Cristallo del potere | battaglia, prima del 1º turno | +4 al dado del giocatore per tutto lo scontro (un 1 naturale resta "Nullo") |
| Cristallo di fumo | battaglia / quando sei in trappola | in battaglia: scontro chiuso subito, direzione casuale, le due squadre non possono riaffrontarsi per 10 min. In trappola: annulla il blocco |
| Trappola | zaino | piazzata nella tua posizione GPS; il primo altro giocatore entro 30 m viene bloccato 5 min (salvo Cristallo di fumo) |
| Pozione di cura | battaglia | cura 8 PS al posto della mossa di quel turno (cura prima dei danni) |
| Cristallo risonatore | zaino | elenca gli altri giocatori con distanza, direzione e "aggiornato X fa" (esclusi quelli con Cristallo di fumo) |
| Pergamena | borsa, fuori dalla lotta | sovrascrive una delle 2 mosse con una nuova (qualsiasi tipo, stesse regole della creazione); costa 1 azione al tavolo, dal vivo 1 minuto di attesa; si consuma solo al salvataggio. Solo come premio della prima vittoria su un capopalestra, massimo 1 in borsa, non si compra né si scambia |

Nuove regole introdotte per far funzionare gli strumenti:
- **Ogni giocatore è un "party"** (la squadra della scheda coincide con l'account).
- **Sconfitta = Pokémon esausto per 5 minuti** dal vivo (non può combattere); al tavolo rifugio e una fase da fermo.
- Il Cristallo risonatore mostra la posizione **al momento dell'uso**, non in tempo reale.

## Strumenti, monete ed Emporio (v8)

Tutte le regole numeriche sono in `lib/items.dart` (costanti `k...`).

**Borsa**: massimo `kBagLimit` (12) oggetti. Si parte con la dotazione `kStartingInventory` e `kStartingCoins` (5) monete. Se la borsa è piena un premio va perso (la app lo segnala).

Borsa ed emporio sono divisi in questi gruppi (`kItemGroups`, `groupItems`).

| Categoria | Strumenti |
|---|---|
| Lotta | **Pozione di cura** (+8 PS), **Pozione di cura maggiore** (+15 PS), **Cristallo dell’energia** (+5 energie), **Fiore purificante** (toglie veleno, rallentamento e indebolimento), **Cristallo del potere** (+4 ai tiri di uno scontro, da dichiarare prima del 1º turno) |
| Mappa | **Cristallo di fumo**, **Trappola**, **Cristallo risonatore**, **Lente di ricerca** (tracce: zone già battute e direzioni degli altri), **Piuma del silenzio** (ignora le Trappole, nessuna traccia, invisibile al Cristallo risonatore), **Cristallo del tempo** (al tavolo agisci subito una volta, anche di fila; dal vivo azzera le attese), **Biglietto** (zone non collegate, solo al tavolo) |
| Cattura | **Prisma** |
| Rari (non si comprano) | **Pergamena** (sovrascrive una mossa; solo premio dei capipalestra, vedi sotto), **Anima Zenit** (una nuova abilità), **Quadrifoglio** (ritira un dado) |
| ~~Cristallo cercatore, del richiamo, del cielo, di guardia, del vigore, Fiore della rinascita, Campanella, Chiave~~ | **Tolti il 29 dicembre 2026** (`kRemovedItems`) |
| ~~Protezioni di bioma~~ | **Tolte il 27 dicembre 2026** (Corda da scalata, Bussola, Tuta da neve, Tuta ignifuga, Zattera, Parafulmine), al tavolo e dal vivo: gli eventi di zona li evitano solo le passive (`kPassiveImmuneZone`). Nelle borse vecchie spariscono alla lettura (`kRemovedItems`, come la Fune) |

**Emporio** (al tavolo: bottone nella scheda "La tua posizione" della tab Tavolo; dal vivo: bottone nella Borsa)
- **Scambio all'emporio** (`ItemService.buy(tradeIn:)`): si può dare in cambio uno strumento della borsa, che vale metà
  del suo prezzo per difetto (`tradeInValue`); il valore si scala dal prezzo dell'acquisto (minimo 0, niente resto) e
  libera il suo posto in borsa. Non si danno in cambio gli strumenti senza prezzo (Pergamena, Anima Zenit).
- Tavolo: ogni zona ha il suo emporio (Pozione di cura, Cristallo di fumo, Fiore purificante, Cristallo dell’energia, **Biglietto**); il **Mercato centrale** con tutti gli strumenti è nella **Gilda** (gli altri settori cittadini dell'Hub hanno l'emporio normale). È aperto solo in un **settore cittadino**: fuori il bottone è grigio e dice in quale settore andare. In "La tua posizione" c'è il bottone grande **Emporio** quando sei in un settore con l'emporio; altrimenti la riga "Emporio più vicino: Settore N (zona)" (`nearestTableShop`).
- Dal vivo: dentro una zona come al tavolo; fuori dalle zone si compra entro `kGymRadiusMeters` da una palestra (tutti gli strumenti tranne il Biglietto).
- Prezzi: `price` di ogni `ItemDef`.

**Come si ottengono**
- *Cerca*: `kSearchItemChance` (15%) di trovare uno strumento.
- Vittoria PvP: `kCoinsPvpWin` monete e `kPvpDropChance` di uno strumento. Primo badge di una palestra (capopalestra di zona o palestra GPS): `kCoinsGymWin` monete + la **Pergamena** (se ne hai già una, uno strumento a caso come prima). Leggendario: 2 strumenti + `kCoinsLegendary`.
- Eventi Mercato/Raccolto (già presenti).
- **Pergamena** (`ItemId.mt`, sprite `assets/images/items/mt.png`, icona Material finché manca): `ItemDef` senza prezzo con i flag
  `buyable: false` (niente emporio), `random: false` (esclusa da Cerca, Scavo, premi PvP, selvatici, eventi, leggendario,
  e Fortuna), `tradable: false` (niente Scambia) e `maxInBag: 1`. Dalla Borsa apre `moves_screen.dart` in modalità
  "sostituisci una mossa": scegli quale delle 2 sovrascrivere e la ricrei; la Pergamena (e l'azione) si consumano solo al salvataggio
  (`ItemService.replaceMoveWithTm`).
- **Scambi** tra giocatori dalla Borsa ("Scambia"): proposta con o senza richiesta in cambio; al tavolo bisogna essere nella stessa zona.
- Nuove partite al tavolo azzerano monete e tracce.

**Tracce (per la Lente di ricerca)**: ogni spostamento e ogni ricerca scrive un documento in `Party/{codice}/traces` (non lo fa chi ha la Piuma del silenzio). Gli scambi stanno in `Party/{codice}/trades`.
Gli strumenti nuovi usano le icone Material finché non aggiungi gli sprite in `assets/images/items/<chiave>.png` (chiavi: lente, passoFelpato, clessidra, elisir, superPozione, antidoto).

## Posizione (GPS)

Usata da Cristallo risonatore e Trappola. Funziona solo con l'app aperta in primo piano e viene salvata
su `Users/{uid}.location` ogni ~20 secondi.

- **Web:** serve HTTPS (GitHub Pages lo è); il browser chiede il permesso.
- **Android:** in `android/app/src/main/AndroidManifest.xml` aggiungi
  `<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>` e `ACCESS_COARSE_LOCATION`.
- **iOS:** in `ios/Runner/Info.plist` aggiungi `NSLocationWhenInUseUsageDescription` con un testo che spieghi l'uso.

## Regole Firestore da controllare

Le nuove funzioni scrivono in `Users/{uid}` (`inventory`, `location`, `repellentUntil`, `koUntil`, `trappedUntil`, `fleeBlocks`)
e nelle sotto-collezioni `Party/{codice}/traps`, `Party/{codice}/events` e `Party/{codice}/tournament`. Se le tue regole sono restrittive, vanno aperte
in lettura/scrittura per gli utenti del gioco, altrimenti vedrai errori di permessi.


## Palestre e capipalestra

Sei palestre (`kGyms` in `lib/gyms.dart`): Biblioteca (Normale), Giardini Estensi (Erba), Piazza Montegrappa (Acqua),
Piazza della Motta (Fuoco), Battistero (Volante), Tribunale (Roccia). Si trovano nel tab **Mappa** della home.

**Avvio del gioco.** Chi ha il ruolo di Master (`isMaster: true` sul suo documento in `Party/{codice}/players/`) vede nella
schermata Palestre la sezione "Avvio e calibrazione" e preme **Avvia il gioco**: per ogni palestra viene creato un capopalestra
casuale ma coerente con il tipo. Dopo l'avvio il Master gioca come tutti gli altri: non governa nulla.
Il pulsante diventa "Rigenera capipalestra" (nuovi Pokémon e mosse; posizioni calibrate e badge restano).

**Cosa viene generato** (profili in `kTypeProfiles`):
- allenatore e Pokémon pescati da liste del tipo (es. Roccia: Onix, Golem, Tyranitar...);
- 30 punti statistica distribuiti con pesi del tipo (Roccia = molta Difesa, Volante = molta Velocità, Fuoco = Attacco Speciale...);
- 2 mosse del tipo, una leggera (Dmg 1-3) e una forte (Dmg 3-5), con effetto alterato coerente (Fuoco = Danno nel tempo,
  Acqua/Volante = Rallentamento, Roccia/Erba = Debuff...);
- debolezze e resistenze dalla collezione `Tipi` (con valori di riserva per i 6 tipi).

**Come combatte.** Il capopalestra sceglie a ogni turno in modo casuale ma "in carattere": Volante schiva spesso, Roccia si
difende, Fuoco attacca quasi sempre. Se non ha energia per nessuna mossa si difende per recuperarla. Usa le stesse regole dei giocatori.

**Sfida.** Serve essere entro 50 m (`kGymRadiusMeters`). La vittoria dà il **badge** della palestra (una sola volta); la sconfitta
mette il Pokémon in recupero per 5 minuti come in ogni battaglia. Gli oggetti (Pozione di cura, Cristallo del potere, Cristallo di fumo) valgono anche qui.

**Coordinate: da calibrare.** Non ho trovato coordinate affidabili online, quindi quelle in `kGyms` sono provvisorie.
Due modi per sistemarle: (1) sul posto, il Master preme **Imposta qui** accanto a ogni palestra; (2) sostituire i valori in
`kGyms` con quelli di Google Maps (tasto destro sul punto > coordinate). Le palestre non calibrate mostrano "Posizione provvisoria".
Nota: la Biblioteca (Via Sacco 9) è dentro Palazzo Estense, accanto ai Giardini Estensi: calibra i due punti ben distinti
(raggio 50 m ciascuno) oppure sposta la palestra Erba più in fondo al giardino.

**Prove da casa.** Imposta `kGymTestMode = true` in `lib/gyms.dart` per sfidare le palestre senza essere sul posto
(poi rimettilo a `false`).

**Mappa.** Usa OpenStreetMap (gratis) con il pacchetto `flutter_map`. I server delle tile pubblici di OSM vanno bene per un
gruppo di amici; per un uso più intenso la loro politica richiede un fornitore di tile dedicato.

Dati Firestore aggiunti: `Party/{codice}/gyms/{gymId}` (palestra + capopalestra), `Party/{codice}.gameStarted`,
`Users/{uid}.badges` (storico) e `Users/{uid}.gameBadges` (palestre vinte nella partita in corso, per le abilità), e nelle battaglie `npc`, `gymId`, `badgeEarned`.

## Differenze volute rispetto all'originale

- Un attacco con energia insufficiente ora **non** infligge danno (nell'originale veniva solo scritto nel log).
- Un tiro di 1 (Nullo) fa davvero 0 danni.
- Il numero del turno nel log parte da 1.

> Nota: il codice passa `flutter analyze` e `flutter build web`; il calcolo di zona e settore dal GPS ha un test
> (`flutter test`). Il gioco dal vivo va ancora provato sul campo.

## Tab Tavolo: nuova disposizione (dicembre 2026)
Con la partita avviata la tab Tavolo (`TableTab._tableView`) mostra solo, dall'alto:
1. **Quello da risolvere subito**: ti hanno notato, incontro selvatico, risposta dei locali, prove da approvare.
2. **Il posto** (`_placeHeader`): regione, posto (Gilda, palestra o tipo di settore), settore, giorno e fase, e
   **"Le tue tracce qui"** con le orme (`assets/images/icons/orma.png`, una per livello: debole, chiara, evidente; vuote in
   bianco trasparente). Toccandolo: regole del settore, emporio più vicino, le tue tracce nella zona (`MyTracesHere`).
   La striscia della posizione in cima alla home (`PositionStrip`) al tavolo non compare in questa tab.
3. **Stato** (`_statusRow`): "Azioni" sopra, poi una riga sottile attaccata ai bordi dello schermo (sul telefono). A sinistra verde **"Puoi agire"** o grigio **"Sei in attesa…"** (con "mancano N giocatori");
   toccandolo, chi si aspetta e perché (`_statusInfo`). Al centro le **azioni** della fase (piene quelle che hai, rosse
   quelle perse). A destra **Riposati**.
4. **Sei schede** (`_actionGrid`): Movimento, Borsa (strumenti), Lotta (sfida nella regione, capopalestra se non sei nel
   suo settore, Campione, leggendari), Cerca (solo strumenti), Indaga (tracce e locali, solo nel Completo), Abilità. Ognuna apre un pannello dal basso;
   se da Lotta o Abilità parte una lotta, il pannello si chiude da solo (`_goBattle`). Icone provvisorie.
   Sotto le schede (`_placeButtons`): **Emporio** se nel settore c'è l'emporio e **Palestra** se c'è il capopalestra
   della zona, **Riposare** nei rifugi, **Scalare** negli impervi; non stanno più nella Borsa e nella Lotta.
   Tutti i bottoni della tab hanno un solo colore (`kTableButtonColors`); solo lo stato è verde o grigio.
5. **Ho concluso la fase**, poi gli eventi della tua zona, il Titolo alla Gilda, la Corsa al titolo, il
   manuale e gli strumenti del Master.

Le lotte che risuonano non sono più nella tab: le trovi nella spilla della Gilda in alto (con il numero).
`kTableUserFields` ora comprende anche `zoneSince`, `gameBadges`, `badges`, `myLegendary` e `coins`: prima mancavano, e
nella tab l'attesa di una fase prima del capopalestra, la medaglia già presa e il tuo leggendario non si vedevano.

## Scheda da stampare per il gioco da tavolo di carta

In fondo alla tab Statistiche, "Scarica la scheda PDF" (`lib/widgets/paper_sheet_card.dart`) crea un foglio A4 da tagliare a
metà: sopra la scheda personale compilata, nello stile del mockup di Ale (schede bianche arrotondate con l'ombra, titoli in
Berkshire Swash come nell'app, testi in Poppins); sotto la scheda viaggio con le 8 regioni. Le mosse non ci sono: si scrivono a mano sulle
schede delle mosse a parte.

- **Statistiche**: per ognuna la linguetta scura con il nome, **Base** compilata (statistica di creazione, senza i punti dei
  livelli della partita online: sul tavolo si riparte dal livello 1), **Bonus** vuoto da scrivere, l'icona e sotto cosa fa
  (`PaperSheetService.kStatHelp`).
- **Energie** (Max 15) e **Punti Vita** (Max: 20 + Costituzione = valore): riquadri dove appoggiare i dadi, con la fiamma e
  il cuore in filigrana.
- **Abilità Passiva** e **Abilità Attivata** della famiglia (testi riscritti per il tavolo, `kPaperAbilityText`), con la
  casella da spuntare (quella iniziale già spuntata) e il riquadro **Ricarica** (fasi, già ridotte dalla Magia).
- In fondo: PE (L2, L3, L4), medaglie, indizi, monete, 1 riga per l'abilità della cattura, borsa (posti) e strumenti.
- Regole pure in `lib/table/paper_rules.dart` (test in `test/paper_sheet_test.dart`); PDF in
  `lib/services/paper_sheet_service.dart` (pacchetti `pdf` e `printing`).
- Font del PDF: titoli in Berkshire Swash (`assets/fonts/BerkshireSwash.ttf`, lo stesso dei titoli dell'app), testi in
  Poppins (`assets/pdf/Poppins-Regular/Medium.ttf`); licenza SIL Open Font License (file `*-OFL.txt`). Si caricano solo
  quando si crea il PDF. Le emoji si tolgono dai testi (`pdfText`).
- Icone in `assets/images/icons/scheda/`, ritagliate dal mockup: `stat_forza.png` (pugno), `energia_filigrana.png`,
  `vita_filigrana.png`. **Provvisorie**: le altre 5 statistiche mostrano l'iniziale finché non arrivano le loro icone
  (`_statIcons`).

## Estrazione (giocare sulla carta, anche senza rete)

Pill **Estrazione** nel menu del Tavolo (solo al tavolo; icona provvisoria). Apre `DrawSheet` (`lib/widgets/draw_sheet.dart`)
con tre estrazioni; le regole sono pure in `lib/table/draws.dart` (test in `test/draws_test.dart`) e non leggono né scrivono
nulla su Firestore, quindi funzionano anche offline (con l'app già aperta).

**Versione offline** (`web/tavolo/`: `index.html`, `sw.js`, `manifest.webmanifest`), pubblicata con la app su
`https://aleben8.github.io/companion2/tavolo/`. È una pagina sola, senza Flutter né Firestore: un telefono in mezzo al
tavolo assegna titoli, bersagli e indizi e poi fa Cerca, Parla con i locali, Guarda un settore, Selvatico e Nuova abilità.
Ha un suo service worker con scope `/companion2/tavolo/` (non tocca quello della app): aperta una volta con la rete,
funziona senza. **A ogni modifica di `index.html` cambia il numero in `const C = 'zenitia-tavolo-vN'` di `sw.js`.**
Le icone le prende da `../icons/`.

- Bottone **Scarica la versione offline** (`OfflineTableButton`, `lib/widgets/offline_table.dart`): sotto
  "Scarica la scheda PDF" (card Gioco da tavolo) e in cima al menu di Estrazione. Apre `tavolo/index.html` (sul web relativo a
  `Uri.base`, sul telefono l'indirizzo intero) con `url_launcher`.
- **Nomi dal party**: il bottone legge i giocatori del party corrente (prima il proprio nome) e li passa nell'indirizzo,
  `tavolo/?nomi=Anna,Bruno` (ogni nome con `encodeURIComponent`). La pagina li salva (`zenitia-tavolo-nomi` in
  localStorage) e li mette già scritti in "Nuova partita"; si possono ancora cambiare. Senza rete passa solo il proprio.
- **Titoli bilanciati** (v4, 28 dicembre 2026, `dealTitles` in `index.html`): ogni giocatore riceve 2 titoli di gruppi
  diversi, uno facile e uno difficile oppure due medi; mai due difficili né due facili, nessun doppione, ogni titolo esce
  con la stessa frequenza. Online invece restano 10 titoli e la regola "al massimo uno difficile" (`assignTitles` in
  `lib/table/titles.dart`, da non toccare).
- **Fase** (v3): riquadro in cima con numero, momento del giorno, avanti e indietro e promemoria dell'alba. In più
  **Strumento a caso**, la schermata **Tutto pronto** (mappa a esagoni, mazzo eventi, partenza) prima di iniziare e un
  **Promemoria** delle regole (alba, regioni vicine, scommesse, ultimo giorno).
- **Lotta** (v5, 28 dicembre 2026): contatore per chi combatte, scelto tra i giocatori più avversari con un nome
  (selvatici, capipalestra). Per ognuno, a mano: PS ed energie (− e +, oppure il numero scritto; le energie partono da 15),
  danno nel tempo (danni a turno e turni) e buff/debuff (statistica, valore, turni oppure "tutta la lotta"). **Fine turno**
  toglie il danno nel tempo dai PS e scala i turni di danno ed effetti; si corregge con − e +. Salvato in `G.B` fino a
  "Fine lotta". Ogni blocco si **ruota** di 45° alla volta (↺ ↻, `c.r`), così chi siede attorno al telefono lo legge
  dritto; `fitRot` lo rimpicciolisce finché il suo ingombro ruotato entra nella larghezza.

- **Un giocatore cerca**: si imposta la sua Percezione e se il settore è impervio; la app tira il d20 e trova qualcosa con
  il risultato fino a 3 + metà Percezione (6 + metà negli impervi, `paperSearchTarget`, come sulla scheda da stampare). Se
  trova, estrae lo strumento tra quelli del gioco di carta (`kPaperFindable`) con i pesi di rarità della app. Gli indizi si
  controllano sul tavolo.
- **Un giocatore incontra un selvatico**: si scelgono regione e settore; la app estrae famiglia e tipo con le probabilità
  della regione (`pickWild`) e un Pokémon di quel tipo (`kTypeProfiles`). Solo il Pokémon: il resto dalle carte.
- **Nuova abilità**: si scelgono la famiglia (o le due famiglie) del giocatore e si spuntano le abilità che ha già; la app
  pesca 2 carte (`kAbilityChoices`) tra le abilità del gioco di carta (`kPaperAbilityText`), il giocatore ne tiene una.

