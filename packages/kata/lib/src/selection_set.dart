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
  Iterator<String> get iterator =>
      _order.stops.getRange(_start, _end + 1).iterator;

  _BitSetSelectionSet toBitSet() =>
      _BitSetSelectionSet.fromRange(_order, _start, _end);
}

/// Persistent chunked bitset over [KataFocusOrder] indices.
///
/// Each chunk holds 2,048 bits (64 unsigned 32-bit words). Edits copy only
/// the chunk pointer array and the single touched chunk.
final class _BitSetSelectionSet extends _UnmodifiableSelectionSet {
  _BitSetSelectionSet._(this._order, this._chunks, this.length);

  static final List<int> _fullChunk = List<int>.filled(64, 0xFFFFFFFF);

  final KataFocusOrder<String> _order;
  final List<List<int>?> _chunks;

  @override
  final int length;

  factory _BitSetSelectionSet.empty(KataFocusOrder<String> order) {
    final chunkCount = (order.stops.length + 2047) >> 11;
    return _BitSetSelectionSet._(
      order,
      List<List<int>?>.filled(chunkCount, null),
      0,
    );
  }

  factory _BitSetSelectionSet.fromIds(
    KataFocusOrder<String> order,
    Iterable<String> ids,
  ) {
    final chunkCount = (order.stops.length + 2047) >> 11;
    final chunks = List<List<int>?>.filled(chunkCount, null);
    var count = 0;
    for (final id in ids) {
      final index = order._indices[id];
      if (index == null) {
        continue;
      }
      final chunkIndex = index >> 11;
      final wordIndex = (index >> 5) & 63;
      final bit = 1 << (index & 31);
      final chunk = chunks[chunkIndex] ??= List<int>.filled(64, 0);
      final word = chunk[wordIndex];
      if ((word & bit) == 0) {
        chunk[wordIndex] = (word | bit) >>> 0;
        count++;
      }
    }
    return _BitSetSelectionSet._(order, chunks, count);
  }

  factory _BitSetSelectionSet.fromRange(
    KataFocusOrder<String> order,
    int start,
    int end,
  ) {
    final chunkCount = (order.stops.length + 2047) >> 11;
    final chunks = List<List<int>?>.filled(chunkCount, null);
    final first = start >> 11;
    final last = end >> 11;
    for (var c = first; c <= last; c++) {
      final chunkStart = c << 11;
      final chunkEnd = chunkStart + 2047;
      if (chunkStart >= start && chunkEnd <= end) {
        chunks[c] = _fullChunk;
        continue;
      }
      final chunk = List<int>.filled(64, 0);
      chunks[c] = chunk;
      final lo = start > chunkStart ? start - chunkStart : 0;
      final hi = end < chunkEnd ? end - chunkStart : 2047;
      final wLo = lo >> 5;
      final wHi = hi >> 5;
      for (var w = wLo; w <= wHi; w++) {
        if (w > wLo && w < wHi) {
          chunk[w] = 0xFFFFFFFF;
          continue;
        }
        final bitStart = w == wLo ? (lo & 31) : 0;
        final bitEnd = w == wHi ? (hi & 31) : 31;
        final bits = bitEnd - bitStart + 1;
        chunk[w] = bits == 32
            ? 0xFFFFFFFF
            : ((((1 << bits) - 1) << bitStart) >>> 0);
      }
    }
    return _BitSetSelectionSet._(order, chunks, end - start + 1);
  }

  bool containsIndex(int index) {
    final chunk = _chunks[index >> 11];
    return chunk != null &&
        (chunk[(index >> 5) & 63] & (1 << (index & 31))) != 0;
  }

  Set<String> withAdded(int index) {
    final chunkIndex = index >> 11;
    final wordIndex = (index >> 5) & 63;
    final nextChunks = List<List<int>?>.of(_chunks);
    final oldChunk = _chunks[chunkIndex];
    final nextChunk = oldChunk == null
        ? List<int>.filled(64, 0)
        : List<int>.of(oldChunk, growable: false);
    nextChunk[wordIndex] = (nextChunk[wordIndex] | (1 << (index & 31))) >>> 0;
    nextChunks[chunkIndex] = nextChunk;
    return _BitSetSelectionSet._(_order, nextChunks, length + 1);
  }

  Set<String> withRemoved(int index) {
    if (length == 1) {
      return const <String>{};
    }
    final chunkIndex = index >> 11;
    final wordIndex = (index >> 5) & 63;
    final nextChunks = List<List<int>?>.of(_chunks);
    final nextChunk = List<int>.of(_chunks[chunkIndex]!, growable: false);
    nextChunk[wordIndex] = (nextChunk[wordIndex] ^ (1 << (index & 31))) >>> 0;
    nextChunks[chunkIndex] = nextChunk;
    return _BitSetSelectionSet._(_order, nextChunks, length - 1);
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
  Iterator<String> get iterator => _BitSetIterator(_order.stops, _chunks);
}

final class _BitSetIterator implements Iterator<String> {
  _BitSetIterator(this._stops, this._chunks);

  final List<String> _stops;
  final List<List<int>?> _chunks;
  int _chunkIndex = 0;
  int _wordIndex = 0;
  int _word = 0;
  int _bit = 0;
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
    while ((_word & 1) == 0) {
      _word >>>= 1;
      _bit++;
    }
    _current = _stops[_bit++];
    _word >>>= 1;
    return true;
  }

  bool _advanceWord() {
    while (_chunkIndex < _chunks.length) {
      final chunk = _chunks[_chunkIndex];
      if (chunk != null) {
        while (_wordIndex < 64) {
          final w = chunk[_wordIndex];
          final wordIndex = _wordIndex++;
          if (w != 0) {
            _word = w;
            _bit = (_chunkIndex << 11) + (wordIndex << 5);
            return true;
          }
        }
      }
      _chunkIndex++;
      _wordIndex = 0;
    }
    return false;
  }
}

bool _sameSelection(Set<String> a, Set<String> b) {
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
      return const <String>{};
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
