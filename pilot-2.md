# Zenitia — Secondo pilot (13 dicembre): decisioni e proposte

Pilot con giocatori che non avevano mai giocato a Pokémon. Da implementare con Claude Code (leggere prima `README.md`, `abilita.md`, `vie-della-vittoria.md`, `esperienza-livelli.md`). Ogni punto è segnato:
- **Deciso**: deciso da Ale dopo il pilot;
- **Proposta**: da confermare prima di implementarlo;
- **In discussione**: idea aperta, non implementare.

I valori in **grassetto** sono da tarare.

---

## 0. Obiettivo del gioco: due titoli a testa (Deciso)

Al pilot nessuno aveva chiaro l'obiettivo, nemmeno il Master. Le cinque vie della vittoria (`vie-della-vittoria.md`) erano cinque traguardi diversi con due sfide finali, troppo per chi non conosce il gioco. Ora ognuno ha **un obiettivo personale e chiaro**.

> **A inizio partita ogni giocatore riceve 2 titoli segreti. Vince chi li completa per primo entrambi.**

### 0.1 I 10 titoli

| Gruppo | Titolo | Come si ottiene |
|---|---|---|
| **Lotta** | **Campione** | vinci **4** medaglie (capipalestra battuti per la prima volta) |
| Lotta | **Duellante** | batti **3** giocatori diversi in PvP |
| Lotta | **Cacciatore di leggende** | batti un leggendario |
| **Esplorazione** | **Domatore** | cattura Pokémon di **5** famiglie diverse, di cui almeno una rara (Arcano, Acciaio o Notte) |
| Esplorazione | **Cacciatore di tesori** | trova i tuoi 3 indizi (Babbo Natale segreto) |
| Esplorazione | **Esploratore** | metti piede in tutte le regioni in gioco e parla con i locali in almeno **4** |
| **Astuzia** | **Magnate** | abbi **40** monete in tasca nello stesso momento |
| Astuzia | **Scommettitore** | vinci in tutto **15** monete con le scommesse (guadagno netto) |
| Astuzia | **Fantasma** | entra **5** volte in un settore dove c'è un altro giocatore senza farti notare |
| Astuzia | **Sapiente** | raggiungi il livello **5** |

### 0.2 Come si assegnano
- A "Nuova partita" la app assegna a ogni giocatore **2 titoli di gruppi diversi** (non due di Lotta, per esempio), così tutti devono giocare in due modi.
- **In base al numero di giocatori**: fino a 5 giocatori i titoli sono tutti diversi (10 titoli, 2 a testa). Da 6 in su alcuni titoli si ripetono, al massimo **2 giocatori con lo stesso titolo**: diventano rivali (vince chi lo completa per primo, ma lo possono completare entrambi).
- La app evita di dare a qualcuno **due titoli difficili** insieme (Proposta: Cacciatore di leggende e Fantasma sono "difficili", Sapiente ed Esploratore "facili"; ognuno ne ha al massimo uno difficile). Da rivedere dopo la prossima partita.

### 0.3 Segreti
- Ognuno vede **solo i suoi titoli**, con l'avanzamento ("Campione: 2/4 medaglie"), nella scheda fissa in cima alla Home: **"I tuoi titoli"**.
- Quando qualcuno completa un titolo, la **spilla della Gilda risuona per tutti**: "Marco ha completato un titolo". Si sa che è a metà strada, non quale titolo fosse.
- **Vincere in PvP svela un titolo dell'avversario** (uno a caso tra quelli non ancora svelati). Un motivo in più per sfidarsi (sezione 6).
- Gli altri giocatori vedono di ognuno: quanti titoli ha completato (0, 1 o 2) e i titoli svelati.
- A fine partita si svelano tutti, insieme al Babbo Natale segreto.

### 0.4 Fine della partita
- Vince subito chi completa **entrambi** i titoli.
- A "Nuova partita" il Master sceglie anche la **durata in giorni**. Se alla fine nessuno ha completato i due titoli, vince chi ne ha completati di più; a pari merito, chi è più avanti nel titolo che gli manca (in percentuale); poi il livello più alto.

