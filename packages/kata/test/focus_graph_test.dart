import 'package:kata/kata.dart';
import 'package:test/test.dart';

// The Kata TV catalog from the lab: a vertical region of horizontal shelves.
// Northern Line is unavailable. My list appears only once something is saved.
FocusRegion catalog({List<String> myList = const []}) {
  FocusRegion shelf(String id, List<String> titles) => FocusRegion.linear(
    id: id,
    axis: FocusAxis.horizontal,
    children: [
      for (final title in titles)
        FocusStop(
          id == 'My list' ? '$title in My list' : title,
          enabled: title != 'Northern Line',
        ),
    ],
  );

  return FocusRegion.linear(
    id: 'catalog',
    children: [
      shelf('Continue watching', [
        'Sunward',
        'Northern Line',
        'Night Swim',
        'Frost',
        'Arcadia',
        'Halcyon',
      ]),
      if (myList.isNotEmpty) shelf('My list', myList),
      shelf('Short films', ['After Rain', 'Monsoon', 'Small Hours', 'Sundial']),
      shelf('Wild places', ['Tidewater', 'Alpine', 'Lost Coast', 'Evergreen']),
      shelf('Late night', ['Blue Hour', 'Transit', 'Last Light']),
    ],
  );
}

// The spatial lab board: three columns, six rows. Night Swim is a tall tile
// beside two shorter ones. Frost is disabled.
FocusRegion board({bool mirrored = false}) {
  FocusStop tile(
    String id, {
    required int column,
    required int row,
    required int span,
    bool enabled = true,
  }) {
    final left = (mirrored ? 2 - column : column) * 100.0;
    return FocusStop(
      id,
      enabled: enabled,
      bounds: (
        left: left,
        top: row * 50.0,
        right: left + 100,
        bottom: (row + span) * 50.0,
      ),
    );
  }

  return FocusRegion.spatial(
    id: 'board',
    children: [
      tile('Sunward', column: 0, row: 0, span: 3),
      tile('Monsoon', column: 0, row: 3, span: 3),
      tile('Night Swim', column: 1, row: 0, span: 6),
      tile('Alpine', column: 2, row: 0, span: 2),
      tile('Frost', column: 2, row: 2, span: 2, enabled: false),
      tile('Transit', column: 2, row: 4, span: 2),
    ],
  );
}

