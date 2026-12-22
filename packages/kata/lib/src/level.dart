part of '../kata.dart';

/// One adjustable value on a [Level], such as a slider, dial or fader.
///
/// [value] stays between [min] and [max]. With a [step] it settles on whole
/// steps from [min], and [max] is always reachable. A null [step] allows
/// any value.
final class LevelItem implements Item {
  /// Throws [ArgumentError] unless [min] is below [max], [value] is between
  /// them, [step] is positive and every number is finite.
  LevelItem({
    required this.id,
    required this.label,
    required this.value,
    this.min = 0,
    this.max = 1,
    this.step,
    this.unit = '',
    this.enabled = true,
    this.description,
  }) {
    if (!min.isFinite || !max.isFinite || min >= max) {
      throw ArgumentError.value(max, 'max', 'Expected more than min ($min)');
    }
    if (!value.isFinite || value < min || value > max) {
      throw ArgumentError.value(value, 'value', 'Expected $min to $max');
    }
    if (step case final step? when !step.isFinite || step <= 0) {
      throw ArgumentError.value(step, 'step', 'Expected a positive step');
    }
  }

  /// Decodes the object [toJson] writes. Strict: a missing, extra or
  /// mistyped field, a blank ID or a value out of range throws
  /// [DecodeException].
  factory LevelItem.fromJson(Object? json) {
    final fields = _objectFields(json, 'a level');
    return fields.done(
      _decodeChecked(
        json,
        () => LevelItem(
          id: fields.id(),
          label: fields.text('label'),
          description: fields.optionalText('description'),
          value: fields.number('value'),
          min: fields.number('min'),
          max: fields.number('max'),
          step: fields.optionalNumber('step'),
          unit: fields.optionalText('unit') ?? '',
          enabled: fields.flag('enabled', fallback: true),
        ),
      ),
    );
  }

  @override
  final String id;
  @override
  final String label;
  @override
  final String? description;

  /// The committed value.
  final double value;
  final double min;
  final double max;

  /// The distance between allowed values, or null for any value.
  final double? step;

  /// Text written directly after the number, such as `%` or ` minutes`.
  final String unit;

  @override
  final bool enabled;

  /// Where [value] sits between [min] and [max], from 0 to 1.
  double get fraction => fractionOf(value);

  /// Where [value] would sit between [min] and [max], from 0 to 1.
  double fractionOf(double value) =>
      ((value - min) / (max - min)).clamp(0.0, 1.0);

  /// [value] as people read and hear it, such as `40%`.
  String get text => textFor(value);

  /// [value] with this item's precision and [unit].
  String textFor(double value) => '${numberFor(value)}$unit';

  /// The nearest value this item can hold.
  double nearest(double value) {
    if (value <= min) {
      return min;
    }
    if (value >= max) {
      return max;
    }
    final step = this.step;
    if (step == null) {
      return value;
    }
    final steps = ((value - min) / step).floorToDouble();
    final below = _onStep(steps);
    final above = _onStep(steps + 1);
    return value - below < above - value ? below : above;
  }

  /// The value [by] whole steps from [value], as [StepLevel] moves it. A
  /// value between steps first goes to the neighbouring one, and no step
  /// goes past either end. Without a [step], one step is a twentieth of the
  /// range.
  double stepped(double value, int by) {
    if (by == 0) {
      return value;
    }
    final step = this.step;
    if (step == null) {
      return nearest(value + by * (max - min) / 20);
    }
    // Dividing is not exact, so ask whether the closest step is this value.
    final steps = (value - min) / step;
    final closest = steps.roundToDouble();
    final from = (_onStep(closest) - value).abs() <= _noise
        ? closest
        : by > 0
        ? steps.floorToDouble()
        : steps.ceilToDouble();
    return _onStep(from + by);
  }

  /// The value [count] steps above [min], never outside the range. Counts
  /// are doubles, because a long range can have more steps than an int.
  double _onStep(double count) {
    final value = min + count * step!;
    if (value <= min) {
      return min;
    }
    // 49 * (1 / 49) falls just short of 1.
    if (value >= max - math.min(_noise, step! / 2)) {
      return max;
    }
    // 3 * 0.1 is 0.30000000000000004. Take the short number if that is all
    // the difference there is.
    final digits = math.max(_decimals(step!), _decimals(min));
    final short = double.parse(value.toStringAsFixed(digits));
    return (short - value).abs() <= _noise && short > min && short < max
        ? short
        : value;
  }

  // The most a few double operations on this range can be off by.
  double get _noise => 1e-13 * math.max(min.abs(), max.abs());

