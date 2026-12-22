import 'dart:convert';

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

JsonMap grantIn(AgentSession session, String name) {
  final body = session.describe()['body']! as JsonMap;
  return (body['grants']! as JsonMap)[name]! as JsonMap;
}

// Secret is hidden from the agent, Mesa is read-only and Lumen is writable
// but disabled.
SelectionController projects() {
  final list = SelectionController(const [
    Choice('secret', 'Confidential'),
    Choice('orbit', 'Orbit'),
    Choice('mesa', 'Mesa'),
    Choice('lumen', 'Lumen', enabled: false),
    Choice('nova', 'Nova'),
  ]);
  addTearDown(list.dispose);
  return list;
}

AgentSession connect(SelectionController list, {Duration? lifetime}) {
  return AgentSession(
    grants: {
      'list': list.grant(
        visible: ['nova', 'lumen', 'mesa', 'orbit'],
        writable: ['nova', 'lumen', 'orbit'],
        intents: {Select, Deselect, UpdateMembership},
      ),
    },
    lifetime: lifetime,
  );
}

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
    final body = valid['body']! as JsonMap;
    final events = <Object>[];
    board.transitions.listen(events.add);
    for (final malformed in <Object?>[
      null,
      'grab',
      {...valid, 'revision': -1},
      {...valid}..remove('revision'),
      {...valid, 'authority': 'owner'},
      {
        ...valid,
        'body': {...body, 'authority': 'owner'},
      },
      {
        ...valid,
        'body': {
          ...body,
          'intent': {'type': 'arrangement.grab', 'id': ' '},
        },
      },
      {
        ...valid,
        'body': {
          'session': session.id,
          'grant': 'board',
          'intents': [body['intent'], null],
        },
      },
    ]) {
      expect(session.apply(malformed).code, ResultCode.invalid);
    }
    expect(events, isEmpty);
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
        'body': {...body, 'session': 'other'},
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
    expect(grantIn(session, 'board'), {'closed': true});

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

  test('should keep hidden tiles out of every announcement', () {
    String? heard() =>
        (grantIn(session, 'board')['state']! as JsonMap)['announcement']
            as String?;

    board.apply(const Grab('weather'));
    expect(heard(), startsWith('Weather grabbed'));
    board.apply(const Cancel());

    // The sentence about Calendar outlives the grab.
    board.apply(const Grab('calendar'));
    board.apply(const Drop());
    expect(board.state.announcement, startsWith('Calendar'));
    expect(heard(), isNull);

    // Weather lands on Calendar and pushes it down.
    board.apply(const Grab('weather'));
    board.apply(const Nudge(dx: 5));
    board.apply(const Drop());
    expect(board.state.announcement, contains('Moved down: Calendar'));
    expect(heard(), isNull);
  });

  test('should not let an agent search for a hidden label', () {
    final picker = PickerController(const [
      Choice('pub', 'Launch'),
      Choice('hr', 'Layoffs'),
    ]);
    final grant = picker.grant(visible: ['pub'], writable: ['pub']);
    ResultCode search(String text) {
      grant
        ..apply(const OpenPicker(), revision: picker.revision)
        ..apply(Search(text), revision: picker.revision);
      return grant.apply(const Commit(), revision: picker.revision);
    }

    expect(search('layoffs'), search('nothing like this'));
  });

  test('should not hint that a hidden choice matches a search', () {
    String? cursorAfterSearch({required String hidden}) {
      final picker = PickerController([
        Choice('hidden', hidden),
        const Choice('report', 'Salary report'),
      ]);
      addTearDown(picker.dispose);
      final grant = picker.grant(visible: ['report'], writable: ['report'])
        ..apply(const OpenPicker(), revision: 0)
        ..apply(const Search('salary'), revision: 1);
      return grant.view()['active'] as String?;
    }

    expect(cursorAfterSearch(hidden: 'Picnic'), 'report');
    expect(cursorAfterSearch(hidden: 'Salary cuts'), 'report');

    // A person keeps a cursor when the agent finds nothing it can see.
    final picker = PickerController(const [Choice('atlas', 'Atlas')]);
    addTearDown(picker.dispose);
    picker.grant(visible: const [])
      ..apply(const OpenPicker(), revision: 0)
      ..apply(const Search('at'), revision: 1);
    expect(picker.state.active, 'atlas');
  });

  test('should give hidden, unknown and read-only IDs the same denial', () {
    final list = projects();
    final session = connect(list);
    final description = grantIn(session, 'list');
    expect(jsonEncode(description), isNot(contains('secret')));
    expect(jsonEncode(description), isNot(contains('Confidential')));
    expect(description['writable'], ['orbit', 'nova']);

    final seen = <(Origin, ResultCode)>[];
    list.transitions.listen((event) => seen.add((event.origin, event.result)));
    for (final id in ['secret', 'missing', 'mesa']) {
      for (final intent in [
        Select(id),
        UpdateMembership({'orbit': true, id: true}),
      ]) {
        final result = session.apply(
          request(session, intent, revision: 0, grant: 'list'),
        );
        expect(result.code, ResultCode.denied);
        expect(result.value, isNull);
      }
    }
    expect(
      session
          .apply(
            request(session, const Select('lumen'), revision: 0, grant: 'list'),
          )
          .code,
      ResultCode.disabled,
    );
    expect(list.revision, 0);

    // The host still sees each refused attempt.
    expect(seen, [
      for (var i = 0; i < 6; i++) (Origin.agent, ResultCode.denied),
      (Origin.agent, ResultCode.disabled),
    ]);
  });

  test('should count every item a bulk intent would reach', () {
    final list = projects();
    const bulk = [SelectAll(), Extend('nova'), MoveActive(by: 1, extend: true)];
    final grant = list.grant(
      visible: ['orbit', 'nova'],
      writable: ['orbit', 'nova'],
      intents: {SelectAll, Extend, MoveActive},
    );
    for (final intent in bulk) {
      expect(grant.apply(intent, revision: 0), ResultCode.denied);
    }
    expect(list.state.selected, isEmpty);
  });

  test('should reject a grant that names an unknown item', () {
    final list = projects();
    expect(
      () => list.grant(visible: ['orbit', 'missing']),
      throwsArgumentError,
    );
    expect(
      () => list.grant(visible: ['orbit'], writable: ['mesa']),
      throwsArgumentError,
    );
  });

  test('should apply a retried request once and leave the cursor alone', () {
    final list = projects();
    final session = connect(list);
    list.apply(const Toggle('mesa'));
    final queued = jsonDecode(
      jsonEncode(
        request(
          session,
          const Select('orbit'),
          revision: list.revision,
          grant: 'list',
        ),
      ),
    );

    // Equivalent rows keep the request alive.
    list.replaceItems([...list.state.items]);
    expect(session.apply(queued).code, ResultCode.changed);
    expect(session.apply(queued).code, ResultCode.stale);
    expect(list.state.selected, {'orbit', 'mesa'});
    expect(list.state.active, 'mesa');
    expect(list.state.anchor, 'mesa');

    // The same list opened again starts at revision zero with a new session.
    final reopened = connect(projects());
    expect(reopened.apply(queued).code, ResultCode.wrongSession);
  });

  test('should close every session before observers see new items', () {
    final list = projects();
    late final AgentSession session;
    late final Grant grant;
    final original = list.state.items;
    var notified = 0;
    // This observer was here before the grants.
    list.transitions.listen((_) {
      notified++;
      expect(grantIn(session, 'list'), {'closed': true});
      expect(grant.view, throwsStateError);
    });
    session = connect(list);
    grant = list.grant(visible: const []);

    // Only a hidden label changes, then the original rows come back.
    list.replaceItems([const Choice('secret', 'Renamed'), ...original.skip(1)]);
    list.replaceItems(original);
    expect(notified, 2);
    expect(
      session
          .apply(
            request(
              session,
              const Select('orbit'),
              revision: list.revision,
              grant: 'list',
            ),
          )
          .code,
      ResultCode.revoked,
    );
    expect(list.state.selected, isEmpty);

    final board = Arrangement.grid(tiles: tiles);
    final disposed = board.grant(visible: ['news']);
    board.dispose();
    expect(disposed.isClosed, isTrue);
  });

  test('should close command grants before palettes update', () {
    final commands = Commands([const Command('open', 'Open')]);
    addTearDown(commands.dispose);
    final grant = commands.grant(allowed: ['open']);
    var closed = false;
    commands.palette().transitions.listen((_) => closed = grant.isClosed);

    commands.replaceCommands([const Command('open', 'Open secret plan')]);
    expect(closed, isTrue);
  });

  test('should hold a typed intent to the same checks', () {
    final list = projects();
    final session = connect(list);
    Result<JsonMap> apply(String id, {String? from, int revision = 0}) =>
        session.applyIntent(
          Select(id),
          session: from ?? session.id,
          grant: 'list',
          revision: revision,
        );

    expect(apply('orbit', from: 'other').code, ResultCode.wrongSession);
    expect(apply('secret').code, ResultCode.denied);
    expect(apply('orbit', revision: 1).code, ResultCode.stale);
    final applied = apply('orbit');
    expect(applied.code, ResultCode.changed);
    expect(applied.value!['revision'], 1);
    session.revoke();
    expect(apply('orbit', revision: 1).code, ResultCode.revoked);
  });

  test('should refuse reads and writes once the lifetime has passed', () {
    final list = projects();
    final session = connect(list, lifetime: Duration.zero);
    expect(session.describe, throwsStateError);
    expect(session.page('list', limit: 1).code, ResultCode.expired);
    expect(
      session
          .apply(
            request(session, const Select('orbit'), revision: 0, grant: 'list'),
          )
          .code,
      ResultCode.expired,
    );
    expect(list.revision, 0);
  });

  test('should let go of what an agent holds when its session expires', () {
    final grant = board.grant(visible: ['weather'], writable: ['weather'])
      ..apply(const Grab('weather'), revision: 0);
    expect(board.state.grabbed, 'weather');

    AgentSession(
      grants: {'board': grant},
      lifetime: Duration.zero,
    ).page('board', limit: 1);
    expect(board.state.grabbed, isNull);
  });

  test('should update membership atomically around private rows', () {
    final list = projects();
    list.apply(const Toggle('secret'));
    list.apply(const MoveActive(by: 2, extend: true));
    final before = list.state;
    expect(before.selected, {'secret', 'orbit', 'mesa'});
    final session = connect(list);
    ResultCode update(Map<String, bool> values, {int? revision}) => session
        .apply(
          request(
            session,
            UpdateMembership(values),
            revision: revision ?? list.revision,
            grant: 'list',
          ),
        )
        .code;

    expect(update({'nova': true, 'secret': false}), ResultCode.denied);
    expect(update({'nova': true, 'lumen': false}), ResultCode.disabled);
    expect(update({'nova': true}, revision: 0), ResultCode.stale);
    expect(update({'orbit': true, 'nova': false}), ResultCode.unchanged);
    expect(list.state, same(before));

    expect(update({'orbit': false, 'nova': true}), ResultCode.changed);
    expect(list.state.revision, before.revision + 1);
    expect(list.state.selected, {'secret', 'mesa', 'nova'});
    expect(list.state.active, 'mesa');
    expect(list.state.anchor, 'secret');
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
    expect(() => paged.page('list', limit: 0), throwsRangeError);
  });

  test('should bind a cursor to its session and grant', () {
    final list = projects();
    final session = AgentSession(
      grants: {
        'list': list.grant(visible: ['orbit', 'mesa']),
        'other': list.grant(visible: ['nova', 'mesa']),
        'empty': list.grant(visible: const []),
      },
    );
    final first = session.page('list', limit: 1).value!;
    final after = (first['page']! as JsonMap)['after']! as String;

    expect(
      session.page('other', limit: 1, after: after).code,
      ResultCode.invalid,
    );
    expect(
      session.page('list', limit: 1, after: 'nonsense').code,
      ResultCode.invalid,
    );
    expect(
      connect(list).page('list', limit: 1, after: after).code,
      ResultCode.wrongSession,
    );
    expect(session.page('empty', limit: 1).value!['page'], {
      'offset': 0,
      'total': 0,
    });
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
