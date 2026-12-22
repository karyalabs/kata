part of '../kata.dart';

/// A typed request to change one interaction's state.
///
/// Intents are plain data: IDs, numbers and flags, never callbacks. Each
/// family is a sealed class, so the compiler checks that a target is given
/// where one is needed, and every intent round-trips through [toJson] and
/// [kataIntentFormat] for agents, recording and replay.
sealed class KataIntent {
  const KataIntent();

  /// The namespaced wire type, such as `selection.toggle`.
  String get type;

  /// Fields other than [type]. Empty for intents without arguments.
  JsonMap get _fields => const {};

  /// The JSON body: `{"type": ..., ...fields}`.
  JsonMap toJson() => {'type': type, ..._fields};

  /// Decodes a body written by [toJson]. Strict: an unknown type, a missing
  /// field or an extra field throws [DecodeException].
  static KataIntent fromJson(Object? json) {
    final type = json is Map ? json['type'] : null;
    if (json is! JsonMap || type is! String) {
      throw DecodeException(
        'Expected an intent object with a type.',
        source: json,
      );
    }
    final decoder = _intentDecoders[type];
    if (decoder == null) {
      throw DecodeException(
        'Unknown intent type "$type".',
        path: '/type',
        source: json,
      );
    }
    return decoder(_FieldReader(json));
  }

  /// A kiso schema for the fields of each wire type, without `type`
  /// itself. Every object is named and every field typed, so a model with
  /// guided generation can fill them, for example as variants of
  /// `Schema.tagged('type', ...)`. Only `selection.update` takes an open
  /// map, of IDs to booleans.
  static final Map<String, ObjectSchema> schemas = Map.unmodifiable(
    _intentSchemas,
  );

  @override
  bool operator ==(Object other) =>
      other is KataIntent &&
      other.type == type &&
      _jsonEquals(other._fields, _fields);

  @override
  int get hashCode => Object.hash(type, _fields.length);

  @override
  String toString() => 'KataIntent(${toJson()})';
}

/// The shared envelope format for intents, `kata.intent` version 1.
///
/// ```json
/// {"format": "kata.intent", "version": 1,
///  "body": {"type": "selection.toggle", "id": "orbit"}}
/// ```
final kataIntentFormat = JsonFormat<KataIntent>(
  'kata.intent',
  version: 1,
  decode: KataIntent.fromJson,
  encode: (intent) => intent.toJson(),
);

/// One controller's state machine, in the shape every kata controller
/// shares, so inspection, agent grants and bridges work with any of them.
///
/// [apply] is synchronous. Every attempt, accepted or not, emits exactly
/// one [Transition] before [apply] returns. An accepted change advances
/// [revision] once. A rejection or no-op leaves the revision and everything
/// in the state alone, except that a move refused at an edge may say so in
/// an announcement. Observers are read-only: writing from one throws
/// [StateError]. The owner calls [dispose].
abstract interface class Interaction<S, I extends KataIntent> {
  S get state;
  int get revision;
  Stream<Transition<S, I>> get transitions;
  ResultCode apply(I intent, {Origin origin = Origin.app});

  /// Whether [dispose] was called. [state] can still be read.
  bool get isDisposed;

  /// Ends [transitions] and closes every grant. Safe to call again.
  void dispose();
}

/// An attempted change. Rejections and no-ops keep the revision.
final class Transition<S, I extends KataIntent> {
  const Transition({
    required this.before,
    required this.after,
    this.intent,
    required this.origin,
    required this.result,
    this.cause,
  });

  final S before;
  final S after;

  /// Null for a host data change, such as new items or a new focus tree.
  final I? intent;
  final Origin origin;
  final ResultCode result;

  /// The transition whose observers made this attempt, such as the palette
  /// commit behind a [RunCommand]. Null for an attempt made on its own.
  ///
  /// Follows synchronous work only: after an `await`, an observer's
  /// attempts have no cause.
  final Transition<Object?, KataIntent>? cause;
}

// The transition being delivered, on any controller. Delivery is
// synchronous, so its observers made every attempt that happens meanwhile.
Transition<Object?, KataIntent>? _delivering;

