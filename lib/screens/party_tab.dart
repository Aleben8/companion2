import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/party_service.dart';
import 'battle_tab.dart';
import '../services/session.dart';
import '../theme.dart';
import '../widgets/clues_card.dart';
import '../widgets/common.dart';
import '../widgets/drop.dart';

/// Tab "Party": codice del party, giocatori e indizi sulla mappa.
class PartyTab extends StatefulWidget {
  final ValueChanged<String> onBattle; // lotta con codice creata o raggiunta: si apre
  const PartyTab({super.key, required this.onBattle});
  @override
  State<PartyTab> createState() => _PartyTabState();
}

class _PartyTabState extends State<PartyTab> {
  final _code = TextEditingController();
  String? _party;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadParty();
  }

  Future<void> _loadParty() async {
    final uid = context.read<Session>().userName!;
    try {
      _party = await PartyService.actualParty(uid);
    } catch (e) {
      debugPrint('Errore nel recupero del party utente: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _join() async {
    if (_code.text.trim().isEmpty) return;
    final uid = context.read<Session>().userName!;
    setState(() => _loading = true);
    try {
      final created = await PartyService.join(uid, _code.text);
      _party = _code.text.trim();
      if (created && mounted) snack(context, 'Hai creato il party $_party: sei il Master');
    } catch (e) {
      if (mounted) snack(context, 'Errore durante il join: $e', error: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        _main(),
        // lotte con codice: sezione espandibile
        DropCard(
          colors: const [Color(0xFF2845F5), Color(0xFF64B5F6)],
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              leading: Image.asset('assets/images/battle.png', width: 26, height: 26, color: Pal.ink),
              title: const Text('Battaglia', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              subtitle: Text('Inizia una lotta con un codice o unisciti', style: TextStyle(color: Pal.sub, fontSize: 12)),
              children: [BattleLobby(onBattle: widget.onBattle)],
            ),
          ),
        ),
      ]);

  Widget _main() {
    if (_loading) {
      return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    }
    if (_party == null) return _joinBox();
    final uid = context.read<Session>().userName!;
    final color = context.read<Session>().color;
    final c = [color, lighten(color, 0.4)];

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: PartyService.watchPlayer(_party!, uid),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && snap.data == null) {
          return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
        }
        if (snap.data?.data() == null) return _joinBox();
        return Column(children: [
          DropCard(
            colors: c,
            label: 'Party',
            labelOnTop: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_party!, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: color)),
              const SizedBox(height: 10),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: PartyService.watchPlayers(_party!),
                builder: (context, ps) {
                  final docs = ps.data?.docs ?? [];
                  return Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final d in docs)
                      InfoChip(
                        // il simbolo degli indizi si vede solo per sé: dagli altri si scoprirebbe chi li ha nascosti
                        d.id == uid && d.data()['symbol'] != null ? '${d.id} · ${d.data()['symbol']}' : d.id,
                        color: d.id == uid ? color : Pal.sub,
                      ),
                  ]);
                },
              ),
            ]),
          ),
          CluesCard(party: _party!, uid: uid),
        ]);
      },
    );
  }

  Widget _joinBox() {
    return DropCard(
      colors: const [Pal.accent, Color(0xFF9C7BE0)],
      label: 'Party',
      labelOnTop: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Inserisci il codice del party', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        TextField(
          controller: _code,
          onSubmitted: (_) => _join(),
          decoration: InputDecoration(
            hintText: 'Codice party',
            filled: true,
            fillColor: Pal.bg,
            border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(14))),
          ),
        ),
        const SizedBox(height: 12),
        DropButton(label: 'Entra nel Party', icon: Icons.login, onTap: _join),
      ]),
    );
  }
}