### 0.5 Note per i titoli
- **Cacciatore di leggende**: il leggendario deve comparire **almeno 2 volte** a partita, anche con gli eventi manuali (la app avvisa il Master se non l'ha ancora inserito a metà partita).
- **Fantasma**: conta un ingresso riuscito nella furtività (Destrezza contro Percezione, sezione 8) in un settore con almeno un altro giocatore; con la Piuma del silenzio non conta.
- **Esploratore**: "parlare con i locali" conta anche se la prova fallisce.
- **Scommettitore**: conta il guadagno netto (vincite meno puntate perse). Da osservare che due giocatori non si accordino (uno perde apposta): le puntate pubbliche e il limite di 3 monete aiutano.
- **Magnate**: le monete spese non contano; deve averne 40 nello stesso momento.

### 0.6 Cosa esce
- Le cinque vie della vittoria come condizioni separate, la scheda "Corsa al titolo", il Campione alla Gilda, il leggendario personale, il Titolo da comprare (`vie-della-vittoria.md` 1, 2, 4, 5, 6): i titoli le sostituiscono.
- Le Stelle della Gilda (proposta del 13 dicembre, non adottata).
- `vie-della-vittoria.md` va riscritto attorno ai titoli.

### 0.7 Dati e codice
- `Party/{codice}/players/{uid}.titles`: lista di 2 chiavi (es. `campione`, `fantasma`), scritta all'avvio; `titlesDone` e `titlesRevealed`. Le regole Firestore devono impedire di leggere i titoli degli altri prima della fine (come per gli indizi, per un gioco tra amici basta nasconderli nell'interfaccia).
- Contatori per giocatore dove servono: `stealthWins` (Fantasma), `betNet` (Scommettitore), `zonesVisited` e `localsZones` (Esploratore), le catture per famiglia (Domatore), `pvpBeaten` (Duellante); medaglie, indizi, monete e livello esistono già.
- Un solo controllo `checkTitles(uid)` dopo ogni evento che può completarli; al completamento l'evento `titleDone` fa risuonare la spilla.

---

## 1. Creazione del personaggio (Deciso)

### 1.1 Statistiche: nuovi nomi, e ognuna serve anche fuori dalla lotta
Chi non conosce Pokémon non capiva "Attacco speciale" o "Difesa speciale". Nuovi nomi, da gioco di ruolo, e una sesta statistica (**Percezione**, sezione 8).

Deciso anche che **ogni statistica serve a qualcosa fuori dalla lotta**: così mettere tutto in una sola statistica e azzerarne un'altra ha un prezzo vero (es. il mago con 10 in Magia e 0 in Forza ha una borsa piccola e fatica nelle prove fisiche). I numeri dell'ultima colonna sono proposte.

| Prima | Ora | In lotta | Fuori dalla lotta (Proposta) |
|---|---|---|---|
| Attacco | **Forza** | colpi delle mosse fisiche | posti nella Borsa = **8 + metà della Forza** (Forza 8 → 12, come oggi); bonus di **metà Forza** alle prove fisiche (Scalare) |
| Attacco speciale | **Magia** | colpi delle mosse magiche | ricarica delle abilità: **−1 giro con Magia 6 o più**, **−2 con 10 o più** (minimo 1 giro) |
| Difesa | **Costituzione** | resiste alle mosse fisiche | PS massimi = **20 + Costituzione** (Costituzione 10 → 30, come oggi) |
| Difesa speciale | **Scudo magico** | resiste alle mosse magiche | **Scudo × 5%** di evitare gli effetti degli altri su di te (Trappola, Gelata, Rovi, Borseggio, Spavento…) |
| Velocità | **Destrezza** | (come la Velocità di oggi) | furtività: entrare in un settore senza farsi notare (diventa direttamente la Destrezza, non più Velocità × 0,5) |
| — | **Percezione** | — | ricerca passiva e accorgersi di chi entra nel tuo settore (sezione 8) |

- **Punti alla creazione**: da 30 a **34** (Deciso). Proposta: **minimo 2 punti per statistica**, così nessuna si può azzerare.
- Nella creazione, accanto a ogni statistica, una riga che dice a cosa serve in lotta e fuori.
- Cambiano solo i nomi mostrati: i campi su Firestore (`Atk`, `AtkSpec`, `Def`, `DefSpec`, `Vel`) restano, per non migrare i dati; la Percezione è un campo nuovo (`Per`). I personaggi già creati ricevono 4 punti da mettere in Percezione (o dove vogliono) al primo accesso.
- I PS massimi dipendono dalla Costituzione: rivedere i valori fissi di `vie-della-vittoria.md` 7 (30 PS per tutti).
- Nei testi della app le mosse "speciali" diventano **mosse magiche** (`MoveTypo` resta `Speciale` nei dati).

