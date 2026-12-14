part of '../kata.dart';

abstract final class _UnmodifiableSelectionSet extends SetBase<String> {
  const _UnmodifiableSelectionSet();

  static UnsupportedError _unsupported() =>
      UnsupportedError('Cannot change an unmodifiable set');

  @override
  bool add(String value) => throw _unsupported();

  @override
  bool remove(Object? value) => throw _unsupported();

  @override
  void clear() => throw _unsupported();

  @override
  void addAll(Iterable<String> elements) => throw _unsupported();

  @override
  void removeAll(Iterable<Object?> elements) => throw _unsupported();

  @override
  void retainAll(Iterable<Object?> elements) => throw _unsupported();

  @override
  void removeWhere(bool Function(String element) test) => throw _unsupported();

  @override
  void retainWhere(bool Function(String element) test) => throw _unsupported();

  @override
  Set<String> toSet() => Set<String>.of(this);
}

final class _EmptySelectionSet extends _UnmodifiableSelectionSet {
  const _EmptySelectionSet();

  @override
  int get length => 0;

  @override
  bool contains(Object? element) => false;

  @override
  String? lookup(Object? element) => null;

  @override
  Iterator<String> get iterator => const Iterable<String>.empty().iterator;

  @override
  Set<String> toSet() => <String>{};
}

/// Contiguous selection range backed directly by [KataFocusOrder].
final class _RangeSelectionSet extends _UnmodifiableSelectionSet {
  const _RangeSelectionSet(this._order, this._start, this._end)
    : assert(_start >= 0 && _start <= _end);

  final KataFocusOrder<String> _order;
  final int _start;
  final int _end;

  @override
  int get length => _end - _start + 1;

  @override
  bool contains(Object? element) {
    final index = _order._indices[element];
    return index != null && index >= _start && index <= _end;
  }

  @override
  String? lookup(Object? element) {
    final index = _order._indices[element];
    if (index == null || index < _start || index > _end) {
      return null;
    }
    return _order.stops[index];
  }

  @override
  Iterator<String> get iterator => _RangeIterator(_order.stops, _start, _end);

  @override
  Set<String> toSet() => {for (var i = _start; i <= _end; i++) _order.stops[i]};

  _BitSetSelectionSet toBitSet() =>
      _BitSetSelectionSet.fromRange(_order, _start, _end);
}

final class _RangeIterator implements Iterator<String> {
  _RangeIterator(this._stops, int start, this._end) : _next = start;

  final List<String> _stops;
  final int _end;
  int _next;
  String? _current;

  @override
  String get current => _current as String;

  @override
  bool moveNext() {
    if (_next > _end) {
      _current = null;
      return false;
    }
    _current = _stops[_next++];
    return true;
  }
}

/// Persistent two-level bitset over [KataFocusOrder] indices.
///
/// Leaves hold 512 bits (16 x 32-bit words); mid nodes hold 32 leaves
/// (16,384 bits). Edits copy only the path to the modified leaf.
final class _BitSetSelectionSet extends _UnmodifiableSelectionSet {
  _BitSetSelectionSet._(this._order, this._top, this.length);

  static final List<int> _fullLeaf = List<int>.filled(16, 0xFFFFFFFF);
  static final List<List<int>?> _fullMid = List<List<int>?>.filled(
    32,
    _fullLeaf,
  );

  final KataFocusOrder<String> _order;
  final List<List<List<int>?>?> _top;

  @override
  final int length;

  factory _BitSetSelectionSet.empty(KataFocusOrder<String> order) {
    final topLength = (order.stops.length + 16383) >> 14;
    return _BitSetSelectionSet._(
      order,
      List<List<List<int>?>?>.filled(topLength, null),
      0,
    );
  }

