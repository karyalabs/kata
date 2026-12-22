import 'dart:convert';

import 'package:kata/kata.dart';
import 'package:test/test.dart';

// A Canvas dashboard, 12 columns wide:
//
//   row 1:  News News News News Weather Weather Weather . . Calendar x3
//   row 2:  News News News News .       .       .       . . .
//   row 3:  .    .    .    .    .       .       Stocks x3 . . .
//
// Calendar is pinned by the host and cannot be grabbed.
const news = ArrangementTile(
  id: 'news',
  label: 'News',
  placement: GridPlacement(column: 0, row: 0, width: 4, height: 2),
);
const weather = ArrangementTile(
  id: 'weather',
  label: 'Weather',
  placement: GridPlacement(column: 4, row: 0, width: 3),
);
const stocks = ArrangementTile(
  id: 'stocks',
  label: 'Stocks',
  placement: GridPlacement(column: 6, row: 2, width: 3),
);
const calendar = ArrangementTile(
  id: 'calendar',
  label: 'Calendar',
  placement: GridPlacement(column: 9, row: 0, width: 3),
  enabled: false,
);

Arrangement dashboard() =>
    Arrangement.grid(tiles: const [news, weather, stocks, calendar]);

// The same board on a phone, as one list. Calendar is still pinned.
Arrangement phoneList() => Arrangement.list(const [
  news,
  weather,
  stocks,
  calendar,
  Choice('notes', 'Notes'),
]);

List<String> order(Arrangement list) => [
  for (final tile in list.state.tiles) tile.id,
];

GridPlacement placementOf(Arrangement board, String id) =>
    board.state.tiles.firstWhere((tile) => tile.id == id).placement;

