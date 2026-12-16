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
}
