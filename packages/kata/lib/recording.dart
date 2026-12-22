/// Records what happened across several controllers and replays it, for bug
/// reports, demos and tests that a session still behaves the same.
///
/// A [KataRecorder] listens to named controllers. Its [KataRecording] saves
/// as JSON with [kataRecordingFormat], and [replay] or a [KataReplayer]
/// applies it to fresh controllers and compares the results.
///
/// A recording is private data. Unlike the views in
/// `package:kata/inspection.dart`, it holds every intent in full: item IDs,
/// selections and the search text a person typed. Record only when the
/// person knows about it, and treat a saved recording like the data in it.
library;

import 'dart:async';
import 'dart:collection';

import 'package:kata/kata.dart';
import 'package:kiso/kiso.dart' show JsonFormat, isJson;

part 'src/replay.dart';

/// One recorded attempt on one controller, with the attempts it caused.
final class RecordedStep {
  /// A step on [controller]. A null [intent] is a host data change.
  RecordedStep({
    required this.controller,
    required this.intent,
    required this.origin,
    required this.result,
    required this.elapsed,
    Iterable<RecordedStep> effects = const [],
  }) : effects = List.unmodifiable(effects);

  /// Decodes the object [toJson] writes. Strict: a missing, extra or
  /// mistyped field throws [DecodeException].
  factory RecordedStep.fromJson(Object? json) {
    final fields = _fields(
      json,
      required: const {
        'controller',
        'intent',
        'origin',
        'result',
        'elapsedMicros',
      },
      optional: const {'effects'},
    );
    final intent = fields['intent'];
    return RecordedStep(
      controller: _name(fields['controller'], '/controller'),
      intent: intent == null
          ? null
          : _at('/intent', () => KataIntent.fromJson(intent)),
      origin:
          Origin.values.asNameMap()[fields['origin']] ??
          _reject('Expected an origin.', '/origin', json),
      result:
          switch (fields['result']) {
            final String code => ResultCode.tryParse(code),
            _ => null,
          } ??
          _reject('Expected a result code.', '/result', json),
      elapsed: Duration(
        microseconds: _count(fields['elapsedMicros'], '/elapsedMicros'),
      ),
      effects: fields.containsKey('effects')
          ? _steps(fields['effects'], '/effects')
          : const [],
    );
  }

  /// The name the controller was recorded under, such as `board`.
  final String controller;

  /// What was asked for, or null for a host data change, such as
  /// `replaceTiles`. A recording does not hold the new data, so only the
  /// host can repeat that step; see [KataReplayer.onHostChange].
  final KataIntent? intent;

  /// Who asked for it.
  final Origin origin;

  /// What the controller answered.
  final ResultCode result;

  /// Time from the start of the recording. An effect happens while its
  /// cause is being delivered, so its time is within the same moment.
  final Duration elapsed;

  /// Attempts that observers of this one made before it returned, in
  /// order. A palette commit, for example, has the command it ran here.
  ///
  /// Only top-level steps are replayed. Effects have to happen again by
  /// themselves, so nothing runs twice.
  final List<RecordedStep> effects;

  /// Whether the host changed the controller's data. See [intent].
  bool get isHostChange => intent == null;

  /// Whether the controller accepted the attempt.
  bool get isAccepted => result.isAccepted;

  /// The JSON form. `intent` is null for a host change and `effects` is
  /// left out when there are none.
  JsonMap toJson() => {
    'controller': controller,
    'intent': intent?.toJson(),
    'origin': origin.name,
    'result': result.code,
    'elapsedMicros': elapsed.inMicroseconds,
    if (effects.isNotEmpty)
      'effects': [for (final effect in effects) effect.toJson()],
  };

  /// Names the controller, the intent with its fields, and the result.
  @override
  String toString() {
    final what = intent?.toJson() ?? 'host change';
    final caused = effects.isEmpty ? '' : ' causing $effects';
    return '$controller $what: ${result.code}$caused';
  }
}

/// What happened on a set of named controllers, oldest first.
///
/// Save it with [kataRecordingFormat]. It holds IDs and search text; see
/// the library documentation.
final class KataRecording {
  /// A recording of [steps] on [controllers].
  KataRecording({
    required Iterable<String> controllers,
    required Iterable<RecordedStep> steps,
    this.dropped = 0,
  }) : controllers = Set.unmodifiable(controllers),
       steps = List.unmodifiable(steps) {
    for (final step in this.steps) {
      if (!_isOn(this.controllers, step)) {
        throw ArgumentError.value(step, 'steps', 'On an unlisted controller');
      }
    }
  }

