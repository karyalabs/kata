import 'dart:convert';

import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:test/test.dart';

const atlas = Choice('atlas', 'Project Atlas');
const orbit = Choice('orbit', 'Project Orbit');
const mesa = Choice('mesa', 'Project Mesa');
const nova = Choice('nova', 'Project Nova');

void main() {
  PickerController create([PickerMode mode = PickerMode.single]) {
    final picker = PickerController([atlas, orbit, mesa], mode: mode);
    addTearDown(picker.dispose);
    return picker;
  }

  test(
    'same-order refresh reads new labels and enabled flags from the new rows',
    () async {
      final picker = create(PickerMode.multiple)
        ..apply(const OpenPicker())
        ..apply(const Commit('orbit'))
        ..apply(const Search('project'));
      final previous = picker.state;
      final replacements = [
        const Choice('atlas', 'Other'),
        const Choice('orbit', 'Project Orbit', enabled: false),
        const Choice('mesa', 'Project Mesa revised'),
      ];
      expect(
        await picker.refreshItems(Future.value(replacements)),
        ResultCode.changed,
      );
      replacements.clear();

      expect(picker.state.selected, isEmpty);
      expect(picker.state.visibleIndexOf('atlas'), isNull);
      expect(picker.state.visibleIndexOf('orbit'), 0);
      expect(picker.apply(const Commit('orbit')), ResultCode.disabled);
      expect(picker.state.activeChoice?.label, 'Project Mesa revised');
      expect(previous.visibleIndexOf('orbit'), 1);
      expect(previous.selected, {'orbit'});
      expect(previous.activeChoice, same(orbit));
    },
  );

  test(
    'a shared prefix never retains removed positions or hides duplicate IDs',
    () {
      final picker = create()..apply(const OpenPicker());
      final previous = picker.state;
      expect(
        () => picker.replaceItems([atlas, orbit, atlas]),
        throwsArgumentError,
      );
      expect(picker.state, same(previous));

      picker.replaceItems([atlas, orbit]);
      expect(picker.state.visibleIndexOf('mesa'), isNull);
      expect(picker.apply(const Commit('mesa')), ResultCode.unknown);
      expect(picker.apply(SetSelection(['mesa'])), ResultCode.unknown);

      picker.replaceItems([atlas, orbit, nova]);
      expect(picker.state.visibleIndexOf('nova'), 2);
      picker.replaceItems([atlas, nova, orbit]);
      expect(picker.state.visibleIndexOf('nova'), 1);
      expect(picker.state.visibleIndexOf('orbit'), 2);
      expect(previous.visibleIndexOf('mesa'), 2);
      expect(previous.visibleIndexOf('nova'), isNull);
    },
  );

  for (final mode in PickerMode.values) {
    test(
      '${mode.name} keeps the query and prefers old neighbors to new arrivals',
      () {
        final picker = create(mode);
        final events = <PickerTransition>[];
        picker.transitions.listen(events.add);
        picker.apply(const OpenPicker());
        picker.apply(const Search(' ProJect '));
        picker.apply(const MoveActive(by: 1));
        final before = picker.state;

        picker.replaceItems([
          nova,
          atlas,
          mesa,
          const Choice('orbit', 'Hidden'),
        ]);
        expect(events, hasLength(4));
        expect(events.last.intent, isNull);
        expect(events.last.before, same(before));
        expect(before.active, 'orbit');
        expect(before.items, [atlas, orbit, mesa]);
        expect(picker.state.query, same(before.query));
        expect(picker.state.isOpen, isTrue);
        expect(picker.state.active, 'mesa');
        expect(picker.state.activeIndex, 2);
        expect(picker.apply(const Commit('orbit')), ResultCode.unknown);
        picker.replaceItems([nova, atlas]);
        expect(picker.state.active, 'atlas');
        picker.replaceItems([]);
        expect(picker.state.active, isNull);
        picker.replaceItems([nova]);
        expect(picker.state.active, 'nova');
      },
    );
  }

  test(
    'retained tags use new labels in commit order, including hidden tags',
    () {
      final picker = create(PickerMode.multiple);
      picker.apply(const OpenPicker());
      picker.apply(const Commit('mesa'));
      picker.apply(const Commit('atlas'));
      picker.apply(const Commit('orbit'));
      picker.apply(const Search('Atlas'));
      picker.replaceItems(const [
        atlas,
        Choice('orbit', 'Project Orbit', enabled: false),
        Choice('mesa', 'Renamed'),
      ]);
      expect(picker.state.visible, [atlas]);
      expect(picker.selectedItems.map((item) => item.label), [
        'Renamed',
        atlas.label,
      ]);
      expect(picker.state.selected.clear, throwsUnsupportedError);
    },
  );

  test('closed refresh never opens and drops an unavailable selection', () {
    final picker = create();
    picker.apply(const OpenPicker());
    picker.apply(const Commit());
    picker.replaceItems([orbit]);
    expect(picker.state.isOpen, isFalse);
    expect(picker.state.visible, isEmpty);
    expect(picker.state.selected, isEmpty);
    picker.apply(const OpenPicker());
    expect(picker.state.active, 'orbit');
  });

  test(
    'invalid, unchanged and reentrant refreshes cannot replace the index',
    () {
      final picker = create();
      final before = picker.state;
      expect(() => picker.replaceItems([atlas, atlas]), throwsArgumentError);
      expect(picker.replaceItems([atlas, orbit, mesa]), ResultCode.unchanged);
      expect(picker.state, same(before));
      picker.transitions.listen((_) {
        expect(() => picker.replaceItems([nova]), throwsStateError);
      });
      picker.apply(const OpenPicker());
      expect(picker.apply(const Commit('orbit')), ResultCode.changed);
      expect(picker.selectedItems.single, orbit);
    },
  );

  test(
    'open refresh preserves surviving active index without losing position',
    () {
      final picker = create();
      picker.apply(const OpenPicker());
      picker.apply(const Search('project'));
      picker.apply(const MoveActive(by: 1));
      expect(picker.state.active, 'orbit');
      expect(picker.state.activeIndex, 1);

      picker.replaceItems([nova, atlas, orbit, mesa]);
      expect(picker.state.active, 'orbit');
      expect(picker.state.activeIndex, 2);
      expect(picker.state.visible, [nova, atlas, orbit, mesa]);

      picker.apply(const Search(''));
      picker.replaceItems([mesa, orbit]);
      expect(picker.state.active, 'orbit');
      expect(picker.state.activeIndex, 1);
      expect(picker.state.visible, same(picker.items));
    },
  );

  test('open refresh restores neighbor when active is disabled or null becomes enabled', () {
    final picker = create();
    picker.apply(const OpenPicker());
    picker.apply(const Search('project'));
    picker.apply(const MoveActive(by: 1));
    expect(picker.state.active, 'orbit');

    // Disabling the active row keeps it visible but moves active to next.
    picker.replaceItems(const [
      atlas,
      Choice('orbit', 'Project Orbit', enabled: false),
      mesa,
    ]);
    expect(picker.state.visible.map((c) => c.id), ['atlas', 'orbit', 'mesa']);
    expect(picker.state.active, 'mesa');
    expect(picker.state.activeIndex, 2);

    // Disabling the last row falls back to the previous enabled neighbor.
    picker.replaceItems(const [
      atlas,
      Choice('orbit', 'Project Orbit', enabled: false),
      Choice('mesa', 'Project Mesa', enabled: false),
    ]);
    expect(picker.state.active, 'atlas');
    expect(picker.state.activeIndex, 0);

    // When no visible row is enabled, active becomes null until one enables.
    picker.replaceItems(const [
      Choice('atlas', 'Project Atlas', enabled: false),
      Choice('orbit', 'Project Orbit', enabled: false),
    ]);
    expect(picker.state.active, isNull);
    expect(picker.state.activeIndex, isNull);

    picker.replaceItems(const [
      Choice('atlas', 'Project Atlas', enabled: false),
      orbit,
    ]);
    expect(picker.state.active, 'orbit');
    expect(picker.state.activeIndex, 1);
  });

  test(
    'inspection can read a refresh early and never recycles removed numbers',
    () {
      final picker = create();
      final inspector = InteractionInspector();
      addTearDown(inspector.dispose);
      late final int id;
      final early = <int?>[];
      picker.transitions.listen((_) => early.add(inspector.read(id)!.active));
      id = inspector.watchPicker(picker);
      picker.apply(const OpenPicker());
      picker.replaceItems([nova]);
      picker.replaceItems([atlas, nova]);
      picker.apply(const MoveActive(by: -1));
      expect(early, [1, 4, 4, 5]);
      final snapshot = inspector.read(id)!;
      expect(snapshot.visible, [5, 4]);
      expect(snapshot.history.last.target, 5);
      expect(jsonEncode(snapshot), isNot(contains('atlas')));
    },
  );
}
