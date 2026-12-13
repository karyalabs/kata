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
  String _prefix = '';
  Duration? _lastInput;
  int? _revision;
  int? _matchIndex;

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

    final letter = character.toLowerCase();
    final refine = _prefix.isNotEmpty && _prefix != letter;
    var prefix = refine ? '$_prefix$letter' : letter;

    // A successful key already located the cursor. Any intervening move
    // or collection replacement invalidates that position via the revision.
    final current =
        _matchIndex ?? state.items.indexWhere((row) => row.id == state.active);
    var index = _match(state.items, prefix, refine ? current : current + 1);
    if (index == null && refine) {
      prefix = letter;
      index = _match(state.items, prefix, current + 1);
    }
    if (index == null) {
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
    for (var offset = 0; offset < rows.length; offset++) {
      final index = (start + offset) % rows.length;
      final item = rows[index];
      if (item.enabled &&
          item.label.trimLeft().toLowerCase().startsWith(prefix)) {
        return index;
      }
    }
    return null;
  }
}
