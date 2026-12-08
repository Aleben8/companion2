# Zenitia — Le cinque vie della vittoria e le altre modifiche dopo il pilot

Nasce dal feedback di Teo sulla partita di prova, con le decisioni dell'8 dicembre. Da implementare con Claude Code dopo `decisioni-bilanciamento.md` (leggere prima `README.md`). I valori in **grassetto** sono proposte da tarare. I punti della sezione 11 ("Da decidere") vanno chiusi prima di implementare la parte che toccano.

## 0. L'idea
Oggi si vince in un modo solo: avere per primi in mano i propri 3 indizi (decisioni 7.6). Teo nota che il gioco ha già cinque stili diversi: spostarsi di continuo, esplorare con calma, cercare gli altri giocatori, sfidare i capipalestra e accumulare monete. Ognuno diventa **una via per vincere**. Il giocatore può cambiare via durante la partita, in base a come va e a cosa fanno gli altri.

| Via | Titolo | Stile | Condizione | Sfida finale |
|---|---|---|---|---|
| 1. Cattura | Maestro Pokémon | si sposta di continuo | catture in N zone diverse (sezione 1) | il leggendario |
| 2. Tesoro | Cacciatore di tesori | esplora con calma | i propri 3 indizi in mano (come oggi) | nessuna |
| 3. Palestre | Campione | va dove sono le palestre | N medaglie della partita (sezione 1) | il Campione alla Gilda |
| 4. Monete | Magnate | accumula e non spende | compra il Titolo alla Gilda | nessuna (paga) |
| 5. Lotta | Il più temuto | caccia gli altri giocatori | batte **3** giocatori diversi in PvP | nessuna |

La via 5 non viene dal feedback di Teo, ma è confermata: si prova al prossimo pilot.

