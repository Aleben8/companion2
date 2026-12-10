# Zenitia — Punti esperienza e livelli

Decisi il 10 dicembre dopo il pilot. Da implementare con Claude Code (leggere prima `README.md`, `abilita.md` e `vie-della-vittoria.md`). I valori in **grassetto** sono proposte da tarare alla prossima partita. Sostituisce lo **sblocco delle abilità con i badge** (`abilita.md` 1).

## 0. L'idea
Ogni lotta, vinta o persa, e ogni passo di esplorazione danno **punti esperienza (PE)**. Accumulati, fanno salire il Pokémon di livello: a ogni livello il giocatore sceglie se **migliorare una statistica** o **imparare una nuova abilità**. Così crescono tutti, qualunque via della vittoria seguano, e il fallimento fa comunque crescere.

## 1. Come si guadagnano i PE

**Lotta** (contro chiunque: selvatici, giocatori, capipalestra, leggendari, Campione)

| Esito | PE |
|---|---|
| Vittoria su un selvatico (sconfitto o catturato) | 1 |
| Vittoria su un altro giocatore | 2 |
| Vittoria su un capopalestra | 3 |
| Vittoria su un leggendario o sul Campione | 4 |
| **Sconfitta**, contro chiunque | 1 |
| Bonus: vittoria su un giocatore di livello più alto | +1 |

- La sconfitta dà 1 PE: il fallimento fa crescere. Resta il costo della sconfitta (rifugio e fase da fermo, decisioni 3), quindi perdere apposta non conviene.
- La **fuga** (Fune di fuga, fuga dal selvatico) non dà PE.

**Esplorazione**

| Azione | PE |
|---|---|
| Parla con i locali | 0,25 |
| Cerca tracce | 0,25 |
| Cambio di zona | 0,25 |

- Contano anche quando non trovano nulla: il PE premia l'azione, non la fortuna.
- **Limite contro il "farming"**: Cerca tracce dà PE una volta per settore per giorno, Parla con i locali una volta per zona per giorno. Il cambio di zona è già limitato (2 al giorno).
- Le prove fallite di Parla con i locali danno comunque il PE.

**Implementazione**: i PE si salvano in **quarti**, come numero intero (`gameXpQ`: 1 PE = 4), così non ci sono decimali. In interfaccia: "12,75 PE".

## 2. Livelli
Si parte dal **livello 1** e si arriva al massimo al **livello 6**: 5 passaggi in tutta la partita.

| Livello | PE totali |
|---|---|
| 2 | **5** |
| 3 | **12** |
| 4 | **21** |
| 5 | **32** |
| 6 | **45** |

**Perché questi numeri.** L'ultima partita è durata 7 giorni ed è stata chiusa prima della fine. Stima di un giocatore attivo: circa 5 PE al giorno dalle lotte (selvatici, una palestra ogni due giorni, qualche PvP, qualche sconfitta) più 0,5–1 dall'esplorazione, quindi 6 al giorno. Così si sale di livello circa una volta al giorno all'inizio e più lentamente dopo. Il livello 6 arriva verso il 7° giorno, e solo per chi gioca molto. Se la prossima partita dura molto meno, le soglie si abbassano: tenerle in una sola costante (`kLevelXp` in `lib/abilities.dart` o in un nuovo `lib/progress.dart`).

## 3. Salire di livello
Al passaggio si apre il popup **"Sali di livello!"** (come oggi "Nuova abilità", fissabile; finché non scegli resta in cima alla Home e alla tab Tavolo). Due scelte:

**Migliora una statistica**
- +2 punti a una statistica a scelta: Atk, AtkSpec, Def, DefSpec, Vel.
- **Massimo +4 sulla stessa statistica** per partita (cioè due volte).
- Fuori dalla lotta: Vel alza la destrezza (furtività), DefSpec la percezione. Il popup lo scrive accanto alla statistica.

**Nuova abilità**
- Come oggi: la app estrae `kAbilityChoices` (2) abilità della riserva ancora sbloccabili e il giocatore ne sceglie una, rispettando il kit massimo (2 attive, 1 passiva).
- **Tipo singolo**: alla seconda volta che sceglie "Nuova abilità" riceve insieme le due rimaste (come oggi al 2º badge).
- A kit completo questa scelta non compare più: resta solo la statistica.

Con 5 passaggi chi riempie il kit (3 scelte, o 2 per il tipo singolo) ha ancora 2 o 3 miglioramenti alle statistiche.

## 4. Cosa cambia nel resto del gioco
- **Le palestre non sbloccano più le abilità.** Danno 3 PE (sezione 1); restano la medaglia della partita, le monete e la MT.
- **Si azzera a ogni "Nuova partita"** (anche dal vivo "Avvia/Riavvia"): PE, livello, statistiche aggiunte, abilità. Chi ha già giocato non parte avvantaggiato.
- I campi `PkmLv` e `PkmExp` del documento del Pokémon restano come **storico** (si sommano a fine partita, o si lasciano com'erano: non servono al gioco).
- Le statistiche aggiunte stanno in un campo a parte (`gameStatBonus: {Atk: 2, Vel: 4}`) e si sommano a quelle base quando servono (lotta, furtività). Così l'azzeramento non tocca la creazione del personaggio.
- **Corsa al titolo** (`vie-della-vittoria.md` 1): accanto al nome compare il livello ("Marco · Lv 3"). Serve per il bonus +1 e per capire chi è pericoloso.
- Vale uguale **al tavolo e dal vivo**. Dal vivo il "giorno" del limite di esplorazione è lo stesso dell'orologio della partita (`roundMinutes` × 4 giri).

## 5. Dati e codice
- Sul documento del Pokémon: `gameXpQ` (PE in quarti), `gameLevel`, `gameStatBonus`, `levelUpPending` (passaggi ancora da scegliere: se si salgono due livelli in una volta, si sceglie due volte), `xpExploreLog` (settori e zone già premiati oggi, si svuota al nuovo giorno). Tutti si azzerano a "Nuova partita".
- I PE delle lotte si assegnano dove oggi si danno monete e badge a fine scontro (`battle_service.dart`, capipalestra in `gym_service.dart` / tavolo), sia al vincitore sia allo sconfitto.
- I PE dell'esplorazione in `TableService.requestLocals` / `answerLocals`, in Cerca tracce (`ItemService`) e in `moveTo` (cambio di zona); dal vivo in `updateLivePos`.
- Lo sblocco con i badge (`abilityOffer` alla vittoria in palestra) va spostato sul popup "Sali di livello!". Restano `abilityOffer`, `abilityNotice`, `abilityOfferNext`.
- Una scheda **Esperienza** nella tab Statistiche: livello, barra dei PE verso il prossimo livello, statistiche aggiunte.
- Aggiornare il README (Abilità dei Pokémon, Capipalestra) e `abilita.md`.

## 6. Da tenere d'occhio alla prossima partita
- A che giorno si arriva ai vari livelli: se il 6 arriva prima del 5° giorno, alzare le soglie.
- Se l'esplorazione dà troppo poco per chi segue la via del tesoro: si può portare a 0,5 PE o aggiungere **Cerca indizi** (0,25, una volta per settore al giorno).
- Le soglie delle vie della vittoria in `vie-della-vittoria.md` sono state stimate su 3 giorni: con partite da 7 giorni si raggiungono prima. Va bene se aiuta a chiudere la partita invece di interromperla; altrimenti si alzano.
