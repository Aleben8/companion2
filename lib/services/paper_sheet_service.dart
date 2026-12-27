import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../abilities.dart';
import '../constants.dart';
import '../progress.dart';
import '../table/paper_rules.dart';
import '../table/zones.dart';

/// Scheda del personaggio per il gioco da tavolo di carta: un foglio A4 da tagliare a metà, sopra la scheda
/// personale già compilata (stile del mockup di Ale, 27 dicembre 2026), sotto la scheda viaggio. Le mosse si
/// scrivono a mano sulle schede a parte; PS ed energie si segnano con i dadi.
///
/// Usa le statistiche di creazione (senza i livelli della partita online): sul tavolo si riparte dal livello 1.
/// Font: Berkshire Swash (titoli, lo stesso dell'app) e Poppins (testi, in assets/pdf).
class PaperSheetService {
  static final _ink = PdfColor.fromHex('#3A3A3A');
  static final _sub = PdfColor.fromHex('#6A6A6A');
  static final _tab = PdfColor.fromHex('#555555');
  static final _shadow = PdfColor.fromHex('#C4C4C4');
  static final _edge = PdfColor.fromHex('#E6E6E6');

  static const _zoneColors = {
    'hub': '#8C7B60', 'giungla': '#5F7A42', 'canyon': '#A9643C', 'neve': '#5E86A8',
    'vulcano': '#A8533F', 'campi': '#96803F', 'isola': '#3E7F96', 'colline': '#4F7A80',
  };
  static const _sectorLabels = {
    SectorType.cittadino: 'Città',
    SectorType.selvaggio: 'Selvaggio',
    SectorType.impervio: 'Impervio',
    SectorType.rifugio: 'Rifugio',
    SectorType.passaggio: 'Passaggio',
  };

  /// Cosa fa ogni statistica sul tavolo (riga sotto la statistica, come nel mockup).
  static const kStatHelp = {
    'Atk': 'Aumenta lo spazio nella borsa e il colpo delle mosse fisiche',
    'AtkSpec': 'Colpo delle mosse magiche; con 6 e con 10 accorcia le ricariche',
    'Def': 'Aumenta i Punti vita e ti difende dalle mosse fisiche',
    'DefSpec': 'Ti difende dalle mosse magiche e dagli effetti degli altri',
    'Vel': 'Aiuta a fuggire e a passare inosservato',
    'Per': 'Aiuta a cercare e a notare tracce, lotte e strumenti',
  };

  /// Icone delle statistiche (assets/images/icons/scheda/stat_<chiave>.png). Per ora c'è solo la Forza (ritagliata
  /// dal mockup): le altre hanno l'iniziale finché Ale non manda le icone.
  static const _statIcons = {'Atk': 'stat_forza'};

  static pw.Font? _title, _body, _medium;
  static final Map<String, pw.MemoryImage> _images = {};

  static Future<void> _load() async {
    Future<pw.Font> font(String f) async => pw.Font.ttf(await rootBundle.load('assets/pdf/$f.ttf'));
    _title ??= pw.Font.ttf(await rootBundle.load('assets/fonts/BerkshireSwash.ttf'));
    _body ??= await font('Poppins-Regular');
    _medium ??= await font('Poppins-Medium');
    for (final n in ['stat_forza', 'energia_filigrana', 'vita_filigrana']) {
      if (_images.containsKey(n)) continue;
      final b = await rootBundle.load('assets/images/icons/scheda/$n.png');
      _images[n] = pw.MemoryImage(b.buffer.asUint8List());
    }
  }

  /// Crea il PDF e lo consegna (sul web lo scarica, sul telefono apre la condivisione).
  static Future<void> share({required String player, required Map<String, dynamic> pokemon}) async {
    final bytes = await build(player: player, pokemon: pokemon);
    final name = player.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    await Printing.sharePdf(bytes: bytes, filename: 'zenitia-scheda-$name.pdf');
  }

