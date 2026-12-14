import 'package:companion2/services/table_service.dart';
import 'package:companion2/table/sectors.dart';
import 'package:companion2/table/zones.dart';
import 'package:companion2/table/phases.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    TableLayout.sectors = kDefaultSectors;
    TableLayout.biomes = null;
  });

  test('distribuzione di partenza: 30 settori come da tabella', () {
    expect(kDefaultSectors.values.fold<int>(0, (a, l) => a + l.length), 30);
    int n(String z, SectorType t) => kDefaultSectors[z]!.where((s) => s == t).length;
    expect(kDefaultSectors['hub']!.length, 5);
    expect(n('hub', SectorType.cittadino), 3);
    expect(n('giungla', SectorType.selvaggio), 1);
    for (final z in ['canyon', 'neve', 'vulcano']) {
      expect(n(z, SectorType.impervio), 1, reason: z);
    }
    for (final z in kZones) {
      expect(n(z.id, SectorType.passaggio), 1, reason: 'ogni zona ha un passaggio');
      expect(n(z.id, SectorType.rifugio), 1, reason: 'ogni zona ha un rifugio');
    }
  });

  test('i settori arrivano dal Master (e si salvano/leggono uguali)', () {
    final custom = {...kDefaultSectors, 'campi': [SectorType.selvaggio, SectorType.passaggio]};
    final back = TableLayout.parse(TableLayout.encode(custom));
    expect(back['campi'], [SectorType.selvaggio, SectorType.passaggio]);
    TableLayout.sectors = back;
    expect(zoneSpec('campi').sectors, 2);
    expect(TableService.arrivalSector('campi'), 2);
  });

  test('forza delle tracce: base 1, ben visibile +1, cittadino −1 (minimo 1), impervio e passaggio +1', () {
    expect(traceStrength(SectorType.selvaggio), 1);
    expect(traceStrength(SectorType.cittadino), 1);
    expect(traceStrength(SectorType.impervio), 2);
    expect(traceStrength(SectorType.passaggio, visible: true), 3);
    expect(traceStrength(SectorType.cittadino, visible: true), 1);
  });

  test('CD dei locali secondo il settore', () {
    expect(TableService.localsCd(SectorType.cittadino), kLocalsBaseCd - 2);
    expect(TableService.localsCd(SectorType.rifugio), kLocalsBaseCd - 1);
    expect(TableService.localsCd(SectorType.impervio), kLocalsBaseCd + 2);
    expect(TableService.localsCd(SectorType.passaggio), kLocalsBaseCd);
  });

  test('biomi: Hub sempre, poi giocatori + 1 (al massimo tutti e 7)', () {
    for (final p in [2, 4, 6, 9]) {
      final b = TableService.drawBiomes(p);
      expect(b.first, 'hub');
      expect(b.length, 1 + (p + 1).clamp(0, 7), reason: '$p giocatori');
      expect(b.toSet().length, b.length);
    }
  });

  test('biomi isolati: l’Hub deve raggiungerli con i collegamenti', () {
    final links = TableService.defaultLinks;
    expect(TableService.unreachableBiomes({'hub', 'giungla', 'vulcano'}, links), isEmpty);
    // il Vulcano si raggiunge solo dalla Giungla: senza Giungla è isolato
    expect(TableService.unreachableBiomes({'hub', 'canyon', 'vulcano'}, links), ['vulcano']);
  });

  test('cambiare regione costa sempre 2; l\'impervio si paga dentro la regione, non all\'arrivo', () {
    const events = <Map<String, dynamic>>[];
    expect(TableService.moveCost(events, 'hub', 'canyon', sector: 1), kRegionMoveCost);
    expect(TableService.moveCost(events, 'hub', 'canyon', sector: 4), kRegionMoveCost);
    expect(TableService.arrivalBlock('hub', 'canyon', 4), isNotNull); // impervio: non ci si arriva da fuori
    expect(TableService.arrivalBlock('hub', 'canyon', 1), isNull);
    expect(TableService.moveCost(events, 'canyon', 'canyon', sector: 1), 1);
    expect(TableService.moveCost(events, 'canyon', 'canyon', sector: 4), 1 + kImperviousExtraCost);
    expect(TableService.arrivalBlock('canyon', 'canyon', 4), isNull);
  });

  test('furtività: CD = base + settore + Percezione; tiro + Destrezza', () {
    expect(stealthCd(SectorType.cittadino, 0), kStealthBaseCd - 2);
    expect(stealthCd(SectorType.rifugio, 10), kStealthBaseCd + 2 + 10);
    expect(stealthCd(SectorType.passaggio, 15), kStealthBaseCd + 1 + 15);
    expect(dexterityBonus(15), 15);
    expect(dexterityBonus(0), 0);
  });

  test('Biglietto: dalla zona isolata si torna gratis alla zona di partenza', () {
    final pos = {'zone': 'vulcano', 'sector': TableService.arrivalSector('vulcano')};
    bool reach(String to, String? free) => TableService.canReach(
        state: null, events: const [], pos: pos, to: to, actionsLeft: 2, tickets: 0, freeReturn: free);
    expect(TableService.freeReturnZone({'from': 'hub', 'at': 'vulcano'}, pos), 'hub');
    expect(TableService.freeReturnZone({'from': 'hub', 'at': 'neve'}, pos), isNull);
    expect(reach('hub', null), isFalse); // non collegata e senza Biglietti
    expect(reach('hub', 'hub'), isTrue); // ritorno gratis
    expect(reach('canyon', 'hub'), isFalse); // il ritorno vale solo verso la zona di partenza
  });

  test('azioni di settore: dove si fanno e CD', () {
    expect(SectorAction.allowed(SectorAction.bargain, SectorType.cittadino), isTrue);
    expect(SectorAction.allowed(SectorAction.bargain, SectorType.selvaggio), isFalse);
    expect(SectorAction.allowed(SectorAction.erase, SectorType.cittadino), isFalse);
    expect(SectorAction.allowed(SectorAction.erase, SectorType.rifugio), isTrue);
    expect(SectorAction.allowed(SectorAction.climb, SectorType.impervio), isTrue);
    expect(SectorAction.allowed(SectorAction.rest, SectorType.rifugio), isTrue);
    expect(SectorAction.needsCheck(SectorAction.rest), isFalse);
    expect(SectorAction.fixedCd(SectorAction.climb), 13);
    // seguire le tracce: 16 − 2 × forza totale, minimo 8
    expect(followCd(0), 16);
    expect(followCd(2), 12);
    expect(followCd(10), kMinDc);
  });

  test('capipalestra: settore caratteristico e titolo', () {
    expect(TableLayout.gymSector('vulcano'), 4); // impervio
    expect(TableLayout.gymSector('isola'), 3); // passaggio
    expect(TableLayout.title('vulcano', 4), 'Bordo del cratere');
    expect(TableLayout.title('vulcano', 1), 'Cittadino 1');
    // regola: serve una fase intera nella zona
    final pos = {'zone': 'vulcano', 'sector': 4};
    expect(TableService.zoneGymBlock(pos: pos, user: {'zoneSince': 3}, round: 3), isNotNull);
    expect(TableService.zoneGymBlock(pos: pos, user: {'zoneSince': 3}, round: 4), isNull);
    expect(TableService.zoneGymBlock(pos: {'zone': 'vulcano', 'sector': 1}, user: {'zoneSince': 1}, round: 4),
        contains('Bordo del cratere'));
  });
}
