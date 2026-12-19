# Zenitia — Prove con racconto e voto del tavolo, timer della fase

Decisi il 19 dicembre. Da implementare con Claude Code dopo i punti di `pilot-2.md` (leggere prima `README.md`, `decisioni-bilanciamento.md` 6 e `pilot-2.md`). Ogni punto è segnato:
- **Deciso**: deciso da Ale;
- **Proposta**: da confermare prima di implementarlo;
- **Rimandato**: non implementare ora.

I valori in **grassetto** sono da tarare.

---

## 1. Prove con racconto e voto (Deciso)

### 1.1 L'idea
Le prove (Parla con i locali e le azioni di settore: Contrattare, Seguire le tracce, Cancellare le tracce, Scalare) oggi sono solo un tiro di dado confermato da un giocatore a rotazione (`decisioni-bilanciamento.md` 6). Diventano un momento di tavolo: **chi fa la prova racconta in una battuta cosa fa, e il tavolo vota**. È interazione diretta e continua, anche tra chi non si incontra mai sulla mappa.

### 1.2 Come funziona
1. Il giocatore sceglie la prova nella app (come oggi, 1 azione).
2. **Racconta ad alta voce, in una frase, cosa fa**, senza dire dove si trova ("offro da bere al vecchio del paese e gli chiedo dei forestieri", non "a Nevalta").
3. **Gli altri votano** nella app, entro **15 secondi**: ognuno può giocare un **voto positivo** (👍), un **voto negativo** (👎) o passare.
4. Ogni 👍 vale **+1 al dado**, ogni 👎 **−1**. Il totale va da **−3 a +3** (oltre non conta).
5. Il giocatore tira il d20, aggiunge il modificatore dei voti e l'esito si conferma come oggi (l'approvatore a rotazione vede solo "Marco: serve 12 o più?", con la CD che già comprende i voti).

### 1.3 I voti sono pochi (Deciso)
- All'inizio della partita ogni giocatore riceve **6 voti positivi e 3 voti negativi**.
- **Quando li ha usati tutti** (0 👍 e 0 👎), ne riceve **4 positivi e 4 negativi**, e così a ogni ricarica successiva. La ricarica è più bilanciata della dotazione iniziale: con più voti negativi in giro il gioco rallenta un po' e chi è in testa si può frenare.
- Così i voti diventano preziosi: chi all'inizio vota male per dispetto **ne paga il prezzo**, perché resta senza voti negativi quando gli servirebbero davvero, e per riaverli deve prima usare anche tutti i positivi.
- Nella app, sotto i bottoni del voto: "Ti restano 4 👍 e 1 👎". Quando arriva la ricarica, un avviso: "La Gilda ti ha dato nuovi voti: 4 👍 e 4 👎".
- Proposta alternativa, da valutare al pilot: la ricarica separata per tipo (finiti i 👍 ricevi 4 👍, finiti i 👎 ricevi 4 👎). È più semplice da capire, ma lascia votare contro di più.

### 1.4 Voti pubblici (Deciso)
- Dopo il voto la app mostra a tutti chi ha votato cosa ("Sara 👍, Luca 👎, Giulia —").
- Il voto diventa un gesto con conseguenze: chi vota contro sa che verrà ricordato, nascono alleanze e vendette ("mi hai dato 👎 ieri, oggi te lo restituisco"). È parte del divertimento al tavolo.

### 1.5 Regole di contorno (Proposta)
- **Chi non può votare**: chi fa la prova; chi è in lotta in quel momento (non ha tempo di ascoltare).
- **Ricompensa per chi vota**: nessuna (i gettoni sono già il limite). Se al pilot nessuno vota, aggiungere 0,25 PE per voto dato.
- **Racconto mancato**: se il giocatore non racconta niente, il tavolo è libero di votare di conseguenza.
- **Posizione**: la regola è non dire il luogo. Se qualcuno lo dice, è una sua scelta (e un rischio).
- **Dal vivo**: stesso sistema; il racconto si scrive in una riga (max **60** caratteri) e compare agli altri insieme ai bottoni del voto.

### 1.6 Interfaccia
- Popup **"Marco fa una prova: Parla con i locali"** agli altri giocatori, con il tempo che scende (15 secondi), i bottoni 👍 / 👎 / Passa e i gettoni rimasti. Il tipo di prova si vede (non rivela il luogo: Parla con i locali si fa ovunque; per le azioni di settore il tipo dice il tipo di settore, accettabile).
- La spilla pulsa durante il voto, come nella risonanza.
- Chi fa la prova vede i voti arrivare con i nomi e poi "Modificatore: +2. Tira il dado: serve 10 o più".
- A fine voto, a tutti: una riga con i nomi e i voti dati.

### 1.7 Dati e codice
- `Party/{codice}/players/{uid}.votesUp` e `votesDown` (gettoni rimasti), scritti all'avvio della partita (6 e 3). Quando entrambi arrivano a 0, nella stessa transazione del voto diventano 4 e 4 (`kVotesStartUp`, `kVotesStartDown`, `kVotesRefill` in un file di costanti).
- Sulla richiesta della prova (`Party/{codice}/localsRequests/{id}`): `votes: {uid: 1 | -1}`, `voteUntil` (fine dei 15 secondi), `voteMod` (somma limitata a ±3). La CD mostrata all'approvatore è `cd - voteMod`.
- Il gettone si scala quando il voto è dato (transazione), non a fine voto.

---

## 2. Timer della fase (Rimandato il 19 dicembre)
In standby: non implementare ora. La proposta resta qui per quando si riprende.

- La fase passa solo quando tutti hanno usato le azioni o premuto "Ho concluso" (`decisioni-bilanciamento.md` 4): un timer che parte all'inizio di ogni fase terrebbe il ritmo.
- Durata scelta dal Master a "Nuova partita" (proposta: 1 minuto per giocatore + 1), anche spento.
- A 1 minuto dalla fine la spilla pulsa ("Ultimo minuto"); allo scadere le azioni non usate diventano "stare fermo" e la fase passa.
- Lotte, voti e popup in corso non si interrompono; il Master può mettere in pausa.
- Dati: `state.phaseSeconds`, `state.phaseEndsAt`, `state.phasePausedLeft`; avanzamento in transazione dal primo telefono che se ne accorge.

---

## 3. Cosa cambia negli altri documenti
- `decisioni-bilanciamento.md` 6: l'approvatore a rotazione resta, ma la CD che vede comprende i voti.
- `risonanza-scommesse.md` 4: la spilla pulsa anche durante il voto di una prova.
- README: Azioni di settore, Parla con i locali.

## 4. Da decidere
1. Limite del modificatore (±3) e durata del voto (15 secondi).
2. Ricarica dei gettoni: tutta insieme (deciso, 1.3) o separata per tipo, dopo il prossimo pilot.
