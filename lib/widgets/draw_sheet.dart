import 'dart:math';

import 'package:flutter/material.dart';

import '../abilities.dart';
import '../families.dart';
import '../items.dart';
import '../table/draws.dart';
import '../table/paper_rules.dart';
import '../table/zones.dart';
import '../theme.dart';
import 'drop.dart';
import 'offline_table.dart';

/// Pill "Estrazione" del Tavolo: estrazioni per giocare sulla carta anche senza rete (lib/table/draws.dart).
/// Niente Firestore: tutto si calcola sul telefono.
Future<void> showDrawSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Pal.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const FractionallySizedBox(heightFactor: 0.88, child: DrawSheet()),
    );

enum DrawKind { search, wild, ability }

class DrawSheet extends StatefulWidget {
  final Random? rnd; // per i test
  const DrawSheet({super.key, this.rnd});
  @override
  State<DrawSheet> createState() => _DrawSheetState();
}

class _DrawSheetState extends State<DrawSheet> {
  late final Random _rnd = widget.rnd ?? Random();
  DrawKind? _kind;

  // Cerca
  int _per = 4;
  bool _impervious = false;
  SearchDraw? _search;

  // Selvatico
  String _zone = kZones.first.id;
  int _sector = 0;
  ({String family, String type, String pokemon})? _wild;

  // Nuova abilità
  final Set<String> _families = {};
  final Set<String> _owned = {};
  List<AbilityDef>? _cards;