  /// Decodes the body [toJson] writes. Strict: a missing, extra or mistyped
  /// field, or a step on a controller that is not listed, throws
  /// [DecodeException].
  factory KataRecording.fromJson(Object? json) {
    final fields = _fields(
      json,
      required: const {'controllers', 'dropped', 'steps'},
    );
    final controllers = <String>{};
    final names = _list(fields['controllers'], '/controllers');
    for (final (index, name) in names.indexed) {
      if (!controllers.add(_name(name, '/controllers/$index'))) {
        _reject('Duplicate controller name.', '/controllers/$index', json);
      }
    }
    final steps = _steps(fields['steps'], '/steps');
    for (final (index, step) in steps.indexed) {
      if (!_isOn(controllers, step)) {
        _reject('Step on an unlisted controller.', '/steps/$index', json);
      }
    }
    return KataRecording(
      controllers: controllers,
      steps: steps,
      dropped: _count(fields['dropped'], '/dropped'),
    );
  }

  /// The names of all recorded controllers, including any without steps.
  final Set<String> controllers;

  /// The top-level attempts, each with its [RecordedStep.effects].
  final List<RecordedStep> steps;

  /// How many older steps [KataRecorder.maxSteps] pushed out.
  final int dropped;

  /// Whether [steps] go back to the start. If not, the state they began
  /// from is unknown, so the recording can be read but not replayed.
  bool get isComplete => dropped == 0;

  /// The JSON body: `{"controllers": [...], "dropped": 0, "steps": [...]}`,
  /// each step written by [RecordedStep.toJson].
  JsonMap toJson() => {
    'controllers': controllers.toList(),
    'dropped': dropped,
    'steps': [for (final step in steps) step.toJson()],
  };

  static bool _isOn(Set<String> controllers, RecordedStep step) =>
      controllers.contains(step.controller) &&
      step.effects.every((effect) => _isOn(controllers, effect));
}

/// The saved form of a [KataRecording], `kata.recording` version 1.
///
/// ```json
/// {"format": "kata.recording", "version": 1,
///  "body": {"controllers": ["board"], "dropped": 0, "steps": [
///    {"controller": "board",
///     "intent": {"type": "arrangement.grab", "id": "weather"},
///     "origin": "keyboard", "result": "changed", "elapsedMicros": 0}]}}
/// ```
final kataRecordingFormat = JsonFormat<KataRecording>(
  'kata.recording',
  version: 1,
  decode: KataRecording.fromJson,
  encode: (recording) => recording.toJson(),
);

/// Records every attempt on a set of named controllers, from creation until
/// [stop].
///
/// The recorder only observes: it never writes to a controller or disposes
/// one. It sees what the controllers' transitions show, so settings such as
/// `FocusGraph.rightToLeft` are not recorded, and neither is an invalid
/// intent that JSON cannot hold, such as a move by [double.nan]. Save what the controllers started from alongside the
/// recording, because [replay] needs controllers in that same state.
final class KataRecorder {
  /// Starts recording [controllers]. Blank names, or one controller under
  /// two names, throw [ArgumentError].
  ///
  /// With [maxSteps], only the newest steps are kept, not counting their
  /// effects, and [KataRecording.dropped] counts the rest. [clock] returns
  /// the time since the start and defaults to a [Stopwatch].
  KataRecorder(
    Map<String, Interaction<Object?, KataIntent>> controllers, {
    this.maxSteps,
    Duration Function()? clock,
  }) : _controllers = Set.unmodifiable(controllers.keys),
       _clock = clock ?? _stopwatch() {
    if (controllers.keys.any((name) => name.trim().isEmpty)) {
      throw ArgumentError.value(controllers, 'controllers', 'Blank name');
    }
    final distinct = Set.of(controllers.values);
    if (distinct.length != controllers.length) {
      throw ArgumentError.value(
        controllers,
        'controllers',
        'Expected one name for each controller',
      );
    }
    if (maxSteps case final max? when max < 1) {
      throw RangeError.range(max, 1, null, 'maxSteps');
    }
    _subscriptions = _listen(controllers, _record);
  }

  /// The most steps to keep, or null to keep them all.
  final int? maxSteps;

  final Set<String> _controllers;
  final Duration Function() _clock;
  late final List<StreamSubscription<void>> _subscriptions;

  final _finished = ListQueue<RecordedStep>();
  int _dropped = 0;

  // Attempts that share one outermost cause. They stay together until an
  // unrelated one arrives, because an effect can be heard before its cause.
  var _family = _Family();

  /// Everything recorded so far. Read it outside observers: until an
  /// attempt has returned, its effects are not yet all known.
  KataRecording get recording {
    final steps = [..._finished, ..._family.steps()];
    final excess = _excess(steps.length);
    return KataRecording(
      controllers: _controllers,
      steps: steps.skip(excess),
      dropped: _dropped + excess,
    );
  }