### 1.2 Una sola schermata
Statistiche e mosse si creano nella **stessa schermata** del personaggio (oggi le mosse sono in `moves_screen.dart`, separata). Ordine: nome e Pokémon, tipo, statistiche, mosse, abilità iniziale (sezione 2), conferma.

### 1.3 Mosse solo del proprio tipo, torna il tipo doppio
- La scelta del tipo della mossa non era chiara. Ora **le mosse possono essere solo del tipo (o dei tipi) del proprio Pokémon**: niente scelta tra 18 tipi.
- **Torna il tipo doppio**, così chi vuole più varietà nelle mosse sceglie due tipi. Il secondo tipo è facoltativo.
- Famiglie e abilità con il tipo doppio: la riserva comprende le abilità delle famiglie di **entrambi** i tipi (se sono della stessa famiglia, una sola). Kit massimo invariato (2 attive, 1 passiva).
- La **Pergamena** (la vecchia MT) resta l'unico modo per avere una mossa di un altro tipo.

### 1.4 Mosse fisiche e magiche: la distanza in lotta (Deciso)
Al pilot: chi mette 10 in Magia e 0 in Forza e prende solo mosse magiche è molto più forte di chi bilancia. In parte è giusto (un mago non usa la spada), ma mancava la **distanza**: chi attacca con il corpo deve avvicinarsi, chi usa la magia può stare lontano. Insieme agli effetti delle statistiche fuori dalla lotta (1.1), la distanza rende utile essere bilanciati.

**Due distanze: Vicino e Lontano.** Nessun bottone nuovo: si usano quelli che ci sono già.
- In cima all'arena c'è sempre scritto **"Distanza: Lontano"** o **"Distanza: Vicino"**, con un'icona.
- **Mossa magica**: funziona a ogni distanza; **da Vicino ha −2 al dado** (è difficile concentrarsi con qualcuno addosso).
- **Mossa fisica**: da Vicino funziona normalmente; **da Lontano diventa una carica**: **−2 al dado**, ma porta la lotta a **Vicino** (anche se manca il bersaglio).
- **Schiva**:
  - recupera sempre **1 energia** (come Difesa ne recupera 3);
  - se riesce, **chi la usa decide la distanza**: si allontana (Lontano), si avvicina (Vicino) o resta dov'è. Il mago la usa per scappare, il guerriero per accorciare senza caricare.
  - La scelta si fa insieme alla Schiva: toccando Schiva sotto compaiono **"Allontanati"**, **"Avvicinati"**, **"Resta"** (preselezionato), poi **Conferma**, come per le mosse. Così il turno resta di un solo tocco più la conferma.
  - Se nello stesso turno l'avversario carica e tu schivi con successo, vale la tua scelta (hai evitato la carica).
- **Da dove parte la lotta** (lega la distanza alla mappa):
  - sfida nello **stesso settore**, Imboscata, priorità dopo un avvistamento: **Vicino**;
  - sfida dalla **stessa regione** (sezione 6) e selvatici incontrati entrando in un settore: **Lontano**;
  - capipalestra e leggendario: **Lontano** (ti aspettano, li vedi arrivare).
- Chi è **bilanciato** ha sempre una mossa buona per la distanza in cui si trova: è il premio per non azzerare una statistica.
- **Capipalestra e selvatici** scelgono "in carattere": i tipi fisici (Roccia, Lotta, Terra) caricano e restano vicino; quelli magici (Psico, Fuoco, Spettro) restano lontani e schivano per allontanarsi. Nella scelta casuale dell'NPC, le mosse con la penalità della distanza pesano di meno.
- **Codice**: campo `distance` (`near` | `far`) sul documento `Battles/{id}`, impostato alla creazione (`createGymBattle`, `joinBattle`, `createForcedBattle`, incontri selvatici); `computeTurn` applica i −2 al tiro, la carica e il cambio di distanza dopo la Schiva (`dodgeMove`: `away` | `closer` | `stay` nella scelta del turno). Il resoconto del turno lo racconta ("Marco carica e arriva in mischia", "Sara schiva e si allontana").
- Da verificare con la simulazione dei turni (`vie-della-vittoria.md` 7) che un Pokémon tutto Magia non vinca sempre, né perda sempre, contro uno tutto Forza.

---

