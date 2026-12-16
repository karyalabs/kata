import 'dart:async';

import 'package:kata/kata.dart';
import 'package:test/test.dart';

const atlas = Choice('atlas', 'Atlas');
const orbit = Choice('orbit', 'Orbit');
const mesa = Choice('mesa', 'Mesa');

void main() {
  late PickerController picker;

  setUp(() {
    picker = PickerController([atlas, orbit], mode: PickerMode.multiple)
      ..apply(const OpenPicker());
    addTearDown(picker.dispose);
  });

  test('the newest request wins even if its results are unchanged', () async {
    final events = <PickerTransition>[];
    picker.transitions.listen(events.add);
    final older = Completer<List<Choice>>();
    final first = picker.refreshItems(older.future);
    final before = picker.state;

    expect(
      await picker.refreshItems(Future.value([atlas, orbit])),
      ResultCode.unchanged,
    );
    older.complete([mesa]);
    expect(await first, ResultCode.stale);
    expect(picker.state, same(before));
    expect(events.single.intent, isNull);
  });

  test(
    'an older response cannot publish while a newer request is pending',
    () async {
      final newer = Completer<List<Choice>>();
      final first = picker.refreshItems(Future.value([mesa]));
      final second = picker.refreshItems(newer.future);
      expect(await first, ResultCode.stale);
      expect(picker.items, [atlas, orbit]);

      newer.complete([orbit]);
      expect(await second, ResultCode.changed);
      expect(picker.items, [orbit]);
    },
  );

  test(
    'navigation and tag edits while loading survive the new snapshot',
    () async {
      final pending = picker.refreshItems(Future.value([mesa, orbit, atlas]));
      picker.apply(const MoveActive(by: 1));
      picker.apply(const Commit());
      expect(await pending, ResultCode.changed);
      expect(picker.state.active, 'orbit');
      expect(picker.selectedItems, [orbit]);
    },
  );

  test(
    'returning to the same text or reopening cannot revive a response',
    () async {
      final oldQuery = picker.refreshItems(Future.value([mesa]));
      picker.apply(const Search('or'));
      picker.apply(const Search(''));
      expect(await oldQuery, ResultCode.stale);

      final oldSession = picker.refreshItems(Future.value([mesa]));
      picker.apply(const DismissPicker());
      picker.apply(const OpenPicker());
      expect(await oldSession, ResultCode.stale);
      expect(picker.items, [atlas, orbit]);
    },
  );

  test(
    'even an identical direct replacement supersedes pending work',
    () async {
      final pending = picker.refreshItems(Future.value([mesa]));
      picker.replaceItems([atlas, orbit]);
      expect(await pending, ResultCode.stale);
    },
  );

  test('a failed request never falls back to an older result', () async {
    final older = picker.refreshItems(Future.value([mesa]));
    final failed = picker.refreshItems(Future.error(StateError('offline')));
    await expectLater(failed, throwsStateError);
    expect(await older, ResultCode.stale);
    expect(picker.items, [atlas, orbit]);
    await expectLater(
      picker.refreshItems(Future.value([mesa, mesa])),
      throwsArgumentError,
    );
    expect(picker.items, [atlas, orbit]);
  });

  test('a direct update during lazy iteration takes precedence', () async {
    Iterable<Choice> rows() sync* {
      picker.replaceItems([orbit]);
      yield mesa;
    }

    expect(await picker.refreshItems(Future.value(rows())), ResultCode.stale);
    expect(picker.items, [orbit]);
  });

  test(
    'a search observer can schedule a refresh without nested delivery',
    () async {
      final actions = <String>[];
      late Future<ResultCode> response;
      picker.transitions.listen((event) {
        actions.add(event.intent?.type ?? 'replace');
        if (event.intent is Search) {
          response = picker.refreshItems(Future.value([atlas, orbit, mesa]));
        }
      });

      picker.apply(const Search('mes'));
      expect(actions, ['picker.search']);
      expect(await response, ResultCode.changed);
      expect(actions, ['picker.search', 'replace']);
      expect(picker.state.visible, [mesa]);
    },
  );

  test(
    'command activation closes the session before delayed results arrive',
    () async {
      final commands = PickerController([atlas], mode: PickerMode.command)
        ..apply(const OpenPicker());
      addTearDown(commands.dispose);
      final events = <PickerTransition>[];
      commands.transitions.listen(events.add);

      final pending = commands.refreshItems(Future.value([orbit]));
      commands.apply(const Commit());
      expect(await pending, ResultCode.stale);
      expect(events.single.committed, 'atlas');
      expect(commands.state.isOpen, isFalse);
    },
  );

  test('disposing a picker ignores late data before iterating it', () async {
    final owner = PickerController([atlas]);
    final lateData = owner.refreshItems(Future.value([mesa, mesa]));
    owner.dispose();
    expect(await lateData, ResultCode.stale);
  });
}
