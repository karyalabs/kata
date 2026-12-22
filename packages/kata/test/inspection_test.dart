import 'dart:convert';

import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:test/test.dart';

const _items = [
  Choice('private-one', 'Confidential'),
  Choice('private-two', 'Unavailable', enabled: false),
  Choice('private-three', 'Confidential'),
];

void main() {
  late InteractionInspector inspector;
  late SelectionController list;
  late PickerController picker;

  setUp(() {
    inspector = InteractionInspector(historyLimit: 2);
    list = SelectionController(_items);
    picker = PickerController(_items, mode: PickerMode.multiple);
  });

  tearDown(() {
    inspector.dispose();
    list.dispose();
    picker.dispose();
  });

  test('cursor and anchor positions follow rows while numbers stay stable', () {
    final id = inspector.watchSelection(list);
    list.apply(const Toggle('private-one'));
    list.apply(const MoveActive(by: 1));
    final before = inspector.read(id)!;
    expect(before.activePosition, 3);
    expect(before.anchorPosition, 1);

    list.replaceItems(_items.reversed);
    final after = inspector.read(id)!;
    expect(after.active, 3);
    expect(after.anchor, 1);
    expect(after.activePosition, 1);
    expect(after.anchorPosition, 3);
    expect(after.toJson()['activePosition'], 1);
    expect(after.toJson()['anchorPosition'], 3);
    expect(before.activePosition, 3);

    list.replaceItems([_items[1]]);
    final empty = inspector.read(id)!;
    expect(empty.activePosition, isNull);
    expect(empty.anchorPosition, isNull);
    expect(empty.toJson(), isNot(contains('activePosition')));
    expect(empty.toJson(), isNot(contains('anchorPosition')));
  });

  test('picker positions count only current results and omit the query', () {
    final id = inspector.watchPicker(picker);
    picker.apply(const OpenPicker());
    picker.apply(const MoveActive(by: 1));
    expect(inspector.read(id)!.activePosition, 3);
    picker.apply(const Search('Confidential'));
    final filtered = inspector.read(id)!;
    expect(filtered.active, 3);
    expect(filtered.activePosition, 2);
    expect(filtered.anchorPosition, isNull);
    expect(jsonEncode(filtered), isNot(contains('Confidential')));
    expect(jsonEncode(filtered), isNot(contains('private-three')));
    picker.apply(const DismissPicker());
    expect(inspector.read(id)!.activePosition, isNull);
  });

  test('grouped positions follow reorder without exposing local IDs', () async {
    final first = ChoiceGroup(id: 'private-a', label: 'Private', items: _items);
    final second = ChoiceGroup(
      id: 'private-b',
      label: 'Private',
      items: _items,
    );
    final cursor = GroupedCursor([first, second]);
    cursor.apply(const MoveActive(by: 1));
    final id = inspector.watchGrouped(cursor);
    final initial = inspector.read(id)!;
    expect(initial.revision, 1);
    expect(initial.grouped!.active, (group: 1, item: 3, itemCount: 3));
    expect(jsonEncode(initial).toLowerCase(), isNot(contains('private')));
    expect(jsonEncode(initial), isNot(contains('Confidential')));

    cursor.apply(const MoveActive(by: 1));
    expect(inspector.read(id)!.revision, 1);
    cursor.replaceGroups([second, first]);
    expect(inspector.read(id)!.grouped!.active, (
      group: 2,
      item: 3,
      itemCount: 3,
    ));
    expect(initial.grouped!.active!.group, 1);

    cursor.replaceGroups([]);
    final empty = inspector.read(id)!;
    expect(empty.revision, 3);
    expect(empty.grouped!.groupCount, 0);
    expect(empty.grouped!.active, isNull);
    expect(empty.actions, isEmpty);
    expect(empty.history, isEmpty);

    cursor.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(inspector.targets, isEmpty);
  });

  test('discovery follows unique focus across views without new events', () {
    var listFocused = false;
    var pickerFocused = false;
    final first = inspector.watchSelection(list, readFocus: () => listFocused);
    final second = inspector.watchPicker(
      picker,
      readFocus: () => pickerFocused,
    );

    expect(inspector.focusedTarget, isNull);
    listFocused = true;
    expect(inspector.focusedTarget, first);
    pickerFocused = true;
    expect(inspector.focusedTarget, isNull);
    listFocused = false;
    expect(inspector.focusedTarget, second);
    expect(inspector.read(second)!.history, isEmpty);

    inspector.detach(second);
    expect(inspector.focusedTarget, isNull);
    inspector.dispose();
    expect(inspector.focusedTarget, isNull);
  });

  test('discovery skips missing, unknown and failing focus readers', () {
    inspector.watchSelection(list);
    inspector.watchSelection(list, readFocus: () => null);
    inspector.watchPicker(picker, readFocus: () => throw StateError('private'));
    var reads = 0;
    final focused = inspector.watchPicker(
      picker,
      readFocus: () {
        reads++;
        return true;
      },
    );

    expect(inspector.focusedTarget, focused);
    expect(reads, 1);
  });

  test('focus can leave a list without moving its logical cursor', () {
    var focused = true;
    final id = inspector.watchSelection(list, readFocus: () => focused);
    final before = inspector.read(id)!;
    focused = false;
    final after = inspector.read(id)!;

    expect(before.hasFocus, isTrue);
    expect(after.hasFocus, isFalse);
    expect(after.toJson()['hasFocus'], isFalse);
    expect(before.active, 1);
    expect(after.active, before.active);
    expect(after.revision, before.revision);
    expect(after.history, isEmpty);
  });

  test('a focused picker can have no active result', () {
    final id = inspector.watchPicker(picker, readFocus: () => true);
    picker.apply(const OpenPicker());
    picker.apply(const Search('sensitive query'));
    final snapshot = inspector.read(id)!;

    expect(snapshot.isOpen, isTrue);
    expect(snapshot.active, isNull);
    expect(snapshot.hasFocus, isTrue);
    expect(snapshot.toJson()['hasFocus'], isTrue);
    expect(jsonEncode(snapshot), isNot(contains('sensitive query')));
    expect(jsonEncode(snapshot), isNot(contains('private-')));
  });

  test('registrations sharing a controller report focus independently', () {
    final unobserved = inspector.watchSelection(list);
    bool? focused;
    final observed = inspector.watchSelection(list, readFocus: () => focused);
    for (final id in [unobserved, observed]) {
      final snapshot = inspector.read(id)!;
      expect(snapshot.hasFocus, isNull);
      expect(snapshot.toJson(), isNot(contains('hasFocus')));
    }

    focused = true;
    expect(inspector.read(observed)!.hasFocus, isTrue);
    expect(inspector.read(unobserved)!.hasFocus, isNull);
  });

  test('focus readers run only on live reads, once per snapshot', () {
    var reads = 0;
    bool readFocus() {
      reads++;
      return true;
    }

    final id = inspector.watchSelection(list, readFocus: readFocus);
    final other = inspector.watchPicker(picker, readFocus: readFocus);
    list.apply(const MoveActive(by: 1));
    picker.apply(const OpenPicker());
    expect(reads, 0);

    final snapshot = inspector.read(id)!;
    inspector.detach(id);
    expect(inspector.read(id), isNull);
    inspector.dispose();
    expect(inspector.read(other), isNull);
    expect(snapshot.toJson()['hasFocus'], isTrue);
    expect(reads, 1);
  });

  test('cursor movement reuses ordinals but samples focus and history', () {
    var focused = false;
    final id = inspector.watchSelection(list, readFocus: () => focused);
    list.apply(const SelectAll());
    final before = inspector.read(id)!;

    focused = true;
    list.apply(const MoveActive(by: 1));
    final after = inspector.read(id)!;
    expect(after.active, 3);
    expect(after.hasFocus, isTrue);
    expect(after.history.last.action, 'highlight');
    expect(before.history.single.action, 'selectAll');
    expect(after.visible, same(before.visible));
    expect(after.selected, same(before.selected));
    expect(after.actions.first.targets, same(before.actions.first.targets));
    expect(after.visible.clear, throwsUnsupportedError);

    list.apply(const Toggle('private-one'));
    final toggled = inspector.read(id)!;
    expect(toggled.visible, same(after.visible));
    expect(toggled.selected, [3]);
    expect(after.selected, [1, 3]);
  });

  test('a filter changes commit targets independently of selected tags', () {
    final id = inspector.watchPicker(picker);
    picker.apply(const OpenPicker());
    picker.apply(const Commit('private-three'));
    final before = inspector.read(id)!;

    picker.apply(const MoveActive(by: 1));
    final moved = inspector.read(id)!;
    expect(moved.visible, same(before.visible));
    expect(moved.selected, same(before.selected));
    expect(moved.actions.last.targets, same(moved.selected));

    picker.apply(const Search('Unavailable'));
    final filtered = inspector.read(id)!;
    expect(filtered.visible, [2]);
    expect(filtered.selected, same(before.selected));
    expect(
      filtered.actions.map((action) => action.name),
      isNot(contains('commit')),
    );
    expect(before.visible, [1, 2, 3]);

    picker.apply(const DismissPicker());
    expect(inspector.read(id)!.visible, isEmpty);
    picker.apply(const OpenPicker());
    expect(inspector.read(id)!.visible, [1, 2, 3]);
  });

  test('replacement refreshes ordinals even during earlier event delivery', () {
    late int id;
    late InspectionSnapshot during;
    final subscription = list.transitions.listen((event) {
      if (event.intent == null) {
        during = inspector.read(id)!;
      }
    });
    addTearDown(subscription.cancel);
    id = inspector.watchSelection(list);
    list.apply(const SelectAll());
    final before = inspector.read(id)!;

    list.replaceItems(const [
      Choice('private-three', 'Disabled', enabled: false),
      Choice('private-new', 'New'),
      Choice('private-one', 'First'),
    ]);
    final after = inspector.read(id)!;
    expect(during.visible, [3, 4, 1]);
    expect(after.visible, same(during.visible));
    expect(after.actions.first.targets, [4, 1]);
    expect(after.selected, [1]);
    expect(after.history.last.action, 'replace');
    expect(before.visible, [1, 2, 3]);
    expect(before.selected, [1, 3]);
  });

  test('stable ordinals distinguish duplicate labels through filtering', () {
    final id = inspector.watchPicker(picker);
    picker.apply(const OpenPicker());
    picker.apply(const Commit('private-three'));
    picker.apply(const Search('Unavailable'));
    final snapshot = inspector.read(id)!;

    expect(snapshot.active, isNull);
    expect(snapshot.selected, [3]);
    expect(snapshot.visible, [2]);
    expect(snapshot.actions.map((a) => a.name), [
      'dismiss',
      'search',
      'remove',
    ]);
    expect(snapshot.actions.last.targets, [3]);
    expect(snapshot.history.first.target, 3);

    picker.apply(const DismissPicker());
    expect(inspector.read(id)!.actions.map((a) => a.name), ['open', 'remove']);
    expect(snapshot.isOpen, isTrue);
  });

  test(
    'serialized diagnostics omit raw IDs, labels, queries and unknown targets',
    () {
      final id = inspector.watchPicker(picker);
      picker.apply(const OpenPicker());
      picker.apply(const Search('sensitive query'));
      picker.apply(const Commit('untrusted payload'));
      final snapshot = inspector.read(id)!;

      expect(snapshot.history.last.target, isNull);
      expect(snapshot.history.last.outcome, ResultCode.unknown);
      final data = jsonEncode(snapshot);
      for (final secret in [
        'private-',
        'Confidential',
        'Unavailable',
        'sensitive query',
        'untrusted payload',
      ]) {
        expect(data, isNot(contains(secret)));
      }
    },
  );

  test(
    'bounded history includes no-ops and rejections without advancing state',
    () {
      final id = inspector.watchSelection(list);
      list.apply(const Toggle('private-one'));
      final first = inspector.read(id)!;
      list.apply(const Select('private-one'));
      list.apply(const Toggle('private-two'));
      final last = inspector.read(id)!;

      expect(first.anchor, 1);
      expect(first.history.single.outcome, ResultCode.changed);
      expect(last.history.map((event) => event.outcome), [
        ResultCode.unchanged,
        ResultCode.disabled,
      ]);
      expect(last.history.last.before, 1);
      expect(last.history.last.after, 1);
      expect(last.actions.first.targets, [1, 3]);
      expect(last.history.clear, throwsUnsupportedError);
      expect(last.selected.clear, throwsUnsupportedError);
      expect(last.actions.first.targets.clear, throwsUnsupportedError);
    },
  );

  test(
    'the controller stream removes disposed targets without reusing IDs',
    () async {
      final first = SelectionController(_items);
      final id = inspector.watchSelection(
        first,
        readFocus: () => fail('No read after controller disposal'),
      );
      final done = first.transitions.drain<void>();
      first.dispose();
      await done;
      expect(inspector.read(id), isNull);
      final next = inspector.watchSelection(list);
      expect(next, isNot(id));
      expect(inspector.targets, [next]);
      expect(inspector.read(next)!.revision, 0);
    },
  );

  test('saved values update inspection without offering a bulk write', () {
    final id = inspector.watchSelection(list);
    list.apply(SetSelection(['private-three']));

    final snapshot = inspector.read(id)!;
    expect(snapshot.selected, [3]);
    expect(snapshot.active, 1);
    expect(
      snapshot.actions.map((a) => a.name),
      isNot(contains('setSelection')),
    );
    expect(jsonEncode(snapshot), isNot(contains('private-three')));
  });

  test('detach and disposal leave controller ownership with the caller', () {
    final id = inspector.watchSelection(list);
    inspector.detach(id);
    inspector.detach(id);
    expect(inspector.read(id), isNull);
    inspector.watchPicker(picker);
    inspector.dispose();
    expect(inspector.targets, isEmpty);
    expect(() => inspector.watchPicker(picker), throwsStateError);
    expect(picker.apply(const OpenPicker()), ResultCode.changed);
    expect(list.apply(const MoveActive(by: 1)), ResultCode.changed);
  });

  test('zero retains only current state and negative limits are rejected', () {
    expect(() => InteractionInspector(historyLimit: -1), throwsRangeError);
    final current = InteractionInspector(historyLimit: 0);
    addTearDown(current.dispose);
    final id = current.watchPicker(picker);
    picker.apply(const OpenPicker());
    expect(current.read(id)!.revision, 1);
    expect(current.read(id)!.history, isEmpty);
  });

  test('command events expose a position without the invocation payload', () {
    final commands = PickerController(_items, mode: PickerMode.command);
    addTearDown(commands.dispose);
    final id = inspector.watchPicker(commands);
    commands.apply(const OpenPicker());
    commands.apply(const Commit('private-three'));
    final snapshot = inspector.read(id)!;

    expect(snapshot.history.last.target, 3);
    expect(snapshot.kind, 'command');
    expect(snapshot.selected, isEmpty);
    expect(jsonEncode(snapshot), isNot(contains('private-three')));
  });

  test('a denied request remains local and never expands the port view', () {
    final port = SelectionPort(list, visible: ['private-one']);
    final id = inspector.watchSelection(list);
    final before = port.snapshot();
    port.setSelected('private-three', selected: true, revision: 0);
    final frame = inspector.read(id)!;

    expect(frame.history.single.origin, Origin.agent);
    expect(frame.history.single.outcome, ResultCode.denied);
    expect(jsonEncode(frame), isNot(contains('private-three')));
    expect(port.snapshot(), before);
  });

  test('any interaction records intent types, origins and revisions', () {
    final board = Arrangement.grid(
      tiles: const [
        ArrangementTile(
          id: 'private-tile',
          label: 'Confidential',
          placement: GridPlacement(column: 0, row: 0, width: 2),
        ),
      ],
    );
    addTearDown(board.dispose);
    final id = inspector.watch(board, label: 'board');
    board.apply(const Grab('private-tile'));
    board.apply(const Grab('missing'));
    final frame = inspector.read(id)!;

    expect(frame.kind, 'board');
    expect(frame.revision, board.revision);
    expect(
      [for (final event in frame.history) event.toJson()],
      [
        {
          'action': 'arrangement.grab',
          'origin': 'app',
          'outcome': 'changed',
          'target': null,
          'before': 0,
          'after': 1,
        },
        {
          'action': 'arrangement.grab',
          'origin': 'app',
          'outcome': 'unknown',
          'target': null,
          'before': 1,
          'after': 1,
        },
      ],
    );
    expect(jsonEncode(frame), isNot(contains('private')));
  });
}