## 2. Abilità: farle vedere e legarle alle catture (Deciso)

Al pilot nessuno ha usato le abilità.

**La cattura sblocca subito un'abilità**
- Quando catturi un Pokémon, sblocchi **subito** un'abilità della sua famiglia, da usare quando vuoi. Niente più legame né compagno (`abilita.md` 8 esce).
- Proposta: è **un'attiva a caso** della famiglia del Pokémon catturato, tra quelle che non hai già. Se le hai già tutte, nessuna abilità (solo la cattura).
- Popup alla cattura: "Hai catturato un Ponyta! Hai ottenuto **Ardore**", con una riga che dice cosa fa e dove si trova il bottone.
- Le abilità delle catture **non contano nel kit** della propria famiglia, ma se ne tengono **al massimo 2** (Deciso). Alla terza la app chiede quale lasciare.
- Valgono le regole comuni: un'attiva per giro, ricarica, 1 azione.

**Farle vedere**
- **Abilità fin dall'inizio** (Deciso): alla creazione il giocatore sceglie subito **una delle 2 attive** della sua famiglia. Le altre arrivano con i livelli.
- **Barra delle abilità** (Proposta) sempre visibile nella tab Tavolo, sotto "La tua posizione": un bottone grande per ogni attiva, con icona, nome e stato ("Pronta", "Tra 2 giri"). Toccando a lungo si legge cosa fa. La prima volta che un'abilità è pronta, il bottone brilla finché non la usi o la apri.

---

## 3. Movimento e cattura (Deciso)

### 3.1 Cambiare regione costa 2 azioni
- **Spostarsi in un'altra regione costa 2 azioni**, sempre. **Nessun limite di cambi al giorno** e nessuna attesa tra un cambio e l'altro (spariscono `kZoneMovesPerDay` e `kZoneMoveGap`).
- Spostarsi tra settori della stessa regione resta **1 azione**.
- Con 2 azioni per fase, cambiare regione occupa la fase intera. Per questo il cambio di regione costa sempre 2: i costi extra (settore impervio, bufera, eruzione, Fiammata) **non si sommano all'arrivo**. Si arriva nel settore di passaggio o in un settore normale a scelta; i costi extra si pagano solo quando ci si sposta dentro la regione (per esempio per entrare nel settore impervio).
- Biglietto, treno e traghetto: stesso costo (2 azioni), ma verso regioni non collegate.
- Da rivedere: la regola dei capipalestra "una fase intera nella regione prima di sfidarlo" (con 2 azioni per arrivare, forse basta essere arrivati).

### 3.2 Mappa vera e limiti chiari
- La mappa del mondo (`mappa-mondo.md`) diventa la **schermata di movimento**: si tocca una regione sulla mappa per andarci, poi il settore.
- Sulla mappa: le regioni dove puoi andare adesso sono illuminate con il costo ("2 azioni"); le altre sono grigie e, toccandole, dicono **perché** ("Non collegata: serve un Biglietto da un settore di passaggio", "Ti servono 2 azioni, ne hai 1").
- Le strade tra le regioni collegate si vedono disegnate.

### 3.3 Cattura: la difficoltà è uguale ai PS del selvatico
- I selvatici hanno **20 PS** (non più 15: 5 PS in più cambiano poco e rendono i conti facili).
- **CD della cattura = PS attuali del selvatico.** A vita piena serve 20, a 12 PS serve 12, a 3 PS serve 3.
- Il tiro si può fare **in qualsiasi momento** della lotta con un selvatico. Sul bottone c'è sempre scritto il numero da fare: "Lancia il cristallo: serve 12".
- Se fallisce, il Cristallo di cattura è perso e il selvatico agisce. Un selvatico a 0 PS non si cattura più.
- Sostituisce la soglia dei 4 PS e i 15 PS dei selvatici in `vie-della-vittoria.md` 2 e 7.

---

## 4. Strumenti (Deciso)

### 4.1 Lasciare strumenti nei settori
- Dalla Borsa si può **lasciare uno strumento** nel settore in cui sei (non costa azioni).
- Chi cerca in quel settore (Cerca, Scavo o la ricerca passiva, sezione 8) lo può trovare. Così aumenta quello che si trova in giro, e diventa un modo per fare regali o lasciare esche.
- Proposta: lo strumento lasciato si trova al **50%** con Cerca, prima del tiro normale. Chi l'ha lasciato lo può riprendere. Si cancella a "Nuova partita".