## 1. Regole comuni
- **Vie attive**: a "Nuova partita" il Master spunta le vie in gioco (di base tutte). Così si provano una alla volta, come previsto in decisioni 12.
- **Soglie decise dal Master con una regola di base**: a "Nuova partita", accanto alle vie, il Master vede quante medaglie e quante catture servono. La app propone un valore e lui lo può cambiare con + e − prima di avviare. Valore proposto, per entrambe:

  **soglia = zone in gioco − 2, al massimo 4** (l'Hub conta come zona; ogni zona ha una palestra)

  | Giocatori | Zone in gioco (Hub + giocatori + 1) | Medaglie / catture |
  |---|---|---|
  | 3 | 5 | 3 |
  | 4 | 6 | 4 |
  | 5–9 | 7–8 | 4 |

  Se il Master cambia i biomi prima di avviare, la proposta si ricalcola. Valori salvati in `state.winBadges` e `state.winCatches`.
- **Progresso pubblico**: nella tab Tavolo una scheda **"Corsa al titolo"** mostra per ogni giocatore l'avanzamento in ogni via ("Marco · Catture 2/4 · Medaglie 1/4 · Indizi 2/3 · Titolo 50% · Vittorie 1/3"). Estende la decisione 7.5: tutti vedono chi è vicino a vincere e possono rallentarlo, senza sapere dove si trova.
- **Sfida finale sbloccata**: quando qualcuno sblocca il leggendario o il Campione, arriva a tutti l'avviso "Marco può sfidare il Campione". Gli altri hanno il tempo di reagire (sfidarlo in PvP, Trappola, in futuro la Taglia).
- **Sconfitta nella sfida finale**: le regole normali della sconfitta (decisioni 3), poi si può riprovare. La condizione sbloccata non si perde.
- **Fine partita senza vincitore** (il Master preme Fine partita): la classifica è per percentuale nella via più avanzata di ciascuno. A pari merito contano le medaglie, poi le monete. Lo svelamento del Babbo Natale segreto (7.6) resta.
- Il **Babbo Natale segreto** resta per tutti: ognuno nasconde gli indizi del suo destinatario anche se poi punta a un'altra via. Gli indizi danno anche strumenti e monete, quindi servono a ogni via.

## 2. Via della cattura (Maestro Pokémon)
Premia chi si muove molto. Il costo del muoversi sono le cure: Pozioni da comprare e soste nei rifugi.

**Incontri.** Le regole di movimento **restano come oggi** (al massimo 2 cambi di zona al giorno, `kZoneMovesPerDay`). Per avere abbastanza incontri aumentano le probabilità:
- entrando in una **zona nuova**: **60%** di incontrare un selvatico del tipo della zona (Teo: 50–70%). Non succede se arrivi in un settore cittadino o rifugio (come oggi);
- entrando in un settore **selvaggio**: dal 25% al **50%**;
- entrando in un settore **impervio**: **30%** (oggi nessuno);
- come oggi, si sceglie se affrontarlo o fuggire (1 azione).

**Selvatici più deboli** (oggi hanno "forza simile alla tua")
- **15 PS** (metà di un giocatore, sezione 7), **20 punti statistica** invece di 30, 3 mosse del tipo con Dmg 1–3, generati a caso come i capipalestra.
- Obiettivo di taratura: un giocatore medio lo batte perdendo **al massimo metà dei PS**, a meno che il selvatico non abbia un tipo superefficace contro il suo. Da verificare con una simulazione del motore (`computeTurn`) prima di fissare i numeri.

**Cattura**
- Nuovo strumento **Poké Ball**: **2 monete**, in tutti gli empori, **3** nella dotazione iniziale. Occupa posto nella Borsa.
- Quando il selvatico ha **4 PS o meno**, in lotta compare **"Lancia Poké Ball"** al posto della mossa: riesce con **d20 ≥ 6**. Se fallisce, la Poké Ball è persa e il selvatico agisce.
- Se il selvatico va a 0 PS è esausto e **non si cattura** (si prendono solo le monete). Il giocatore deve indebolirlo senza abbatterlo: è un momento in cui conta gestire le energie e scegliere le mosse deboli (vedi decisioni 8).
- La cattura dà le monete del selvatico (`kCoinsWild`) e **niente** strumento.
- Conta una cattura per zona: servono catture in `state.winCatches` zone diverse (sezione 1).

**Finale: il leggendario**
- Con le catture complete la app fa comparire **il tuo leggendario** in un settore impervio di una zona in gioco. Lo vedi solo tu (gli altri vedono l'avviso, non il posto).
- È diverso dall'evento del leggendario di oggi, che resta com'è (2 strumenti al primo che lo batte). Stessa forza del leggendario dell'evento.
- Batterlo = vittoria.

**Rifugi come Centri Pokémon**: il rifugio fa già da Centro Pokémon (recupero a ogni fase, Riposare). Basta cambiare il nome nei testi se piace di più.

## 3. Via del tesoro (Cacciatore di tesori)
È il sistema degli indizi di `decisioni-bilanciamento.md` 7, senza cambiamenti: ricerca nei settori, locali, tracce vecchie, catena ▲1 → ▲2 → ▲3. Teo chiede di combinare la ricerca con le informazioni dagli abitanti: c'è già, con i locali (7.3) e le tracce vecchie (7.7).
- Vittoria: avere in mano i propri 3 indizi (7.6).
- Cambia solo il nome nella scheda "Corsa al titolo" e il Sensore (sezione 8).

## 4. Via delle palestre (Campione)
Spinge verso luoghi precisi: il settore della palestra di ogni zona.

- Condizione: `state.winBadges` medaglie della partita (`gameBadges`), decise dal Master con la regola della sezione 1.
- **Finale: il Campione** alla **Gilda** (Hub, settore cittadino). Pokémon a **36 punti statistica**, PS pieni come un giocatore (30, sezione 7), 3 mosse forti, tipo casuale. Vale la regola dei capipalestra: si sfida dopo aver passato una fase intera nell'Hub. Batterlo = vittoria. Il nome del Campione si può scegliere (Teo propone Rosso).

**Eventi e palestre** (in `lib/table/events.dart`): rendono il percorso più impegnativo.
- In generale, durante un evento nella sua zona il capopalestra è nel suo elemento: **+2 al dado** per tutto lo scontro.
- **Bufera** (Regione innevata): la palestra è **chiusa** finché dura l'evento.
- **Frana** (Canyon) e **marea** (Isola): la palestra è chiusa se il suo settore è tra quelli bloccati o sommersi (la Chiave: vedi 11).
- La **protezione di bioma** della zona (Tuta da neve, Corda…) annulla il bonus del capopalestra e apre la palestra chiusa. Così le protezioni servono anche a questa via.
- Il Radar meteo e Preveggenza diventano utili per pianificare il giro delle palestre.

Chiude decisioni 11.5 (le palestre servono di nuovo a vincere).

## 5. Via delle monete (Magnate)
- Alla Gilda si compra il **Titolo**: costa **`kTitlePrice`** monete. Comprarlo = vittoria. Non costa azioni, ma serve essere alla Gilda.
- Prezzo: deve corrispondere a circa **3 volte** le monete che un giocatore guadagna in media in una partita senza spendere. Proposta di partenza: **40**, da ricalcolare con i valori reali di `kCoins*` in `lib/items.dart` e con le monete viste al pilot.
- **Contromosse**, altrimenti chi accumula non si può fermare:
  - vincendo in PvP prendi il **25% delle monete** dell'avversario (per difetto, massimo **5**) oltre a `kCoinsPvpWin`;
  - **Borseggio** può rubare **3 monete** invece di uno strumento (a scelta di chi lo usa).
- Nella "Corsa al titolo" le monete si vedono come percentuale del prezzo, arrotondata al 25%.
- La Taglia e l'Asta dell'alba (decisioni 12) si legano bene a questa via: da valutare dopo.

## 6. Via della lotta (Il più temuto)
Confermata per il prossimo pilot.
- Condizione: battere in PvP **3 giocatori diversi** (con 3 giocatori: entrambi gli altri), almeno una volta ciascuno. Contano anche le sfide da priorità, Sfida e Imboscata.
- Le vittorie contro lo stesso giocatore contano una volta sola, così nessuno "si fa" sempre la stessa vittima.
- Si difende chi non vuole combattere: rifugi, Repellente, Eludi. Decisioni 11.1 (chi tiene un indizio altrui non può nascondersi) diventa ancora più importante.
- Al pilot guardare se chi è debole in lotta si diverte meno (obiettivo di `analisi-struttura-gioco.md`).

## 7. Lotte più brevi: 3 mosse e meno PS
Al pilot le lotte duravano troppo. Due modifiche insieme:

**Una mossa in più**
- Alla creazione del personaggio (`create_character_screen.dart`, `moves_screen.dart`) si configurano **3 mosse** invece di 2, con le stesse regole di oggi (tipo, Dmg, costo in energia, effetto alterato).
- Chi ha già un personaggio crea la terza mossa al primo accesso (come la dotazione iniziale degli strumenti): finché non la crea, un avviso in Home lo porta alla schermata delle mosse.
- In battaglia le schede delle mosse diventano 3, più Difesa, Schiva e Pozione: controllare che stiano nello schermo del telefono senza scorrere.
- La **MT** sovrascrive una delle 3 mosse.
- Capipalestra, Campione, leggendari e selvatici hanno 3 mosse anche loro: per i capipalestra una leggera (Dmg 1–3), **una media (Dmg 2–4)** e una forte (Dmg 3–5). La scelta "in carattere" del capopalestra resta com'è.

**Meno PS**
- PS massimi dei giocatori: da 40 a **30**. Capipalestra, Campione e leggendari scendono nella stessa proporzione (da 40 a 30). Selvatici: 15 PS.
- Le cure restano le stesse in valore assoluto, quindi diventano più forti rispetto ai PS. Per non allungare di nuovo le lotte con le Pozioni: **Pozione 10 → 8**, **Super Pozione 20 → 15**, **Riposare +10 → +8**, **rifugio +5 → +4** a fase. `kWaitHp` (3) e Benedizione (+10 → **+8**) si adeguano. Tenacia (metà PS) si adegua da sola.
- Le energie di partenza (15) restano.

**Obiettivo**: lotte circa un quarto più corte. Prima di fissare i numeri, una simulazione del motore (`computeTurn`, `test/`) che misura i turni medi di una lotta tra due Pokémon a 30 punti, prima e dopo.

## 8. Sensore: costa di più e si usa poco
- Il prezzo all'emporio **raddoppia** (`price` del Sensore in `lib/items.dart`).
- Ogni giocatore lo può usare in al massimo **zone in gioco − 3** zone diverse per partita, minimo 1. Con 3 giocatori (5 zone): 2; con 4 (6 zone): 3; con 9 (8 zone): 5. Le zone già usate stanno in `Users/{uid}.sensorZones`; nella Borsa il bottone dice "Sensore: ancora 2 zone". Nella stessa zona lo si può riusare.
- Il Sensore continua a dire quanti indizi ci sono nel settore, come oggi.

## 9. Basta il tempo? (stima su 24 azioni a testa, 3 giorni)
| Via | Cosa serve | Stima |
|---|---|---|
| Cattura | fino a 6 cambi di zona (2 al giorno) al 60%, più selvaggi e impervi; la lotta non costa azioni, la fuga sì | fattibile con 3–4 catture grazie a selvaggi e impervi; controllare al pilot |
| Tesoro | come oggi, con meno Sensore | un po' più lenta |
| Palestre | 3–4 zone × (arrivo + 1 fase di attesa) + Campione | stretta: si arriva verso la fine del 3° giorno |
| Monete | dipende da `kTitlePrice` | da tarare |
| Lotta | trovare 3 persone (Radar, tracce) | probabilmente la più veloce: controllare al pilot |

Con lotte più brevi resta più tempo al tavolo per tutte le vie.

## 10. Ordine di implementazione
1. **Lotte più brevi** (sezione 7): cambia i numeri su cui si tarano selvatici, Campione e leggendario, quindi va fatta per prima. Con la simulazione dei turni.
2. **Sensore** (sezione 8): piccolo.
3. **Base comune**: spunte delle vie e soglie a Nuova partita, scheda "Corsa al titolo", avviso della sfida finale, classifica a Fine partita. Il Tesoro è già pronto.
4. **Palestre + Campione + eventi**: usa codice che c'è già (capipalestra di zona, eventi).
5. **Monete**: Titolo alla Gilda, monete prese in PvP, Borseggio delle monete.
6. **Lotta**: un contatore dei giocatori battuti.
7. **Cattura**: è la parte più grande (nuovo strumento, nuovo bottone in lotta, selvatici più deboli, nuove probabilità d'incontro, leggendario personale). Prima simulare i selvatici.

Alla fine di ogni punto aggiornare il README (Regole di battaglia, Selvatico, Capipalestra, Strumenti, Sensore, Indizi: "Fine e vittoria").

## 11. Decisioni prese e punti aperti
**Prese l'8 dicembre**
- Soglie di medaglie (e catture): regola in base alle zone in gioco, modificabile dal Master a inizio partita (sezione 1).
- Via della lotta: si tiene e si prova.
- Spostamento: resta com'è (2 cambi di zona al giorno). Gli incontri aumentano con le probabilità, non con il movimento.
- Sensore più caro e con un numero massimo di zone (sezione 8).
- Lotte più brevi: 3 mosse e meno PS (sezione 7).

**Da decidere**
1. **Sensore, "zone − 3"**: qui inteso come numero massimo di **zone diverse** in cui usarlo. Se invece si intendeva il numero massimo di **usi** per partita, cambia solo il contatore.
2. **Catture con la stessa regola delle medaglie**: qui si usa la stessa soglia. Confermare.
3. **I Pokémon catturati servono a qualcosa** oltre a contare? Proposta: per ora no, sono solo una collezione.
4. **Chiave e palestre chiuse**: la Chiave apre anche una palestra chiusa da frana o marea?
5. **Più vie insieme**: chi arriva in fondo a due vie nella stessa fase vince alla prima che completa. Va bene così?
6. **Cure ridotte** (sezione 7): confermare i nuovi valori o lasciarli com'erano.
7. Restano aperti i punti 11.1–11.4 di `decisioni-bilanciamento.md`.
