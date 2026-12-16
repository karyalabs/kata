@TestOn('browser')
library;

import 'package:kata/kata.dart';
import 'package:test/test.dart';
import 'package:web/web.dart';

import 'main.dart' show BrowserPicker, element;
import 'test_support.dart';

const _choices = [
  Choice('north west', 'Depot'),
  Choice('north%20west', 'Closed', enabled: false),
  Choice('駅 / #2', 'Depot'),
];

PickerController _mount(
  String id, {
  PickerMode mode = PickerMode.single,
  List<Choice> choices = _choices,
  void Function(PickerController)? beforeMount,
}) {
  final root = HTMLDivElement()..id = id;
  document.body!.append(root);
  root.append(HTMLButtonElement()..id = '$id-trigger');
  for (final part in ['chips', 'event', 'active', 'selected']) {
    root.append(HTMLDivElement()..id = '$id-$part');
  }
  final popup = HTMLDivElement()
    ..id = '$id-popup'
    ..setAttribute('hidden', '');
  popup.append(HTMLInputElement()..id = '$id-search');
  popup.append(HTMLDivElement()..id = '$id-options');
  popup.append(HTMLDivElement()..id = '$id-status');
  root.append(popup);

  final picker = PickerController(choices, mode: mode);
  addTearDown(() {
    picker.dispose();
    root.remove();
  });
  beforeMount?.call(picker);
  BrowserPicker(id, picker).mount();
  return picker;
}

void _expectDomMatchesState(String id, PickerController picker) {
  final state = picker.state;
  final input = element('$id-search');
  final rows = element('$id-options').children;
  expect(rows.length, state.items.length);

  final visibleIds = {for (final item in state.visible) item.id};
  String? expectedActiveRef;
  for (var i = 0; i < state.items.length; i++) {
    final choice = state.items[i];
    final row = rows.item(i)! as HTMLElement;
    expect(
      row.classList.contains('active'),
      state.isOpen && state.active == choice.id,
    );
    if (state.isOpen) {
      expect(row.hasAttribute('hidden'), !visibleIds.contains(choice.id));
      expect(
        row.getAttribute('aria-selected'),
        '${state.selected.contains(choice.id)}',
      );
    }
    if (state.isOpen && state.active == choice.id) {
      expectedActiveRef = row.id;
    }
  }
  expect(input.getAttribute('aria-activedescendant'), expectedActiveRef);
}

HTMLElement _activeOption(String id) {
  final input = element('$id-search');
  final reference = input.getAttribute('aria-activedescendant')!;
  expect(reference, isNot(matches(RegExp(r'\s'))));
  final row = element(reference);
  expect(element('$id-options').contains(row), isTrue);
  expect(row.getAttribute('role'), 'option');
  expect(row.hasAttribute('hidden'), isFalse);
  return row;
}

HTMLButtonElement _focusOutside() {
  final outside = HTMLButtonElement();
  document.body!.append(outside);
  addTearDown(() => document.body!.removeChild(outside));
  outside.focus();
  return outside;
}

