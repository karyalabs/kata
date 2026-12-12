import 'dart:js_interop';

import 'package:kata/kata.dart';
import 'package:kata_lab/selection_lab.dart';
import 'package:web/web.dart';

part 'project_picker.dart';

HTMLElement element(String id) => document.getElementById(id)! as HTMLElement;

void main() {
  final view = BrowserLab();
  view.mount();
  element('startup').remove();
  element('lab').removeAttribute('hidden');
  element('projects').focus(FocusOptions(preventScroll: true));
}

/// The browser draws the controls. Selection and permissions live in Dart.
final class BrowserLab {
  final lab = SelectionLab();
  final projects = element('projects');
  final theme = element('theme');
  final systemDark = window.matchMedia('(prefers-color-scheme: dark)');

  void mount() {
    for (final choice in lab.controller.state.items) {
      final row = HTMLDivElement()
        ..id = choice.id
        ..textContent = choice.label
        ..setAttribute('role', 'option')
        ..setAttribute('aria-disabled', '${!choice.enabled}');

      if (choice.enabled) {
        row.onClick.listen((event) {
          projects.focus(FocusOptions(preventScroll: true));
          lab.controller.dispatch(
            event.shiftKey ? SelectionAction.extend : SelectionAction.toggle,
            target: choice.id,
            origin: event.detail == 0 ? Origin.accessibility : Origin.pointer,
          );
        });
      }
      projects.append(row);
    }

    ProjectPicker(lab.controller.state.items).mount();
    projects.onKeyDown.listen(_onKey);
    lab.controller.events.listen((_) => _render());
    element('request').onClick.listen((_) {
      lab.request();
      _renderRequest();
    });

    _setTheme(systemDark.matches);
    theme.onClick.listen(
      (_) => _setTheme(!document.body!.classList.contains('dark')),
    );
    _render();
  }

  void _setTheme(bool dark) {
    document.body!.classList.toggle('dark', dark);
    theme.setAttribute(
      'aria-label',
      dark ? 'Use light theme' : 'Use dark theme',
    );
  }

  void _onKey(KeyboardEvent event) {
    if (event.altKey || event.ctrlKey || event.metaKey || event.isComposing) {
      return;
    }

    final controller = lab.controller;
    final count = controller.state.items.length;
    final delta = switch (event.key) {
      'ArrowUp' => -1,
      'ArrowDown' => 1,
      'Home' => -count,
      'End' => count,
      _ => null,
    };

    if (delta != null) {
      event.preventDefault();
      controller.move(delta, extend: event.shiftKey, origin: Origin.keyboard);
      element(
        controller.state.active!,
      ).scrollIntoView(ScrollIntoViewOptions(block: 'nearest'));
    } else if (event.key == ' ') {
      event.preventDefault();
      if (!event.repeat) {
        controller.dispatch(
          SelectionAction.toggle,
          target: controller.state.active,
          origin: Origin.keyboard,
        );
      }
    }
  }

  void _renderRequest() {
    element('status').textContent = lab.status;
    element('request').textContent = lab.requestLabel;
  }

  void _render() {
    final state = lab.controller.state;
    projects.setAttribute('aria-activedescendant', state.active!);
    for (final choice in state.items) {
      final row = element(choice.id);
      row.classList.toggle('active', choice.id == state.active);
      row.setAttribute(
        'aria-selected',
        '${state.selected.contains(choice.id)}',
      );
    }

    final enabled = state.items.where((choice) => choice.enabled).length;
    element('count').textContent =
        '${state.selected.length} of $enabled selected';
    element('revision').textContent = 'Revision ${state.revision}';
    element('selected').textContent = '[${state.selected.join(', ')}]';
    element('active').textContent = state.active!;
    element('anchor').textContent = state.anchor ?? '—';
    _renderRequest();
    _renderHistory();
  }

  void _renderHistory() {
    final history = element('history');
    history.textContent = lab.history.isEmpty
        ? 'Select a project to record your first event.'
        : '';

    for (final event in lab.history) {
      final row = HTMLDivElement()
        ..textContent =
            '${event.origin.name}  /  ${event.action.name} ${event.target ?? ''}';
      row.append(
        HTMLSpanElement()
          ..textContent = '${event.outcome.name} · rev ${event.after.revision}',
      );
      history.append(row);
    }
  }
}
