import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../abilities.dart';
import '../constants.dart';
import '../families.dart';
import '../items.dart';
import '../mode.dart';
import '../progress.dart';
import '../table/phases.dart';
import '../table/council.dart';
import '../table/levels.dart';
import '../table/tournament.dart';
import '../table/noise.dart';
import '../table/sectors.dart';
import '../table/type_chart.dart';
import '../table/victory.dart';
import 'ability_service.dart';
import 'companion_service.dart';
import 'gym_service.dart';
import 'item_service.dart';
import 'noise_service.dart';
import 'table_service.dart';
import 'title_service.dart';
import 'tournament_service.dart';
import 'victory_service.dart';
import 'party_service.dart';
import 'pause_service.dart';
import 'progress_service.dart';
import 'gazette_service.dart';
import 'resonance_service.dart';
import 'rival_service.dart';
import 'shared_stream.dart';

int _i(dynamic v, [int def = 0]) => v is num ? v.round() : def;

List<String> _lowerList(dynamic v) => v is List ? v.map((e) => e.toString().trim().toLowerCase()).toList() : <String>[];

Map<String, dynamic> _copy(dynamic m) => m is Map
    ? m.map((k, v) => MapEntry(k.toString(), v is Map ? _copy(v) : (v is List ? List<dynamic>.from(v) : v)))
    : <String, dynamic>{};

/// Risultato del tiro di un attacco.
class AttackRoll {
  final int dice;
  final String category; // Nullo, Debole, Medio, Forte, Forte e Imbloccabile
  final int bonus;
  final int elementalModifier;
  final bool unblockable;
  final bool statusTriggered;
  final Map<String, dynamic>? status;
  final int rawDice; // tiro del dado prima di eventuali bonus (Cristallo del potere)
  AttackRoll(this.dice, this.category, this.bonus, this.elementalModifier, this.unblockable, this.statusTriggered,
      this.status, this.rawDice);
}

class BattleService {
  static final _db = FirebaseFirestore.instance;
  static final _rnd = Random();

  static DocumentReference<Map<String, dynamic>> battleRef(String id) => _db.collection('Battles').doc(id);

  static Stream<DocumentSnapshot<Map<String, dynamic>>> watch(String id) =>
      shared('battle:$id', () => battleRef(id).snapshots());

  // ---------------------------------------------------------------- dati

  static Stream<Map<String, Map<String, dynamic>>> watchMoves(String uid, String pk) => shared(
      'moves:$uid/$pk',
      () =>
          _db.collection('Users').doc(uid).collection('Pokemon').doc(pk).collection('MoveSet').snapshots().map((s) => {
                for (final d in s.docs) d.id: d.data(),
              }));

  static Future<Map<String, Map<String, dynamic>>> loadMoves(String uid, String pk) async {
    final s = await _db.collection('Users').doc(uid).collection('Pokemon').doc(pk).collection('MoveSet').get();
    return {for (final d in s.docs) d.id: d.data()};
  }

  /// PS con cui il Pokémon entra in battaglia: quelli con cui è finito lo scontro precedente
  /// (`currentHp` sul documento del Pokémon). Se era stato sconfitto (0 PS) ed è qui, il recupero
  /// è finito: riparte con tutti i PS. Il capopalestra e il leggendario
  /// non hanno `currentHp` e partono sempre pieni.
  static int startHp(Map<String, dynamic> pokemon) {
    final hp = (pokemon['currentHp'] as num?)?.toInt();
    if (hp == null || hp <= 0) return maxHpOf(pokemon);
    return min(hp, maxHpOf(pokemon));
  }

  /// Energie con cui il Pokémon entra in battaglia: quelle con cui è finito lo scontro precedente
  /// (`currentEnergy`), piene se non ce ne sono o se era stato sconfitto (dopo il recupero riparte pieno).
  static int startEnergy(Map<String, dynamic> pokemon) {
    final hp = (pokemon['currentHp'] as num?)?.toInt();
    final en = (pokemon['currentEnergy'] as num?)?.toInt();
    if (en == null || (hp != null && hp <= 0)) return kBaseEnergy;
    return en.clamp(0, kBaseEnergy);
  }

  /// Status alterato che il Pokémon si porta dietro (`currentStatus`: dot, slow, debuff con i turni rimasti).
  /// Dopo una sconfitta (recupero) sparisce.
  static Map<String, dynamic>? startStatus(Map<String, dynamic> pokemon) {
    final hp = (pokemon['currentHp'] as num?)?.toInt();
    final s = pokemon['currentStatus'];
    if (s is! Map || (hp != null && hp <= 0)) return null;
    return Map<String, dynamic>.from(s);
  }

  /// Avvelenamento fuori dalla lotta (Esca tossica): Danno nel tempo che parte alla prossima lotta.
  static Map<String, dynamic> poisonStatus() => {'type': 'dot', 'damage_per_turn': 2, 'remaining_turns': 2};

  /// Difesa "neutra": con questo valore le soglie del tiro sono quelle di prima. Una difesa a 0 (dati vecchi) vale così.
  static const int kNeutralDefense = 6;

  /// Quanto alza le soglie del tiro ogni punto di difesa sopra [kNeutralDefense] (e le abbassa sotto).
  static const double kDefenseWeight = 0.15;

  /// Debuff: quanto toglie alla statistica colpita, fisso, per [kStatusTurns] turni.
  static const int kDebuffValue = -3;

  /// Durata di Rallentamento e Debuff (turni pieni, dal turno dopo quello in cui arrivano).
  static const int kStatusTurns = 3;

  /// Statistica in lotta, con il Debuff se è attivo. Le statistiche del combattente non si toccano: il malus si legge
  /// dallo status, così quando finisce sparisce da solo. Uno status appena preso (`fresh`) vale dal turno dopo; i Debuff
  /// delle lotte vecchie (−1/−2, che avevano già abbassato la statistica) non si contano una seconda volta.
  static int battleStat(Map p, String key) {
    final base = _i(p[key]);
    final s = p['stato'];
    if (s is! Map ||
        s['type'] != 'debuff' ||
        s['fresh'] == true ||
        _i(s['value']) != kDebuffValue ||
        (s['stat'] ?? 'Atk') != key) {
      return base;
    }
    return max(1, base + kDebuffValue);
  }

  /// Rallentato: per ora non può usare Schiva.
  static bool isSlowed(Map? p) {
    final s = p?['stato'];
    return s is Map && s['type'] == 'slow' && s['fresh'] != true;
  }

  /// Turni di Rallentamento che restano (0 se non è rallentato).
  static int slowTurnsLeft(Map? p) => isSlowed(p) ? _i((p!['stato'] as Map)['remaining_turns'], 1) : 0;

  /// Nome leggibile di uno status alterato.
  static String statusLabel(Map? s) => switch (s?['type']) {
        'dot' => 'Avvelenato',
        'slow' => 'Rallentato',
        'debuff' => 'Indebolito',
        null => '',
        _ => '${s?['type']}',
      };

  /// PS persi a ogni fine turno per il veleno di una mossa con danno [dmg].
  static int dotDamage(int dmg) => (0.15 * exp(0.35 * dmg)).round().clamp(1, 10);

  /// Cosa fa l'effetto alterato di una mossa ([effect]: Rallentamento, Danno, Debuff), in parole. [stat]: la statistica
  /// colpita dal Debuff (chiave Firestore, qui con il nome nuovo). null se la mossa non ha effetti.
  static String? effectText(String? effect, {required int dmg, String? stat}) {
    switch ((effect ?? '').trim().toLowerCase()) {
      case '':
        return null;
      case 'rallentamento' || 'slow':
        return 'Rallenta: dal turno dopo l’avversario non può usare Schiva, per $kStatusTurns turni.';
      case 'danno' || 'dot':
        return 'Avvelena: l’avversario perde ${dotDamage(dmg)} PS a fine turno, per 2 turni.';
      case 'debuff':
        final what = switch (stat ?? 'Atk') {
          'Atk' => 'le sue mosse fisiche colpiscono più piano',
          'AtkSpec' => 'le sue mosse magiche colpiscono più piano',
          'Def' => 'le mosse fisiche lo colpiscono più forte',
          'DefSpec' => 'le mosse magiche lo colpiscono più forte',
          _ => '',
        };
        return 'Indebolisce: dal turno dopo l’avversario ha −${-kDebuffValue} ${kStatLabels[stat ?? 'Atk'] ?? stat} '
            'per $kStatusTurns turni${what.isEmpty ? '' : ' ($what)'}.';
      default:
        return effect;
    }
  }

  /// Ogni quanto scatta l'effetto, senza percentuali: "Scatta circa 1 volta su 3 quando colpisci".
  static String effectOdds(double chance) {
    if (chance <= 0) return 'Non scatta mai: la mossa è troppo forte per avere anche un effetto.';
    if (chance >= 1) return 'Scatta sempre quando colpisci. Chi usa Schiva lo evita.';
    var n = 1, of = 2;
    var best = 2.0;
    for (var d = 2; d <= 10; d++) {
      final k = (chance * d).round().clamp(1, d - 1);
      final err = (k / d - chance).abs();
      if (err < best - 0.02) (n, of, best) = (k, d, err);
    }
    return 'Scatta ${best < 0.001 ? '' : 'circa '}$n ${n == 1 ? 'volta' : 'volte'} su $of quando colpisci. Chi usa Schiva lo evita.';
  }

  /// PS attuali fuori dalla battaglia. Con [ko] (sconfitto e ancora in recupero) sono 0.
  static int currentHp(Map<String, dynamic>? pokemon, {bool ko = false}) =>
      ko && ((pokemon?['currentHp'] as num?)?.toInt() ?? 1) <= 0 ? 0 : startHp(pokemon ?? const {});

  /// Pozione di cura / Pozione di cura maggiore dalla Borsa: cura il Pokémon fuori dalla battaglia.
  /// Restituisce i PS recuperati.
  static Future<int> healOutsideBattle({required String uid, required String pk, required ItemId item}) async {
    await PauseService.checkUser(uid);
    final heal = switch (item) {
      ItemId.pozione => kPotionHeal,
      ItemId.superPozione => kSuperPotionHeal,
      _ => throw Exception('Questo strumento non cura'),
    };
    final uref = ItemService.userRef(uid);
    final pref = uref.collection('Pokemon').doc(pk);
    return _db.runTransaction<int>((tx) async {
      final u = (await tx.get(uref)).data() ?? {};
      final p = (await tx.get(pref)).data() ?? {};
      final ko = ItemService.isActive(u['koUntil']);
      final hp = currentHp(p, ko: ko);
      if (ko && hp <= 0) throw Exception('Il tuo Pokémon è esausto: aspetta il recupero');
      if (hp >= maxHpOf(p)) throw Exception('Il tuo Pokémon ha già tutti i PS');
      final inv = ItemService.readInventory(u);
      if ((inv[item.name] ?? 0) <= 0) throw Exception('Non hai più ${itemDef(item).name}');
      inv[item.name] = inv[item.name]! - 1;
      final healed = min(heal, maxHpOf(p) - hp);
      tx.set(uref, {'inventory': inv}, SetOptions(merge: true));
      tx.set(pref, {'currentHp': hp + healed}, SetOptions(merge: true));
      return healed;
    });
  }

  /// Cristallo dell’energia (energie) e Fiore purificante (status alterato) dalla Borsa, fuori dalla battaglia.
  /// Restituisce un breve testo con l'effetto.
  static Future<String> useOutsideBattle({required String uid, required String pk, required ItemId item}) async {
    await PauseService.checkUser(uid);
    if (item != ItemId.elisir && item != ItemId.antidoto) throw Exception('Questo strumento si usa in battaglia');
    final uref = ItemService.userRef(uid);
    final pref = uref.collection('Pokemon').doc(pk);
    return _db.runTransaction<String>((tx) async {
      final u = (await tx.get(uref)).data() ?? {};
      final p = (await tx.get(pref)).data() ?? {};
      if (ItemService.isActive(u['koUntil'])) throw Exception('Il tuo Pokémon è esausto: aspetta il recupero');
      final inv = ItemService.readInventory(u);
      if ((inv[item.name] ?? 0) <= 0) throw Exception('Non hai più ${itemDef(item).name}');
      final update = <String, dynamic>{};
      late String msg;
      if (item == ItemId.elisir) {
        final en = startEnergy(p);
        if (en >= kBaseEnergy) throw Exception('Il tuo Pokémon ha già tutte le energie');
        final gained = min(kEnergyElixir, kBaseEnergy - en);
        update['currentEnergy'] = en + gained;
        msg = '⚡ +$gained energie';
      } else {
        if (startStatus(p) == null) throw Exception('Il tuo Pokémon non ha status alterati');
        update['currentStatus'] = FieldValue.delete();
        msg = 'Status alterato rimosso';
      }
      inv[item.name] = inv[item.name]! - 1;
      tx.set(uref, {'inventory': inv}, SetOptions(merge: true));
      tx.set(pref, update, SetOptions(merge: true));
      return msg;
    });
  }

