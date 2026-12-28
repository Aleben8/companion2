/// Gioco da tavolo di carta (gioco-da-tavolo.md): regole pure per la scheda da stampare. Nessun effetto sulla app.
library;

import '../abilities.dart';
import '../families.dart';

/// Dado di una mossa sul tavolo, dal suo Dmg (1-7). I costi in energia restano quelli della app (`energyCostForDmg`).
String paperDieForDmg(int dmg) {
  if (dmg <= 1) return 'd6';
  if (dmg == 2) return 'd8';
  if (dmg == 3) return 'd10';
  return dmg == 4 ? 'd12' : 'd12 + ${dmg - 4}';
}

/// Numero che un altro giocatore deve raggiungere per colpirti: 5 + metà della difesa (Costituzione o Scudo magico).
int paperHitTarget(int defense) => 5 + defense ~/ 2;

/// Famiglie dei [types], senza doppioni e nell'ordine di [kFamilies]. Sul tavolo debolezze e resistenze vanno per famiglia.
List<String> paperFamilies(Iterable<String> types) {
  final keys = {for (final t in types) familyOfType(t)?.key};
  return [for (final f in kFamilies) if (keys.contains(f.key)) f.name];
}

/// Testi delle abilità riscritti per il tavolo (posizioni visibili, movimento nascosto). Un "giro" è una fase.
/// Le abilità che mancano qui non sono nel gioco di carta.
const Map<String, String> kPaperAbilityText = {
  Ab.ardore: 'In questa fase e nella prossima le tue mosse Fuoco fanno +1 danno.',
  Ab.fiammata: 'Nella prossima fase spostarsi dentro la tua regione costa +1 azione. Non vale per te.',
  Ab.sangueCaldo: 'L’evento di Fumaria non ti tocca. Il veleno che dai dura 1 turno in più.',
  Ab.idratazione: 'Recuperi subito 5 PS.',
  Ab.pioggia: 'Nella prossima fase ti muovi nascosto.',
  Ab.nuotatore: 'L’evento di Calabianca non ti tocca: entri nei settori sommersi.',
  Ab.ibernazione: 'Recuperi 5 PS. Fino alla fine della prossima fase nessuno può sfidarti e tu non puoi sfidare.',
  Ab.gelata: 'Per le prossime 2 fasi spostarsi nel tuo settore dalla stessa regione costa +1 azione. Non vale per te.',
  Ab.pelleSpessa: 'La bufera non ti tocca.',
  Ab.fiuto: 'Scopri chi è nascosto nel tuo settore e quanti indizi ci sono (sul telefono).',
  Ab.rovi: 'Per le prossime 2 fasi chi entra nel tuo settore perde 2 PS (mai sotto 1) e, se era nascosto, si scopre.',
  Ab.fotosintesi: 'All’inizio di ogni fase recuperi 2 PS.',
  Ab.scavo: 'Tira un d20: con 10 o meno trovi uno strumento a caso.',
  Ab.barricata: 'Nella prossima fase nessun altro può entrare nel tuo settore. Non dove c’è un capopalestra o un leggendario.',
  Ab.corazza: 'In lotta la Difesa ti dà 2 energie in più (5 invece di 3).',
  Ab.ricognizione: 'Nella prossima fase, prima della rivelazione, guardi la scheda viaggio di un giocatore e puoi cambiare la tua.',
  Ab.impulso: 'Chi è nascosto nella tua regione si scopre. Può essere sfidato in questa fase.',
  Ab.correnti: 'Una volta al giorno un tuo cambio di regione è nascosto.',
  Ab.sonda: 'Togli dal tuo settore Trappole ed effetti degli altri (Gelata, Rovi, Barricata) e scopri di chi erano.',
  Ab.rinforzo: 'Nella prossima lotta, entro 2 fasi, il primo colpo che subisci è dimezzato.',
  Ab.lega: 'La tua borsa contiene 2 strumenti in più.',
  Ab.benedizione: 'Tu e tutti i giocatori nel tuo settore recuperate 8 PS.',
  Ab.auraDrago: 'Nella prossima lotta contro un giocatore, entro 2 fasi, l’avversario parte con 2 energie in meno.',
  Ab.sangueAntico: '+2 al dado contro il leggendario. +2 monete quando batti un capopalestra.',
  Ab.depistaggio: 'Nella prossima fase riveli due destinazioni, una vera e una falsa. Valgono le regole di chi è nascosto.',
  Ab.spavento: 'Un giocatore nel tuo settore perde 1 azione in questa fase, o nella prossima se le ha finite.',
  Ab.menteLucida: 'Impulso, Fiuto e Cristallo risonatore non ti scoprono quando sei nascosto.',
  Ab.secrezione: 'Nella prossima lotta, entro 2 fasi, il tuo primo colpo a segno avvelena: 1 danno alla fine di ognuno dei 3 turni dopo.',
  Ab.borseggio: 'Un giocatore nel tuo settore ti dà 3 monete oppure uno strumento a caso: scegli tu.',
  Ab.immunita: 'Il veleno non ti colpisce.',
  Ab.racimolare: 'Prendi 3 monete.',
  Ab.sfida: 'Un giocatore nel tuo settore deve lottare con te: non può evitarlo. Non nei rifugi.',
  Ab.clienteAbituale: 'All’emporio ogni acquisto costa 1 moneta in meno (minimo 1).',
};

