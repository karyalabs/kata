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
