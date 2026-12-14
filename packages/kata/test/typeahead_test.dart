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

  test('sparse matches and unmatched keys work across indexed large lists', () {
    const size = 400;
    const lastMatch = size - 2;
    controller.replaceItems([
      for (var i = 0; i < size; i++)
        Choice('$i', switch (i) {
          1 => 'Zebra',
          lastMatch => 'Zenith',
          _ => 'Alpha $i',
        }),
    ]);

    // A complete miss can be reused on the next press.
    expect(type('q', 0), isFalse);
    expect(type('q', 100), isFalse);

    // A different initial discovers its own matches.
    expect(type('z', 200), isTrue);
    expect(controller.state.active, '1');
    expect(type('z', 300), isTrue);
    expect(controller.state.active, '${size - 2}');
    expect(type('z', 400), isTrue);
    expect(controller.state.active, '1');
  });

  test(
    'a partial index searches unseen rows before wrapping to a cached hit',
    () {
      controller.replaceItems([
        for (var i = 0; i < 900; i++)
          Choice('$i', switch (i) {
            30 => 'Zulu',
            557 => 'Zebra',
            600 => 'Zero',
            700 => 'Zenith',
            _ => 'Atlas',
          }, enabled: i != 600),
      ]);
      controller.dispatch(SelectionAction.highlight, target: '300');
      expect(type('z', 0), isTrue);
      expect(controller.state.active, '557');
      expect(type('z', 100), isTrue);
      expect(controller.state.active, '700');
      expect(type('z', 200), isTrue);
      expect(controller.state.active, '30');
      expect(type('z', 300), isTrue);
      expect(controller.state.active, '557');
      expect(type('u', 400), isTrue);
      expect(controller.state.active, '30');
    },
  );

  test('a refinement indexes skipped initials for later cycling', () {
    controller.replaceItems([
      const Choice('start', 'Start'),
      const Choice('near', 'Zebra'),
      for (var i = 0; i < 400; i++) Choice('$i', 'Alpha'),
      const Choice('far', 'Zulu'),
    ]);
    expect(type('z', 0), isTrue);
    expect(type('u', 100), isTrue);
    expect(controller.state.active, 'far');
    expect(type('z', 900), isTrue);
    expect(controller.state.active, 'near');
  });

  test('jumping beyond a partial index starts at the new cursor', () {
    controller.replaceItems([
      for (var i = 0; i < 1200; i++)
        Choice('$i', i == 300 || i == 1000 ? 'Zebra' : 'Alpha'),
    ]);
    expect(type('z', 0), isTrue);
    expect(controller.state.active, '300');
    controller.dispatch(SelectionAction.highlight, target: '600');
    expect(type('z', 100), isTrue);
    expect(controller.state.active, '1000');
    expect(type('z', 200), isTrue);
    expect(controller.state.active, '300');
  });

  test('indexed lookups wrap from the end to index zero', () {
    const size = 350;
    controller.replaceItems([
      const Choice('0', 'Zulu'),
      for (var i = 1; i < size - 1; i++) Choice('$i', 'Alpha $i'),
      Choice('${size - 1}', 'Zero'),
    ]);

    expect(type('z', 0), isTrue);
    controller.dispatch(SelectionAction.highlight, target: '${size - 1}');

    expect(type('z', 100), isTrue);
    expect(controller.state.active, '0');
    expect(type('z', 200), isTrue);
    expect(controller.state.active, '${size - 1}');
  });

  test('matches labels with ASCII and non-ASCII leading whitespace', () {
    const size = 350;
    controller.replaceItems([
      const Choice('spaces', '   Delta'),
      const Choice('tabs', '\t\nEcho'),
      const Choice('nbsp', '\u00A0Foxtrot'),
      for (var i = 0; i < size; i++) Choice('$i', 'Alpha $i'),
    ]);

    expect(type('d', 0), isTrue);
    expect(controller.state.active, 'spaces');
    expect(type('e', 800), isTrue);
    expect(controller.state.active, 'tabs');

    // Start each search far enough away to exercise its own index.
    controller.dispatch(SelectionAction.highlight, target: '0');
    expect(type('f', 2400), isTrue);
    expect(controller.state.active, 'nbsp');
    controller.dispatch(SelectionAction.highlight, target: '0');
    expect(type('d', 3200), isTrue);
    expect(controller.state.active, 'spaces');
    controller.dispatch(SelectionAction.highlight, target: '0');
    expect(type('e', 4000), isTrue);
    expect(controller.state.active, 'tabs');
  });

  test('non-ASCII labels match identically before and after indexing', () {
    const size = 350;
    controller.replaceItems([
      const Choice('etoile', 'Étoile'),
      const Choice('istanbul', 'İstanbul'),
      const Choice('kelvin', '\u212Aelvin'),
      for (var i = 0; i < size; i++) Choice('$i', 'Alpha $i'),
    ]);

    expect(type('é', 0), isTrue);
    expect(controller.state.active, 'etoile');
    expect(type('i', 800), isTrue);
    expect(controller.state.active, 'istanbul');
    expect(type('k', 1600), isTrue);
    expect(controller.state.active, 'kelvin');

    // Wrap through the long run of ASCII rows before matching again.
    controller.dispatch(SelectionAction.highlight, target: '0');

    expect(type('é', 3200), isTrue);
    expect(controller.state.active, 'etoile');
    controller.dispatch(SelectionAction.highlight, target: '0');
    expect(type('i', 4000), isTrue);
    expect(controller.state.active, 'istanbul');
    controller.dispatch(SelectionAction.highlight, target: '0');
    expect(type('k', 4800), isTrue);
    expect(controller.state.active, 'kelvin');
  });

  test('multi-character refinement and cycling work with active buckets', () {
    const size = 350;
    controller.replaceItems([
      for (var i = 0; i < size; i++) Choice('$i', 'Alpha $i'),
      const Choice('ma', 'Mars'),
      const Choice('me', 'Mercury'),
      const Choice('mo', 'Moon'),
    ]);

    // Cycle single letter across the bucket.
    expect(type('m', 800), isTrue);
    expect(controller.state.active, 'ma');
    expect(type('m', 900), isTrue);
    expect(controller.state.active, 'me');
    expect(type('m', 1000), isTrue);
    expect(controller.state.active, 'mo');

    // Refine multi-character prefix within the bucket.
    expect(type('m', 1800), isTrue);
    expect(controller.state.active, 'ma');
    expect(type('e', 1900), isTrue);
    expect(controller.state.active, 'me');
    expect(type('r', 2000), isTrue);
    expect(controller.state.active, 'me');

    // Resetting preserves the bucket cache while replaceItems invalidates it.
    search.reset();
    controller.replaceItems([
      for (var i = 0; i < size; i++) Choice('$i', 'Alpha $i'),
      const Choice('z', 'Zebra'),
    ]);
    expect(type('m', 2800), isFalse);
    expect(type('z', 3600), isTrue);
    expect(controller.state.active, 'z');
  });

  test('non-ASCII prefix É matches Étoile without matching Echo', () {
    const size = 350;
    controller.replaceItems([
      for (var i = 0; i < size; i++) Choice('$i', 'Alpha $i'),
      const Choice('ec', 'Echo'),
      const Choice('et', 'Étoile'),
    ]);

    expect(type('É', 0), isTrue);
    expect(controller.state.active, 'et');
  });
}
