import 'package:companion2/table/votes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('il modificatore dei voti va da -3 a +3', () {
    expect(voteModOf({'a': 1, 'b': 1, 'c': -1}), 1);
    expect(voteModOf({'a': 1, 'b': 1, 'c': 1, 'd': 1}), 3);
    expect(voteModOf({'a': -1, 'b': -1, 'c': -1, 'd': -1, 'e': 0}), -3);
    expect(voteModOf(null), 0);
  });

  test('la CD scende con i voti positivi e sale con i negativi, minimo 1', () {
    expect(cdAfterVotes(12, 2), 10);
    expect(cdAfterVotes(12, -3), 15);
    expect(cdAfterVotes(2, 3), 1);
  });

  test('gettoni: si scalano, finiti tutti e due arriva la ricarica 4 e 4', () {
    expect(spendVote(6, 3, 1), (up: 5, down: 3, refilled: false));
    expect(spendVote(0, 3, 1), isNull);
    expect(spendVote(2, 0, -1), isNull);
    expect(spendVote(1, 0, 1), (up: kVotesRefill, down: kVotesRefill, refilled: true));
    expect(spendVote(0, 1, -1), (up: kVotesRefill, down: kVotesRefill, refilled: true));
  });

  test('il voto è aperto finché non scade o non si chiude', () {
    final now = DateTime(2026, 12, 19, 10);
    final r = {
      'voters': ['Sara', 'Luca', 'Giulia'],
      'votes': {'Sara': 1, 'Luca': -1},
      'voteUntil': now.add(const Duration(seconds: 5)).millisecondsSinceEpoch,
    };
    expect(voteOpen(r, now), isTrue);
    expect(voteOpen(r, now.add(const Duration(seconds: 6))), isFalse);
    expect(voteOpen({...r, 'voteClosed': true}, now), isFalse);
    expect(voteOpen({'cd': 12}, now), isFalse); // prova senza voto
    expect(voteLine(r), 'Sara 👍, Luca 👎, Giulia —');
  });
}
