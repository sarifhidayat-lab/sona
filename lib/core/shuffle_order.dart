import 'dart:math' as math;

/// Deterministic, Fisher-Yates-backed shuffle order manager for a playback queue.
///
/// Keeps the currently playing track pinned at position 0 when shuffle is
/// enabled, guarantees every track plays once before repeating, and stays
/// synchronized across queue inserts, removals, and reorders.
class ShuffleOrder {
  ShuffleOrder({math.Random? random}) : _random = random ?? math.Random();

  final math.Random _random;
  final List<int> _order = [];
  int _cursor = -1;

  List<int> get order => List.unmodifiable(_order);
  int get cursor => _cursor;
  bool get isEmpty => _order.isEmpty;

  /// Generates a fresh shuffled order for [length] items, pinning
  /// [currentIndex] at position 0 when valid.
  void rebuild(int length, {int currentIndex = -1}) {
    _order.clear();
    _cursor = -1;
    if (length <= 0) return;

    final indices = <int>[];
    for (var i = 0; i < length; i++) {
      if (i != currentIndex) indices.add(i);
    }

    // Fisher-Yates shuffle
    for (var i = indices.length - 1; i > 0; i--) {
      final j = _random.nextInt(i + 1);
      final tmp = indices[i];
      indices[i] = indices[j];
      indices[j] = tmp;
    }

    if (currentIndex >= 0 && currentIndex < length) {
      _order.add(currentIndex);
      _order.addAll(indices);
      _cursor = 0;
    } else {
      _order.addAll(indices);
      _cursor = 0;
    }
  }

  /// Syncs cursor to [queueIndex] (e.g. when the user taps a track directly).
  void syncToQueueIndex(int queueIndex, int queueLength) {
    if (_order.length != queueLength) {
      rebuild(queueLength, currentIndex: queueIndex);
      return;
    }
    final pos = _order.indexOf(queueIndex);
    if (pos != -1) {
      _cursor = pos;
    } else {
      rebuild(queueLength, currentIndex: queueIndex);
    }
  }

  /// Returns the next queue index in shuffle order, or null if at the end and
  /// [wrap] is false.
  int? peekNext({bool wrap = false}) {
    if (_order.isEmpty) return null;
    if (_cursor + 1 < _order.length) {
      return _order[_cursor + 1];
    }
    if (wrap) {
      return _order.first;
    }
    return null;
  }

  /// Advances the cursor and returns the next queue index (reshuffling if
  /// wrapping around a multi-track queue so the last track does not repeat).
  int? moveNext({bool wrap = false}) {
    if (_order.isEmpty) return null;
    if (_cursor + 1 < _order.length) {
      _cursor++;
      return _order[_cursor];
    }
    if (!wrap) return null;
    if (_order.length == 1) {
      _cursor = 0;
      return _order.first;
    }
    final lastPlayed = _order[_cursor];
    rebuild(_order.length);
    // Avoid immediately repeating the last track when wrapping.
    if (_order.first == lastPlayed && _order.length > 1) {
      final swapIdx = 1 + _random.nextInt(_order.length - 1);
      final tmp = _order[0];
      _order[0] = _order[swapIdx];
      _order[swapIdx] = tmp;
    }
    _cursor = 0;
    return _order[0];
  }

  /// Moves backwards in the shuffle history.
  int? movePrevious({bool wrap = true}) {
    if (_order.isEmpty) return null;
    if (_cursor > 0) {
      _cursor--;
      return _order[_cursor];
    }
    if (wrap) {
      _cursor = _order.length - 1;
      return _order[_cursor];
    }
    return _order.first;
  }

  /// Adjusts stored queue indices when a track is inserted at [insertedAt].
  void onInsert(int insertedAt, {bool playNext = false}) {
    if (_order.isEmpty) {
      _order.add(insertedAt);
      _cursor = 0;
      return;
    }
    for (var i = 0; i < _order.length; i++) {
      if (_order[i] >= insertedAt) _order[i]++;
    }
    final insertPos = playNext
        ? (_cursor + 1).clamp(0, _order.length)
        : _order.length;
    _order.insert(insertPos, insertedAt);
  }

  /// Adjusts stored queue indices when a track is removed at [removedAt].
  void onRemove(int removedAt) {
    final pos = _order.indexOf(removedAt);
    if (pos != -1) {
      _order.removeAt(pos);
      if (_order.isEmpty) {
        _cursor = -1;
      } else if (pos < _cursor) {
        _cursor--;
      } else if (_cursor >= _order.length) {
        _cursor = _order.length - 1;
      }
    }
    for (var i = 0; i < _order.length; i++) {
      if (_order[i] > removedAt) _order[i]--;
    }
  }

  /// Adjusts stored queue indices when a track is moved from [oldIndex] to
  /// [newIndex] (using post-removal destination index).
  void onMove(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    for (var i = 0; i < _order.length; i++) {
      final v = _order[i];
      if (v == oldIndex) {
        _order[i] = newIndex;
      } else if (oldIndex < newIndex && v > oldIndex && v <= newIndex) {
        _order[i] = v - 1;
      } else if (oldIndex > newIndex && v >= newIndex && v < oldIndex) {
        _order[i] = v + 1;
      }
    }
  }

  void clear() {
    _order.clear();
    _cursor = -1;
  }
}
