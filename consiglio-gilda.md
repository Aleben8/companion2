# Zenitia — Consiglio della Gilda (voto dell'alba)

Scelto da Ale il 25 dicembre per rendere il tavolo più partecipe. Da implementare con Claude Code (leggere prima `README.md`, `pilot-2.md`, `gazzetta.md`, `risonanza-scommesse.md` 4). Ogni punto è segnato:
- **Deciso**: deciso da Ale;
- **Proposta**: da confermare prima di implementarlo;
- **In discussione**: idea aperta, non implementare.

I valori in **grassetto** sono da tarare.

---

## 0. L'idea (Deciso)
All'alba il tavolo discute e vota **una cosa sola che vale per tutti** fino all'alba dopo. Partecipano tutti insieme, ovunque siano, senza spendere azioni. Ognuno spinge quello che gli conviene, e da come vota gli altri possono intuire i suoi titoli segreti.

## 1. Come funziona (Proposta)
1. A ogni alba **dal secondo giorno**, dopo aver chiuso la Gazzetta, si apre il popup **"Consiglio della Gilda"** con **3 proposte**.
2. Si discute ad alta voce e si vota con un tocco, entro **60 secondi**. Il voto si può cambiare finché non scade il tempo; se hanno votato tutti si chiude prima.
3. Durante il voto si vede solo **quanti** hanno votato. Alla fine si vede **chi ha votato cosa**, come per i pollici (`prove-voto-timer.md` 1.4).
4. Vince la proposta con più voti. A pari merito la app estrae tra le prime. Se non vota nessuno, quel giorno non cambia nulla.
5. L'effetto vale fino all'alba successiva e resta scritto in cima alla tab Tavolo.

- Il voto **non costa azioni né monete** e non usa i gettoni dei pollici.
- Chi non vota si astiene: il gioco non lo aspetta oltre il tempo.
- Servono almeno **3** giocatori; con meno il Consiglio non si apre.
- Chi è in lotta all'alba può votare finché c'è tempo; la lotta non si interrompe.

## 2. Le proposte (Proposta)
La app ne estrae **una per gruppo**, così la scelta è sempre tra cose diverse. Dove c'è una regione la estrae la app tra quelle in gioco, così si vota con un solo tocco.

### Aiuti
| Chiave | Titolo | Testo nella app |
|---|---|---|
| `guaritori` | **Guaritori in viaggio** | A ogni nuova fase tutti recuperano **3** PS, ovunque siano |
| `mercato` | **Giorno di mercato** | Negli empori tutto costa **1** moneta in meno |
| `carovana` | **Carovana a {regione}** | **3** strumenti nascosti nei settori della regione: chi li trova li tiene |
| `locali` | **Porte aperte** | Chi parla con i locali ha **+3** al dado |

### Viaggi
| Chiave | Titolo | Testo nella app |
|---|---|---|
| `strade` | **Strade sgombre** | Il tuo primo cambio di regione di oggi costa **1** azione invece di 2 |
| `treno` | **Treni per tutti** | Da ogni settore di passaggio raggiungi qualsiasi regione senza Biglietto |
| `tregua` | **Tregua a {regione}** | Oggi nella regione i giocatori non possono sfidarsi |
| `riparo` | **Squadre di soccorso a {regione}** | L'evento della regione oggi non ha effetto su nessuno |

### Sfide
| Chiave | Titolo | Testo nella app |
|---|---|---|
| `arena` | **Arena a {regione}** | Chi batte un altro giocatore nella regione vince **3** monete in più |
| `appello` | **Appello generale** | Nel pomeriggio le spille mostrano in che regione si trova ognuno |
| `banco` | **Gustaf offre** | Il banco aggiunge **2** monete al piatto di ogni lotta con almeno una puntata |
| `caccia` | **Caccia aperta** | Per catturare un selvatico hai **+3** al lancio del Prisma |

