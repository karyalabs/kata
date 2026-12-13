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

      expect(outcome, Outcome.changed);
      expect(events.single.action, SelectionAction.selectAll);
      expect(events.single.origin, Origin.keyboard);
      expect(events.single.target, isNull);
      expect(events.single.before, same(before));
      expect(list.state.revision, before.revision + 1);
      expect(list.state.selected, {'atlas', 'orbit', 'mesa'});
      expect(list.state.active, 'orbit');
      expect(list.state.anchor, isNull);

      final selected = list.state;
      expect(list.dispatch(SelectionAction.selectAll), Outcome.unchanged);
      expect(list.state, same(selected));
      list.move(1, extend: true);
      expect(list.state.selected, {'orbit', 'mesa'});
    },
  );

  test('select all applies only to the current collection', () {
    list.dispatch(SelectionAction.selectAll);
    list.replaceItems(const [..._projects, Choice('nova', 'Nova')]);
    expect(list.state.selected, {'atlas', 'orbit', 'mesa'});

    list.replaceItems(const [_archived]);
    expect(list.dispatch(SelectionAction.selectAll), Outcome.unchanged);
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
      Outcome.stale,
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
