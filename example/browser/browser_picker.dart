part of 'main.dart';

/// One browser adapter for inline choice, modal command and multi-select.
final class BrowserPicker {
  BrowserPicker(this.id, this.controller, {this.onCommand});

  final String id;
  final PickerController controller;
  final void Function(String command)? onCommand;

  // Choice IDs may contain whitespace or punctuation. Keep them in Dart and
  // give each row a stable DOM ID within this picker for ARIA references.
  var _rows = <String, HTMLDivElement>{};
  int _nextOption = 0;
  List<Choice>? _renderedVisible;
  Set<String>? _renderedVisibleIds;
  Set<String> _renderedSelected = const {};
  String? _renderedActive;

  late final root = element(id);
  late final trigger = element('$id-trigger');
  late final input = element('$id-search') as HTMLInputElement;
  late final popup = element('$id-popup');
  late final status = element('$id-status');
  late final options = element('$id-options');

  final _buttons = <String, HTMLButtonElement>{};

  bool get _modal => controller.mode == PickerMode.command;
  bool get _multiple => controller.mode == PickerMode.multiple;
  HTMLDialogElement get _dialog => popup as HTMLDialogElement;

  void mount() {
    controller.transitions.listen(_render);
    _mountOptions();
    _renderSelection();

    _on<MouseEvent>(trigger, 'click', (event) {
      controller.apply(
        const OpenPicker(),
        origin: event.detail == 0 ? Origin.keyboard : Origin.pointer,
      );
    });

    _on<KeyboardEvent>(root, 'keydown', _onKey);
    _on<FocusEvent>(input, 'focus', (_) => _revealActive());
    _on<Event>(input, 'input', (event) {
      if (event.isA<InputEvent>() && (event as InputEvent).isComposing) {
        return;
      }
      _syncQuery();
    });
    input.addEventListener('compositionend', ((Event _) => _syncQuery()).toJS);

    if (_modal) {
      _on<MouseEvent>(
        element('$id-close'),
        'click',
        (_) => controller.apply(const DismissPicker()),
      );
      _dialog.addEventListener(
        'cancel',
        ((Event event) {
          event.preventDefault();
          controller.apply(const DismissPicker(), origin: Origin.keyboard);
        }).toJS,
      );
      _on<MouseEvent>(_dialog, 'click', (event) {
        if (event.target == _dialog) {
          controller.apply(const DismissPicker(), origin: Origin.pointer);
        }
      });
    } else {
      root.addEventListener('focusout', _onExit.toJS);
    }

    // Attaching an open field restores its snapshot without replaying open.
    // Only a modal must move focus inside the newly mounted surface.
    final state = controller.state;
    if (state.isOpen) {
      input.value = state.query.text;
      element('$id-active').textContent = state.active ?? '—';
      _showPopup(true, focusEditor: _modal);
      _renderOptions(state, forceScroll: false);
    }
  }

  // The final input can precede compositionend and still be composing.
  // Other engines send another input afterwards for the same value.
  void _syncQuery() {
    final state = controller.state;
    if (state.isOpen && input.value != state.query.text) {
      controller.apply(Search(input.value), origin: Origin.keyboard);
    }
  }

  void _onExit(FocusEvent event) {
    if (!controller.state.isOpen) {
      return;
    }
    final destination = event.relatedTarget;
    if (destination != null &&
        destination.isA<Node>() &&
        root.contains(destination as Node)) {
      return;
    }
    controller.apply(const DismissPicker());
  }

  void _mountOptions() {
    // Keep the editor mounted and preserve ARIA IDs for surviving choices.
    // A removed ID gets a fresh reference if it returns in a later refresh.
    final previous = _rows;
    _rows = {};
    _renderedVisible = controller.items;
    _renderedVisibleIds = null;
    _renderedSelected = const {};
    _renderedActive = null;
    options.textContent = '';
    for (final item in controller.items) {
      final reference = previous[item.id]?.id ?? '$id-option-${_nextOption++}';
      final row = _buildOption(item, reference);
      _rows[item.id] = row;
      options.append(row);
    }
  }

  HTMLDivElement _buildOption(Choice item, String reference) {
    final row = HTMLDivElement()
      ..id = reference
      ..textContent = item.label
      ..setAttribute('role', 'option')
      ..setAttribute('aria-selected', 'false')
      ..setAttribute('aria-disabled', '${!item.enabled}');

    // Preserve editor focus through the click, including disabled options.
    _on<MouseEvent>(row, 'mousedown', (event) => event.preventDefault());
    if (item.enabled) {
      _on<MouseEvent>(row, 'click', (event) {
        // A queued click can outlive the row, even when its ID is reused.
        if (_rows[item.id] != row) {
          return;
        }
        controller.apply(
          Commit(item.id),
          origin: event.detail == 0 ? Origin.accessibility : Origin.pointer,
        );
        if (_multiple) {
          input.focus();
        }
      });
    }
    return row;
  }

