# Zenitia — Decisioni di bilanciamento (tavolo)

Decise dopo l'analisi in `analisi-struttura-gioco.md`. Da implementare con Claude Code (leggere prima `README.md`). Alla fine di ogni punto aggiornare il README, comprese le parti rimaste al vecchio sistema delle fasi (vedi punto 9).

## 1. Lotta e cambio di fase
- Se tutti gli altri hanno finito le azioni della fase e un giocatore è ancora in lotta (capopalestra, leggendario, selvatico o PvP), **la fase passa alla successiva senza di lui**.
- Le azioni che non ha usato nella fase vecchia **sono perse**: niente recupero di PS ed energie (sta lottando, non riposando). Non contano nel limite delle azioni perse (punto 2).
- Nella fase nuova, finché la sua lotta non finisce, **ogni altro giocatore può fare al massimo 1 azione**; poi aspetta. La scheda in cima lo dice: "Aspetta: Marco è in lotta".
- A lotta finita si torna alle regole normali.

## 2. Azioni perse
- **Trappola: 2 azioni perse** (resta così: è un solo oggetto).
- **Al massimo 2 azioni perse per fase** per giocatore, da qualsiasi fonte (Trappola, eruzione, Spavento, eludere o fuggire senza azioni, sconfitta). Quelle in più si scartano: non passano alla fase dopo.
- Restano valide le regole di oggi: prima si perdono le azioni rimaste nella fase, poi quelle della fase dopo; la Fune di fuga contro la Trappola le restituisce.

