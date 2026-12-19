import 'package:flutter/material.dart';

import '../table/hexmap.dart';
import '../table/zones.dart';
import '../theme.dart';
import 'hex_map_view.dart';

/// Master: dispone i settori sulla mappa a esagoni. Tocca un settore e poi un altro per scambiarli, o un esagono
/// vuoto per spostarlo lì. "Proposta" rifà la disposizione della app. Restituisce la mappa da salvare (null = annulla).
Future<HexMap?> showHexMapEditor(BuildContext context, {required HexMap initial, required List<String> zones}) =>
    showDialog<HexMap>(context: context, builder: (_) => _HexMapEditor(initial, zones));

class _HexMapEditor extends StatefulWidget {
  final HexMap initial;
  final List<String> zones;
  const _HexMapEditor(this.initial, this.zones);
  @override
  State<_HexMapEditor> createState() => _HexMapEditorState();
}

class _HexMapEditorState extends State<_HexMapEditor> {
  late HexMap _map = widget.initial;
  Hex? _sel;

  void _tap(Hex h) => setState(() {
        if (_sel == null) {
          if (_map.cellAt(h) != null) _sel = h; // si parte da un settore
        } else if (_sel == h) {
          _sel = null;
        } else {
          _map = _map.moved(_sel!, h);
          _sel = null;
        }
      });

  @override
  Widget build(BuildContext context) {
    final isolated = isolatedZones(_map, widget.zones);
    final split = [for (final z in widget.zones) if (zoneSplit(_map, z)) z];
    final sel = _sel == null ? null : _map.cellAt(_sel!);
    return AlertDialog(
      title: const Text('Mappa a esagoni'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              'Ogni esagono è un settore. Le regioni che si toccano sono collegate: per entrare a piedi in una regione '
              'bisogna essere in un settore che tocca uno dei suoi. Tocca un settore e poi un altro per scambiarli, '
              'o un esagono vuoto per spostarlo lì.',
              style: TextStyle(fontSize: 12, color: Pal.sub),
            ),
            const SizedBox(height: 8),
            Text(
              sel == null ? 'Nessun settore scelto' : 'Scelto: ${hexLabel(sel)} · tocca dove metterlo',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            const SizedBox(height: 6),
            HexMapView(map: _map, selected: _sel, showEmpty: true, onTap: _tap, maxHeight: 380),
            const SizedBox(height: 8),
            HexLegend(zones: widget.zones, markers: false),
            if (isolated.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '⚠️ Non toccano nessun’altra regione: ${isolated.map((z) => zoneSpec(z).name).join(', ')} '
                  '(ci si arriva solo con Biglietto, treno o traghetto).',
                  style: const TextStyle(fontSize: 12, color: Colors.deepOrange),
                ),
              ),
            if (split.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Divise in più pezzi: ${split.map((z) => zoneSpec(z).name).join(', ')} '
                  '(dentro la regione ci si muove lo stesso liberamente).',
                  style: TextStyle(fontSize: 12, color: Pal.sub),
                ),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            _map = generateHexMap(TableLayout.sectors, widget.zones);
            _sel = null;
          }),
          child: const Text('Proposta'),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        FilledButton(onPressed: () => Navigator.pop(context, _map), child: const Text('Salva')),
      ],
    );
  }
}
