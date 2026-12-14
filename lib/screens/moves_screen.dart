import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../mode.dart';
import '../services/battle_service.dart';
import '../services/item_service.dart';
import '../services/session.dart';
import '../abilities.dart';
import '../widgets/common.dart';
import '../widgets/move_editor.dart';

/// Configurazione delle 2 mosse del Pokémon (solo dei suoi tipi; con la Pergamena di qualsiasi tipo).
/// Salva in Users/{u}/Pokemon/{p}/MoveSet/{MoveName}:
///   MoveName, MoveType (tipo), MoveTypo (Fisico|Speciale), Dmg (1-7), Description,
///   AltEffect (Rallentamento|Danno|Debuff), targetStat, AltDmg, AltStatusPerc,
///   altStatus / altStatusName (letti dal tipo in "Tipi").
///
/// Con [replaceWithTm] è la modalità "sostituisci una mossa" della Pergamena (la vecchia Pergamena): scegli quale delle 2 mosse
/// sovrascrivere e la ricrei con le stesse regole; la Pergamena si consuma solo al salvataggio.
class MovesScreen extends StatefulWidget {
  final bool replaceWithTm;
  final String? party; // serve alla Pergamena (costo dell'azione al tavolo)
  const MovesScreen({super.key, this.replaceWithTm = false, this.party});
  @override
  State<MovesScreen> createState() => _MovesScreenState();
}

class _MovesScreenState extends State<MovesScreen> {
  final _drafts = [MoveDraft(), MoveDraft()];
  bool _saving = false;
  // Pergamena: mosse attuali e quale si sovrascrive
  List<String>? _current;
  String? _replace;

  @override
  void initState() {
    super.initState();
    if (widget.replaceWithTm) _loadCurrent();
  }

  @override
  void dispose() {
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCurrent() async {
    final s = context.read<Session>();
    final moves = await BattleService.loadMoves(s.userName!, s.pokemonId!);
    if (!mounted) return;
    setState(() {
      _current = moves.keys.toList()..sort();
      _replace = _current!.isEmpty ? null : _current!.first;
    });
  }

  List<String> get _types => pokemonTypes(context.read<Session>().pokemon);
  List<String> get _weak => [for (final w in (context.read<Session>().pokemon?['Debolezze'] as List?) ?? const []) '$w'];

  /// Pergamena: salva la nuova mossa al posto di quella scelta (e consuma la Pergamena).
  Future<void> _saveTm() async {
    if (_replace == null) return snack(context, 'Scegli quale mossa sovrascrivere');
    final why = _drafts[0].problem('Nuova mossa');
    if (why != null) return snack(context, why);
    final name = _drafts[0].name.text.trim();
    if (name != _replace && (_current ?? const []).contains(name)) {
      return snack(context, 'Il tuo Pokémon ha già una mossa con questo nome');
    }
    setState(() => _saving = true);
    final s = context.read<Session>();
    try {
      await ItemService.replaceMoveWithTm(
        uid: s.userName!,
        party: widget.party!,
        pk: s.pokemonId!,
        oldMove: _replace!,
        newMove: await _drafts[0].build(),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    for (var i = 0; i < 2; i++) {
      final why = _drafts[i].problem('Mossa ${i + 1}');
      if (why != null) return snack(context, why);
    }
    if (_drafts[0].name.text.trim() == _drafts[1].name.text.trim()) return snack(context, 'Le due mosse devono avere nomi diversi');
    setState(() => _saving = true);
    final s = context.read<Session>();
    try {
      await saveMoves(s.pokemonRef, [for (final d in _drafts) await d.build()]);
      if (!mounted) return;
      snack(context, 'Mosse salvate!');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) snack(context, 'Errore: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Pergamena: quale mossa sovrascrivere, poi il modulo di una sola mossa (di qualsiasi tipo).
  Widget _tmBody() {
    if (_current == null) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('La Pergamena è l’unico modo per avere una mossa di un altro tipo. Scegli quale mossa sovrascrivere e '
          'crea quella nuova: del tipo del tuo Pokémon fa +1 danno, di un altro tipo −1, di un tipo a cui sei debole −2. '
          'La Pergamena si consuma solo quando salvi; se torni indietro resta nella borsa.'),
      const SizedBox(height: 12),
      if (_current!.isEmpty)
        const Text('Il tuo Pokémon non ha ancora mosse: configurale da Impostazioni.')
      else
        SegmentedButton<String>(
          segments: [for (final m in _current!) ButtonSegment(value: m, label: Text(m, overflow: TextOverflow.ellipsis))],
          selected: {if (_replace != null) _replace!},
          onSelectionChanged: (v) => setState(() => _replace = v.first),
        ),
      const SizedBox(height: 16),
      MoveEditor(draft: _drafts[0], title: 'Nuova mossa', types: _types, weak: _weak, anyType: true),
      FilledButton(
        onPressed: _saving || _replace == null ? null : _saveTm,
        child: _saving
            ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(kTableMode ? 'Salva la nuova mossa (1 azione)' : 'Salva la nuova mossa'),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.replaceWithTm) {
      return Scaffold(appBar: AppBar(title: const Text('Pergamena · sostituisci una mossa')), body: _tmBody());
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Mosse')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Le mosse si fanno solo del tipo (o dei tipi) del tuo Pokémon. Per un altro tipo serve una Pergamena.',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
          const SizedBox(height: 8),
          MoveEditor(draft: _drafts[0], title: 'Mossa 1', types: _types, weak: _weak),
          MoveEditor(draft: _drafts[1], title: 'Mossa 2', types: _types, weak: _weak),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Salva mosse'),
          ),
        ],
      ),
    );
  }
}

/// Salva le mosse in `MoveSet` (una per documento, con il nome come id).
Future<void> saveMoves(DocumentReference<Map<String, dynamic>> pokemon, List<Map<String, dynamic>> moves) async {
  for (final m in moves) {
    await pokemon.collection('MoveSet').doc(m['MoveName'] as String).set(m);
  }
}
