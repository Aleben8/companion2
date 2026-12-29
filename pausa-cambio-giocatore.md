# Pausa, cambio giocatore e cambio Master

Per Claude Code. Scritto il 29 dicembre 2026 dal README del 26 dicembre, senza vedere il codice: controlla i nomi prima di usarli.

- **Deciso** (Ale): Pausa, Cambia giocatore, Segna come assente, nuovo Master se quello attuale non è collegato da più di 3 minuti.
- **Proposta**: i dettagli. Vale al Tavolo, in Avventura e nel Torneo. Dal vivo per ora no.

**Il caso da risolvere**: a Marco si scarica il telefono. Qualcuno mette in pausa, Marco continua sul telefono di Sara, si riprende.

## 1. Pausa
- Bottone **"Metti in pausa"** nel menu della tab Tavolo, per **qualsiasi giocatore** e in qualsiasi momento, anche in lotta.
- Tutti vedono una schermata "Partita in pausa", con chi l'ha messa e chi è collegato. Da lì si può usare Cambia giocatore e, se serve, Diventa Master.
- **"Riprendi"** lo può premere chiunque.
- In pausa nessuno agisce: niente azioni, mosse, voti, scommesse o acquisti. Il blocco sta nei servizi, non solo nell'interfaccia.
- I conti alla rovescia si fermano e ripartono dal tempo rimasto (per esempio i 15 secondi del voto).
- Le scelte già inviate in lotta restano valide.
- Dati: `state.paused` = `{by, at}`, scritto e tolto in transazione.

## 2. Cambia giocatore
Serve a continuare da un altro telefono e a stare in due sullo stesso.

- Bottone **"Cambia giocatore"** nella schermata della pausa e nelle impostazioni.
- Si sceglie il nome tra i giocatori del party. Compare una schermata coperta, "Passa il telefono a Marco", con il bottone "Sono Marco". Solo dopo si vedono i suoi dati.
- Il telefono ricorda i giocatori usati in questa partita: per passare dall'uno all'altro bastano due tocchi, senza rifare l'accesso.
- Se l'altro giocatore del telefono deve fare qualcosa, compare solo "Tocca a Marco", senza dire cosa: niente segreti sullo schermo sbagliato.
- Se i due lottano tra loro, ognuno sceglie la mossa e poi passa il telefono. La mossa scelta non si vede finché non hanno scelto entrambi.
- Popup, avvisi e dati in memoria del giocatore precedente si puliscono a ogni cambio.
- Se lo stesso giocatore è aperto su due telefoni vale lo stato salvato online: nessuna azione deve poter partire due volte.

## 3. Cambio Master
- Se il Master non è collegato da più di **3 minuti**, a tutti gli altri compare **"Il Master non è collegato"** con il bottone **"Diventa Master"**. Il primo che lo preme diventa Master e gli altri ricevono un avviso.
- Non è automatico: un telefono bloccato in tasca può sembrare scollegato.
- I 3 minuti contano anche durante la pausa.
- Se il vecchio Master torna, rientra come giocatore normale.
- Il Master può anche cedere il ruolo a mano: "Cedi il ruolo di Master" nelle impostazioni.
- Transazione: un solo `isMaster: true` per party. Prima di assegnarlo si ricontrolla che il vecchio sia ancora scollegato.

## 4. Chi è collegato
- Ogni telefono con la app aperta scrive `Party/{codice}/players/{uid}.lastSeen` (ora del server) all'apertura, al ritorno in primo piano e ogni **30 secondi**. Con due giocatori sullo stesso telefono si aggiorna per entrambi.
- Serve solo per il Master e per mostrare chi è collegato nella schermata della pausa.

## 5. Segna come assente
Per chi va via o non può continuare, quando nessuno gioca al suo posto. **Deciso**, con la possibilità di riprendere dopo.

- Il **Master** ha il bottone **"Segna come assente"** accanto a ogni giocatore, nella schermata della pausa e nelle impostazioni, con una conferma. Si può segnare anche chi risulta collegato.
- Finché è assente:
  - la fase non lo aspetta: a ogni fase le sue azioni diventano "Riposati", con il recupero;
  - nessuno può sfidarlo, votare per lui o chiedergli di approvare una prova; il voto del Consiglio non lo conta;
  - Trappole ed effetti di settore non scattano su di lui; se una sfida lo aspetta, si annulla;
  - la sua lotta in corso si annulla senza vincitore, senza premi né sconfitta, con le scommesse rimborsate;
  - conserva tutto: posizione, PS, borsa, monete, medaglie, obiettivi. Sulla mappa la pedina è grigia.
- **Per riprendere**: riapre la app, da qualsiasi telefono, e preme **"Riprendi a giocare"**. Può farlo anche il Master per lui. Rientra dalla **fase successiva**, da dov'era.
- Se l'assente era il bersaglio di qualcuno ("Trova e sconfiggi"), chi lo cercava riceve subito un **nuovo bersaglio** e tiene quello, anche se l'assente torna.
- Se resta un solo giocatore presente, la partita va in pausa.
- **Nel Torneo**: vale "Chi va via" di `torneo-app.md` 4; se torna, rientra dall'incontro successivo con le vittorie che aveva.
- Dati: `Party/{codice}/players/{uid}.absent`.

## 6. Prove
1. Pausa durante un voto, una lotta e un acquisto: niente va avanti, poi riprende giusto.
2. Due giocatori sullo stesso telefono: una fase intera e una lotta tra loro, senza vedere i segreti dell'altro.
3. Stesso giocatore su due telefoni: nessuna azione doppia.
4. Master scollegato: il bottone compare dopo 3 minuti; se lo premono in due, il Master è uno solo.
5. Assente a metà fase, in lotta, durante un voto e come approvatore: la fase va sempre avanti.
6. Ritorno dopo 1 e dopo 5 fasi: ritrova tutto e ha le azioni complete dalla fase successiva.
7. README e manuale aggiornati.
