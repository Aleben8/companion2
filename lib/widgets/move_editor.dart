import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../constants.dart';
import '../services/battle_service.dart';
import '../table/type_chart.dart';
import 'common.dart';

/// Una mossa da creare: nome, tipo, categoria (fisica/magica), danno ed effetto alterato. Usata nella creazione del
/// personaggio, nella schermata Mosse e con la Pergamena (la vecchia Pergamena).
///
/// Le mosse si fanno solo dei tipi del Pokémon ([types]); la Pergamena ([anyType]) permette qualsiasi tipo.
class MoveDraft {
  final Map<String, dynamic> data = {'Dmg': 1};
  final TextEditingController name = TextEditingController();

  /// Perché non si può salvare (null = va bene). [label]: "Mossa 1".
  String? problem(String label) {
    if (name.text.trim().isEmpty) return '$label: scrivi il nome';
    if (data['MoveType'] == null) return '$label: scegli il tipo';
    if (data['MoveTypo'] == null) return '$label: scegli se è fisica o magica';
    if (data['AltEffect'] == 'Debuff' && data['targetStat'] == null) return '$label: scegli la statistica colpita';
    return null;
  }

  /// La mossa come si salva in `MoveSet` (con lo status alterato letto dal tipo in "Tipi").
  Future<Map<String, dynamic>> build() async {
    final m = Map<String, dynamic>.from(data);
    m['MoveName'] = name.text.trim();
    final dmg = (m['Dmg'] as int?) ?? 0;
    final perc = altStatusChanceForDmg(dmg);
    m['AltDmg'] = dmg;
    m['AltStatusPerc'] = perc;
    // Per "Danno" il bersaglio è sempre la vita; "Rallentamento" toglie la Schiva (targetStat resta Vel, dati vecchi).
    if (m['AltEffect'] == 'Danno') m['targetStat'] = 'PkmLife';
    if (m['AltEffect'] == 'Rallentamento') m['targetStat'] = 'Vel';
    var altStatus = '';
    var altStatusName = '';
    if (perc > 0) {
      final t = await FirebaseFirestore.instance.collection('Tipi').doc(m['MoveType'] as String).get();
      if (t.exists) {
        altStatus = (t.data()?['altStatus'] ?? '').toString();
        altStatusName = (t.data()?['altStatusName'] ?? '').toString();
      }
    }
    m['altStatus'] = altStatus;
    m['altStatusName'] = altStatusName;
    return m;
  }

  void dispose() => name.dispose();
}

class MoveEditor extends StatefulWidget {
  final MoveDraft draft;
  final String title;
  final List<String> types; // tipi del Pokémon (le mosse si fanno solo di questi)
  final List<String> weak; // debolezze del Pokémon (per il modificatore della Pergamena)
  final bool anyType; // Pergamena: qualsiasi tipo
  const MoveEditor({super.key, required this.draft, required this.title, required this.types, this.weak = const [], this.anyType = false});

  @override
  State<MoveEditor> createState() => _MoveEditorState();
}

class _MoveEditorState extends State<MoveEditor> {
  static const _effects = {
    'Rallentamento': 'Per 3 turni il bersaglio non può usare Schiva.',
    'Danno': 'Il bersaglio perde PS a fine turno, per 2 turni.',
    'Debuff': 'Per 3 turni toglie 3 a una statistica del bersaglio.',
  };
  static const _effectNames = {'Rallentamento': 'Rallenta', 'Danno': 'Avvelena', 'Debuff': 'Indebolisce'};
  static const _debuffStats = {
    'Atk': 'Forza',
    'AtkSpec': 'Magia',
    'Def': 'Costituzione',
    'DefSpec': 'Scudo magico',
  };

  int _mod(String? t) => moveTypeModifier(widget.types.firstOrNull, widget.weak, t, second: widget.types.elementAtOrNull(1));