  /// A fine scontro (vittoria, sconfitta, pareggio o fuga) PS, energie e status alterato restano
  /// quelli finali e il Pokémon se li porta allo scontro successivo.
  static Future<void> _saveHp(Map? player) async {
    final uid = player?['uid'] as String?;
    final pk = player?['pokemon_doc_id'] as String?;
    if (uid == null || pk == null || uid.startsWith('gym:')) return;
    final stato = player!['stato'];
    await _db.collection('Users').doc(uid).collection('Pokemon').doc(pk).set(
      {
        'currentHp': _i(player['current_hp']).clamp(0, _i(player['max_hp'], kBaseHpFallback)),
        'currentEnergy': _i(player['current_energies'], kBaseEnergy).clamp(0, _i(player['max_energies'], kBaseEnergy)),
        'currentStatus': stato is Map ? (Map<String, dynamic>.from(stato)..remove('fresh')) : FieldValue.delete(),
      },
      SetOptions(merge: true),
    );
  }

  static Map<String, dynamic> _combatant(
      String uid, String pk, Map<String, dynamic> d, Map<String, Map<String, dynamic>> moves) {
    List<String> list(dynamic v) => v is List && v.isNotEmpty ? v.map((e) => e.toString()).toList() : ['N/A'];
    return {
      'uid': uid,
      'pokemon_doc_id': pk,
      'pokemon_name': pk,
      'type': (d['PkmTypePrim'] ?? d['typePrim'] ?? '').toString(),
      'type2': (d['PkmTypeSec'] ?? '').toString(), // tipo doppio (facoltativo)
      'resistenze': list(d['Resistenze']),
      'debolezze': list(d['Debolezze']),
      'current_hp': startHp(d),
      'max_hp': maxHpOf(d), // 20 + Costituzione
      // energie e status restano tra uno scontro e l'altro (capipalestra e leggendari partono pieni)
      'current_energies': startEnergy(d),
      'max_energies': kBaseEnergy,
      if (startStatus(d) != null) 'stato': startStatus(d),
      'last_action': 'none',
      'turn_ready': false,
      'moveset_data': moves,
      'Atk': d['Atk'] ?? 0,
      'AtkSpec': d['AtkSpec'] ?? 0,
      'Def': d['Def'] ?? 0,
      'DefSpec': d['DefSpec'] ?? 0,
      'Vel': d['Vel'] ?? 0,
      // le abilità da usare durante la lotta (una volta ciascuna)
      'battle_abilities': inBattleAbilities(d),
    };
  }

  /// Un combattente del Torneo: il personaggio base con PS ed energie piene, la borsa del torneo e la sua abilità.
  /// [mods]: gli effetti attivi per tutta la lotta (Corazza, o l'abilità scelta prima di cominciare).
  static Map<String, dynamic> tourCombatant(String uid, String pk, Map<String, dynamic> pokemon,
      Map<String, Map<String, dynamic>> moves, Map<String, dynamic> player) {
    final ab = tourAbilityOf('${pokemon['PkmTypePrim'] ?? ''}');
    final st = player['status'];
    return _combatant(uid, pk, tourPokemon(pokemon, status: st is Map ? Map<String, dynamic>.from(st) : null), moves)
      ..['bag'] = Map<String, dynamic>.from((player['items'] as Map?) ?? const {})
      ..['battle_abilities'] = [if (ab.$2 == TourAbilityWhen.during && player['abilityUsed'] != true) ab.$1];
  }

  /// Il capopalestra del Torneo: niente strumenti né abilità.
  static Map<String, dynamic> tourGym(Map<String, dynamic> leader) {
    final moves = (leader['moves'] as Map).map((k, v) => MapEntry(k.toString(), Map<String, dynamic>.from(v as Map)));
    return _combatant('gym:torneo', leader['pokemon'] as String, leader, moves)
      ..['npc'] = true
      ..['trainer'] = leader['trainer']
      ..['ai'] = leader['ai'];
  }

  /// Lotta contro un altro giocatore (non capopalestra, selvatico, leggendario o Campione).
  static bool isPvp(Map<String, dynamic> data) =>
      data['npc'] != true && data['wild'] != true && data['legendary'] != true && data['champion'] != true;

  /// Abilità in lotta: salva sui combattenti i modificatori attivi ([modsA], [modsB]) e applica quelli di partenza
  /// (Statico e Aura del drago: l'avversario parte con −2 energie; Immunità, Pelle spessa e Lega tolgono lo status
  /// che non li colpisce). Restituisce le righe per il resoconto.
  static List<String> applyStartMods(
      Map<String, dynamic> a, Map<String, dynamic>? b, List<String> modsA, List<String> modsB) {
    final log = <String>[];
    a['mods'] = modsA;
    if (b != null) b['mods'] = modsB;
    void malus(Map<String, dynamic> from, Map<String, dynamic>? to, String key, int n, String name) {
      if (to == null || !(from['mods'] as List).contains(key)) return;
      to['current_energies'] = max(0, _i(to['current_energies']) - n);
      log.add('$name di ${from['pokemon_name']}: ${to['pokemon_name']} parte con −$n energie.');
    }

    for (final (me, opp) in [(a, b), (b, a)]) {
      if (me == null) continue;
      malus(me, opp, Ab.statico, kStaticEnergyMalus, 'Statico');
      malus(me, opp, Ab.auraDrago, kDragonAuraMalus, 'Aura del drago');
      final st = me['stato'];
      if (st is Map && _immuneTo(me, '${st['type']}')) me.remove('stato');
    }
    return log;
  }

  /// Il combattente è immune a questo status? (Immunità: Danno nel tempo; Pelle spessa: Rallentamento; Lega: Debuff.)
  static bool _immuneTo(Map p, String type) {
    final mods = (p['mods'] as List?) ?? const [];
    return switch (type) {
      'dot' => mods.contains(Ab.immunita),
      'slow' => mods.contains(Ab.pelleSpessa),
      'debuff' => mods.contains(Ab.lega),
      _ => false,
    };
  }

  static bool _has(Map p, String key) => ((p['mods'] as List?) ?? const []).contains(key);

  static Future<Map<String, dynamic>> _pokemonData(String uid, String pk) async {
    final snap = await _db.collection('Users').doc(uid).collection('Pokemon').doc(pk).get();
    if (!snap.exists || snap.data() == null) {
      throw Exception('Statistiche non trovate per $pk');
    }
    return withLevelStats(snap.data()!);
  }

  /// Le statistiche con i bonus guadagnati salendo di livello (`gameStatBonus`) già sommati.
  static Map<String, dynamic> withLevelStats(Map<String, dynamic> pokemon) =>
      // i bonus restano sommati una volta sola: gameStatBonus si svuota
      {...pokemon, for (final s in kLevelStats) s: statWithBonus(pokemon, s), 'gameStatBonus': const <String, int>{}};

  // -------------------------------------------------- creazione / ingresso

