import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../abilities.dart';
import '../constants.dart';
import '../families.dart';
import '../progress.dart';
import '../table/paper_rules.dart';
import '../table/zones.dart';

/// Scheda del personaggio per il gioco da tavolo di carta: un foglio A4 da tagliare a metà, sopra la scheda
/// personale già compilata, sotto la scheda viaggio. PS ed energie si segnano con i dadi.
///
/// Usa le statistiche di creazione (senza i livelli della partita online): sul tavolo si riparte dal livello 1.
class PaperSheetService {
  static final _ink = PdfColor.fromHex('#2B2420');
  static final _sub = PdfColor.fromHex('#5B5048');
  static final _line = PdfColor.fromHex('#8A8074');
  static final _accent = PdfColor.fromHex('#A8533F');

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

  /// Crea il PDF e lo consegna (sul web lo scarica, sul telefono apre la condivisione).
  static Future<void> share({
    required String player,
    required Map<String, dynamic> pokemon,
    required Map<String, Map<String, dynamic>> moves,
  }) async {
    final bytes = await build(player: player, pokemon: pokemon, moves: moves);
    final name = player.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    await Printing.sharePdf(bytes: bytes, filename: 'zenitia-scheda-$name.pdf');
  }

  static Future<Uint8List> build({
    required String player,
    required Map<String, dynamic> pokemon,
    required Map<String, Map<String, dynamic>> moves,
  }) {
    final doc = pw.Document(title: 'Zenitia - scheda di ${pdfText(player)}');
    final half = PdfPageFormat.a4.height / 2;
    const pad = pw.EdgeInsets.fromLTRB(34, 22, 34, 12);
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.SizedBox(height: half - 1, child: pw.Padding(padding: pad, child: _personal(player, pokemon, moves))),
        pw.Container(
          height: 1,
          decoration: pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(width: .5, color: _line, style: pw.BorderStyle.dashed))),
        ),
        pw.SizedBox(height: half - 1, child: pw.Padding(padding: pad, child: _travel(player))),
      ]),
    ));
    return doc.save();
  }

  static pw.Widget _t(String s, {double size = 8, bool bold = false, PdfColor? color, pw.TextAlign? align, int? maxLines}) => pw.Text(
        pdfText(s),
        textAlign: align,
        maxLines: maxLines,
        style: pw.TextStyle(fontSize: size, color: color ?? _ink, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal),
      );

  static pw.Widget _box({double w = 15, double h = 15, String? text}) => pw.Container(
        width: w,
        height: h,
        alignment: pw.Alignment.center,
        decoration: pw.BoxDecoration(border: pw.Border.all(width: .7, color: _ink)),
        child: text == null ? null : _t(text, size: 10, bold: true),
      );

  static int _n(dynamic v) => v is num ? v.toInt() : 0;

  // ---- metà di sopra: scheda personale
  static pw.Widget _personal(String player, Map<String, dynamic> pk, Map<String, Map<String, dynamic>> moves) {
    // sul tavolo si riparte dal livello 1: niente punti guadagnati nella partita online
    final base = {...pk}..remove('gameStatBonus');
    final types = pokemonTypes(base);
    final families = paperFamilies(types);
    final main = types.isEmpty ? '' : types.first;
    final start = '${pk['startAbility'] ?? ''}';
    List<String> list(String k) => [for (final x in (pk[k] as List?) ?? const []) '$x'];
    final weak = paperFamilies(list('Debolezze'));
    final resist = [for (final f in paperFamilies(list('Resistenze'))) if (!weak.contains(f)) f];
    final names = moves.keys.toList()..sort();

    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Expanded(
            child: _t('$player${pk['PkmName'] == null ? '' : ' · ${pk['PkmName']}'}', size: 16, bold: true, maxLines: 1)),
        if (types.isNotEmpty) _t('${families.join(' e ')} (${types.join(', ')})', size: 9, bold: true, color: _accent),
      ]),
      pw.SizedBox(height: 3),
      _t('Debole a: ${weak.isEmpty ? 'nessuna' : weak.join(', ')}.  Resiste a: ${resist.isEmpty ? 'nessuna' : resist.join(', ')}.',
          color: _sub),
      pw.SizedBox(height: 7),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.SizedBox(
          width: 172,
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            for (final e in kStatLabels.entries)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 3),
                child: pw.Row(children: [
                  _box(w: 21, h: 17, text: '${_n(base[e.key])}'),
                  pw.SizedBox(width: 5),
                  pw.Expanded(
                    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                      _t(e.value, size: 8.5, bold: true),
                      _t(_statNote(e.key, base), size: 6.8, color: _sub),
                    ]),
                  ),
                ]),
              ),
          ]),
        ),
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            pw.Row(children: [
              _dice('PS', 'massimo ${maxHpOf(base)}'),
              pw.SizedBox(width: 8),
              _dice('Energie', 'si parte da $kBaseEnergy'),
              pw.SizedBox(width: 8),
              _dice('Borsa', '${bagBaseOf(base)} strumenti', dice: false),
            ]),
            pw.SizedBox(height: 6),
            for (var i = 0; i < names.length; i++) _move(i + 1, names[i], moves[names[i]]!, base),
            if (names.isEmpty) _t('Nessuna mossa: creale nella app e ristampa la scheda.', color: _accent),
          ]),
        ),
      ]),
      pw.SizedBox(height: 4),
      pw.Row(children: [
        pw.Expanded(child: _t('Abilità di ${familyOfType(main)?.name ?? '-'}', size: 9, bold: true)),
        _t('spunta quando la impari', size: 6.8, color: _sub),
        pw.SizedBox(width: 12),
        _t('pronta alla fase', size: 6.8, color: _sub),
      ]),
      pw.SizedBox(height: 2),
      for (final a in paperAbilities(main)) _ability(a, base, known: a.key == start),
      pw.Row(children: [
        _t('Da catture (al massimo 2)', size: 7.5, bold: true),
        for (var i = 0; i < 2; i++) ...[pw.SizedBox(width: 8), pw.Expanded(child: _write())],
      ]),
      pw.SizedBox(height: 7),
      pw.Row(children: [
        _t('PE', bold: true),
        pw.SizedBox(width: 4),
        for (var i = 1; i <= 12; i++)
          pw.Padding(
            padding: const pw.EdgeInsets.only(right: 2),
            child: _box(w: 15, h: 13, text: const {3: 'L2', 7: 'L3', 12: 'L4'}[i]),
          ),
        pw.Spacer(),
        _t('Medaglie', bold: true),
        pw.SizedBox(width: 4),
        for (var i = 0; i < 4; i++) pw.Padding(padding: const pw.EdgeInsets.only(right: 2), child: _box(w: 13, h: 13)),
        pw.Spacer(),
        _t('Indizi', bold: true),
        pw.SizedBox(width: 4),
        for (var i = 0; i < 3; i++) pw.Padding(padding: const pw.EdgeInsets.only(right: 2), child: _box(w: 13, h: 13)),
        pw.Spacer(),
        _t('Monete', bold: true),
        pw.SizedBox(width: 4),
        _box(w: 34, h: 13),
      ]),
      pw.SizedBox(height: 6),
      pw.Wrap(spacing: 4, runSpacing: 3, children: [
        for (final s in kPaperItems)
          pw.SizedBox(
            width: 84,
            child: pw.Row(children: [_box(w: 13, h: 12), pw.SizedBox(width: 3), pw.Expanded(child: _t(s, size: 7, maxLines: 1))]),
          ),
      ]),
    ]);
  }

  static String _statNote(String key, Map<String, dynamic> pk) {
    final v = _n(pk[key]);
    switch (key) {
      case 'Atk':
        return '+${v ~/ 2} al d20 con le mosse fisiche';
      case 'AtkSpec':
        final cut = magicCooldownCut(pk);
        return '+${v ~/ 2} al d20 con le magiche${cut > 0 ? ', ricariche -$cut' : ''}';
      case 'Def':
        return 'per colpirti di fisico serve ${paperHitTarget(v)}';
      case 'DefSpec':
        return 'di magia serve ${paperHitTarget(v)}, eviti effetti con $v o meno';
      case 'Vel':
        return '+$v al d20 per fuggire';
      default:
        return 'cerca: d20 fino a ${3 + v ~/ 2} (impervi ${6 + v ~/ 2})';
    }
  }

  /// Riquadro dove appoggiare i dadi che segnano PS ed energie.
  static pw.Widget _dice(String title, String note, {bool dice = true}) => pw.Expanded(
        child: pw.Container(
          height: 44,
          padding: const pw.EdgeInsets.all(4),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(width: .9, color: _accent),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(5)),
          ),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Row(children: [_t(title, size: 9, bold: true), pw.Spacer(), if (dice) _t('dadi qui', size: 6, color: _sub)]),
            _t(note, size: 7, color: _sub),
          ]),
        ),
      );

  static pw.Widget _move(int n, String name, Map<String, dynamic> m, Map<String, dynamic> pk) {
    final dmg = _n(m['Dmg']), magic = m['MoveTypo'] == 'Speciale';
    final bonus = _n(pk[magic ? 'AtkSpec' : 'Atk']) ~/ 2;
    final type = '${m['MoveType'] ?? ''}';
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 4),
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(width: .7, color: _line),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(5)),
      ),
      child: pw.Row(children: [
        _t('$n', size: 13, bold: true, color: _accent),
        pw.SizedBox(width: 7),
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            _t(name, size: 9.5, bold: true, maxLines: 1),
            _t('${magic ? 'Magica' : 'Fisica'} · $type (${familyOfType(type)?.name ?? '-'})', size: 7, color: _sub),
          ]),
        ),
        _t('d20 + $bonus', size: 9),
        pw.SizedBox(width: 10),
        _t(paperDieForDmg(dmg), size: 11, bold: true),
        pw.SizedBox(width: 10),
        _t('${energyCostForDmg(dmg)} en.', size: 9),
      ]),
    );
  }

  static pw.Widget _ability(AbilityDef a, Map<String, dynamic> pk, {required bool known}) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 4),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          _box(w: 12, h: 12, text: known ? 'X' : null),
          pw.SizedBox(width: 6),
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              _t(a.active ? '${a.name} · 1 azione · ricarica ${_cooldown(pk, a)}' : '${a.name} · sempre attiva', size: 8, bold: true),
              _t(kPaperAbilityText[a.key] ?? a.text, size: 7.4),
            ]),
          ),
          pw.SizedBox(width: 8),
          if (a.active) _box(w: 42, h: 14) else pw.SizedBox(width: 42),
        ]),
      );

  static int _cooldown(Map<String, dynamic> pk, AbilityDef a) {
    final v = a.cooldown - magicCooldownCut(pk);
    return v < 1 ? 1 : v;
  }

  static pw.Widget _write() =>
      pw.Container(height: 12, decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: .5, color: _line))));

  // ---- metà di sotto: scheda viaggio
  static pw.Widget _travel(String player) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          _t('Scheda viaggio', size: 14, bold: true),
          pw.SizedBox(width: 10),
          pw.Expanded(child: _t('Segnalino sulla destinazione, poi copri la scheda. Barra le regioni che non sono in gioco.', color: _sub)),
          _t(player, size: 9, bold: true, color: _accent),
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
                    color: PdfColor.fromHex(_zoneColors[z.id] ?? '#777777'),
                    child: _t(z.name, size: 7.5, bold: true, color: PdfColors.white),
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
          _t('${i + 1}. ${kPaperSectorNames[zone]![i]}', size: 6.8, bold: true, align: pw.TextAlign.center),
          pw.Spacer(),
          _t(_sectorLabels[kDefaultSectors[zone]![i]]!, size: 6.5, color: _sub),
        ]),
      );
}
