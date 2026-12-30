import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:provider/provider.dart';

import '../constants.dart';
import '../mode.dart';
import '../services/mode_service.dart';
import '../services/party_service.dart';
import '../services/session.dart';
import '../services/theme_settings.dart';
import '../services/table_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/companion_image.dart';
import '../widgets/pause_view.dart';

/// "Gestione Party": cambio/ingresso party e colore del Pokémon.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _newParty = TextEditingController();
  String? _party;
  List<String> _parties = [];
  Color _color = kDefaultColor;
  bool _loading = true;
  bool _busy = false;
  bool _isMaster = false;

  Session get _s => context.read<Session>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final uid = _s.userName!;
      _party = await PartyService.actualParty(uid);
      _parties = await PartyService.myParties(uid);
      if (_party != null && !_parties.contains(_party)) _parties = [..._parties, _party!];
      _color = _s.color;
      await _loadMaster();
    } catch (e) {
      debugPrint('Errore load settings: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadMaster() async {
    _isMaster = _party != null && await PartyService.isMaster(_party!, _s.userName!);
  }

  Future<void> _switch(String code) async {
    setState(() => _busy = true);
    try {
      await PartyService.switchParty(_s.userName!, code);
      _party = code;
      await _loadMaster();
      if (mounted) snack(context, 'Passato al party: $code');
    } catch (e) {
      debugPrint('Errore switch: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _setMode(String mode) async {
    if (_party == null) return;
    setState(() => _busy = true);
    try {
      await TableService.switchMode(_party!, mode); // adatta anche la partita in corso
      if (mounted) snack(context, mode == kModeLive ? 'Party in modalità dal vivo' : 'Party in modalità tavolo');
    } catch (e) {
      if (mounted) snack(context, 'Errore: $e', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Modalità del party: tutti la vedono, solo il Master la cambia.
  Widget _modeCard() {
    final mode = context.watch<ModeService>().mode;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Pal.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: Pal.line, width: 2)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Modalità di gioco', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        if (_isMaster)
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: kModeTable, icon: Icon(Icons.casino_outlined), label: Text('Tavolo')),
                ButtonSegment(value: kModeLive, icon: Icon(Icons.map_outlined), label: Text('Dal vivo')),
              ],
              selected: {mode},
              onSelectionChanged: _busy ? null : (s) => _setMode(s.first),
            ),
          )
        else
          Text(mode == kModeLive ? 'Dal vivo (GPS)' : 'Tavolo', style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 8),
        Text(
          _isMaster
              ? 'Vale per tutti i giocatori del party, anche a partita in corso.'
              : 'La sceglie il Master del party.',
          style: TextStyle(color: Pal.sub, fontSize: 12),
        ),
      ]),
    );
  }

  Future<void> _joinNew() async {
    final code = _newParty.text.trim();
    if (code.isEmpty) return;
    setState(() => _busy = true);
    try {
      final created = await PartyService.join(_s.userName!, code);
      _party = code;
      _isMaster = await PartyService.isMaster(code, _s.userName!);
      if (!_parties.contains(code)) _parties = [..._parties, code];
      _newParty.clear();
      if (mounted) snack(context, created ? 'Hai creato il party $code: sei il Master' : 'Benvenuto in $code!');
    } catch (e) {
      if (mounted) snack(context, 'Errore join: $e', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pickColor() async {
    var tmp = _color;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Seleziona un colore'),
        content: SingleChildScrollView(child: BlockPicker(pickerColor: _color, onColorChanged: (c) => tmp = c)),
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

  Future<void> _pickImage() async {
    setState(() => _busy = true);
    try {
      if (await CompanionImageService.pickAndSave(_s.userName!, _s.pokemonId!) && mounted) {
        snack(context, 'Immagine caricata!');
      }
    } catch (e) {
      if (mounted) snack(context, 'Errore: $e', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _removeImage() async {
    setState(() => _busy = true);
    try {
      await CompanionImageService.remove(_s.userName!, _s.pokemonId!);
      if (mounted) snack(context, 'Torni all\'immagine del Pokémon');
    } catch (e) {
      if (mounted) snack(context, 'Errore: $e', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Immagine del companion: anteprima nel cerchio, carica o torna a quella del Pokémon.
  Widget _imageCard(String name) => Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Pal.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: Pal.line, width: 2)),
        child: Row(children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(shape: BoxShape.circle, color: _color),
            alignment: Alignment.center,
            child: CompanionImage(name, size: 60),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Immagine del companion', style: TextStyle(color: Pal.ink, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text('Meglio quadrata, con lo sfondo trasparente (PNG)', style: TextStyle(color: Pal.sub, fontSize: 12)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 4, children: [
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _pickImage,
                  icon: const Icon(Icons.upload),
                  label: const Text('Carica'),
                ),
                StreamBuilder<Uint8List?>(
                  stream: CompanionImageService.watch(_s.userName!, _s.pokemonId!),
                  builder: (context, snap) => snap.data == null
                      ? const SizedBox.shrink()
                      : TextButton(onPressed: _busy ? null : _removeImage, child: const Text('Usa quella del Pokémon')),
                ),
              ]),
            ]),
          ),
        ]),
      );

  Future<void> _saveAndBack() async {
    setState(() => _busy = true);
    try {
      await _s.pokemonRef.set({'Color': Session.colorToHex(_color)}, SetOptions(merge: true));
      if (mounted) {
        snack(context, 'Impostazioni salvate!');
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) snack(context, 'Errore: $e', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final card = Pal.card;
    final white = TextStyle(color: Pal.ink);
    final name = _s.pokemon?['PkmName'] ?? _s.pokemonId ?? '';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gestione Party'),
        actions: [
          IconButton(
            tooltip: 'Esci',
            icon: const Icon(Icons.logout),
            onPressed: () {
              Navigator.of(context).popUntil((r) => r.isFirst);
              context.read<Session>().logout();
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(18), border: Border.all(color: Pal.line, width: 2)),
                  child: Column(children: [
                    DropdownButtonFormField<String>(
                      value: _parties.contains(_party) ? _party : null,
                      dropdownColor: card,
                      style: white.copyWith(fontSize: 18),
                      decoration: InputDecoration(
                        labelText: 'Party Corrente',
                        labelStyle: TextStyle(color: Pal.sub),
                      ),
                      items: [for (final p in _parties) DropdownMenuItem(value: p, child: Text(p))],
                      onChanged: _busy ? null : (v) => v == null ? null : _switch(v),
                    ),
                    const SizedBox(height: 16),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _newParty,
                          style: white,
                          decoration: InputDecoration(
                            hintText: 'Codice nuovo party',
                            hintStyle: TextStyle(color: Pal.sub, fontSize: 20),
                          ),
                          onSubmitted: (_) => _joinNew(),
                        ),
                      ),
                      IconButton(
                        onPressed: _busy ? null : _joinNew,
                        icon: CircleAvatar(
                          radius: 16,
                          backgroundColor: Color(0xFF4A90F0),
                          child: Icon(Icons.add, color: Pal.ink),
                        ),
                      ),
                    ]),
                  ]),
                ),
                // tema notte: resta salvato su questo browser
                Container(
                  margin: const EdgeInsets.only(top: 16),
                  decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(18), border: Border.all(color: Pal.line, width: 2)),
                  child: SwitchListTile(
                    secondary: Icon(context.watch<ThemeSettings>().dark ? Icons.dark_mode : Icons.light_mode, color: Pal.ink),
                    title: Text('Tema notte', style: white.copyWith(fontWeight: FontWeight.w700)),
                    subtitle: Text('Sfondo scuro, più riposante la sera', style: TextStyle(color: Pal.sub, fontSize: 12)),
                    value: context.watch<ThemeSettings>().dark,
                    onChanged: (v) => context.read<ThemeSettings>().setDark(v),
                  ),
                ),
                if (_party != null) _modeCard(),
                if (_party != null && kTableMode) SettingsPlayersCard(party: _party!, me: _s.userName!),
                const SizedBox(height: 24),
                Text('Personalizzazione Colore per: $name', style: white.copyWith(fontSize: 24, fontWeight: FontWeight.w500)),
                const SizedBox(height: 14),
                InkWell(
                  onTap: _pickColor,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Colore Identificativo',
                      labelStyle: TextStyle(color: Pal.sub),
                      border: OutlineInputBorder(),
                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Pal.sub)),
                    ),
                    child: Row(children: [
                      Expanded(child: Text('Tocca per scegliere: ${Session.colorToHex(_color)}', style: white.copyWith(fontSize: 18))),
                      CircleAvatar(radius: 18, backgroundColor: _color),
                    ]),
                  ),
                ),
                _imageCard(name.toString()),
                const SizedBox(height: 40),
                SizedBox(
                  height: 64,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Pal.accent),
                    onPressed: _busy ? null : _saveAndBack,
                    child: const Text('SALVA E TORNA AL GIOCO', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
    );
  }
}
