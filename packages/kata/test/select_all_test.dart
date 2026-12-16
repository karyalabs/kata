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
      list.dispatch(SelectionAction.toggle, target: 'atlas');
      list.move(1);
      final before = list.state;
      final events = <Transition>[];
      final subscription = list.events.listen(events.add);
      addTearDown(subscription.cancel);

      final outcome = list.dispatch(
        SelectionAction.selectAll,
        origin: Origin.keyboard,
      );

      expect(outcome, ResultCode.changed);
      expect(events.single.action, SelectionAction.selectAll);
      expect(events.single.origin, Origin.keyboard);
      expect(events.single.target, isNull);
      expect(events.single.before, same(before));
      expect(list.state.revision, before.revision + 1);
      expect(list.state.selected, {'atlas', 'orbit', 'mesa'});
      expect(list.state.active, 'orbit');
      expect(list.state.anchor, isNull);

      final selected = list.state;
      expect(list.dispatch(SelectionAction.selectAll), ResultCode.unchanged);
      expect(list.state, same(selected));
      list.move(1, extend: true);
      expect(list.state.selected, {'orbit', 'mesa'});
    },
  );

  test('full membership still clears an anchor exactly once', () {
    list.move(2, extend: true);
    expect(list.state.anchor, 'atlas');
    expect(list.state.selected, {'atlas', 'orbit', 'mesa'});
    final events = <Transition>[];
    final subscription = list.events.listen(events.add);
    addTearDown(subscription.cancel);

    expect(list.dispatch(SelectionAction.selectAll), ResultCode.changed);
    final cleared = list.state;
    expect(cleared.anchor, isNull);
    expect(cleared.active, 'mesa');
    expect(list.dispatch(SelectionAction.selectAll), ResultCode.unchanged);
    expect(list.state, same(cleared));
    expect(events.map((event) => event.outcome), [
      ResultCode.changed,
      ResultCode.unchanged,
    ]);
    expect(events.last.before, same(events.last.after));
  });

  test('scoped no-ops preserve a range and still report each attempt', () {
    list.move(1, extend: true);
    final before = list.state;
    final port = SelectionPort(
      list,
      visible: ['atlas', 'mesa'],
      writable: ['atlas', 'mesa'],
    );
    final events = <Transition>[];
    final subscription = list.events.listen(events.add);
    addTearDown(subscription.cancel);

    for (final (id, selected) in [('atlas', true), ('mesa', false)]) {
      expect(
        port.setSelected(id, selected: selected, revision: before.revision),
        ResultCode.unchanged,
      );
    }
    expect(list.state, same(before));
    expect(events.map((event) => event.action), [
      SelectionAction.select,
      SelectionAction.deselect,
    ]);
    for (final event in events) {
      expect(event.origin, Origin.agent);
      expect(event.outcome, ResultCode.unchanged);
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
    list.dispatch(SelectionAction.selectAll);
    list.replaceItems(const [..._projects, Choice('nova', 'Nova')]);
    expect(list.state.selected, {'atlas', 'orbit', 'mesa'});

    list.replaceItems(const [_archived]);
    expect(list.dispatch(SelectionAction.selectAll), ResultCode.unchanged);
    expect(list.state.selected, isEmpty);
    expect(list.state.active, isNull);
  });

  test('bulk selection is local and takes no row target', () {
    final port = SelectionPort(list, visible: ['atlas'], writable: ['atlas']);
    final offer = port.read();
    expect(offer.items.single.action, SelectionAction.select);
    expect(
      () => list.dispatch(SelectionAction.selectAll, target: 'atlas'),
      throwsArgumentError,
    );
    expect(
      () => list.dispatch(SelectionAction.selectAll, origin: Origin.agent),
      throwsArgumentError,
    );
    expect(list.state.selected, isEmpty);

    list.dispatch(SelectionAction.selectAll);
    expect(
      port.setSelected('atlas', selected: false, revision: offer.revision),
      ResultCode.stale,
    );
    expect(port.read().items.single.action, SelectionAction.deselect);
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
