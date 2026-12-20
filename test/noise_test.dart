import 'package:companion2/table/hexmap.dart';
import 'package:companion2/table/noise.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('rumore di un attacco: danno della mossa e categoria del colpo', () {
    expect(attackNoise(2, 'Medio'), 1);
    expect(attackNoise(4, 'Debole'), 2);
    expect(attackNoise(1, 'Forte'), 2);
    expect(attackNoise(6, 'Debole'), 3);
    expect(attackNoise(2, 'Forte e Imbloccabile'), 3);
  });

  test('chi sente: Percezione + rumore × 2 ≥ 6 + distanza × 2 (la tabella del documento)', () {
    // rumore 1: serve Percezione 6 / 8 / 10 a 1 / 2 / 3 esagoni
    expect(noiseMargin(6, 1, 1), 0);
    expect(noiseMargin(7, 1, 2), -1);
    expect(noiseMargin(10, 1, 3), 0);
    // rumore 2: 4 / 6 / 8
    expect(noiseMargin(4, 2, 1), 0);
    expect(noiseMargin(6, 2, 2), 0);
    // rumore 3: 2 / 4 / 6
    expect(noiseMargin(2, 3, 1), 0);
    expect(noiseMargin(6, 3, 3), 0);
  });

  test('quanto capisci secondo il margine', () {
    expect(noiseTier(0), 0);
    expect(noiseTier(2), 0);
    expect(noiseTier(3), 1);
    expect(noiseTier(5), 1);
    expect(noiseTier(6), 2);
  });

  test('direzione e lato dell’esagono', () {
    const o = Hex(0, 0);
    expect(hexDirection(o, const Hex(1, 0)), 'est');
    expect(hexDirection(o, const Hex(-1, 0)), 'ovest');
    expect(hexDirection(o, const Hex(0, -1)), 'nord-ovest');
    expect(hexDirection(o, const Hex(1, -1)), 'nord-est');
    expect(hexDirection(o, const Hex(0, 1)), 'sud-est');
    expect(hexDirection(o, const Hex(1, -2)), 'nord');
    for (var i = 0; i < 6; i++) {
      expect(hexSide(o, Hex.dirs[i]), i);
    }
  });

  test('testi: mai il nome, il tipo della mossa solo al margine alto', () {
    expect(noiseText(tier: 0, noise: 3, distance: 2, direction: 'est', moveType: 'fuoco'), '👂 Senti rumori di lotta verso est.');
    expect(noiseText(tier: 1, noise: 3, distance: 2, direction: 'est', moveType: 'fuoco'),
        '👂 Una lotta furiosa a 2 settori da te, verso est.');
    expect(noiseText(tier: 2, noise: 2, distance: 1, direction: 'sud', moveType: 'fuoco'),
        contains('mossa di tipo Fuoco'));
  });
}
