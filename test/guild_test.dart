import 'package:companion2/mode.dart';
import 'package:companion2/table/zones.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('La Gilda: il primo cittadino dell’Hub che non è del capopalestra', () {
    AppMode.current = 'table';
    TableLayout.sectors = kDefaultSectors;
    expect(TableLayout.gymSector('hub'), 1); // Piazza centrale
    expect(TableLayout.guildSector(), 2);
    expect(TableLayout.title('hub', 2), 'La Gilda');
    expect(TableLayout.isGuild('hub', 1), isFalse);
    // un solo settore cittadino nell'Hub: la Gilda sta lì, anche se c'è il capopalestra
    TableLayout.sectors = {...kDefaultSectors, 'hub': [SectorType.rifugio, SectorType.cittadino, SectorType.passaggio]};
    expect(TableLayout.guildSector(), 2);
    TableLayout.sectors = kDefaultSectors;
  });
}
