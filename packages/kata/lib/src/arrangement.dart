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

  /// Decodes the object [toJson] writes. Strict: a missing, extra or
  /// mistyped field, a negative [column] or [row], or a size under one cell
  /// throws [DecodeException]. The grid width is checked by the
  /// [Arrangement] that uses the placement.
  factory GridPlacement.fromJson(Object? json) {
    final fields = _objectFields(json, 'a placement');
    return fields.done(_readPlacement(fields));
  }

  final int column;
  final int row;
  final int width;
  final int height;

  /// The JSON form: `{"column": 0, "row": 0, "width": 1, "height": 1}`.
  JsonMap toJson() => {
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
    this.description,
  });

  /// Decodes the object [toJson] writes. Strict like
  /// [GridPlacement.fromJson]; a blank [id] also throws [DecodeException].
  factory ArrangementTile.fromJson(Object? json) {
    final fields = _objectFields(json, 'a tile');
    return fields.done(
      ArrangementTile(
        id: fields.id(),
        label: fields.text('label'),
        description: fields.optionalText('description'),
        enabled: fields.flag('enabled', fallback: true),
        placement: _readPlacement(fields),
      ),
    );
  }

  @override
  final String id;
  @override
  final String label;
  final GridPlacement placement;
  @override
  final bool enabled;

  @override
  final String? description;

  /// The JSON form: the id, the label, a description if there is one,
  /// `"enabled": false` for a disabled tile, and the placement's fields
  /// inline.
  JsonMap toJson() => {
    'id': id,
    'label': label,
    'description': ?description,
    if (!enabled) 'enabled': false,
    ...placement.toJson(),
  };

  ArrangementTile _placedAt(GridPlacement placement) => ArrangementTile(
    id: id,
    label: label,
    placement: placement,
    enabled: enabled,
    description: description,
  );

  @override
  bool operator ==(Object other) =>
      other is ArrangementTile &&
      other.id == id &&
      other.label == label &&
      other.placement == placement &&
      other.enabled == enabled &&
      other.description == description;

  @override
  int get hashCode => Object.hash(id, label, placement, enabled, description);

  @override
  String toString() => 'ArrangementTile($id, $placement)';
}

_FieldReader _objectFields(Object? json, String what) {
  if (json is! JsonMap) {
    throw DecodeException('Expected $what object.', source: json);
  }
  return _FieldReader.object(json);
}

GridPlacement _readPlacement(_FieldReader fields) {
  int read(String key, {required int min}) {
    final value = fields.integer(key);
    if (value < min) {
      throw DecodeException(
        'Expected at least $min.',
        path: '/$key',
        source: fields._body,
      );
    }
    return value;
  }

  return GridPlacement(
    column: read('column', min: 0),
    row: read('row', min: 0),
    width: read('width', min: 1),
    height: read('height', min: 1),
  );
}

/// How an [Arrangement] lays out its tiles.
enum ArrangementMode {
  /// Tiles sit on a grid of columns and grow downward.
  grid,

  /// Items form one vertical list. An item's position is its index, and
  /// its placement is one cell at that row.
  list,
}

/// The committed layout of an [Arrangement]: what a host saves so a board
/// survives a restart. Never includes a grab or a proposal.
///
/// Read it from [ArrangementState.layout], save it with
/// [kataArrangementFormat] and pass it back to [Arrangement.restore].
final class ArrangementLayout {
  /// A layout of [tiles] in [mode]. [Arrangement.restore] checks it.
  const ArrangementLayout({
    this.mode = ArrangementMode.grid,
    required this.columns,
    required this.tiles,
  });

  /// Decodes the body [toJson] writes. Strict: unknown or missing fields,
  /// fewer than one column, tiles outside the grid, duplicate IDs, and a
  /// list whose rows do not match its order throw [DecodeException].
  factory ArrangementLayout.fromJson(Object? json) {
    final fields = _objectFields(json, 'a layout');
    final mode = fields.value('mode', ArrangementMode.values);
    final columns = fields.integer('columns');
    final tiles = fields.decoded('tiles', ArrangementTile.fromJson);
    final layout = fields.done(
      ArrangementLayout(mode: mode, columns: columns, tiles: tiles),
    );
    _decodeChecked(json, layout._check);
    return layout;
  }