### 4.2 Via il crafting
- Il crafting esce dal gioco (non si capiva a cosa servisse). La Gilda resta con l'emporio centrale (e il banco di Gustaf).
- L'abilità **Forgia** (Acciaio) esce e al suo posto c'è **Rinforzo** (Deciso): nella prossima lotta entro 2 giri il primo colpo che subisci è dimezzato. È già scritta nel codice e spenta (`abilita.md` 11).
- Pozione di cura maggiore, Cristallo del vigore e Fiore della rinascita si comprano all'emporio della Gilda.

### 4.3 L'emporio si trova subito
- Quando sei in un settore con l'emporio, in "La tua posizione" compare un **bottone grande "Emporio"** che apre l'emporio.
- Quando non ci sei, al suo posto una riga: "Emporio più vicino: Settore 1 (Fumaria)", toccandola apre la mappa su quel settore.

### 4.4 Nuovi nomi (Deciso)
I nomi dei giochi Pokémon non dicevano nulla ai nuovi giocatori. Nuovi nomi legati all'ambientazione (i cristalli di richiamo e le erbe dei guaritori):

| Prima | Ora |
|---|---|
| Guanto | **Cristallo del vigore** |
| Caramella Rara | **Cristallo del potere** |
| Revitalizzante | **Fiore della rinascita** |
| Pozione | **Pozione di cura** |
| Super Pozione | **Pozione di cura maggiore** |
| Repellente + Fune di fuga | **Cristallo di fumo** (un solo strumento, vedi sotto) |
| Radar | **Cristallo risonatore** |
| Elisir | **Cristallo dell'energia** |
| Antidoto | **Fiore purificante** |
| Amuleto | **Cristallo di guardia** |
| Trappola | Trappola (resta) |
| Allarme | **Campanella** |
| Calmanella | **Cristallo del richiamo** |
| Lente | **Lente di ricerca** |
| Sensore | **Cristallo cercatore** |
| Radar meteo | **Cristallo del cielo** |
| Passo felpato | **Piuma del silenzio** |
| Clessidra | **Cristallo del tempo** |
| Poké Ball | **Cristallo di cattura** (nome da confermare) |
| MT | **Pergamena** |
| Chiave, Biglietto, Corda, Bussola, Tute, Zattera, Parafulmine | restano |

**Cristallo di fumo** (Repellente e Fune di fuga in uno): fuori dalla lotta, per **2 giri** sei nascosto al Cristallo risonatore e nessuno ti può sfidare; in lotta o dentro una Trappola, fuggi subito. Si consuma in entrambi i casi.

- I cristalli sono tanti: per riconoscerli serve che ogni cristallo abbia un colore diverso nell'icona.
- Nella Borsa ogni strumento ha sotto il nome una riga che dice **quando usarlo** ("Prima di una lotta", "Fuori dalla lotta", "In lotta"), perché al pilot non si capiva quale usare.
- Cambiano i nomi mostrati, non le chiavi in `lib/items.dart` (`ItemId`), così le borse esistenti restano valide.

---

## 5. Risonanza una volta al giorno (Proposta)
- Oltre alla risonanza delle lotte (`risonanza-scommesse.md`), **una volta al giorno**, in una fase a caso, le spille di tutti risuonano da sole e mostrano **la regione di ogni giocatore** (non il settore). Nella storia: la Gilda fa l'appello dei suoi membri.
- Popup "Appello della Gilda" a tutti, e la spilla pulsa. Chi ha il Cristallo di fumo attivo risulta "Nascosto".
- Serve a far incontrare i giocatori (sezione 6): sapere che due persone sono nella stessa regione fa nascere le sfide.

## 6. Più interazione tra giocatori (Proposta)
Al pilot nessuno ha lottato contro un altro giocatore; si è interagito solo con le scommesse. Le cause probabili: non si sa dove sono gli altri, per sfidarsi bisogna essere nello stesso settore (capita raramente), e battere un altro giocatore non serve a vincere.

