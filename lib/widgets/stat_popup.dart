import 'dart:async';

import 'package:flutter/material.dart';

import '../constants.dart';
import '../progress.dart';
import '../services/ability_service.dart';
import '../screens/battle_tab.dart' show kActiveBattle;

/// Popup a barra dei Punti Salute, delle Energie e dei PE: al centro, la barra si riempie da prima a dopo, resta
/// [kStatPopupHold] e il popup si chiude da solo (o con un tocco).

const Duration kStatPopupFill = Duration(milliseconds: 900);
const Duration kStatPopupHold = Duration(milliseconds: 300);

const Color kHpBarColor = Color(0xFF6CC56F);
const Color kEnergyBarColor = Color(0xFFEACB49);
const Color kXpBarColor = Color(0xFF9B87D6);

/// Una barra: va da [from] a [to] su una scala da [min] a [max]; [label] scrive il valore (anche a metà strada).
class StatBar {
  final String title;
  final Color color;
  final double min, max, from, to;
  final String Function(double v) label;
  const StatBar({
    required this.title,
    required this.color,
    required this.from,
    required this.to,
    required this.max,
    this.min = 0,
    required this.label,
  });

  double fraction(double v) => max <= min ? 1 : ((v - min) / (max - min)).clamp(0.0, 1.0);
}

/// Una fase del popup: le barre che si riempiono insieme (PS ed energie dello stesso riposo stanno nella stessa).
/// Salendo di livello i PE hanno più fasi: fino alla fine del livello, poi "Livello N!" e il resto.
typedef StatPhase = List<StatBar>;

String _int(double v) => '${v.round()}';

/// PS e energie saliti tra [prev] e [next] (il documento del Pokémon): una fase con una barra per ciascuno.
StatPhase? recoveryPhase(Map<String, dynamic> prev, Map<String, dynamic> next) {
  // i valori scritti sul documento (gli aiuti della lotta contano "pieno" un Pokémon sconfitto, che qui è a 0:
  // una sconfitta non deve sembrare una cura); senza valore = pieno
  final maxHp = maxHpOf(next);
  int hp(Map<String, dynamic> p) => ((p['currentHp'] as num?)?.toInt() ?? maxHpOf(p)).clamp(0, maxHp);
  int en(Map<String, dynamic> p) => ((p['currentEnergy'] as num?)?.toInt() ?? kBaseEnergy).clamp(0, kBaseEnergy);
  final hp0 = hp(prev), hp1 = hp(next), en0 = en(prev), en1 = en(next);
  final bars = <StatBar>[
    if (hp1 > hp0)
      StatBar(
          title: 'Punti Salute',
          color: kHpBarColor,
          from: hp0.toDouble(),
          to: hp1.toDouble(),
          max: maxHp.toDouble(),
          label: (v) => '${_int(v)} / $maxHp'),
    if (en1 > en0)
      StatBar(
          title: 'Energie',
          color: kEnergyBarColor,
          from: en0.toDouble(),
          to: en1.toDouble(),
          max: kBaseEnergy.toDouble(),
          label: (v) => '${_int(v)} / $kBaseEnergy'),
  ];
  return bars.isEmpty ? null : bars;
}

/// PE guadagnati da [xp0] a [xp1] (in quarti): la barra va verso il livello dopo; se lo raggiunge, la fase dopo
/// si intitola "Livello N!" e riparte da lì. Al livello massimo la barra è piena.
List<StatPhase> xpPhases(int xp0, int xp1) {
  if (xp1 <= xp0) return const [];
  String pe(double q) => xpLabel(q.round());
  final out = <StatPhase>[];
  var from = xp0;
  var lv = levelForXpQ(xp0);
  var title = 'Esperienza';
  while (true) {
    final next = nextLevelXp(lv);
    final lo = kLevelXp[lv - 1] * 4;
    if (next == null) {
      out.add([
        StatBar(
            title: title,
            color: kXpBarColor,
            min: 0,
            from: 1,
            to: 1,
            max: 1,
            label: (_) => '${xpLabel(xp1)} PE · livello massimo'),
      ]);
      break;
    }
    final hi = next * 4;
    final to = xp1 < hi ? xp1 : hi;
    out.add([
      StatBar(
          title: title,
          color: kXpBarColor,
          min: lo.toDouble(),
          from: from.toDouble(),
          to: to.toDouble(),
          max: hi.toDouble(),
          label: (v) => '${pe(v)} / $next PE'),
    ]);
    if (xp1 < hi) break;
    lv++;
    from = hi;
    title = 'Livello $lv!';
    if (xp1 == hi) {
      // giusto al passaggio: la barra del livello nuovo resta vuota sotto il titolo
      final n2 = nextLevelXp(lv);
      out.add([
        StatBar(
            title: title,
            color: kXpBarColor,
            min: hi.toDouble(),
            from: hi.toDouble(),
            to: hi.toDouble(),
            max: ((n2 ?? next) * 4).toDouble(),
            label: (_) => n2 == null ? '${xpLabel(xp1)} PE · livello massimo' : '${pe(hi.toDouble())} / $n2 PE'),
      ]);
      break;
    }
  }
  return out;
}