  final ArrangementMode mode;

  /// The grid width in cells. Always 1 in list mode.
  final int columns;

  /// The tiles in the host's order, which is also position order in list
  /// mode.
  final List<ArrangementTile> tiles;

  /// The JSON body: `{"mode": "grid", "columns": 12, "tiles": [...]}`,
  /// each tile written by [ArrangementTile.toJson].
  JsonMap toJson() => {
    'mode': mode.name,
    'columns': columns,
    'tiles': [for (final tile in tiles) tile.toJson()],
  };

  // Throws ArgumentError, so constructors and decoding share the rules.
  List<ArrangementTile> _check() {
    if (columns < 1) {
      throw ArgumentError.value(columns, 'columns', 'Expected at least one');
    }
    if (mode == ArrangementMode.list && columns != 1) {
      throw ArgumentError.value(columns, 'columns', 'Expected 1 in a list');
    }
    return _validateTiles(tiles, columns: columns, mode: mode);
  }
}

/// The saved form of an [ArrangementLayout], `kata.arrangement` version 1.
///
/// ```dart
/// final saved = jsonEncode(kataArrangementFormat.encode(board.state.layout));
/// final layout = kataArrangementFormat.decode(jsonDecode(saved)).body;
/// final restored = Arrangement.restore(layout);
/// ```
///
/// ```json
/// {"format": "kata.arrangement", "version": 1,
///  "body": {"mode": "grid", "columns": 8, "tiles": [{"id": "weather",
///    "label": "Weather", "column": 4, "row": 0, "width": 3, "height": 1}]}}
/// ```
final kataArrangementFormat = JsonFormat<ArrangementLayout>(
  'kata.arrangement',
  version: 1,
  decode: ArrangementLayout.fromJson,
  encode: (layout) => layout.toJson(),
);

/// A request to move or resize a tile on an [Arrangement].
///
/// A binding maps Space or a long press to [Grab], arrow keys to [Nudge],
/// Shift+arrows to [Resize], Space or Enter to [Drop] and Escape to
/// [Cancel].
sealed class ArrangementIntent extends KataIntent {
  const ArrangementIntent();
}

/// Move the proposed placement by whole cells. Positive [dy] moves down.
///
/// In list mode [dy] moves by positions and a nonzero [dx] is
/// unavailable. Lists reuse this intent rather than one that names an index,
/// so bindings and agents speak one vocabulary in both modes, and a relative
/// step cannot name a position that a concurrent change made stale.
///
/// Without an [id] this moves the grabbed tile. With one it is a whole
/// change: grab that tile, move it and drop it, in one transition. If a
/// person, or for an agent's request an agent, already holds that tile, only
/// the proposal moves.
final class Nudge extends ArrangementIntent {
  const Nudge({this.dx = 0, this.dy = 0, this.id});

  final int dx;
  final int dy;
  final String? id;

  @override
  String get type => 'arrangement.nudge';

  @override
  JsonMap get _fields => {'id': ?id, 'dx': dx, 'dy': dy};
}

/// Change the proposed size by whole cells, keeping the top-left corner.
/// Unavailable in list mode. An [id] works as it does in [Nudge].
final class Resize extends ArrangementIntent {
  const Resize({this.dw = 0, this.dh = 0, this.id});

  final int dw;
  final int dh;
  final String? id;

  @override
  String get type => 'arrangement.resize';

  @override
  JsonMap get _fields => {'id': ?id, 'dw': dw, 'dh': dh};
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
      id: body.optionalId(),
    ),
  ),
  'arrangement.resize': (body) => body.done(
    Resize(
      dw: body.integer('dw', fallback: 0),
      dh: body.integer('dh', fallback: 0),
      id: body.optionalId(),
    ),
  ),
  'arrangement.drop': (body) => body.done(const Drop()),
  'arrangement.cancel': (body) => body.done(const Cancel()),
};

