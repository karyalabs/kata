part of '../kata.dart';

/// Where an item sits on a [FreeArrangement]'s canvas, in canvas units from
/// the top-left corner.
final class FreePlacement {
  const FreePlacement({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  /// Decodes the object [toJson] writes. Strict: a missing, extra or
  /// mistyped field, or a size that is not positive, throws
  /// [DecodeException].
  factory FreePlacement.fromJson(Object? json) {
    final fields = _objectFields(json, 'a placement');
    return fields.done(_readFreePlacement(fields));
  }

  final double x;
  final double y;
  final double width;
  final double height;

  double get right => x + width;
  double get bottom => y + height;
  double get centerX => x + width / 2;
  double get centerY => y + height / 2;

  /// Whether the two placements share any area. Touching edges do not.
  bool overlaps(FreePlacement other) =>
      x < other.right &&
      other.x < right &&
      y < other.bottom &&
      other.y < bottom;

  /// The JSON form: `{"x": 0.0, "y": 0.0, "width": 80.0, "height": 40.0}`.
  JsonMap toJson() => {'x': x, 'y': y, 'width': width, 'height': height};

  // The same place, apart from the rounding of moving there and back.
  bool _isNear(FreePlacement other) =>
      (x - other.x).abs() < _slack &&
      (y - other.y).abs() < _slack &&
      (width - other.width).abs() < _slack &&
      (height - other.height).abs() < _slack;

  FreePlacement _movedBy(double dx, double dy) =>
      FreePlacement(x: x + dx, y: y + dy, width: width, height: height);

  // The same center at [factor] times the size.
  FreePlacement _scaled(double factor) => FreePlacement(
    x: centerX - width * factor / 2,
    y: centerY - height * factor / 2,
    width: width * factor,
    height: height * factor,
  );

  @override
  bool operator ==(Object other) =>
      other is FreePlacement &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);

  @override
  String toString() =>
      'FreePlacement(x: $x, y: $y, width: $width, height: $height)';
}

// A distance in canvas units too small to be meant.
const _slack = 1e-6;

// Pinches report factors a rounding error away from 1.
const _scaleSlack = 1e-9;

FreePlacement _readFreePlacement(_FieldReader fields) {
  final placement = FreePlacement(
    x: fields.number('x'),
    y: fields.number('y'),
    width: fields.number('width'),
    height: fields.number('height'),
  );
  if (placement.width <= 0 || placement.height <= 0) {
    throw DecodeException('Expected a positive size.', source: fields._body);
  }
  return placement;
}

/// One item on a [FreeArrangement]. The [label] names it in announcements.
/// A disabled item keeps its place and cannot be grabbed.
final class FreeItem implements Item {
  const FreeItem({
    required this.id,
    required this.label,
    required this.placement,
    this.enabled = true,
    this.description,
  });

  /// Decodes the object [toJson] writes. Strict like
  /// [FreePlacement.fromJson]; a blank [id] also throws [DecodeException].
  factory FreeItem.fromJson(Object? json) {
    final fields = _objectFields(json, 'an item');
    return fields.done(
      FreeItem(
        id: fields.id(),
        label: fields.text('label'),
        description: fields.optionalText('description'),
        enabled: fields.flag('enabled', fallback: true),
        placement: _readFreePlacement(fields),
      ),
    );
  }

  @override
  final String id;
  @override
  final String label;
  final FreePlacement placement;
  @override
  final bool enabled;
  @override
  final String? description;

  FreeItem _placedAt(FreePlacement placement) => FreeItem(
    id: id,
    label: label,
    placement: placement,
    enabled: enabled,
    description: description,
  );

  /// The JSON form: the id, the label, a description if there is one,
  /// `"enabled": false` for a disabled item, and the placement's fields
  /// inline.
  JsonMap toJson() => {
    'id': id,
    'label': label,
    'description': ?description,
    if (!enabled) 'enabled': false,
    ...placement.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is FreeItem &&
      other.id == id &&
      other.label == label &&
      other.placement == placement &&
      other.enabled == enabled &&
      other.description == description;

  @override
  int get hashCode => Object.hash(id, label, placement, enabled, description);

  @override
  String toString() => 'FreeItem($id, $placement)';
}

/// The committed part of a [FreeArrangement], for saving and restoring.
final class FreeLayout {
  const FreeLayout({
    required this.width,
    required this.height,
    required this.items,
  });