/// Shared bookkeeping for [Interaction]s: revision, synchronous transitions,
/// the observer write guard and disposal.
mixin _Transitions<S, I extends KataIntent> {
  final _transitions = StreamController<Transition<S, I>>.broadcast(sync: true);
  bool _notifying = false;

  S get state;
  int get revision;
  ResultCode apply(I intent, {Origin origin});

  // Set only while a [Grant] applies an intent it has already scoped.
  bool _agentScoped = false;
  _ControllerGrant<S, I>? _applyingFor;

  ResultCode _applyAsAgent(I intent, [_ControllerGrant<S, I>? grant]) {
    _agentScoped = true;
    _applyingFor = grant;
    try {
      return apply(intent, origin: Origin.agent);
    } finally {
      _agentScoped = false;
      _applyingFor = null;
    }
  }

  /// Who holds an item now, for controllers that can be grabbed.
  Origin? get _grabbedBy => null;

  // The grant behind the latest agent grab.
  Grant? _grabbedThrough;

  /// Cancels an agent's grab once the grant it came through has closed. An
  /// observer cannot write, so a grant it revokes is dealt with as soon as
  /// the transition has been delivered.
  void _releaseClosedGrab() {
    final grant = _grabbedThrough;
    if (grant == null || !grant.isClosed || _notifying || isDisposed) {
      return;
    }
    _grabbedThrough = null;
    if (_grabbedBy != Origin.agent) {
      return;
    }
    // Follows from the closed grant and from no other attempt, so a replay,
    // which has grants of its own, repeats it.
    final cause = _delivering;
    _delivering = null;
    try {
      _applyAsAgent(const Cancel() as I);
    } finally {
      _delivering = cause;
    }
  }

  // Reports an agent request that its grant refused, so the host's log and
  // inspector show every attempt. The state stays as it is.
  ResultCode _rejectAsAgent(I intent, ResultCode result) {
    _checkWritable();
    return _emit(state, intent, Origin.agent, result);
  }

  // Counts host data changes. A grant from an earlier count is closed.
  int _generation = 0;

  /// Closes every grant on this controller. [_emit] calls it before
  /// observers hear of a data change, so none can read new data through an
  /// old grant.
  void _closeGrants() => _generation++;

  void _checkOrigin(Origin origin) {
    if (origin == Origin.agent && !_agentScoped) {
      throw ArgumentError('Use a grant for agent requests');
    }
  }

  Stream<Transition<S, I>> get transitions => _transitions.stream;

  bool get isDisposed => _transitions.isClosed;

  void _checkWritable() {
    if (_transitions.isClosed) {
      throw StateError('$runtimeType is disposed');
    }
    if (_notifying) {
      throw StateError('Cannot write to $runtimeType from an observer');
    }
  }

  /// Delivers one transition. [updateDependents] writes to controllers that
  /// mirror this one, so their transitions name this one as the cause.
  ResultCode _emit(
    S before,
    I? intent,
    Origin origin,
    ResultCode result, {
    void Function()? updateDependents,
  }) {
    if (intent == null && result == ResultCode.changed) {
      _closeGrants();
    }
    if (intent is Grab && result == ResultCode.changed) {
      _grabbedThrough = _applyingFor;
    }
    final cause = _delivering;
    final transition = Transition(
      before: before,
      after: state,
      intent: intent,
      origin: origin,
      result: result,
      cause: cause,
    );
    _notifying = true;
    _delivering = transition;
    try {
      updateDependents?.call();
      _transitions.add(transition);
    } finally {
      _delivering = cause;
      _notifying = false;
    }
    _releaseClosedGrab();
    return result;
  }

  void dispose() {
    if (isDisposed) {
      return;
    }
    _checkWritable();
    unawaited(_transitions.close());
  }
}

typedef _IntentDecoder = KataIntent Function(_FieldReader body);

// Each family registers its wire types here. Keep in step with the sealed
// classes: the intent tests round-trip every entry.
final _intentDecoders = <String, _IntentDecoder>{
  ..._focusIntentDecoders,
  ..._selectionIntentDecoders,
  ..._pickerIntentDecoders,
  ..._groupedIntentDecoders,
  ..._arrangementIntentDecoders,
  ..._commandsIntentDecoders,
  ..._freeArrangementIntentDecoders,
  ..._levelIntentDecoders,
};

/// Strict field access for one JSON object, such as an intent body or a
/// saved tile. Every field must be read exactly once; [done] rejects the
/// rest. An intent's `type` counts as read, since it chose the decoder.
final class _FieldReader {
  _FieldReader(this._body) : _unread = {..._body.keys}..remove('type');

  _FieldReader.object(this._body) : _unread = {..._body.keys};

  final JsonMap _body;
  final Set<String> _unread;