  void _onKey(KeyboardEvent event) {
    if (_isImeKey(event) || event.ctrlKey || event.altKey || event.metaKey) {
      return;
    }

    if (!controller.state.isOpen) {
      if (event.target != trigger) {
        return;
      }
      // Commit, close and tag removal can return focus to the trigger
      // before Enter is released. Its native repeat click would reopen it.
      if (event.key == 'Enter' && event.repeat) {
        event.preventDefault();
      }
      if (event.key == 'Select' && !event.shiftKey) {
        event.preventDefault();
        if (!event.repeat) {
          controller.apply(const OpenPicker(), origin: Origin.keyboard);
        }
      }
      return;
    }

    // Native dialogs can send Tab to browser chrome between the last and
    // first controls. Mirror the Flutter dialog's two-control focus cycle.
    if (_modal && event.key == 'Tab') {
      event.preventDefault();
      final close = element('$id-close');
      final next = event.target == input ? close : input;
      next.focus();
      return;
    }
    if (event.shiftKey) {
      return;
    }

    if (event.key == 'Escape') {
      event.preventDefault();
      controller.apply(const DismissPicker(), origin: Origin.keyboard);
      trigger.focus();
      return;
    }
    if (event.target != input) {
      return;
    }

    switch (event.key) {
      case 'ArrowDown':
      case 'ArrowUp':
        event.preventDefault();
        controller.apply(
          MoveActive(by: event.key == 'ArrowDown' ? 1 : -1),
          origin: Origin.keyboard,
        );
      case 'PageDown':
      case 'PageUp':
        event.preventDefault();
        final height =
            _rows[controller.state.active]?.getBoundingClientRect().height ?? 0;
        final viewport = options.clientHeight;
        final count = height > 0 && viewport >= height ? viewport ~/ height : 1;
        controller.apply(
          MoveActive(
            by: event.key == 'PageDown' ? count : -count,
            countDisabled: true,
          ),
          origin: Origin.keyboard,
        );
      case 'Enter':
      case 'Select':
        event.preventDefault();
        if (!event.repeat && controller.state.active != null) {
          controller.apply(const Commit(), origin: Origin.keyboard);
        }
    }
  }

  void _render(PickerTransition event) {
    final state = event.after;
    element('$id-event').textContent =
        '${event.origin.name} / ${event.intent?.type ?? 'replace'} · '
        '${event.result.name} · rev ${state.revision}';
    element('$id-active').textContent = state.active ?? '—';

    final replaced = !identical(event.before.items, state.items);
    if (replaced) {
      _mountOptions();
    }
    if (state.isOpen &&
        event.before.query != state.query &&
        input.value != state.query.text) {
      input.value = state.query.text;
    }
    if (event.before.isOpen != state.isOpen) {
      _showPopup(state.isOpen);
    }
    if (replaced || event.before.selected != state.selected) {
      _renderSelection();
    }
    if (controller.mode == PickerMode.command && event.committed != null) {
      final command = event.committed!;
      onCommand!(command);
      element('$id-result').textContent = controller.items
          .firstWhere((item) => item.id == command)
          .label;
    }
    if (state.isOpen) {
      _renderOptions(
        state,
        forceScroll:
            event.intent is MoveActive ||
            !identical(state.visible, _renderedVisible),
      );
    } else if (event.before.isOpen) {
      if (_renderedActive != null) {
        _rows[_renderedActive]?.classList.remove('active');
        _renderedActive = null;
      }
      status.textContent = '';
      input.value = '';
      input.removeAttribute('aria-activedescendant');
      if (event.intent is Commit) {
        trigger.focus();
      }
    }
  }

  void _showPopup(bool open, {bool focusEditor = true}) {
    if (_modal) {
      if (open) {
        _dialog.showModal();
        input.focus();
      } else {
        _dialog.close();
      }
    } else {
      // Move the input into the tab order before hiding the focused opener.
      popup.toggleAttribute('hidden', !open);
      if (open && focusEditor) {
        input.focus();
      }
      trigger.toggleAttribute('hidden', open);
    }
  }

  void _renderSelection() {
    final ids = controller.state.selected;
    element('$id-selected').textContent = ids.isEmpty ? '—' : ids.join(', ');
    if (_multiple) {
      _renderTags();
    } else if (!_modal) {
      trigger.textContent =
          controller.selectedItems.firstOrNull?.label ?? 'Choose a project';
    }
  }

