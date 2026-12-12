# Zenitia — Risonanza e scommesse

Decise il 10 dicembre per aumentare l'interazione al tavolo: nell'ultima partita i giocatori hanno interagito poco. Da implementare con Claude Code (leggere prima `README.md`; la storia è in `ambientazione.md`, "La spilla della Gilda e la risonanza"). I valori in **grassetto** sono proposte da tarare. Vale uguale **al tavolo e dal vivo**.

## 0. L'idea
Tutti i giocatori sono membri della Gilda della Rosa dei Venti e portano la sua spilla con un cristallo di richiamo. Quando inizia una lotta importante, le spille di tutti **risuonano**: gli altri sanno chi sta combattendo, anche se sono lontani, e possono **scommettere** sul vincitore al banco della Gilda, tenuto da **Gustaf**, il vecchio carovaniere. Così chi non combatte, o ha finito le azioni della fase, resta dentro il gioco, e al tavolo si tifa, si provoca, si discute.

## 1. La risonanza
**Quando**: all'inizio di ogni lotta con almeno un giocatore, tranne i selvatici:
- giocatore contro giocatore (anche da priorità, Sfida, Imboscata, sfide da codice);
- capopalestra (di zona e palestre GPS);
- leggendario dell'evento e leggendario personale (`vie-della-vittoria.md` 2);
- Campione (`vie-della-vittoria.md` 4).

**Cosa vedono gli altri**: un popup **"Risonanza!"** (in `GamePopupsWatcher`, fissabile come gli altri) a tutti i giocatori del party tranne chi combatte:
- i due combattenti: nome del giocatore, Pokémon, tipo, livello (`esperienza-livelli.md`) e PS attuali come barra;
- **mai il luogo** di una lotta tra giocatori o con il leggendario personale;
- per i capipalestra si dice quale ("contro la capopalestra del Vulcano"), per il Campione e il leggendario dell'evento anche: il loro posto è già noto a tutti;
- il bottone **Scommetti** (sezione 2) finché le scommesse sono aperte.

**Durante la lotta**: in cima alla tab Tavolo una scheda **"Lotta in corso: Marco contro Teo"** con le barre dei PS aggiornate a ogni turno (non le mosse né i dadi). Si chiude con la lotta.

**Alla fine**: un avviso a tutti, **"Teo ha vinto contro Marco"**, con le vincite delle scommesse. Se la lotta finisce senza vincitore (Fune di fuga, pareggio): "La risonanza si è spenta: nessun vincitore".

**Dati**: evento `Party/{codice}/events` con `type: 'resonance'`, `battleId`, i due combattenti e `to` = tutti tranne loro; l'esito con `type: 'resonanceEnd'`. La scheda "Lotta in corso" legge il documento `Battles/{id}` che c'è già (`status`, `turn_number`, PS dei combattenti).

## 2. Le scommesse
**Chi**: tutti i giocatori del party tranne i due combattenti. Si scommette da qualsiasi punto della mappa, anche da un rifugio, con il Repellente o da fermi dopo una sconfitta. **Non costa azioni.**

**Quanto**: da **1 a 3 monete** (`kBetMin`, `kBetMax`), una sola puntata per lotta, su uno dei due combattenti. Le monete si tolgono subito. Una volta fatta la puntata non si cambia.

**Quando**: dall'inizio della lotta fino alla **fine del primo turno** (quando il primo resoconto è stato calcolato: `turn_number` passa a 2). Chi aspetta vede già come è andato il primo scambio di colpi: c'è un po' di informazione e bisogna decidere in fretta. La lotta non aspetta le scommesse.

**La lavagna della Gilda**: le puntate sono **pubbliche**: Gustaf le scrive col gesso sulla lavagna della sala comune. Nel popup e nella scheda "Lotta in corso" compare la lavagna: "Sara · 3 su Teo", "Luca · 1 su Marco", con il totale per ognuno. Anche i combattenti la vedono.

**Il totalizzatore (pagamento)**:
- tutte le monete puntate formano il **piatto**;
- chi ha puntato sul vincitore si divide il piatto **in proporzione** a quanto ha messo, per difetto; i resti vanno al combattente vincitore;
- se **nessuno** ha puntato sul vincitore, tutto il piatto va al **combattente vincitore** (anche contro un capopalestra o il Campione);
- lotta senza vincitore (Fune di fuga, pareggio, partita chiusa): **tutti rimborsati**.

Esempio: Sara 3 su Teo, Luca 1 su Marco, Giulia 2 su Teo. Piatto 6. Vince Teo: Sara prende 3 (6 × 3/5 = 3,6 → 3), Giulia 2 (6 × 2/5 = 2,4 → 2), il resto (1) a Teo. Vince Marco: Luca prende tutti e 6.

Puntare sullo sfavorito rende di più: chi è indietro ha un modo per rifarsi.

