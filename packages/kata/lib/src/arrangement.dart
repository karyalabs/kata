part of '../kata.dart';

/// Where a tile sits on an [Arrangement] grid, in cells.
///
/// [column] and [row] are zero-based. A valid placement has a [width] and
/// [height] of at least one cell and ends inside the grid width. Rows have
/// no limit: a board grows downward.
final class GridPlacement {
  const GridPlacement({
    required this.column,
    required this.row,
    this.width = 1,
    this.height = 1,
  });

  final int column;
  final int row;
  final int width;
  final int height;

  JsonMap _toJson() => {
    'column': column,
    'row': row,
    'width': width,
    'height': height,
  };

  /// The first column to the right of this placement.
  int get end => column + width;

  /// The first row below this placement.
  int get bottom => row + height;

  /// Whether the two placements share at least one cell.
  bool overlaps(GridPlacement other) =>
      column < other.end &&
      other.column < end &&
      row < other.bottom &&
      other.row < bottom;

  GridPlacement _copyWith({int? column, int? row, int? width, int? height}) {
    return GridPlacement(
      column: column ?? this.column,
      row: row ?? this.row,
      width: width ?? this.width,
      height: height ?? this.height,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GridPlacement &&
      other.column == column &&
      other.row == row &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(column, row, width, height);

  @override
  String toString() =>
      'GridPlacement(column: $column, row: $row, '
      'width: $width, height: $height)';
}

/// One tile on an [Arrangement] board.
///
/// The [label] names the tile in announcements. A disabled tile keeps its
/// place and can be pushed by other tiles, but cannot be grabbed.
final class ArrangementTile implements Item {
  const ArrangementTile({
    required this.id,
    required this.label,
    required this.placement,
    this.enabled = true,
  });

  @override
  final String id;
  @override
  final String label;
  final GridPlacement placement;
  @override
  final bool enabled;

  @override
  String? get description => null;

  JsonMap _toJson() => {
    'id': id,
    'label': label,
    if (!enabled) 'enabled': false,
    ...placement._toJson(),
  };

  ArrangementTile _placedAt(GridPlacement placement) => ArrangementTile(
    id: id,
    label: label,
    placement: placement,
    enabled: enabled,
  );

  @override
  bool operator ==(Object other) =>
      other is ArrangementTile &&
      other.id == id &&
      other.label == label &&
      other.placement == placement &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(id, label, placement, enabled);

  @override
  String toString() => 'ArrangementTile($id, $placement)';
}

/// A request to move or resize a tile on an [Arrangement].
///
/// A binding maps Space or a long press to [Grab], arrow keys to [Nudge],
/// Shift+arrows to [Resize], Space or Enter to [Drop] and Escape to
/// [Cancel].
sealed class ArrangementIntent extends KataIntent {
  const ArrangementIntent();
}

/// Pick up a tile, so later intents change its proposed placement.
final class Grab extends ArrangementIntent {
  const Grab(this.id);

  final String id;

  @override
  String get type => 'arrangement.grab';

  @override
  JsonMap get _fields => {'id': id};
}

/// Move the proposed placement by whole cells. Positive [dy] moves down.
final class Nudge extends ArrangementIntent {
  const Nudge({this.dx = 0, this.dy = 0});

  final int dx;
  final int dy;

  @override
  String get type => 'arrangement.nudge';

  @override
  JsonMap get _fields => {'dx': dx, 'dy': dy};
}

/// Change the proposed size by whole cells, keeping the top-left corner.
final class Resize extends ArrangementIntent {
  const Resize({this.dw = 0, this.dh = 0});

  final int dw;
  final int dh;

  @override
  String get type => 'arrangement.resize';

  @override
  JsonMap get _fields => {'dw': dw, 'dh': dh};
}

/// Commit the proposed placement and release the grab.
final class Drop extends ArrangementIntent {
  const Drop();

  @override
  String get type => 'arrangement.drop';
}

/// Release the grab and keep the committed layout.
final class Cancel extends ArrangementIntent {
  const Cancel();

  @override
  String get type => 'arrangement.cancel';
}

const _arrangementIntentTypes = <Type, String>{
  Grab: 'arrangement.grab',
  Nudge: 'arrangement.nudge',
  Resize: 'arrangement.resize',
  Drop: 'arrangement.drop',
  Cancel: 'arrangement.cancel',
};

final _arrangementIntentDecoders = <String, _IntentDecoder>{
  'arrangement.grab': (body) => body.done(Grab(body.id())),
  'arrangement.nudge': (body) => body.done(
    Nudge(
      dx: body.integer('dx', fallback: 0),
      dy: body.integer('dy', fallback: 0),
    ),
  ),
  'arrangement.resize': (body) => body.done(
    Resize(
      dw: body.integer('dw', fallback: 0),
      dh: body.integer('dh', fallback: 0),
    ),
  ),
  'arrangement.drop': (body) => body.done(const Drop()),
  'arrangement.cancel': (body) => body.done(const Cancel()),
};

/// One revision of an [Arrangement].
final class ArrangementState {
  const ArrangementState._({
    required this.columns,
    required this.tiles,
    required this.grabbed,
    required this.proposal,
    required this.revision,
    required this.announcement,
  });

  /// The grid width in cells.
  final int columns;

  /// The committed layout, in the host's tile order.
  final List<ArrangementTile> tiles;

  /// The grabbed tile, or null when nothing is grabbed.
  final String? grabbed;

  /// Where the grabbed tile would land on [Drop]. It may overlap other
  /// tiles until the drop resolves the collision. Null when nothing is
  /// grabbed.
  final GridPlacement? proposal;

  final int revision;

  /// A sentence for a screen reader describing the last result, such as
  /// 'Weather moved to row 2, column 7. 4 columns wide.' Empty at first.
  ///
  /// Written by the same rule that decided the result, so the words always
  /// match the move.
  final String announcement;

  ArrangementState _copyWith({
    List<ArrangementTile>? tiles,
    required String? grabbed,
    required GridPlacement? proposal,
    String? announcement,
    required int revision,
  }) {
    return ArrangementState._(
      columns: columns,
      tiles: tiles ?? this.tiles,
      grabbed: grabbed,
      proposal: proposal,
      revision: revision,
      announcement: announcement ?? this.announcement,
    );
  }
}

/// Keyboard-first rearranging of tiles on a dashboard grid.
///
/// Grab a tile, [Nudge] and [Resize] its proposed placement, then [Drop] to
/// commit or [Cancel] to restore the committed layout. Only one tile is
/// grabbed at a time. Every result writes [ArrangementState.announcement].
///
/// The revision advances when the layout, the grab or the proposal changes.
/// A move refused at an edge changes only the announcement, so it keeps
/// the revision and returns [ResultCode.unchanged]. The owner calls
/// [dispose].
final class Arrangement
    with _Transitions<ArrangementState, ArrangementIntent>
    implements Interaction<ArrangementState, ArrangementIntent> {
  /// A board [columns] cells wide. Invalid tiles throw [ArgumentError], as
  /// in [replaceTiles].
  Arrangement.grid({
    int columns = 12,
    required Iterable<ArrangementTile> tiles,
  }) {
    if (columns < 1) {
      throw ArgumentError.value(columns, 'columns', 'Expected at least one');
    }
    _state = ArrangementState._(
      columns: columns,
      tiles: _validateTiles(tiles, columns: columns),
      grabbed: null,
      proposal: null,
      revision: 0,
      announcement: '',
    );
  }

  late ArrangementState _state;

  @override
  ArrangementState get state => _state;

  @override
  int get revision => _state.revision;

  /// Lets an agent see the [visible] tiles and apply [intents], moving or
  /// resizing only [writable] ones, which must also be visible. See [Grant].
  ///
  /// A [Drop] also counts the tiles it would push down, so an agent cannot
  /// displace a tile it may not move.
  Grant grant({
    required Iterable<String> visible,
    Iterable<String> writable = const [],
    Set<Type> intents = const {Grab, Nudge, Resize, Drop, Cancel},
  }) {
    return _ControllerGrant<ArrangementState, ArrangementIntent>(
      this,
      kind: 'arrangement',
      family: _arrangementIntentTypes,
      intents: intents,
      visible: visible,
      writable: writable,
      targets: (state, intent) => switch (intent) {
        Grab(:final id) => [id],
        Nudge() || Resize() || Cancel() => [?state.grabbed],
        Drop() => _dropTargets(),
      },
      view: (state, visible) {
        final grabbed = _visibleId(state.grabbed, visible);
        return {
          'columns': state.columns,
          'tiles': [
            for (final tile in state.tiles)
              if (visible.contains(tile.id)) tile._toJson(),
          ],
          'grabbed': grabbed,
          if (grabbed != null && state.proposal != null)
            'proposal': state.proposal!._toJson(),
          // An announcement can name a hidden tile that was grabbed.
          if (grabbed != null || state.grabbed == null)
            'announcement': state.announcement,
        };
      },
    );
  }

  // The grabbed tile plus every tile a drop would push.
  List<String> _dropTargets() {
    final proposal = state.proposal;
    if (proposal == null) {
      return const [];
    }
    final tiles = _settleBelow(_grabbedTile._placedAt(proposal));
    return [
      for (final (index, tile) in tiles.indexed)
        if (tile.id == state.grabbed ||
            tile.placement != state.tiles[index].placement)
          tile.id,
    ];
  }

  @override
  ResultCode apply(ArrangementIntent intent, {Origin origin = Origin.app}) {
    _checkWritable();
    _checkOrigin(origin);
    final before = state;
    final result = switch (intent) {
      Grab(:final id) => _grab(id),
      Nudge(:final dx, :final dy) => _nudge(dx: dx, dy: dy),
      Resize(:final dw, :final dh) => _resize(dw: dw, dh: dh),
      Drop() => _drop(),
      Cancel() => _cancel(),
    };
    return _emit(before, intent, origin, result);
  }

  /// Replace the tiles in one transition with no intent: new tiles are host
  /// data. Tiles are kept as given; overlaps resolve on the next drop.
  ///
  /// A grab survives if its tile is still present and enabled, keeping its
  /// proposal. Otherwise the grab is cancelled. Blank or duplicate IDs and
  /// placements outside the grid throw [ArgumentError].
  ResultCode replaceTiles(Iterable<ArrangementTile> tiles) {
    _checkWritable();
    final before = state;
    final next = _validateTiles(tiles, columns: before.columns);
    if (_sameTiles(before.tiles, next)) {
      return _emit(before, null, Origin.app, ResultCode.unchanged);
    }

    var grabbed = before.grabbed;
    var proposal = before.proposal;
    String? announcement;
    if (grabbed != null) {
      final tile = _tileIn(next, grabbed);
      if (tile == null || !tile.enabled) {
        announcement =
            '${_tileIn(before.tiles, grabbed)!.label} '
            'is no longer available.';
        grabbed = null;
        proposal = null;
      }
    }
    _state = before._copyWith(
      tiles: next,
      grabbed: grabbed,
      proposal: proposal,
      announcement: announcement,
      revision: before.revision + 1,
    );
    return _emit(before, null, Origin.app, ResultCode.changed);
  }

  ResultCode _grab(String id) {
    final tile = _tileIn(state.tiles, id);
    if (tile == null) {
      return ResultCode.unknown;
    }
    if (!tile.enabled) {
      return ResultCode.disabled;
    }
    if (state.grabbed != null) {
      return state.grabbed == id ? ResultCode.unchanged : ResultCode.denied;
    }

    _write(
      grabbed: id,
      proposal: tile.placement,
      announcement: '${tile.label} grabbed at ${_describe(tile.placement)}',
    );
    return ResultCode.changed;
  }

  /// A nudge that would cross the left, right or top edge moves nothing
  /// and names the edge. The bottom has no edge.
  ResultCode _nudge({required int dx, required int dy}) {
    final from = state.proposal;
    if (from == null) {
      return ResultCode.unavailable;
    }
    if (dx == 0 && dy == 0) {
      return ResultCode.unchanged;
    }

    final label = _grabbedTile.label;
    final to = from._copyWith(column: from.column + dx, row: from.row + dy);
    final edge = to.column < 0
        ? 'left edge'
        : to.end > state.columns
        ? 'right edge'
        : to.row < 0
        ? 'top edge'
        : null;
    if (edge != null) {
      _announce('$label is at the $edge.');
      return ResultCode.unchanged;
    }

    _write(
      grabbed: state.grabbed,
      proposal: to,
      announcement: '$label at row ${to.row + 1}, column ${to.column + 1}.',
    );
    return ResultCode.changed;
  }

  /// A resize keeps the top-left corner. One that would shrink below one
  /// cell or cross the right edge changes nothing and says why.
  ResultCode _resize({required int dw, required int dh}) {
    final from = state.proposal;
    if (from == null) {
      return ResultCode.unavailable;
    }
    if (dw == 0 && dh == 0) {
      return ResultCode.unchanged;
    }

    final label = _grabbedTile.label;
    final to = from._copyWith(width: from.width + dw, height: from.height + dh);
    final limit = to.width < 1
        ? 'is one column wide'
        : to.end > state.columns
        ? 'is at the right edge'
        : to.height < 1
        ? 'is one row tall'
        : null;
    if (limit != null) {
      _announce('$label $limit.');
      return ResultCode.unchanged;
    }

    _write(
      grabbed: state.grabbed,
      proposal: to,
      announcement: '$label is ${_size(to)}.',
    );
    return ResultCode.changed;
  }

  /// Commit the proposal, then push overlapping tiles down (see
  /// [_settleBelow]). With no net change the layout stays, but releasing
  /// the grab is still a change.
  ResultCode _drop() {
    final proposal = state.proposal;
    if (proposal == null) {
      return ResultCode.unavailable;
    }

    final dropped = _grabbedTile;
    final tiles = _settleBelow(dropped._placedAt(proposal));
    final pushed = [
      for (final (index, tile) in tiles.indexed)
        if (tile.id != dropped.id &&
            tile.placement != state.tiles[index].placement)
          tile.label,
    ];
    if (proposal == dropped.placement && pushed.isEmpty) {
      _write(
        grabbed: null,
        proposal: null,
        announcement: '${dropped.label} dropped. No change.',
      );
      return ResultCode.changed;
    }

    final moved = pushed.isEmpty ? '' : ' Moved down: ${pushed.join(', ')}.';
    _write(
      tiles: tiles,
      grabbed: null,
      proposal: null,
      announcement: '${dropped.label} moved to ${_describe(proposal)}$moved',
    );
    return ResultCode.changed;
  }

  ResultCode _cancel() {
    if (state.grabbed == null) {
      return ResultCode.unavailable;
    }

    final tile = _grabbedTile;
    _write(
      grabbed: null,
      proposal: null,
      announcement: '${tile.label} returned to ${_describe(tile.placement)}',
    );
    return ResultCode.changed;
  }

  /// Resolve collisions after a drop. Returns the tiles in their original
  /// order.
  ///
  /// The dropped tile keeps its place. The other tiles settle one at a
  /// time, top to bottom, then left to right, then in tile order. A tile
  /// that overlaps an already settled tile moves down to the bottom edge
  /// of that tile, repeating until it fits. Tiles only move down, never
  /// sideways, so a push cascades through the column below the drop.
  List<ArrangementTile> _settleBelow(ArrangementTile dropped) {
    final others = [
      for (final (index, tile) in state.tiles.indexed)
        if (tile.id != dropped.id) (index: index, tile: tile),
    ];
    others.sort((a, b) {
      final pa = a.tile.placement;
      final pb = b.tile.placement;
      if (pa.row != pb.row) {
        return pa.row.compareTo(pb.row);
      }
      if (pa.column != pb.column) {
        return pa.column.compareTo(pb.column);
      }
      return a.index.compareTo(b.index);
    });

    final settled = <String, ArrangementTile>{dropped.id: dropped};
    for (final (index: _, :tile) in others) {
      var placement = tile.placement;
      while (true) {
        final blocker = _firstOverlap(placement, settled.values);
        if (blocker == null) {
          break;
        }
        placement = placement._copyWith(row: blocker.bottom);
      }
      settled[tile.id] = tile._placedAt(placement);
    }
    return List.unmodifiable([
      for (final tile in state.tiles) settled[tile.id]!,
    ]);
  }

  GridPlacement? _firstOverlap(
    GridPlacement placement,
    Iterable<ArrangementTile> settled,
  ) {
    for (final tile in settled) {
      if (tile.placement.overlaps(placement)) {
        return tile.placement;
      }
    }
    return null;
  }

  ArrangementTile get _grabbedTile => _tileIn(state.tiles, state.grabbed!)!;

  void _write({
    List<ArrangementTile>? tiles,
    required String? grabbed,
    required GridPlacement? proposal,
    required String announcement,
  }) {
    _state = state._copyWith(
      tiles: tiles,
      grabbed: grabbed,
      proposal: proposal,
      announcement: announcement,
      revision: state.revision + 1,
    );
  }

  // Refusals at an edge still tell the user why. Only the announcement
  // changes, so the revision stays.
  void _announce(String announcement) {
    _state = state._copyWith(
      grabbed: state.grabbed,
      proposal: state.proposal,
      announcement: announcement,
      revision: state.revision,
    );
  }
}

// Rows and columns are one-based in speech.
String _describe(GridPlacement placement) =>
    'row ${placement.row + 1}, column ${placement.column + 1}. '
    '${_size(placement)}.';

String _size(GridPlacement placement) {
  final width = placement.width == 1
      ? '1 column wide'
      : '${placement.width} columns wide';
  if (placement.height == 1) {
    return width;
  }
  return '$width, ${placement.height} rows tall';
}

ArrangementTile? _tileIn(List<ArrangementTile> tiles, String id) {
  for (final tile in tiles) {
    if (tile.id == id) {
      return tile;
    }
  }
  return null;
}

bool _sameTiles(List<ArrangementTile> before, List<ArrangementTile> after) {
  if (before.length != after.length) {
    return false;
  }
  for (var i = 0; i < before.length; i++) {
    if (before[i] != after[i]) {
      return false;
    }
  }
  return true;
}

List<ArrangementTile> _validateTiles(
  Iterable<ArrangementTile> tiles, {
  required int columns,
}) {
  final ids = <String>{};
  final result = <ArrangementTile>[];
  for (final tile in tiles) {
    if (tile.id.trim().isEmpty || !ids.add(tile.id)) {
      throw ArgumentError.value(
        tile.id,
        'tiles',
        'Expected a unique nonempty tile ID',
      );
    }
    final placement = tile.placement;
    if (placement.column < 0 ||
        placement.row < 0 ||
        placement.width < 1 ||
        placement.height < 1 ||
        placement.end > columns) {
      throw ArgumentError.value(
        placement,
        'tiles',
        'Expected ${tile.id} inside a grid $columns columns wide',
      );
    }
    result.add(tile);
  }
  return List.unmodifiable(result);
}