  void _back() => setState(() {
        _kind = null;
        _search = null;
        _wild = null;
        _cards = null;
      });

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 16, 4),
            child: Row(children: [
              if (_kind != null)
                IconButton(icon: const Icon(Icons.arrow_back), tooltip: 'Indietro', onPressed: _back)
              else
                const SizedBox(width: 12),
              Expanded(
                child: Text(
                    switch (_kind) {
                      null => 'Estrazione',
                      DrawKind.search => 'Cerca',
                      DrawKind.wild => 'Selvatico',
                      DrawKind.ability => 'Nuova abilità',
                    },
                    style: TextStyle(fontFamily: 'BerkshireSwash', fontSize: 28, color: Pal.ink)),
              ),
            ]),
          ),
          Expanded(
            child: ListView(
                key: ValueKey(_kind), // ogni vista parte dall'alto
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: switch (_kind) {
                  null => _menu(),
                  DrawKind.search => _searchView(),
                  DrawKind.wild => _wildView(),
                  DrawKind.ability => _abilityView(),
                }),
          ),
        ]),
      );

  // ---- scelta dell'estrazione

  Widget _choice(DrawKind k, IconData icon, String title, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropCard(
          colors: Pal.neutral,
          onTap: () => setState(() => _kind = k),
          child: Row(children: [
            Icon(icon, size: 34, color: Pal.ink), // icona provvisoria
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(text, style: TextStyle(color: Pal.sub, fontSize: 13)),
              ]),
            ),
            Icon(Icons.chevron_right, color: Pal.sub),
          ]),
        ),
      );

  List<Widget> _menu() => [
        const Padding(padding: EdgeInsets.only(bottom: 16), child: OfflineTableButton()),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
          child: Text('Per giocare sulla carta: la app estrae, anche senza rete.', style: TextStyle(color: Pal.sub)),
        ),
        _choice(DrawKind.search, Icons.search, 'Un giocatore cerca',
            'Tira il d20 con la sua Percezione: se trova qualcosa, estrae lo strumento.'),
        _choice(DrawKind.wild, Icons.pets, 'Un giocatore incontra un selvatico',
            'Scegli regione e settore: la app estrae il Pokémon.'),
        _choice(DrawKind.ability, Icons.style, 'Nuova abilità',
            'Scegli la famiglia del giocatore: la app pesca $kAbilityChoices carte, lui ne tiene una.'),
      ];

  // ---- Cerca

  List<Widget> _searchView() {
    final target = paperSearchTarget(_per, impervious: _impervious);
    final s = _search;
    final item = s?.item == null ? null : itemDef(s!.item!);
    return [
      _label('Percezione del giocatore'),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton.filledTonal(
            onPressed: _per > 0 ? () => setState(() => _per--) : null, icon: const Icon(Icons.remove), tooltip: 'Meno'),
        SizedBox(
            width: 70,
            child: Text('$_per',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800))),
        IconButton.filledTonal(
            onPressed: _per < 20 ? () => setState(() => _per++) : null, icon: const Icon(Icons.add), tooltip: 'Più'),
      ]),
      SwitchListTile(
        value: _impervious,
        onChanged: (v) => setState(() => _impervious = v),
        title: const Text('Settore impervio'),
        subtitle: const Text('Si trova qualcosa più spesso'),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text('Trova qualcosa con il d20 fino a $target',
            textAlign: TextAlign.center, style: TextStyle(color: Pal.sub)),
      ),
      DropButton(
        label: s == null ? 'Tira il d20' : 'Tira di nuovo',
        icon: Icons.casino_outlined,
        colors: Pal.gold,
        onTap: () => setState(() => _search = drawSearch(perception: _per, impervious: _impervious, rnd: _rnd)),
      ),
      if (s != null) ...[
        const SizedBox(height: 18),
        _result(children: [
          Text('${s.roll}', style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w900)),
          Text('serviva ${s.target} o meno', style: TextStyle(color: Pal.sub)),
          const SizedBox(height: 10),
          if (item == null)
            const Text('Non trova nulla.', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))
          else ...[
            Image.asset(item.asset,
                width: 72, height: 72, errorBuilder: (_, __, ___) => Icon(item.icon, size: 56, color: Pal.ink)),
            const SizedBox(height: 6),
            Text('Trova: ${item.name}',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(item.tableDescription, textAlign: TextAlign.center, style: TextStyle(color: Pal.sub, fontSize: 13)),
          ],
        ]),
      ],
    ];
  }

  // ---- Selvatico

  List<Widget> _wildView() {
    final sectors = kPaperSectorNames[_zone] ?? const <String>[];
    final w = _wild;
    return [
      _label('Regione'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final z in kZones)
          ChoiceChip(
            label: Text(z.name),
            selected: _zone == z.id,
            onSelected: (_) => setState(() {
              _zone = z.id;
              _sector = 0;
              _wild = null;
            }),
          ),
      ]),
      const SizedBox(height: 14),
      _label('Settore'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < sectors.length; i++)
          ChoiceChip(
            label: Text('${i + 1}. ${sectors[i]}'),
            selected: _sector == i,
            onSelected: (_) => setState(() {
              _sector = i;
              _wild = null;
            }),
          ),
      ]),
      const SizedBox(height: 18),
      DropButton(
        label: w == null ? 'Estrai il selvatico' : 'Estrai di nuovo',
        icon: Icons.casino_outlined,
        colors: Pal.gold,
        onTap: () => setState(() => _wild = drawWild(_zone, rnd: _rnd)),
      ),
      if (w != null) ...[
        const SizedBox(height: 18),
        _result(children: [
          // i Pokémon dei selvatici non hanno ancora la loro immagine: la zampa del popup del selvatico
          Image.asset('assets/images/icons/selvatico.png', width: 84, height: 84),
          const SizedBox(height: 6),
          Text(w.pokemon, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
          Text('Tipo ${w.type} · famiglia ${familyDef(w.family)?.name ?? w.family}', style: TextStyle(color: Pal.sub)),
          const SizedBox(height: 4),
          Text('${zoneSpec(_zone).name} · settore ${_sector + 1}${sectors.isEmpty ? '' : ': ${sectors[_sector]}'}',
              style: TextStyle(color: Pal.sub, fontSize: 12)),
        ]),
      ],
    ];
  }

  // ---- Nuova abilità

  List<Widget> _abilityView() {
    final pool = paperAbilityPool(_families);
    final left = paperAbilityPool(_families, owned: _owned);
    final cards = _cards;
    return [
      _label('Famiglia del giocatore (al massimo 2)'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final f in kFamilies)
          FilterChip(
            avatar: FamilyIcon(f, size: 20),
            label: Text(f.name),
            selected: _families.contains(f.key),
            onSelected: (on) => setState(() {
              if (on) {
                if (_families.length >= 2) _families.remove(_families.first);
                _families.add(f.key);
              } else {
                _families.remove(f.key);
              }
              _owned.removeWhere((k) => !paperAbilityPool(_families).any((a) => a.key == k));
              _cards = null;
            }),
          ),
      ]),
      if (pool.isNotEmpty) ...[
        const SizedBox(height: 14),
        _label('Abilità che ha già (non si pescano)'),
        for (final a in pool)
          CheckboxListTile(
            dense: true,
            value: _owned.contains(a.key),
            onChanged: (v) => setState(() {
              v == true ? _owned.add(a.key) : _owned.remove(a.key);
              _cards = null;
            }),
            title: Text(a.name),
            subtitle: Text(a.active ? 'Attiva' : 'Passiva'),
          ),
        const SizedBox(height: 10),
        DropButton(
          label: left.isEmpty ? 'Le ha già tutte' : (cards == null ? 'Pesca le carte' : 'Pesca di nuovo'),
          icon: Icons.style,
          colors: Pal.gold,
          onTap: left.isEmpty ? null : () => setState(() => _cards = drawAbilities(left, rnd: _rnd)),
        ),
      ],
      if (cards != null) ...[
        const SizedBox(height: 18),
        Text(cards.length == 1 ? 'Resta una sola carta: è questa.' : 'Il giocatore ne sceglie una:',
            textAlign: TextAlign.center, style: TextStyle(color: Pal.sub)),
        const SizedBox(height: 8),
        for (final a in cards)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _result(children: [
              Text(a.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
              Text(
                  a.active
                      ? 'Attiva · 1 azione · ricarica ${a.cooldown} fasi (meno con la Magia)'
                      : 'Passiva · sempre attiva',
                  style: TextStyle(color: Pal.sub, fontSize: 12)),
              const SizedBox(height: 6),
              Text(kPaperAbilityText[a.key] ?? a.text, textAlign: TextAlign.center),
            ]),
          ),
      ],
    ];
  }

  // ---- mattoni

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: Text(s, style: const TextStyle(fontWeight: FontWeight.w800)),
      );

  Widget _result({required List<Widget> children}) => TweenAnimationBuilder<double>(
        key: ValueKey(Object.hashAll([_search?.roll, _wild?.pokemon, ...?_cards?.map((c) => c.key), children.length])),
        tween: Tween(begin: 0.85, end: 1),
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutBack,
        builder: (_, s, child) => Transform.scale(scale: s, child: child),
        child: DropCard(
          colors: Pal.gold,
          child: SizedBox(
            width: double.infinity,
            child: Column(children: children),
          ),
        ),
      );
}