### Regole di estrazione
- Una proposta non ripete quella **vinta** il giorno prima.
- `riparo` esce solo se nella regione c'è un evento in corso o già annunciato a tutti: non deve svelare eventi segreti.
- `tregua` e `arena` preferiscono le regioni più visitate il giorno prima (`state.zoneEntries`). Non dicono perché la regione è stata scelta.
- `carovana` preferisce una regione poco visitata.

### Dettagli degli effetti
- `mercato`: si somma a Contrattare e Cliente abituale, ma nessun prezzo scende sotto 1.
- `carovana`: usa gli strumenti lasciati nei settori (`pilot-2.md` 4.1).
- `strade`: vale una volta per giocatore. Arrivare resta possibile solo nelle regioni collegate.
- `tregua`: blocca anche Sfida, priorità e lotte chieste da una missione. Capipalestra, selvatici e leggendario restano. Le missioni che chiedono una lotta tra giocatori non puntano a quella regione.
- `appello`: chi ha il Cristallo di fumo attivo risulta "Nascosto". Se quel giorno era già previsto l'Appello della Gilda (`pilot-2.md` 5), ne esce uno solo.
- `banco`: se la lotta finisce senza vincitore le 2 monete tornano al banco. Se nessuno ha puntato sul vincitore, il piatto va al combattente come oggi. Le monete del banco **non contano** per il titolo Scommettitore.

## 3. Interfaccia (Proposta)
- Popup con 3 schede grandi: icona, titolo, una riga di effetto. Sotto, il tempo che scende e "Hanno votato 3 su 5".
- La scheda scelta si evidenzia, come le mosse in lotta.
- Esito, a tutti: "Il Consiglio ha deciso: **Tregua a Fumaria**", con i voti e i nomi.
- In cima alla tab Tavolo, per tutto il giorno: "Oggi: Tregua a Fumaria". Sulla mappa la regione ha un piccolo segno.
- La spilla pulsa in **ambra** durante il voto (`risonanza-scommesse.md` 4).

## 4. Dati e codice (Proposta)
- `Party/{codice}/council/{giorno}`: `options` (3 voci `{key, zone?}`), `votes` (`{uid: key}`), `endsAt`, `winner`, `closed`.
- Le proposte si scrivono in transazione una volta sola all'alba, nello stesso punto della Gazzetta. La chiusura la fa il primo telefono che vede il tempo scaduto o tutti i voti dati, sempre in transazione.
- `endsAt` parte quando si apre il voto, uguale per tutti: chi tiene aperta la Gazzetta non ferma gli altri.
- Effetto in corso: `state.councilEffect` = `{key, zone?, day}`. Lo leggono `moveCost`, `canReach`, `priceFor`, la creazione delle sfide, `answerLocals`, la cattura, il cambio di fase e il pagamento delle scommesse. Si azzera all'alba e a "Nuova partita".
- Proposte e valori in `lib/table/council.dart`.
- I nomi sono indicativi: se la app ne usa già altri, restano quelli.
- **Dal vivo**: non implementare per ora.

**Ordine consigliato**: prima voto e interfaccia con 6 proposte semplici (`guaritori`, `mercato`, `strade`, `tregua`, `arena`, `appello`: due per gruppo), poi le altre.

## 5. Leggendario come avversario comune (In discussione)
Idea di Ale del 25 dicembre, da approfondire: non implementare. Punti di partenza:
- i PS del leggendario restano tra uno sfidante e l'altro, così lo si batte insieme (`analisi-struttura-gioco.md` 7.1);
- se nessuno lo ferma entro un certo tempo, ci perdono tutti;
- il Consiglio potrebbe votare come affrontarlo;
- va ridefinito il titolo **Cacciatore di leggende** ("batti un leggendario"): vale il colpo finale, o basta aver partecipato?

## 6. Da decidere
1. Voto dal secondo giorno, o già dal primo? In una partita di 3 giorni dal secondo sono solo 2 Consigli.
2. Voti svelati con i nomi alla fine: va bene?
3. 60 secondi bastano per discutere?
4. Quali delle 12 proposte tenere.
