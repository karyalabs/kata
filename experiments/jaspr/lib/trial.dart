import 'dart:async';

import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:kata/kata.dart';
import 'package:universal_web/web.dart' as web;

/// Host controls on either side make traversal and teardown observable.
class Trial extends StatefulComponent {
  const Trial({super.key});

  @override
  State<Trial> createState() => _TrialState();
}

class _TrialState extends State<Trial> {
  bool _showPicker = true;

  @override
  Component build(BuildContext context) {
    return div([
      p(classes: 'brand', [.text('Kata    /    Jaspr')]),
      h1([.text('Switch project')]),
      a(id: 'before', href: '#help', [.text('Keyboard help')]),
      if (_showPicker) const _ProjectPicker(),
      button(
        id: 'after',
        onClick: () => setState(() => _showPicker = !_showPicker),
        [.text(_showPicker ? 'Unmount picker' : 'Mount picker')],
      ),
      p(id: 'help', [
        .text(
          'Type to filter. Use the arrows to move, Enter to choose and Escape to cancel.',
        ),
      ]),
    ]);
  }
}

class _ProjectPicker extends StatefulComponent {
  const _ProjectPicker();

  @override
  State<_ProjectPicker> createState() => _ProjectPickerState();
}

class _ProjectPickerState extends State<_ProjectPicker> {
  final _picker = PickerController(const [
    Choice('atlas', 'Atlas'),
    Choice('lumen', 'Lumen', enabled: false),
    Choice('orbit', 'Orbit'),
  ]);
  final _trigger = GlobalNodeKey<web.HTMLButtonElement>();
  final _editor = GlobalNodeKey<web.HTMLInputElement>();
  StreamSubscription<PickerTransition>? _subscription;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _subscription = _picker.events.listen(_onTransition);
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _picker.dispose();
    super.dispose();
  }

  void _onTransition(PickerTransition event) {
    if (event.outcome != Outcome.changed) {
      return;
    }
    setState(() {});
    if (event.before.isOpen == event.after.isOpen) {
      return;
    }

    // Blur from Tab or an outside click must keep the browser's destination.
    context.binding.addPostFrameCallback(() {
      if (!mounted || !identical(event.after, _picker.state)) {
        return;
      }
      if (event.after.isOpen) {
        _editor.currentNode?.focus();
      } else if (event.origin != Origin.app) {
        _trigger.currentNode?.focus();
      }
    });
  }

  void _onKey(web.Event event) {
    final key = event as web.KeyboardEvent;
    if (key.isComposing ||
        key.ctrlKey ||
        key.altKey ||
        key.metaKey ||
        key.shiftKey) {
      return;
    }
    switch (key.key) {
      case 'ArrowDown':
      case 'ArrowUp':
        key.preventDefault();
        _picker.move(key.key == 'ArrowDown' ? 1 : -1, origin: Origin.keyboard);
      case 'Enter':
        key.preventDefault();
        if (!key.repeat) {
          _picker.commit(origin: Origin.keyboard);
        }
      case 'Escape':
        key.preventDefault();
        _picker.dismiss(origin: Origin.keyboard);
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
      _picker.search(value, origin: Origin.keyboard);
    }
  }

  Component _option(Choice item) {
    final state = _picker.state;
    return div(
      id: 'option-${item.id}',
      classes: state.active == item.id ? 'active' : null,
      attributes: {
        'role': 'option',
        'aria-disabled': '${!item.enabled}',
        'aria-selected': '${state.selected.contains(item.id)}',
      },
      events: {
        'mousedown': (event) => event.preventDefault(),
        if (item.enabled)
          'click': (_) =>
              _picker.commit(target: item.id, origin: Origin.pointer),
      },
      [.text(item.enabled ? item.label : '${item.label} · Archived')],
    );
  }

  Component _search(PickerState state) {
    return input<String>(
      id: 'editor',
      key: _editor,
      attributes: {
        'role': 'combobox',
        'aria-label': 'Search projects',
        'aria-expanded': 'true',
        'aria-controls': 'projects',
        'aria-autocomplete': 'list',
        if (state.active != null)
          'aria-activedescendant': 'option-${state.active}',
        'placeholder': 'Search projects',
        'autocomplete': 'off',
      },
      events: {
        'input': _onInput,
        'compositionend': (_) => _syncQuery(),
        'keydown': _onKey,
        'blur': (_) {
          if (_picker.state.isOpen) {
            _picker.dismiss();
          }
        },
      },
    );
  }

  @override
  Component build(BuildContext context) {
    final state = _picker.state;
    return div(classes: 'picker', [
      button(
        key: _trigger,
        id: 'trigger',
        attributes: {
          'aria-haspopup': 'listbox',
          'aria-expanded': '${state.isOpen}',
          if (state.isOpen) 'hidden': '',
        },
        onClick: () => _picker.open(),
        [.text(_picker.selectedItems.firstOrNull?.label ?? 'Choose a project')],
      ),
      if (state.isOpen) ...[
        _search(state),
        div(
          id: 'projects',
          attributes: const {'role': 'listbox', 'aria-label': 'Projects'},
          state.visible.map(_option).toList(),
        ),
        if (state.visible.isEmpty)
          p(attributes: const {'role': 'status'}, [.text('No projects found')]),
      ],
    ]);
  }
}