  /// [value] as [textFor] writes it, without the [unit]: `9`, not `9.0`. For
  /// a [Level.describe] in the host's own words.
  String numberFor(double value) {
    final rounded = double.parse(value.toStringAsFixed(_digits));
    // "9.0 hours" reads worse than "9 hours", and a tiny negative rounds to
    // "-0".
    return rounded == 0
        ? '0'
        : rounded == rounded.roundToDouble()
        ? rounded.toStringAsFixed(0)
        : rounded.toStringAsFixed(_digits);
  }

  // Enough decimals to write every step, or to tell apart a hundredth of
  // the range. A step such as a third has no last decimal, and gets enough
  // to tell it from the next.
  int get _digits {
    final step = this.step;
    if (step == null) {
      return _magnitude((max - min) / 100);
    }
    final digits = [step, min, max].map(_decimals).reduce(math.max);
    return digits < _mostDecimals ? digits : _magnitude(step / 10);
  }

  bool _hasRangeOf(LevelItem other) =>
      min == other.min && max == other.max && step == other.step;

  LevelItem _at(double value) => LevelItem(
    id: id,
    label: label,
    description: description,
    value: value,
    min: min,
    max: max,
    step: step,
    unit: unit,
    enabled: enabled,
  );

  /// The JSON form: every field, leaving out an absent description or step,
  /// an empty unit and `"enabled": true`.
  JsonMap toJson() => {
    'id': id,
    'label': label,
    'description': ?description,
    'value': value,
    'min': min,
    'max': max,
    'step': ?step,
    if (unit.isNotEmpty) 'unit': unit,
    if (!enabled) 'enabled': false,
  };

  @override
  bool operator ==(Object other) =>
      other is LevelItem &&
      other.id == id &&
      other.label == label &&
      other.description == description &&
      other.value == value &&
      other.min == min &&
      other.max == max &&
      other.step == step &&
      other.unit == unit &&
      other.enabled == enabled;

  @override
  int get hashCode =>
      Object.hash(id, label, description, value, min, max, step, unit, enabled);

  @override
  String toString() => 'LevelItem($id, $text)';
}

const _mostDecimals = 12;

// Digits after the decimal point, or [_mostDecimals] if there are more.
int _decimals(double value) {
  for (var digits = 0; digits < _mostDecimals; digits++) {
    if (double.parse(value.toStringAsFixed(digits)) == value) {
      return digits;
    }
  }
  return _mostDecimals;
}

// How many decimals it takes to write a number of this size.
int _magnitude(double size) =>
    (-math.log(size) / math.ln10 - 1e-9).ceil().clamp(0, _mostDecimals);

/// The saved form of a [Level]'s items, `kata.level` version 1. The body is
/// `{"items": [...]}`, each written by [LevelItem.toJson].
final kataLevelFormat = JsonFormat<List<LevelItem>>(
  'kata.level',
  version: 1,
  decode: (json) {
    final fields = _objectFields(json, 'a level');
    final items = fields.decoded('items', LevelItem.fromJson);
    return fields.done(_decodeChecked(json, () => _uniqueItems(items)));
  },
  encode: (items) => {
    'items': [for (final item in items) item.toJson()],
  },
);

/// A request to change a [Level]. [Grab], [Drop] and [Cancel] are shared
/// with [Arrangement].
sealed class LevelIntent extends KataIntent {
  const LevelIntent();
}

/// Moves the item [id] to the nearest allowed value to [value], such as
/// where a finger is on a slider. A value past either end stops there.
///
/// On the grabbed item this changes the proposal. On any other item it
/// commits at once, so taps and a second finger need no grab.
final class SetLevel extends LevelIntent {
  const SetLevel(this.id, this.value);

  final String id;
  final double value;

  @override
  String get type => 'level.set';

  @override
  JsonMap get _fields => {'id': id, 'value': value};
}

/// Moves the item [id] by whole steps, as arrow keys and screen reader
/// adjustments do. Commits at once, or changes the proposal of the grabbed
/// item, like [SetLevel].
final class StepLevel extends LevelIntent {
  const StepLevel(this.id, this.by);

  final String id;
  final int by;

  @override
  String get type => 'level.step';

  @override
  JsonMap get _fields => {'id': id, 'by': by};
}

const _levelIntentTypes = <Type, String>{
  Grab: 'arrangement.grab',
  SetLevel: 'level.set',
  StepLevel: 'level.step',
  Drop: 'arrangement.drop',
  Cancel: 'arrangement.cancel',
};

final _levelIntentDecoders = <String, _IntentDecoder>{
  'level.set': (body) => body.done(SetLevel(body.id(), body.number('value'))),
  'level.step': (body) => body.done(StepLevel(body.id(), body.integer('by'))),
};

/// One revision of a [Level].
final class LevelState {
  const LevelState._({
    required this.items,
    required this.grabbed,
    required this.grabbedBy,
    required this.proposal,
    required this.revision,
    required this.announcement,
    required this._announced,
  });