  factory _BitSetSelectionSet.fromIds(
    KataFocusOrder<String> order,
    Iterable<String> ids,
  ) {
    final topLength = (order.stops.length + 16383) >> 14;
    final top = List<List<List<int>?>?>.filled(topLength, null);
    var count = 0;
    for (final id in ids) {
      final index = order._indices[id];
      if (index == null) {
        continue;
      }
      final topIndex = index >> 14;
      final midIndex = (index >> 9) & 31;
      final wordIndex = (index >> 5) & 15;
      final bit = 1 << (index & 31);
      final mid = top[topIndex] ??= List<List<int>?>.filled(32, null);
      final leaf = mid[midIndex] ??= List<int>.filled(16, 0);
      final word = leaf[wordIndex];
      if ((word & bit) == 0) {
        leaf[wordIndex] = (word | bit) >>> 0;
        count++;
      }
    }
    return _BitSetSelectionSet._(order, top, count);
  }

  factory _BitSetSelectionSet.fromRange(
    KataFocusOrder<String> order,
    int start,
    int end,
  ) {
    final topLength = (order.stops.length + 16383) >> 14;
    final top = List<List<List<int>?>?>.filled(topLength, null);
    final firstTop = start >> 14;
    final lastTop = end >> 14;
    for (var t = firstTop; t <= lastTop; t++) {
      final topStart = t << 14;
      final topEnd = topStart + 16383;
      if (topStart >= start && topEnd <= end) {
        top[t] = _fullMid;
        continue;
      }
      final mid = List<List<int>?>.filled(32, null);
      top[t] = mid;
      final mStart = start > topStart ? (start - topStart) >> 9 : 0;
      final mEnd = end < topEnd ? (end - topStart) >> 9 : 31;
      for (var m = mStart; m <= mEnd; m++) {
        final leafStart = topStart + (m << 9);
        final leafEnd = leafStart + 511;
        if (leafStart >= start && leafEnd <= end) {
          mid[m] = _fullLeaf;
          continue;
        }
        final leaf = List<int>.filled(16, 0);
        mid[m] = leaf;
        final lo = start > leafStart ? start - leafStart : 0;
        final hi = end < leafEnd ? end - leafStart : 511;
        final wLo = lo >> 5;
        final wHi = hi >> 5;
        for (var w = wLo; w <= wHi; w++) {
          if (w > wLo && w < wHi) {
            leaf[w] = 0xFFFFFFFF;
            continue;
          }
          final bitStart = w == wLo ? (lo & 31) : 0;
          final bitEnd = w == wHi ? (hi & 31) : 31;
          final bits = bitEnd - bitStart + 1;
          leaf[w] = bits == 32
              ? 0xFFFFFFFF
              : ((((1 << bits) - 1) << bitStart) >>> 0);
        }
      }
    }
    return _BitSetSelectionSet._(order, top, end - start + 1);
  }

  bool containsIndex(int index) {
    final mid = _top[index >> 14];
    if (mid == null) {
      return false;
    }
    final leaf = mid[(index >> 9) & 31];
    if (leaf == null) {
      return false;
    }
    return (leaf[(index >> 5) & 15] & (1 << (index & 31))) != 0;
  }

  _UnmodifiableSelectionSet withAdded(int index) {
    final topIndex = index >> 14;
    final midIndex = (index >> 9) & 31;
    final wordIndex = (index >> 5) & 15;
    final bit = 1 << (index & 31);

    final nextTop = List<List<List<int>?>?>.of(_top);
    final oldMid = _top[topIndex];
    final nextMid = oldMid == null
        ? List<List<int>?>.filled(32, null)
        : List<List<int>?>.of(oldMid);
    final oldLeaf = nextMid[midIndex];
    final nextLeaf = oldLeaf == null
        ? List<int>.filled(16, 0)
        : List<int>.of(oldLeaf, growable: false);

    nextLeaf[wordIndex] = (nextLeaf[wordIndex] | bit) >>> 0;
    nextMid[midIndex] = nextLeaf;
    nextTop[topIndex] = nextMid;
    return _BitSetSelectionSet._(_order, nextTop, length + 1);
  }

