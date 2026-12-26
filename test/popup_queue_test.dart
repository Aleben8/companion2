import 'dart:async';

import 'package:companion2/widgets/popup_queue.dart';
import 'package:flutter_test/flutter_test.dart';

/// Un popup finto: si "apre" quando la coda lo chiama e si "chiude" quando lo decide il test.
class _Fake {
  final String name;
  final List<String> log;
  Completer<void>? open;
  _Fake(this.name, this.log);
  Future<void> show() {
    log.add('apre $name');
    open = Completer<void>();
    return open!.future.then((_) => log.add('chiude $name'));
  }

  void close() => open?.complete();
}

void main() {
  final q = PopupQueue.instance;
  setUp(q.reset);

  testWidgets('cambio di giornata, alba e selvatico insieme: fase, Gazzetta, poi il selvatico, uno alla volta', (t) async {
    final log = <String>[];
    final wild = _Fake('selvatico', log), gazette = _Fake('gazzetta', log), phase = _Fake('fase', log);
    // arrivano in un ordine qualsiasi, quasi insieme
    q.add(PopupPriority.wild, wild.show);
    q.add(PopupPriority.gazette, gazette.show);
    q.add(PopupPriority.phase, phase.show);
    await t.pump(PopupQueue.gather);
    expect(log, ['apre fase']);
    phase.close();
    await t.pump();
    // la pausa dopo la chiusura
    await t.pump(PopupQueue.gap ~/ 2);
    expect(log, ['apre fase', 'chiude fase']);
    await t.pump(PopupQueue.gap);
    expect(log.last, 'apre gazzetta');
    gazette.close();
    await t.pump();
    await t.pump(PopupQueue.gap + const Duration(milliseconds: 10));
    expect(log.last, 'apre selvatico');
    wild.close();
    await t.pump(PopupQueue.gap + const Duration(milliseconds: 10));
    expect(log, ['apre fase', 'chiude fase', 'apre gazzetta', 'chiude gazzetta', 'apre selvatico', 'chiude selvatico']);
  });

  testWidgets('un popup non più valido si salta', (t) async {
    final log = <String>[];
    final a = _Fake('a', log), b = _Fake('b', log);
    q.add(PopupPriority.wild, a.show, valid: () => false); // il selvatico se n'è già andato
    q.add(PopupPriority.game, b.show);
    await t.pump(PopupQueue.gather);
    expect(log, ['apre b']);
    b.close();
    await t.pump(PopupQueue.gap + const Duration(milliseconds: 10));
  });

  testWidgets('un popup non pronto (in lotta) aspetta e lascia passare gli altri', (t) async {
    final log = <String>[];
    var inBattle = true;
    final stats = _Fake('barra', log), other = _Fake('avviso', log);
    q.add(PopupPriority.stats, stats.show, ready: () => !inBattle);
    await t.pump(PopupQueue.gather);
    expect(log, isEmpty);
    q.add(PopupPriority.game, other.show);
    await t.pump(PopupQueue.gather);
    expect(log, ['apre avviso']);
    other.close();
    await t.pump(PopupQueue.gap + const Duration(milliseconds: 10));
    await t.pump(PopupQueue.retry);
    expect(log.last, 'chiude avviso');
    inBattle = false;
    await t.pump(PopupQueue.retry);
    expect(log.last, 'apre barra');
    stats.close();
    await t.pump(PopupQueue.gap + const Duration(milliseconds: 10));
  });
}
