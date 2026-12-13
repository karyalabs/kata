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

PickerController _mount(String id) {
  final root = HTMLDivElement()..id = id;
  document.body!.append(root);
  root.append(HTMLButtonElement()..id = '$id-trigger');
  for (final part in ['event', 'active', 'selected']) {
    root.append(HTMLDivElement()..id = '$id-$part');
  }
  final popup = HTMLDivElement()
    ..id = '$id-popup'
    ..setAttribute('hidden', '');
  popup.append(HTMLInputElement()..id = '$id-search');
  popup.append(HTMLDivElement()..id = '$id-options');
  popup.append(HTMLDivElement()..id = '$id-empty');
  root.append(popup);

  final picker = PickerController(_choices);
  addTearDown(() {
    picker.dispose();
    root.remove();
  });
  BrowserPicker(id, picker).mount();
  return picker;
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

void main() {
  setUpAll(showTestFrame);

  test(
    'duplicate labels keep distinct option references through filtering',
    () {
      final picker = _mount('source');
      picker.open();
      final first = _activeOption('source');
      picker.move(1);
      final last = _activeOption('source');
      expect(first.textContent, last.textContent);
      expect(first.id, isNot(last.id));

      picker.search('dep');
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
      source.open();
      final first = _activeOption('source');
      destination.open();
      expect(_activeOption('destination').id, isNot(first.id));

      destination.search('closed');
      final editor = element('destination-search');
      expect(editor.hasAttribute('aria-activedescendant'), isFalse);
      final disabled = element('destination-options').children.item(1)!;
      expect(disabled.getAttribute('aria-disabled'), 'true');
      (disabled as HTMLElement).click();
      expect(destination.state.selected, isEmpty);
      expect(destination.state.isOpen, isTrue);
    },
  );
}