/// Le 3 abilità principali della famiglia di [type] (2 attive e 1 passiva).
List<AbilityDef> paperAbilities(String type) => abilitiesOfFamily(familyOfType(type)?.key).take(3).toList();

/// Nomi dei settori nella disposizione di partenza (`kDefaultSectors`), nello stesso ordine.
const Map<String, List<String>> kPaperSectorNames = {
  'hub': ['Piazza centrale', 'La Gilda', 'Quartiere dei canali', 'Locanda del Pellegrino', 'Stazione'],
  'giungla': ['Altafronda', 'Capanna della guaritrice', 'Approdo sul fiume', 'Albero millenario'],
  'canyon': ['Rocca d’Ocra', 'Oasi delle Palme', 'Stazione delle carovane', 'Gola del canyon'],
  'neve': ['Nevalta', 'Baita dei Pellegrini', 'Porto ghiacciato', 'Ghiacciaio'],
  'vulcano': ['Fumaria', 'Terme di Fumaria', 'Teleferica dei minatori', 'Bordo del cratere'],
  'campi': ['La fattoria', 'Granaio vecchio', 'Crocevia'],
  'isola': ['Calabianca', 'Il Faro', 'Il Relitto'],
  'colline': ['Girovento', 'Osservatorio dei venti', 'Picco dei venti'],
};

/// Strumenti del gioco di carta, nell'ordine della scheda.
const List<String> kPaperItems = [
  'Cr. di fumo', 'Cr. del potere', 'Cr. del vigore', 'Cr. dell’energia', 'Pozione di cura', 'Pozione maggiore',
  'Fiore rinascita', 'Trappola', 'Lente di ricerca', 'Cr. cercatore', 'Piuma silenzio', 'Cr. risonatore',
  'Cr. del tempo', 'Biglietto', 'Prisma', 'Quadrifoglio', 'Pergamena', 'Anima Zenit',
];

/// I font standard dei PDF conoscono solo il Latin-1: virgolette e trattini tipografici diventano quelli semplici, il
/// resto (emoji nei nomi) si toglie, senza lasciare spazi doppi.
String pdfText(String s) {
  const map = {'’': "'", '‘': "'", '“': '"', '”': '"', '–': '-', '—': '-', '−': '-', '…': '...'};
  final out = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    out.write(map[c] ?? (r >= 32 && r <= 255 && !(r >= 127 && r < 160) ? c : ''));
  }
  // un'emoji tolta non lascia spazi doppi
  return out.toString().replaceAll(RegExp(r' {2,}'), ' ').trim();
}