  static String _randomCode(int n) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(n, (_) => chars[_rnd.nextInt(chars.length)]).join();
  }

  /// Bonus di danno dovuti agli eventi attivi nella zona del giocatore (tavolo e dal vivo).
  static Future<Map<String, dynamic>> _zoneFields(String uid) async {
    final party = await PartyService.actualParty(uid);
    final bonus = await TableService.zoneBonusFor(party, uid);
    return bonus.isEmpty ? {} : {'zoneBonus': bonus};
  }

  /// Crea una battaglia in attesa. Codice: `{utente}-{3 caratteri}-{HHmm}`.
  static Future<String> createBattle(String uid, String pk) async {
    await PauseService.checkUser(uid);
    await ItemService.assertCanFight(uid);
    await TableService.assertNotInRefuge(uid); // nei rifugi non si combatte tra giocatori
    await _assertNotHibernating(uid);
    final moves = await loadMoves(uid, pk);
    final d = await _pokemonData(uid, pk);
    final now = DateTime.now();
    final hhmm = now.hour.toString().padLeft(2, '0') + now.minute.toString().padLeft(2, '0');
    final id = '$uid-${_randomCode(3)}-$hhmm';
    await battleRef(id).set({
      'status': 'pending',
      'turn_number': 0,
      'playerA': _combatant(uid, pk, d, moves),
      'playerB': null,
      'distance': kFar, // lotta dal vivo dalla tab Lotta: ci si vede arrivare
      'last_turn_log': 'In attesa del secondo giocatore...',
      ...await _zoneFields(uid),
    });
    return id;
  }

  /// Ibernazione: per 1 giro nessuno può sfidarti e tu non puoi sfidare (lotte tra giocatori).
  static Future<void> _assertNotHibernating(String uid, {bool me = true}) async {
    final party = await PartyService.actualParty(uid);
    if (party == null) return;
    if (await AbilityService.hasPersonal(party, Ab.ibernazione, uid)) {
      throw Exception(me
          ? 'Sei in Ibernazione: per questo giro non puoi sfidare'
          : '$uid è in Ibernazione: non può essere sfidato');
    }
  }

  /// Lotta obbligata (Sfida, Imboscata): parte subito tra [uid] e [target], che non può rifiutare.
  /// [firstTurnDice]: bonus al dado di [uid] nel primo turno (Imboscata).
  static Future<String> createForcedBattle({
    required String party,
    required String uid,
    required String target,
    int firstTurnDice = 0,
    String distance = kNear, // sfida dalla stessa regione: Lontano
  }) async {
    await PauseService.check(party, uid);
    await PauseService.assertHere(party, target);
    final pkA = await TableService.activePokemon(uid);
    final pkB = await TableService.activePokemon(target);
    if (pkA == null || pkB == null) throw Exception('Pokémon non trovato');
    final a = _combatant(uid, pkA, await _pokemonData(uid, pkA), await loadMoves(uid, pkA));
    if (firstTurnDice > 0) a['firstTurnDice'] = firstTurnDice;
    final b = _combatant(target, pkB, await _pokemonData(target, pkB), await loadMoves(target, pkB));
    final start = applyStartMods(
        a, b, await AbilityService.battleMods(uid, pvp: true), await AbilityService.battleMods(target, pvp: true));
    final id = '$uid-sfida-${_randomCode(3)}';
    await battleRef(id).set({
      'status': 'in_progress',
      'turn_number': 0,
      'forced': true,
      'party': party,
      'distance': distance, // Vicino: stesso settore, Imboscata, priorità; Lontano: sfida nella regione

      'playerA': a,
      'playerB': b,
      'last_turn_log': ['$uid sfida $target: la lotta comincia subito! Scegli la tua mossa.', ...start].join('\n'),
      ...await _zoneFields(uid),
    });
    await TableService.setFighting(party, [uid, target], id);
    await ResonanceService.start(id); // le spille del party risuonano
    return id;
  }

  static Future<void> joinBattle(String id, String uid, String pk) async {
    await PauseService.checkUser(uid);
    final moves = await loadMoves(uid, pk);
    final d = await _pokemonData(uid, pk);
    final ref = battleRef(id);
    final snap = await ref.get();
    if (!snap.exists) throw Exception('Battaglia non trovata');
    final data = snap.data()!;
    if (data['status'] != 'pending') throw Exception('Battaglia già iniziata');
    if ((data['playerA'] as Map?)?['uid'] == uid) {
      throw Exception('Non puoi sfidare te stesso');
    }
    final creator = (data['playerA'] as Map?)?['uid'] as String?;
    await ItemService.assertCanFight(uid, opponentUid: creator);
    await TableService.assertNotInRefuge(uid);
    if (creator != null) await TableService.assertNotInRefuge(creator, me: false);
    await _assertNotHibernating(uid);
    if (creator != null) await _assertNotHibernating(creator, me: false);
    // abilità in lotta: i modificatori di entrambi si fissano ora che la lotta parte davvero
    final a = Map<String, dynamic>.from(data['playerA'] as Map);
    final b = _combatant(uid, pk, d, moves);
    final start = applyStartMods(a, b, creator == null ? const [] : await AbilityService.battleMods(creator, pvp: true),
        await AbilityService.battleMods(uid, pvp: true));
    await ref.update({
      'status': 'in_progress',
      'playerA.mods': a['mods'],
      'playerA.current_energies': a['current_energies'],
      'playerA.stato': a['stato'] ?? FieldValue.delete(),
      'playerB': b,
      'last_turn_log': ['La battaglia è iniziata! Scegli la tua mossa.', ...start].join('\n'),
    });
    await TableService.setFighting(await PartyService.actualParty(uid), [uid, if (creator != null) creator], id);
    await ResonanceService.start(id); // le spille del party risuonano
  }

  /// Perché questa scelta non vale (null = vale): lotta finita, turno già scelto o strumento già in uso, da questo o da
  /// un altro telefono.
  static String? choiceBlock(Map<String, dynamic>? d, String playerKey, {bool claimed = false, DateTime? now}) {
    if (d == null || d['status'] != 'in_progress') return 'La lotta non è in corso';
    final p = d[playerKey] as Map?;
    if (p?['turn_ready'] == true) return 'Hai già scelto per questo turno';
    if (!claimed && d['catchPending'] is Map) return 'Aspetta l’approvazione della cattura';
    if (!claimed && _claimLive(d, p, now ?? DateTime.now())) return 'Stai già usando uno strumento';
    return null;
  }

  static bool _claimLive(Map<String, dynamic> d, Map? p, DateTime now) {
    final c = p?['claim'];
    return c is Map &&
        _i(c['turn'], -1) == _i(d['turn_number']) &&
        now.millisecondsSinceEpoch - _i(c['at']) < kStaleClaim.inMilliseconds;
  }

  static const Duration kStaleClaim = Duration(seconds: 10); // chi ha prenotato si è chiuso: si può riprovare

  /// Prenota il turno prima di consumare uno strumento, così due telefoni non ne consumano due.
  static Future<void> _claimTurn(String battleId, String playerKey) async {
    final ref = battleRef(battleId);
    final err = await _db.runTransaction<String?>((tx) async {
      final d = (await tx.get(ref)).data();
      final why = choiceBlock(d, playerKey);
      if (why != null) return why;
      tx.update(ref, {
        '$playerKey.claim': {'turn': _i(d!['turn_number']), 'at': DateTime.now().millisecondsSinceEpoch}
      });
      return null;
    });
    if (err != null) throw Exception(err);
  }

  static Future<void> _unclaim(String battleId, String playerKey) =>
      battleRef(battleId).update({'$playerKey.claim': FieldValue.delete()}).catchError((_) {});

  /// Annulla una lotta senza vincitore: niente premi né sconfitta, PS ed energie come prima della lotta, scommesse
  /// rimborsate (un giocatore è assente).
  static Future<void> cancelBattle(String battleId, String text) async {
    final ref = battleRef(battleId);
    for (var i = 0; i < 6; i++) {
      final done = await _db.runTransaction<bool>((tx) async {
        final d = (await tx.get(ref)).data();
        if (d == null || (d['status'] != 'in_progress' && d['status'] != 'pending')) return true;
        final at = d['processingAt'];
        // un turno si sta risolvendo: si aspetta che finisca
        if (d['processing'] == true && at is Timestamp && DateTime.now().difference(at.toDate()) < kStaleProcessing && i < 5) {
          return false;
        }
        tx.update(ref, {
          'status': 'draw',
          'cancelled': true,
          'processing': FieldValue.delete(),
          'catchPending': FieldValue.delete(),
          'last_turn_log': text,
        });
        return true;
      });
      if (done) break;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    final d = (await ref.get()).data();
    if (d?['cancelled'] == true) await _fightOver(battleId, d);
  }

  /// Registra la scelta del turno. `action`: attack | attackSpec | defense | dodge.
  static Future<void> chooseAction({
    required String battleId,
    required String playerKey, // playerA | playerB
    required String action,
    String? moveName,
    String? itemKey,
    bool boost = false,
    String? dodgeMove, // con la Schiva: away | closer | stay
    String? abilityKey, // con action 'ability': quale abilità
    bool claimed = false, // il turno è già prenotato da [_claimTurn] (strumenti)
  }) async {
    final ref = battleRef(battleId);
    final attacking = action == 'attack' || action == 'attackSpec';
    final d0 = (await ref.get()).data();
    // [claimed]: chi ha prenotato il turno ha già controllato la pausa
    if (!claimed && d0?[playerKey] is Map) await PauseService.checkUser('${(d0![playerKey] as Map)['uid']}');
    final early = choiceBlock(d0, playerKey, claimed: claimed);
    if (early != null) throw Exception(early);
    final Map? mine = (attacking || action == 'dodge') ? (d0?[playerKey] as Map?) : null;
    if (d0?['tournament'] == true && action == 'ability') {
      // Torneo: l'abilità si usa una volta in tutto il torneo
      await TournamentService.useAbility('${d0!['party']}', '${(d0[playerKey] as Map?)?['uid']}');
    }
    // Rallentamento: per 3 turni niente Schiva
    if (action == 'dodge' && isSlowed(mine)) throw Exception('Sei rallentato: niente Schiva');
    // Quadrifoglio: chi ne ha uno tira subito il dado dell'attacco; sotto il 10 la app chiede se ritirarlo
    final String? me = attacking ? (mine?['uid'] as String?) : null;
    final clover = me != null && d0?['tournament'] != true && !me.startsWith('gym:') && await ItemService.hasClover(me);
    final int? pre = clover ? _rnd.nextInt(20) + 1 : null;
    // in transazione: lo stesso giocatore su due telefoni sceglie una volta sola per turno
    final err = await _db.runTransaction<String?>((tx) async {
      final cur = (await tx.get(ref)).data();
      final why = choiceBlock(cur, playerKey, claimed: claimed) ??
          (_i(cur?['turn_number']) != _i(d0?['turn_number']) ? 'Il turno è già passato: scegli di nuovo' : null);
      if (why != null) return why;
      tx.update(ref, {
      '$playerKey.claim': FieldValue.delete(),
      '$playerKey.preDice': pre ?? FieldValue.delete(),
      '$playerKey.cloverAsk': pre != null && pre < kCloverBelow ? pre : FieldValue.delete(),
      '$playerKey.cloverUsed': FieldValue.delete(),
      '$playerKey.boost': boost && (action == 'attack' || action == 'attackSpec'),
      '$playerKey.last_item': action == 'item' ? itemKey : null,
      '$playerKey.last_ability': action == 'ability' ? abilityKey : null,
      '$playerKey.last_action': action,
      '$playerKey.dodge_move': action == 'dodge' ? (dodgeMove ?? 'stay') : FieldValue.delete(),
      '$playerKey.last_move_used': (action == 'attack' || action == 'attackSpec') ? moveName : null,
      '$playerKey.turn_ready': true,
      });
      return null;
    });
    if (err != null) throw Exception(err);
    // Contro un capopalestra l'avversario risponde subito, in modo casuale ma coerente col tipo.
    final d = (await ref.get()).data();
    if (d == null || d['npc'] != true || d['status'] != 'in_progress') return;
    final npcKey = playerKey == 'playerA' ? 'playerB' : 'playerA';
    final npc = d[npcKey] as Map?;
    if (npc == null || npc['turn_ready'] == true) return;
    final dec = npcDecision(Map<String, dynamic>.from(npc), distance: battleDistance(d));
    await ref.update({
      '$npcKey.last_action': dec.action,
      '$npcKey.dodge_move': dec.action == 'dodge' ? dec.dodgeMove : FieldValue.delete(),
      '$npcKey.last_move_used': dec.move,
      '$npcKey.turn_ready': true,
    });
    // contro un NPC il turno si risolve subito, senza aspettare che lo schermo se ne accorga
    await processTurn(battleId);
  }

  /// Risposta al Quadrifoglio ([use]: ritira il dado e lo consuma; altrimenti tieni il tiro). Poi il turno si risolve.
  static Future<void> answerClover(
      {required String battleId, required String playerKey, required String uid, required bool use}) async {
    await PauseService.checkUser(uid);
    final ref = battleRef(battleId);
    final p = (await ref.get()).data()?[playerKey] as Map?;
    final old = p?['cloverAsk'];
    if (old == null) return;
    if (use) {
      await ItemService.consume(uid, ItemId.quadrifoglio);
      await ref.update({
        '$playerKey.preDice': _rnd.nextInt(20) + 1,
        '$playerKey.cloverUsed': old,
        '$playerKey.cloverAsk': FieldValue.delete(),
      });
    } else {
      await ref.update({'$playerKey.cloverAsk': FieldValue.delete()});
    }
    await processTurn(battleId);
  }

  /// Scelta del capopalestra: Difesa/Schiva con le probabilità del suo tipo
  /// (es. Volante schiva spesso, Roccia si difende), altrimenti una mossa che
  /// può permettersi, con preferenza per quelle più forti quando ha energia.
  ///
  /// Distanza (pilot-2.md 1.4): sceglie "in carattere". Chi ha più Forza che Magia carica e resta vicino (Schiva per
  /// avvicinarsi), chi ha più Magia resta lontano (Schiva per allontanarsi); le mosse con la penalità della distanza
  /// pesano la metà.
  static ({String action, String? move, String dodgeMove}) npcDecision(Map<String, dynamic> npc,
      {Random? rnd, String distance = kFar}) {
    final r = rnd ?? _rnd;
    final atk = _i(npc['Atk']), spec = _i(npc['AtkSpec']);
    final style = atk > spec ? 'closer' : (spec > atk ? 'away' : 'stay');
    final energy = _i(npc['current_energies']);
    final moves = (npc['moveset_data'] as Map? ?? {})
        .entries
        .map((e) => Map<String, dynamic>.from(e.value as Map))
        .where((m) => energyCostForDmg(_i(m['Dmg'], 1)) <= energy)
        .toList();
    if (moves.isEmpty) return (action: 'defense', move: null, dodgeMove: style); // recupera energie
    final ai = npc['ai'] as Map? ?? {};
    final pDef = (ai['defense'] as num?)?.toDouble() ?? 0.15;
    final pDodge = (ai['dodge'] as num?)?.toDouble() ?? 0.1;
    final roll = r.nextDouble();
    if (roll < pDef) return (action: 'defense', move: null, dodgeMove: style);
    if (roll < pDef + pDodge) {
      // rallentato: niente Schiva, si difende
      return (action: isSlowed(npc) ? 'defense' : 'dodge', move: null, dodgeMove: style);
    }
    // Mossa pesata sul danno (le più forti sono più probabili); con la penalità della distanza pesa la metà
    String act(Map<String, dynamic> m) => m['MoveTypo'] == 'Speciale' ? 'attackSpec' : 'attack';
    final weights = [
      for (final m in moves) (2 * (1 + _i(m['Dmg'], 1))) ~/ (distancePenalty(act(m), distance) > 0 ? 2 : 1),
    ];
    var pick = r.nextInt(weights.fold<int>(0, (a, b) => a + b));
    var chosen = moves.first;
    for (var i = 0; i < moves.length; i++) {
      pick -= weights[i];
      if (pick < 0) {
        chosen = moves[i];
        break;
      }
    }
    return (action: act(chosen), move: chosen['MoveName'] as String, dodgeMove: style);
  }

  /// Selvatico non affrontato in tempo: attacca per primo. Il primo turno il giocatore (playerA) non agisce e subisce
  /// il colpo più forte che il selvatico (playerB) può pagare; poi la lotta va avanti normalmente.
  static Future<void> ambushOpening(String battleId) async {
    final ref = battleRef(battleId);
    final d = (await ref.get()).data();
    final npc = d?['playerB'] as Map?;
    if (d == null || npc == null || d['status'] != 'in_progress') return;
    final move = ambushMove(Map<String, dynamic>.from(npc));
    if (move == null) return;
    await ref.update({
      'playerA.last_action': 'none',
      'playerA.turn_ready': true,
      'playerB.last_action': move.action,
      'playerB.last_move_used': move.name,
      'playerB.turn_ready': true,
      'ambushed': true,
    });
    await processTurn(battleId);
  }

  /// La mossa del selvatico che attacca per primo: la più forte tra quelle che può pagare (null: nessuna).
  static ({String action, String name})? ambushMove(Map<String, dynamic> npc) {
    final energy = _i(npc['current_energies']);
    ({String action, String name})? best;
    var bestDmg = -1;
    for (final e in ((npc['moveset_data'] as Map?) ?? const {}).entries) {
      final m = e.value as Map;
      final dmg = _i(m['Dmg'], 1);
      if (energyCostForDmg(dmg) > energy || dmg <= bestDmg) continue;
      bestDmg = dmg;
      best = (action: m['MoveTypo'] == 'Speciale' ? 'attackSpec' : 'attack', name: '${e.key}');
    }
    return best;
  }

  /// Sfida a un capopalestra: la battaglia parte subito, contro un combattente NPC.
  static Future<String> createGymBattle({
    required String party,
    required String gymId,
    required Map<String, dynamic> gym,
    required String uid,
    required String pk,
    Map<String, dynamic>? extra,
    int npcDice = 0, // capopalestra nel suo elemento (evento nella sua zona): bonus al dado per tutta la lotta
    int? npcHp, // PS dell'avversario se diversi da quelli di un giocatore (selvatici)
  }) async {
    await PauseService.check(party, uid);
    await ItemService.assertCanFight(uid);
    final moves = await loadMoves(uid, pk);
    final d = await _pokemonData(uid, pk);
    final l = Map<String, dynamic>.from(gym['leader'] as Map);
    final npcMoves = (l['moves'] as Map).map((k, v) => MapEntry(k.toString(), Map<String, dynamic>.from(v as Map)));
    final npc = _combatant('gym:$gymId', l['pokemon'] as String, l, npcMoves)
      ..['npc'] = true
      ..['trainer'] = l['trainer']
      ..['ai'] = l['ai'];
    if (npcDice > 0) npc['eventDice'] = npcDice;
    if (npcHp != null) {
      npc
        ..['current_hp'] = npcHp
        ..['max_hp'] = npcHp;
    }
    final me = _combatant(uid, pk, d, moves);
    final start = applyStartMods(me, npc, await AbilityService.battleMods(uid, pvp: false), const []);
    final id = '$uid-$gymId-${_randomCode(3)}';
    await battleRef(id).set({
      'status': 'in_progress',
      'turn_number': 0,
      'npc': true,
      'gymId': gymId,
      'gymName': gym['name'],
      'gymType': gym['type'],
      'party': party,
      'distance': kFar, // capipalestra, leggendari, Campione e selvatici: li vedi arrivare
      'playerA': me,
      'playerB': npc,
      'last_turn_log': [
        extra?['rival'] != null
            ? 'Il rivale ${extra!['rival']} ti sfida con ${l['pokemon']}! Scegli la tua mossa.'
        : l['trainer'] != null
            ? 'Il capopalestra ${l['trainer']} ti sfida con ${l['pokemon']}! Scegli la tua mossa.'
            : '${l['pokemon']} ti sfida! Scegli la tua mossa.',
        if (npcDice > 0)
          'C’è un evento nella sua zona: il capopalestra è nel suo elemento (+$npcDice al dado per tutta la lotta).',
        ...start,
      ].join('\n'),
      ...await _zoneFields(uid),
      ...?extra,
    });
    await TableService.setFighting(party, [uid], id);
    // capipalestra, leggendari e Campione (i selvatici no; i rivali NPC nemmeno: in solitario non c'è chi scommette)
    if (extra?['rival'] == null) await ResonanceService.start(id);
    return id;
  }

  // -------------------------------------------------------------- oggetti

  /// Strumenti curativi usabili in battaglia (consumano il turno).
  static const kBattleConsumables = [ItemId.pozione, ItemId.superPozione, ItemId.elisir, ItemId.antidoto];

  /// Usa un curativo in battaglia: consuma l'oggetto e il turno.
  static Future<void> useBattleItem({
    required String battleId,
    required String playerKey,
    required String uid,
    required ItemId item,
  }) async {
    await PauseService.checkUser(uid);
    if (!kBattleConsumables.contains(item)) throw Exception('Questo strumento non si usa così');
    await _claimTurn(battleId, playerKey);
    try {
      if (!await TournamentService.consumeInBattle(battleId, playerKey, uid, item)) await ItemService.consume(uid, item);
    } catch (_) {
      await _unclaim(battleId, playerKey);
      rethrow;
    }
    await chooseAction(battleId: battleId, playerKey: playerKey, action: 'item', itemKey: item.name, claimed: true);
  }

  /// Lancia un Prisma contro il selvatico (solo selvatici, in qualsiasi momento): si consuma subito; la cattura
  /// (d20 ≥ PS attuali del selvatico, [catchCd]) si risolve con il turno, al posto della mossa.
  static Future<void> throwBall({required String battleId, required String playerKey, required String uid}) async {
    await PauseService.checkUser(uid);
    final d = (await battleRef(battleId).get()).data();
    final opp = d?[playerKey == 'playerA' ? 'playerB' : 'playerA'] as Map?;
    if (d == null || d['wild'] != true) throw Exception('Si cattura solo un Pokémon selvatico');
    if (_i(opp?['current_hp']) <= 0) throw Exception('Il selvatico è a terra: non si cattura più');
    if (d['catchPending'] is Map) throw Exception('C’è già una cattura in attesa di approvazione');
    final party = d['party'] as String?;
    await _claimTurn(battleId, playerKey);
    try {
      await ItemService.consume(uid, ItemId.pokeball);
    } catch (_) {
      await _unclaim(battleId, playerKey);
      rethrow;
    }
    if (kTableMode && party != null) {
      // Consiglio della Gilda, Caccia aperta: +kCouncilCatchBonus al lancio, cioè una difficoltà più bassa (minimo 1)
      final hunt = councilIs((await TableService.stateRef(party).get()).data(), Council.caccia);
      final cd = hunt ? max(1, catchCd(opp) - kCouncilCatchBonus) : catchCd(opp);
      // al tavolo il giocatore tira il d20 e un altro giocatore approva (come le prove dei locali)
      final approver = await TableService.requestCatch(party,
          uid: uid,
          battleId: battleId,
          playerKey: playerKey,
          wild: '${opp?['pokemon_name'] ?? 'il selvatico'}',
          cd: cd);
      if (approver != null) {
        await battleRef(battleId).update({
          'catchPending': {'by': uid, 'approver': approver, 'cd': cd}
        });
        return;
      }
    }
    await chooseAction(battleId: battleId, playerKey: playerKey, action: 'item', itemKey: ItemId.pokeball.name, claimed: true);
  }

  /// Risposta dell'approvatore alla cattura: il turno si risolve con la cattura già decisa ([success]).
  static Future<void> resolveCatch({required String battleId, required String playerKey, required bool success}) async {
    await battleRef(battleId).update({'catchPending': FieldValue.delete(), '$playerKey.catch_ok': success});
    await chooseAction(battleId: battleId, playerKey: playerKey, action: 'item', itemKey: ItemId.pokeball.name, claimed: true);
  }

  /// Compatibilità: Pozione di cura.
  static Future<void> usePotion({required String battleId, required String playerKey, required String uid}) =>
      useBattleItem(battleId: battleId, playerKey: playerKey, uid: uid, item: ItemId.pozione);

  /// Oggetti da dichiarare prima del primo turno -> campo sul combattente.
  static const _prefight = {
    ItemId.caramella: 'candy',
  };

  static Future<void> declarePrefight({
    required String battleId,
    required String playerKey,
    required String uid,
    required ItemId item,
  }) async {
    await PauseService.checkUser(uid);
    final field = _prefight[item];
    if (field == null) throw Exception('Questo strumento non si dichiara');
    final ref = battleRef(battleId);
    final d = (await ref.get()).data();
    if (d == null) throw Exception('Battaglia non trovata');
    if ((d['turn_number'] as num? ?? 0) > 0 || (d['status'] != 'pending' && d['status'] != 'in_progress')) {
      throw Exception('${itemDef(item).name}: va dichiarato prima dello scontro');
    }
    if ((d[playerKey] as Map?)?[field] == true) throw Exception('${itemDef(item).name} già attivo');
    if (!await TournamentService.consumeInBattle(battleId, playerKey, uid, item)) await ItemService.consume(uid, item);
    await ref.update({'$playerKey.$field': true});
  }

  /// Cristallo del potere: va dichiarata prima del primo turno; +[kCandyBonus] ai tiri del giocatore.
  static Future<void> declareCandy({required String battleId, required String playerKey, required String uid}) async {
    await PauseService.checkUser(uid);
    final ref = battleRef(battleId);
    final snap = await ref.get();
    final d = snap.data();
    if (d == null) throw Exception('Battaglia non trovata');
    if ((d['turn_number'] as num? ?? 0) > 0 || (d['status'] != 'pending' && d['status'] != 'in_progress')) {
      throw Exception('Il Cristallo del potere va dichiarato prima dello scontro');
    }
    if ((d[playerKey] as Map?)?['candy'] == true) throw Exception('Cristallo del potere già attivo');
    if (!await TournamentService.consumeInBattle(battleId, playerKey, uid, ItemId.caramella)) {
      await ItemService.consume(uid, ItemId.caramella);
    }
    await ref.update({'$playerKey.candy': true});
  }

  /// Cristallo di fumo: la battaglia termina all'istante; direzione casuale e
  /// blocco temporaneo dello scontro tra le due squadre. Restituisce la direzione.
  static Future<String> flee({required String battleId, required String playerKey}) async {
    await PauseService.checkUser('${((await battleRef(battleId).get()).data()?[playerKey] as Map?)?['uid']}');
    const dirs = ['nord', 'nord-est', 'est', 'sud-est', 'sud', 'sud-ovest', 'ovest', 'nord-ovest'];
    final dir = dirs[_rnd.nextInt(dirs.length)];
    final ref = battleRef(battleId);
    final fighters = <Map>[];
    await _db.runTransaction<void>((tx) async {
      final b = (await tx.get(ref)).data();
      if (b == null || b['status'] != 'in_progress') throw Exception('La battaglia non è in corso');
      if (b['tournament'] == true) throw Exception('Nel Torneo non si fugge');
      final me = Map<String, dynamic>.from(b[playerKey] as Map);
      final opp = Map<String, dynamic>.from(b[playerKey == 'playerA' ? 'playerB' : 'playerA'] as Map);
      fighters
        ..clear()
        ..addAll([me, opp]);
      final meRef = ItemService.userRef(me['uid'] as String);
      final oppRef = ItemService.userRef(opp['uid'] as String);
      final inv = ItemService.readInventory((await tx.get(meRef)).data());
      if ((inv['repellente'] ?? 0) <= 0) throw Exception('Non hai Cristalli di fumo');
      inv['repellente'] = inv['repellente']! - 1;
      final until = ItemService.fleeUntil();
      final oppIsNpc = (opp['uid'] as String).startsWith('gym:');
      tx.set(
          meRef,
          {
            'inventory': inv,
            if (!oppIsNpc) 'fleeBlocks': {opp['uid']: until}
          },
          SetOptions(merge: true));
      if (!oppIsNpc) {
        tx.set(
            oppRef,
            {
              'fleeBlocks': {me['uid']: until}
            },
            SetOptions(merge: true));
      }
      tx.update(ref, {
        'status': 'fled',
        'fledBy': me['uid'],
        'fleeDirection': dir,
        'processing': FieldValue.delete(),
        'last_turn_log': '${me['pokemon_name']} usa il Cristallo di fumo! La battaglia termina: allontanatevi verso $dir.',
      });
    });
    // anche fuggendo si resta con i PS che si avevano
    for (final p in fighters) {
      await _saveHp(p);
    }
    await _fightOver(battleId, (await ref.get()).data());
    return dir;
  }

  // ------------------------------------------------------------ regole

  /// I tipi dell'avversario ([opp]) a cui [me] è debole: le sue mosse di quei tipi fanno più male (non se sei anche
  /// resistente: si annullano). Per il messaggio a inizio lotta.
  static List<String> weakAgainst(Map me, Map opp) {
    final weak = _lowerList(me['debolezze']), res = _lowerList(me['resistenze']);
    return {
      for (final t in [opp['type'], opp['type2']])
        if (weak.contains('${t ?? ''}'.trim().toLowerCase()) && !res.contains('${t ?? ''}'.trim().toLowerCase())) '$t'.trim(),
    }.toList();
  }

  /// Bonus o malus al danno per il tipo della mossa rispetto a chi la usa ([p]: combattente). I capipalestra e i
  /// selvatici ("gym:") non lo hanno.
  static int ownTypeModifier(Map p, String moveType) => p['uid'] == null || '${p['uid']}'.startsWith('gym:')
      ? 0
      : moveTypeModifier('${p['type'] ?? ''}', _lowerList(p['debolezze']), moveType, second: '${p['type2'] ?? ''}');

  /// Tiro d20 + categoria + modificatore elementale + eventuale stato alterato.
  static AttackRoll rollAttack({
    required String? altEffect,
    required double altPerc,
    required String? targetStat,
    required int atk,
    required int atkSpec,
    required int dmg,
    required List<String> targetWeak,
    required String moveType,
    required String action,
    required List<String> targetRes,
    int defense = kNeutralDefense, // Costituzione contro le mosse fisiche, Scudo magico contro quelle magiche
    int diceBonus = 0,
    int? forcedRaw, // dado già tirato (Quadrifoglio: tirato prima del turno, eventualmente ritirato)
    Random? rnd,
  }) {
    final r = rnd ?? _rnd;
    final rawDice = forcedRaw ?? r.nextInt(20) + 1;
    final dice = rawDice + diceBonus; // il bonus sposta il tiro verso le categorie più forti
    final stat = (action == 'attack' ? atk : atkSpec) * 0.3;
    // la difesa alza le soglie (colpi più deboli) sopra 6 e le abbassa sotto; con 6 sono quelle di sempre
    final guard = ((defense <= 0 ? kNeutralDefense : defense) - kNeutralDefense) * kDefenseWeight;
    final tWeak = (9 - stat + guard).clamp(2, 12).toDouble();
    final tMed = (14 - stat + guard).clamp(5, 17).toDouble();
    final tStrong = (18 - stat + guard).clamp(10, 19).toDouble();

    String category;
    int idx;
    var bonus = 0;
    var unblockable = false;
    if (rawDice == 1) {
      category = 'Nullo'; // un 1 naturale resta Nullo anche con il Cristallo del potere
      idx = 0;
    } else if (dice <= tWeak) {
      category = 'Debole';
      idx = 1;
    } else if (dice <= tMed) {
      category = 'Medio';
      idx = 2;
      bonus = kMediumBonus;
    } else if (dice <= tStrong) {
      category = 'Forte';
      idx = 3;
      bonus = kStrongBonus;
    } else {
      category = 'Forte e Imbloccabile';
      idx = 4;
      bonus = kStrongBonus;
      unblockable = true;
    }

    // Effetto alterato
    Map<String, dynamic>? status;
    var triggered = false;
    if (altEffect != null && altPerc > 0) {
      triggered = r.nextDouble() <= altPerc;
      if (triggered) {
        final e = altEffect.toLowerCase();
        if (e == 'danno' || e == 'dot') {
          status = {
            'type': 'dot',
            'damage_per_turn': dotDamage(dmg),
            'remaining_turns': 2,
          };
        } else if (e == 'rallentamento' || e == 'slow') {
          status = {'type': 'slow', 'remaining_turns': kStatusTurns, 'fresh': true};
        } else if (e == 'debuff') {
          status = {
            'type': 'debuff',
            'stat': targetStat ?? 'Atk',
            'value': kDebuffValue,
            'remaining_turns': kStatusTurns,
            'fresh': true,
          };
        }
      }
    }

    // Modificatore elementale: debolezza = +categoria, resistenza = -categoria
    final t = moveType.trim().toLowerCase();
    var elem = targetWeak.contains(t) ? idx : 0;
    if (targetRes.contains(t)) elem -= idx;

    return AttackRoll(dice, category, bonus, elem, unblockable, triggered, status, rawDice);
  }

  /// Lotta finita (vinta, persa o con la fuga): al tavolo chi lottava torna a contare per il cambio di fase.
  static Future<void> _fightOver(String battleId, Map<String, dynamic>? data) async {
    if (data == null) return;
    final uids = [
      for (final k in ['playerA', 'playerB'])
        if ((data[k] as Map?)?['uid'] is String) '${(data[k] as Map)['uid']}',
    ];
    final real = [
      for (final u in uids)
        if (!u.startsWith('gym:')) u
    ];
    if (real.isEmpty) return;
    final party = data['party'] as String? ?? await PartyService.actualParty(real.first);
    await TableService.setFighting(party, real, null);
    // risonanza: il totalizzatore paga (senza vincitore, cioè Cristallo di fumo o pareggio, rimborsa tutti)
    if (party != null) await ResonanceService.settle(party, battleId, data['winnerUid'] as String?);
    if (party != null) await NoiseService.endBattle(party, battleId); // il segno ⚔ sulla mappa si spegne
    if (data['cancelled'] == true) return; // annullata: nessun segno
    // al tavolo una lotta lascia una traccia (anche con la Piuma del silenzio o Svanire): forte quanto l'attacco più
    // forte lanciato, visibile almeno un giorno. Contro un altro giocatore si legge anche contro chi.
    if (!kTableMode || party == null || kOpenPositions) return; // posizioni visibili: né segni né tracce
    // segni nel settore (segni-settore.md): dove, quando, chi, i tipi e il rumore della lotta finita
    try {
      final pos = (await ItemService.userRef(real.first).get()).data()?['pos'] as Map?;
      if (pos != null) {
        await PartyService.party(party).collection('battleMarks').doc(battleId).set({
          'zone': pos['zone'],
          'sector': _i(pos['sector']),
          'round': TableClock.round,
          'uids': real,
          'types': [
            for (final k in ['playerA', 'playerB'])
              for (final f in ['type', 'type2'])
                if ((data[k] as Map?)?[f] case final String t when t.isNotEmpty) t,
          ],
          'noise': max(1, _i(data['noise'])),
        });
      }
    } catch (e) {
      debugPrint('segno della lotta: $e');
    }
    final strength = fightTraceStrength(_i(data['maxAtkCat']));
    for (final u in real) {
      final pos = (await ItemService.userRef(u).get()).data()?['pos'] as Map?;
      if (pos == null) continue;
      final other = real.firstWhere((x) => x != u, orElse: () => '');
      await ItemService.addTrace(
          party,
          u,
          {
            'kind': 'fight',
            'zone': pos['zone'],
            'sector': pos['sector'],
            'strength': strength,
            'minRounds': kFightTraceMinRounds,
            if (other.isNotEmpty) 'vs': other,
          },
          force: true);
    }
  }

  /// Il client che vede entrambi i giocatori pronti prova a risolvere il turno.
  /// Una transazione assicura che un solo client lo elabori.
  /// Un blocco "processing" più vecchio di così è rimasto appeso (chi lo aveva preso si è chiuso): si può riprendere.
  static const Duration kStaleProcessing = Duration(seconds: 20);

  /// Risolve il turno quando tutti e due sono pronti. Restituisce false se non c'è riuscito (chi chiama riprova):
  /// prima la lotta poteva restare ferma per sempre se il primo tentativo falliva.
  static Future<bool> processTurn(String battleId, {int attempt = 0}) async {
    final ref = battleRef(battleId);
    bool skip;
    try {
      skip = await _db.runTransaction<bool>((tx) async {
        final d = (await tx.get(ref)).data() ?? {};
        if (d['status'] != 'in_progress') return true;
        if (d['processing'] == true) {
          final at = d['processingAt'];
          final stale = at is Timestamp && DateTime.now().difference(at.toDate()) > kStaleProcessing;
          if (!stale) return true;
        }
        final a = d['playerA'] as Map?;
        final b = d['playerB'] as Map?;
        final ready = a != null && a['turn_ready'] == true && b != null && b['turn_ready'] == true;
        if (!ready) return true;
        // Quadrifoglio: si aspetta che chi ha tirato sotto il 10 decida se ritirare
        if (a['cloverAsk'] != null || b['cloverAsk'] != null) return true;
        tx.update(ref, {'processing': true, 'processingAt': Timestamp.now()});
        return false;
      });
    } catch (e) {
      debugPrint('processBattleTurn: transaction lock fallita ($attempt): $e');
      if (attempt >= 3) return false;
      await Future<void>.delayed(Duration(milliseconds: 400 * (attempt + 1)));
      return processTurn(battleId, attempt: attempt + 1);
    }
    if (skip) return true;

    final Map<String, dynamic> data;
    final ({Map<String, dynamic> updates, String status, String? winnerUid}) result;
    try {
      data = (await ref.get()).data()!;
      result = computeTurn(data);
      await ref.update(result.updates);
    } catch (e) {
      // il turno non è stato scritto: si libera il blocco così si può riprovare
      debugPrint('processBattleTurn: turno non risolto: $e');
      await ref.update({'processing': false}).catchError((_) {});
      return false;
    }
    // Torneo: il risultato va sul tabellone e basta (niente premi, sconfitte, PE, tracce, rumore o scommesse)
    if (data['tournament'] == true) {
      if (result.status != 'in_progress') await TournamentService.recordBattle('${data['party']}', battleId);
      return true;
    }
    // rumore: se è salito, i giocatori vicini possono sentire la lotta (al tavolo, rumore-lotte.md)
    if (kTableMode && _i(result.updates['noise']) > _i(data['noise'])) {
      try {
        await NoiseService.notify(battleId, {...data, ...result.updates});
      } catch (e) {
        debugPrint('rumore della lotta: $e');
      }
    }
    // fine del primo turno: le scommesse sulla lavagna della Gilda si chiudono
    if (_i(data['turn_number']) == 0) {
      final a = (data['playerA'] as Map?)?['uid'] as String?;
      final rParty = data['party'] as String? ?? (a == null ? null : await PartyService.actualParty(a));
      if (rParty != null) await ResonanceService.close(rParty, battleId);
    }

    // Fine scontro: i PS finali restano al Pokémon (non si ricaricano).
    if (result.status != 'in_progress') {
      for (final k in ['playerA', 'playerB']) {
        final p = data[k] as Map?;
        if (p == null) continue;
        final st = result.updates['$k.stato'];
        await _saveHp({
          ...p,
          'current_hp': result.updates['$k.current_hp'],
          'current_energies': result.updates['$k.current_energies'],
          'stato': st is Map ? st : null,
        });
      }
    }

    if (result.status != 'in_progress') {
      await _fightOver(battleId, {
        ...data,
        'maxAtkCat': result.updates['maxAtkCat'],
        'winnerUid': result.winnerUid,
        if (result.updates['noise'] != null) 'noise': result.updates['noise'],
      });
    }

    // Sconfitta: il Pokémon perdente è esausto per qualche minuto (al tavolo: rifugio e una fase da fermo).
    final loserKey = result.status == 'playerA_win' ? 'playerB' : (result.status == 'playerB_win' ? 'playerA' : null);
    if (loserKey != null) {
      final loser = data[loserKey] as Map?;
      final loserUid = loser?['uid'] as String?;
      if (loserUid != null && !loserUid.startsWith('gym:')) {
        // pilot-2.md 6.4: al tavolo perdere contro un giocatore non manda in fase da fermo, solo al rifugio con metà PS
        // (in solitario perdere contro un rivale NPC vale come in PvP)
        final pvpLight = kTableMode && (data['npc'] != true || data['rival'] != null);
        final tenacity = _has(loser!, Ab.tenacia) || pvpLight;
        if (tenacity) {
          // Tenacia: niente recupero, riparte subito con metà PS
          await _db.collection('Users').doc(loserUid).collection('Pokemon').doc('${loser['pokemon_doc_id']}').set(
              {'currentHp': _i(loser['max_hp'], kBaseHpFallback) ~/ 2, 'currentStatus': FieldValue.delete()},
              SetOptions(merge: true));
          await ref.update({
            'last_turn_log': '${result.updates['last_turn_log']}\n'
                '${pvpLight ? '${loser['pokemon_name']} torna al rifugio con metà PS' : 'Tenacia: ${loser['pokemon_name']} si rialza con metà PS!'}'
          });
        }
        final party =
            kTableMode && !kTableTurns ? (data['party'] as String? ?? await PartyService.actualParty(loserUid)) : null;
        if (party != null) {
          // tavolo: sconfitta = rifugio della zona e una fase da fermo (Tenacia: niente fase da fermo)
          await _db
              .collection('Users')
              .doc(loserUid)
              .collection('Pokemon')
              .doc('${loser['pokemon_doc_id']}')
              .set({'currentStatus': FieldValue.delete()}, SetOptions(merge: true));
          final txt = await TableService.onDefeat(party, loserUid, tenacity: tenacity, pvp: pvpLight);
          await ref.update({'defeatText': txt, 'defeatFor': loserUid});
        } else if (!tenacity) {
          await ItemService.setKo(loserUid);
        }
      }
    }

    var pvpXp = kXpPvpAgain; // PE di chi vince in PvP (vedi pvpWinXp)
    var gymFirst = false; // prima vittoria su questo capopalestra in questa partita
    if (result.winnerUid != null) {
      if (data['npc'] != true && !result.winnerUid!.startsWith('gym:')) {
        // Vittoria PvP: monete e, a volte, uno strumento.
        final drop = _rnd.nextDouble() < kPvpDropChance ? [ItemService.randomDrop(rnd: _rnd)] : <ItemId>[];
        final loserUid = loserKey == null ? null : (data[loserKey] as Map?)?['uid'] as String?;
        // Consiglio della Gilda, Arena: monete in più a chi batte un altro giocatore nella regione scelta
        var arena = 0;
        final bParty = data['party'] as String?;
        if (kTableMode && bParty != null && loserUid != null && !loserUid.startsWith('gym:')) {
          final e = councilEffect((await TableService.stateRef(bParty).get()).data());
          final wz = ((await ItemService.userRef(result.winnerUid!).get()).data()?['pos'] as Map?)?['zone'];
          if (e?['key'] == Council.arena && wz != null && wz == e?['zone']) arena = kCouncilArenaCoins;
        }
        var txt = await ItemService.grant(result.winnerUid!,
            coins: kCoinsPvpWin + arena,
            items: await ItemService.luckyDrops(result.winnerUid!, drop, rnd: _rnd)); // Fortuna
        // Magnate: chi vince prende anche il 25% delle monete dell'avversario (per difetto, al massimo 5)
        if (loserUid != null && !loserUid.startsWith('gym:')) {
          final taken = await ItemService.takeCoins(
              from: loserUid,
              to: result.winnerUid!,
              amount: (ItemService.coinsOf((await ItemService.userRef(loserUid).get()).data()) * kPvpCoinShare)
                  .floor()
                  .clamp(0, kPvpCoinMax));
          if (taken > 0) txt = '$txt · +$taken 🪙 prese a $loserUid';
        }
        final cParty = data['party'] as String? ?? await PartyService.actualParty(result.winnerUid!);
        // Anima Zenit: 25% se hai battuto un giocatore di livello più alto
        if (loserUid != null && !loserUid.startsWith('gym:')) {
          final higher =
              await ProgressService.levelOfUser(loserUid) > await ProgressService.levelOfUser(result.winnerUid!);
          final anima = higher ? await ItemService.tryAnima(result.winnerUid!, kAnimaPvpChance, rnd: _rnd) : null;
          if (anima != null) txt = '$txt · $anima';
        }
        await ref.update({'rewardText': txt, 'rewardFor': result.winnerUid});
        // Il più temuto: i giocatori diversi battuti in PvP (lo stesso conta una volta sola)
        if (loserUid != null && !loserUid.startsWith('gym:')) {
          // PE: 3 se non l'avevi mai battuto (e non è di livello più basso), altrimenti 1; +1 se ha un livello più alto
          final wu = (await ItemService.userRef(result.winnerUid!).get()).data();
          pvpXp = pvpWinXp(
            beatenBefore: ((wu?['pvpBeaten'] as List?) ?? const []).contains(loserUid),
            myLevel: (wu?['gameLevel'] as num?)?.toInt() ?? 1,
            oppLevel: await ProgressService.levelOfUser(loserUid),
          );
          await _db.collection('Users').doc(result.winnerUid!).set({
            'pvpBeaten': FieldValue.arrayUnion([loserUid]),
          }, SetOptions(merge: true));
          if (cParty != null) {
            // titoli: vincere in PvP svela un titolo dell'avversario
            final seen = await TitleService.revealOnPvp(cParty, result.winnerUid!, loserUid);
            if (seen != null) await ref.update({'rewardText': '$txt · Hai scoperto un titolo di $loserUid: $seen'});
            await VictoryService.check(cParty, result.winnerUid!);
          }
        }
      }
      if (data['npc'] == true && data['rival'] != null) {
        // rivale NPC (solitario): come una vittoria in PvP; se perde va al rifugio per una fase
        final rParty = data['party'] as String? ?? await PartyService.actualParty(result.winnerUid!);
        final name = '${data['rival']}';
        // Gazzetta: le lotte con i rivali non hanno scommesse, vanno in cronaca da qui
        final human = [
          for (final k in ['playerA', 'playerB'])
            if (!'${(data[k] as Map?)?['uid'] ?? 'gym:'}'.startsWith('gym:')) '${(data[k] as Map)['uid']}'
        ].firstOrNull ?? '';
        if (rParty != null && human.isNotEmpty) {
          final won = !result.winnerUid!.startsWith('gym:');
          await GazetteService.logFight(rParty, winner: won ? human : 'il rivale $name', loser: won ? 'il rivale $name' : human);
        }
        if (!result.winnerUid!.startsWith('gym:')) {
          final drop = _rnd.nextDouble() < kPvpDropChance ? [ItemService.randomDrop(rnd: _rnd)] : <ItemId>[];
          final txt = await ItemService.grant(result.winnerUid!,
              coins: kCoinsPvpWin, items: await ItemService.luckyDrops(result.winnerUid!, drop, rnd: _rnd));
          final wu = (await ItemService.userRef(result.winnerUid!).get()).data();
          pvpXp = pvpWinXp(
            beatenBefore: ((wu?['pvpBeaten'] as List?) ?? const []).contains(name),
            myLevel: (wu?['gameLevel'] as num?)?.toInt() ?? 1,
            oppLevel: _i(data['rivalLevel'], 1),
          );
          // Duellante e missione "Trova e sconfiggi": il rivale conta come un giocatore battuto
          await _db.collection('Users').doc(result.winnerUid!).set({
            'pvpBeaten': FieldValue.arrayUnion([name]),
          }, SetOptions(merge: true));
          await ref.update({'rewardText': '$txt · $name torna al rifugio a curarsi', 'rewardFor': result.winnerUid});
          if (rParty != null) {
            await RivalService.onDefeated(rParty, name);
            await VictoryService.check(rParty, result.winnerUid!);
          }
        }
      } else if (data['npc'] == true) {
        if (data['wild'] == true) {
          // Pokémon selvatico (settore selvaggio): monete e, a volte, uno strumento. Niente badge.
          if (!result.winnerUid!.startsWith('gym:')) {
            final captured = result.updates['captured'] == true;
            var txt = '';
            // Nido: dopo ogni lotta vinta con un selvatico (abbattuto o catturato) raccogli uno strumento al 50%
            final nest = (await AbilityService.passives(result.winnerUid!)).contains(Ab.nido);
            final nestTxt = nest && _rnd.nextDouble() < kNestDropChance
                ? 'Nido: ${await ItemService.grant(result.winnerUid!, items: await ItemService.luckyDrops(result.winnerUid!, [
                      ItemService.randomDrop(rnd: _rnd)
                    ], rnd: _rnd))}'
                : '';
            if (!captured) {
              // abbattuto: niente monete né strumenti (solo i PE, sotto; con Nido il 50% di uno strumento)
              txt = nestTxt;
            } else {
              txt = [await ItemService.grant(result.winnerUid!, coins: kCoinsWild), if (nestTxt.isNotEmpty) nestTxt]
                  .join(' · ');
            }
            if (captured) {
              // Maestro Pokémon: una cattura per zona
              final wildName = '${(data[loserKey] as Map?)?['pokemon_name'] ?? 'Pokémon'}';
              final zone = data['zone'] as String?;
              if (zone != null) {
                await _db.collection('Users').doc(result.winnerUid!).set({
                  'catches': {zone: wildName},
                }, SetOptions(merge: true));
              }
              // catture della partita (solo al tavolo)
              if (kTableMode) {
                // Domatore: le famiglie catturate
                if (data['family'] is String) {
                  await _db.collection('Users').doc(result.winnerUid!).set({
                    'catchFamilies': FieldValue.arrayUnion([data['family']]),
                  }, SetOptions(merge: true));
                }
              }
              // abilità dalla cattura (pilot-2.md 2): un'attiva a caso della sua famiglia
              final fam = data['family'] as String? ?? familyOfType(data['wildType'] as String?)?.key;
              final got = kTableMode ? await AbilityService.grantCatchAbility(result.winnerUid!, fam) : null;
              if (kTableMode) {
                await CompanionService.record(result.winnerUid!,
                    name: wildName,
                    type: data['wildType'] as String?,
                    family: data['family'] as String?,
                    zone: zone,
                    ability: got);
              }
              final gotDef = got == null ? null : abilityDef(got);
              txt = gotDef == null
                  ? 'Hai catturato $wildName! · $txt'
                  : 'Hai catturato $wildName! Ti offre ${gotDef.name}: ${gotDef.text} '
                      'Nella scheda Abilità della tab Tavolo scegli se tenerla (ne tieni una sola) o scartarla. · $txt';
              final vParty = data['party'] as String? ?? await PartyService.actualParty(result.winnerUid!);
              if (vParty != null) await VictoryService.check(vParty, result.winnerUid!);
            }
            await ref.update({'rewardText': txt, 'rewardFor': result.winnerUid});
          }
          // incontro finito: l'eventuale allenatore che si era nascosto nel settore (distrazione)
          final wildParty = data['party'] as String?;
          if (wildParty != null) {
            for (final k in ['playerA', 'playerB']) {
              final u = (data[k] as Map?)?['uid'] as String?;
              if (u != null && !u.startsWith('gym:')) await TableService.trainerSeenNotice(wildParty, u);
            }
          }
        } else if (data['legendary'] == true) {
          // Leggendario: ricompensa al primo che lo batte.
          if (!result.winnerUid!.startsWith('gym:')) {
            final txt = await TableService.rewardLegendary(
                data['party'] as String, data['eventId'] as String, result.winnerUid!);
            if (txt != null) await ref.update({'rewardText': txt, 'rewardFor': result.winnerUid});
            // Cacciatore di leggende
            await _db
                .collection('Users')
                .doc(result.winnerUid!)
                .set({'legendaryBeaten': true}, SetOptions(merge: true));
            final lParty = data['party'] as String? ?? await PartyService.actualParty(result.winnerUid!);
            if (lParty != null) await VictoryService.check(lParty, result.winnerUid!);
          }
        } else if (data['personalLegendary'] == true) {
          // il tuo leggendario: chi lo batte vince la partita (via della Cattura, non si cattura)
          if (!result.winnerUid!.startsWith('gym:')) {
            await ref.update({
              'rewardText': 'Hai battuto il tuo leggendario: sei un Maestro Pokémon!',
              'rewardFor': result.winnerUid
            });
            final vParty = data['party'] as String? ?? await PartyService.actualParty(result.winnerUid!);
            if (vParty != null) await VictoryService.endGame(vParty, winner: result.winnerUid, way: Way.cattura);
          }
        } else if (data['champion'] == true) {
          // il Campione alla Gilda: chi lo batte vince la partita (via delle Palestre)
          if (!result.winnerUid!.startsWith('gym:')) {
            await ref
                .update({'rewardText': 'Hai battuto il Campione: sei il Campione!', 'rewardFor': result.winnerUid});
            final vParty = data['party'] as String? ?? await PartyService.actualParty(result.winnerUid!);
            if (vParty != null) await VictoryService.endGame(vParty, winner: result.winnerUid, way: Way.palestre);
          }
        } else if (!result.winnerUid!.startsWith('gym:')) {
          // Vittoria contro un capopalestra: badge (solo la prima volta).
          final isNew = await GymService.awardBadge(
            result.winnerUid!,
            data['gymId'] as String,
            data['gymName'] as String,
            data['gymType'] as String,
          );
          final parts = <String>[];
          if (isNew) {
            // la Pergamena al posto dello strumento a caso (se ne hai già una, strumento a caso come prima)
            final winner = (await ItemService.userRef(result.winnerUid!).get()).data();
            parts.add(await ItemService.grant(result.winnerUid!,
                coins: kCoinsGymWin,
                // Fortuna vale per lo strumento a caso, mai per la Pergamena
                items: await ItemService.luckyDrops(result.winnerUid!, [ItemService.gymPrize(winner, rnd: _rnd)],
                    rnd: _rnd)));
          }
          // Sangue antico: +2 monete a ogni vittoria su un capopalestra
          final winnerKey = (data['playerA'] as Map?)?['uid'] == result.winnerUid ? 'playerA' : 'playerB';
          if (_has(data[winnerKey] as Map? ?? const {}, Ab.sangueAntico)) {
            parts.add(await ItemService.grant(result.winnerUid!, coins: kAncientBloodCoins));
          }
          // medaglia della partita in corso (le abilità ora si sbloccano salendo di livello)
          gymFirst = await GymService.awardGameBadge(result.winnerUid!, data['gymId'] as String);
          if (gymFirst) {
            // vie della vittoria: con abbastanza medaglie si sblocca il Campione (avviso a tutti)
            final vParty = data['party'] as String? ?? await PartyService.actualParty(result.winnerUid!);
            if (vParty != null) await VictoryService.check(vParty, result.winnerUid!);
          }
          if (parts.isNotEmpty) {
            await ref.update({
              if (isNew) 'badgeEarned': data['gymName'],
              'rewardText': parts.join(' · '),
              'rewardFor': result.winnerUid,
            });
          }
        }
      }
    }

    // Punti esperienza (esperienza-livelli.md): a chi vince e a chi perde, contro chiunque. La fuga non passa di qui.
    final xp = <String, String>{};
    Future<void> give(String? uid, int pe) async {
      if (uid == null || uid.startsWith('gym:')) return;
      final t = await ProgressService.addXpWhole(uid, pe);
      if (t != null) xp[uid] = t;
    }

    if (result.status == 'draw') {
      for (final k in ['playerA', 'playerB']) {
        await give((data[k] as Map?)?['uid'] as String?, kXpDefeat);
      }
    } else if (loserKey != null) {
      await give((data[loserKey] as Map?)?['uid'] as String?, kXpDefeat);
      final pe = data['npc'] != true || data['rival'] != null
          ? pvpXp
          : data['wild'] == true
              ? kXpWild
              : (data['legendary'] == true || data['personalLegendary'] == true || data['champion'] == true)
                  ? kXpLegend
                  : (gymFirst ? kXpGymFirst : kXpGymAgain);
      await give(result.winnerUid, pe);
    }
    if (xp.isNotEmpty) await ref.update({'xpText': xp});
    return true;
  }

  /// Funzione pura: dato lo stato della battaglia calcola gli aggiornamenti.
  static ({Map<String, dynamic> updates, String? winnerUid, String status}) computeTurn(Map<String, dynamic> data,
      {Random? rnd}) {
    final a = _copy(data['playerA']);
    final b = _copy(data['playerB']);
    final log = StringBuffer('Turno ${_i(data['turn_number']) + 1}:\n');
    final updates = <String, dynamic>{};
    final tour = data['tournament'] == true;

    // distanza all'inizio del turno (pilot-2.md 1.4)
    final dist = battleDistance(data);

    // Rallentato: la Schiva non si può usare (scelta arrivata da uno schermo non aggiornato): vale come Difesa
    for (final p in [a, b]) {
      if (p['last_action'] == 'dodge' && isSlowed(p)) {
        p['last_action'] = 'defense';
        p.remove('dodge_move');
        log.write('${p['pokemon_name']} è rallentato e non può schivare: si difende.\n');
      }
    }

    // Schiva: recupera sempre 1 energia
    for (final p in [a, b]) {
      if (p['last_action'] == 'dodge') {
        p['current_energies'] = min(_i(p['max_energies']), _i(p['current_energies']) + kDodgeEnergy);
      }
    }

    // Difesa: recupera 3 energie
    for (final p in [a, b]) {
      if (p['last_action'] == 'defense') {
        // Corazza: Difesa dà +2 energie in più
        p['current_energies'] =
            min(_i(p['max_energies']), _i(p['current_energies']) + 3 + (_has(p, Ab.corazza) ? kArmorDefenseEnergy : 0));
      }
    }

    // Strumenti: usano il turno (prima che arrivino i danni)
    for (final p in [a, b]) {
      if (p['last_action'] != 'item') continue;
      final name = p['pokemon_name'];
      switch (p['last_item']) {
        case 'pokeball':
          // cattura: solo selvatici, d20 ≥ PS attuali del selvatico (catchCd)
          final wildOpp = identical(p, a) ? b : a;
          // al tavolo il dado l'ha tirato il giocatore e un altro l'ha approvato (catch_ok); dal vivo lo tira la app
          final table = p['catch_ok'] is bool;
          final roll = table ? 0 : (rnd ?? _rnd).nextInt(20) + 1;
          final hit = table ? p['catch_ok'] == true : roll >= catchCd(wildOpp);
          p.remove('catch_ok');
          final dice = table ? 'dado al tavolo, serviva ${catchCd(wildOpp)}' : 'dado $roll, serviva ${catchCd(wildOpp)}';
          if (data['wild'] == true &&
              _i(wildOpp['current_hp']) > 0 &&
              hit) {
            p['captured'] = true;
            log.write('$name lancia un Prisma ($dice)... ${wildOpp['pokemon_name']} è catturato!\n');
          } else {
            log.write('$name lancia un Prisma ($dice)... ${wildOpp['pokemon_name']} si libera!\n');
          }
        case 'superPozione':
          final healedS = max(0, min(kSuperPotionHeal, _i(p['max_hp']) - _i(p['current_hp'])));
          p['current_hp'] = _i(p['current_hp']) + healedS;
          log.write('$name usa una Pozione di cura maggiore e recupera $healedS PS.\n');
        case 'elisir':
          final gained = max(0, min(kEnergyElixir, _i(p['max_energies']) - _i(p['current_energies'])));
          p['current_energies'] = _i(p['current_energies']) + gained;
          log.write('$name usa un Cristallo dell’energia e recupera $gained energie.\n');
        case 'antidoto':
          if (p['stato'] != null) {
            p.remove('stato');
            log.write('$name usa un Fiore purificante: gli status alterati sono rimossi.\n');
          } else {
            log.write('$name usa un Fiore purificante, ma non aveva status alterati.\n');
          }
        default: // pozione
          final healedP = max(0, min(kPotionHeal, _i(p['max_hp']) - _i(p['current_hp'])));
          p['current_hp'] = _i(p['current_hp']) + healedP;
          log.write('$name usa una Pozione di cura e recupera $healedP PS.\n');
      }
    }

    // Abilità usate in lotta: il turno se ne va come con uno strumento (l'attacco avversario prende pieno). Le cure e
    // l'Aura del drago arrivano subito; gli effetti "da ora" si aggiungono a fine turno, così valgono dal turno dopo.
    final lateMods = <(Map<String, dynamic>, String)>[];
    for (final p in [a, b]) {
      if (p['last_action'] != 'ability') continue;
      final key = '${p['last_ability']}';
      final opp = identical(p, a) ? b : a;
      final name = p['pokemon_name'];
      final abName = abilityDef(key)?.name ?? key;
      final why = inBattleAbilityBlock(key, p, pvp: isPvp(data));
      if (why != null) {
        log.write('$name prova a usare $abName, ma non può ($why).\n');
        continue;
      }
      p['abilities_used'] = [...((p['abilities_used'] as List?) ?? const []), key];
      int heal(int n) {
        final h = max(0, min(n, _i(p['max_hp']) - _i(p['current_hp'])));
        p['current_hp'] = _i(p['current_hp']) + h;
        return h;
      }

      switch (key) {
        case Ab.idratazione || Ab.benedizione:
          final h = heal(key == Ab.idratazione ? kHydrateHp : kBlessingHp);
          final cured = p.remove('stato') != null;
          log.write('$name usa $abName: +$h PS${cured ? ' e gli status alterati sono rimossi' : ''}.\n');
        case Ab.ibernazione:
          log.write('$name usa $abName: +${heal(tour ? kTourHibernateHp : kHibernateHp)} PS.\n');
        case Ab.sintesi:
          final h = heal(kSynthesisHp);
          if (tour) {
            log.write('$name usa $abName: +$h PS.\n'); // Torneo: solo la cura
            break;
          }
          final e = max(0, min(kSynthesisEnergy, _i(p['max_energies']) - _i(p['current_energies'])));
          p['current_energies'] = _i(p['current_energies']) + e;
          log.write('$name usa $abName: +$h PS e +$e energie.\n');
        case Ab.auraDrago:
          final lost = min(kDragonAuraMalus, _i(opp['current_energies']));
          opp['current_energies'] = _i(opp['current_energies']) - lost;
          log.write('$name usa $abName: ${opp['pokemon_name']} perde $lost energie.\n');
        default:
          lateMods.add((p, key));
          log.write('$name usa $abName: ${kInBattleAbilityText[key]}\n');
      }
    }

    final zoneBonus =
        (data['zoneBonus'] as Map?)?.map((k, v) => MapEntry(k.toString().toLowerCase(), (v as num).toInt())) ??
            <String, int>{};

    // categoria dell'attacco più forte lanciato in tutta la lotta (per la traccia lasciata sulla mappa)
    var maxCat = _i(data['maxAtkCat']);
    // rumore della lotta (rumore-lotte.md): da 1 a 3, sale e non scende; il tipo della mossa più rumorosa
    var noise = max(1, _i(data['noise']));
    var noiseType = '${data['noiseType'] ?? ''}';

    void attack(Map<String, dynamic> atk, Map<String, dynamic> def) {
      final action = atk['last_action'];
      if (action != 'attack' && action != 'attackSpec') return;
      final moveName = (atk['last_move_used'] ?? '').toString();
      final move = (atk['moveset_data'] as Map?)?[moveName] as Map?;
      final dmg = _i(move?['Dmg'], 1);
      final energy = _i(atk['current_energies']);
      // Boost (una volta per lotta, solo giocatori): paghi il doppio delle energie e il danno finale raddoppia
      var boost = atk['boost'] == true && atk['used_boost'] != true;
      if (boost && energy < energyCostForDmg(dmg) * kBoostCostFactor) {
        boost = false;
        log.write('${atk['pokemon_name']} non ha abbastanza energie per il boost: colpo normale.\n');
      }
      final cost = energyCostForDmg(dmg) * (boost ? kBoostCostFactor : 1);
      if (energy < cost) {
        log.write('${atk['pokemon_name']} non ha abbastanza energie!\n');
        return;
      }
      atk['current_energies'] = energy - cost;
      if (boost) atk['used_boost'] = true;
      // distanza: magia da Vicino −2; fisica da Lontano è una carica (−2, e porta la lotta a Vicino)
      final distMalus = distancePenalty(action as String, dist);
      if (action == 'attack' && dist == kFar) {
        atk['_charged'] = true;
        log.write('${atk['pokemon_name']} carica da lontano (−$distMalus al dado).\n');
      } else if (distMalus > 0) {
        log.write('${atk['pokemon_name']} usa la magia con l’avversario addosso (−$distMalus al dado).\n');
      }

      final roll = rollAttack(
        altEffect: move?['AltEffect'] as String?,
        altPerc: (move?['AltStatusPerc'] as num?)?.toDouble() ?? 0,
        targetStat: move?['targetStat'] as String?,
        atk: battleStat(atk, 'Atk'),
        atkSpec: battleStat(atk, 'AtkSpec'),
        defense: battleStat(def, action == 'attack' ? 'Def' : 'DefSpec'),
        dmg: dmg,
        targetWeak: _lowerList(def['debolezze']),
        moveType: (move?['MoveType'] ?? '').toString(),
        action: action,
        targetRes: _lowerList(def['resistenze']),
        diceBonus: -distMalus +
            (atk['candy'] == true ? kCandyBonus : 0) +
            (_i(data['turn_number']) == 0 ? _i(atk['firstTurnDice']) : 0) + // Imboscata: primo turno
            (_has(atk, Ab.danzaDrago) ? kDragonDanceDice : 0) + // Danza del drago
            _i(atk['eventDice']) + // capopalestra nel suo elemento (evento nella sua zona)
            ((data['legendary'] == true || data['champion'] == true) && _has(atk, Ab.sangueAntico)
                ? kAncientBloodDice
                : 0), // Sangue antico: leggendario e Campione
        forcedRaw: atk['preDice'] is num ? (atk['preDice'] as num).toInt() : null,
        rnd: rnd,
      );
      if (atk['cloverUsed'] is num) {
        log.write('🍀 Quadrifoglio: ${atk['pokemon_name']} ritira il dado (era ${atk['cloverUsed']}).\n');
      }
      final defAction = def['last_action'];
      // Riflessi: la prima Schiva riesce anche contro un attacco imbloccabile
      final reflexes = defAction == 'dodge' && _has(def, Ab.riflessi) && def['used_riflessi'] != true;
      if (reflexes) def['used_riflessi'] = true;
      final dodged = defAction == 'dodge' && (!roll.unblockable || reflexes);
      if (defAction == 'dodge' && !dodged) {
        def['_dodgeFailed'] = true; // la Schiva non riesce: la distanza non la sceglie lui
      }
      var category = roll.category, bonus = roll.bonus, elem = roll.elementalModifier;
      // Pugno di ferro: il primo attacco andato a segno conta almeno come Forte
      if (category != 'Nullo' &&
          !dodged &&
          _has(atk, Ab.pugnoDiFerro) &&
          atk['used_pugno'] != true &&
          (category == 'Debole' || category == 'Medio')) {
        atk['used_pugno'] = true;
        category = 'Forte';
        bonus = 3;
        if (elem != 0) elem = elem.sign * 3;
        log.write('Pugno di ferro: il colpo di ${atk['pokemon_name']} conta come Forte!\n');
      }
      maxCat = max(maxCat, switch (category) { 'Nullo' => 0, 'Debole' => 1, 'Medio' => 2, 'Forte' => 3, _ => 4 });
      var total = max(0, dmg + bonus + elem);
      if (category == 'Nullo') total = 0; // tiro 1 = attacco Nullo
      final moveType = (move?['MoveType'] ?? '').toString().trim().toLowerCase();
      final n = attackNoise(dmg, category);
      if (n > noise || noiseType.isEmpty) noiseType = moveType;
      noise = max(noise, n);
      // tipo della mossa (solo i giocatori): +1 se è del tuo tipo, −1 se è un tipo a cui sei debole (minimo 1)
      final typeMod = ownTypeModifier(atk, moveType);
      if (total > 0 && typeMod != 0) total = max(1, total + typeMod);
      final zb = zoneBonus[moveType] ?? 0;
      if (total > 0 && zb > 0) total += zb; // bonus di zona (evento attivo)
      final ardor = total > 0 && moveType == 'fuoco' && _has(atk, Ab.ardore);
      if (ardor) total += kArdorFireBonus; // Ardore
      if (boost && total > 0) total *= kBoostDamageFactor; // Boost: danno finale raddoppiato (la Difesa poi lo dimezza)

      log.write('${atk['pokemon_name']} lancia $moveName '
          '($category, Dado: ${roll.rawDice}${roll.dice != roll.rawDice ? '+${roll.dice - roll.rawDice}' : ''}).\n');
      if (typeMod > 0 && total > 0) log.write('Mossa del suo tipo: +$typeMod.\n');
      if (typeMod < 0 && total > 0) log.write('Mossa di un tipo a cui è debole: $typeMod.\n');
      if (zb > 0 && total > 0) log.write('Bonus di zona: +$zb.\n');
      if (ardor) log.write('Ardore: +$kArdorFireBonus al danno Fuoco.\n');
      if (boost) log.write(total > 0 ? 'BOOST! Il danno raddoppia.\n' : 'Boost sprecato: il colpo è Nullo.\n');
      if (elem > 0) {
        log.write('È super efficace! (+$elem)\n');
      } else if (elem < 0) {
        log.write('Non è molto efficace... ($elem)\n');
      }

      var landed = false;
      if (total == 0) {
        log.write("L'attacco è risultato Nullo!\n");
      } else if (dodged) {
        log.write(reflexes && roll.unblockable
            ? 'Riflessi! ${def['pokemon_name']} schiva anche l’attacco imbloccabile!\n'
            : '${def['pokemon_name']} schiva abilmente!\n');
      } else {
        landed = true;
        // Rinforzo: il primo colpo subito è dimezzato anche senza Difesa
        final reinforce = _has(def, Ab.rinforzo) && def['used_rinforzo'] != true;
        if (reinforce) def['used_rinforzo'] = true;
        if (defAction == 'defense' && !roll.unblockable) {
          final half = (total / 2).round();
          def['current_hp'] = _i(def['current_hp']) - half;
          log.write('${def['pokemon_name']} dimezza il danno a $half!\n');
        } else if (reinforce) {
          final half = (total / 2).round();
          def['current_hp'] = _i(def['current_hp']) - half;
          log.write('Rinforzo: ${def['pokemon_name']} dimezza il primo colpo a $half!\n');
        } else {
          def['current_hp'] = _i(def['current_hp']) - total;
          log.write(roll.unblockable ? 'È un attacco IMBLOCCABILE! Danno: $total.\n' : 'Danno inflitto: $total.\n');
        }
      }

      // chi sceglie Schiva evita sempre lo status (anche se l'attacco imbloccabile lo colpisce); un colpo Nullo non lo dà
      Map<String, dynamic>? status = roll.statusTriggered && category != 'Nullo' && defAction != 'dodge' && roll.status != null
          ? _copy(roll.status)
          : null;
      // Secrezione: il primo attacco a segno avvela sempre, qualunque sia la mossa
      if (landed && _has(atk, Ab.secrezione) && atk['used_secrezione'] != true) {
        atk['used_secrezione'] = true;
        status = {
          'type': 'dot',
          'damage_per_turn': dotDamage(dmg),
          'remaining_turns': 2
        };
        log.write('Secrezione: ${atk['pokemon_name']} avvelena il bersaglio!\n');
      }
      // Sangue caldo: il tuo Danno nel tempo dura 1 turno in più
      if (status != null && status['type'] == 'dot' && _has(atk, Ab.sangueCaldo)) {
        status['remaining_turns'] = _i(status['remaining_turns'], 2) + 1;
        status['total_turns'] = status['remaining_turns']; // per i blocchetti dei turni nella scheda
      }
      if (status != null) {
        var target = def;
        // Incanto: il primo status alterato che ricevi torna all'avversario
        if (_has(def, Ab.incanto) && def['used_incanto'] != true) {
          def['used_incanto'] = true;
          target = atk;
          log.write('Incanto: lo status torna a ${atk['pokemon_name']}!\n');
        }
        if (_immuneTo(target, '${status['type']}')) {
          log.write('${target['pokemon_name']} è immune a ${statusLabel(status).toLowerCase()}.\n');
        } else {
          final old = target['stato'];
          final same = old is Map &&
              old['fresh'] != true &&
              old['type'] == status['type'] &&
              (status['type'] == 'slow' || (status['type'] == 'debuff' && old['stat'] == status['stat']));
          if (same) {
            // lo stesso status già attivo: si rinnova la durata, senza un turno di sconto
            status.remove('fresh');
            if (status['type'] == 'debuff') status['value'] = kDebuffValue;
          }
          target['stato'] = status;
          final lost = status['type'] == 'debuff' ? ' (−${-kDebuffValue} ${kStatLabels[status['stat']] ?? status['stat']})' : '';
          log.write('${target['pokemon_name']} è ${statusLabel(status).toLowerCase()}$lost'
              '${same ? ' (di nuovo: la durata riparte)' : ''}.\n');
        }
      }
    }

    // cattura riuscita: il selvatico non agisce più e la lotta finisce
    final capturedBy = a['captured'] == true ? a : (b['captured'] == true ? b : null);
    if (capturedBy == null) {
      attack(a, b);
      attack(b, a);
    }

    // nuova distanza: la carica porta a Vicino; una Schiva riuscita (anche senza attacchi da evitare) fa scegliere a chi
    // la usa: Allontanati, Avvicinati o Resta. Se due Schive vogliono cose diverse, la distanza non cambia.
    var newDist = (a['_charged'] == true || b['_charged'] == true) ? kNear : dist;
    final wants = <String>{};
    for (final p in [a, b]) {
      if (capturedBy != null || p['last_action'] != 'dodge' || p['_dodgeFailed'] == true) continue;
      final m = '${p['dodge_move'] ?? 'stay'}';
      final w = m == 'away' ? kFar : (m == 'closer' ? kNear : dist);
      wants.add(w);
      if (m == 'away' && dist == kNear) log.write('${p['pokemon_name']} schiva e si allontana.\n');
      if (m == 'closer' && dist == kFar) log.write('${p['pokemon_name']} schiva e si avvicina.\n');
    }
    if (wants.length == 1) {
      newDist = wants.first;
    } else if (wants.length > 1) {
      newDist = dist;
    }
    if (newDist != dist) {
      log.write(newDist == kNear ? 'La lotta è ora in mischia (Vicino).\n' : 'Ora sono lontani (Lontano).\n');
    }

    // le abilità "da ora" usate in questo turno valgono dal prossimo
    for (final (p, key) in lateMods) {
      p['mods'] = [...((p['mods'] as List?) ?? const []), key];
    }

    // Effetti di stato a fine turno
    void tick(Map<String, dynamic> p) {
      final s = p['stato'];
      if (s is! Map) return;
      if (_immuneTo(p, '${s['type']}')) {
        p.remove('stato'); // Immunità, Pelle spessa, Lega
        return;
      }
      switch (s['type']) {
        case 'dot':
          final d = _i(s['damage_per_turn'], 2);
          p['current_hp'] = _i(p['current_hp']) - d;
          log.write('${p['pokemon_name']} perde $d PS per il veleno.\n');
          break;
        case 'slow' || 'debuff':
          // le statistiche non si toccano: il malus si legge dallo status (battleStat, isSlowed). Il turno in cui
          // arriva non conta.
          if (s['fresh'] == true) {
            s.remove('fresh');
            return;
          }
          break;
      }
      final left = _i(s['remaining_turns'], 1) - 1;
      if (left <= 0) {
        p.remove('stato');
      } else {
        s['remaining_turns'] = left;
      }
    }

    tick(a);
    tick(b);

    final hpA = _i(a['current_hp']);
    final hpB = _i(b['current_hp']);
    String status;
    String? winner;
    if (capturedBy != null) {
      // cattura: vince chi ha lanciato il Prisma (il selvatico non va KO)
      status = identical(capturedBy, a) ? 'playerA_win' : 'playerB_win';
      winner = capturedBy['uid'] as String?;
      updates['captured'] = true;
    } else if (tour && ((hpA <= 0 && hpB <= 0) || (hpA > 0 && hpB > 0 && _i(data['turn_number']) + 1 >= kTourTurnLimit))) {
      // Torneo: mai un pareggio. Al limite dei turni vince la % di PS più alta, a pari merito si tira a sorte
      final wa = tieBreakA(a, b, rnd ?? _rnd);
      final w = wa ? a : b;
      log.write(hpA <= 0
          ? '\nTutti e due a terra: si tira a sorte.'
          : '\nLimite di $kTourTurnLimit turni: ${a['pokemon_name']} ha il ${hpPctOf(a)}% dei PS, ${b['pokemon_name']} il ${hpPctOf(b)}%.');
      log.write('\n${w['pokemon_name']} vince!');
      status = wa ? 'playerA_win' : 'playerB_win';
      winner = w['uid'] as String?;
    } else if (hpA <= 0 && hpB <= 0) {
      log.write('\nPareggio!');
      status = 'draw';
    } else if (hpA <= 0) {
      log.write('\n${b['pokemon_name']} vince!');
      status = 'playerB_win';
      winner = b['uid'] as String?;
    } else if (hpB <= 0) {
      log.write('\n${a['pokemon_name']} vince!');
      status = 'playerA_win';
      winner = a['uid'] as String?;
    } else {
      status = 'in_progress';
    }

    for (final e in {'playerA': a, 'playerB': b}.entries) {
      final p = e.value;
      final k = e.key;
      updates['$k.current_hp'] = _i(p['current_hp']).clamp(0, _i(p['max_hp']));
      updates['$k.current_energies'] = _i(p['current_energies']).clamp(0, _i(p['max_energies']));
      updates['$k.last_action'] = 'none';
      updates['$k.turn_ready'] = false;
      for (final s in ['Atk', 'AtkSpec', 'Def', 'DefSpec', 'Vel']) {
        updates['$k.$s'] = _i(p[s]);
      }
      updates['$k.stato'] = p['stato'] ?? FieldValue.delete();
      // abilità "la prima volta" già usate in questa lotta
      for (final f in const [
        'used_pugno',
        'used_riflessi',
        'used_secrezione',
        'used_rinforzo',
        'used_incanto',
        'used_boost'
      ]) {
        if (p[f] == true) updates['$k.$f'] = true;
      }
      if (p['boost'] == true) updates['$k.boost'] = false; // il boost vale per un solo turno
      if (p['last_action'] == 'ability') {
        updates['$k.mods'] = p['mods'] ?? const <String>[];
        updates['$k.abilities_used'] = p['abilities_used'] ?? const <String>[];
      }
      if (p.containsKey('dodge_move')) updates['$k.dodge_move'] = FieldValue.delete();
      for (final f in const ['preDice', 'cloverAsk', 'cloverUsed']) {
        if (p.containsKey(f)) updates['$k.$f'] = FieldValue.delete();
      }
    }
    updates['turn_number'] = FieldValue.increment(1);
    updates['maxAtkCat'] = maxCat;
    // un Pokémon messo KO: lotta furiosa
    for (final k in ['playerA', 'playerB']) {
      final hp = updates['$k.current_hp'];
      if (hp is num && hp <= 0) noise = 3;
    }
    updates['noise'] = noise;
    if (noiseType.isNotEmpty) updates['noiseType'] = noiseType;
    updates['distance'] = newDist;
    updates['last_turn_log'] = log.toString();
    updates['status'] = status;
    updates['winnerUid'] = winner;
    updates['processing'] = FieldValue.delete();

    return (updates: updates, winnerUid: winner, status: status);
  }
}