const Color kTitleBarColor = Color(0xFFD08A00);

/// Un obiettivo (titolo o missione) che avanza: la barra va da [from] a [to] (0..1); sotto il valore di prima e, a
/// barra piena, quello nuovo ("3/4 medaglie"). Se è [completed], dopo arriva "Titolo completato!" (o "Missione
/// completata!") con la barra piena.
List<StatPhase> titlePhases({
  required String name,
  required double from,
  required double to,
  required String oldLabel,
  required String newLabel,
  required bool completed,
  bool mission = false,
}) =>
    [
      [
        StatBar(
            title: name,
            color: kTitleBarColor,
            from: from,
            to: completed ? 1 : to,
            max: 1,
            label: (v) => v >= (completed ? 1 : to) - 1e-9 ? newLabel : oldLabel),
      ],
      if (completed)
        [
          StatBar(
              title: mission ? 'Missione completata!' : 'Titolo completato!',
              color: kTitleBarColor,
              from: 1,
              to: 1,
              max: 1,
              label: (_) => name),
        ],
    ];

/// Come [showStatPopup], ma aspetta che non ci siano lotte in corso né altri popup aperti sopra [context].
void showStatPopupWhenFree(BuildContext context, List<StatPhase> phases) {
  if (phases.isEmpty) return;
  void attempt() {
    if (!context.mounted) return;
    final route = ModalRoute.of(context);
    if (kActiveBattle.value != null || (route != null && !route.isCurrent)) {
      Timer(const Duration(milliseconds: 700), attempt);
      return;
    }
    showStatPopup(context, phases);
  }

  attempt();
}

/// Mostra il popup: le fasi una dopo l'altra, poi resta [kStatPopupHold] e si chiude.
Future<void> showStatPopup(BuildContext context, List<StatPhase> phases) {
  if (phases.isEmpty) return Future.value();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Chiudi',
    barrierColor: Colors.black26,
    transitionDuration: const Duration(milliseconds: 180),
    transitionBuilder: (context, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)), child: child),
    ),
    pageBuilder: (ctx, _, __) => Center(child: StatPopupCard(phases: phases, onDone: () => Navigator.of(ctx).maybePop())),
  );
}

/// La scheda bianca del popup (anche per i test).
class StatPopupCard extends StatefulWidget {
  final List<StatPhase> phases;
  final VoidCallback? onDone;
  const StatPopupCard({super.key, required this.phases, this.onDone});

  @override
  State<StatPopupCard> createState() => _StatPopupCardState();
}