void main() {
  test('should commit a keyboard move and announce where it landed', () {
    final board = dashboard();

    expect(board.apply(const Grab('weather')), ResultCode.changed);
    expect(board.apply(const Nudge(dx: 2, dy: 1)), ResultCode.changed);
    expect(board.apply(const Resize(dw: 1)), ResultCode.changed);
    expect(
      board.state.proposal,
      const GridPlacement(column: 6, row: 1, width: 4),
    );
    expect(placementOf(board, 'weather'), weather.placement);

    expect(board.apply(const Drop()), ResultCode.changed);
    expect(
      placementOf(board, 'weather'),
      const GridPlacement(column: 6, row: 1, width: 4),
    );
    expect(board.state.grabbed, isNull);
    expect(board.state.revision, 4);
    expect(
      board.state.announcement,
      'Weather moved to row 2, column 7. 4 columns wide.',
    );
  });

  test('should hold the proposal at the grid edges and name the edge', () {
    final board = dashboard()..apply(const Grab('news'));
    final revision = board.revision;

    expect(board.apply(const Nudge(dx: -1)), ResultCode.unchanged);
    expect(board.state.announcement, 'News is at the left edge.');
    expect(board.apply(const Nudge(dy: -1)), ResultCode.unchanged);
    expect(board.state.announcement, 'News is at the top edge.');
    expect(board.apply(const Resize(dw: 9)), ResultCode.unchanged);
    expect(board.state.announcement, 'News is at the right edge.');

    expect(board.state.proposal, news.placement);
    expect(board.revision, revision);
  });

  test('should restore the committed layout on cancel', () {
    final board = dashboard()
      ..apply(const Grab('weather'))
      ..apply(const Nudge(dx: 3, dy: 4))
      ..apply(const Resize(dh: 2));

    expect(board.apply(const Cancel()), ResultCode.changed);

    expect(board.state.tiles, const [news, weather, stocks, calendar]);
    expect(board.state.grabbed, isNull);
    expect(board.state.proposal, isNull);
    expect(
      board.state.announcement,
      'Weather returned to row 1, column 5. 3 columns wide.',
    );
  });

  test('should push overlapped tiles down in a cascade on drop', () {
    final board = dashboard()
      ..apply(const Grab('news'))
      ..apply(const Nudge(dx: 4));

    expect(board.apply(const Drop()), ResultCode.changed);

    // News covers Weather, so Weather drops below News onto Stocks' row,
    // which in turn pushes Stocks below Weather. Calendar is untouched.
    expect(placementOf(board, 'weather').row, 2);
    expect(placementOf(board, 'stocks').row, 3);
    expect(placementOf(board, 'calendar'), calendar.placement);
    expect(
      board.state.announcement,
      'News moved to row 1, column 5. 4 columns wide, 2 rows tall. '
      'Moved down: Weather, Stocks.',
    );
  });

  test('should reject grabs and moves that cannot apply', () {
    final board = dashboard();
    final transitions = <Transition<ArrangementState, ArrangementIntent>>[];
    board.transitions.listen(transitions.add);

    expect(board.apply(const Nudge(dx: 1)), ResultCode.unavailable);
    expect(board.apply(const Drop()), ResultCode.unavailable);
    expect(board.apply(const Grab('clock')), ResultCode.unknown);
    expect(board.apply(const Grab('calendar')), ResultCode.disabled);
    expect(transitions.every((t) => identical(t.before, t.after)), isTrue);

    board.apply(const Grab('weather'));
    expect(board.apply(const Grab('news')), ResultCode.denied);
    expect(board.state.grabbed, 'weather');

    expect(board.apply(const Drop()), ResultCode.changed);
    expect(board.state.grabbed, isNull);
    expect(board.state.announcement, 'Weather dropped. No change.');
  });

  test('should cancel the grab when the host removes the tile', () {
    final board = dashboard()
      ..apply(const Grab('weather'))
      ..apply(const Nudge(dy: 1));
    final transitions = <Transition<ArrangementState, ArrangementIntent>>[];
    board.transitions.listen(transitions.add);

    expect(board.replaceTiles(const [news, stocks]), ResultCode.changed);

    expect(board.state.grabbed, isNull);
    expect(board.state.proposal, isNull);
    expect(board.state.announcement, 'Weather is no longer available.');
    expect(transitions.single.intent, isNull);
    expect(() => board.replaceTiles(const [news, news]), throwsArgumentError);
  });

  test('should reorder a list and announce the new position', () {
    final list = phoneList();

    expect(list.apply(const Grab('weather')), ResultCode.changed);
    expect(list.state.announcement, 'Weather grabbed at position 2 of 5.');
    expect(list.apply(const Nudge(dy: 2)), ResultCode.changed);
    expect(list.state.announcement, 'Weather at position 4 of 5.');
    expect(order(list), ['news', 'weather', 'stocks', 'calendar', 'notes']);

    expect(list.apply(const Drop()), ResultCode.changed);
    expect(order(list), ['news', 'stocks', 'calendar', 'weather', 'notes']);
    expect(
      list.state.tiles[3].placement,
      const GridPlacement(column: 0, row: 3),
    );
    expect(list.state.announcement, 'Weather moved to position 4 of 5.');
  });

  test('should take any item as new list data', () {
    final list = phoneList()
      ..replaceTiles([
        ...phoneList().state.tiles,
        const Choice('todo', 'To do'),
      ]);
    expect(placementOf(list, 'todo').row, 5);
    expect(
      () => dashboard().replaceTiles([const Choice('todo', 'To do')]),
      throwsArgumentError,
    );
  });

  test('should stop a list item at either end and refuse grid moves', () {
    final list = phoneList()..apply(const Grab('news'));
    final revision = list.revision;

    expect(list.apply(const Nudge(dy: -1)), ResultCode.unchanged);
    expect(list.state.announcement, 'News is at the top.');
    expect(list.apply(const Nudge(dy: 5)), ResultCode.unchanged);
    expect(list.state.announcement, 'News is at the bottom.');
    expect(list.apply(const Nudge(dx: 1)), ResultCode.unavailable);
    expect(list.apply(const Resize(dw: 1)), ResultCode.unavailable);
    expect(list.revision, revision);
  });

  test('should deny an agent a list drop that shifts a read-only item', () {
    final list = phoneList();
    final grant = list.grant(
      visible: order(list),
      writable: const ['news', 'weather'],
    );

    ResultCode agent(ArrangementIntent intent) =>
        grant.apply(intent, revision: list.revision);

    // Moving Weather down past Stocks shifts Stocks up one position.
    agent(const Grab('weather'));
    agent(const Nudge(dy: 1));
    expect(agent(const Drop()), ResultCode.denied);

    agent(const Nudge(dy: -2));
    expect(agent(const Drop()), ResultCode.changed);
    expect(order(list).take(2), ['weather', 'news']);
  });

  test('should hold a one-step move to the rules of the drop it ends in', () {
    final board = dashboard();
    ResultCode agent(ArrangementIntent intent, {Set<Type>? intents}) => board
        .grant(
          visible: ['news', 'weather'],
          writable: ['weather'],
          intents: intents ?? const {Nudge, Resize, Drop},
        )
        .apply(intent, revision: board.revision);

    // Weather would land on Stocks and push it down.
    const down = Nudge(dy: 2, id: 'weather');
    expect(agent(down), ResultCode.denied);
    const wider = Resize(dw: 1, id: 'weather');
    expect(agent(wider, intents: {Resize}), ResultCode.denied);
    expect(agent(wider), ResultCode.changed);
    expect(board.revision, 1);

    // A person is not limited, and hears what moved.
    board.apply(down, origin: Origin.accessibility);
    expect(board.state.announcement, contains('Moved down: Stocks.'));
    expect(board.apply(const Nudge(dy: 9, id: 'moon')), ResultCode.unknown);
  });

  test('should finish what an agent began when a person names the tile', () {
    final board = dashboard();
    board.grant(visible: ['weather'], writable: ['weather'])
      ..apply(const Grab('weather'), revision: 0)
      ..apply(const Nudge(dy: 4), revision: 1);

    // A step an edge refuses leaves the agent to its work.
    board.apply(const Resize(dh: -1, id: 'weather'));
    expect(board.state.grabbedBy, Origin.agent);
    board.apply(const Nudge(dy: 1, id: 'weather'));
    expect(board.state.grabbed, isNull);
    expect(placementOf(board, 'weather').row, 5);
  });

  test('should let a person take over a tile an agent holds', () {
    final board = dashboard();
    final grant = board.grant(visible: ['weather'], writable: ['weather']);
    ResultCode agent(ArrangementIntent intent) =>
        grant.apply(intent, revision: board.revision);

    agent(const Grab('weather'));
    board.apply(const Nudge(dy: 1), origin: Origin.keyboard);
    expect(board.state.grabbedBy, Origin.keyboard);
    expect(agent(const Cancel()), ResultCode.unavailable);

    board.apply(const Cancel());
    agent(const Grab('weather'));
    board.replaceTiles(board.state.tiles.reversed);
    expect(board.state.grabbed, isNull, reason: 'its grant has closed');
  });

  test('should end an agent grab when an observer revokes its grant', () {
    final board = dashboard();
    final grant = board.grant(visible: ['weather'], writable: ['weather']);
    board.transitions.listen((event) {
      if (event.intent is Nudge) {
        grant.revoke();
      }
    });

    grant
      ..apply(const Grab('weather'), revision: board.revision)
      ..apply(const Nudge(dy: 1), revision: board.revision);
    expect(board.state.grabbed, isNull);
    expect(board.apply(const Nudge(dx: 1)), ResultCode.unavailable);
  });

  test('should refuse a move too far to add up', () {
    final board = dashboard();
    // An agent must not learn from this whether something hidden is held.
    expect(board.apply(const Nudge(dx: 2000000000)), ResultCode.unavailable);
    board.apply(const Grab('weather'));
    expect(board.apply(const Nudge(dx: 2000000000)), ResultCode.invalid);
    expect(board.apply(const Resize(dh: 2000000000)), ResultCode.invalid);

    // Even the longest steps leave a board that restores.
    const far = 999999990;
    board
      ..apply(const Cancel())
      ..apply(const Nudge(dy: far, id: 'weather'));
    expect(
      board.apply(const Nudge(dy: far, id: 'weather')),
      ResultCode.invalid,
    );
    board.apply(const Resize(dh: far, id: 'news'));
    expect(
      kataArrangementFormat
          .decode(kataArrangementFormat.encode(board.state.layout))
          .body
          .tiles,
      board.state.tiles,
    );
  });

  test('should restore a saved layout without the transient grab', () {
    final board = dashboard()
      ..apply(const Grab('weather'))
      ..apply(const Nudge(dy: 1))
      ..apply(const Drop())
      ..apply(const Grab('news'))
      ..apply(const Nudge(dx: 1));

    final saved = jsonDecode(
      jsonEncode(kataArrangementFormat.encode(board.state.layout)),
    );
    final restored = Arrangement.restore(
      kataArrangementFormat.decode(saved).body,
    );

    expect(restored.state.tiles, board.state.tiles);
    expect(restored.state.columns, 12);
    expect(restored.state.grabbed, isNull);
    expect(
      () => kataArrangementFormat.decode({
        ...kataArrangementFormat.encode(board.state.layout),
        'body': {
          'mode': 'grid',
          'columns': 2,
          'tiles': [news.toJson()],
        },
      }),
      throwsA(isA<DecodeException>()),
    );
  });

  test('should round-trip every arrangement intent through JSON', () {
    const intents = <ArrangementIntent>[
      Grab('weather'),
      Nudge(dx: -1, dy: 2),
      Resize(dw: 3, dh: -1),
      Drop(),
      Cancel(),
    ];

    for (final intent in intents) {
      final decoded = kataIntentFormat.decode(kataIntentFormat.encode(intent));
      expect(decoded.body, intent);
    }
  });
}