  /// Decodes the object [toJson] writes. Strict like [FreeItem.fromJson],
  /// and duplicate IDs or a canvas without a size also throw
  /// [DecodeException].
  factory FreeLayout.fromJson(Object? json) {
    final fields = _objectFields(json, 'a layout');
    final layout = fields.done(
      FreeLayout(
        width: fields.number('width'),
        height: fields.number('height'),
        items: fields.decoded('items', FreeItem.fromJson),
      ),
    );
    _decodeChecked(json, layout._fitted);
    return layout;
  }

  /// The canvas size, in the units placements use.
  final double width;
  final double height;

  /// In paint order: a later item covers an earlier one.
  final List<FreeItem> items;

  /// The JSON body: `{"width": 390.0, "height": 844.0, "items": [...]}`.
  JsonMap toJson() => {
    'width': width,
    'height': height,
    'items': [for (final item in items) item.toJson()],
  };

  // The items, checked and moved inside the canvas.
  List<FreeItem> _fitted() {
    for (final (name, size) in [('width', width), ('height', height)]) {
      if (!size.isFinite || size <= 0) {
        throw ArgumentError.value(size, name, 'Expected a positive size');
      }
    }
    return List.unmodifiable([
      for (final item in _uniqueItems(items))
        item._placedAt(_fit(item.placement)),
    ]);
  }

  // Which ninth of the canvas holds the center.
  String _region(FreePlacement placement) {
    int third(double center, double size) =>
        (center * 3 / size).floor().clamp(0, 2);
    final column = third(placement.centerX, width);
    final row = third(placement.centerY, height);
    if (row == 1 && column == 1) {
      return 'the center';
    }
    return 'the ${const ['upper', 'middle', 'lower'][row]} '
        '${const ['left', 'center', 'right'][column]}';
  }

  // The nearest placement inside the canvas. An item larger than the
  // canvas shrinks around its center, keeping its proportions.
  FreePlacement _fit(FreePlacement placement) {
    final numbers = [
      placement.x,
      placement.y,
      placement.width,
      placement.height,
    ];
    if (!numbers.every((number) => number.isFinite) ||
        placement.width <= 0 ||
        placement.height <= 0) {
      throw ArgumentError.value(placement, 'items', 'Expected a finite size');
    }

    final shrink = math.min(width / placement.width, height / placement.height);
    final sized = shrink < 1 ? placement._scaled(shrink) : placement;
    // Rounding can leave a shrunken side a hair over the canvas.
    final fittedWidth = math.min(sized.width, width);
    final fittedHeight = math.min(sized.height, height);
    return FreePlacement(
      x: sized.x.clamp(0, width - fittedWidth).toDouble(),
      y: sized.y.clamp(0, height - fittedHeight).toDouble(),
      width: fittedWidth,
      height: fittedHeight,
    );
  }
}

/// The saved form of a [FreeLayout], `kata.free_arrangement` version 1.
final kataFreeArrangementFormat = JsonFormat<FreeLayout>(
  'kata.free_arrangement',
  version: 1,
  decode: FreeLayout.fromJson,
  encode: (layout) => layout.toJson(),
);

/// A request to move or scale an item on a [FreeArrangement]. [Grab],
/// [Drop] and [Cancel] are shared with [Arrangement].
sealed class FreeArrangementIntent extends KataIntent {
  const FreeArrangementIntent();
}

/// Moves the grabbed item's proposal by a distance in canvas units.
/// Positive [dy] moves down. The item stops at the edges of the canvas.
///
/// With an [id] this is a whole change: grab that item, move it and drop
/// it, in one transition. If a person, or for an agent's request an agent,
/// already holds that item, only the proposal moves.
///
/// To follow a finger use [MoveTo], which needs no count of the distance an
/// edge refused.
final class MoveBy extends FreeArrangementIntent {
  const MoveBy({this.dx = 0, this.dy = 0, this.id});