/// One revision of an [Arrangement].
final class ArrangementState {
  ArrangementState._({
    required this.mode,
    required this.columns,
    required this.tiles,
    required this.grabbed,
    required this.grabbedBy,
    required this.proposal,
    required this.revision,
    required this.announcement,
    this._announced = const {},
  });

  final ArrangementMode mode;

  /// The grid width in cells. Always 1 in list mode.
  final int columns;

  /// The committed layout, in the host's tile order. In list mode this is
  /// position order, and each tile's row is its index.
  final List<ArrangementTile> tiles;

  /// The committed layout to save, without the grab or proposal.
  ArrangementLayout get layout =>
      ArrangementLayout(mode: mode, columns: columns, tiles: tiles);

  /// The grabbed tile, or null when nothing is grabbed.
  final String? grabbed;

  /// Who grabbed it. A person's grab takes over from [Origin.agent].
  final Origin? grabbedBy;

  /// Where the grabbed tile would land on [Drop]. It may overlap other
  /// tiles until the drop resolves the collision. In list mode its row is
  /// the target position. Null when nothing is grabbed.
  final GridPlacement? proposal;

  /// The tiles as they would be after [Drop], in the order of [tiles], with
  /// the grabbed tile at its [proposal] and the others out of its way. Draw
  /// these during a drag to show what it will do. The same as [tiles] when
  /// nothing is grabbed.
  late final List<ArrangementTile> preview = switch ((grabbed, proposal)) {
    (final id?, final proposal?) => switch (mode) {
      ArrangementMode.grid => _settleBelow(
        tiles,
        _tileIn(tiles, id)!._placedAt(proposal),
      ),
      ArrangementMode.list => _reinsert(
        tiles,
        _tileIn(tiles, id)!,
        at: proposal.row,
      ),
    },
    _ => tiles,
  };

  final int revision;

  /// A sentence for a screen reader describing the last result, such as
  /// 'Weather moved to row 2, column 7. 4 columns wide.' Empty at first.
  ///
  /// Written by the same rule that decided the result, so the words always
  /// match the move.
  final String announcement;

  // The tiles [announcement] names. A grant that hides one of them hides
  // the sentence too.
  final Set<String> _announced;

  /// The tile with [id], or null if there is none.
  ArrangementTile? operator [](String id) => _tileIn(tiles, id);

  /// Where [id] is now: the proposal while it is grabbed, and its committed
  /// placement otherwise. Null for an unknown ID. To draw the tiles a drop
  /// would push away as well, use [preview].
  GridPlacement? placementOf(String id) =>
      id == grabbed ? proposal : this[id]?.placement;

  ArrangementState _copyWith({
    List<ArrangementTile>? tiles,
    required String? grabbed,
    required Origin? grabbedBy,
    required GridPlacement? proposal,
    ({String text, Set<String> names})? announcement,
    required int revision,
  }) {
    return ArrangementState._(
      mode: mode,
      columns: columns,
      tiles: tiles ?? this.tiles,
      grabbed: grabbed,
      grabbedBy: grabbedBy,
      proposal: proposal,
      revision: revision,
      announcement: announcement?.text ?? this.announcement,
      announced: announcement?.names ?? _announced,
    );
  }
}

