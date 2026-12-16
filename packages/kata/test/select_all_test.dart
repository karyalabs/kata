import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:test/test.dart';

const _archived = Choice('old', 'Archived', enabled: false);
const _projects = [
  Choice('atlas', 'Atlas'),
  _archived,
  Choice('orbit', 'Orbit'),
  Choice('mesa', 'Mesa'),
];

void main() {
  late SelectionController list;

  setUp(() => list = SelectionController(_projects));
  tearDown(() => list.dispose());

  test(
    'one keyboard intent selects enabled rows and resets range selection',
    () {
      list.apply(const Toggle('atlas'));
      list.apply(const MoveActive(by: 1));
      final before = list.state;
      final events = <SelectionTransition>[];
      final subscription = list.transitions.listen(events.add);
      addTearDown(subscription.cancel);

      final outcome = list.apply(const SelectAll(), origin: Origin.keyboard);

      expect(outcome, ResultCode.changed);
      expect(events.single.intent, const SelectAll());
      expect(events.single.origin, Origin.keyboard);
      expect(events.single.before, same(before));
      expect(list.state.revision, before.revision + 1);
      expect(list.state.selected, {'atlas', 'orbit', 'mesa'});
      expect(list.state.active, 'orbit');
      expect(list.state.anchor, isNull);

      final selected = list.state;
      expect(list.apply(const SelectAll()), ResultCode.unchanged);
      expect(list.state, same(selected));
      list.apply(const MoveActive(by: 1, extend: true));
      expect(list.state.selected, {'orbit', 'mesa'});
    },
  );

  test('full membership still clears an anchor exactly once', () {
    list.apply(const MoveActive(by: 2, extend: true));
    expect(list.state.anchor, 'atlas');
    expect(list.state.selected, {'atlas', 'orbit', 'mesa'});
    final events = <SelectionTransition>[];
    final subscription = list.transitions.listen(events.add);
    addTearDown(subscription.cancel);

    expect(list.apply(const SelectAll()), ResultCode.changed);
    final cleared = list.state;
    expect(cleared.anchor, isNull);
    expect(cleared.active, 'mesa');
    expect(list.apply(const SelectAll()), ResultCode.unchanged);
    expect(list.state, same(cleared));
    expect(events.map((event) => event.result), [
      ResultCode.changed,
      ResultCode.unchanged,
    ]);
    expect(events.last.before, same(events.last.after));
  });

  test('scoped no-ops preserve a range and still report each attempt', () {
    list.apply(const MoveActive(by: 1, extend: true));
    final before = list.state;
    final port = SelectionPort(
      list,
      visible: ['atlas', 'mesa'],
      writable: ['atlas', 'mesa'],
    );
    final events = <SelectionTransition>[];
    final subscription = list.transitions.listen(events.add);
    addTearDown(subscription.cancel);

    for (final (id, selected) in [('atlas', true), ('mesa', false)]) {
      expect(
        port.setSelected(id, selected: selected, revision: before.revision),
        ResultCode.unchanged,
      );
    }
    expect(list.state, same(before));
    expect(events.map((event) => event.intent), [
      isA<Select>(),
      isA<Deselect>(),
    ]);
    for (final event in events) {
      expect(event.origin, Origin.agent);
      expect(event.result, ResultCode.unchanged);
      expect(event.before, same(before));
      expect(event.after, same(before));
    }

    expect(
      port.setSelected('atlas', selected: true, revision: before.revision - 1),
      ResultCode.stale,
    );
    expect(
      port.setSelected('orbit', selected: true, revision: before.revision),
      ResultCode.denied,
    );
  });

  test('select all applies only to the current collection', () {
    list.apply(const SelectAll());
    list.replaceItems(const [..._projects, Choice('nova', 'Nova')]);
    expect(list.state.selected, {'atlas', 'orbit', 'mesa'});

    list.replaceItems(const [_archived]);
    expect(list.apply(const SelectAll()), ResultCode.unchanged);
    expect(list.state.selected, isEmpty);
    expect(list.state.active, isNull);
  });

  test('bulk selection is local to the app', () {
    final port = SelectionPort(list, visible: ['atlas'], writable: ['atlas']);
    final offer = port.read();
    expect(offer.items.single.action, isA<Select>());
    expect(
      () => list.apply(const SelectAll(), origin: Origin.agent),
      throwsArgumentError,
    );
    expect(list.state.selected, isEmpty);

    list.apply(const SelectAll());
    expect(
      port.setSelected('atlas', selected: false, revision: offer.revision),
      ResultCode.stale,
    );
    expect(port.read().items.single.action, isA<Deselect>());
  });

  test('inspection offers one list action only while eligible rows exist', () {
    final inspector = InteractionInspector();
    addTearDown(inspector.dispose);
    final id = inspector.watchSelection(list);
    Iterable<InspectionAction> actions() => inspector
        .read(id)!
        .actions
        .where((action) => action.name == 'selectAll');

    expect(actions().single.targets, isEmpty);
    list.replaceItems(const [_archived]);
    expect(actions(), isEmpty);
    list.replaceItems(const []);
    expect(actions(), isEmpty);
  });
}