class _StatPopupCardState extends State<StatPopupCard> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: kStatPopupFill);
  int _phase = 0;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    for (var i = 0; i < widget.phases.length; i++) {
      if (!mounted) return;
      setState(() => _phase = i);
      // una pausa breve prima di riempire (la prima: il tempo di vedere il popup comparire)
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (!mounted) return;
      await _c.forward(from: 0).orCancel.catchError((_) {});
    }
    await Future<void>.delayed(kStatPopupHold);
    if (mounted && !_closed) {
      _closed = true;
      widget.onDone?.call();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = (size.width * 0.86).clamp(240.0, 520.0);
    final bars = widget.phases[_phase];
    const ink = Color(0xFF444444);
    const titleStyle = TextStyle(fontFamily: 'GrenzeGotisch', fontVariations: [FontVariation('wght', 700)], color: ink, fontSize: 40, fontWeight: FontWeight.w700, height: 1.1);
    const numStyle = TextStyle(fontFamily: 'GrenzeGotisch', fontVariations: [FontVariation('wght', 700)], color: ink, fontSize: 24, fontWeight: FontWeight.w700);
    return GestureDetector(
      onTap: () {
        if (_closed) return;
        _closed = true;
        widget.onDone?.call();
      },
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: w,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(40),
            boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 18, offset: Offset(0, 6))],
          ),
          child: Stack(children: [
            // il sigillo a destra, tagliato dal bordo
            Positioned(
              right: -w * 0.07,
              top: 0,
              bottom: 0,
              child: Center(
                child: ColorFiltered(
                  colorFilter: const ColorFilter.mode(Color(0xFFD6D6D6), BlendMode.srcIn),
                  child: Image.asset('assets/images/icons/sigillo.png', width: 150, height: 150),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(42, 18, 42, 22),
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) {
                  final t = Curves.easeOutCubic.transform(_c.value);
                  return Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final (i, b) in bars.indexed) ...[
                      if (i > 0) const SizedBox(height: 14),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: FittedBox(
                          key: ValueKey(b.title),
                          fit: BoxFit.scaleDown,
                          child: Text(b.title, style: titleStyle, maxLines: 1),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _Bar(fraction: b.fraction(b.from + (b.to - b.from) * t), color: b.color),
                      const SizedBox(height: 10),
                      Text(b.label(b.from + (b.to - b.from) * t), style: numStyle),
                    ],
                  ]);
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  final double fraction;
  final Color color;
  const _Bar({required this.fraction, required this.color});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => Container(
          height: 20,
          decoration: BoxDecoration(color: const Color(0xFF444444), borderRadius: BorderRadius.circular(10)),
          alignment: Alignment.centerLeft,
          child: fraction <= 0
              ? null
              : Container(
                  width: (c.maxWidth * fraction).clamp(20.0, c.maxWidth),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
        ),
      );
}

/// Guarda il documento del tuo Pokémon e, quando PS, energie o PE salgono (riposo, Rifugio, pozioni, Consiglio,
/// abilità, lotte vinte, esplorazione...), mostra il popup a barra. Non durante una lotta (lì ci sono le schede):
/// i cambiamenti si accumulano e arrivano alla fine. Aspetta che non ci siano altri popup aperti.
class StatPopupsWatcher extends StatefulWidget {
  final String uid, pokemonId;
  const StatPopupsWatcher({super.key, required this.uid, required this.pokemonId});

  @override
  State<StatPopupsWatcher> createState() => _StatPopupsWatcherState();
}

class _StatPopupsWatcherState extends State<StatPopupsWatcher> {
  StreamSubscription? _sub;
  Map<String, dynamic>? _shown; // l'ultimo stato già raccontato (la base del prossimo popup)
  Map<String, dynamic>? _latest;
  bool _showing = false;
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(StatPopupsWatcher old) {
    super.didUpdateWidget(old);
    if (old.uid != widget.uid || old.pokemonId != widget.pokemonId) {
      _sub?.cancel();
      _shown = null;
      _latest = null;
      _listen();
    }
  }

  void _listen() {
    _sub = AbilityService.watchPokemon(widget.uid, widget.pokemonId).listen((p) {
      if (p == null) return;
      _latest = p;
      _shown ??= p; // il primo stato è la base: niente popup all'apertura
      _maybeShow();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _retry?.cancel();
    super.dispose();
  }

  void _maybeShow() {
    if (_showing || !mounted) return;
    final prev = _shown, next = _latest;
    if (prev == null || next == null || identical(prev, next)) return;
    final xp0 = xpQOf(prev), xp1 = xpQOf(next);
    // Nuova partita (i PE tornano a zero e i PS al massimo): nessun popup, si riparte da qui
    if (xp1 < xp0) {
      _shown = next;
      return;
    }
    final phases = <StatPhase>[...xpPhases(xp0, xp1), if (recoveryPhase(prev, next) case final r?) r];
    if (phases.isEmpty) {
      _shown = next;
      return;
    }
    // in lotta, o con un altro popup aperto: si riprova tra poco (i cambiamenti si sommano)
    final route = ModalRoute.of(context);
    if (kActiveBattle.value != null || (route != null && !route.isCurrent)) {
      _retry?.cancel();
      _retry = Timer(const Duration(milliseconds: 700), _maybeShow);
      return;
    }
    _shown = next;
    _showing = true;
    showStatPopup(context, phases).whenComplete(() {
      _showing = false;
      _maybeShow();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
