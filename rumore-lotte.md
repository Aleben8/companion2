# Zenitia — Sentire le lotte vicine

Idea di Ale del 19 dicembre, con i numeri proposti il 20 dicembre. Da implementare con Claude Code (leggere prima `README.md`, `pilot-2.md` 8 per la Percezione, `risonanza-scommesse.md`). Ogni punto è segnato:
- **Deciso**: deciso da Ale;
- **Proposta**: da confermare prima di implementarlo.

I valori in **grassetto** sono da tarare.

---

## 0. L'idea (Deciso)
Ora i settori sono **esagoni** sulla mappa, e si vede bene cosa è vicino e cosa no. Le lotte vivaci (mosse molto potenti, colpi forti) lasciano già una traccia forte nel codice: in più, **i giocatori vicini le possono sentire**, se la loro **Percezione** è abbastanza alta.

Si incastra con la risonanza: la spilla dice **chi** combatte ma non **dove**; il rumore dice **dove** ma non **chi**. Chi mette insieme le due cose può andare a cercare quel giocatore, magari ferito dopo la lotta: è il tipo di incontro che al pilot mancava (`pilot-2.md` 6).

## 1. Il rumore di una lotta (Proposta)
Ogni lotta ha un **livello di rumore da 1 a 3**, calcolato a ogni turno. Può salire durante la lotta, non scende.

| Rumore | Quando |
|---|---|
| **1 — normale** | mosse leggere, colpi deboli o medi |
| **2 — vivace** | almeno una mossa con danno **4 o più**, oppure un colpo Forte |
| **3 — furiosa** | una mossa con danno **6 o più**, un colpo Forte e imbloccabile, oppure un Pokémon messo KO |

- Vale per tutte le lotte: giocatori, selvatici, capipalestra, leggendario.
- Se il codice calcola già la forza della traccia lasciata da una lotta, il rumore usa la stessa misura (non servono due regole diverse).

## 2. Chi la sente (Proposta)
Quando il rumore viene calcolato (o sale), la app controlla tutti i giocatori che non sono nella lotta, **senza tiri di dado**:

> **Senti la lotta se Percezione + rumore × 2 ≥ 6 + distanza × 2**

La distanza è in esagoni tra il tuo settore e quello della lotta (stesso esagono = 0: lì la lotta la vedi comunque).

| Rumore | Esagono accanto (1) | A 2 esagoni | A 3 esagoni |
|---|---|---|---|
| 1 (normale) | Percezione **6** | **8** | **10** |
| 2 (vivace) | **4** | **6** | **8** |
| 3 (furiosa) | **2** | **4** | **6** |

- Una lotta furiosa la sentono quasi tutti quelli vicini; una tranquilla solo chi ha Percezione alta.
- Contano anche gli esagoni di un'altra regione, se confinano.
- La Lente di ricerca (+3 Percezione per 2 giri, `pilot-2.md` 8) aiuta anche qui.

## 3. Quanto capisci (Proposta)
Dipende da **di quanto superi la soglia** (margine = Percezione + rumore × 2 − 6 − distanza × 2):

| Margine | Cosa senti |
|---|---|
| **0–2** | "Senti rumori di lotta verso est" (solo la direzione) |
| **3–5** | anche distanza e intensità: "Una lotta furiosa a due esagoni da te, verso est" |
| **6 o più** | anche un dettaglio sui combattenti: "Riconosci il ruggito di un Pokémon di tipo Fuoco" (mai il nome del giocatore) |

## 4. Come si vede (Proposta)
- **Un avviso** a chi sente, **una volta per lotta**; si aggiorna solo se il rumore sale e il giocatore capisce di più.
- **Sulla mappa** l'esagono della lotta si illumina con un segno ⚔ finché la lotta dura, solo per chi l'ha sentita (con il margine 0–2 si illumina il lato dell'esagono del giocatore verso la direzione, non l'esagono della lotta).
- Chi combatte **non sa** di essere stato sentito.

## 5. Legami con il resto
- **Risonanza** (`risonanza-scommesse.md`): nomi senza luogo; il rumore aggiunge il luogo a chi ha orecchio.
- **Percezione** (`pilot-2.md` 8): un motivo in più per alzarla; e un motivo per scegliere mosse leggere quando si vuole restare nascosti.
- **Fantasma** (`pilot-2.md` 0.1): chi vuole entrare non visto nei settori occupati può usare il rumore per trovare chi c'è.
- **Distanza in lotta** (`pilot-2.md` 1.4): le cariche fisiche da Lontano non cambiano il rumore; conta solo la potenza dei colpi.

## 6. Dati e codice
- Sul documento `Battles/{id}`: `noise` (1–3) e `hexId` (esagono della lotta), aggiornati in `computeTurn`.
- Quando `noise` sale: funzione `notifyNoise(battleId)` che calcola la distanza in esagoni dei giocatori in partita (stessa funzione di vicinanza degli esagoni usata dal movimento), applica la formula e scrive un evento `Party/{codice}/events` con `type: 'noise'`, `to: [uid]`, direzione, distanza o dettaglio secondo il margine. Un solo evento per giocatore per lotta, aggiornato se migliora.
- La mappa legge gli eventi `noise` attivi (lotta non finita) per disegnare il segno ⚔.
- Dal vivo: la distanza è quella GPS tra il giocatore e chi combatte, a fasce (**100 m** = 1 esagono).

## 7. Da decidere
1. Soglie del rumore (danno 4 e 6) e formula (Percezione + rumore × 2 ≥ 6 + distanza × 2).
2. Se anche le lotte con i selvatici fanno rumore (proposta: sì, aiuta a capire dove sono gli altri).
3. Dettaglio al margine alto: il tipo del Pokémon basta, o si può arrivare anche alla famiglia?