  _UnmodifiableSelectionSet withRemoved(int index) {
    if (length == 1) {
      return const _EmptySelectionSet();
    }
    final topIndex = index >> 14;
    final midIndex = (index >> 9) & 31;
    final wordIndex = (index >> 5) & 15;
    final bit = 1 << (index & 31);

    final nextTop = List<List<List<int>?>?>.of(_top);
    final nextMid = List<List<int>?>.of(_top[topIndex]!);
    final nextLeaf = List<int>.of(nextMid[midIndex]!, growable: false);

    final nextWord = (nextLeaf[wordIndex] ^ bit) >>> 0;
    if (nextWord == 0 && _isZeroLeaf(nextLeaf, except: wordIndex)) {
      nextMid[midIndex] = null;
      nextTop[topIndex] = _isEmptyMid(nextMid) ? null : nextMid;
    } else {
      nextLeaf[wordIndex] = nextWord;
      nextMid[midIndex] = nextLeaf;
      nextTop[topIndex] = nextMid;
    }
    return _BitSetSelectionSet._(_order, nextTop, length - 1);
  }

  static bool _isZeroLeaf(List<int> leaf, {required int except}) {
    for (var i = 0; i < 16; i++) {
      if (i != except && leaf[i] != 0) {
        return false;
      }
    }
    return true;
  }

  static bool _isEmptyMid(List<List<int>?> mid) {
    for (var i = 0; i < 32; i++) {
      if (mid[i] != null) {
        return false;
      }
    }
    return true;
  }

  @override
  bool contains(Object? element) {
    final index = _order._indices[element];
    return index != null && containsIndex(index);
  }

  @override
  String? lookup(Object? element) {
    final index = _order._indices[element];
    if (index == null || !containsIndex(index)) {
      return null;
    }
    return _order.stops[index];
  }

  @override
  Iterator<String> get iterator => _BitSetIterator(_order.stops, _top);
}

final class _BitSetIterator implements Iterator<String> {
  _BitSetIterator(this._stops, this._top);

  final List<String> _stops;
  final List<List<List<int>?>?> _top;
  int _topIndex = 0;
  int _midIndex = 0;
  int _wordIndex = 0;
  int _word = 0;
  int _base = 0;
  String? _current;

  @override
  String get current => _current as String;

  @override
  bool moveNext() {
    while (_word == 0) {
      if (!_advanceWord()) {
        _current = null;
        return false;
      }
    }
    final bit = _trailingZeroCount(_word);
    _word = (_word ^ (1 << bit)) >>> 0;
    _current = _stops[_base + bit];
    return true;
  }

  bool _advanceWord() {
    while (_topIndex < _top.length) {
      final mid = _top[_topIndex];
      if (mid == null) {
        _topIndex++;
        _midIndex = 0;
        _wordIndex = 0;
        continue;
      }
      while (_midIndex < 32) {
        final leaf = mid[_midIndex];
        if (leaf == null) {
          _midIndex++;
          _wordIndex = 0;
          continue;
        }
        while (_wordIndex < 16) {
          final w = leaf[_wordIndex];
          final wordIndex = _wordIndex++;
          if (w != 0) {
            _word = w;
            _base = (_topIndex << 14) + (_midIndex << 9) + (wordIndex << 5);
            return true;
          }
        }
        _midIndex++;
        _wordIndex = 0;
      }
      _topIndex++;
      _midIndex = 0;
      _wordIndex = 0;
    }
    return false;
  }

  static int _trailingZeroCount(int word) {
    var count = 0;
    var x = word;
    if ((x & 0xFFFF) == 0) {
      count += 16;
      x >>>= 16;
    }
    if ((x & 0xFF) == 0) {
      count += 8;
      x >>>= 8;
    }
    if ((x & 0xF) == 0) {
      count += 4;
      x >>>= 4;
    }
    if ((x & 0x3) == 0) {
      count += 2;
      x >>>= 2;
    }
    if ((x & 0x1) == 0) {
      count += 1;
    }
    return count;
  }
}