1. **I titoli** (sezione 0): vincere in PvP **svela un titolo** dell'avversario, e il Duellante ha bisogno di battere 3 giocatori. Chi ha completato un titolo (la spilla lo annuncia) diventa un bersaglio.
2. **Sfidare nella stessa regione**: basta essere nella stessa **regione**, non nello stesso settore. Costa **1 azione**; non nei rifugi né contro chi ha il Cristallo di fumo attivo. Chi è sfidato può accettare o pagare per evitarla (proposta: **2 monete** allo sfidante, o perde 1 azione). La lotta parte da Lontano (1.4).
3. **Appello della Gilda** (sezione 5): una volta al giorno si sa in che regione sono tutti.
4. **Sconfitta più leggera in PvP**: perdere contro un giocatore non manda in fase da fermo, solo al rifugio con metà PS. Così si ha meno paura di accettare.
5. **Scommesse**: lo Scommettitore ha un motivo per seguire tutte le lotte; con più lotte tra giocatori c'è più da scommettere.

## 7. Capopalestra che fa da sensore (Deciso)
- Dopo averlo battuto, il capopalestra ti dice **se nella sua regione c'è qualcosa per te**: quanti dei tuoi indizi sono nascosti lì (e, proposta, quanti strumenti lasciati da altri).
- Proposta: lo dice anche le volte successive in cui passi nel suo settore, gratis.
- Cambia `decisioni-bilanciamento.md` 7.8 ("i capipalestra non danno informazioni sugli indizi").

## 8. Nuova statistica: Percezione (Deciso)
- Sesta statistica, **Percezione**: più è alta, più è probabile **trovare qualcosa entrando in un settore**, senza spendere azioni (strumenti, strumenti lasciati, i propri indizi).
- Proposta di numeri: entrando in un settore, probabilità = **Percezione × 2%** (con 5 di Percezione: 10%). I propri indizi si trovano così solo alla metà di questa probabilità, per non togliere peso alla ricerca vera.
- Prende il posto della **percezione** nella furtività (oggi Difesa speciale × 0,5): chi ha Percezione alta nota chi entra nel suo settore.
- Si alza come le altre: con i livelli (`esperienza-livelli.md` 3) e con la **Lente di ricerca**, che diventa uno strumento dell'emporio: **+3 Percezione per 2 giri**.
- Punti alla creazione: **34** (Deciso, 1.1).

---

## 9. Cosa cambia negli altri documenti
- `vie-della-vittoria.md`: da riscrivere attorno ai **titoli** (sezione 0); cattura con CD = PS (3.3); selvatici a 20 PS; PS dei giocatori dalla Costituzione (1.1); i Pokémon catturati danno abilità come nella sezione 2.
- `abilita.md`: torna il tipo doppio (riserva da due famiglie); esce il compagno (sezione 8); Forgia esce, entra Rinforzo; abilità iniziale alla creazione; abilità delle catture (massimo 2); ricarica ridotta dalla Magia.
- `esperienza-livelli.md`: si alza anche la Percezione; nomi delle statistiche; il livello 5 serve al Sapiente.
- `decisioni-bilanciamento.md`: esce il crafting (9); capipalestra e indizi (7.8); la vittoria con i 3 indizi (7.6) diventa il titolo Cacciatore di tesori.
- `risonanza-scommesse.md`: si aggiungono l'Appello della Gilda e la risonanza quando qualcuno completa un titolo.
- `prossimi-passi-companion.md` / eventi: il leggendario compare almeno 2 volte a partita (0.5).
- README: nomi di statistiche e strumenti, creazione, Borsa, emporio, mappa, movimento, Regole di battaglia (distanza, Schiva), Fine e vittoria.

## 10. Ordine di lavoro proposto
1. **Titoli** (sezione 0) con la scheda "I tuoi titoli" in Home: è il problema più grosso del pilot.
2. **Creazione del personaggio** (sezione 1): nomi e effetti delle statistiche, Percezione, una schermata, mosse del proprio tipo, tipo doppio, abilità iniziale.
3. **Distanza in lotta** (1.4): tocca il motore dei turni, insieme alla simulazione.
4. **Nomi e descrizioni degli strumenti**, bottone dell'emporio, via il crafting, Rinforzo (sezione 4): molto testo, poco codice.
5. **Cattura** con CD = PS e **abilità dalle catture** (sezioni 2 e 3.3), barra delle abilità.
6. **Movimento**: 2 azioni per cambiare regione e mappa vera (sezione 3).
7. **Interazione**: sfida nella regione, Appello della Gilda, sconfitta in PvP più leggera (sezioni 5–6).
8. **Capopalestra sensore, Percezione nella ricerca, strumenti lasciati nei settori** (sezioni 4.1, 7, 8).