void main() {
  setUpAll(showTestFrame);

  test('mount restores an open search without taking focus', () {
    final outside = _focusOutside();

    final picker = _mount(
      'source',
      beforeMount: (controller) {
        controller.apply(const OpenPicker());
        controller.apply(const Search('dep'));
        controller.apply(const MoveActive(by: 1));
      },
    );

    final editor = element('source-search') as HTMLInputElement;
    expect(document.activeElement, outside);
    expect(element('source-popup').hidden, isFalse);
    expect(element('source-trigger').hidden, isTrue);
    expect(editor.value, 'dep');
    expect(element('source-status').textContent, '2 matches');
    expect(element('source-active').textContent, '駅 / #2');
    _expectDomMatchesState('source', picker);

    editor.focus();
    _activeOption('source').click();
    expect(picker.state.selected.single, '駅 / #2');
    expect(document.activeElement, element('source-trigger'));
  });

  test('refresh waits for editor focus before revealing a moved option', () {
    final outside = _focusOutside();
    final picker = _mount(
      'source',
      beforeMount: (controller) {
        controller.apply(const OpenPicker());
      },
    );
    final options = element('source-options');
    options.style
      ..height = '24px'
      ..overflow = 'auto'
      ..lineHeight = '24px';

    picker.replaceItems(_choices.reversed);
    expect(document.activeElement, outside);
    expect(options.scrollTop, 0);
    element('source-search').focus();
    expect(options.scrollTop, greaterThan(0));
    expect(_activeOption('source').textContent, 'Depot');
  });

  test(
    'refresh updates one status without repeating cursor movement',
    () async {
      final picker = _mount('source');
      final status = element('source-status');
      picker.apply(const OpenPicker());
      expect(status.textContent, '3 matches');
      final announcement = status.firstChild;
      picker.apply(const MoveActive(by: 1));
      expect(status.firstChild, same(announcement));

      picker.apply(const Search('closed'));
      expect(status.textContent, 'No available matches');
      await picker.refreshItems(
        Future.value(const [Choice('new', 'Closed road')]),
      );
      expect(status.textContent, '1 match');
      expect(document.activeElement, element('source-search'));

      picker.apply(const Search('private'));
      expect(status.textContent, 'No matches');
      expect(status.classList.contains('visually-hidden'), isFalse);
      picker.apply(const DismissPicker());
      expect(status.textContent, isEmpty);
      picker.apply(const OpenPicker());
      expect(status.textContent, '1 match');
    },
  );

  test(
    'refresh keeps the editor and reconciles filtered rows in order',
    () async {
      final picker = _mount('source');
      picker.apply(const OpenPicker());
      final editor = element('source-search') as HTMLInputElement;
      final first = _activeOption('source');
      picker.apply(const Search('dep'));

      await picker.refreshItems(
        Future.value(const [
          Choice('駅 / #2', 'Depot East'),
          Choice('added #3', 'Depot West'),
          Choice('north west', 'Depot North', enabled: false),
          Choice('hidden', 'Airport'),
        ]),
      );

      expect(document.activeElement, editor);
      expect(editor.value, 'dep');
      final options = element('source-options');
      expect(options.childElementCount, 4);
      final active = _activeOption('source');
      expect(active, options.firstElementChild);
      expect(active.textContent, 'Depot East');
      final disabled = options.children.item(2)! as HTMLElement;
      expect(disabled.id, first.id);
      expect(disabled.getAttribute('aria-disabled'), 'true');
      disabled.click();
      expect(picker.state.selected, isEmpty);
      expect(options.lastElementChild!.hasAttribute('hidden'), isTrue);

      picker.apply(const MoveActive(by: 1));
      final added = _activeOption('source');
      expect(added.textContent, 'Depot West');
      added.click();
      expect(picker.state.selected, {'added #3'});
    },
  );

  test(
    'a detached option cannot commit a reused ID after an empty refresh',
    () {
      final picker = _mount('source');
      picker.apply(const OpenPicker());
      final original = _activeOption('source');

      picker.replaceItems(const []);
      expect(element('source-options').childElementCount, 0);
      expect(
        element('source-search').hasAttribute('aria-activedescendant'),
        isFalse,
      );
      expect(element('source-status').hasAttribute('hidden'), isFalse);

      picker.replaceItems(const [Choice('north west', 'Replacement')]);
      original.click();
      expect(picker.state.isOpen, isTrue);
      expect(picker.state.selected, isEmpty);
      final replacement = _activeOption('source');
      expect(replacement.id, isNot(original.id));
      replacement.click();
      expect(picker.state.selected, {'north west'});
    },
  );

  test(
    'closed refresh updates a saved label and enables a former disabled row',
    () {
      final picker = _mount('source');
      picker.apply(SetSelection(['north west']));
      picker.replaceItems(const [
        Choice('north west', 'Updated depot'),
        Choice('north%20west', 'Open'),
      ]);
      expect(element('source-trigger').textContent, 'Updated depot');

      picker.apply(const OpenPicker());
      expect(_activeOption('source').textContent, 'Updated depot');
      picker.apply(const MoveActive(by: 1));
      final enabled = _activeOption('source');
      expect(enabled.getAttribute('aria-disabled'), 'false');
      enabled.click();
      expect(picker.state.selected, {'north%20west'});
    },
  );

  test(
    'duplicate labels keep distinct option references through filtering',
    () {
      final picker = _mount('source');
      picker.apply(const OpenPicker());
      final first = _activeOption('source');
      picker.apply(const MoveActive(by: 1));
      final last = _activeOption('source');
      expect(first.textContent, last.textContent);
      expect(first.id, isNot(last.id));

      picker.apply(const Search('dep'));
      expect(_activeOption('source'), last);
      last.click();
      expect(picker.state.selected, {'駅 / #2'});
      expect(document.activeElement, element('source-trigger'));
    },
  );

  test(
    'independent fields use distinct references and clear disabled matches',
    () {
      final source = _mount('source');
      final destination = _mount('destination');
      source.apply(const OpenPicker());
      final first = _activeOption('source');
      destination.apply(const OpenPicker());
      expect(_activeOption('destination').id, isNot(first.id));

      destination.apply(const Search('closed'));
      final editor = element('destination-search');
      expect(editor.hasAttribute('aria-activedescendant'), isFalse);
      final disabled = element('destination-options').children.item(1)!;
      expect(disabled.getAttribute('aria-disabled'), 'true');
      (disabled as HTMLElement).click();
      expect(destination.state.selected, isEmpty);
      expect(destination.state.isOpen, isTrue);
    },
  );

  test('DOM visibility, selection and active attributes stay exact across diff updates', () {
    final picker = _mount(
      'diff',
      mode: PickerMode.multiple,
      choices: const [
        Choice('atlas', 'Atlas'),
        Choice('orbit', 'Orbit'),
        Choice('lumen', 'Lumen', enabled: false),
        Choice('mesa', 'Mesa'),
      ],
    );

    picker.apply(const OpenPicker());
    _expectDomMatchesState('diff', picker);

    picker.apply(const MoveActive(by: 1));
    _expectDomMatchesState('diff', picker);

    picker.apply(const Commit());
    _expectDomMatchesState('diff', picker);

    picker.apply(const Search('e'));
    _expectDomMatchesState('diff', picker);

    picker.apply(const Search('mes'));
    _expectDomMatchesState('diff', picker);

    picker.apply(const Search('lumen'));
    _expectDomMatchesState('diff', picker);

    picker.apply(const Search('xyz'));
    _expectDomMatchesState('diff', picker);

    // Remove a hidden selection while filtered, then widen again.
    picker.apply(const RemoveTag('orbit'));
    picker.apply(const Search(''));
    _expectDomMatchesState('diff', picker);

    picker.apply(const Commit('atlas'));
    picker.apply(const DismissPicker());
    _expectDomMatchesState('diff', picker);

    // Selection edits while closed still sync attributes on reopen.
    picker.apply(SetSelection(['mesa']));
    picker.apply(const OpenPicker());
    _expectDomMatchesState('diff', picker);

    picker.replaceItems(const [Choice('lumen', 'Lumen', enabled: false)]);
    _expectDomMatchesState('diff', picker);

    picker.replaceItems(const [
      Choice('mesa', 'Mesa Updated'),
      Choice('nova', 'Nova'),
    ]);
    _expectDomMatchesState('diff', picker);
  });
}
