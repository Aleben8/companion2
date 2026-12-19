import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:provider/provider.dart';

import '../abilities.dart';
import '../constants.dart';
import '../families.dart';
import '../services/item_service.dart';
import '../table/type_chart.dart';
import '../services/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/drop.dart';
import '../widgets/move_editor.dart';
import '../widgets/start_ability_picker.dart';
import '../widgets/stats_editor.dart';
import 'moves_screen.dart' show saveMoves;

/// "Crea Giocatore e Pokémon", tutto in una schermata (pilot-2.md 1.2): nome utente e Pokémon, famiglia e tipo (più un
/// secondo tipo facoltativo), 6 statistiche (2-15, 34 punti), le 2 mosse, l'abilità iniziale e il colore.
class CreateCharacterScreen extends StatefulWidget {
  const CreateCharacterScreen({super.key});
  @override
  State<CreateCharacterScreen> createState() => _CreateCharacterScreenState();
}

class _CreateCharacterScreenState extends State<CreateCharacterScreen> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _name = TextEditingController();
  final Map<String, int> _stats = StatsEditor.initial();
  String? _family; // famiglia di elementi (abilita.md)
  String? _primary; // il tipo, dentro la famiglia
  String? _second; // secondo tipo, facoltativo (pilot-2.md 1.3)
  String? _startAbility; // l'attiva iniziale (una delle 2 della famiglia)
  final _moves = [MoveDraft(), MoveDraft()];
  Color _color = kDefaultColor;
  bool _saving = false;

  List<String> get _types => [if (_primary != null) _primary!, if (_second != null && _second != _primary) _second!];

  @override
  void dispose() {
    for (final m in _moves) {
      m.dispose();
    }
    _user.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickColor() async {
    var tmp = _color;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Seleziona un colore'),
        content: SingleChildScrollView(
          child: BlockPicker(pickerColor: _color, onColorChanged: (c) => tmp = c),
        ),
        actions: [
          TextButton(
            onPressed: () {
              setState(() => _color = tmp);
              Navigator.pop(ctx);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    String? why;
    if (_primary == null) why = 'Scegli la famiglia e il tipo';
    why ??= StatsEditor.problem(_stats);
    why ??= _moves[0].problem('Mossa 1') ?? _moves[1].problem('Mossa 2');
    if (why == null && _moves[0].name.text.trim() == _moves[1].name.text.trim()) why = 'Le due mosse devono avere nomi diversi';
    if (why == null && _startAbility == null) why = 'Scegli l’abilità iniziale';
    if (why != null) {
      snack(context, why, error: true);
      return;
    }
    setState(() => _saving = true);
    final db = FirebaseFirestore.instance;
    final user = _user.text.trim();
    final pk = _name.text.trim();
    try {
      final userRef = db.collection('Users').doc(user);
      if ((await userRef.get()).exists) {
        if (mounted) snack(context, 'Utente già esistente!', error: true);
        return;
      }
      // debolezze e resistenze dai tipi (con il tipo doppio si annullano a vicenda)
      final wr = weakResistOf(_types);
      final pref = userRef.collection('Pokemon').doc(pk);
      final moves = [for (final m in _moves) await m.build()];
      await userRef.set({'UserName': user, 'inventory': ItemService.startingInventory()});
      await pref.set({
        'PkmName': pk,
        'PkmTypePrim': _primary,
        if (_types.length > 1) 'PkmTypeSec': _types[1],
        for (final e in _stats.entries) e.key: e.value,
        'PokemonDocumentID': pk,
        'PkmExp': 0,
        'PkmInitialLife': kInitialLife,
        'PkmLife': kInitialLife,
        'PkmLv': 1,
        'Resistenze': wr.resist,
        'Debolezze': wr.weak,
        'Color': Session.colorToHex(_color),
        // abilità iniziale: si riceve subito e a ogni nuova partita
        'startAbility': _startAbility,
        'abilities': [_startAbility],
      });
      await saveMoves(pref, moves);
      if (!mounted) return;
      await context.read<Session>().enter(user, pk);
      if (!mounted) return;
      snack(context, 'Personaggio creato!');
      Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) snack(context, 'Errore di salvataggio: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Le famiglie: tipi e abilità di ognuna. Toccandone una la scegli.
  Widget _families() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Famiglia', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text('Decide le abilità del tuo Pokémon e il suo tipo', style: TextStyle(color: Pal.sub, fontSize: 12)),
        const SizedBox(height: 8),
        for (final f in kFamilies)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() {
                if (_family != f.key) _startAbility = null;
                _family = f.key;
                _primary = f.types.length == 1 ? f.types.first : (f.types.contains(_primary) ? _primary : null);
              }),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _family == f.key ? Pal.tint(lighten(typeColors(f.types.first).first, 0.85)) : Pal.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: _family == f.key ? typeColors(f.types.first).first : Pal.line, width: _family == f.key ? 2.5 : 1),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  FamilyIcon(f, size: 40, fallbackColor: typeColors(f.types.first).first),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(f.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      Wrap(spacing: 6, children: [
                        for (final t in f.types)
                          Row(mainAxisSize: MainAxisSize.min, children: [TypeIcon(t, size: 16), const SizedBox(width: 3), Text(t, style: const TextStyle(fontSize: 12))]),
                      ]),
                      const SizedBox(height: 4),
                      // solo le passive: le attive si scoprono durante il gioco
                      for (final k in f.abilities)
                        if (abilityDef(k)?.active == false)
                          Text('◆ ${abilityDef(k)!.name}: ${abilityDef(k)!.text}',
                              style: TextStyle(fontSize: 11, color: Pal.sub, height: 1.3)),
                      Text('Le abilità attive le scopri durante il gioco.',
                          style: TextStyle(fontSize: 11, color: Pal.sub, height: 1.3, fontStyle: FontStyle.italic)),
                      const SizedBox(height: 4),
                      for (final t in f.types) _weakResist(t),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
      ]);

  /// Debolezze e resistenze di un tipo (icone dei tipi).
  Widget _weakResist(String t) {
    Widget icons(String label, List<String> l, Color col) => Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: col)),
          Flexible(child: Text(l.isEmpty ? '—' : l.join(', '), style: const TextStyle(fontSize: 11))),
        ]);
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Wrap(spacing: 10, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(t, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
        icons('Debole a ', kTypeWeak[t] ?? const [], const Color(0xFFD9534F)),
        icons('Resiste a ', kTypeResist[t] ?? const [], const Color(0xFF3C9D5D)),
      ]),
    );
  }

  /// Il tipo dentro la famiglia (se ce n'è più di uno).
  Widget _typeDropdown() {
    final f = familyDef(_family);
    if (f == null || f.types.length < 2) return const SizedBox.shrink();
    return DropdownButtonFormField<String>(
      value: _primary,
      decoration: const InputDecoration(labelText: 'Tipo', border: OutlineInputBorder()),
      items: [
        for (final t in f.types)
          DropdownMenuItem(
            value: t,
            child: Row(children: [TypeIcon(t, size: 22), const SizedBox(width: 8), Text(t)]),
          ),
      ],
      onChanged: (v) => setState(() => _primary = v),
    );
  }

  /// Il secondo tipo, facoltativo: più varietà nelle mosse e le abilità di una seconda famiglia.
  Widget _secondType() {
    if (_primary == null) return const SizedBox.shrink();
    final fam2 = familyOfType(_second);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropdownButtonFormField<String?>(
          value: _second,
          decoration: const InputDecoration(labelText: 'Secondo tipo (facoltativo)', border: OutlineInputBorder()),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('Nessuno')),
            for (final t in kTypes)
              if (t != _primary)
                DropdownMenuItem<String?>(
                  value: t,
                  child: Row(children: [TypeIcon(t, size: 22), const SizedBox(width: 8), Text(t)]),
                ),
          ],
          onChanged: (v) => setState(() => _second = v),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            _second == null
                ? 'Con due tipi puoi fare mosse di entrambi e le abilità arrivano da due famiglie.'
                : [
                    'Mosse di tipo ${_types.join(' o ')}.',
                    if (fam2 != null && fam2.key != _family) 'Abilità anche dalla famiglia ${fam2.name}.',
                  ].join(' '),
            style: TextStyle(color: Pal.sub, fontSize: 12),
          ),
        ),
        if (_second != null) ...[
          const SizedBox(height: 4),
          Builder(builder: (_) {
            final wr = weakResistOf(_types);
            return Text('Con i due tipi: debole a ${wr.weak.isEmpty ? '—' : wr.weak.join(', ')} · resiste a '
                '${wr.resist.isEmpty ? '—' : wr.resist.join(', ')}',
                style: const TextStyle(fontSize: 11));
          }),
        ],
      ]),
    );
  }

  Widget _section(String title, [String? sub]) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          if (sub != null) Text(sub, style: TextStyle(color: Pal.sub, fontSize: 12)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Crea Giocatore e Pokémon')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextFormField(
              controller: _user,
              decoration: const InputDecoration(labelText: 'Nome Utente', border: OutlineInputBorder()),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Inserisci username' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Nome Pokémon', border: OutlineInputBorder()),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Inserisci nome Pokémon' : null,
            ),
            const SizedBox(height: 14),
            _families(),
            _typeDropdown(),
            _secondType(),
            _section('Statistiche'),
            StatsEditor(stats: _stats, onChanged: () => setState(() {})),
            _section('Mosse', 'Solo del tipo (o dei tipi) del tuo Pokémon. Per un altro tipo servirà una Pergamena.'),
            for (var i = 0; i < 2; i++) MoveEditor(draft: _moves[i], title: 'Mossa ${i + 1}', types: _types),
            _section('Abilità iniziale', 'Scegli una delle 2 attive della tua famiglia: la puoi usare da subito.'),
            StartAbilityPicker(family: _family, value: _startAbility, onChanged: (k) => setState(() => _startAbility = k)),
            const SizedBox(height: 16),
            InkWell(
              onTap: _pickColor,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Colore Identificativo', border: OutlineInputBorder()),
                child: Row(children: [
                  Expanded(child: Text('Tocca per scegliere: ${Session.colorToHex(_color)}')),
                  CircleAvatar(radius: 14, backgroundColor: _color),
                ]),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Crea il personaggio'),
            ),
          ],
        ),
      ),
    );
  }
}
