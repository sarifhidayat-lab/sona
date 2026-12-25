import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sona/core/shuffle_order.dart';

void main() {
  test('ShuffleOrder pins currentIndex at 0 and covers all tracks without repeats', () {
    final shuffle = ShuffleOrder(random: math.Random(42));
    shuffle.rebuild(6, currentIndex: 3);

    expect(shuffle.order.first, 3);
    expect(shuffle.order.toSet(), {0, 1, 2, 3, 4, 5});

    final visited = <int>[shuffle.order.first];
    while (true) {
      final next = shuffle.moveNext(wrap: false);
      if (next == null) break;
      visited.add(next);
    }
    expect(visited.length, 6);
    expect(visited.toSet(), {0, 1, 2, 3, 4, 5});
  });

  test('ShuffleOrder moveNext with wrap avoids immediate repeat of last track', () {
    final shuffle = ShuffleOrder(random: math.Random(7));
    shuffle.rebuild(4, currentIndex: 0);

    int? last;
    for (var i = 0; i < 3; i++) {
      last = shuffle.moveNext(wrap: false);
    }
    final wrapped = shuffle.moveNext(wrap: true);
    expect(wrapped, isNotNull);
    expect(wrapped, isNot(last));
  });

  test('ShuffleOrder supports playNext insert, remove, and move', () {
    final shuffle = ShuffleOrder(random: math.Random(1));
    shuffle.rebuild(3, currentIndex: 0);

    // Insert a track at queue index 1 as "Play Next"
    shuffle.onInsert(1, playNext: true);
    expect(shuffle.order.length, 4);
    expect(shuffle.peekNext(), 1);

    // Move index 1 to 3
    shuffle.onMove(1, 3);
    expect(shuffle.order.toSet(), {0, 1, 2, 3});

    // Remove index 0
    shuffle.onRemove(0);
    expect(shuffle.order.length, 3);
    expect(shuffle.order.toSet(), {0, 1, 2});
  });
}