void main() {
  group('TV catalog', () {
    late FocusGraph graph;
    setUp(() {
      graph = FocusGraph(catalog())..apply(FocusOn('catalog'));
    });
    tearDown(() => graph.dispose());

    String? press(FocusDirection direction) => graph.move(direction).focused;

    test('each shelf remembers its title', () {
      expect(graph.focused, 'Sunward');
      expect(press(FocusDirection.up), 'Sunward');
      expect(press(FocusDirection.right), 'Night Swim');
      graph.apply(FocusOn('Halcyon'));

      expect(press(FocusDirection.down), 'After Rain');
      expect(press(FocusDirection.right), 'Monsoon');
      expect(press(FocusDirection.up), 'Halcyon');
      expect(press(FocusDirection.down), 'Monsoon');
      for (var i = 0; i < 3; i++) {
        press(FocusDirection.down);
      }
      expect(graph.focused, 'Blue Hour');
      expect(graph.state.path, ['catalog', 'Late night', 'Blue Hour']);
    });

    test('shelf and catalog edges hold focus', () {
      final atStart = graph.move(FocusDirection.left);
      expect(atStart.outcome, ResultCode.unchanged);
      expect(atStart.handled, isTrue);

      graph.apply(FocusOn('Last Light'));
      final atBottom = graph.move(FocusDirection.down);
      expect(atBottom.handled, isTrue);
      expect(atBottom.focused, 'Last Light');
    });

    test('removing a shelf restores the remembered title in its successor', () {
      press(FocusDirection.right);
      press(FocusDirection.down);
      press(FocusDirection.right);
      expect(graph.focused, 'Monsoon');
      press(FocusDirection.up);
      graph.replace(catalog(myList: ['Night Swim']));
      expect(press(FocusDirection.down), 'Night Swim in My list');

      graph.replace(catalog());
      expect(graph.focused, 'Monsoon');
    });

    test('removing a title keeps its neighbor in the same shelf', () {
      graph.replace(catalog(myList: ['Sunward', 'Night Swim', 'Halcyon']));
      graph.apply(FocusOn('Night Swim in My list'));

      graph.replace(catalog(myList: ['Sunward', 'Halcyon']));
      expect(graph.focused, 'Halcyon in My list');

      graph.replace(catalog(myList: ['Sunward']));
      expect(graph.focused, 'Sunward in My list');
    });

    test('a vanished title with no survivors in its shelf moves on', () {
      graph.replace(catalog(myList: ['Sunward']));
      graph.apply(FocusOn('My list'));
      graph.replace(catalog());
      expect(graph.focused, 'After Rain');
    });

    test('a shelf with only disabled titles is skipped', () {
      graph.replace(catalog(myList: ['Northern Line']));
      expect(press(FocusDirection.down), 'After Rain');
    });
  });

  group('spatial board', () {
    test('a tall tile returns to the lower card on reversal', () {
      final graph = FocusGraph(board())..apply(FocusOn('Sunward'));
      addTearDown(graph.dispose);

      expect(graph.move(FocusDirection.down).focused, 'Monsoon');
      expect(graph.move(FocusDirection.right).focused, 'Night Swim');
      final back = graph.move(FocusDirection.left);
      expect(back.focused, 'Monsoon');
      expect(back.decision!.retraced, isTrue);
    });

    test('mirroring keeps identity and changes the next physical move', () {
      final graph = FocusGraph(board())..apply(FocusOn('Sunward'));
      addTearDown(graph.dispose);
      graph.replace(board(mirrored: true));
      expect(graph.focused, 'Sunward');

      final edge = graph.move(FocusDirection.right);
      expect(edge.outcome, ResultCode.unchanged);
      expect(edge.decision!.destination, 'Sunward');
      expect(graph.move(FocusDirection.left).focused, 'Night Swim');
      expect(graph.move(FocusDirection.left).focused, 'Alpine');
      // Frost is disabled, so Down skips to Transit.
      expect(graph.move(FocusDirection.down).focused, 'Transit');
      expect(graph.move(FocusDirection.up).focused, 'Alpine');
    });
  });

  group('nested regions', () {
    // A delivery form whose address group has its own Street and City.
    FocusRegion form({bool bubble = true, bool wrap = false}) =>
        FocusRegion.linear(
          id: 'form',
          wrap: wrap,
          children: [
            const FocusStop('name'),
            FocusRegion.linear(
              id: 'address',
              bubbleAtEdge: bubble,
              children: const [FocusStop('street'), FocusStop('city')],
            ),
            const FocusStop('notes', enabled: false),
            const FocusStop('submit'),
          ],
        );

    test('an inner edge bubbles and re-entry restores the last field', () {
      final graph = FocusGraph(form())..apply(FocusOn('city'));
      addTearDown(graph.dispose);

      expect(graph.move(FocusDirection.down).focused, 'submit');
      expect(graph.move(FocusDirection.up).focused, 'city');
      graph.apply(FocusOn('name'));
      expect(graph.move(FocusDirection.down).focused, 'city');
    });

    test('an inner edge holds without bubbling and the outer edge wraps', () {
      final graph = FocusGraph(form(bubble: false, wrap: true))
        ..apply(FocusOn('city'));
      addTearDown(graph.dispose);

      expect(graph.move(FocusDirection.down).focused, 'city');
      graph.apply(FocusOn('submit'));
      expect(graph.move(FocusDirection.down).focused, 'name');
    });

    test('right to left swaps horizontal steps', () {
      final graph = FocusGraph(catalog(), rightToLeft: true)
        ..apply(FocusOn('Sunward'));
      addTearDown(graph.dispose);
      expect(graph.move(FocusDirection.left).focused, 'Night Swim');
    });

    test('rejects duplicate IDs anywhere in the tree', () {
      expect(
        () => FocusGraph(
          FocusRegion.linear(
            id: 'root',
            children: [
              const FocusStop('a'),
              FocusRegion.linear(id: 'inner', children: [const FocusStop('a')]),
            ],
          ),
        ),
        throwsArgumentError,
      );
    });
  });
}
