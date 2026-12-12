import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'moves_screen.dart';

/// "Crea Giocatore e Pokémon": nome utente, nome Pokémon, tipi,
/// 5 statistiche (0-15, totale max 30) e colore identificativo.
class CreateCharacterScreen extends StatefulWidget {
  const CreateCharacterScreen({super.key});
  @override
  State<CreateCharacterScreen> createState() => _CreateCharacterScreenState();
}

class _CreateCharacterScreenState extends State<CreateCharacterScreen> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _name = TextEditingController();
  final Map<String, TextEditingController> _stats = {
    for (final k in kStatLabels.keys) k: TextEditingController(text: '0'),
  };
  String? _family; // famiglia di elementi (abilita.md)
  String? _primary; // il tipo, dentro la famiglia
  Color _color = kDefaultColor;
  bool _saving = false;

  int get _total => _stats.values.fold(0, (s, c) => s + (int.tryParse(c.text) ?? 0));

  String? _statValidator(String? v) {
    if (v == null || v.isEmpty) return 'Richiesto';
    final n = int.tryParse(v);
    if (n == null) return 'Usa numeri';
    if (n < 0) return 'Min 0';
    if (n > kStatMax) return 'Max $kStatMax';
    return null;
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
    if (_primary == null) {
      snack(context, 'Scegli la famiglia e il tipo', error: true);
      return;
    }
    if (_total > kStatPointsTotal) {
      snack(context, 'Errore: Totale statistiche $_total/$kStatPointsTotal. Riduci i punti!', error: true);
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
      // Resistenze e debolezze vengono dal tipo primario (collezione "Tipi").
      var resist = <String>[];
      var weak = <String>[];
      final t = await db.collection('Tipi').doc(_primary).get();
      if (t.exists) {
        resist = List<String>.from(t.data()?['Resistenze'] ?? []);
        weak = List<String>.from(t.data()?['Debolezze'] ?? []);
      } else {
        resist = [...?kTypeResist[_primary]];
        weak = [...?kTypeWeak[_primary]];
      }
      await userRef.set({'UserName': user, 'inventory': ItemService.startingInventory()});
      await userRef.collection('Pokemon').doc(pk).set({
        'PkmName': pk,
        'PkmTypePrim': _primary,
        for (final e in _stats.entries) e.key: int.parse(e.value.text),
        'PokemonDocumentID': pk,
        'PkmExp': 0,
        'PkmInitialLife': kInitialLife,
        'PkmLife': kInitialLife,
        'PkmLv': 1,
        'Resistenze': resist,
        'Debolezze': weak,
        'Color': Session.colorToHex(_color),
      });
      if (!mounted) return;
      await context.read<Session>().enter(user, pk);
      if (!mounted) return;
      snack(context, 'Base salvata! Configura le mosse.');
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MovesScreen()));
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) snack(context, 'Errore di salvataggio: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Le 10 famiglie: tipi e le 3 abilità di ognuna. Toccandone una la scegli.
  Widget _families() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Famiglia', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text('Decide le abilità tra cui scegliere: il kit completo è 2 attive e 1 passiva', style: TextStyle(color: Pal.sub, fontSize: 12)),
        const SizedBox(height: 8),
        for (final f in kFamilies)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() {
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
                  Icon(f.icon, color: typeColors(f.types.first).first, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(f.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      Wrap(spacing: 6, children: [
                        for (final t in f.types)
                          Row(mainAxisSize: MainAxisSize.min, children: [TypeIcon(t, size: 16), const SizedBox(width: 3), Text(t, style: const TextStyle(fontSize: 12))]),
                      ]),
                      const SizedBox(height: 4),
                      for (final k in f.abilities.take(3))
                        Text('${abilityDef(k)!.active ? '⚡' : '◆'} ${abilityDef(k)!.name}: ${abilityDef(k)!.text}',
                            style: TextStyle(fontSize: 11, color: Pal.sub, height: 1.3)),
                      if (f.abilities.length > 3)
                        Text('Anche: ${f.abilities.skip(3).map((k) => abilityDef(k)!.name).join(', ')}',
                            style: TextStyle(fontSize: 11, color: Pal.sub, height: 1.3, fontStyle: FontStyle.italic)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
      ]);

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

  @override
  Widget build(BuildContext context) {
    final over = _total > kStatPointsTotal;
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
            const SizedBox(height: 20),
            for (final e in kStatLabels.entries) ...[
              TextFormField(
                controller: _stats[e.key],
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: e.value, border: const OutlineInputBorder()),
                validator: _statValidator,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
            ],
            Text(
              'Punti Statistica Totali: $_total / $kStatPointsTotal',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, color: over ? Colors.red : null),
            ),
            if (over)
              Text('Hai superato il limite di $kStatPointsTotal punti!',
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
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
                  : const Text('Salva e configura le mosse'),
            ),
          ],
        ),
      ),
    );
  }
}
