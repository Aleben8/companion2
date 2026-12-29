# Livelli di gioco: Base, Avanzato, Completo

Per Claude Code. Scritto il 29 dicembre 2026 dal README del 26 dicembre, senza vedere il codice: controlla i nomi prima di usarli. Da fare insieme a `posizioni-visibili.md`.

- **Deciso** (Ale): tre livelli per l'Avventura, con obiettivi e posizioni come nella tabella.
- **Proposta**: i dettagli. I valori in **grassetto** sono da tarare.

## 1. I tre livelli

| Livello | Per vincere | Posizioni | Testo per il Master |
|---|---|---|---|
| **Base** (predefinito) | 3 medaglie, uguale per tutti | visibili | "Vince chi arriva per primo a 3 medaglie" |
| **Avanzato** | titoli segreti e bersaglio, come oggi | visibili | "Ognuno ha obiettivi segreti" |
| **Completo** | titoli segreti e bersaglio, come oggi | nascoste | "Obiettivi segreti e movimenti segreti" |

- Il Master sceglie il livello a "Nuova partita", al Tavolo, dopo aver scelto Avventura. Il Torneo e Dal vivo non hanno livelli.
- `state.level` = `base` | `avanzato` | `completo`. Le posizioni dipendono dal livello: non c'è una seconda scelta. Se il campo manca, cioè nelle partite già iniziate, vale `completo`.
- A partita iniziata il livello non si cambia.
- **Completo** è il gioco di oggi, dopo i tagli di `via-indizi.md` e `via-strumenti.md`.

## 2. Obiettivo del livello Base
- Una **medaglia** si vince battendo un **capopalestra** o un **altro giocatore**. Ogni avversario ne dà una sola: batterlo di nuovo dà i premi normali, ma non un'altra medaglia.
- Selvatici e leggendario non danno medaglie.
- Le medaglie non si perdono e non si rubano.
- Vince subito chi arriva per primo a **3** (`kBaseMedals`). Il controllo è in transazione: il vincitore è uno solo.
- **Le medaglie di tutti si vedono**, con chi le ha date: in cima alla tab Tavolo ("Marco 2 · Sara 1") e accanto alle pedine sulla mappa.
- Quando qualcuno arriva a 2, avviso a tutti: "A Marco manca una medaglia".
- Se il Master preme "Fine partita" prima: medaglie, poi livello, poi monete.
- Si conta con i dati che esistono già: `gameBadges` + `pvpBeaten`. In solitario valgono anche i rivali.
- Non si assegnano titoli né "Trova e sconfiggi": le loro schede, i popup e lo svelamento dopo una vittoria tra giocatori non compaiono.

## 3. Avanzato
- 2 titoli più il bersaglio, con le regole di oggi, ma senza **Fantasma** (`posizioni-visibili.md` 3).
- Controlla che `assignTitles` funzioni con un titolo in meno per ogni numero di giocatori.

## 4. Prove
1. Base: medaglie da capipalestra e giocatori, stesso avversario battuto due volte, due vittorie quasi insieme.
2. Base: nessun testo o schermata nomina titoli o bersaglio.
3. Avanzato: titoli assegnati da 3 a 9 giocatori, mai Fantasma, posizioni visibili.
4. Completo: i test esistenti passano senza modifiche alle regole.
5. README e manuale: il manuale mostra solo le regole del livello scelto.
6. Alla prima partita Base segnare la durata: se finisce in meno di 45 minuti, valutare 4 medaglie.