  static Future<Uint8List> build({required String player, required Map<String, dynamic> pokemon}) async {
    await _load();
    final doc = pw.Document(
      title: 'Zenitia - scheda di ${pdfText(player)}',
      theme: pw.ThemeData.withFont(base: _body, bold: _medium),
    );
    final half = PdfPageFormat.a4.height / 2;
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.SizedBox(
            height: half - 1,
            child: pw.Padding(padding: const pw.EdgeInsets.fromLTRB(24, 12, 24, 6), child: _personal(player, pokemon))),
        pw.Container(
          height: 1,
          decoration: pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(width: .5, color: _sub, style: pw.BorderStyle.dashed))),
        ),
        pw.SizedBox(
            height: half - 1,
            child: pw.Padding(padding: const pw.EdgeInsets.fromLTRB(30, 22, 30, 12), child: _travel(player))),
      ]),
    ));
    return doc.save();
  }

  // ---- testi e mattoni del mockup

  /// Testo normale (Poppins, un po' spaziato come nel mockup).
  static pw.Widget _t(String s,
          {double size = 7, bool bold = false, PdfColor? color, pw.TextAlign? align, int? maxLines, double spacing = .25}) =>
      pw.Text(
        pdfText(s),
        textAlign: align,
        maxLines: maxLines,
        style: pw.TextStyle(
            font: bold ? _medium : _body, fontSize: size, color: color ?? _ink, letterSpacing: spacing, lineSpacing: 1),
      );

  /// Titolo in Berkshire Swash.
  static pw.Widget _h(String s, {double size = 13, PdfColor? color, pw.TextAlign? align}) => pw.Text(
        pdfText(s),
        textAlign: align,
        maxLines: 1,
        style: pw.TextStyle(font: _title, fontSize: size, color: color ?? _ink, letterSpacing: .6),
      );

  /// Scheda bianca con gli angoli arrotondati (l'ombra la mette [_lift]).
  static pw.BoxDecoration _card([double r = 9]) => pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.all(pw.Radius.circular(r)),
        border: pw.Border.all(width: .4, color: _edge),
      );

  /// Riquadro interno (dove scrivere o appoggiare i dadi).
  static pw.BoxDecoration _box([double r = 4]) => _card(r);

  /// L'ombra del mockup: un bordo grigio sotto la scheda. Le ombre sfumate del PDF si vedono male e pesano.
  static pw.Widget _lift(pw.Widget child, {double r = 9, double drop = 1.8, pw.EdgeInsets? margin}) => pw.Container(
        margin: margin,
        padding: pw.EdgeInsets.only(bottom: drop),
        decoration: pw.BoxDecoration(color: _shadow, borderRadius: pw.BorderRadius.all(pw.Radius.circular(r))),
        child: child,
      );

  static pw.Widget _check({bool on = false, double s = 7}) => pw.Container(
        width: s,
        height: s,
        alignment: pw.Alignment.center,
        decoration: pw.BoxDecoration(border: pw.Border.all(width: .6, color: _ink), borderRadius: const pw.BorderRadius.all(pw.Radius.circular(1.5))),
        child: on ? _t('X', size: s * .8, bold: true, spacing: 0) : null,
      );

  static int _n(dynamic v) => v is num ? v.toInt() : 0;

  // ---- metà di sopra: scheda personale

  static pw.Widget _personal(String player, Map<String, dynamic> pk) {
    // sul tavolo si riparte dal livello 1: niente punti guadagnati nella partita online
    final base = {...pk}..remove('gameStatBonus');
    final types = pokemonTypes(base);
    final families = paperFamilies(types);
    final main = types.isEmpty ? '' : types.first;
    final start = '${pk['startAbility'] ?? ''}';
    List<String> list(String k) => [for (final x in (pk[k] as List?) ?? const []) '$x'];
    final weak = paperFamilies(list('Debolezze'));
    final resist = [for (final f in paperFamilies(list('Resistenze'))) if (!weak.contains(f)) f];
    final abilities = paperAbilities(main);

    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Expanded(child: _h('$player${pk['PkmName'] == null ? '' : ' · ${pk['PkmName']}'}', size: 17)),
        if (types.isNotEmpty) _t('${families.join(' e ')}  (${types.join(', ')})', size: 7.5, bold: true),
      ]),
      _t('Debole a: ${weak.isEmpty ? 'nessuna' : weak.join(', ')}.   Resiste a: ${resist.isEmpty ? 'nessuna' : resist.join(', ')}.',
          size: 6, color: _sub, maxLines: 1),
      pw.SizedBox(height: 6),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        // statistiche
        pw.SizedBox(
          width: 232,
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            pw.Center(child: _h('Statistiche', size: 14)),
            pw.SizedBox(height: 3),
            for (final e in kStatLabels.entries) _stat(e.key, e.value, _n(base[e.key])),
          ]),
        ),
        pw.SizedBox(width: 12),
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            pw.Row(children: [
              pw.Expanded(child: _energy()),
              pw.SizedBox(width: 9),
              pw.Expanded(child: _life(maxHpOf(base))),
            ]),
            pw.SizedBox(height: 6),
            for (final a in abilities.where((a) => !a.active)) _passive(a, known: a.key == start),
            pw.SizedBox(height: 5),
            _actives([for (final a in abilities) if (a.active) a], base, start),
          ]),
        ),
      ]),
      pw.SizedBox(height: 5),
      _progress(bagBaseOf(base)),
    ]);
  }

  /// Una statistica: nome nella linguetta scura, Base (compilata) e Bonus (a mano), icona, e sotto cosa fa.
  static pw.Widget _stat(String key, String label, int value) {
    final icon = _statIcons[key];
    return _lift(r: 6, margin: const pw.EdgeInsets.only(bottom: 5), pw.Container(
      decoration: _card(6),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.SizedBox(
          height: 23,
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Container(
              width: 66,
              height: 15,
              alignment: pw.Alignment.center,
              decoration: pw.BoxDecoration(
                color: _tab,
                borderRadius: const pw.BorderRadius.only(topLeft: pw.Radius.circular(6), bottomRight: pw.Radius.circular(6)),
              ),
              child: _h(label, size: 8.5, color: PdfColors.white),
            ),
            pw.Spacer(),
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 2),
              child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                _valueBox('Base', '$value', 40),
                pw.SizedBox(width: 4),
                _valueBox('Bonus', null, 27),
              ]),
            ),
            pw.SizedBox(width: 8),
            pw.Container(
              width: 23,
              height: 21,
              margin: const pw.EdgeInsets.only(top: 2),
              alignment: pw.Alignment.center,
              decoration: pw.BoxDecoration(
                color: _tab,
                borderRadius: const pw.BorderRadius.only(topLeft: pw.Radius.circular(5), bottomRight: pw.Radius.circular(5)),
              ),
              child: icon == null
                  ? _h(label.substring(0, 1), size: 11, color: PdfColors.white)
                  : pw.Image(_images[icon]!, height: 15, fit: pw.BoxFit.contain),
            ),
          ]),
        ),
        pw.Container(
          height: 10,
          alignment: pw.Alignment.center,
          decoration: pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(width: .4, color: PdfColor.fromHex('#DDDDDD')))),
          child: _t(kStatHelp[key] ?? '', size: 5.4, color: _sub, maxLines: 1),
        ),
      ]),
    ));
  }

  /// Riquadro con il valore in alto (o vuoto) e l'etichetta in basso, come Base e Bonus del mockup.
  static pw.Widget _valueBox(String label, String? value, double w, {double h = 19}) => _lift(r: 4, drop: 1.3, pw.Container(
        width: w,
        height: h,
        padding: const pw.EdgeInsets.only(bottom: 1.5),
        decoration: _box(),
        child: pw.Column(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
          if (value != null) pw.Expanded(child: pw.Center(child: _t(value, size: 9.5, bold: true, spacing: 0))),
          _t(label, size: 5, color: _sub, spacing: .1),
        ]),
      ));

  /// Scheda con la filigrana che esce dal bordo destro (fiamma per le energie, cuore per i PS).
  static pw.Widget _markCard({required String mark, required List<pw.Widget> children, double h = 80}) => _lift(pw.Container(
        height: h,
        decoration: _card(),
        child: pw.ClipRRect(
          horizontalRadius: 9,
          verticalRadius: 9,
          child: pw.Stack(overflow: pw.Overflow.clip, children: [
            pw.Positioned(right: -14, top: 6, child: pw.Image(_images[mark]!, height: h - 10, fit: pw.BoxFit.contain)),
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(7, 5, 7, 5),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: children),
            ),
          ]),
        ),
      ));

  static pw.Widget _diceBox() => _lift(r: 5, drop: 1.5, margin: const pw.EdgeInsets.only(right: 26),
      pw.Container(height: 28, decoration: _box(5)));

  static pw.Widget _energy() => _markCard(mark: 'energia_filigrana', children: [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          _h('Max: $kBaseEnergy', size: 7.5),
          pw.Expanded(child: _h('Energie', size: 13, align: pw.TextAlign.center)),
          pw.SizedBox(width: 24),
        ]),
        pw.SizedBox(height: 4),
        _diceBox(),
      ]);

  static pw.Widget _life(int max) => _markCard(mark: 'vita_filigrana', children: [
        pw.Padding(padding: const pw.EdgeInsets.only(right: 20), child: _h('Punti Vita', size: 13, align: pw.TextAlign.center)),
        pw.SizedBox(height: 3),
        _diceBox(),
        pw.SizedBox(height: 3),
        _h('Max: $kHpBase + Costituzione = $max', size: 7),
      ]);

  static pw.Widget _abilityText(AbilityDef a, {required bool known}) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(children: [
            pw.Expanded(child: _t(a.name, size: 7, bold: true)),
            _check(on: known),
          ]),
          pw.SizedBox(height: 1),
          _t(kPaperAbilityText[a.key] ?? a.text, size: 5.7, maxLines: 3),
        ],
      );

  static pw.Widget _passive(AbilityDef a, {required bool known}) => _lift(pw.Container(
        padding: const pw.EdgeInsets.fromLTRB(8, 4, 8, 7),
        decoration: _card(),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            _h('Abilità Passiva:', size: 11),
            pw.Spacer(),
            _t('spunta quando la impari', size: 4.8, color: _sub),
          ]),
          _t('Una volta ottenuta, questa abilità rimane sempre attiva e non richiede tempi di ricarica',
              size: 5.4, color: _sub),
          pw.SizedBox(height: 3),
          _lift(r: 4, drop: 1.5, pw.Container(
            padding: const pw.EdgeInsets.fromLTRB(5, 3, 5, 4),
            decoration: _box(),
            child: _abilityText(a, known: known),
          )),
        ]),
      ));

  static pw.Widget _actives(List<AbilityDef> list, Map<String, dynamic> pk, String start) => _lift(pw.Container(
        padding: const pw.EdgeInsets.fromLTRB(8, 4, 8, 7),
        decoration: _card(),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            _h('Abilità Attivata:', size: 11),
            pw.Spacer(),
            _t('1 azione · si usa di nuovo dopo la ricarica (fasi)', size: 4.8, color: _sub),
          ]),
          pw.SizedBox(height: 3),
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0) pw.SizedBox(height: 4),
            pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Expanded(
                child: _lift(r: 4, drop: 1.3, pw.Container(
                  height: 37,
                  padding: const pw.EdgeInsets.fromLTRB(5, 3, 5, 3),
                  decoration: _box(),
                  child: _abilityText(list[i], known: list[i].key == start),
                )),
              ),
              pw.SizedBox(width: 6),
              _valueBox('Ricarica', '${_cooldown(pk, list[i])}', 34, h: 37),
            ]),
          ],
        ]),
      ));

  static int _cooldown(Map<String, dynamic> pk, AbilityDef a) {
    final v = a.cooldown - magicCooldownCut(pk);
    return v < 1 ? 1 : v;
  }

  /// In fondo: PE, medaglie, indizi, monete, abilità delle catture e borsa.
  static pw.Widget _progress(int bag) {
    pw.Widget boxes(int n, {Map<int, String> labels = const {}}) => pw.Row(children: [
          for (var i = 1; i <= n; i++)
            _lift(r: 2, drop: 1, margin: const pw.EdgeInsets.only(left: 2), pw.Container(
              width: 11,
              height: 11,
              alignment: pw.Alignment.center,
              decoration: _box(2),
              child: labels[i] == null ? null : _t(labels[i]!, size: 5, bold: true, spacing: 0),
            )),
        ]);
    pw.Widget line() => pw.Container(
        height: 9, decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: .5, color: _sub))));
    return _lift(pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(8, 5, 8, 6),
      decoration: _card(),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Row(children: [
          _h('PE', size: 9),
          boxes(12, labels: const {3: 'L2', 7: 'L3', 12: 'L4'}),
          pw.Spacer(),
          _h('Medaglie', size: 9),
          boxes(4),
          pw.Spacer(),
          _h('Indizi', size: 9),
          boxes(3),
          pw.Spacer(),
          _h('Monete', size: 9),
          pw.SizedBox(width: 3),
          _lift(r: 2, drop: 1, pw.Container(width: 34, height: 11, decoration: _box(2))),
        ]),
        pw.SizedBox(height: 4),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          _h('Abilità da catture (al massimo 2)', size: 8.5),
          pw.SizedBox(width: 8),
          pw.Expanded(child: line()),
          pw.SizedBox(width: 10),
          pw.Expanded(child: line()),
        ]),
        pw.SizedBox(height: 5),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(
            width: 52,
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              _h('Borsa', size: 9),
              _t('$bag posti', size: 5.5, color: _sub),
            ]),
          ),
          pw.Expanded(
            child: pw.Wrap(spacing: 3, runSpacing: 2.5, children: [
              for (final s in kPaperItems)
                pw.SizedBox(
                  width: 76,
                  child: pw.Row(children: [
                    _check(s: 7.5),
                    pw.SizedBox(width: 3),
                    pw.Expanded(child: _t(s, size: 5.6, maxLines: 1, spacing: .1)),
                  ]),
                ),
            ]),
          ),
        ]),
      ]),
    ));
  }

  // ---- metà di sotto: scheda viaggio

  static pw.Widget _travel(String player) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          _h('Scheda viaggio', size: 16),
          pw.SizedBox(width: 10),
          pw.Expanded(
              child: _t('Segnalino sulla destinazione, poi copri la scheda. Barra le regioni che non sono in gioco.',
                  size: 6.5, color: _sub)),
          _h(player, size: 10),
        ]),
        pw.SizedBox(height: 7),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          for (final z in kZones)
            pw.Expanded(
              child: pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 2),
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
                  pw.Container(
                    height: 18,
                    alignment: pw.Alignment.center,
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromHex(_zoneColors[z.id] ?? '#777777'),
                      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                    ),
                    child: _h(z.name, size: 8.5, color: PdfColors.white),
                  ),
                  for (var i = 0; i < (kDefaultSectors[z.id] ?? const <SectorType>[]).length; i++) _sector(z.id, i),
                ]),
              ),
            ),
        ]),
      ]);

  static pw.Widget _sector(String zone, int i) => pw.Container(
        height: 60,
        margin: const pw.EdgeInsets.only(top: 4),
        padding: const pw.EdgeInsets.all(3),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(width: .9, color: PdfColor.fromHex(_zoneColors[zone] ?? '#777777')),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        ),
        child: pw.Column(children: [
          _t('${i + 1}. ${kPaperSectorNames[zone]![i]}', size: 6.2, bold: true, align: pw.TextAlign.center, spacing: 0),
          pw.Spacer(),
          _t(_sectorLabels[kDefaultSectors[zone]![i]]!, size: 5.8, color: _sub),
        ]),
      );
}
