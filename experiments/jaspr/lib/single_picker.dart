import 'dart:async';

import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:kata/kata.dart';
import 'package:universal_web/web.dart' as web;

/// The host supplies complete phrases so each language controls word order.
/// The trigger receives the selected label or the prompt when empty.
/// Available counts include only enabled matches. The host owns plural rules.
typedef PickerLabels = ({
  String field,
  String prompt,
  String Function(String value) trigger,
  String editor,
  String placeholder,
  String listbox,
  String Function(String label) disabled,
  String empty,
  String unavailable,
  String Function(int count) available,
});

/// A single-choice view. Its parent owns the controller and its lifetime.
class SinglePicker extends StatefulComponent {
  SinglePicker({
    required this.id,
    required this.labels,
    required this.controller,
  }) : super(key: Key(id)) {
    if (controller.mode != PickerMode.single) {
      throw ArgumentError('SinglePicker requires a single-choice controller');
    }
  }

  final String id;
  final PickerLabels labels;
  final PickerController controller;

  @override
  State<SinglePicker> createState() => _SinglePickerState();
}

class _SinglePickerState extends State<SinglePicker> {
  String _id(String part) => '${component.id}-$part';
  PickerLabels get _labels => component.labels;
  PickerController get _picker => component.controller;

  int _nextOption = 0;
  late Map<String, String> _optionIds;
  final _trigger = GlobalNodeKey<web.HTMLButtonElement>();
  final _editor = GlobalNodeKey<web.HTMLInputElement>();
  StreamSubscription<PickerTransition>? _subscription;
  int _focusRequest = 0;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateComponent(SinglePicker oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.controller != _picker) {
      _focusRequest++;
      _subscription?.cancel();
      _attach();
    }
  }

  void _attach() {
    _indexOptions();
    if (!kIsWeb) {
      return;
    }
    _subscription = _picker.transitions.listen(_onTransition);
    if (_picker.state.isOpen) {
      _syncEditor();
      // Swapping open controllers can reuse the already focused editor.
      context.binding.addPostFrameCallback(_revealActive);
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _onTransition(PickerTransition event) {
    if (event.result != ResultCode.changed) {
      return;
    }
    // Reconcile each refresh, even when Jaspr batches several into one render.
    if (!identical(event.before.items, event.after.items)) {
      _indexOptions(previous: _optionIds);
    }
    setState(() {});
    if (event.after.isOpen && event.before.query != event.after.query) {
      _syncEditor();
    }
    if (event.before.isOpen == event.after.isOpen) {
      // A filter or refresh can move the same active ID to a different row.
      if (event.after.isOpen &&
          (event.before.active != event.after.active ||
              !identical(event.before.visible, event.after.visible))) {
        context.binding.addPostFrameCallback(_revealActive);
      }
      return;
    }

    // A search in the opening turn still needs the new editor to receive focus.
    // Only another open, close or controller swap invalidates the request ID.
    final request = ++_focusRequest;
    if (!event.after.isOpen && event.origin == Origin.app) {
      return;
    }
    final previousFocus = web.document.activeElement;
    context.binding.addPostFrameCallback(() {
      if (!mounted || request != _focusRequest) {
        return;
      }

      // Hiding the trigger or removing the editor can leave focus on the
      // body. A different focused control is a newer destination.
      final current = web.document.activeElement;
      if (current != null &&
          current != previousFocus &&
          current != web.document.body) {
        return;
      }

      if (event.after.isOpen) {
        _editor.currentNode?.focus();
      } else {
        _trigger.currentNode?.focus();
      }
    });
  }

  void _syncEditor() {
    final editor = _editor.currentNode;
    final query = _picker.state.query.text;
    if (editor != null && editor.value != query) {
      editor.value = query;
    }
  }

  void _onKey(web.Event event) {
    final key = event as web.KeyboardEvent;
    // At composition boundaries only the legacy IME key code may be set.
    if (key.isComposing ||
        key.keyCode == 229 ||
        key.ctrlKey ||
        key.altKey ||
        key.metaKey ||
        key.shiftKey) {
      return;
    }
    if (!_picker.state.isOpen) {
      // Focus can return here while the Enter that committed is still down.
      if (key.key == 'Enter' && key.repeat) {
        key.preventDefault();
      }
      if (key.key == 'Select') {
        key.preventDefault();
        if (!key.repeat) {
          _picker.apply(const OpenPicker(), origin: Origin.keyboard);
        }
      }
      return;
    }
    switch (key.key) {
      case 'ArrowDown':
      case 'ArrowUp':
      case 'PageDown':
      case 'PageUp':
        key.preventDefault();
        final outcome = switch (key.key) {
          'PageDown' => _picker.apply(
            MoveActive(by: _rowsPerPage(), countDisabled: true),
            origin: Origin.keyboard,
          ),
          'PageUp' => _picker.apply(
            MoveActive(by: -_rowsPerPage(), countDisabled: true),
            origin: Origin.keyboard,
          ),
          _ => _picker.apply(
            MoveActive(by: key.key == 'ArrowDown' ? 1 : -1),
            origin: Origin.keyboard,
          ),
        };
        if (outcome != ResultCode.changed) {
          // A clamped move has no render to wait for.
          _revealActive();
        }
      case 'Enter':
      case 'Select':
        key.preventDefault();
        if (!key.repeat) {
          _picker.apply(const Commit(), origin: Origin.keyboard);
        }
      case 'Escape':
        key.preventDefault();
        _picker.apply(const DismissPicker(), origin: Origin.keyboard);
    }
  }

  int _rowsPerPage() {
    final options = web.document.getElementById(_id('options'));
    final row = options?.querySelector('.active');
    final height = row?.getBoundingClientRect().height ?? 0;
    final viewport = options?.clientHeight ?? 0;
    return height > 0 && viewport >= height ? viewport ~/ height : 1;
  }

  void _revealActive() {
    if (!mounted || _editor.currentNode != web.document.activeElement) {
      return;
    }
    final id = _editor.currentNode?.getAttribute('aria-activedescendant');
    if (id != null) {
      web.document
          .getElementById(id)
          ?.scrollIntoView(web.ScrollIntoViewOptions(block: 'nearest'));
    }
  }

  void _onInput(web.Event event) {
    if (!(event as web.InputEvent).isComposing) {
      _syncQuery();
    }
  }

  // Some engines finish composition without another input event.
  void _syncQuery() {
    final value = _editor.currentNode?.value;
    final state = _picker.state;
    if (state.isOpen && value != null && value != state.query.text) {
      _picker.apply(Search(value), origin: Origin.keyboard);
    }
  }

  // Keep arbitrary choice IDs out of ARIA references. Only choices that
  // survive a refresh on the same controller retain their references.
  void _indexOptions({Map<String, String> previous = const {}}) {
    final ids = <String, String>{};
    for (final item in _picker.items) {
      ids[item.id] = previous[item.id] ?? _id('option-${_nextOption++}');
    }
    _optionIds = ids;
  }

  Component _option(Choice item) {
    final state = _picker.state;
    final snapshot = state.items;
    return div(
      // A DOM row must never acquire a different choice's click handler.
      key: ValueKey((snapshot, item.id)),
      id: _optionIds[item.id]!,
      classes: state.active == item.id ? 'active' : null,
      attributes: {
        'role': 'option',
        'aria-disabled': '${!item.enabled}',
        'aria-selected': '${state.selected.contains(item.id)}',
      },
      events: {
        'mousedown': (event) => event.preventDefault(),
        if (item.enabled)
          'click': (event) {
            // A refresh can replace the choices before Jaspr removes this row.
            final row = event.currentTarget as web.Element;
            if (!mounted ||
                !row.isConnected ||
                !identical(snapshot, _picker.items)) {
              return;
            }
            _picker.apply(Commit(item.id), origin: Origin.pointer);
          },
      },
      [.text(item.enabled ? item.label : _labels.disabled(item.label))],
    );
  }

  Component _search(PickerState state) {
    return input<String>(
      id: _id('editor'),
      key: _editor,
      value: state.query.text,
      attributes: {
        'role': 'combobox',
        'aria-label': _labels.editor,
        'aria-expanded': 'true',
        'aria-controls': _id('options'),
        'aria-autocomplete': 'list',
        if (state.active != null)
          'aria-activedescendant': _optionIds[state.active]!,
        'placeholder': _labels.placeholder,
        'autocomplete': 'off',
      },
      events: {
        'focus': (_) => _revealActive(),
        'input': _onInput,
        'compositionend': (_) => _syncQuery(),
        'keydown': _onKey,
        'blur': (_) {
          if (_picker.state.isOpen) {
            _picker.apply(const DismissPicker());
          }
        },
      },
    );
  }

  String _resultStatus(PickerState state) {
    if (!state.isOpen) {
      return '';
    }
    if (state.visible.isEmpty) {
      return _labels.empty;
    }
    final count = state.visible.where((item) => item.enabled).length;
    return count == 0 ? _labels.unavailable : _labels.available(count);
  }

  @override
  Component build(BuildContext context) {
    final state = _picker.state;
    final selection =
        _picker.selectedItems.firstOrNull?.label ?? _labels.prompt;
    return div(classes: 'picker', [
      p(classes: 'field-label', [.text(_labels.field)]),
      button(
        key: _trigger,
        type: ButtonType.button,
        id: _id('trigger'),
        attributes: {
          'aria-label': _labels.trigger(selection),
          'aria-haspopup': 'listbox',
          'aria-expanded': '${state.isOpen}',
          if (state.isOpen) 'hidden': '',
        },
        events: {'keydown': _onKey},
        onClick: () => _picker.apply(const OpenPicker()),
        [.text(selection)],
      ),
      if (state.isOpen) ...[
        _search(state),
        div(
          id: _id('options'),
          attributes: {'role': 'listbox', 'aria-label': _labels.listbox},
          state.visible.map(_option).toList(),
        ),
      ],
      // Mount the live region before its first message. Only the empty
      // result needs a visible paragraph alongside the listbox.
      p(
        key: const Key('status'),
        id: _id('status'),
        classes: state.isOpen && state.visible.isEmpty ? null : 'sr-only',
        attributes: const {'role': 'status', 'aria-atomic': 'true'},
        [.text(_resultStatus(state))],
      ),
    ]);
  }
}
