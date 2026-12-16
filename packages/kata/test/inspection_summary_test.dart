import 'dart:convert';

import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:test/test.dart';

void main() {
  late InteractionInspector inspector;
  final rows = [
    for (var i = 0; i < 20; i++)
      Choice('id-$i', 'Private $i', enabled: i.isEven),
  ];

  setUp(() {
    inspector = InteractionInspector();
    addTearDown(inspector.dispose);
  });

  test('large selections keep exact counts and immutable previews', () {
    final list = SelectionController(rows);
    addTearDown(list.dispose);
    var focused = false;
    final id = inspector.watchSelection(list, readFocus: () => focused);
    list.apply(const MoveActive(by: 9, extend: true));
    final first = inspector.readSummary(id)!;
    expect(first.isSummary, isTrue);
    expect(first.visible, isEmpty);
    expect(first.visibleCount, 20);
    expect(first.selectedCount, 10);
    expect(first.selected, [1, 3, 5, 7, 9]);
    expect(first.active, 19);
    expect(first.activeSelected, isTrue);
    expect(first.hasFocus, isFalse);
    expect(first.selected.clear, throwsUnsupportedError);
    final select = first.actions.singleWhere((a) => a.name == 'select');
    expect(select.targetCount, 10);
    expect(select.targets, first.selected);
    expect(select.targets.clear, throwsUnsupportedError);
    expect(
      first.actions.singleWhere((a) => a.name == 'selectAll').targetCount,
      0,
    );
    expect(jsonEncode(first), isNot(contains('Private')));
    expect(first.toJson().containsKey('visible'), isFalse);

    focused = true;
    list.apply(const MoveActive(by: -1, extend: true));
    final next = inspector.readSummary(id)!;
    expect(next.hasFocus, isTrue);
    expect(next.selectedCount, 9);
    expect(next.history.length, first.history.length + 1);
    expect(next.actions.first.targets, same(first.actions.first.targets));
    expect(first.selectedCount, 10);
    final full = inspector.read(id)!;
    expect(full.isSummary, isFalse);
    expect(full.selected, hasLength(9));
    expect(full.visible, hasLength(20));
    expect(full.actions.first.targets, hasLength(10));
    expect(full.toJson().containsKey('visibleCount'), isFalse);
    expect(inspector.readSummary(id)!.toJson(), next.toJson());
    inspector.detach(id);
    expect(inspector.readSummary(id), isNull);
  });

  test('picker previews distinguish hidden tags from eligible matches', () {
    final picker = PickerController(rows, mode: PickerMode.multiple);
    addTearDown(picker.dispose);
    final id = inspector.watchPicker(picker);
    picker.apply(
      SetSelection(rows.reversed.where((r) => r.enabled).map((r) => r.id)),
    );
    picker.apply(const OpenPicker());
    picker.apply(const Search('Private 1'));
    final summary = inspector.readSummary(id)!;
    expect(summary.visibleCount, 11);
    expect(summary.selected, [19, 17, 15, 13, 11]);
    final remove = summary.actions.singleWhere((a) => a.name == 'remove');
    expect(remove.targetCount, 10);
    expect(remove.targets, summary.selected);
    final commit = summary.actions.singleWhere((a) => a.name == 'commit');
    expect(commit.targetCount, 5);
    expect(commit.targets, [11, 13, 15, 17, 19]);
    picker.replaceItems(rows.reversed);
    expect(
      inspector
          .readSummary(id)!
          .actions
          .singleWhere((a) => a.name == 'commit')
          .targets,
      commit.targets.reversed,
    );
    picker.apply(const DismissPicker());
    final closed = inspector.readSummary(id)!;
    expect(closed.visibleCount, 0);
    expect(closed.selectedCount, 10);
    expect(inspector.read(id)!.selected, hasLength(10));
  });
}
