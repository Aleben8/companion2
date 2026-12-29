import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../items.dart';
import '../services/search_service.dart';
import '../services/item_service.dart';
import '../table/zones.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/drop.dart';
import 'inventory_screen.dart' show ItemImage;

int _i(dynamic v) => v is num ? v.toInt() : 0;

/// Gli strumenti che hai lasciato nei settori (pilot-2.md 4.1), nello stile dell'emporio: si apre dal pulsante
/// "Lasciati qui" sotto le azioni del Tavolo. Quelli del tuo settore si riprendono (gratis); degli altri si vede dove sono.
Future<void> showDroppedSheet(BuildContext context, {required String party, required String uid, required Map pos}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(heightFactor: 0.7, child: _DroppedBody(party: party, uid: uid, pos: pos)),
    );

/// I tuoi strumenti lasciati (tutti i settori).
Stream<QuerySnapshot<Map<String, dynamic>>> watchMyDropped(String party, String uid) =>
    SearchService.dropped(party).where('owner', isEqualTo: uid).snapshots();

bool droppedHere(Map<String, dynamic> d, Map? pos) =>
    pos != null && d['zone'] == pos['zone'] && _i(d['sector']) == _i(pos['sector']);

class _DroppedBody extends StatefulWidget {
  final String party, uid;
  final Map pos;
  const _DroppedBody({required this.party, required this.uid, required this.pos});
  @override
  State<_DroppedBody> createState() => _DroppedBodyState();
}

class _DroppedBodyState extends State<_DroppedBody> {
  bool _busy = false;

  Future<void> _retake(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final txt = await SearchService.retakeDropped(widget.party, widget.uid, id);
      if (mounted) snack(context, 'Hai ripreso: $txt');
    } catch (e) {
      if (mounted) snack(context, '$e'.replaceFirst('Exception: ', ''), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: watchMyDropped(widget.party, widget.uid),
        builder: (context, snap) => StreamBuilder<Map<String, dynamic>?>(
          stream: ItemService.watchUser(widget.uid),
          builder: (context, uSnap) {
            final docs = snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
            final here = [for (final d in docs) if (droppedHere(d.data(), widget.pos)) d];
            final elsewhere = [for (final d in docs) if (!droppedHere(d.data(), widget.pos)) d];
            final inv = ItemService.readInventory(uSnap.data);
            return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              Text('Strumenti lasciati', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Pal.ink)),
              const SizedBox(height: 8),
              Row(children: [InfoChip('${ItemService.bagCount(inv)} nella borsa', leading: const BagIcon(size: 16, color: Pal.accent), color: Pal.accent)]),
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 12),
                child: Text(
                    'Chi cerca o scava qui li può trovare, o notarli entrando con la Percezione. Riprenderli è gratis, '
                    'ma solo nel settore dove li hai lasciati. Spariscono a "Nuova partita".',
                    style: TextStyle(color: Pal.sub, fontSize: 12)),
              ),
              if (here.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text('Qui non hai lasciato niente (o qualcuno l’ha già trovato).', style: TextStyle(color: Pal.sub)),
                ),
              for (final d in here) _row(d, canTake: true),
              if (elsewhere.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Text('In altri settori', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                for (final d in elsewhere) _row(d, canTake: false),
              ],
            ]);
          },
        ),
      );

  Widget _row(QueryDocumentSnapshot<Map<String, dynamic>> d, {required bool canTake}) {
    final id = itemIdOf('${d.data()['item']}');
    if (id == null) return const SizedBox.shrink();
    final item = itemDef(id);
    final where = '${zoneSpec('${d.data()['zone']}').name} · ${TableLayout.title('${d.data()['zone']}', _i(d.data()['sector']))}';
    return Opacity(
      opacity: canTake ? 1 : 0.6,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Pal.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: item.colors.first, width: 2),
        ),
        child: Row(children: [
          ItemImage(item, size: 48),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.name, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(canTake ? 'Qui, dove l’hai lasciato' : where, style: TextStyle(fontSize: 12, color: Pal.sub)),
            ]),
          ),
          const SizedBox(width: 8),
          if (canTake)
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: item.colors.first, visualDensity: VisualDensity.compact),
              onPressed: _busy ? null : () => _retake(d.id),
              child: const Text('Riprendi'),
            ),
        ]),
      ),
    );
  }
}