/// Keyboard-first rearranging of tiles on a dashboard grid, or of items in
/// a vertical list.
///
/// Grab a tile, [Nudge] and [Resize] its proposed placement, then [Drop] to
/// commit or [Cancel] to restore the committed layout. Only one tile is
/// grabbed at a time. Every result writes [ArrangementState.announcement].
///
/// Grids and lists share one controller because they share the intents,
/// the grab and the grant; only the landing rule and the words differ. A
/// grid drop pushes overlapped tiles down. A list drop takes the item out
/// and reinserts it, so the items between move one position.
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
  Arrangement.grid({int columns = 12, required Iterable<ArrangementTile> tiles})
    : this.restore(ArrangementLayout(columns: columns, tiles: [...tiles]));

  /// A vertical list of [items] in their given order, such as tiles on a
  /// phone or rows in a settings list. Disabled items keep their place
  /// unless another item moves past them. Blank or duplicate IDs throw
  /// [ArgumentError].
  Arrangement.list(Iterable<Item> items)
    : this.restore(
        ArrangementLayout(
          mode: ArrangementMode.list,
          columns: 1,
          tiles: _inListOrder(items),
        ),
      );

  /// Starts from a saved [layout], such as one decoded with
  /// [kataArrangementFormat]. An invalid layout throws [ArgumentError].
  Arrangement.restore(ArrangementLayout layout) {
    _state = ArrangementState._(
      mode: layout.mode,
      columns: layout.columns,
      tiles: layout._check(),
      grabbed: null,
      grabbedBy: null,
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
  /// A [Drop] also counts every other tile it would move: the tiles a grid
  /// drop pushes down, and in a list every item whose position changes. So
  /// an agent cannot displace a tile it may not move, even by reordering
  /// around it. A [Nudge] or [Resize] that names its tile drops it too, so
  /// it needs [Drop] in [intents] and counts the same tiles.
  ///
  /// Placements in the view are the real ones, so a hidden tile shows as a
  /// gap: an agent can tell that something is there, but not what.
  Grant grant({
    required Iterable<String> visible,
    Iterable<String> writable = const [],
    Set<Type> intents = const {Grab, Nudge, Resize, Drop, Cancel},
  }) {
    return _ControllerGrant<ArrangementState, ArrangementIntent>(
      this,
      kind: 'arrangement',
      itemsKey: 'tiles',
      items: (state) => state.tiles,
      family: _arrangementIntentTypes,
      intents: intents,
      visible: visible,
      writable: writable,
      targets: (state, intent) => switch (intent) {
        Grab(:final id) => [id],
        Drop() => _changedIn(state.preview, state.grabbed),
        Nudge(:final id?) ||
        Resize(:final id?) when id != state.grabbed => _changedBy(intent, id),
        Nudge() || Resize() || Cancel() => [?state.grabbed],
      },
      drops: (state, intent) => switch (intent) {
        Nudge(:final id?) || Resize(:final id?) => id != state.grabbed,
        _ => false,
      },
      ifHidden: (state, intent) => switch (intent) {
        Grab() || Nudge(id: _?) || Resize(id: _?) => null,
        _ => (state.grabbed, ResultCode.unavailable),
      },
      view: (state, visible) {
        final grabbed = _visibleId(state.grabbed, visible);
        return {
          'mode': state.mode.name,
          'columns': state.columns,
          'tiles': [
            for (final tile in state.tiles)
              if (visible.contains(tile.id)) tile.toJson(),
          ],
          'grabbed': grabbed,
          if (grabbed != null && state.proposal != null)
            'proposal': state.proposal!.toJson(),
          if (visible.containsAll(state._announced))
            'announcement': state.announcement,
        };
      },
    );
  }

  // [moved] plus every tile that is somewhere else in [after].
  List<String> _changedIn(List<ArrangementTile> after, String? moved) {
    final before = {for (final tile in state.tiles) tile.id: tile.placement};
    return [
      for (final tile in after)
        if (tile.id == moved || tile.placement != before[tile.id]) tile.id,
    ];
  }

  // The tiles [step] would change, found by trying it on a copy.
  List<String> _changedBy(ArrangementIntent step, String id) {
    final trial = Arrangement.restore(state.layout)..apply(step);
    final after = trial.state.tiles;
    trial.dispose();
    return {id, ..._changedIn(after, id)}.toList();
  }

  @override
  Origin? get _grabbedBy => state.grabbedBy;

  @override
  ResultCode apply(ArrangementIntent intent, {Origin origin = Origin.app}) {
    _checkWritable();
    _checkOrigin(origin);
    final before = state;
    final result = switch (intent) {
      Grab(:final id) => _grab(id, origin),
      Nudge(:final id?) || Resize(:final id?)
          when id != before.grabbed || _takesOver(before.grabbedBy, origin) =>
        _inOneStep(intent, id, origin),
      _ when _heldByPerson(before.grabbedBy, origin) => ResultCode.unavailable,
      Nudge() || Resize() => _change(intent),
      Drop() => _drop(),
      Cancel() => _cancel(),
    };
    if (result == ResultCode.changed && _takesOver(state.grabbedBy, origin)) {
      _state = state._copyWith(
        grabbed: state.grabbed,
        grabbedBy: origin,
        proposal: state.proposal,
        revision: state.revision,
      );
    }
    return _emit(before, intent, origin, result);
  }

  // Grabs [id], applies [step] and drops, as one revision.
  ResultCode _inOneStep(ArrangementIntent step, String id, Origin origin) {
    final before = state;
    final refusal = _grab(id, origin);
    if (refusal != ResultCode.changed) {
      return refusal;
    }

    final grabbed = state;
    final result = _change(step);
    if (result == ResultCode.changed) {
      _drop();
      _state = state._copyWith(
        grabbed: null,
        grabbedBy: null,
        proposal: null,
        revision: before.revision + 1,
      );
    } else {
      // Nothing moved, so nobody was grabbed. A refusal keeps its words.
      _state = identical(state, grabbed)
          ? before
          : before._copyWith(
              grabbed: before.grabbed,
              grabbedBy: before.grabbedBy,
              proposal: before.proposal,
              announcement: (text: state.announcement, names: {id}),
              revision: before.revision,
            );
    }
    return result;
  }

  ResultCode _change(ArrangementIntent step) => switch (step) {
    Nudge(:final dx, :final dy) => _nudge(dx: dx, dy: dy),
    Resize(:final dw, :final dh) => _resize(dw: dw, dh: dh),
    Grab() || Drop() || Cancel() => throw ArgumentError.value(step, 'step'),
  };

  /// Replace the tiles in one transition with no intent: new tiles are host
  /// data. Tiles are kept as given; overlaps resolve on the next drop.
  ///
  /// A list takes any [Item], as [Arrangement.list] does: the order is their
  /// position and placements are ignored. A grid needs [ArrangementTile]s.
  ///
  /// A person's grab survives if its tile is still present and enabled,
  /// keeping its proposal. Otherwise the grab is cancelled, as is an
  /// agent's, whose grant closes. Blank or duplicate IDs and
  /// placements outside the grid throw [ArgumentError].
  ResultCode replaceTiles(Iterable<Item> tiles) {
    _checkWritable();
    final before = state;
    final next = _validateTiles(
      before.mode == ArrangementMode.list
          ? _inListOrder(tiles)
          : [
              for (final tile in tiles)
                if (tile is ArrangementTile)
                  tile
                else
                  throw ArgumentError.value(
                    tile,
                    'tiles',
                    'Expected an ArrangementTile in a grid',
                  ),
            ],
      columns: before.columns,
      mode: before.mode,
    );
    if (_sameTiles(before.tiles, next)) {
      return _emit(before, null, Origin.app, ResultCode.unchanged);
    }

    var grabbed = before.grabbed;
    var proposal = before.proposal;
    ({String text, Set<String> names})? announcement;
    if (grabbed != null) {
      final tile = _tileIn(next, grabbed);
      if (tile == null || !tile.enabled) {
        announcement = (
          text:
              '${_tileIn(before.tiles, grabbed)!.label} '
              'is no longer available.',
          names: {grabbed},
        );
        grabbed = null;
        proposal = null;
      } else if (before.grabbedBy == Origin.agent) {
        // Every grant closes now, so no agent can finish its grab.
        announcement = (
          text: '${tile.label} returned to ${_where(tile.placement)}',
          names: {grabbed},
        );
        grabbed = null;
        proposal = null;
      } else if (before.mode == ArrangementMode.list &&
          proposal!.row >= next.length) {
        // A shorter list can strand the proposal past its end.
        proposal = _listPlacement(next.length - 1);
      }
    }
    _state = before._copyWith(
      tiles: next,
      grabbed: grabbed,
      grabbedBy: grabbed == null ? null : before.grabbedBy,
      proposal: proposal,
      announcement: announcement,
      revision: before.revision + 1,
    );
    return _emit(before, null, Origin.app, ResultCode.changed);
  }

  ResultCode _grab(String id, Origin origin) {
    final tile = _tileIn(state.tiles, id);
    final refusal = _grabRefusal(
      tile,
      held: state.grabbed,
      holder: state.grabbedBy,
      origin: origin,
    );
    if (refusal != null) {
      return refusal;
    }

    final placement = state.placementOf(id)!;
    _write(
      grabbed: id,
      grabbedBy: origin,
      proposal: placement,
      announcement: '${tile!.label} grabbed at ${_where(placement)}',
    );
    return ResultCode.changed;
  }

  /// A nudge that would cross the left, right or top edge moves nothing
  /// and names the edge. The bottom has no edge, except in a list.
  ResultCode _nudge({required int dx, required int dy}) {
    final from = state.proposal;
    if (from == null) {
      return ResultCode.unavailable;
    }
    if (_isTooFar(from, dx, dy)) {
      return ResultCode.invalid;
    }
    final list = state.mode == ArrangementMode.list;
    if (list && dx != 0) {
      return ResultCode.unavailable;
    }
    if (dx == 0 && dy == 0) {
      return ResultCode.unchanged;
    }
    if (list) {
      return _nudgeInList(from.row + dy);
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

  /// A list item moves one position per step and stops at either end.
  ResultCode _nudgeInList(int position) {
    final label = _grabbedTile.label;
    final count = state.tiles.length;
    if (position < 0 || position >= count) {
      _announce('$label is at the ${position < 0 ? 'top' : 'bottom'}.');
      return ResultCode.unchanged;
    }

    _write(
      grabbed: state.grabbed,
      proposal: _listPlacement(position),
      announcement: '$label at position ${position + 1} of $count.',
    );
    return ResultCode.changed;
  }

  /// A resize keeps the top-left corner. One that would shrink below one
  /// cell or cross the right edge changes nothing and says why. List items
  /// have no size.
  ResultCode _resize({required int dw, required int dh}) {
    final from = state.proposal;
    if (from == null || state.mode == ArrangementMode.list) {
      return ResultCode.unavailable;
    }
    if (_isTooFar(from, dw, dh)) {
      return ResultCode.invalid;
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

  /// Commit the [ArrangementState.preview]. With no net change the layout
  /// stays, but releasing the grab is still a change.
  ResultCode _drop() {
    final proposal = state.proposal;
    if (proposal == null) {
      return ResultCode.unavailable;
    }

    final dropped = _grabbedTile;
    final tiles = state.preview;
    if (_sameTiles(state.tiles, tiles)) {
      _write(
        grabbed: null,
        proposal: null,
        announcement: '${dropped.label} dropped. No change.',
      );
      return ResultCode.changed;
    }

    // A list names only the moved item: its neighbours shift by one, which
    // the new position already implies.
    final pushed = state.mode == ArrangementMode.grid
        ? [
            for (final (index, tile) in tiles.indexed)
              if (tile.id != dropped.id &&
                  tile.placement != state.tiles[index].placement)
                tile,
          ]
        : const <ArrangementTile>[];
    final labels = [for (final tile in pushed) tile.label].join(', ');
    final moved = pushed.isEmpty ? '' : ' Moved down: $labels.';
    _write(
      tiles: tiles,
      grabbed: null,
      proposal: null,
      announcement: '${dropped.label} moved to ${_where(proposal)}$moved',
      pushed: [for (final tile in pushed) tile.id],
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
      announcement: '${tile.label} returned to ${_where(tile.placement)}',
    );
    return ResultCode.changed;
  }

  ArrangementTile get _grabbedTile => _tileIn(state.tiles, state.grabbed!)!;

  // Rows, columns and positions are one-based in speech.
  String _where(GridPlacement placement) => switch (state.mode) {
    ArrangementMode.grid =>
      'row ${placement.row + 1}, column ${placement.column + 1}. '
          '${_size(placement)}.',
    ArrangementMode.list =>
      'position ${placement.row + 1} of ${state.tiles.length}.',
  };

  void _write({
    List<ArrangementTile>? tiles,
    required String? grabbed,
    Origin? grabbedBy,
    required GridPlacement? proposal,
    required String announcement,
    List<String> pushed = const [],
  }) {
    _state = state._copyWith(
      tiles: tiles,
      grabbed: grabbed,
      grabbedBy: grabbed == null ? null : grabbedBy ?? state.grabbedBy,
      proposal: proposal,
      announcement: (
        text: announcement,
        names: {?state.grabbed, ?grabbed, ...pushed},
      ),
      revision: state.revision + 1,
    );
  }

  // Refusals at an edge still tell the user why. Only the announcement
  // changes, so the revision stays.
  void _announce(String announcement) {
    _state = state._copyWith(
      grabbed: state.grabbed,
      grabbedBy: state.grabbedBy,
      proposal: state.proposal,
      announcement: (text: announcement, names: {?state.grabbed}),
      revision: state.revision,
    );
  }
}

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

// Far past any real board, and small enough that sums of cells stay exact on
// every platform.
const _mostCells = 1000000000;

// Whether a step of this size leaves a board anyone could mean.
bool _isTooFar(GridPlacement from, int across, int down) =>
    across.abs() > _mostCells ||
    down.abs() > _mostCells ||
    from.bottom + down > _mostCells;

// A drop can push a tile past what a step may reach, and that board must
// still save and restore.
const _lastRow = 1000 * 1000 * _mostCells;

GridPlacement _listPlacement(int position) =>
    GridPlacement(column: 0, row: position);

// List tiles placed one per row in the given order.
List<ArrangementTile> _inListOrder(Iterable<Item> items) => [
  for (final (index, item) in items.indexed)
    ArrangementTile(
      id: item.id,
      label: item.label,
      placement: _listPlacement(index),
      enabled: item.enabled,
      description: item.description,
    ),
];

List<ArrangementTile> _validateTiles(
  Iterable<ArrangementTile> tiles, {
  required int columns,
  required ArrangementMode mode,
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
        placement.row > _lastRow ||
        placement.height > _lastRow ||
        placement.column > columns - placement.width) {
      throw ArgumentError.value(
        placement,
        'tiles',
        'Expected ${tile.id} inside a grid $columns columns wide',
      );
    }
    if (mode == ArrangementMode.list &&
        placement != _listPlacement(result.length)) {
      throw ArgumentError.value(
        placement,
        'tiles',
        'Expected ${tile.id} in row ${result.length}, as in its list order',
      );
    }
    result.add(tile);
  }
  return List.unmodifiable(result);
}

/// The list with [item] taken out and put back at position [at]. Every
/// item between the old and new positions shifts by one.
List<ArrangementTile> _reinsert(
  List<ArrangementTile> tiles,
  ArrangementTile item, {
  required int at,
}) {
  final others = [
    for (final tile in tiles)
      if (tile.id != item.id) tile,
  ];
  others.insert(at, item);
  return List.unmodifiable(_inListOrder(others));
}

/// Resolve collisions after a drop. Returns [tiles] in their order.
///
/// The dropped tile keeps its place. The other tiles settle one at a
/// time, top to bottom, then left to right, then in tile order. A tile
/// that overlaps an already settled tile moves down to the bottom edge
/// of that tile, repeating until it fits. Tiles only move down, never
/// sideways, so a push cascades through the column below the drop.
List<ArrangementTile> _settleBelow(
  List<ArrangementTile> tiles,
  ArrangementTile dropped,
) {
  final others = [
    for (final (index, tile) in tiles.indexed)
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
  return List.unmodifiable([for (final tile in tiles) settled[tile.id]!]);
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
