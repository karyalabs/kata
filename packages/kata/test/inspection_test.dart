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

  test('stable ordinals distinguish duplicate labels through filtering', () {
    final id = inspector.watchPicker(picker);
    picker.open();
    picker.commit(target: 'private-three');
    picker.search('Unavailable');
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

    picker.dismiss();
    expect(inspector.read(id)!.actions.map((a) => a.name), ['open', 'remove']);
    expect(snapshot.isOpen, isTrue);
  });

  test(
    'serialized diagnostics omit raw IDs, labels, queries and unknown targets',
    () {
      final id = inspector.watchPicker(picker);
      picker.open();
      picker.search('sensitive query');
      picker.commit(target: 'untrusted payload');
      final snapshot = inspector.read(id)!;

      expect(snapshot.history.last.target, isNull);
      expect(snapshot.history.last.outcome, Outcome.unknown);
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
      list.dispatch(SelectionAction.toggle, target: 'private-one');
      final first = inspector.read(id)!;
      list.dispatch(SelectionAction.select, target: 'private-one');
      list.dispatch(SelectionAction.toggle, target: 'private-two');
      final last = inspector.read(id)!;

      expect(first.anchor, 1);
      expect(first.history.single.outcome, Outcome.changed);
      expect(last.history.map((event) => event.outcome), [
        Outcome.unchanged,
        Outcome.disabled,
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
      final id = inspector.watchSelection(first);
      final done = first.events.drain<void>();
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
    list.setSelection(['private-three']);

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
    expect(picker.open(), Outcome.changed);
    expect(list.move(1), Outcome.changed);
  });

  test('zero retains only current state and negative limits are rejected', () {
    expect(() => InteractionInspector(historyLimit: -1), throwsRangeError);
    final current = InteractionInspector(historyLimit: 0);
    addTearDown(current.dispose);
    final id = current.watchPicker(picker);
    picker.open();
    expect(current.read(id)!.revision, 1);
    expect(current.read(id)!.history, isEmpty);
  });

  test('command events expose a position without the invocation payload', () {
    final commands = PickerController(_items, mode: PickerMode.command);
    addTearDown(commands.dispose);
    final id = inspector.watchPicker(commands);
    commands.open();
    commands.commit(target: 'private-three');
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
    expect(frame.history.single.outcome, Outcome.denied);
    expect(jsonEncode(frame), isNot(contains('private-three')));
    expect(port.snapshot(), before);
  });
}
