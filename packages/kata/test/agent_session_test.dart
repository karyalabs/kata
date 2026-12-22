import 'package:kata/agent.dart';
import 'package:kata/kata.dart';
import 'package:test/test.dart';

// News is visible but read-only for the agent. Calendar is hidden.
final tiles = [
  const ArrangementTile(
    id: 'news',
    label: 'News',
    placement: GridPlacement(column: 0, row: 0, width: 4, height: 2),
  ),
  const ArrangementTile(
    id: 'weather',
    label: 'Weather',
    placement: GridPlacement(column: 4, row: 0, width: 3),
  ),
  const ArrangementTile(
    id: 'calendar',
    label: 'Calendar',
    placement: GridPlacement(column: 9, row: 0, width: 3),
  ),
];

JsonMap request(
  AgentSession session,
  KataIntent intent, {
  required int revision,
  String grant = 'board',
}) => {
  'format': 'kata.agent',
  'version': 1,
  'revision': revision,
  'body': {'session': session.id, 'grant': grant, 'intent': intent.toJson()},
};

void main() {
  late Arrangement board;
  late AgentSession session;
  setUp(() {
    board = Arrangement.grid(tiles: tiles);
    session = AgentSession(
      grants: {
        'board': board.grant(
          visible: ['news', 'weather'],
          writable: ['weather'],
        ),
      },
    );
    addTearDown(board.dispose);
  });

  test('should move a writable tile through JSON requests', () {
    final description = session.describe();
    expect(description['format'], 'kata.session');
    final grant = (description['body']! as JsonMap)['grants']! as JsonMap;
    final boardGrant = grant['board']! as JsonMap;
    expect(boardGrant['writable'], ['weather']);
    final state = boardGrant['state']! as JsonMap;
    expect(
      [for (final tile in state['tiles']! as List) (tile as JsonMap)['id']],
      ['news', 'weather'],
    );

    final origins = <Origin>[];
    board.transitions.listen((event) => origins.add(event.origin));
    var revision = boardGrant['revision']! as int;
    for (final intent in const [Grab('weather'), Nudge(dx: 1), Drop()]) {
      final result = session.apply(
        request(session, intent, revision: revision),
      );
      expect(result.code, ResultCode.changed);
      revision = result.value!['revision']! as int;
    }
    expect(
      board.state.tiles[1].placement,
      const GridPlacement(column: 5, row: 0, width: 3),
    );
    expect(origins, everyElement(Origin.agent));
  });

  test('should deny intents outside the grant without changing the board', () {
    final revision = board.revision;
    for (final intent in const [Grab('news'), Grab('calendar'), Toggle('a')]) {
      expect(
        session.apply(request(session, intent, revision: revision)).code,
        ResultCode.denied,
      );
    }
    expect(
      session
          .apply(request(session, const Drop(), revision: revision + 1))
          .code,
      ResultCode.stale,
    );

    // A drop onto News would push it down, and News is read-only.
    board.apply(const Grab('weather'));
    board.apply(const Nudge(dx: -1));
    expect(
      session
          .apply(request(session, const Drop(), revision: board.revision))
          .code,
      ResultCode.denied,
    );
    expect(board.state.grabbed, 'weather');
    expect(board.state.tiles[0].placement.row, 0);
  });

  test('should reject malformed, foreign and closed requests', () {
    final valid = request(session, const Grab('weather'), revision: 0);
    expect(
      session.apply({...valid, 'version': 2}).code,
      ResultCode.unsupportedVersion,
    );
    expect(
      session.apply({...valid, 'format': 'kata.intent'}).code,
      ResultCode.invalid,
    );
    expect(
      session.apply({
        ...valid,
        'body': {...valid['body']! as JsonMap, 'session': 'other'},
      }).code,
      ResultCode.wrongSession,
    );
    expect(
      session
          .apply(
            request(session, const Grab('weather'), revision: 0, grant: 'list'),
          )
          .code,
      ResultCode.denied,
    );

    // New tiles from the host close the grant.
    board.replaceTiles(tiles.reversed);
    expect(
      session
          .apply(
            request(session, const Grab('weather'), revision: board.revision),
          )
          .code,
      ResultCode.revoked,
    );
    final grants =
        (session.describe()['body']! as JsonMap)['grants']! as JsonMap;
    expect(grants['board'], {'closed': true});

    session.revoke();
    expect(session.apply(valid).code, ResultCode.revoked);
    expect(session.describe, throwsStateError);
  });

  test('should hide unseen items from selection and picker views', () {
    final list = SelectionController(const [
      Choice('a', 'Atlas'),
      Choice('o', 'Orbit'),
      Choice('s', 'Secret'),
    ]);
    final picker = PickerController(const [
      Choice('a', 'Atlas'),
      Choice('s', 'Secret'),
    ]);
    addTearDown(list.dispose);
    addTearDown(picker.dispose);
    final listGrant = list.grant(visible: ['a', 'o'], writable: ['a']);
    final pickerGrant = picker.grant(visible: ['a'], writable: ['a']);

    expect(listGrant.apply(const Toggle('a'), revision: 0), ResultCode.changed);
    expect(listGrant.apply(const Toggle('s'), revision: 1), ResultCode.denied);
    expect(listGrant.view()['items'], [
      {'id': 'a', 'label': 'Atlas', 'selected': true},
      {'id': 'o', 'label': 'Orbit'},
    ]);

    picker.apply(const OpenPicker());
    expect(
      pickerGrant.apply(const Search(''), revision: 1),
      ResultCode.unchanged,
    );
    expect(pickerGrant.view()['results'], [
      {'id': 'a', 'label': 'Atlas'},
    ]);
    expect(
      pickerGrant.apply(const Commit('a'), revision: picker.revision),
      ResultCode.changed,
    );
    expect(picker.state.selected, {'a'});
  });

  test('should page a large grant and reject a stale continuation', () {
    final list = SelectionController([
      for (var i = 0; i < 5; i++) Choice('item-$i', 'Item $i'),
    ]);
    addTearDown(list.dispose);
    final paged = AgentSession(
      grants: {
        'list': list.grant(
          visible: ['item-0', 'item-1', 'item-2', 'item-4'],
          writable: ['item-0', 'item-4'],
        ),
      },
    );

    final first = paged.page('list', limit: 2).value!;
    final items = (first['state']! as JsonMap)['items']! as List;
    expect(
      [for (final item in items) (item as JsonMap)['id']],
      ['item-0', 'item-1'],
    );
    expect(first['writable'], ['item-0']);
    final page = first['page']! as JsonMap;
    expect(page['offset'], 0);
    expect(page['total'], 4);

    final last = paged.page('list', limit: 2, after: page['after'] as String?);
    expect(last.code, ResultCode.unchanged);
    expect(last.value!['writable'], ['item-4']);
    expect(last.value!['page'], {'offset': 2, 'total': 4});

    // Any change to the controller ends the old sequence.
    list.apply(const Toggle('item-1'));
    expect(
      paged.page('list', limit: 2, after: page['after'] as String?).code,
      ResultCode.stale,
    );
    expect(paged.page('list', limit: 2).code, ResultCode.unchanged);
  });

  test('should apply a batch in order and stop at the first rejection', () {
    final list = SelectionController(const [
      Choice('a', 'Atlas'),
      Choice('l', 'Locked', enabled: false),
      Choice('m', 'Mesa'),
    ]);
    addTearDown(list.dispose);
    final batches = AgentSession(
      grants: {
        'list': list.grant(
          visible: ['a', 'l', 'm'],
          writable: ['a', 'l', 'm'],
          intents: {Select, Deselect, UpdateMembership},
        ),
      },
    );
    JsonMap batch(List<KataIntent> intents, {required int revision}) => {
      'format': 'kata.agent',
      'version': 1,
      'revision': revision,
      'body': {
        'session': batches.id,
        'grant': 'list',
        'intents': [for (final intent in intents) intent.toJson()],
      },
    };

    final partial = batches.apply(
      batch(const [Select('a'), Select('l'), Select('m')], revision: 0),
    );
    expect(partial.code, ResultCode.changed);
    expect(partial.value!['results'], ['changed', 'disabled']);
    expect(list.state.selected, {'a'});

    // A disallowed type or an old revision rejects before anything runs.
    expect(
      batches
          .apply(batch(const [Deselect('a'), Toggle('m')], revision: 1))
          .code,
      ResultCode.denied,
    );
    expect(
      batches.apply(batch(const [Deselect('a')], revision: 0)).code,
      ResultCode.stale,
    );
    expect(list.state.selected, {'a'});

    list.apply(const Highlight('m'));
    final swap = batches.apply(
      batch([
        UpdateMembership({'a': false, 'm': true}),
      ], revision: list.revision),
    );
    expect(swap.value!['results'], ['changed']);
    expect(list.state.selected, {'m'});
    expect(list.state.active, 'm');
  });
}