  // A missing optional field gives [fallback]. One that is null does not:
  // null has no meaning in these formats, and the schemas reject it too.
  T _read<T>(String key, {T? fallback, bool optional = false}) {
    _unread.remove(key);
    if (optional && !_body.containsKey(key)) {
      return fallback as T;
    }
    final value = _body[key];
    if (value is! T) {
      throw DecodeException('Expected $T.', path: '/$key', source: _body);
    }
    return value;
  }

  String id([String key = 'id']) {
    final value = _read<String>(key);
    if (value.trim().isEmpty) {
      throw DecodeException('Expected an ID.', path: '/$key', source: _body);
    }
    return value;
  }

  /// Any string, including blank search text.
  String text(String key) => _read<String>(key);

  String? optionalId([String key = 'id']) =>
      _body.containsKey(key) ? id(key) : null;

  String? optionalText(String key) => _body.containsKey(key) ? text(key) : null;

  /// A finite number, written with or without a decimal point.
  double number(String key, {double? fallback}) {
    final value = _read<num>(
      key,
      fallback: fallback,
      optional: fallback != null,
    ).toDouble();
    if (!value.isFinite) {
      throw DecodeException(
        'Expected a finite number.',
        path: '/$key',
        source: _body,
      );
    }
    return value;
  }

  double? optionalNumber(String key) =>
      _body.containsKey(key) ? number(key) : null;

  /// A whole number. Like JSON Schema, this accepts 1.0, which is how some
  /// models write 1.
  int integer(String key, {int? fallback}) {
    final value = _read<num>(
      key,
      fallback: fallback,
      optional: fallback != null,
    );
    // Past 2^53 a double skips integers, so it may not be what was meant.
    if (value is double &&
        (value != value.truncateToDouble() || value.abs() > 9007199254740992)) {
      throw DecodeException('Expected int.', path: '/$key', source: _body);
    }
    return value.toInt();
  }

  bool flag(String key, {bool fallback = false}) =>
      _read<bool>(key, fallback: fallback, optional: true);

  List<Object?> list(String key) => _read<List<Object?>>(key);

  /// A list with each entry decoded by [decode]. A failure names the entry.
  List<T> decoded<T>(String key, T Function(Object? json) decode) {
    final result = <T>[];
    for (final (index, value) in list(key).indexed) {
      try {
        result.add(decode(value));
      } on DecodeException catch (error) {
        throw error.under('/$key/$index', source: _body);
      }
    }
    return result;
  }

  List<String> ids(String key) {
    final values = _read<List<Object?>>(key);
    return [
      for (final (index, value) in values.indexed)
        if (value is String && value.trim().isNotEmpty)
          value
        else
          throw DecodeException(
            'Expected an ID.',
            path: '/$key/$index',
            source: _body,
          ),
    ];
  }

  Map<String, bool> flags(String key) {
    final values = _read<Map<String, Object?>>(key);
    return {
      for (final MapEntry(:key, :value) in values.entries)
        if (key.trim().isNotEmpty && value is bool)
          key: value
        else
          key: throw DecodeException(
            'Expected an ID with a boolean.',
            path: '/$key',
            source: _body,
          ),
    };
  }

  T value<T extends Enum>(String key, List<T> values) {
    final name = _read<String>(key);
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw DecodeException(
      'Unknown value "$name".',
      path: '/$key',
      source: _body,
    );
  }

  T done<T>(T value) {
    if (_unread.isNotEmpty) {
      throw DecodeException(
        'Unexpected field "${_unread.first}".',
        path: '/${_unread.first}',
        source: _body,
      );
    }
    return value;
  }
}

// Constructors reject bad values with ArgumentError. While decoding, the
// same rules report the JSON instead.
T _decodeChecked<T>(Object? json, T Function() build) {
  try {
    return build();
  } on ArgumentError catch (error) {
    final name = error.name;
    throw DecodeException(
      '${error.message}',
      path: name == null ? '' : '/$name',
      source: json,
    );
  }
}

/// Copies [items], checking that every ID is nonblank and unique.
List<T> _uniqueItems<T extends Item>(Iterable<T> items) {
  final ids = <String>{};
  final result = <T>[];
  for (final item in items) {
    if (item.id.trim().isEmpty || !ids.add(item.id)) {
      throw ArgumentError.value(
        item.id,
        'items',
        'Expected a unique nonempty ID',
      );
    }
    result.add(item);
  }
  return List.unmodifiable(result);
}

bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every(
          (key) => b.containsKey(key) && _jsonEquals(a[key], b[key]),
        );
  }
  if (a is List && b is List) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) {
        return false;
      }
    }
    return true;
  }
  return a == b;
}

