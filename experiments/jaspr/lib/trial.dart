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
  bool _showSource = true;

  @override
  Component build(BuildContext context) {
    return div([
      p(classes: 'brand', [.text('Kata    /    Jaspr')]),
      h1([.text('Compare projects')]),
      a(id: 'before', href: '#help', [.text('Keyboard help')]),
      div(classes: 'fields', [
        if (_showSource) _ProjectPicker(id: 'source', label: 'Source'),
        _ProjectPicker(id: 'destination', label: 'Destination'),
      ]),
      button(
        id: 'after',
        onClick: () => setState(() => _showSource = !_showSource),
        [.text(_showSource ? 'Unmount source' : 'Mount source')],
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
  _ProjectPicker({required this.id, required this.label}) : super(key: Key(id));

  final String id;
  final String label;

  @override
  State<_ProjectPicker> createState() => _ProjectPickerState();
}

class _ProjectPickerState extends State<_ProjectPicker> {
  // Use the same IDs on the server and client, independent of mount order.
  String _id(String part) => '${component.id}-$part';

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
      id: _id('option-${item.id}'),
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
      id: _id('editor'),
      key: _editor,
      attributes: {
        'role': 'combobox',
        'aria-label': '${component.label} project',
        'aria-expanded': 'true',
        'aria-controls': _id('projects'),
        'aria-autocomplete': 'list',
        if (state.active != null)
          'aria-activedescendant': _id('option-${state.active}'),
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
    final selection =
        _picker.selectedItems.firstOrNull?.label ?? 'Choose a project';
    return div(classes: 'picker', [
      p(classes: 'field-label', [.text(component.label)]),
      button(
        key: _trigger,
        id: _id('trigger'),
        attributes: {
          'aria-label': '${component.label} project, $selection',
          'aria-haspopup': 'listbox',
          'aria-expanded': '${state.isOpen}',
          if (state.isOpen) 'hidden': '',
        },
        onClick: () => _picker.open(),
        [.text(selection)],
      ),
      if (state.isOpen) ...[
        _search(state),
        div(
          id: _id('projects'),
          attributes: {
            'role': 'listbox',
            'aria-label': '${component.label} projects',
          },
          state.visible.map(_option).toList(),
        ),
        if (state.visible.isEmpty)
          p(attributes: const {'role': 'status'}, [.text('No projects found')]),
      ],
    ]);
  }
}