  /// Stops listening and returns the final [recording]. Safe to call again.
  KataRecording stop() {
    _cancel(_subscriptions);
    return recording;
  }

  void _record(String controller, _Event event) {
    if (event.intent case final intent? when !_isReadable(intent)) {
      return;
    }
    if (!_family.includes(event)) {
      _finished.addAll(_family.steps());
      _family = _Family();
      for (var i = _excess(_finished.length); i > 0; i--) {
        _finished.removeFirst();
        _dropped++;
      }
    }
    _family.add(controller, event, _clock());
  }

  // Requests such as a blank ID or a value that is not a number changed
  // nothing, and would make the saved recording unreadable.
  static bool _isReadable(KataIntent intent) {
    final json = intent.toJson();
    if (!isJson(json)) {
      return false;
    }
    try {
      KataIntent.fromJson(json);
      return true;
    } on DecodeException {
      return false;
    }
  }

  int _excess(int length) {
    final max = maxSteps;
    return max == null || length <= max ? 0 : length - max;
  }

  static Duration Function() _stopwatch() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }
}

typedef _Event = Transition<Object?, KataIntent>;

List<StreamSubscription<void>> _listen(
  Map<String, Interaction<Object?, KataIntent>> controllers,
  void Function(String controller, _Event event) onEvent,
) => [
  for (final MapEntry(key: name, value: controller) in controllers.entries)
    controller.transitions.listen((event) => onEvent(name, event)),
];

void _cancel(List<StreamSubscription<void>> subscriptions) {
  for (final subscription in subscriptions) {
    unawaited(subscription.cancel());
  }
}

/// Attempts heard in any order, arranged as causes with their effects.
///
/// The observer that made an effect may have subscribed before or after the
/// recorder, so an effect is heard before or after its cause.
final class _Family {
  final _heard = <({String controller, _Event event, Duration elapsed})>[];

  /// Whether [event] shares its outermost cause with those already added.
  bool includes(_Event event) =>
      _heard.isEmpty || identical(_root(_heard.first.event), _root(event));

  void add(String controller, _Event event, Duration elapsed) {
    _heard.add((controller: controller, event: event, elapsed: elapsed));
  }

  /// The attempts without a recorded cause. One caused by a controller that
  /// is not being recorded is a step of its own: nothing else in the
  /// recording would repeat it.
  List<RecordedStep> steps() {
    final recorded = Set<_Event>.identity()
      ..addAll([
        for (final (controller: _, :event, elapsed: _) in _heard) event,
      ]);

    _Event? recordedCause(_Event event) {
      var cause = event.cause;
      while (cause != null && !recorded.contains(cause)) {
        cause = cause.cause;
      }
      return cause;
    }

    List<RecordedStep> causedBy(_Event? cause) => [
      for (final (:controller, :event, :elapsed) in _heard)
        if (identical(recordedCause(event), cause))
          RecordedStep(
            controller: controller,
            intent: event.intent,
            origin: event.origin,
            result: event.result,
            elapsed: elapsed,
            effects: causedBy(event),
          ),
    ];

    return causedBy(null);
  }

  static _Event _root(_Event event) {
    var root = event;
    while (root.cause != null) {
      root = root.cause!;
    }
    return root;
  }
}

Never _reject(String message, String path, Object? source) =>
    throw DecodeException(message, path: path, source: source);

/// Runs a nested decoder that reports paths relative to its own value.
T _at<T>(String path, T Function() decode) {
  try {
    return decode();
  } on DecodeException catch (error) {
    throw error.under(path);
  }
}

JsonMap _fields(
  Object? json, {
  required Set<String> required,
  Set<String> optional = const {},
}) {
  if (json is! JsonMap) {
    _reject('Expected an object.', '', json);
  }
  for (final key in required) {
    if (!json.containsKey(key)) {
      _reject('Missing field "$key".', '/$key', json);
    }
  }
  for (final key in json.keys) {
    if (!required.contains(key) && !optional.contains(key)) {
      _reject('Unexpected field "$key".', '/$key', json);
    }
  }
  return json;
}

String _name(Object? value, String path) =>
    value is String && value.trim().isNotEmpty
    ? value
    : _reject('Expected a controller name.', path, value);

int _count(Object? value, String path) => value is int && value >= 0
    ? value
    : _reject('Expected a nonnegative integer.', path, value);

List<Object?> _list(Object? value, String path) =>
    value is List<Object?> ? value : _reject('Expected a list.', path, value);

List<RecordedStep> _steps(Object? value, String path) => [
  for (final (index, step) in _list(value, path).indexed)
    _at('$path/$index', () => RecordedStep.fromJson(step)),
];