  Widget _modTag(int mod) => mod == 0
      ? const SizedBox.shrink()
      : Container(
          margin: const EdgeInsets.only(left: 8),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(
            color: mod > 0 ? const Color(0xFF3C9D5D) : const Color(0xFFD9534F),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(mod > 0 ? '+$mod danno' : '$mod danno',
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
        );

  @override
  Widget build(BuildContext context) {
    final m = widget.draft.data;
    final options = widget.anyType ? kTypes : widget.types;
    // un tipo che non è più tra quelli ammessi (es. cambiato il tipo del Pokémon) si azzera
    if (m['MoveType'] != null && !options.contains(m['MoveType'])) m['MoveType'] = null;
    if (m['MoveType'] == null && options.length == 1) m['MoveType'] = options.first;
    final mod = _mod(m['MoveType'] as String?);
    final dmg = (m['Dmg'] as int?) ?? 1;
    final effect = m['AltEffect'] as String?;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          TextFormField(
            controller: widget.draft.name,
            decoration: const InputDecoration(labelText: 'Nome mossa', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          if (options.isEmpty)
            Text('Scegli prima il tipo del Pokémon', style: TextStyle(color: Colors.grey.shade600))
          else
            DropdownButtonFormField<String>(
              value: m['MoveType'] as String?,
              decoration: InputDecoration(
                labelText: widget.anyType ? 'Tipo (Pergamena: qualsiasi)' : 'Tipo (solo quelli del tuo Pokémon)',
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final t in options)
                  DropdownMenuItem(
                    value: t,
                    child: Row(children: [TypeIcon(t, size: 22), const SizedBox(width: 8), Text(t), _modTag(_mod(t))]),
                  ),
              ],
              onChanged: (v) => setState(() => m['MoveType'] = v),
            ),
          if (mod != 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                mod > 0
                    ? 'Mossa del tipo del tuo Pokémon: +$mod al danno quando va a segno.'
                    : mod == -kWeakTypeMoveMalus
                        ? 'Il tuo Pokémon è debole a questo tipo: ${-mod} danno in meno quando va a segno (minimo 1).'
                        : 'Non è del tipo del tuo Pokémon: ${-mod} danno in meno quando va a segno (minimo 1).',
                style: TextStyle(fontSize: 12, color: mod > 0 ? const Color(0xFF3C9D5D) : const Color(0xFFD9534F)),
              ),
            ),
          const SizedBox(height: 12),
          const Text('Categoria'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'Fisico', label: Text('Fisica')),
              ButtonSegment(value: 'Speciale', label: Text('Magica')),
            ],
            emptySelectionAllowed: true,
            selected: {if (m['MoveTypo'] != null) m['MoveTypo'] as String},
            onSelectionChanged: (s) => setState(() => m['MoveTypo'] = s.isEmpty ? null : s.first),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              m['MoveTypo'] == 'Speciale'
                  ? 'Magica: usa la Magia, il bersaglio si difende con lo Scudo magico.'
                  : m['MoveTypo'] == 'Fisico'
                      ? 'Fisica: usa la Forza, il bersaglio si difende con la Costituzione.'
                      : 'Fisica usa la Forza, magica usa la Magia.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ),
          const SizedBox(height: 12),
          Text('Danno: $dmg   •   Energia: ${energyCostForDmg(dmg)}'),
          Slider(
            value: dmg.toDouble(),
            min: 1,
            max: 7,
            divisions: 6,
            label: '$dmg',
            onChanged: (v) => setState(() => m['Dmg'] = v.round()),
          ),
          DropdownButtonFormField<String>(
            value: effect,
            isExpanded: true, // il testo lungo va a capo/si accorcia invece di uscire dal riquadro
            itemHeight: null,
            decoration: const InputDecoration(labelText: 'Effetto alterato', border: OutlineInputBorder()),
            // nel campo chiuso solo il nome dell'effetto; la spiegazione sta nel menu e sotto
            selectedItemBuilder: (_) => [
              const Text('Nessuno'),
              for (final e in _effects.keys) Text(_effectNames[e] ?? e, overflow: TextOverflow.ellipsis),
            ],
            items: [
              const DropdownMenuItem(value: null, child: Text('Nessuno')),
              for (final e in _effects.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(_effectNames[e.key] ?? e.key, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(e.value, style: const TextStyle(fontSize: 12)),
                    ]),
                  ),
                ),
            ],
            onChanged: (v) => setState(() {
              m['AltEffect'] = v;
              m['targetStat'] = null;
            }),
          ),
          if (effect != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  '${effect == 'Debuff' && m['targetStat'] == null ? _effects[effect] : BattleService.effectText(effect, dmg: dmg, stat: m['targetStat'] as String?)}\n'
                  '${BattleService.effectOdds(altStatusChanceForDmg(dmg))}',
                  style: const TextStyle(fontSize: 12)),
            ),
          if (effect == 'Debuff') ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: m['targetStat'] as String?,
              decoration: const InputDecoration(labelText: 'Statistica colpita', border: OutlineInputBorder()),
              items: [
                for (final e in _debuffStats.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => m['targetStat'] = v),
            ),
          ],
        ]),
      ),
    );
  }
}
