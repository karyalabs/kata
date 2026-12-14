/// Prefix navigation for focused, non-editable lists.
library;

import 'package:kata/kata.dart';

/// Moves a list cursor without selecting or filtering choices.
///
/// Keep one instance per focus stop. Pass a single printable character and
/// a monotonic timestamp from the host. Exclude modifier shortcuts and IME
/// composition before calling [handle]. Call [reset] when focus leaves.
final class ListTypeahead {
  ListTypeahead(
    this.controller, {
    this.normalize,
    this.timeout = const Duration(milliseconds: 700),
  }) {
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(
        timeout,
        'timeout',
        'Expected a positive duration',
      );
    }
  }

  final SelectionController controller;
  final Duration timeout;

  /// Converts a typed prefix or left-trimmed label to comparable text.
  ///
  /// Defaults to [String.toLowerCase]. Keep this synchronous and pure.
  /// A key that normalizes to an empty string leaves the prefix untouched.
  final String Function(String text)? normalize;

  String _normalize(String text) => normalize?.call(text) ?? text.toLowerCase();

  static const int _indexThreshold = 256;

  String _prefix = '';
  Duration? _lastInput;
  int? _revision;
  int? _matchIndex;
  List<Choice>? _indexedRows;
  final _buckets = <int, _InitialBucket>{};

  /// Discard any pending prefix without changing the cursor.
  void reset() {
    _prefix = '';
    _lastInput = null;
    _revision = null;
    _matchIndex = null;
  }

  /// Returns true if a matching choice handled the key, even at the same ID.
  ///
  /// A new prefix starts after the current choice and wraps once. Additional
  /// letters refine the current match. Repeating a single initial cycles
  /// matching labels. An unmatched refinement retries the newest letter alone.
  bool handle(String character, {required Duration timestamp}) {
    if (character.runes.length != 1 || character.trim().isEmpty) {
      return false;
    }
    final code = character.runes.first;
    if (code < 32 || (code >= 127 && code <= 159)) {
      return false;
    }

    final state = controller.state;
    final last = _lastInput;
    if (last == null ||
        timestamp < last ||
        timestamp - last >= timeout ||
        _revision != state.revision) {
      reset();
    }

    final letter = _normalize(character);
    if (letter.isEmpty) {
      return false;
    }

    // Keep the raw input so a host can normalize across character boundaries.
    final cycle = _prefix.runes.length == 1 && _normalize(_prefix) == letter;
    final refine = _prefix.isNotEmpty && !cycle;
    var prefix = refine ? '$_prefix$character' : character;
    final needle = refine ? _normalize(prefix) : letter;

    // A successful key already located the cursor. Any intervening move
    // or collection replacement invalidates that position via the revision.
    final current =
        _matchIndex ?? state.items.indexWhere((row) => row.id == state.active);
    var index = needle.isEmpty
        ? null
        : _match(state.items, needle, refine ? current : current + 1);
    if (index == null && refine) {
      prefix = character;
      index = _match(state.items, letter, current + 1);
    }
    if (index == null || !identical(controller.state, state)) {
      reset();
      return false;
    }

    controller.dispatch(
      SelectionAction.highlight,
      target: state.items[index].id,
      origin: Origin.keyboard,
    );
    _prefix = prefix;
    _lastInput = timestamp;
    _revision = controller.state.revision;
    _matchIndex = index;
    return true;
  }

  int? _match(List<Choice> rows, String prefix, int start) {
    if (rows.isEmpty) {
      return null;
    }
    final origin = start < 0 || start >= rows.length ? 0 : start;
    if (normalize != null) {
      return _matchCustom(rows, prefix, origin);
    }

    if (!identical(rows, _indexedRows)) {
      _indexedRows = rows;
      _buckets.clear();
    }

    final initial = prefix.codeUnitAt(0);
    final ascii = _isAscii(prefix);
    final bucket = _buckets[initial];
    if (bucket != null && bucket.covers(origin, rows.length)) {
      return bucket.match(rows, prefix, origin, ascii);
    }

    // Avoid allocating an index for nearby matches. If navigation jumped
    // past the indexed portion, start a new scan at the actual cursor.
    final limit = rows.length < _indexThreshold ? rows.length : _indexThreshold;
    for (var offset = 0; offset < limit; offset++) {
      final index = (origin + offset) % rows.length;
      final item = rows[index];
      if (item.enabled && _startsWithIgnoreCase(item.label, prefix, ascii)) {
        return index;
      }
    }
    if (rows.length < _indexThreshold) {
      return null;
    }
    // For a single ASCII initial the first scan ruled out every candidate.
    // Refinements can have skipped rows that share the initial.
    final scanned = ascii && prefix.length == 1 ? limit : 0;
    final next = _InitialBucket(origin, scanned);
    _buckets[initial] = next;
    return next.match(rows, prefix, origin, ascii);
  }

  int? _matchCustom(List<Choice> rows, String prefix, int origin) {
    for (var offset = 0; offset < rows.length; offset++) {
      final index = (origin + offset) % rows.length;
      final item = rows[index];
      if (item.enabled &&
          _normalize(item.label.trimLeft()).startsWith(prefix)) {
        return index;
      }
    }
    return null;
  }

  static bool _isAscii(String text) {
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) >= 128) {
        return false;
      }
    }
    return true;
  }

  static int _skipAsciiWhitespace(String text) {
    var offset = 0;
    while (offset < text.length) {
      final c = text.codeUnitAt(offset);
      if (c != 0x20 && (c < 0x09 || c > 0x0D)) {
        break;
      }
      offset++;
    }
    return offset;
  }

  static int? _firstCharUnit(String label) {
    final offset = _skipAsciiWhitespace(label);
    if (offset >= label.length) {
      return null;
    }
    final c = label.codeUnitAt(offset);
    if (c >= 128) {
      final trimmed = label.trimLeft();
      if (trimmed.isEmpty) {
        return null;
      }
      return trimmed.toLowerCase().codeUnitAt(0);
    }
    return (c >= 65 && c <= 90) ? (c | 32) : c;
  }

  static bool _startsWithIgnoreCase(
    String label,
    String prefix,
    bool asciiPrefix,
  ) {
    if (asciiPrefix) {
      final offset = _skipAsciiWhitespace(label);
      if (offset >= label.length) {
        return false;
      }
      if (label.codeUnitAt(offset) < 128) {
        if (label.length - offset < prefix.length) {
          return false;
        }
        for (var j = 0; j < prefix.length; j++) {
          final c = label.codeUnitAt(offset + j);
          if (c >= 128) {
            return label.trimLeft().toLowerCase().startsWith(prefix);
          }
          if (((c >= 65 && c <= 90) ? (c | 32) : c) != prefix.codeUnitAt(j)) {
            return false;
          }
        }
        return true;
      }
    }
    return label.trimLeft().toLowerCase().startsWith(prefix);
  }
}