**Dati**: `Party/{codice}/bets/{battleId}` → `{open: true, stakes: {uid: {on: 'A'|'B', amount}}, settled: false}`. La chiusura e il pagamento in **transazione**, con `settled` per pagare una volta sola (lo fa il primo telefono che vede la lotta finita, come per l'avanzamento dei giri dal vivo). Monete in `Users/{uid}` come oggi; la Borsa non c'entra.

## 3. Legami con il resto
- **Via delle monete** (`vie-della-vittoria.md` 5): le scommesse sono un modo rischioso di avvicinarsi al Titolo. Le vincite contano come monete normali.
- **Esperienza**: scommettere non dà PE.
- **Gazzetta** (quando si farà): le scommesse più grosse e le sorprese ("Marco batte il favorito, Luca vince 6 monete") finiscono in cronaca.
- **Abilità**: nessuna abilità nasconde dalla risonanza (Svanire e Ombra nascondono la posizione, non la lotta).

## 4. La spilla della Gilda: l'icona che pulsa
La spilla è il segno visibile della risonanza nella app: un'icona sempre presente che **pulsa** quando i cristalli risuonano. Chi ha chiuso il popup o non l'ha visto capisce comunque, da un colpo d'occhio, che sta succedendo qualcosa.

**Com'è**: una rosa dei venti di ottone con un piccolo cristallo azzurro al centro, nello stile delle altre icone della app (vedi `art-style-guide.md`). Due livelli separati, così si anima solo il cristallo:
- `assets/images/icons/spilla.png`: la rosa dei venti di ottone;
- `assets/images/icons/spilla_cristallo.png`: il cristallo, da illuminare.
Finché mancano i disegni: un'icona Material (es. `Icons.explore`) con un cerchio colorato al centro.

**Dove**: nella **barra in alto della Home**, accanto a PS ed energie, quindi visibile da ogni tab. Durante la lotta la barra diventa `BattleSelfBar`: la spilla resta anche lì.

**Stati**
| Stato | Aspetto |
|---|---|
| Spenta (nessuna lotta) | cristallo opaco, grigio-azzurro, fermo |
| Risonanza, scommesse aperte | il cristallo **pulsa** forte (luce azzurra che cresce e cala, alone sfocato attorno), circa **1 battito al secondo**; un pallino con il numero di lotte in corso se sono più di una |
| Risonanza, scommesse chiuse | pulsa **lento e debole** (circa 1 battito ogni 2,5 secondi) finché la lotta non finisce |
| Fine della lotta | **un lampo** più intenso, poi si spegne |
| Stai combattendo tu | cristallo acceso **fisso** e luminoso: sei tu a far risuonare gli altri |

Colore del cristallo: turchese delle acque (`#5FB8C9`, palette delle mappe) per l'alone e un azzurro chiaro (`#CFE6F7`) per il centro acceso.

**Toccandola**: si apre la **lavagna della Gilda**, un pannello dal basso (come quelli della tab Tavolo) con:
- le lotte in corso, con le barre dei PS e il bottone **Scommetti** se sono ancora aperte;
- le puntate sulla lavagna;
- le ultime 5 lotte finite con vincitore e vincite ("Teo batte Marco · Sara +3, Giulia +2").
Da spenta mostra solo le ultime lotte.

**Codice**: un widget `GuildPin` in `lib/widgets/` con un `AnimationController` in `repeat(reverse: true)` su opacità e raggio dell'ombra (`BoxShadow`) del cristallo; durata del ciclo in base allo stato. Legge gli eventi `resonance` / `resonanceEnd` e `Party/{codice}/bets`. Se il telefono chiede di ridurre le animazioni (`MediaQuery.disableAnimations`), niente pulsazione: cristallo acceso fisso più il pallino.

**Per dopo**: la spilla è il canale della Gilda, quindi può servire anche alle prossime idee con un altro colore: ambra per il voto del **Consiglio della Gilda** al mattino, un lampo bianco quando esce la **Gazzetta**.

## 5. Interfaccia (popup)
- Popup "Risonanza!": in cima la spilla che pulsa, i due combattenti affiancati, sotto la lavagna e la scelta: tocchi un combattente, scegli 1/2/3 monete, **Conferma** (come le mosse in lotta). Se le scommesse sono chiuse il bottone è grigio: "Scommesse chiuse".
- Il combattente vede in cima alla sua schermata di lotta una riga: "Sulla lavagna: 5 su di te, 2 contro".
- Testi senza punto finale sulle etichette, come nel resto della app.

## 6. Da tenere d'occhio alla prossima partita
- Se le lotte importanti sono troppe e i popup disturbano: risonanza solo per PvP, leggendario e Campione, oppure un'opzione del Master. In alternativa niente popup: resta solo la spilla che pulsa.
- Se 3 monete sono poche per smuovere qualcuno: `kBetMax` a 5.
- Se qualcuno perde apposta una lotta su cui ha scommesso un alleato: non dovrebbe convenire (la sconfitta costa una fase da fermo), ma va osservato.

## 7. Dopo (non ora)
- **Consiglio della Gilda**: ogni mattina i membri votano attraverso le spille dove mandare la carovana dei rifornimenti, le guardie (niente PvP per un giorno in quella regione) o le protezioni di bioma.
- **Gazzetta di Zenitia**, con un'edizione gratuita e una completa da comprare (da decidere).
