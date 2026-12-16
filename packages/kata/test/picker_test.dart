import 'package:kata/kata.dart';
import 'package:test/test.dart';

const choices = [
  Choice('atlas', 'Atlas'),
  Choice('archived', 'Archived', enabled: false),
  Choice('orbit', 'Orbit'),
  Choice('other-atlas', 'Atlas'),
];

PickerController createPicker(PickerMode mode) {
  final picker = PickerController(choices, mode: mode);
  addTearDown(picker.dispose);
  return picker;
}

void main() {
  test('visible positions stay with their snapshot across filtering and replacement', () {
    final picker = createPicker(PickerMode.multiple);
    expect(picker.state.visibleIndexOf('atlas'), isNull);

    picker.apply(const OpenPicker());
    final all = picker.state;
    expect(all.visibleIndexOf('archived'), 1);
    expect(all.visibleIndexOf('missing'), isNull);
    picker.apply(const Search('a'));
    final filtered = picker.state;
    expect(filtered.visibleIndexOf('orbit'), isNull);
    expect(filtered.visibleIndexOf('archived'), 1);
    expect(filtered.visibleIndexOf('other-atlas'), 2);
    expect(picker.apply(const Commit('orbit')), ResultCode.unknown);
    expect(picker.apply(const Commit('archived')), ResultCode.disabled);
    expect(picker.apply(const Commit('other-atlas')), ResultCode.changed);
    expect(picker.state.activeIndex, 2);

    picker.apply(const Search('atlas'));
    expect(picker.state.visibleIndexOf('other-atlas'), 1);
    picker.replaceItems(choices.reversed);
    expect(picker.state.visibleIndexOf('other-atlas'), 0);
    expect(picker.state.visibleIndexOf('atlas'), 1);
    picker.apply(const DismissPicker());
    expect(picker.state.visibleIndexOf('other-atlas'), isNull);
    expect(filtered.visibleIndexOf('other-atlas'), 2);
    expect(all.visibleIndexOf('other-atlas'), 3);
  });

  test('custom result positions match display order for every lookup', () {
    final rows = [
      for (var i = 0; i < 257; i++) Choice('$i', 'Duplicate', enabled: i.isOdd),
    ];
    final picker = PickerController(
      rows,
      matcher: (query, row) => int.parse(row.id) % int.parse(query.text) == 0,
    );
    addTearDown(picker.dispose);
    picker.apply(const OpenPicker());
    for (final query in ['3', '2', '13', '1', '500', '']) {
      picker.apply(Search(query));
      final state = picker.state;
      for (final row in rows) {
        final index = state.visible.indexOf(row);
        expect(state.visibleIndexOf(row.id), index < 0 ? null : index);
      }
    }
  });

  test('active choice belongs to the snapshot even with duplicate labels', () {
    final picker = createPicker(PickerMode.single);
    expect(picker.state.activeChoice, isNull);
    picker.apply(const OpenPicker());
    picker.apply(const MoveActive(by: 2));
    final before = picker.state;
    expect(before.activeChoice, same(choices.last));
    expect(before.selected, isEmpty);

    picker.apply(const Search('Archived'));
    expect(picker.state.activeChoice, isNull);
    expect(before.activeChoice, same(choices.last));
  });

  test('selected items preserve commit order and identity across filters', () {
    final picker = createPicker(PickerMode.multiple);
    picker.apply(const OpenPicker());
    picker.apply(const Commit('other-atlas'));
    picker.apply(const Commit('atlas'));
    picker.apply(const Search('orbit'));

    final snapshot = picker.selectedItems;
    expect(snapshot.map((item) => item.id), ['other-atlas', 'atlas']);
    expect(snapshot.clear, throwsUnsupportedError);

    picker.apply(const RemoveTag('atlas'));
    picker.apply(const DismissPicker());
    expect(picker.selectedItems.single.id, 'other-atlas');
    expect(snapshot, hasLength(2));
  });

  test('pages use filtered positions and clamp inside disabled edges', () {
    final picker = PickerController(
      const [
        Choice('left', 'Match', enabled: false),
        Choice('one', 'Match'),
        Choice('hidden', 'Other'),
        Choice('gap', 'Match', enabled: false),
        Choice('two', 'Match'),
        Choice('three', 'Match'),
        Choice('right', 'Match', enabled: false),
      ],
      initialSelection: ['hidden'],
    );
    addTearDown(picker.dispose);
    expect(
      picker.apply(const MoveActive(by: 2, countDisabled: true)),
      ResultCode.unchanged,
    );
    picker.apply(const OpenPicker());
    picker.apply(const Search('match'));
    expect(picker.state.active, 'one');
    picker.apply(const MoveActive(by: 2, countDisabled: true));
    expect(picker.state.active, 'two');
    picker.apply(const MoveActive(by: 100, countDisabled: true));
    expect(picker.state.active, 'three');
    expect(
      picker.apply(const MoveActive(by: 1, countDisabled: true)),
      ResultCode.unchanged,
    );
    picker.apply(const MoveActive(by: -100, countDisabled: true));
    expect(picker.state.active, 'one');
    expect(
      picker.apply(const MoveActive(by: -1, countDisabled: true)),
      ResultCode.unchanged,
    );
    expect(picker.state.selected, ['hidden']);
    picker.apply(const Search('absent'));
    expect(
      picker.apply(const MoveActive(by: -2, countDisabled: true)),
      ResultCode.unchanged,
    );
    expect(picker.state.active, isNull);
  });

  for (final mode in PickerMode.values) {
    group('Navigation and filtering in ${mode.name} mode', () {
      late PickerController picker;

      setUp(() {
        picker = createPicker(mode);
        picker.apply(const OpenPicker());
      });

      test(
        'paging emits one move without committing or changing the query',
        () {
          final before = picker.state;
          final events = <PickerTransition>[];
          picker.transitions.listen(events.add);
          expect(
            picker.apply(
              const MoveActive(by: 2, countDisabled: true),
              origin: Origin.keyboard,
            ),
            ResultCode.changed,
          );
          expect(events.single.intent, isA<MoveActive>());
          expect(events.single.origin, Origin.keyboard);
          expect(events.single.after.active, 'orbit');
          expect(events.single.committed, isNull);
          expect(picker.state.visible, same(before.visible));
          expect(picker.state.query, same(before.query));
          expect(picker.state.selected, same(before.selected));
          expect(
            picker.apply(const MoveActive(by: 0, countDisabled: true)),
            ResultCode.unchanged,
          );
          picker.apply(const MoveActive(by: -1, countDisabled: true));
          expect(picker.state.active, 'atlas');
          picker.apply(const MoveActive(by: 1, countDisabled: true));
          expect(picker.state.active, 'orbit');
          picker.apply(const Search('arch'));
          expect(
            picker.apply(const MoveActive(by: 3, countDisabled: true)),
            ResultCode.unchanged,
          );
        },
      );

      test('movement skips disabled rows and stops at either end', () {
        expect(picker.state.active, 'atlas');
        expect(picker.apply(const MoveActive(by: -1)), ResultCode.unchanged);

        picker.apply(const MoveActive(by: 1));
        expect(picker.state.active, 'orbit');

        picker.apply(const MoveActive(by: 10));
        expect(picker.state.active, 'other-atlas');
        expect(picker.apply(const MoveActive(by: 1)), ResultCode.unchanged);
      });

      test(
        'movement follows the latest filter through dismissal and reopen',
        () {
          picker.apply(const MoveActive(by: 1));
          picker.apply(const Search('atlas'));
          picker.apply(const MoveActive(by: 1));
          expect(picker.state.active, 'other-atlas');

          picker.apply(const Search('arch'));
          expect(picker.apply(const MoveActive(by: -1)), ResultCode.unchanged);
          expect(picker.state.active, isNull);

          picker.apply(const Search('orbit'));
          expect(picker.apply(const MoveActive(by: -1)), ResultCode.unchanged);
          expect(picker.state.active, 'orbit');

          picker.apply(const DismissPicker());
          picker.apply(const OpenPicker());
          picker.apply(const MoveActive(by: 1));
          expect(picker.state.active, 'orbit');
        },
      );

      test('filtering preserves the active ID across duplicate labels', () {
        picker.apply(const MoveActive(by: 2));
        picker.apply(const Search(' atLAS '));

        expect(picker.state.active, 'other-atlas');
        expect(picker.state.query.text, ' atLAS ');

        picker.apply(const Search('or'));
        expect(picker.state.active, 'orbit');
      });

      test('hidden and missing targets leave the snapshot intact', () {
        picker.apply(const Search('orbit'));
        final before = picker.state;

        expect(picker.apply(const Commit('atlas')), ResultCode.unknown);
        expect(picker.apply(const Commit('missing')), ResultCode.unknown);
        expect(picker.state, same(before));
      });

      test('disabled matches remain visible but cannot be committed', () {
        picker.apply(const Search('arch'));

        expect(picker.state.visible.single.id, 'archived');
        expect(picker.state.active, isNull);
        expect(picker.apply(const Commit('archived')), ResultCode.disabled);
      });

      test('empty results have no cursor or default action', () {
        picker.apply(const Search('absent'));

        expect(picker.state.visible, isEmpty);
        expect(picker.state.active, isNull);
        expect(picker.apply(const MoveActive(by: -1)), ResultCode.unchanged);
        expect(picker.apply(const Commit()), ResultCode.unchanged);
      });

      test('opening an open picker preserves the query', () {
        picker.apply(const Search('orbit'));

        expect(picker.apply(const OpenPicker()), ResultCode.unchanged);
        expect(picker.state.query.text, 'orbit');
      });

      test('dismissal clears temporary edits and ignores closed input', () {
        picker.apply(const Search('orbit'));
        picker.apply(const DismissPicker());

        expect(picker.state.query.text, isEmpty);
        expect(picker.state.active, isNull);
        expect(picker.apply(const Commit('orbit')), ResultCode.unchanged);
        expect(picker.apply(const Search('orbit')), ResultCode.unchanged);

        picker.apply(const OpenPicker());
        expect(picker.state.active, 'atlas');
      });
    });
  }

  group('Single selection', () {
    test('one event captures selection and dismissal together', () {
      final picker = createPicker(PickerMode.single);
      picker.apply(const OpenPicker());
      final events = <PickerTransition>[];
      picker.transitions.listen(events.add);

      picker.apply(const Commit('other-atlas'), origin: Origin.accessibility);

      final event = events.single;
      expect(event.origin, Origin.accessibility);
      expect(event.before.selected, isEmpty);
      expect(event.after.selected, {'other-atlas'});
      expect(event.after.isOpen, isFalse);
      expect(event.after.revision, event.before.revision + 1);
    });

    test('cancelling a search restores the committed choice on reopen', () {
      final picker = createPicker(PickerMode.single);
      picker.apply(const OpenPicker());
      picker.apply(const Commit('other-atlas'));

      picker.apply(const OpenPicker());
      picker.apply(const Search('orbit'));
      picker.apply(const DismissPicker());
      picker.apply(const OpenPicker());

      expect(picker.state.active, 'other-atlas');
      picker.apply(const Commit('atlas'));
      expect(picker.state.selected, {'atlas'});
      expect(picker.apply(const RemoveTag('atlas')), ResultCode.denied);
    });
  });

  group('Multiple selection', () {
    test('removing a hidden tag preserves the filtered cursor', () {
      final picker = createPicker(PickerMode.multiple);
      picker.apply(const OpenPicker());
      picker.apply(const Commit());
      picker.apply(const Search('orb'));
      picker.apply(const Commit());
      final before = picker.state;

      picker.apply(const RemoveTag('atlas'));

      expect(picker.state.isOpen, isTrue);
      expect(picker.state.active, 'orbit');
      expect(picker.state.selected, {'orbit'});
      expect(before.selected, {'atlas', 'orbit'});
      expect(before.selected.clear, throwsUnsupportedError);
      expect(before.visible.clear, throwsUnsupportedError);
    });

    test('a second commit toggles the tag off', () {
      final picker = createPicker(PickerMode.multiple);
      picker.apply(const OpenPicker());
      picker.apply(const Commit());
      picker.apply(const Commit());

      expect(picker.state.selected, isEmpty);
      expect(picker.state.isOpen, isTrue);
    });

    test('removing a tag while closed keeps the picker closed', () {
      final picker = createPicker(PickerMode.multiple);
      picker.apply(const OpenPicker());
      picker.apply(const Commit());
      picker.apply(const DismissPicker());

      expect(picker.apply(const RemoveTag('atlas')), ResultCode.changed);
      expect(picker.apply(const RemoveTag('atlas')), ResultCode.unchanged);
      expect(picker.apply(const RemoveTag('missing')), ResultCode.unknown);
      expect(picker.state.isOpen, isFalse);
      expect(picker.state.selected, isEmpty);
    });
  });

  test(
    'visible indices include disabled edges and survive in old snapshots',
    () {
      final picker = PickerController(const [
        Choice('first', 'Disabled', enabled: false),
        ...choices,
        Choice('last', 'Disabled', enabled: false),
      ]);
      addTearDown(picker.dispose);
      expect(picker.state.activeIndex, isNull);
      picker.apply(const OpenPicker());
      expect(picker.state.activeIndex, 1);

      picker.apply(const MoveActive(by: 100));
      final before = picker.state;
      expect(before.activeIndex, 4);
      expect(picker.apply(const MoveActive(by: 0)), ResultCode.unchanged);
      expect(picker.state, same(before));

      picker.apply(const Search('atlas'));
      expect(picker.state.activeIndex, 1);
      expect(picker.state.active, before.active);
      expect(before.visible[before.activeIndex!].id, 'other-atlas');

      picker.apply(const Search(''));
      picker.apply(const MoveActive(by: -100));
      expect(picker.state.activeIndex, 1);
      picker.apply(const Search('disabled'));
      expect(picker.state.activeIndex, isNull);
    },
  );

  test(
    'every five-row eligibility pattern agrees with the shared focus order',
    () {
      for (var mask = 0; mask < 32; mask++) {
        final items = [
          for (var i = 0; i < 5; i++)
            Choice('$i', 'Row $i', enabled: (mask & (1 << i)) != 0),
        ];
        final order = KataFocusOrder([
          for (final item in items)
            if (item.enabled) item.id,
        ]);
        final picker = PickerController(items);
        picker.apply(const OpenPicker());
        var expected = order.stops.firstOrNull;
        for (final delta in [1, 2, -1, 0, 10, -2, -10]) {
          expected = order.move(expected, delta);
          picker.apply(MoveActive(by: delta));
          expect(
            picker.state.active,
            expected,
            reason: 'mask $mask, delta $delta',
          );
        }
        picker.dispose();
      }
    },
  );

  test('moving after an explicit tag commit starts from the committed ID', () {
    final picker = createPicker(PickerMode.multiple);
    final events = <PickerTransition>[];
    picker.transitions.listen(events.add);
    picker.apply(const OpenPicker());
    picker.apply(const MoveActive(by: 1));
    picker.apply(const Commit('other-atlas'));
    picker.apply(const RemoveTag('other-atlas'));
    picker.apply(const MoveActive(by: -1), origin: Origin.keyboard);

    expect(events, hasLength(5));
    expect(events.last.after.active, 'orbit');
    expect(events.last.origin, Origin.keyboard);
    expect(events.last.before.active, 'other-atlas');
    expect(events.last.after.active, 'orbit');
    expect(events.last.after.visible, same(events.first.after.visible));
  });

  test('only a successful command emits an invocation', () {
    final picker = createPicker(PickerMode.command);
    final calls = <String>[];
    picker.transitions.listen((event) {
      if (event.committed case final id?) {
        calls.add(id);
      }
    });

    picker.apply(const OpenPicker());
    picker.apply(const Commit('archived'));
    picker.apply(const Commit('orbit'));
    picker.apply(const Commit('orbit'));

    expect(calls, ['orbit']);
    expect(picker.state.selected, isEmpty);
    expect(picker.state.isOpen, isFalse);
  });

  group('Search filtering and query edge cases', () {
    test(
      'whitespace-only query changes reuse visible choices and activeIndex',
      () {
        final picker = createPicker(PickerMode.single);
        picker.apply(const OpenPicker());
        picker.apply(const MoveActive(by: 2));
        picker.apply(const Search('atlas'));
        final filtered = picker.state;

        picker.apply(const Search('  ATLAS  '));
        expect(picker.state.revision, filtered.revision + 1);
        expect(picker.state.query.text, '  ATLAS  ');
        expect(picker.state.visible, same(filtered.visible));
        expect(picker.state.activeIndex, filtered.activeIndex);
        expect(picker.state.active, 'other-atlas');

        picker.apply(const Search(''));
        final cleared = picker.state;
        expect(cleared.visible, same(picker.items));
        picker.apply(const Search('   '));
        expect(picker.state.visible, same(cleared.visible));
        expect(picker.state.activeIndex, cleared.activeIndex);
      },
    );

    test('incremental narrowing, widening, and clearing stay consistent', () {
      final picker = PickerController(const [
        Choice('a', 'Alpha'),
        Choice('ab', 'Alpha Beta'),
        Choice('g', 'Gamma'),
        Choice('b', 'Beta'),
      ]);
      addTearDown(picker.dispose);

      picker.apply(const OpenPicker());
      picker.apply(const Search('a'));
      expect(picker.state.visible.map((c) => c.id), ['a', 'ab', 'g', 'b']);

      picker.apply(const Search('al'));
      expect(picker.state.visible.map((c) => c.id), ['a', 'ab']);
      expect(picker.state.visible.clear, throwsUnsupportedError);

      picker.apply(const Search('alpha b'));
      expect(picker.state.visible.map((c) => c.id), ['ab']);

      // Widening and prepending characters still match against the full list.
      picker.apply(const Search('al'));
      expect(picker.state.visible.map((c) => c.id), ['a', 'ab']);

      picker.apply(const Search('gam'));
      expect(picker.state.visible.map((c) => c.id), ['g']);

      picker.apply(const Search('eta'));
      expect(picker.state.visible.map((c) => c.id), ['ab', 'b']);
      picker.apply(const Search('beta'));
      expect(picker.state.visible.map((c) => c.id), ['ab', 'b']);

      picker.apply(const Search(''));
      expect(picker.state.visible, same(picker.items));
    });

    test('non-ASCII Unicode labels and needles fold case accurately', () {
      final picker = PickerController(const [
        Choice('istanbul', 'İstanbul'),
        Choice('tail-i', 'abc\u0130'),
        Choice('kelvin', '100\u212A'),
        Choice('kelvin-only', '\u212A'),
        Choice('etoile', 'Étoile'),
      ]);
      addTearDown(picker.dispose);

      picker.apply(const OpenPicker());
      picker.apply(const Search('i'));
      expect(picker.state.visible.map((c) => c.id), [
        'istanbul',
        'tail-i',
        'etoile',
      ]);

      picker.apply(const Search('İstanbul'));
      expect(picker.state.visible.map((c) => c.id), ['istanbul']);

      picker.apply(const Search('k'));
      expect(picker.state.visible.map((c) => c.id), ['kelvin', 'kelvin-only']);

      picker.apply(const Search('\u212A'));
      expect(picker.state.visible.map((c) => c.id), ['kelvin', 'kelvin-only']);

      picker.apply(const Search('kk'));
      expect(picker.state.visible, isEmpty);

      picker.apply(const Search('étoile'));
      expect(picker.state.visible.map((c) => c.id), ['etoile']);

      picker.apply(const Search('ÉTOILE'));
      expect(picker.state.visible.map((c) => c.id), ['etoile']);

      picker.apply(const Search('toile'));
      expect(picker.state.visible.map((c) => c.id), ['etoile']);
    });

    test(
      'custom matcher evaluates all items on narrowing and case-only queries',
      () {
        final evaluated = <String>[];
        final picker = PickerController(
          const [
            Choice('a', 'Alpha'),
            Choice('b', 'Onyx'),
            Choice('c', 'Alpha Gamma'),
          ],
          matcher: (query, item) {
            evaluated.add(item.id);
            return query.matches(item) ||
                (item.id == 'b' && query.text.contains('al'));
          },
        );
        addTearDown(picker.dispose);

        picker.apply(const OpenPicker());
        picker.apply(const Search('a'));
        expect(evaluated, ['a', 'b', 'c']);
        expect(picker.state.visible.map((c) => c.id), ['a', 'c']);

        evaluated.clear();
        picker.apply(const Search('al'));
        expect(evaluated, ['a', 'b', 'c']);
        expect(picker.state.visible.map((c) => c.id), ['a', 'b', 'c']);

        evaluated.clear();
        picker.apply(const Search(' AL '));
        expect(evaluated, ['a', 'b', 'c']);
        expect(picker.state.visible.map((c) => c.id), ['a', 'c']);
      },
    );
  });

  group('Controller boundaries', () {
    test('choice IDs must be unique and nonempty', () {
      expect(
        () => PickerController([choices.first, choices.first]),
        throwsArgumentError,
      );
      expect(
        () => PickerController(const [Choice(' ', 'Blank')]),
        throwsArgumentError,
      );
    });

    test('agent input is rejected before state changes', () {
      final picker = createPicker(PickerMode.single);

      expect(
        () => picker.apply(const OpenPicker(), origin: Origin.agent),
        throwsArgumentError,
      );
      expect(picker.state.revision, 0);
    });

    test('observers cannot mutate or dispose the picker', () {
      final picker = createPicker(PickerMode.single);
      picker.transitions.listen((_) {
        expect(() => picker.apply(const DismissPicker()), throwsStateError);
        expect(picker.dispose, throwsStateError);
      });

      picker.apply(const OpenPicker());
      expect(picker.state.isOpen, isTrue);
    });

    test('disposal closes the event stream and rejects writes', () async {
      final picker = PickerController(const []);
      final done = expectLater(
        picker.transitions,
        emitsInOrder([isA<PickerTransition>(), emitsDone]),
      );

      picker.apply(const OpenPicker());
      expect(picker.state.active, isNull);
      picker.dispose();

      expect(() => picker.apply(const OpenPicker()), throwsStateError);
      await done;
    });
  });
}
