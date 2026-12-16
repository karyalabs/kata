// Run from example with dart test -p chrome browser/form_values_test.dart.
@TestOn('browser')
library;

import 'package:kata/kata.dart';
import 'package:test/test.dart';
import 'package:web/web.dart';

import 'main.dart' show BrowserPicker, element;
import 'test_support.dart';

const projects = [Choice('atlas', 'Atlas'), Choice('orbit', 'Orbit')];

void main() {
  setUpAll(showTestFrame);

  late HTMLDivElement root;

  setUp(() {
    root = HTMLDivElement()..id = 'field';
    document.body!.append(root);
    addTearDown(() => root.remove());
    root.append(HTMLButtonElement()..id = 'field-trigger');
    for (final part in ['chips', 'event', 'active', 'selected']) {
      root.append(HTMLDivElement()..id = 'field-$part');
    }
    final popup = HTMLDivElement()
      ..id = 'field-popup'
      ..setAttribute('hidden', '');
    popup.append(HTMLInputElement()..id = 'field-search');
    popup.append(HTMLDivElement()..id = 'field-options');
    popup.append(HTMLDivElement()..id = 'field-status');
    root.append(popup);
  });

  test(
    'a closed trigger reflects the saved selection and subsequent resets',
    () {
      final picker = PickerController(projects, initialSelection: ['orbit']);
      addTearDown(picker.dispose);
      BrowserPicker('field', picker).mount();
      final trigger = element('field-trigger');
      expect(trigger.textContent, 'Orbit');
      expect(element('field-selected').textContent, 'orbit');

      picker.apply(SetSelection(['atlas']));
      expect(trigger.textContent, 'Atlas');
      picker.apply(SetSelection([]));
      expect(trigger.textContent, 'Choose a project');
      expect(picker.state.isOpen, isFalse);
    },
  );

  test('refresh relabels a focused tag and retires its old removal action', () {
    final picker = PickerController(
      projects,
      mode: PickerMode.multiple,
      initialSelection: ['atlas'],
    );
    addTearDown(picker.dispose);
    BrowserPicker('field', picker).mount();
    final chips = element('field-chips');
    final original = chips.firstElementChild! as HTMLButtonElement;
    original.focus();

    picker.replaceItems(const [Choice('atlas', 'Atlas East')]);
    expect(document.activeElement, original);
    expect(original.getAttribute('aria-label'), 'Remove Atlas East');

    picker.replaceItems(const []);
    expect(document.activeElement, element('field-trigger'));
    picker.replaceItems(projects);
    picker.apply(SetSelection(['atlas']));
    final replacement = chips.firstElementChild! as HTMLButtonElement;
    replacement.focus();
    original.click();
    expect(document.activeElement, replacement);
    expect(picker.state.selected, {'atlas'});
    replacement.click();
    expect(picker.state.selected, isEmpty);
  });

  for (final open in [false, true]) {
    final target = open ? 'field-search' : 'field-trigger';
    test('tag focus survives reorder and returns to $target on removal', () {
      final picker = PickerController(
        projects,
        mode: PickerMode.multiple,
        initialSelection: ['atlas', 'orbit'],
      );
      addTearDown(picker.dispose);
      BrowserPicker('field', picker).mount();
      if (open) {
        picker.apply(const OpenPicker());
      }
      final chips = element('field-chips');
      final atlas = chips.firstElementChild! as HTMLButtonElement;
      atlas.focus();
      expect(document.activeElement, atlas);

      picker.apply(SetSelection(['orbit', 'atlas']));
      expect(chips.lastElementChild, atlas);
      expect(document.activeElement, atlas);

      picker.apply(SetSelection(['orbit']));
      expect(document.activeElement, element(target));
      expect(picker.state.isOpen, open);
      expect(chips.childElementCount, 1);
    });
  }
}
