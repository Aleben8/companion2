import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../mode.dart';
import '../services/clue_service.dart';
import '../services/item_service.dart';
import '../services/party_service.dart';
import '../services/session.dart';
import '../services/table_service.dart';
import '../services/title_service.dart';
import '../services/victory_service.dart';
import '../table/phases.dart';
import '../table/titles.dart';
import '../theme.dart';
import 'drop.dart';
import 'stat_popup.dart';

/// "I tuoi titoli" (pilot-2.md, sezione 0): l'icona con il trofeo nella barra in alto (come la spilla) che apre la scheda. I tuoi 2 titoli segreti con
/// l'avanzamento; sotto, degli altri si vede solo quanti titoli hanno completato e quelli svelati (vincendo in PvP).
/// Fa anche da controllo: quando un tuo titolo risulta completato lo registra (e la spilla risuona per tutti).
class TitlesCard extends StatefulWidget {
  /// true = l'icona nella barra in alto (accanto alla spilla della Gilda): trofeo con "fatti/totale"; toccandola si
  /// apre la scheda. È sempre montata, quindi è lei a registrare i titoli completati.
  final bool pin;

  /// Dentro la finestra aperta dall'icona: la scheda completa, già aperta, senza controlli.
  final bool inDialog;
  const TitlesCard({super.key, this.pin = false, this.inDialog = false});
  @override
  State<TitlesCard> createState() => _TitlesCardState();
}

class _TitlesCardState extends State<TitlesCard> {
  static const _colors = [Color(0xFFD08A00), Color(0xFFF2C14E)];
  late bool _open = widget.inDialog;
  final Set<String> _asked = {}; // titoli per cui il controllo è già partito