  final double dx;
  final double dy;
  final String? id;

  @override
  String get type => 'arrangement.move_by';

  @override
  JsonMap get _fields => {'id': ?id, 'dx': dx, 'dy': dy};
}

/// Moves the center of the grabbed item's proposal to ([x], [y]), or as
/// near as the canvas allows. With a [width] it also takes that size,
/// keeping its proportions, within the limits [ScaleBy] has.
///
/// During a drag, send where the finger wants the item each time it moves:
/// the item stops at an edge and is under the finger again when it comes
/// back. An [id] works as it does in [MoveBy].
final class MoveTo extends FreeArrangementIntent {
  const MoveTo(this.x, this.y, {this.width, this.id});

  final double x;
  final double y;
  final double? width;
  final String? id;

  @override
  String get type => 'arrangement.move_to';

  @override
  JsonMap get _fields => {'id': ?id, 'x': x, 'y': y, 'width': ?width};
}

/// Scales the grabbed item's proposal around its center, keeping its
/// proportions. A [factor] above 1 grows it. The item stops at the size of
/// the canvas and at [FreeArrangement.minExtent]. An [id] works as it does
/// in [MoveBy].
final class ScaleBy extends FreeArrangementIntent {
  const ScaleBy(this.factor, {this.id});

  final double factor;
  final String? id;

  @override
  String get type => 'arrangement.scale_by';

  @override
  JsonMap get _fields => {'id': ?id, 'factor': factor};
}

const _freeArrangementIntentTypes = <Type, String>{
  Grab: 'arrangement.grab',
  MoveBy: 'arrangement.move_by',
  MoveTo: 'arrangement.move_to',
  ScaleBy: 'arrangement.scale_by',
  Drop: 'arrangement.drop',
  Cancel: 'arrangement.cancel',
};

final _freeArrangementIntentDecoders = <String, _IntentDecoder>{
  'arrangement.move_by': (body) => body.done(
    MoveBy(
      dx: body.number('dx', fallback: 0),
      dy: body.number('dy', fallback: 0),
      id: body.optionalId(),
    ),
  ),
  'arrangement.move_to': (body) => body.done(
    MoveTo(
      body.number('x'),
      body.number('y'),
      width: body.optionalNumber('width'),
      id: body.optionalId(),
    ),
  ),
  'arrangement.scale_by': (body) =>
      body.done(ScaleBy(body.number('factor'), id: body.optionalId())),
};

/// One revision of a [FreeArrangement].
final class FreeArrangementState {
  const FreeArrangementState._({
    required this.layout,
    required this.grabbed,
    required this.grabbedBy,
    required this.proposal,
    required this.revision,
    required this._sentence,
    required this._about,
    this._covered = const [],
  });

  /// The committed layout, to save or to draw.
  final FreeLayout layout;

  /// The committed items in paint order: a later item covers an earlier
  /// one.
  List<FreeItem> get items => layout.items;

  /// The canvas size.
  double get width => layout.width;
  double get height => layout.height;

  /// The grabbed item, or null when nothing is grabbed.
  final String? grabbed;

  /// Who grabbed it. A person's grab takes over from [Origin.agent].
  final Origin? grabbedBy;

  /// Where the grabbed item would land on [Drop].
  final FreePlacement? proposal;

  final int revision;

  /// What a screen reader says about the last result, such as 'Moon moved
  /// to the upper left. Overlaps Timer.' Empty at first.
  String get announcement => _announcementFor((_) => true);

  // The announcement is kept in parts, so a grant can leave out what it
  // hides: the result, the item that is about, and the items a drop covered.
  final String _sentence;
  final String? _about;
  final List<FreeItem> _covered;

  // Someone who cannot see the canvas should know what they covered.
  String _announcementFor(bool Function(String id) isVisible) {
    final overlaps = switch ([
      for (final item in _covered)
        if (isVisible(item.id)) item.label,
    ]) {
      [] => '',
      [final only] => ' Overlaps $only.',
      [final first, final second] => ' Overlaps $first and $second.',
      [final first, final second, ...final rest] =>
        ' Overlaps $first, $second and ${rest.length} more.',
    };
    return '$_sentence$overlaps';
  }