bool _sameSelection(_UnmodifiableSelectionSet a, _UnmodifiableSelectionSet b) {
  if (identical(a, b)) {
    return true;
  }
  if (a.length != b.length) {
    return false;
  }
  if (a.isEmpty) {
    return true;
  }
  if (a is _RangeSelectionSet &&
      b is _RangeSelectionSet &&
      identical(a._order, b._order)) {
    return a._start == b._start && a._end == b._end;
  }
  return a.every(b.contains);
}

/// Persistent insertion-ordered selection delta over an immutable [_base] set.
///
/// Invariant: [_removed] is a subset of [_base], and [_added] is disjoint
/// from `_base \ _removed`. Re-adding a removed base ID keeps it in [_removed]
/// and appends it to [_added] so commit order stays exact.
final class _OrderedDeltaSet extends _UnmodifiableSelectionSet {
  const _OrderedDeltaSet._(this._base, this._removed, this._added);

  static const _compactionLimit = 64;

  final Set<String> _base;
  final Set<String> _removed;
  final Set<String> _added;

  @override
  int get length => _base.length - _removed.length + _added.length;

  @override
  bool contains(Object? element) =>
      _added.contains(element) ||
      (!_removed.contains(element) && _base.contains(element));

  @override
  String? lookup(Object? element) =>
      _added.lookup(element) ??
      (_removed.contains(element) ? null : _base.lookup(element));

  @override
  Iterator<String> get iterator =>
      _OrderedDeltaIterator(_base, _removed, _added);

  static Set<String> toggle(Set<String> current, String id) {
    if (current is _OrderedDeltaSet) {
      return current.contains(id)
          ? current._withRemoved(id)
          : current._withAdded(id);
    }
    if (current.isEmpty) {
      return UnmodifiableSetView({id});
    }
    final delta = _OrderedDeltaSet._(current, const {}, const {});
    return current.contains(id) ? delta._withRemoved(id) : delta._withAdded(id);
  }

  static Set<String> removeId(Set<String> current, String id) {
    if (current is _OrderedDeltaSet) {
      return current._withRemoved(id);
    }
    return _OrderedDeltaSet._(current, const {}, const {})._withRemoved(id);
  }

  Set<String> _withAdded(String id) {
    if (_removed.length + _added.length >= _compactionLimit) {
      return UnmodifiableSetView({...this, id});
    }
    return _OrderedDeltaSet._(_base, _removed, {..._added, id});
  }

  Set<String> _withRemoved(String id) {
    if (length == 1) {
      return const _EmptySelectionSet();
    }
    if (_removed.length + _added.length >= _compactionLimit) {
      return UnmodifiableSetView({...this}..remove(id));
    }
    if (_added.contains(id)) {
      return _OrderedDeltaSet._(_base, _removed, {..._added}..remove(id));
    }
    return _OrderedDeltaSet._(_base, {..._removed, id}, _added);
  }
}

final class _OrderedDeltaIterator implements Iterator<String> {
  _OrderedDeltaIterator(Set<String> base, this._removed, Set<String> added)
    : _base = base.iterator,
      _added = added.iterator;

  final Iterator<String> _base;
  final Set<String> _removed;
  final Iterator<String> _added;
  bool _readingBase = true;
  String? _current;

  @override
  String get current => _current as String;

  @override
  bool moveNext() {
    if (_readingBase) {
      while (_base.moveNext()) {
        final item = _base.current;
        if (!_removed.contains(item)) {
          _current = item;
          return true;
        }
      }
      _readingBase = false;
    }
    if (_added.moveNext()) {
      _current = _added.current;
      return true;
    }
    _current = null;
    return false;
  }
}
