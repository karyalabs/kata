import 'dart:js_interop';

import 'package:kata/kata.dart';
import 'package:kata/typeahead.dart';
import 'package:kata_lab/commands.dart';
import 'package:kata_lab/selection_lab.dart';
import 'package:web/web.dart';

part 'browser_picker.dart';

HTMLElement element(String id) => document.getElementById(id)! as HTMLElement;

// The first and last IME keystrokes can fall outside composition events.
// In that case the legacy Process key code is the only signal.
bool _isImeKey(KeyboardEvent event) =>
    event.isComposing || event.keyCode == 229;

void _on<T extends Event>(
  EventTarget target,
  String type,
  void Function(T event) handler,
) {
  target.addEventListener(type, ((Event event) => handler(event as T)).toJS);
}

extension _PromiseThen on JSPromise<JSAny?> {
  external void then(JSFunction onFulfilled, JSFunction onRejected);
}

void main() {
  final view = BrowserLab();
  view.mount();
  element('startup').remove();
  element('lab').removeAttribute('hidden');
  _mountNavigation();
}

void _mountNavigation() {
  // Following the current fragment again does not emit hashchange. Handle
  // that case for both the overview links and the example headings.
  final links = document.querySelectorAll('a[href^="#"]');
  for (var i = 0; i < links.length; i++) {
    final link = links.item(i)! as HTMLAnchorElement;
    _on<MouseEvent>(link, 'click', (event) {
      if (link.hash != window.location.hash ||
          event.button != 0 ||
          event.ctrlKey ||
          event.metaKey ||
          event.shiftKey ||
          event.altKey) {
        return;
      }
      event.preventDefault();
      document.getElementById(link.hash.substring(1))?.scrollIntoView();
      _followLink();
    });
  }

  // Fragment navigation can blur a control after DOMContentLoaded. Wait for
  // the initial jump and respect focus that already belongs to another control.
  window.addEventListener(
    'load',
    ((Event _) {
      _followLink(moveFocus: document.activeElement == document.body);
    }).toJS,
    AddEventListenerOptions(once: true),
  );
  window.addEventListener('hashchange', ((Event _) => _followLink()).toJS);
}

void _followLink({bool moveFocus = true}) {
  final example = switch (window.location.hash) {
    '#picker' || '#picker-trigger' => 'picker',
    '#commands' => 'commands',
    '#tags' => 'tags',
    '#projects' || '#list' => 'list',
    _ => null,
  };
  document.querySelector('nav [aria-current]')?.removeAttribute('aria-current');
  if (example == null) {
    return;
  }
  document
      .querySelector('nav a[href="#$example"]')
      ?.setAttribute('aria-current', 'location');
  if (moveFocus) {
    element(example == 'list' ? 'projects' : '$example-trigger').focus();
  }
}

/// The browser draws the controls. Selection and permissions live in Dart.
final class BrowserLab {
  final lab = SelectionLab();
  late final _typeahead = ListTypeahead(lab.controller);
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
        _on<MouseEvent>(row, 'click', (event) {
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

    final items = lab.controller.state.items;
    BrowserPicker('picker', PickerController(items)).mount();
    BrowserPicker(
      'tags',
      PickerController(items, mode: PickerMode.multiple),
    ).mount();
    BrowserPicker(
      'commands',
      PickerController(labCommands, mode: PickerMode.command),
      onCommand: _runCommand,
    ).mount();

    for (final id in ['list', 'picker', 'commands', 'tags']) {
      _mountInspector(id);
    }
    _on<KeyboardEvent>(projects, 'keydown', _onKey);
    _on<FocusEvent>(projects, 'blur', (_) => _typeahead.reset());
    lab.controller.events.listen((event) {
      _render();
      if (event.origin == Origin.keyboard &&
          document.activeElement == projects) {
        final row = element(event.after.active!);
        row.scrollIntoView(ScrollIntoViewOptions(block: 'nearest'));
      }
    });
    _on<MouseEvent>(element('request'), 'click', (_) {
      lab.request();
      _renderRequest();
    });

    _on<MouseEvent>(element('new-session'), 'click', (_) {
      lab.replaceSession();
      _renderRequest();
    });

    _setTheme(systemDark.matches);
    _on<MouseEvent>(
      theme,
      'click',
      (_) => _setTheme(!document.body!.classList.contains('dark')),
    );
    _render();
  }

  void _runCommand(String id) {
    switch (id) {
      case 'theme':
        _setTheme(!document.body!.classList.contains('dark'));
      case 'clear':
        lab.clearHistory();
        _renderHistory();
        _renderRequest();
    }
  }

  void _mountInspector(String id) {
    final group = element(id);
    final focus = element('$id-focus');
    group.addEventListener(
      'focusin',
      ((FocusEvent event) {
        final target = event.target as HTMLElement;
        focus.textContent =
            target.getAttribute('data-focus') ??
            target.getAttribute('aria-label') ??
            target.localName;
      }).toJS,
    );
    group.addEventListener(
      'focusout',
      ((FocusEvent _) {
        focus.textContent = '—';
      }).toJS,
    );

    final copy = element('$id-copy');
    _on<MouseEvent>(copy, 'click', (_) {
      void failed([JSAny? _]) {
        copy.textContent = 'Select code to copy';
      }

      try {
        window.navigator.clipboard
            .writeText(element('$id-code').textContent!)
            .then(
              (() {
                copy.textContent = 'Copied';
              }).toJS,
              failed.toJS,
            );
      } catch (_) {
        failed();
      }
    });
    _on<FocusEvent>(copy, 'blur', (_) => copy.textContent = 'Copy Dart');
  }

  void _setTheme(bool dark) {
    document.body!.classList.toggle('dark', dark);
    theme.setAttribute(
      'aria-label',
      dark ? 'Use light theme' : 'Use dark theme',
    );
  }

  void _onKey(KeyboardEvent event) {
    if (event.altKey || _isImeKey(event)) {
      return;
    }

    final controller = lab.controller;
    if (event.ctrlKey || event.metaKey) {
      final selectAll =
          event.ctrlKey != event.metaKey &&
          !event.shiftKey &&
          event.key.toLowerCase() == 'a';
      if (selectAll) {
        event.preventDefault();
        if (!event.repeat) {
          controller.dispatch(
            SelectionAction.selectAll,
            origin: Origin.keyboard,
          );
        }
      }
      return;
    }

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
    } else if (event.key == ' ' || (event.key == 'Enter' && !event.shiftKey)) {
      event.preventDefault();
      if (!event.repeat) {
        controller.dispatch(
          event.shiftKey ? SelectionAction.extend : SelectionAction.toggle,
          target: controller.state.active,
          origin: Origin.keyboard,
        );
      }
    } else if (!event.repeat &&
        _typeahead.handle(
          event.key,
          timestamp: Duration(microseconds: (event.timeStamp * 1000).round()),
        )) {
      event.preventDefault();
    }
  }

  void _renderRequest() {
    element('agent-label').textContent = lab.agentLabel;
    final rows = element('agent-items')..textContent = '';
    for (final item in lab.agentView.items) {
      final row = HTMLDivElement();
      row.append(document.createElement('dt')..textContent = item.label);
      row.append(document.createElement('dd')..textContent = item.description);
      rows.append(row);
    }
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