const _idSchema = StringSchema(pattern: r'\S', description: 'An item ID');
const _movedSchema = StringSchema(
  pattern: r'\S',
  description:
      'The item to change and drop in one step. Without it, the grabbed one',
);
const _stepSchema = IntegerSchema(description: 'Signed number of steps');
const _distanceSchema = NumberSchema(
  description: 'Signed distance in canvas units',
);

ObjectSchema _intent(
  String name, {
  Map<String, Schema> required = const {},
  Map<String, Schema> optional = const {},
  bool allowUnknown = false,
}) => ObjectSchema(
  name: name,
  required: required,
  optional: optional,
  allowUnknown: allowUnknown,
);

final _intentSchemas = <String, ObjectSchema>{
  'focus.move': _intent(
    'MoveFocus',
    required: {
      'direction': StringSchema(
        oneOf: [for (final direction in FocusDirection.values) direction.name],
      ),
    },
  ),
  'focus.on': _intent('FocusOn', required: {'id': _idSchema}),
  'focus.blur': _intent('Blur'),
  for (final (type, name) in const [
    ('selection.highlight', 'Highlight'),
    ('selection.select', 'Select'),
    ('selection.deselect', 'Deselect'),
    ('selection.toggle', 'Toggle'),
    ('selection.extend', 'Extend'),
  ])
    type: _intent(name, required: {'id': _idSchema}),
  'selection.move': _intent(
    'MoveActive',
    required: {'by': _stepSchema},
    optional: {
      'extend': const BooleanSchema(),
      'countDisabled': const BooleanSchema(),
    },
  ),
  'selection.clear': _intent('ClearSelection'),
  'selection.select_all': _intent('SelectAll'),
  'selection.set': _intent(
    'SetSelection',
    required: {'ids': const ListSchema(_idSchema)},
  ),
  'selection.update': _intent(
    'UpdateMembership',
    required: {
      'values': const ObjectSchema(
        name: 'Membership',
        allowUnknown: true,
        description: 'Item IDs mapped to whether they are selected',
      ),
    },
  ),
  'picker.open': _intent('OpenPicker'),
  'picker.dismiss': _intent('DismissPicker'),
  'picker.search': _intent('Search', required: {'text': const StringSchema()}),
  'picker.commit': _intent('Commit', optional: {'id': _idSchema}),
  'picker.remove': _intent('RemoveTag', required: {'id': _idSchema}),
  'grouped.move_group': _intent(
    'MoveGroup',
    required: {'by': _stepSchema},
    optional: {'countEmpty': const BooleanSchema()},
  ),
  'grouped.highlight': _intent(
    'HighlightChoice',
    required: {'groupId': _idSchema, 'itemId': _idSchema},
  ),
  'arrangement.grab': _intent('Grab', required: {'id': _idSchema}),
  'arrangement.nudge': _intent(
    'Nudge',
    optional: {'id': _movedSchema, 'dx': _stepSchema, 'dy': _stepSchema},
  ),
  'arrangement.resize': _intent(
    'Resize',
    optional: {'id': _movedSchema, 'dw': _stepSchema, 'dh': _stepSchema},
  ),
  'arrangement.drop': _intent('Drop'),
  'arrangement.cancel': _intent('Cancel'),
  'arrangement.move_by': _intent(
    'MoveBy',
    optional: {
      'id': _movedSchema,
      'dx': _distanceSchema,
      'dy': _distanceSchema,
    },
  ),
  'arrangement.move_to': _intent(
    'MoveTo',
    required: {
      'x': const NumberSchema(description: 'Where the center goes, across'),
      'y': const NumberSchema(description: 'Where the center goes, down'),
    },
    optional: {
      'id': _movedSchema,
      'width': const NumberSchema(
        description: 'The new width. The height keeps the proportions',
      ),
    },
  ),
  'arrangement.scale_by': _intent(
    'ScaleBy',
    required: {
      'factor': const NumberSchema(
        description: 'Above 1 grows the item, below 1 shrinks it',
      ),
    },
    optional: {'id': _movedSchema},
  ),
  'level.set': _intent(
    'SetLevel',
    required: {'id': _idSchema, 'value': const NumberSchema()},
  ),
  'level.step': _intent(
    'StepLevel',
    required: {'id': _idSchema, 'by': _stepSchema},
  ),
  'commands.run': _intent('RunCommand', required: {'id': _idSchema}),
};
