# Zenitia — Gazzetta di Zenitia (notiziario del mattino)

Bozza del 21 dicembre, con le decisioni del 24 dicembre. Implementata il 24 dicembre sul ramo `gazzetta` (vedi README,
"La Gazzetta di Zenitia").

## Decisioni del 24 dicembre
- **Solo notizie vere**: quelle utili sono sempre corrette e vengono dai dati della partita. Niente notizie false né
  smentite. Quelle di colore sono storie del mondo e non danno informazioni di gioco.
- **Notizie utili in gioco**: Traffico, Evento in arrivo, Leggendario, Strumento lasciato, Cronaca. Il Capopalestra resta
  fuori finché non ci sono i capipalestra itineranti (`capopalestra-itinerante.md`).
- **Edizione completa**: sì, 2 monete.
- **Regioni**: Nevalta (Regione innevata), Fumaria (Vulcano), Altafronda (Giungla), Spigadoro (Campi e fattoria),
  Girovento (Colline ventose), Calabianca (Isola dei relitti), rinominate in tutta l'app.
- **Dove**: al tavolo e in solitario (il Traffico conta anche gli spostamenti dei rivali NPC). Dal vivo no.

## 0. L'idea
La Gazzetta è stampata dai rilegatori di Corteluce e distribuita all'alba dai bambini corrieri (`ambientazione.md`). A ogni
nuovo giorno tutti leggono qualche notizia: un po' di colore sul mondo e qualcosa di utile su quello che succede in partita.

## 1. Come funziona
- A ogni alba la app estrae **3 notizie**: **2 di colore** (sezione 3) e **1 utile** (sezione 2), da regioni diverse tra
  quelle in gioco.
- Nessuna notizia di colore si ripete nella stessa partita.
- Si apre con il popup del cambio di fase; la spilla fa un lampo bianco. Si può rileggere dalla spilla per tutto il giorno.

## 2. Notizie utili

| Tipo | Esempio | Da dove viene |
|---|---|---|
| Traffico | "Ieri gran viavai a Fumaria" | la regione con più ingressi il giorno prima |
| Evento in arrivo | "I vecchi di Nevalta sentono odore di bufera" | eventi già pianificati |
| Leggendario | "Strane luci a Fumaria" | leggendario in arrivo o comparso |
| Strumento lasciato | "Smarrito un oggetto a Rocca d'Ocra" | strumenti lasciati nei settori: solo la regione |
| Cronaca | "Marco batte il favorito Luca, Sara vince 6 monete" | lotte e scommesse del giorno prima |

- Traffico: dice solo la regione, mai i nomi, il numero di passaggi o il settore. A pari merito una a caso.
- Una notizia esce solo se ha dati veri dietro: il primo giorno niente Traffico né Cronaca.
- Se non c'è nessuna notizia utile disponibile, esce una terza di colore.

## 3. Notizie di colore
I testi sono in `lib/table/gazette.dart` (`kGazetteColorNews`), 5 per regione.

## 4. Edizioni
- **Gratuita**: le 3 notizie, uguali per tutti.
- **Completa**: 2 monete, solo per chi la compra, con una seconda notizia utile di tipo diverso.
