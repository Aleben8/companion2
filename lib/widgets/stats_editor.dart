import 'package:flutter/material.dart';

import '../constants.dart';
import '../theme.dart';
import 'common.dart';

/// Le 6 statistiche con uno slider ciascuna ([kStatMin]–[kStatMax], in tutto [kStatPointsTotal] punti) e, sotto ogni
/// nome, a cosa serve in lotta e fuori (pilot-2.md 1.1). [stats] viene modificata sul posto.
class StatsEditor extends StatefulWidget {
  final Map<String, int> stats;
  final VoidCallback? onChanged;
  const StatsEditor({super.key, required this.stats, this.onChanged});

  static int total(Map<String, int> s) => s.values.fold(0, (a, v) => a + v);

  /// Statistiche iniziali: tutte al minimo.
  static Map<String, int> initial() => {for (final k in kStatLabels.keys) k: kStatMin};

  /// Perché non si possono salvare (null = vanno bene).
  static String? problem(Map<String, int> s) {
    final t = total(s);
    if (t > kStatPointsTotal) return 'Hai usato $t punti su $kStatPointsTotal: togline ${t - kStatPointsTotal}';
    if (s.values.any((v) => v < kStatMin)) return 'Ogni statistica deve avere almeno $kStatMin punti';
    if (t < kStatPointsTotal) return 'Ti restano ${kStatPointsTotal - t} punti da distribuire';
    return null;
  }

  @override
  State<StatsEditor> createState() => _StatsEditorState();
}

class _StatsEditorState extends State<StatsEditor> {
  @override
  Widget build(BuildContext context) {
    final s = widget.stats;
    final used = StatsEditor.total(s);
    final left = kStatPointsTotal - used;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final e in kStatLabels.entries) ...[
        Row(children: [
          SizedBox(
            width: 112,
            child: GradientText(e.value, colors: kStatGradients[e.key]!, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          ),
          Expanded(
            child: Slider(
              value: (s[e.key] ?? kStatMin).toDouble(),
              min: kStatMin.toDouble(),
              max: kStatMax.toDouble(),
              divisions: kStatMax - kStatMin,
              label: '${s[e.key]}',
              // non si superano i punti totali: lo slider si ferma ai punti rimasti
              onChanged: (v) => setState(() {
                final free = kStatPointsTotal - (used - (s[e.key] ?? kStatMin));
                s[e.key] = v.round().clamp(kStatMin, free < kStatMin ? kStatMin : free);
                widget.onChanged?.call();
              }),
            ),
          ),
          SizedBox(
            width: 28,
            child: Text('${s[e.key]}', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            [
              if (kStatUses[e.key]!.$1 != '—') 'In lotta: ${kStatUses[e.key]!.$1}.',
              'Fuori: ${kStatUses[e.key]!.$2}.',
            ].join(' '),
            style: TextStyle(color: Pal.sub, fontSize: 11, height: 1.3),
          ),
        ),
      ],
      Text(
        left > 0 ? 'Punti da distribuire: $left (su $kStatPointsTotal)' : 'Punti usati: $used / $kStatPointsTotal',
        textAlign: TextAlign.center,
        style: TextStyle(fontWeight: FontWeight.bold, color: left < 0 ? Colors.red : (left > 0 ? Pal.warn : null)),
      ),
      Text('Ogni statistica va da $kStatMin a $kStatMax.', textAlign: TextAlign.center, style: TextStyle(color: Pal.sub, fontSize: 11)),
    ]);
  }
}
