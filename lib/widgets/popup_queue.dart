import 'dart:async';

/// L'ordine dei popup automatici: più basso = prima. Quando più eventi arrivano insieme (cambio di giornata, alba,
/// selvatico...) compaiono uno alla volta in quest'ordine, con una pausa tra l'uno e l'altro.
class PopupPriority {
  static const result = 0; // esito della lotta appena finita
  static const phase = 10; // il cerchio del cambio di fase
  static const gazette = 20; // la Gazzetta del mattino (all'alba)
  static const council = 30; // il voto del Consiglio della Gilda
  static const councilEnd = 35; // l'esito del Consiglio
  static const wild = 40; // l'incontro con un selvatico
  static const game = 50; // gli altri avvisi di gioco (sfide, prove, rumori, risonanza...)
  static const stats = 70; // i popup a barra: PS, energie, PE, obiettivi
  static const choice = 75; // le scelte che arrivano salendo di livello (statistica, nuova abilità)
}

/// La coda dei popup automatici: uno alla volta, per priorità ([PopupPriority]); a parità, in ordine di arrivo.
/// Prima di scegliere aspetta un attimo ([gather]) così gli eventi arrivati insieme si mettono in fila; dopo ogni
/// popup fa una pausa ([gap]).
class PopupQueue {
  PopupQueue._();
  static final instance = PopupQueue._();

  static const Duration gather = Duration(milliseconds: 350);
  static const Duration gap = Duration(milliseconds: 600);
  static const Duration retry = Duration(milliseconds: 700);

  final List<_Item> _pending = [];
  bool _busy = false;
  Timer? _timer;
  int _seq = 0;
  int _gen = 0; // cambia a ogni [reset]: un popup aperto prima non sblocca la coda nuova

  /// Mette in fila [show] (che deve finire quando il popup si chiude). [valid]: se al suo turno risponde false il
  /// popup si salta (es. il selvatico se n'è già andato); [ready]: se risponde false resta in fila e si riprova (es.
  /// durante una lotta). Il Future finisce quando il popup è stato mostrato e chiuso (o saltato).
  Future<void> add(int priority, Future<void> Function() show, {bool Function()? valid, bool Function()? ready}) {
    final done = Completer<void>();
    _pending.add(_Item(priority, _seq++, show, valid, ready, done));
    _schedule(gather);
    return done.future;
  }

  /// Popup in fila o aperto adesso.
  bool get idle => !_busy && _pending.isEmpty;

  void _schedule(Duration d) {
    if (_busy) return;
    _timer?.cancel();
    _timer = Timer(d, _next);
  }

  Future<void> _next() async {
    if (_busy) return;
    _pending.removeWhere((i) {
      if (i.valid?.call() == false) {
        i.done.complete();
        return true;
      }
      return false;
    });
    final ready = _pending.where((i) => i.ready?.call() ?? true).toList()
      ..sort((a, b) => a.priority != b.priority ? a.priority.compareTo(b.priority) : a.seq.compareTo(b.seq));
    if (ready.isEmpty) {
      if (_pending.isNotEmpty) _schedule(retry);
      return;
    }
    final item = ready.first;
    _pending.remove(item);
    _busy = true;
    final gen = _gen;
    try {
      await item.show();
    } catch (_) {
      // un popup che non si apre non deve bloccare gli altri
    }
    if (!item.done.isCompleted) item.done.complete();
    if (gen != _gen) return;
    await Future<void>.delayed(gap);
    if (gen != _gen) return;
    _busy = false;
    if (_pending.isNotEmpty) _schedule(Duration.zero);
  }

  /// Svuota la coda (cambio di giocatore sullo stesso telefono, test).
  void reset() {
    _gen++;
    _timer?.cancel();
    for (final i in _pending) {
      if (!i.done.isCompleted) i.done.complete();
    }
    _pending.clear();
    _busy = false;
  }
}

class _Item {
  final int priority, seq;
  final Future<void> Function() show;
  final bool Function()? valid, ready;
  final Completer<void> done;
  _Item(this.priority, this.seq, this.show, this.valid, this.ready, this.done);
}
