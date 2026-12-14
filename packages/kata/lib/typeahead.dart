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
  Map<int, List<int>>? _buckets;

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

    // State items are immutable; invalidate only when replaced.
    if (!identical(rows, _indexedRows)) {
      _indexedRows = null;
      _buckets = null;
    }
    final asciiPrefix = _isAscii(prefix);
    final cached = _buckets;
    if (cached != null) {
      return _matchIndexed(cached, rows, prefix, origin, asciiPrefix);
    }
    return _matchLinearOrIndex(rows, prefix, origin, asciiPrefix);
  }

  int? _matchCustom(List<Choice> rows, String prefix, int origin) {
    for (var pass = 0; pass < 2; pass++) {
      final from = pass == 0 ? origin : 0;
      final to = pass == 0 ? rows.length : origin;
      for (var i = from; i < to; i++) {
        final item = rows[i];
        if (item.enabled &&
            _normalize(item.label.trimLeft()).startsWith(prefix)) {
          return i;
        }
      }
    }
    return null;
  }

  int? _matchLinearOrIndex(
    List<Choice> rows,
    String prefix,
    int origin,
    bool asciiPrefix,
  ) {
    var visited = 0;
    for (var pass = 0; pass < 2; pass++) {
      final from = pass == 0 ? origin : 0;
      final to = pass == 0 ? rows.length : origin;
      for (var i = from; i < to; i++) {
        final item = rows[i];
        if (item.enabled &&
            _startsWithIgnoreCase(item.label, prefix, asciiPrefix)) {
          return i;
        }
        visited++;
        if (visited >= _indexThreshold) {
          _buildBuckets(rows);
          return _matchIndexed(_buckets!, rows, prefix, origin, asciiPrefix);
        }
      }
    }
    return null;
  }

  void _buildBuckets(List<Choice> rows) {
    final buckets = <int, List<int>>{};
    for (var i = 0; i < rows.length; i++) {
      final item = rows[i];
      if (!item.enabled) {
        continue;
      }
      final unit = _firstCharUnit(item.label);
      if (unit != null) {
        (buckets[unit] ??= []).add(i);
      }
    }
    _indexedRows = rows;
    _buckets = buckets;
  }

  int? _matchIndexed(
    Map<int, List<int>> buckets,
    List<Choice> rows,
    String prefix,
    int origin,
    bool asciiPrefix,
  ) {
    final bucket = buckets[prefix.codeUnitAt(0)];
    if (bucket == null || bucket.isEmpty) {
      return null;
    }

    var lo = 0;
    var hi = bucket.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (bucket[mid] < origin) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final pos = lo == bucket.length ? 0 : lo;

    // Buckets only hold enabled rows keyed by their first trimmed lower code unit.
    if (prefix.length == 1 && asciiPrefix) {
      return bucket[pos];
    }

    for (var pass = 0; pass < 2; pass++) {
      final from = pass == 0 ? pos : 0;
      final to = pass == 0 ? bucket.length : pos;
      for (var i = from; i < to; i++) {
        final index = bucket[i];
        if (_startsWithIgnoreCase(rows[index].label, prefix, asciiPrefix)) {
          return index;
        }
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
    if (!asciiPrefix) {
      return label.trimLeft().toLowerCase().startsWith(prefix);
    }
    final offset = _skipAsciiWhitespace(label);
    if (offset >= label.length) {
      return false;
    }
    if (label.codeUnitAt(offset) >= 128) {
      return label.trimLeft().toLowerCase().startsWith(prefix);
    }
    if (label.length - offset < prefix.length) {
      return false;
    }
    for (var j = 0; j < prefix.length; j++) {
      final c = label.codeUnitAt(offset + j);
      if (c >= 128) {
        return label.trimLeft().toLowerCase().startsWith(prefix);
      }
      final lower = (c >= 65 && c <= 90) ? (c | 32) : c;
      if (lower != prefix.codeUnitAt(j)) {
        return false;
      }
    }
    return true;
  }
}
