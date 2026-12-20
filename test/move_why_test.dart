import 'package:companion2/services/table_service.dart';
import 'package:companion2/table/hexmap.dart';
import 'package:companion2/table/zones.dart';
import 'package:flutter_test/flutter_test.dart';

/// Il popup "Non puoi andare qui" della mappa a esagoni: una spiegazione per ogni motivo.
void main() {
  // hub: 1 cittadino, 2 cittadino (Gilda), 3 cittadino, 4 rifugio, 5 passaggio; neve: 1 cittadino, 2 rifugio, 3 passaggio, 4 impervio
  final map = HexMap(const [
    HexCell(Hex(0, 0), 'hub', 2),
    HexCell(Hex(1, 0), 'hub', 5),
    HexCell(Hex(-1, 0), 'hub', 1),
    HexCell(Hex(2, 0), 'neve', 3),
    HexCell(Hex(3, 0), 'neve', 1),
    HexCell(Hex(2, -1), 'neve', 4),
    HexCell(Hex(-5, 0), 'vulcano', 3),
  ]);
  final st = <String, dynamic>{'started': true, 'hexMap': map.toJson()};
  setUp(() {
    TableLayout.sectors = kDefaultSectors;
    TableLayout.biomes = null;
    TableLayout.hexMap = map;
  });

  String? why(Map pos, String to, int sector, {int left = 2, int tickets = 0, String? block}) => TableService.whyNotReach(
      state: st, events: const [], pos: pos, to: to, sector: sector, actionsLeft: left, tickets: tickets, block: block);

  test('regione che tocca la tua, ma dal settore sbagliato: dice da dove partire', () {
    final w = why({'zone': 'hub', 'sector': 2}, 'neve', 3)!;
    expect(w, contains('Spostati prima in'));
    expect(w, contains('Passaggio 5'));
    expect(why({'zone': 'hub', 'sector': 5}, 'neve', 3), isNull);
  });

  test('impervio da fuori', () {
    expect(why({'zone': 'hub', 'sector': 5}, 'neve', 4), contains('impervio'));
  });

  test('poche azioni per cambiare regione', () {
    expect(why({'zone': 'hub', 'sector': 5}, 'neve', 3, left: 1), contains('Cambiare regione costa 2 azioni'));
  });

  test('regione lontana: Biglietto dal passaggio', () {
    expect(why({'zone': 'hub', 'sector': 2}, 'vulcano', 3, tickets: 1), contains('spostati prima lì'));
    expect(why({'zone': 'hub', 'sector': 5}, 'vulcano', 3), contains('non ne hai'));
    expect(why({'zone': 'hub', 'sector': 5}, 'vulcano', 3, tickets: 1), isNull);
  });

  test('il motivo del turno o della fase viene prima', () {
    expect(why({'zone': 'hub', 'sector': 5}, 'neve', 3, block: 'Hai appena agito: aspetta che agisca qualcun altro'),
        'Hai appena agito: aspetta che agisca qualcun altro.');
  });

  test('dal passaggio, con il Biglietto, nel passaggio di una regione che tocca la tua', () {
    // hub 5 (passaggio) non tocca la neve; la tocca solo hub 1
    final m2 = HexMap(const [
      HexCell(Hex(0, 0), 'hub', 2),
      HexCell(Hex(1, 0), 'hub', 1),
      HexCell(Hex(-1, 0), 'hub', 5),
      HexCell(Hex(2, 0), 'neve', 1),
      HexCell(Hex(3, 0), 'neve', 3),
    ]);
    TableLayout.hexMap = m2;
    final st2 = <String, dynamic>{'started': true, 'hexMap': m2.toJson()};
    String? w(int tickets) => TableService.whyNotReach(
        state: st2, events: const [], pos: const {'zone': 'hub', 'sector': 5}, to: 'neve', sector: 3,
        actionsLeft: 2, tickets: tickets);
    expect(TableService.routeTo(st2, const [], 'hub', 'neve', fromSector: 5, sector: 3), MoveRoute.ticket);
    expect(w(0), contains('non ne hai'));
    expect(w(1), isNull);
    expect(
        TableService.canReachSector(
            state: st2, events: const [], pos: const {'zone': 'hub', 'sector': 5}, to: 'neve', sector: 3,
            actionsLeft: 2, tickets: 1),
        isTrue);
    // a piedi resta com'era: da hub 1 si entra nella neve accanto
    expect(TableService.routeTo(st2, const [], 'hub', 'neve', fromSector: 1, sector: 1), MoveRoute.direct);
  });
}