  /// The items with their committed values, in the host's order.
  final List<LevelItem> items;

  /// The grabbed item, or null when nothing is grabbed.
  final String? grabbed;

  /// Who grabbed it. A person's grab takes over from [Origin.agent].
  final Origin? grabbedBy;

  /// The value the grabbed item would take on [Drop].
  final double? proposal;

  final int revision;

  /// A sentence for a screen reader describing the last result, such as
  /// 'Brightness set to 40%.' Empty at first.
  final String announcement;

  // The item [announcement] names, if any.
  final String? _announced;

  /// The item with [id], or null if there is none.
  LevelItem? operator [](String id) {
    for (final item in items) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }

  /// The value to show for [id] now: the proposal while it is grabbed, and
  /// its committed value otherwise. Null for an unknown ID.
  double? valueOf(String id) => id == grabbed ? proposal : this[id]?.value;
}

/// One or more values that people drag, step and set, such as a slider, a
/// dial or the faders of a mixer.
///
/// A drag is [Grab], any number of [SetLevel]s and [Drop], which commits
/// one change, or [Cancel], which returns to the committed value. Keys and
/// screen readers send [StepLevel] without a grab. Only one item is grabbed
/// at a time, but the others can still be set, so fingers on two faders
/// both work.
///
/// The revision advances when a value, the grab or the proposal changes. A
/// step refused at either end changes only the announcement, so it keeps
/// the revision and returns [ResultCode.unchanged]. The owner calls
/// [dispose].
final class Level
    with _Transitions<LevelState, LevelIntent>
    implements Interaction<LevelState, LevelIntent> {
  /// Announcements say a value with [describe], such as `7.5 of 9 hours`,
  /// or with [LevelItem.textFor] when it is null. Blank or duplicate IDs
  /// throw [ArgumentError].
  Level(Iterable<LevelItem> items, {this.describe}) {
    _state = LevelState._(
      items: _uniqueItems(items),
      grabbed: null,
      grabbedBy: null,
      proposal: null,
      revision: 0,
      announcement: '',
      announced: null,
    );
  }

  /// Says a value in the host's words. Only reads: it must not change this
  /// level.
  final String Function(LevelItem item, double value)? describe;

  late LevelState _state;

  /// The words for [value] on [item], as announcements say it. Use it for a
  /// slider's semantics value too, so the two never differ.
  String textFor(LevelItem item, double value) =>
      describe?.call(item, value) ?? item.textFor(value);

  @override
  LevelState get state => _state;

  @override
  int get revision => _state.revision;

  /// Lets an agent see the [visible] items and apply [intents] to the
  /// [writable] ones, which must also be visible. See [Grant].
  ///
  /// The default leaves out [Grab], since an agent has no finger to hold an
  /// item with. An agent cannot set the value of an item a person holds.
  /// When a person sets one that an agent holds, the agent's grab ends.
  Grant grant({
    required Iterable<String> visible,
    Iterable<String> writable = const [],
    Set<Type> intents = const {SetLevel, StepLevel},
  }) {
    return _ControllerGrant<LevelState, LevelIntent>(
      this,
      kind: 'level',
      itemsKey: 'items',
      items: (state) => state.items,
      family: _levelIntentTypes,
      intents: intents,
      visible: visible,
      writable: writable,
      targets: (state, intent) => switch (intent) {
        Grab(:final id) || SetLevel(:final id) || StepLevel(:final id) => [id],
        Drop() || Cancel() => [?state.grabbed],
      },
      ifHidden: (state, intent) => switch (intent) {
        Drop() || Cancel() => (state.grabbed, ResultCode.unavailable),
        Grab() || SetLevel() || StepLevel() => null,
      },
      view: (state, visible) {
        final grabbed = _visibleId(state.grabbed, visible);
        final announced = state._announced;
        return {
          'items': [
            for (final item in state.items)
              if (visible.contains(item.id)) item.toJson(),
          ],
          'grabbed': grabbed,
          if (grabbed != null) 'proposal': state.proposal,
          if (announced == null || visible.contains(announced))
            'announcement': state.announcement,
        };
      },
    );
  }

  @override
  Origin? get _grabbedBy => _state.grabbedBy;

  @override
  ResultCode apply(LevelIntent intent, {Origin origin = Origin.app}) {
    _checkWritable();
    _checkOrigin(origin);
    final before = _state;
    final result = switch (intent) {
      Grab(:final id) => _grab(id, origin),
      SetLevel(:final value) when !value.isFinite => ResultCode.invalid,
      SetLevel(:final id, :final value) => _change(
        id,
        origin,
        (item, _) => item.nearest(value),
      ),
      StepLevel(:final id, :final by) => _change(
        id,
        origin,
        (item, current) => item.stepped(current, by),
        limit: by == 0
            ? null
            : by > 0
            ? 'maximum'
            : 'minimum',
      ),
      Drop() => _release(origin, commit: true),
      Cancel() => _release(origin, commit: false),
    };
    return _emit(before, intent, origin, result);
  }

  /// Replaces the items in one transition with no intent: new items are
  /// host data, and grants close. To move a value from app code, such as a
  /// running timer, apply [SetLevel] instead.
  ///
  /// A person's grab survives if its item is still present and enabled,
  /// with its proposal moved into the new range. An agent's grab ends with
  /// its grant. Blank or duplicate IDs throw
  /// [ArgumentError].
  ResultCode replaceItems(Iterable<LevelItem> items) {
    _checkWritable();
    final before = _state;
    final next = _uniqueItems(items);
    if (_sameList(before.items, next)) {
      return _emit(before, null, Origin.app, ResultCode.unchanged);
    }

    final was = before[before.grabbed ?? ''];
    final held = next.where((item) => item.id == was?.id).firstOrNull;
    final lost = was != null && !(held?.enabled ?? false);
    // Every grant closes now, so no agent can finish its grab.
    final released = lost || before.grabbedBy == Origin.agent;
    _state = LevelState._(
      items: next,
      grabbed: released ? null : before.grabbed,
      grabbedBy: released ? null : before.grabbedBy,
      proposal: released || held == null
          ? null
          : held._hasRangeOf(was!)
          ? before.proposal
          : held.nearest(before.proposal!),
      revision: before.revision + 1,
      announcement: lost
          ? '${was.label} is no longer available.'
          : released
          ? '${held!.label} returned to ${textFor(held, held.value)}.'
          : before.announcement,
      announced: released ? was!.id : before._announced,
    );
    return _emit(before, null, Origin.app, ResultCode.changed);
  }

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

    final value = _state.valueOf(id)!;
    _state = LevelState._(
      items: _state.items,
      grabbed: id,
      grabbedBy: origin,
      proposal: value,
      revision: _state.revision + 1,
      announcement: '${item!.label} grabbed at ${textFor(item, value)}.',
      announced: id,
    );
    return ResultCode.changed;
  }

  // [limit] names the end a refused step has reached.
  ResultCode _change(
    String id,
    Origin origin,
    double Function(LevelItem item, double current) target, {
    String? limit,
  }) {
    final item = _state[id];
    if (item == null) {
      return ResultCode.unknown;
    }
    if (!item.enabled) {
      return ResultCode.disabled;
    }
    final held = id == _state.grabbed;
    if (held && _heldByPerson(_state.grabbedBy, origin)) {
      return ResultCode.unavailable;
    }

    final current = held ? _state.proposal! : item.value;
    final value = target(item, current);
    final words = textFor(item, value);
    // A person who changes what an agent holds has decided. That ends the
    // agent's grab, even if the value is where the agent had put it.
    if (held && _takesOver(_state.grabbedBy, origin)) {
      return _letGo(item, value, '${item.label} set to $words.');
    }
    if (value == current && limit == null) {
      return ResultCode.unchanged;
    }

    final refused = value == current;
    _state = LevelState._(
      items: held || refused ? _state.items : _withValue(item, value),
      grabbed: _state.grabbed,
      grabbedBy: _state.grabbedBy,
      proposal: held ? value : _state.proposal,
      revision: refused ? _state.revision : _state.revision + 1,
      announcement: refused
          ? '${item.label} is at its $limit, $words.'
          : held
          ? '${item.label} at $words.'
          : '${item.label} set to $words.',
      announced: id,
    );
    return refused ? ResultCode.unchanged : ResultCode.changed;
  }

  // With no net change the value stays, but letting go is still a change.
  ResultCode _release(Origin origin, {required bool commit}) {
    final id = _state.grabbed;
    if (id == null || _heldByPerson(_state.grabbedBy, origin)) {
      return ResultCode.unavailable;
    }

    final item = _state[id]!;
    final value = commit ? _state.proposal! : item.value;
    final words = textFor(item, value);
    return _letGo(
      item,
      value,
      !commit
          ? '${item.label} returned to $words.'
          : value == item.value
          ? '${item.label} dropped. No change.'
          : '${item.label} set to $words.',
    );
  }

  ResultCode _letGo(LevelItem item, double value, String announcement) {
    _state = LevelState._(
      items: value == item.value ? _state.items : _withValue(item, value),
      grabbed: null,
      grabbedBy: null,
      proposal: null,
      revision: _state.revision + 1,
      announcement: announcement,
      announced: item.id,
    );
    return ResultCode.changed;
  }

  List<LevelItem> _withValue(LevelItem item, double value) =>
      List.unmodifiable([
        for (final other in _state.items)
          other.id == item.id ? item._at(value) : other,
      ]);
}