/// Rows with one initial, discovered in traversal order from [_origin].
/// Offsets keep the cached matches sorted even when the scan wraps.
final class _InitialBucket {
  _InitialBucket(this._origin, this._scanned);

  final int _origin;
  final _offsets = <int>[];
  int _scanned;

  bool covers(int start, int length) => (start - _origin) % length <= _scanned;

  int? match(List<Choice> rows, String prefix, int start, bool ascii) {
    final length = rows.length;
    final offset = (start - _origin) % length;
    final initial = prefix.codeUnitAt(0);
    final single = ascii && prefix.length == 1;
    final split = _lowerBound(offset);

    bool matches(String label) =>
        single || ListTypeahead._startsWithIgnoreCase(label, prefix, ascii);

    int? cachedMatch(int from, int to) {
      for (var i = from; i < to; i++) {
        final index = (_origin + _offsets[i]) % length;
        if (matches(rows[index].label)) {
          return index;
        }
      }
      return null;
    }

    // Search the known suffix before extending the index. Don't wrap to
    // an earlier match until every unseen row has had a chance to match.
    final known = cachedMatch(split, _offsets.length);
    if (known != null) {
      return known;
    }
    while (_scanned < length) {
      final position = _scanned++;
      final index = (_origin + position) % length;
      final item = rows[index];
      if (!item.enabled ||
          ListTypeahead._firstCharUnit(item.label) != initial) {
        continue;
      }
      _offsets.add(position);
      if (matches(item.label)) {
        return index;
      }
    }
    return cachedMatch(0, split);
  }

  int _lowerBound(int offset) {
    var lo = 0;
    var hi = _offsets.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_offsets[mid] < offset) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}
