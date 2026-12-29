# Posizioni visibili (gioco base) e nascoste (gioco avanzato)

Per Claude Code. Scritto il 29 dicembre 2026 dal README del 26 dicembre, senza vedere il codice: controlla i nomi prima di usarli. Da fare dopo `via-indizi.md` e `via-strumenti.md`.

- **Deciso** (Ale): di base tutti vedono la posizione di tutti. Nascondere le posizioni diventa un livello di complessità più alto.
- **Proposta**: i dettagli. I valori in **grassetto** sono da tarare.

## 1. La scelta
- A "Nuova partita" (Avventura, al Tavolo) il Master sceglie **Posizioni visibili** (di base) o **Posizioni nascoste** ("per chi conosce già il gioco").
- `state.positions` = `visibili` | `nascoste`. Se manca, cioè nelle partite già iniziate, vale `nascoste`.
- Con **nascoste** il gioco resta esattamente com'è oggi. Quello che segue vale solo con **visibili**. Niente si cancella dal codice.
- Il Torneo non ha mappa. Dal vivo non cambia niente.

## 2. Cosa si vede
- Sulla mappa a esagoni c'è una pedina per ogni giocatore, con il suo colore e l'iniziale. Se sono in tanti nello stesso settore si affiancano; toccando il settore compaiono i nomi.
- Si vedono anche regione e settore di ognuno nella lista dei giocatori, e dove si svolge ogni lotta.
- In solitario si vedono anche i rivali.
- Titoli, bersaglio, borsa, monete e abilità restano privati.

## 3. Cosa si spegne
- **Furtività**: tiro all'ingresso, "Ti hanno notato!", Eludi, priorità. Chi vuole lottare usa la sfida.
- **Tracce**: tutte, con Cerca tracce, Seguire e Cancellare le tracce, "Lascia una traccia ben visibile", segni nel settore e "Le tue tracce".
- **Rumore delle lotte** e **Appello della Gilda**, anche come proposta del Consiglio.
- **Gazzetta**: la notizia Traffico.
- **Strumenti**: Cristallo risonatore, Lente di ricerca, Piuma del silenzio. Ne restano 13.
- **Titolo Fantasma**: non si assegna.

## 4. Cosa cambia
- **Cristallo di fumo**: la posizione si vede, ma per 2 fasi nessuno può sfidarti. In lotta e nella Trappola funziona come oggi.
- **Sfida nella regione**: si sceglie dalla lista di chi si può sfidare davvero. Chi è in un rifugio o protetto dal fumo è grigio, con il motivo. Costa 1 azione solo se la sfida parte.
- **Pausa dopo una sconfitta**: chi perde contro un giocatore non può essere sfidato fino alla fine della **fase dopo**. Con le posizioni visibili è facile accanirsi su qualcuno.
- **Trappola**: resta segreta. Si vede chi è nel settore, non cosa ha lasciato.
- **Parla con i locali**: se riesce dà **2** monete, oltre alle notizie sugli eventi in arrivo.
- **Destrezza**: senza furtività serve per fuggire dai selvatici: d20 + Destrezza, con **15** o più la fuga è gratis, altrimenti costa 1 azione. Il d20 lo tira la app.
- **Percezione**: resta per trovare strumenti entrando in un settore.

## 5. Abilità
Alcune servono solo a scoprire o nascondere posizioni. Con le posizioni visibili si sostituiscono. Prima di iniziare la partita la app avvisa chi ha un'abilità iniziale sostituita.

| Famiglia | Esce | Entra |
|---|---|---|
| Natura | Fiuto | Sintesi |
| Tempesta | Ricognizione | Riflessi |
| Tempesta | Impulso | Impulso, nuovo effetto: il prossimo spostamento costa 1 azione in meno, minimo 0 (`moveDiscount`) |
| Spirito | Depistaggio | Incanto |
| Spirito | Mente lucida | Attraversamuri |
| Marea | Pioggia | Pioggia, effetto in più: recuperi **4** energie |

- Sintesi, Riflessi, Incanto e Attraversamuri sono già nel codice, spente: si riaccendono solo qui. Controlla che siano attive o passive come quelle che sostituiscono; se non lo sono, dillo ad Ale.
- **Correnti ascensionali** e **Rovi** restano, senza la parte sulle tracce. **Vedetta** e **Svanire** restano spente.
- La scelta della partita successiva riporta le abilità originali: sul personaggio non si sovrascrive niente.

## 6. Prove
1. Con posizioni nascoste il gioco è identico a oggi: i test esistenti passano senza modifiche.
2. Con posizioni visibili non compaiono mai popup, bottoni, strumenti, titoli o abilità sulle posizioni segrete.
3. Le pedine si aggiornano per tutti dopo spostamenti, Biglietto e sconfitte.
4. Emporio, premi casuali e Consiglio non danno niente di spento.
5. README e manuale: il manuale mostra solo le regole della scelta fatta.