## 3. Sconfitta (contro chiunque)
Vale contro altri giocatori, capipalestra, selvatici e leggendario. **Prende il posto del "recupero 1 giro"** dopo la sconfitta.
- Il giocatore va subito nel **rifugio della zona in cui si trova** (se la zona non ne ha uno, perché il Master ha cambiato i settori: il rifugio dell'Hub). Lo spostamento non costa azioni e non lascia tracce.
- **Resta fermo per una fase**: perde le azioni che gli restano nella fase in corso; se non ne ha, perde quelle della fase successiva. Conta nel limite di 2 azioni perse per fase.
- Da fermo **può** usare la Borsa (strumenti che non costano azioni), scambiare e fare crafting. **Non può** muoversi, cercare, usare attive né lottare (nel rifugio comunque niente PvP).
- Quando torna ad agire riparte con PS pieni e senza status, come oggi dopo il recupero.
- **Tenacia** (passiva Lotta): va comunque al rifugio, ma senza la fase da fermo, e riparte subito con metà PS.
- **Revitalizzante**: annulla la fase da fermo (il giocatore resta nel rifugio).

## 4. Pulsante "Ho concluso"
- Sempre visibile nella scheda in cima alla tab Tavolo: chiude **la tua fase**.
- Se hai ancora azioni, diventano "stare fermo" (con il recupero di `kWaitHp`/`kWaitEnergy`, come se lo facessi a mano).
- Se sei fermo (sconfitta, Trappola…), la fase **ti aspetta finché non premi "Ho concluso"**: così hai il tempo di usare la Borsa, scambiare o fare crafting. Se sei l'ultimo a non aver concluso, la scheda lo dice agli altri ("Si aspetta Marco").

## 5. Priorità dopo un avvistamento
- La priorità dura **fino alla prossima azione del giocatore notato** (oppure fino alla fine della fase). Non dipende più dalle azioni del gruppo: togliere `kPriorityActions`.
- **Una volta per coppia per fase**: in una fase puoi avere la priorità su una stessa persona una volta sola, anche se la noti di nuovo.

## 6. Approvatore delle prove a rotazione (il Master non approva più)
- Le prove (locali e azioni di settore) non le approva più il Master: le approva **un giocatore a rotazione**, il successivo nell'ordine del party dopo ogni approvazione.
- Si salta chi ha fatto la richiesta e chi è in lotta o fermo.
- L'approvatore vede solo **"Marco: serve 12 o più?"** con Sì / No: niente azione, niente settore, niente modificatori. Così nessuno, Master compreso, ricava informazioni sulle posizioni degli altri.
- Il Master resta solo per la preparazione, per gli eventi manuali e per chiudere la partita.

## 7. Indizi e vittoria (Babbo Natale segreto)

Il gioco nasce come un **Babbo Natale segreto**: chi nasconde i tuoi indizi è il tuo Babbo Natale, e chi sia deve restare segreto fino alla fine.

### 7.1 Assegnazione
- All'inizio della partita la app fa l'estrazione: ognuno è il Babbo Natale di **una sola persona** e riceve indizi da **una sola persona** (nessuno estrae se stesso). Servono almeno 3 giocatori.
- Il Babbo Natale nasconde i **3 indizi** del suo destinatario. Tutti e 3 hanno il suo simbolo (▲1, ▲2, ▲3).
- **Nessuna schermata deve collegare un simbolo a un giocatore**: il giocatore vede solo il proprio simbolo e quello dei suoi indizi da trovare. Gli indizi dichiarati compaiono come "Marco · ▲2" (chi l'ha trovato, non chi l'ha nascosto).

### 7.2 Catena di indizi
- Il testo di ogni indizio aiuta a trovare il successivo: ▲1 → ▲2 → ▲3 → ▲1 (catena chiusa: da qualunque indizio si parta si arriva agli altri).
- **Al tavolo** la app aggiunge al testo, in automatico, il **tipo di settore** dove si trova l'indizio successivo ("Il prossimo è in un settore impervio"), preso da dove il Babbo Natale l'ha davvero nascosto. Il tipo si fissa alla chiusura del piazzamento: se poi qualcuno sposta l'indizio (7.4), l'informazione diventa vecchia. Dal vivo questa riga non c'è.
- Nessun premio in monete per il Babbo Natale.

### 7.3 I locali
Gli indizi sono stati nascosti **prima dell'inizio della partita**, quindi i locali ricordano chi è passato. *Parla con i locali* nella zona in cui sei:
- **Prova riuscita**: per ogni indizio **destinato a te** nascosto nella zona: "Qualche giorno fa ho visto qualcuno con il simbolo ▲ da queste parti". Se non ce ne sono: "Non ho visto nessuno di strano".
- **Riuscita di 5 o più** sopra la CD: anche il tipo di settore ("si è fermato vicino al rifugio").
- Degli indizi destinati ad altri dicono solo quanti sono ("anche altre due persone sono passate di qui"), senza simboli.
- Se un tuo indizio è stato spostato (7.4), i locali citano anche il simbolo di chi l'ha spostato ("…e poi ho visto ■ portarlo via").
- Il resto del racconto dei locali (chi è passato di recente, eventi in arrivo) resta com'è.

### 7.4 Chi trova un indizio non suo
Vede solo simbolo e numero, **mai il testo**. Sceglie:
1. **Lascialo e cerca ancora**: l'indizio resta dov'era e hai un tentativo gratis di trovare uno strumento (30%).
2. **Spostalo**: costa 1 azione; lo nascondi in un altro settore della **stessa zona**. Una sola volta per indizio (poi resta segnato come "spostato").
3. **Prendilo**: viene **dichiarato a tutti** e ricevi lo strumento bonus e le monete (`kCoinsDeclare`), come oggi. Il destinatario può recuperarlo con uno **scambio** o **battendoti in PvP** (chi vince prende un indizio destinato a lui, se l'avversario ne ha).

Non si può tenere un indizio di nascosto: se lo prendi, è dichiarato.

### 7.5 Progresso visibile
- I propri indizi trovati o recuperati sono pubblici come numero: "Marco · 2/3". Così tutti vedono chi è vicino a vincere e possono rallentarlo (spostando i suoi indizi, prendendoli, sfidandolo).

### 7.6 Fine e vittoria
- **Vince chi ha per primo in mano tutti e 3 i suoi indizi.**
- Se nessuno ci arriva, **la partita finisce quando lo decide il tavolo**: il Master preme **Fine partita**. Classifica: indizi propri in mano, poi badge, poi monete.
- A fine partita la app mostra a ognuno **chi era il suo Babbo Natale segreto** (svelamento).

### 7.7 Tracce vecchie (deciso, importante)
Quando il Babbo Natale nasconde un indizio lascia nel settore una **traccia vecchia**: è il segno del suo passaggio prima dell'inizio della partita.
- **La vede solo il destinatario** dell'indizio. Per tutti gli altri non esiste (né Cerca tracce, né Lente, né Fiuto, né Seguire le tracce la mostrano).
- **Cerca tracce** nel settore: "Traccia vecchia di ▲: qualcuno è passato di qui prima che iniziasse tutto".
- **Lente** (o Fiuto): in più dice se **l'indizio è ancora in questo settore** oppure se è stato spostato ("La traccia vecchia di ▲ prosegue: qualcuno ha portato via qualcosa"). Non dice dove.
- **Seguire le tracce** (settore selvaggio) e i locali la contano come una traccia di forza 1.
- **Non si cancella**: non la toccano Pioggia, Cancellare le tracce, Svanire, Passo felpato né il passare dei giri. Sparisce solo quando il destinatario ha in mano quell'indizio.
- **Se l'indizio viene spostato** (7.4) la traccia vecchia resta nel settore di partenza; nel nuovo settore resta solo la traccia normale di chi l'ha spostato (con le regole di oggi: forza, Passo felpato, ecc.).
- **Se un altro lo prende** (7.4 punto 3) la traccia vecchia resta, e la Lente dice che l'indizio non c'è più.
- Dati: un documento in `Party/{codice}/traces` con `old: true`, `clueId`, `to` (uid del destinatario), zona e settore; si crea alla chiusura del piazzamento e si cancella a ogni nuova partita.

### 7.8 Altri aiuti
- **Sensore**: quanti indizi ci sono nel settore, come oggi.
- I capipalestra e i badge **non** danno informazioni sugli indizi.

## 8. Lotta: dado ed energie
Il d20 resta com'è. Il peso delle statistiche è basso (Attacco 12 contro 6: 57% contro 38% sul singolo tiro), ma **l'abilità del giocatore sta nella gestione delle energie**: quale mossa usare, quando difendersi, quando schivare. Si rivaluta dopo le prime partite.

## 9. README da allineare
Parti che descrivono ancora il sistema precedente:
- "Minuti → giri": Trappola = "fermo finché gli altri non fanno 2 azioni" → 2 azioni perse; recupero dopo la sconfitta 1 giro → punto 3;
- scelte di implementazione delle abilità: Spavento "ferma finché il gruppo non fa un'altra azione" → 1 azione persa; Tenacia "niente recupero: riparti subito con metà PS" → punto 3;
- strumenti: Revitalizzante "annulla subito il recupero dopo una sconfitta" → annulla la fase da fermo (punto 3);
- selvaggio: fuga "se non ne hai, la perdi al turno dopo" → nella fase dopo;
- indizi: Cerca indizi "solo nel tuo turno"; mappa: zone colorate "è il tuo turno";
- furtività: priorità che scade dopo `kPriorityActions` azioni del gruppo → punto 5;
- azioni di settore e locali: "il Master vede la CD completa" e "Prove da approvare" / "Richieste ai locali" nella tab del Master → punto 6;
- indizi: oggi ognuno sceglie a chi assegnare i suoi 3 indizi → estrazione del Babbo Natale segreto (punto 7.1);
- tracce: aggiungere le tracce vecchie (punto 7.7) alla sezione "Tracce e informazioni dai locali".