  FreeArrangementState _heldBy(Origin origin) => FreeArrangementState._(
    layout: layout,
    grabbed: grabbed,
    grabbedBy: origin,
    proposal: proposal,
    revision: revision,
    sentence: _sentence,
    about: _about,
    covered: _covered,
  );

  FreeArrangementState _atRevision(int revision) => FreeArrangementState._(
    layout: layout,
    grabbed: grabbed,
    grabbedBy: grabbedBy,
    proposal: proposal,
    revision: revision,
    sentence: _sentence,
    about: _about,
    covered: _covered,
  );

  FreeArrangementState _saying(FreeArrangementState other) =>
      FreeArrangementState._(
        layout: layout,
        grabbed: grabbed,
        grabbedBy: grabbedBy,
        proposal: proposal,
        revision: revision,
        sentence: other._sentence,
        about: other._about,
        covered: other._covered,
      );

  /// The item with [id], or null if there is none.
  FreeItem? operator [](String id) {
    for (final item in items) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }

  /// Where to draw [id] now: the proposal while it is grabbed, and its
  /// committed placement otherwise. Null for an unknown ID.
  FreePlacement? placementOf(String id) =>
      id == grabbed ? proposal : this[id]?.placement;
}

/// Items placed anywhere on a canvas, moved and scaled without a grid.
///
/// Grab an item, change its proposal with [MoveTo], [MoveBy] and [ScaleBy],
/// then [Drop] to commit or [Cancel] to restore. A change that names its
/// item needs neither. Only one item is grabbed at a time. Items may
/// overlap, and always stay inside the canvas. For tiles that make room for
/// each other, use [Arrangement].
///
/// The revision advances when the layout, the grab or the proposal changes.
/// A move refused at an edge changes only the announcement, so it keeps
/// the revision and returns [ResultCode.unchanged]. The owner calls
/// [dispose].
final class FreeArrangement
    with _Transitions<FreeArrangementState, FreeArrangementIntent>
    implements Interaction<FreeArrangementState, FreeArrangementIntent> {
  /// A canvas of [width] by [height] in the host's units, such as logical
  /// pixels. Items outside it are moved in, and larger ones shrink to fit.
  /// Blank or duplicate IDs, or sizes that are not positive, throw
  /// [ArgumentError].
  FreeArrangement({
    required double width,
    required double height,
    required Iterable<FreeItem> items,
    double minExtent = 44,
  }) : this.restore(
         FreeLayout(width: width, height: height, items: [...items]),
         minExtent: minExtent,
       );

  /// Starts from a saved [layout], such as one decoded with
  /// [kataFreeArrangementFormat].
  FreeArrangement.restore(FreeLayout layout, {this.minExtent = 44}) {
    if (!minExtent.isFinite || minExtent <= 0) {
      throw ArgumentError.value(
        minExtent,
        'minExtent',
        'Expected a positive size',
      );
    }
    _state = FreeArrangementState._(
      layout: _fittedLayout(layout),
      grabbed: null,
      grabbedBy: null,
      proposal: null,
      revision: 0,
      sentence: '',
      about: null,
    );
  }

  /// [ScaleBy] stops shrinking when an item's longer side reaches this, so
  /// it stays large enough to touch. A smaller item keeps its size.
  final double minExtent;

  late FreeArrangementState _state;

  @override
  FreeArrangementState get state => _state;

  @override
  int get revision => _state.revision;

  /// Lets an agent see the [visible] items and apply [intents], moving or
  /// scaling only [writable] ones, which must also be visible. See [Grant].
  ///
  /// A person's grab or move takes over from an agent's, and an agent cannot
  /// move what a person holds. A change that names its item drops it too, so
  /// it needs [Drop] in [intents].
  Grant grant({
    required Iterable<String> visible,
    Iterable<String> writable = const [],
    Set<Type> intents = const {Grab, MoveBy, MoveTo, ScaleBy, Drop, Cancel},
  }) {
    return _ControllerGrant<FreeArrangementState, FreeArrangementIntent>(
      this,
      kind: 'free_arrangement',
      itemsKey: 'items',
      items: (state) => state.items,
      family: _freeArrangementIntentTypes,
      intents: intents,
      visible: visible,
      writable: writable,
      targets: (state, intent) => switch (intent) {
        Grab(:final id) ||
        MoveBy(:final id?) ||
        MoveTo(:final id?) ||
        ScaleBy(:final id?) => [id],
        _ => [?state.grabbed],
      },
      drops: (state, intent) => switch (intent) {
        MoveBy(:final id?) ||
        MoveTo(:final id?) ||
        ScaleBy(:final id?) => id != state.grabbed,
        _ => false,
      },
      ifHidden: (state, intent) => switch (intent) {
        Grab() || MoveBy(id: _?) || MoveTo(id: _?) || ScaleBy(id: _?) => null,
        _ => (state.grabbed, ResultCode.unavailable),
      },
      view: (state, visible) {
        final grabbed = _visibleId(state.grabbed, visible);
        return {
          'width': state.width,
          'height': state.height,
          'items': [
            for (final item in state.items)
              if (visible.contains(item.id)) item.toJson(),
          ],
          'grabbed': grabbed,
          if (grabbed != null) 'proposal': state.proposal!.toJson(),
          if (state._about == null || visible.contains(state._about))
            'announcement': state._announcementFor(visible.contains),
        };
      },
    );
  }

  @override
  Origin? get _grabbedBy => _state.grabbedBy;

  @override
  ResultCode apply(FreeArrangementIntent intent, {Origin origin = Origin.app}) {
    _checkWritable();
    _checkOrigin(origin);
    final before = _state;
    final result = switch (intent) {
      Grab(:final id) => _grab(id, origin),
      MoveBy(:final id?) || MoveTo(:final id?) || ScaleBy(:final id?)
          when id != before.grabbed || _takesOver(before.grabbedBy, origin) =>
        _inOneStep(intent, id, origin),
      _ when _heldByPerson(before.grabbedBy, origin) => ResultCode.unavailable,
      MoveBy() || MoveTo() || ScaleBy() => _change(intent),
      Drop() => _drop(),
      Cancel() => _cancel(),
    };
    if (result == ResultCode.changed && _takesOver(_state.grabbedBy, origin)) {
      _state = _state._heldBy(origin);
    }
    return _emit(before, intent, origin, result);
  }

  // Grabs [id], applies [step] and drops, as one revision.
  ResultCode _inOneStep(FreeArrangementIntent step, String id, Origin origin) {
    final before = _state;
    final refusal = _grab(id, origin);
    if (refusal != ResultCode.changed) {
      return refusal;
    }

    final grabbed = _state;
    final result = _change(step);
    if (result == ResultCode.changed) {
      _drop();
      _state = _state._atRevision(before.revision + 1);
    } else {
      // Nothing moved, so nobody was grabbed. A refusal keeps its words.
      _state = identical(_state, grabbed) ? before : before._saying(_state);
    }
    return result;
  }

  ResultCode _change(FreeArrangementIntent step) => switch (step) {
    MoveBy(:final dx, :final dy) => _move(dx, dy),
    MoveTo(:final x, :final y, :final width) => _moveTo(x, y, width),
    ScaleBy(:final factor) => _scale(factor),
    Grab() || Drop() || Cancel() => throw ArgumentError.value(step, 'step'),
  };

  /// Replaces the items, the canvas size or both in one transition with no
  /// intent: they are host data, and grants close. Everything is fitted
  /// into the canvas as in the constructor.
  ///
  /// A person's grab survives if its item is still present and enabled,
  /// with its proposal moved inside the canvas. An agent's grab ends with
  /// its grant.
  ResultCode replaceItems(
    Iterable<FreeItem> items, {
    double? width,
    double? height,
  }) {
    _checkWritable();
    final before = _state;
    final layout = _fittedLayout(
      FreeLayout(
        width: width ?? before.width,
        height: height ?? before.height,
        items: [...items],
      ),
    );
    if (layout.width == before.width &&
        layout.height == before.height &&
        _sameList(before.items, layout.items)) {
      return _emit(before, null, Origin.app, ResultCode.unchanged);
    }

    final was = before[before.grabbed ?? ''];
    final held = layout.items.where((item) => item.id == was?.id).firstOrNull;
    final lost = was != null && !(held?.enabled ?? false);
    // Every grant closes now, so no agent can finish its grab.
    final released = lost || before.grabbedBy == Origin.agent;
    _state = FreeArrangementState._(
      layout: layout,
      grabbed: released ? null : before.grabbed,
      grabbedBy: released ? null : before.grabbedBy,
      proposal: released || held == null ? null : layout._fit(before.proposal!),
      revision: before.revision + 1,
      sentence: lost
          ? '${was.label} is no longer available.'
          : released
          ? '${held!.label} returned to ${layout._region(held.placement)}.'
          : before._sentence,
      about: released ? was!.id : before._about,
      covered: released ? const [] : before._covered,
    );
    return _emit(before, null, Origin.app, ResultCode.changed);
  }

  static FreeLayout _fittedLayout(FreeLayout layout) => FreeLayout(
    width: layout.width,
    height: layout.height,
    items: layout._fitted(),
  );

  ResultCode _grab(String id, Origin origin) {
    final item = _state[id];
    final refusal = _grabRefusal(
      item,
      held: _state.grabbed,
      holder: _state.grabbedBy,
      origin: origin,
    );
    if (refusal != null) {
      return refusal;
    }

    final placement = _state.placementOf(id)!;
    _state = FreeArrangementState._(
      layout: _state.layout,
      grabbed: id,
      grabbedBy: origin,
      proposal: placement,
      revision: _state.revision + 1,
      sentence: '${item!.label} grabbed at ${_region(placement)}.',
      about: id,
    );
    return ResultCode.changed;
  }

  /// An item slides along an edge it touches. When it cannot move at all,
  /// the announcement names the edge.
  ResultCode _move(double dx, double dy) {
    final from = _state.proposal;
    if (from == null) {
      return ResultCode.unavailable;
    }
    if (!dx.isFinite || !dy.isFinite) {
      return ResultCode.invalid;
    }
    return _moveTo(from.centerX + dx, from.centerY + dy, null);
  }

  ResultCode _moveTo(double x, double y, double? width) {
    final from = _state.proposal;
    if (from == null) {
      return ResultCode.unavailable;
    }
    final wanted = width == null ? 1.0 : width / from.width;
    if (!x.isFinite || !y.isFinite || !wanted.isFinite || wanted <= 0) {
      return ResultCode.invalid;
    }

    final dx = x - from.centerX;
    final dy = y - from.centerY;
    final allowed = _allowedScale(from, wanted);
    final to = _state.layout._fit(from._scaled(allowed)._movedBy(dx, dy));
    final label = _grabbedItem.label;
    if (to._isNear(from)) {
      if (dx.abs() < _slack && dy.abs() < _slack) {
        // Too small a change to show, or a limit.
        return (wanted - 1).abs() < _slack || (allowed - 1).abs() > _scaleSlack
            ? ResultCode.unchanged
            : _refuse(_atSizeLimit(wanted));
      }
      final edge = dx.abs() >= dy.abs()
          ? (dx < 0 ? 'left' : 'right')
          : (dy < 0 ? 'top' : 'bottom');
      return _refuse('$label is at the $edge edge.');
    }

    final across = (to.centerX / _state.width * 100).round();
    final down = (to.centerY / _state.height * 100).round();
    final size = (allowed - 1).abs() < _scaleSlack ? '' : ', ${_percent(to)}';
    return _propose(
      to,
      '$label at ${_region(to)}, $across% across, $down% down$size.',
    );
  }

  // How much of [factor] the canvas and [minExtent] leave for [from].
  double _allowedScale(FreePlacement from, double factor) {
    if (factor > 1) {
      return math.min(
        factor,
        math.min(_state.width / from.width, _state.height / from.height),
      );
    }
    // An item that began smaller than the limit can go back to its size.
    final committed = _grabbedItem.placement;
    final floor = math.min(
      minExtent,
      math.max(committed.width, committed.height),
    );
    final longer = math.max(from.width, from.height);
    return math.max(factor, math.min(1, floor / longer)).toDouble();
  }

  // Next to the committed size, so 200% is twice as big as before the grab.
  String _percent(FreePlacement to) {
    final percent = to.width / _grabbedItem.placement.width * 100;
    return '${percent.round()}% of its size';
  }

  String _atSizeLimit(double factor) =>
      '${_grabbedItem.label} is as ${factor > 1 ? 'large' : 'small'} '
      'as it can be.';

  ResultCode _scale(double factor) {
    final from = _state.proposal;
    if (from == null) {
      return ResultCode.unavailable;
    }
    if (!factor.isFinite || factor <= 0) {
      return ResultCode.invalid;
    }
    if ((factor - 1).abs() < _scaleSlack) {
      return ResultCode.unchanged;
    }
    final allowed = _allowedScale(from, factor);
    if ((allowed - 1).abs() < _scaleSlack) {
      return _refuse(_atSizeLimit(factor));
    }

    final to = _state.layout._fit(from._scaled(allowed));
    return _propose(to, '${_grabbedItem.label} at ${_percent(to)}.');
  }

  /// With no net change the layout stays, but letting go is still a change.
  ResultCode _drop() {
    final proposal = _state.proposal;
    if (proposal == null) {
      return ResultCode.unavailable;
    }

    final item = _grabbedItem;
    final from = item.placement;
    if (proposal._isNear(from)) {
      _release('${item.label} dropped. No change.');
      return ResultCode.changed;
    }

    final covered = [
      for (final other in _state.items)
        if (other.id != item.id && other.placement.overlaps(proposal)) other,
    ];
    final percent = (proposal.width / from.width * 100).round();
    final moved =
        (proposal.centerX - from.centerX).abs() > _slack ||
        (proposal.centerY - from.centerY).abs() > _slack;
    final what = [
      if (moved)
        // A short move can stay in the same ninth of the canvas.
        _region(proposal) == _region(from)
            ? 'moved within ${_region(proposal)}'
            : 'moved to ${_region(proposal)}',
      if (!moved || percent != 100) 'scaled to $percent%',
    ].join(' and ');
    _release(
      '${item.label} $what.',
      layout: FreeLayout(
        width: _state.width,
        height: _state.height,
        items: List.unmodifiable([
          for (final other in _state.items)
            other.id == item.id ? item._placedAt(proposal) : other,
        ]),
      ),
      covered: covered,
    );
    return ResultCode.changed;
  }

  ResultCode _cancel() {
    if (_state.grabbed == null) {
      return ResultCode.unavailable;
    }
    final item = _grabbedItem;
    _release('${item.label} returned to ${_region(item.placement)}.');
    return ResultCode.changed;
  }

  FreeItem get _grabbedItem => _state[_state.grabbed!]!;

  String _region(FreePlacement placement) => _state.layout._region(placement);

  ResultCode _propose(FreePlacement proposal, String announcement) {
    _state = FreeArrangementState._(
      layout: _state.layout,
      grabbed: _state.grabbed,
      grabbedBy: _state.grabbedBy,
      proposal: proposal,
      revision: _state.revision + 1,
      sentence: announcement,
      about: _state.grabbed,
    );
    return ResultCode.changed;
  }

  // A refusal at an edge still tells the person why. Only the announcement
  // changes, so the revision stays.
  ResultCode _refuse(String announcement) {
    _state = FreeArrangementState._(
      layout: _state.layout,
      grabbed: _state.grabbed,
      grabbedBy: _state.grabbedBy,
      proposal: _state.proposal,
      revision: _state.revision,
      sentence: announcement,
      about: _state.grabbed,
    );
    return ResultCode.unchanged;
  }

  void _release(
    String announcement, {
    FreeLayout? layout,
    List<FreeItem> covered = const [],
  }) {
    _state = FreeArrangementState._(
      layout: layout ?? _state.layout,
      grabbed: null,
      grabbedBy: null,
      proposal: null,
      revision: _state.revision + 1,
      sentence: announcement,
      about: _state.grabbed,
      covered: covered,
    );
  }
}