  @override
  Widget build(BuildContext context) {
    if (!kTableMode) return const SizedBox.shrink();
    final me = context.read<Session>().userName!;
    return StreamBuilder<String?>(
      stream: ItemService.watchActualParty(me),
      builder: (context, ps) {
        final party = ps.data;
        if (party == null) return const SizedBox.shrink();
        return StreamBuilder<Map<String, dynamic>?>(
          stream: TableService.watchState(party),
          builder: (context, stSnap) {
            final st = stSnap.data;
            if (st?['started'] != true || !TitleService.active(st)) return const SizedBox.shrink();
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: PartyService.watchPlayers(party),
              builder: (context, pSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: VictoryService.watchPartyUsers(party),
                builder: (context, uSnap) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: ClueService.watchClues(party),
                  builder: (context, cSnap) => _card(party, me, st!, pSnap.data, uSnap.data, cSnap.data),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _card(String party, String me, Map<String, dynamic> st, QuerySnapshot<Map<String, dynamic>>? ps,
      QuerySnapshot<Map<String, dynamic>>? us, QuerySnapshot<Map<String, dynamic>>? cs) {
    final players = {for (final d in ps?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.id: d.data()};
    final users = {for (final d in us?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.id: d.data()};
    final clues = [for (final d in cs?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) d.data()];
    final mine = players[me];
    if (mine == null || TitleService.keysOf(mine).isEmpty) return const SizedBox.shrink();
    final ctx = TitleService.contextOf(st, players.length);
    final prog = TitleService.progressOf(mine, users[me], cluesInHand: ClueService.progress(clues, me), ctx: ctx);
    final done = TitleService.keysOf(mine, 'titlesDone').toSet();
    final revealed = TitleService.keysOf(mine, 'titlesRevealed').toSet();
    // un titolo completato ma non ancora registrato: lo registra (una volta per titolo)
    final pending = [
      if (!widget.inDialog)
        for (final t in prog) if (t.done && !done.contains(t.def.key) && !_asked.contains(t.def.key)) t.def.key,
    ];
    if (pending.isNotEmpty) {
      _asked.addAll(pending);
      WidgetsBinding.instance.addPostFrameCallback((_) => TitleService.check(party, me));
    }
    final days = (st['gameDays'] as num?)?.toInt();
    final day = dayOf((st['round'] as num?)?.toInt() ?? 1);
    final others = [for (final p in players.keys) if (p != me) p]..sort();
    if (widget.pin) {
      // solo con tutti i dati arrivati (altrimenti l'avanzamento sembra salire da 0)
      if (ps != null && us != null && cs != null) _track('$party/$me/${st['startedAt']}', prog);
      return _pinIcon(done.length, prog.length);
    }
    return DropCard(
      colors: _colors,
      label: 'I tuoi obiettivi · ${done.length}/${prog.length}',
      labelOnTop: true,
      onTap: () => setState(() => _open = !_open),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final t in prog) _row(t, done.contains(t.def.key), revealed.contains(t.def.key)),
        Row(children: [
          Expanded(
            child: Text(
              'Vince chi li completa per primo tutti.${days == null ? '' : ' Giorno $day di $days.'}',
              style: TextStyle(color: Pal.sub, fontSize: 11),
            ),
          ),
          Icon(_open ? Icons.expand_less : Icons.expand_more, color: Pal.sub, size: 18),
        ]),
        if (_open) ...[
          const SizedBox(height: 6),
          Text('Gli altri', style: const TextStyle(fontWeight: FontWeight.w800)),
          for (final o in others) _other(o, players[o]),
          const SizedBox(height: 4),
          Text('Quando qualcuno completa un titolo o la missione la spilla della Gilda risuona. Vincendo in PvP scopri un '
              'titolo dell’avversario (la missione no: chi cerchi resta segreto). A fine partita si svela tutto.',
              style: TextStyle(color: Pal.sub, fontSize: 11)),
        ],
      ]),
    );
  }

  /// L'avanzamento già visto di ogni obiettivo (partita/giocatore/titolo): resta anche se l'icona si smonta (lotta a
  /// tutto schermo), così al ritorno arriva il popup di quello che è cambiato. Conta solo il massimo raggiunto: le
  /// monete che scendono e risalgono (Magnate) non ripetono il popup.
  static final Map<String, ({double ratio, String label, bool done})> _seen = {};

  /// Un obiettivo è avanzato (o completato): popup a barra, come PS, energie e PE.
  void _track(String game, List<TitleProgress> prog) {
    final phases = <StatPhase>[];
    for (final t in prog) {
      final k = '$game/${t.def.key}';
      final old = _seen[k];
      if (old == null) {
        _seen[k] = (ratio: t.ratio, label: t.label, done: t.done); // il primo sguardo è la base
        continue;
      }
      if (old.done || !(t.ratio > old.ratio + 1e-9 || t.done)) continue;
      phases.addAll(titlePhases(
        name: t.def.name,
        from: old.ratio,
        to: t.ratio,
        oldLabel: old.label,
        newLabel: t.label,
        completed: t.done,
        mission: t.def.key == TitleKey.caccia,
      ));
      _seen[k] = (ratio: t.ratio, label: t.label, done: t.done);
    }
    if (phases.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showStatPopupWhenFree(context, phases);
    });
  }

  /// Icona nella barra in alto: trofeo dorato con quanti obiettivi hai completato.
  Widget _pinIcon(int done, int total) => Tooltip(
        message: 'I tuoi obiettivi',
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => showDialog<void>(
            context: context,
            builder: (ctx) => Dialog(
              insetPadding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(8),
                  child: TitlesCard(inDialog: true, key: UniqueKey()),
                ),
              ),
            ),
          ),
          child: Container(
            margin: const EdgeInsets.only(left: 4),
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Image.asset('assets/images/icons/obiettivi.png', width: 26, height: 26),
              const SizedBox(width: 2),
              Text('$done/$total', style: TextStyle(color: Pal.ink, fontSize: 12, fontWeight: FontWeight.w800)),
            ]),
          ),
        ),
      );

  Widget _row(TitleProgress t, bool done, bool revealed) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(done ? Icons.emoji_events : Icons.flag_outlined, size: 18, color: done ? _colors.first : Pal.sub),
            const SizedBox(width: 6),
            Expanded(
              child: Text(t.def.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ),
            if (revealed)
              Tooltip(
                message: 'Un avversario lo ha scoperto',
                child: Icon(Icons.visibility, size: 16, color: Pal.sub),
              ),
            const SizedBox(width: 4),
            Text(done ? 'Completato' : t.label, style: TextStyle(color: Pal.sub, fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
          Text(t.howTo, style: TextStyle(color: Pal.sub, fontSize: 11)),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: done ? 1 : t.ratio,
              minHeight: 6,
              backgroundColor: Pal.line,
              valueColor: AlwaysStoppedAnimation(done ? const Color(0xFF3F9A5B) : _colors.first),
            ),
          ),
        ]),
      );

  Widget _other(String uid, Map<String, dynamic>? p) {
    final done = TitleService.keysOf(p, 'titlesDone').length;
    final total = TitleService.keysOf(p).length;
    final seen = [for (final k in TitleService.keysOf(p, 'titlesRevealed')) titleDef(k)?.name ?? k];
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(children: [
        Expanded(child: Text(uid, style: const TextStyle(fontWeight: FontWeight.w700))),
        for (var i = 0; i < total; i++)
          Icon(i < done ? Icons.emoji_events : Icons.emoji_events_outlined, size: 16, color: i < done ? _colors.first : Pal.sub),
        if (seen.isNotEmpty) ...[
          const SizedBox(width: 6),
          Flexible(child: Text(seen.join(', '), style: TextStyle(color: Pal.sub, fontSize: 11))),
        ],
      ]),
    );
  }
}
