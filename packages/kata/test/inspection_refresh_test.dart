import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:test/test.dart';

const _original = [Choice('a', 'Red'), Choice('b', 'Blue')];
const _renamed = [Choice('a', 'Blue'), Choice('b', 'Red')];

void main() {
  late InteractionInspector inspector;
  setUp(() => inspector = InteractionInspector());
  tearDown(() => inspector.dispose());

  test('a label change shares ordinals even during event delivery', () {
    final list = SelectionController(_original);
    addTearDown(list.dispose);
    list.apply(const SelectAll());
    late InspectionSnapshot during;
    late int id;
    final subscription = list.transitions.listen(
      (_) => during = inspector.read(id)!,
    );
    addTearDown(subscription.cancel);
    id = inspector.watchSelection(list);
    final before = inspector.read(id)!;

    list.replaceItems(_renamed);
    final after = inspector.read(id)!;
    expect(during.visible, same(before.visible));
    expect(after.visible, same(before.visible));
    expect(after.selected, same(before.selected));
    expect(after.actions.first.targets, same(before.actions.first.targets));
    expect(after.revision, before.revision + 1);
    expect(after.history.single.action, 'replace');
    expect(before.history, isEmpty);
  });

  test('eligibility changes and retired IDs invalidate projections', () {
    final list = SelectionController(_original);
    addTearDown(list.dispose);
    final id = inspector.watchSelection(list);
    list.replaceItems(_renamed);
    expect(inspector.read(id)!.actions.first.targets, [1, 2]);
    list.replaceItems(const [
      Choice('a', 'Blue', enabled: false),
      Choice('b', 'Red'),
    ]);
    expect(inspector.read(id)!.actions.first.targets, [2]);
    list.replaceItems([_renamed.last]);
    list.replaceItems(_original);
    expect(inspector.read(id)!.visible, [3, 2]);
  });

  test('renaming choices changes filtered membership at equal length', () {
    final picker = PickerController(_original);
    addTearDown(picker.dispose);
    final id = inspector.watchPicker(picker);
    picker.apply(const OpenPicker());
    picker.apply(const Search('Red'));
    final before = inspector.read(id)!;
    picker.replaceItems(_renamed);
    final after = inspector.read(id)!;
    expect(before.visible, [1]);
    expect(after.visible, [2]);
    expect(after.actions.last.targets, [2]);
  });
}