  void _renderTags() {
    final tags = element('$id-chips');
    final selected = controller.state.selected;
    _buttons.removeWhere((id, button) {
      if (selected.contains(id)) {
        return false;
      }
      if (button == document.activeElement) {
        final destination = controller.state.isOpen ? input : trigger;
        destination.focus();
      }
      button.remove();
      return true;
    });

    // Moving the focused button, even within this container, can fire blur
    // during synchronous dispatch. Place its siblings around it instead.
    final focused = document.activeElement;
    Node? anchor = focused?.parentNode == tags ? focused : null;
    for (final item in controller.selectedItems) {
      final button = _buttons.putIfAbsent(item.id, () => _tagButton(item.id));
      button.textContent = '${item.label}  ×';
      button.setAttribute('aria-label', 'Remove ${item.label}');
      if (button == anchor) {
        anchor = null;
      } else {
        tags.insertBefore(button, anchor);
      }
    }
  }

  HTMLButtonElement _tagButton(String itemId) {
    final button = HTMLButtonElement()..type = 'button';
    void remove(Origin origin) {
      if (_buttons[itemId] != button) {
        return;
      }
      final destination = controller.state.isOpen ? input : trigger;
      destination.focus();
      controller.apply(RemoveTag(itemId), origin: origin);
    }

    _on<MouseEvent>(
      button,
      'click',
      (event) =>
          remove(event.detail == 0 ? Origin.accessibility : Origin.pointer),
    );
    _on<KeyboardEvent>(button, 'keydown', (event) {
      if (event.key == 'Delete' || event.key == 'Backspace') {
        event.preventDefault();
        remove(Origin.keyboard);
      }
    });
    return button;
  }

  // The active descendant already announces individual options. Keep this
  // region mounted and leave its text alone when only the cursor moves.
  void _renderStatus(PickerState state) {
    final count = state.visible.length;
    final message = switch (count) {
      0 => 'No matches',
      _ when state.active == null => 'No available matches',
      1 => '1 match',
      _ => '$count matches',
    };
    if (status.textContent != message) {
      status.classList.toggle('visually-hidden', count != 0);
      status.textContent = message;
    }
  }

  void _renderOptions(PickerState state, {required bool forceScroll}) {
    _renderStatus(state);
    _syncVisibility(state);
    _syncSelected(state);
    _syncActive(state, forceScroll: forceScroll);
  }

  void _syncVisibility(PickerState state) {
    if (identical(state.visible, _renderedVisible)) {
      return;
    }
    final previous = _renderedVisible!;
    final previousIds =
        _renderedVisibleIds ?? <String>{for (final item in previous) item.id};
    final visibleIds = <String>{for (final item in state.visible) item.id};
    for (final item in previous) {
      if (!visibleIds.contains(item.id)) {
        _rows[item.id]?.setAttribute('hidden', '');
      }
    }
    for (final item in state.visible) {
      if (!previousIds.contains(item.id)) {
        _rows[item.id]?.removeAttribute('hidden');
      }
    }
    _renderedVisible = state.visible;
    _renderedVisibleIds = visibleIds;
  }

  void _syncSelected(PickerState state) {
    if (identical(state.selected, _renderedSelected)) {
      return;
    }
    for (final id in _renderedSelected) {
      if (!state.selected.contains(id)) {
        _rows[id]?.setAttribute('aria-selected', 'false');
      }
    }
    for (final id in state.selected) {
      if (!_renderedSelected.contains(id)) {
        _rows[id]?.setAttribute('aria-selected', 'true');
      }
    }
    _renderedSelected = state.selected;
  }

  void _syncActive(PickerState state, {required bool forceScroll}) {
    final changed = state.active != _renderedActive;
    if (changed) {
      if (_renderedActive != null) {
        _rows[_renderedActive]?.classList.remove('active');
      }
      if (state.active == null) {
        input.removeAttribute('aria-activedescendant');
      } else {
        final row = _rows[state.active]!;
        row.classList.add('active');
        input.setAttribute('aria-activedescendant', row.id);
      }
      _renderedActive = state.active;
    } else if (state.active == null) {
      if (input.hasAttribute('aria-activedescendant')) {
        input.removeAttribute('aria-activedescendant');
      }
    }
    if (changed || forceScroll) {
      _revealActive();
    }
  }

  void _revealActive() {
    // A refresh can move an option while another control owns focus.
    if (document.activeElement == input) {
      _rows[_renderedActive]?.scrollIntoView(
        ScrollIntoViewOptions(block: 'nearest'),
      );
    }
  }
}
