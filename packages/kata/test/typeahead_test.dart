import 'package:kata/kata.dart';
import 'package:kata/typeahead.dart';
import 'package:test/test.dart';

void main() {
  late SelectionController controller;
  late ListTypeahead search;

  setUp(() {
    controller = SelectionController(const [
      Choice('a', 'Atlas'),
      Choice('locked', 'Mars', enabled: false),
      Choice('m', ' Mesa'),
      Choice('m2', 'Moon'),
      Choice('o', 'Orbit'),
      Choice('e', 'Étoile'),
    ]);
    search = ListTypeahead(controller);
    addTearDown(controller.dispose);
  });

  bool type(String key, int ms) =>
      search.handle(key, timestamp: Duration(milliseconds: ms));

  test(
    'cycling wraps past disabled rows without disturbing the range anchor',
    () {
      controller.dispatch(
        SelectionAction.toggle,
        target: 'a',
        origin: Origin.keyboard,
      );
      final anchor = controller.state.anchor;

      expect(type('M', 0), isTrue);
      expect(controller.state.active, 'm');
      type('m', 100);
      expect(controller.state.active, 'm2');
      type('m', 200);
      expect(controller.state.active, 'm');
      expect(controller.state.selected, {'a'});
      expect(controller.state.anchor, anchor);
    },
  );

  test('refines in place and retries a missed suffix as a fresh prefix', () {
    type('m', 0);
    type('o', 699);
    expect(controller.state.active, 'm2');
    type('é', 700);
    expect(controller.state.active, 'e');
  });

  test('the timeout boundary and a clock rewind both start fresh', () {
    for (final end in [800, 99]) {
      type('m', 100);
      type('o', end);
      expect(controller.state.active, 'o');
    }
  });

  test('blur and intervening navigation discard a partial prefix', () {
    type('m', 0);
    search.reset();
    type('o', 100);
    expect(controller.state.active, 'o');

    type('m', 200);
    controller.move(-1, origin: Origin.keyboard);
    type('o', 300);
    expect(controller.state.active, 'o');
  });

  test('replacement can move a match before the next key', () {
    expect(type('m', 0), isTrue);
    controller.replaceItems(const [
      Choice('m', 'Mesa'),
      Choice('o', 'Orbit'),
      Choice('locked', 'Other', enabled: false),
      Choice('o2', 'Ocean'),
    ]);

    expect(controller.state.active, 'm');
    expect(type('o', 100), isTrue);
    expect(controller.state.active, 'o');
    expect(type('o', 200), isTrue);
    expect(controller.state.active, 'o2');
  });

  test('a refinement can stay on one row without changing its revision', () {
    expect(type('m', 0), isTrue);
    final revision = controller.state.revision;
    expect(type('e', 100), isTrue);
    expect(type('s', 200), isTrue);
    expect(controller.state.revision, revision);
    expect(type('o', 300), isTrue);
    expect(controller.state.active, 'o');
  });

  test('ignores controls, key names, whitespace and missing matches', () {
    for (final key in ['', ' ', 'ArrowDown', '\u0000', '\u007f', 'z']) {
      expect(type(key, 0), isFalse);
    }
    expect(controller.state.revision, 0);
  });

  test('localized initials cycle past disabled rows and refine in place', () {
    controller.replaceItems(const [
      Choice('a', 'Atlas'),
      Choice('istanbul', 'İstanbul'),
      Choice('ignored', 'Izgara', enabled: false),
      Choice('izmir', 'İzmir'),
      Choice('igdir', ' Iğdır'),
    ]);
    controller.dispatch(SelectionAction.toggle, target: 'a');
    search = ListTypeahead(
      controller,
      normalize: (text) =>
          text.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase(),
    );

    expect(type('i', 0), isTrue);
    expect(controller.state.active, 'istanbul');
    expect(type('İ', 10), isTrue);
    expect(controller.state.active, 'izmir');
    expect(type('i', 20), isTrue);
    expect(controller.state.active, 'istanbul');
    expect(type('z', 30), isTrue);
    expect(controller.state.active, 'izmir');
    expect(type('ı', 40), isTrue);
    expect(controller.state.active, 'igdir');
    expect(controller.state.selected, {'a'});
    expect(controller.state.anchor, 'a');
  });

  test('normalizes the complete prefix and ignores stripped keys', () {
    controller.replaceItems(const [
      Choice('a', 'Aachen'),
      Choice('b', 'Äpfel'),
    ]);
    search = ListTypeahead(
      controller,
      normalize: (text) =>
          text.toLowerCase().replaceAll('-', '').replaceAll('ae', 'ä'),
    );

    expect(type('A', 10), isTrue);
    expect(type('-', 20), isFalse);
    expect(type('e', 30), isTrue);
    expect(controller.state.active, 'b');
  });

  test('a replacement during normalization cannot redirect a match', () {
    controller.dispatch(SelectionAction.highlight, target: 'o');
    search = ListTypeahead(
      controller,
      normalize: (text) {
        if (text == 'Mesa') {
          controller.replaceItems(const [
            Choice('o', 'Other'),
            Choice('m', 'New'),
          ]);
        }
        return text.toLowerCase();
      },
    );
    expect(type('m', 0), isFalse);
    expect(controller.state.active, 'o');
    expect(type('n', 10), isTrue);
    expect(controller.state.active, 'm');
  });

  test('an empty collection cannot consume a key', () {
    final empty = SelectionController([]);
    addTearDown(empty.dispose);
    expect(ListTypeahead(empty).handle('a', timestamp: Duration.zero), isFalse);
    expect(
      () => ListTypeahead(empty, timeout: Duration.zero),
      throwsArgumentError,
    );
  });
}
