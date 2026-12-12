part of 'main.dart';

/// One tab stop, shared by the closed trigger and the open editor.
final class ProjectPicker {
  ProjectPicker(Iterable<Choice> items) : controller = PickerController(items);

  final PickerController controller;
  final trigger = element('picker-trigger');
  final popup = element('picker-popup');
  final input = element('picker-search') as HTMLInputElement;
  final options = element('picker-options');

  void mount() {
    controller.events.listen(_render);
    trigger.onClick.listen((event) {
      controller.open(
        origin: event.detail == 0 ? Origin.keyboard : Origin.pointer,
      );
      input.focus();
    });

    input.onKeyDown.listen(_onKey);
    input.onInput.listen((event) {
      if (event.isA<InputEvent>() && (event as InputEvent).isComposing) {
        return;
      }
      controller.search(input.value, origin: Origin.keyboard);
    });

    // Let native traversal choose the destination before hiding the editor.
    input.onBlur.listen((_) {
      if (controller.state.isOpen) {
        controller.dismiss();
      }
    });

    for (final item in controller.items) {
      final row = HTMLDivElement()
        ..id = 'option-${item.id}'
        ..textContent = item.label
        ..setAttribute('role', 'option')
        ..setAttribute('aria-disabled', '${!item.enabled}');

      // Keep the editor focused until the click commits the option.
      row.onMouseDown.listen((event) => event.preventDefault());
      if (item.enabled) {
        row.onClick.listen((event) {
          controller.commit(
            target: item.id,
            origin: event.detail == 0 ? Origin.accessibility : Origin.pointer,
          );
          trigger.focus();
        });
      }
      options.append(row);
    }
  }

  void _onKey(KeyboardEvent event) {
    if (event.isComposing ||
        event.ctrlKey ||
        event.altKey ||
        event.metaKey ||
        event.shiftKey) {
      return;
    }

    switch (event.key) {
      case 'ArrowDown':
      case 'ArrowUp':
        event.preventDefault();
        controller.move(
          event.key == 'ArrowDown' ? 1 : -1,
          origin: Origin.keyboard,
        );
      case 'Escape':
        event.preventDefault();
        controller.dismiss(origin: Origin.keyboard);
        trigger.focus();
      case 'Enter':
        event.preventDefault();
        if (!event.repeat && controller.state.active != null) {
          controller.commit(origin: Origin.keyboard);
          trigger.focus();
        }
    }
  }

  void _render(PickerTransition event) {
    final state = event.after;
    element('picker-event').textContent =
        '${event.origin.name} / ${event.action.name} · ${event.outcome.name} · rev ${state.revision}';
    trigger.toggleAttribute('hidden', state.isOpen);
    popup.toggleAttribute('hidden', !state.isOpen);
    if (!state.isOpen) {
      input.value = '';
      input.removeAttribute('aria-activedescendant');
      final chosen = controller.items.where(
        (item) => state.selected.contains(item.id),
      );
      trigger.textContent = chosen.firstOrNull?.label ?? 'Choose a project';
      return;
    }

    element('picker-empty').toggleAttribute('hidden', state.visible.isNotEmpty);
    for (final item in controller.items) {
      final row = element('option-${item.id}');
      row.toggleAttribute('hidden', !state.visible.contains(item));
      row.classList.toggle('active', state.active == item.id);
      row.setAttribute('aria-selected', '${state.selected.contains(item.id)}');
    }

    if (state.active == null) {
      input.removeAttribute('aria-activedescendant');
    } else {
      final row = element('option-${state.active}');
      input.setAttribute('aria-activedescendant', row.id);
      row.scrollIntoView(ScrollIntoViewOptions(block: 'nearest'));
    }
  }
}
