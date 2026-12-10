import 'package:companion2/progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('livelli: soglie 5, 12, 21, 32, 45 PE (in quarti)', () {
    expect(levelForXpQ(0), 1);
    expect(levelForXpQ(5 * 4 - 1), 1);
    expect(levelForXpQ(5 * 4), 2);
    expect(levelForXpQ(12 * 4), 3);
    expect(levelForXpQ(45 * 4), 6);
    expect(levelForXpQ(200 * 4), 6);
    expect(xpLabel(51), '12,75');
    expect(xpLabel(8), '2');
    expect(nextLevelXp(1), 5);
    expect(nextLevelXp(6), isNull);
  });

  test('statistiche: +2, al massimo +4 sulla stessa', () {
    final pk = {'Vel': 6, 'gameStatBonus': {'Vel': 4, 'Atk': 2}};
    expect(canRaiseStat(pk, 'Vel'), isFalse);
    expect(canRaiseStat(pk, 'Atk'), isTrue);
    expect(statWithBonus(pk, 'Vel'), 10);
    expect(statWithBonus(pk, 'Def'), 0);
  });

  test('PvP: 3 PE a un giocatore nuovo, 1 se già battuto o più debole, +1 se più forte', () {
    expect(pvpWinXp(beatenBefore: false, myLevel: 2, oppLevel: 2), 3);
    expect(pvpWinXp(beatenBefore: false, myLevel: 2, oppLevel: 3), 4);
    expect(pvpWinXp(beatenBefore: true, myLevel: 2, oppLevel: 2), 1);
    expect(pvpWinXp(beatenBefore: true, myLevel: 2, oppLevel: 4), 2);
    expect(pvpWinXp(beatenBefore: false, myLevel: 3, oppLevel: 2), 1);
  });

  test('esplorazione: una volta per chiave al giorno', () {
    final log = {'day': 2, 'keys': ['tracks:canyon:3']};
    expect(exploreRewarded(log, 2, 'tracks:canyon:3'), isTrue);
    expect(exploreRewarded(log, 2, 'tracks:canyon:2'), isFalse);
    expect(exploreRewarded(log, 3, 'tracks:canyon:3'), isFalse); // nuovo giorno
  });
}
