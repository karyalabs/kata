part of '../recording.dart';

/// How one replayed step compared with the recording.
enum ReplayStatus {
  /// Same intent, same result, and the same effects in the same order.
  matched,

  /// Something came out differently, or did not happen at all.
  diverged,

  /// Not applied, so nothing was compared. This is a host change without a
  /// [KataReplayer.onHostChange], or an agent request its [Grant] refused.
  skipped,
}

/// One step of a replay: what was recorded and what happened this time.
final class ReplayedStep {
  const ReplayedStep._({
    required this.index,
    required this.expected,
    required this.actual,
    required this.status,
  });

  /// The position in [KataRecording.steps].
  final int index;

  /// The step as recorded.
  final RecordedStep expected;

  /// The attempt the replay saw, or null if there was none. Its
  /// [RecordedStep.elapsed] repeats the recorded time.
  final RecordedStep? actual;

  /// How the two compare.
  final ReplayStatus status;

  @override
  String toString() => switch (status) {
    ReplayStatus.matched => 'step $index matched: $expected',
    ReplayStatus.diverged =>
      'step $index diverged: expected $expected, '
          'got ${actual ?? 'no attempt'}',
    ReplayStatus.skipped => 'step $index skipped: $expected',
  };
}

// A grant refuses before the controller decides. Without that grant the same
// request could succeed, so a replay leaves it out.
bool _isRefusedByGrant(RecordedStep step) =>
    step.origin == Origin.agent &&
    (const {
          ResultCode.denied,
          ResultCode.stale,
          ResultCode.unavailable,
        }.contains(step.result) ||
        // What a grant answers when the cursor is on a hidden choice.
        (step.intent == const Commit() && step.result == ResultCode.unchanged));

/// What a replay has shown so far.
final class ReplayReport {
  ReplayReport._(this.recording, Iterable<ReplayedStep> steps)
    : steps = List.unmodifiable(steps);

  /// The recording that was replayed.
  final KataRecording recording;

  /// The steps taken, in order.
  final List<ReplayedStep> steps;

  /// The steps that came out differently. The first one matters most:
  /// later ones may only follow from it.
  List<ReplayedStep> get divergences => _withStatus(ReplayStatus.diverged);

  /// The steps that were not applied, so they prove nothing.
  List<ReplayedStep> get skipped => _withStatus(ReplayStatus.skipped);

  /// Whether every step of the recording was replayed and matched. Skipping
  /// an agent request that a grant refused does not count against the
  /// match, unless something recorded reacted to it.
  bool get isMatch =>
      steps.length == recording.steps.length &&
      steps.every(
        (step) =>
            step.status == ReplayStatus.matched ||
            (_isRefusedByGrant(step.expected) && step.expected.effects.isEmpty),
      );

  List<ReplayedStep> _withStatus(ReplayStatus status) =>
      List.unmodifiable(steps.where((step) => step.status == status));

  @override
  String toString() =>
      'ReplayReport(${steps.length} of ${recording.steps.length} steps, '
      '${divergences.length} diverged, ${skipped.length} skipped)';
}

/// Applies all of [recording] to [controllers] and reports how each step
/// compared. See [KataReplayer], which takes one step at a time.
///
/// ```dart
/// final report = replay(recording, {'board': Arrangement.restore(saved)});
/// expect(report.divergences, isEmpty);
/// ```
ReplayReport replay(
  KataRecording recording,
  Map<String, Interaction<Object?, KataIntent>> controllers, {
  void Function(RecordedStep step)? onHostChange,
}) {
  final replayer = KataReplayer(
    recording,
    controllers,
    onHostChange: onHostChange,
  );
  while (replayer.step() != null) {}
  return replayer.report;
}

/// Replays a [KataRecording] one step at a time.
///
/// Give it fresh controllers of the same kinds, in the state the recorded
/// ones started from and connected to each other in the same way. Only
/// top-level steps are applied. Their recorded effects, such as the command
/// a palette commit runs, must follow by themselves, and one that does not
/// is a divergence. Work an observer starts later, after an `await`, was
/// recorded as a step of its own, so disconnect such observers or it runs
/// twice.
///
/// There are no timers here. To play a demo at its original pace, wait for
/// the time between [next] and the step before it, then call [step].
final class KataReplayer {
  /// Prepares to replay [recording] on [controllers].
  ///
  /// Throws [ArgumentError] if a recorded controller is missing, or if the
  /// recording dropped its oldest steps (see [KataRecording.isComplete]).
  KataReplayer(
    this.recording,
    Map<String, Interaction<Object?, KataIntent>> controllers, {
    this.onHostChange,
  }) : _controllers = {
         for (final name in recording.controllers)
           name:
               controllers[name] ??
               (throw ArgumentError('No controller for "$name"')),
       } {
    if (!recording.isComplete) {
      throw ArgumentError(
        'Cannot replay a recording that dropped its first '
        '${recording.dropped} steps',
      );
    }
  }

  /// The recording being replayed.
  final KataRecording recording;

  /// Repeats a host data change, for example by calling `replaceTiles` with
  /// the data the host saved. The replay then compares the result as usual.
  /// Without it, host changes are [ReplayStatus.skipped].
  final void Function(RecordedStep step)? onHostChange;

  final Map<String, Interaction<Object?, KataIntent>> _controllers;
  final _replayed = <ReplayedStep>[];
  bool _stepping = false;

  /// The step that [step] would replay, or null at the end.
  RecordedStep? get next => _replayed.length < recording.steps.length
      ? recording.steps[_replayed.length]
      : null;

  /// How the steps taken so far compared.
  ReplayReport get report => ReplayReport._(recording, _replayed);

  /// Replays [next] and returns how it compared, or null at the end.
  ///
  /// A divergence does not stop the replay; the caller decides whether to
  /// go on. Calling this while a step is being applied, such as from an
  /// observer of a replayed controller, throws [StateError].
  ReplayedStep? step() {
    if (_stepping) {
      throw StateError('Cannot replay a step from an observer of another');
    }
    final expected = next;
    if (expected == null) {
      return null;
    }

    final perform = _performer(expected);
    final attempts = perform == null
        ? const <RecordedStep>[]
        : _observe(expected, perform);
    final replayed = ReplayedStep._(
      index: _replayed.length,
      expected: expected,
      actual: attempts.firstOrNull,
      status: perform == null
          ? ReplayStatus.skipped
          : attempts.length == 1 && _sameBehavior(expected, attempts.single)
          ? ReplayStatus.matched
          : ReplayStatus.diverged,
    );
    _replayed.add(replayed);
    return replayed;
  }

  /// The call that repeats [step], or null if this replay cannot.
  void Function()? _performer(RecordedStep step) {
    final controller = _controllers[step.controller]!;
    final intent = step.intent;
    if (intent == null) {
      final onHostChange = this.onHostChange;
      return onHostChange == null ? null : () => onHostChange(step);
    }

    if (_isRefusedByGrant(step)) {
      return null;
    }
    if (step.origin == Origin.agent || intent is UpdateMembership) {
      return () => _applyThroughGrant(controller, intent);
    }
    return () => controller.apply(intent, origin: step.origin);
  }

  /// Only a grant may act as an agent, so make one for this intent. The
  /// replay is trusted host code, and the recorded grant already allowed
  /// the step.
  static void _applyThroughGrant(
    Interaction<Object?, KataIntent> controller,
    KataIntent intent,
  ) {
    final intents = {intent.runtimeType};
    // An arrangement change that names its item also drops it.
    final grant = switch (controller) {
      SelectionController() => controller.grant(
        visible: _ids(controller.state.items),
        writable: _ids(controller.state.items),
        intents: intents,
      ),
      PickerController() => controller.grant(
        visible: _ids(controller.state.items),
        writable: _ids(controller.state.items),
        intents: intents,
      ),
      Arrangement() => controller.grant(
        visible: _ids(controller.state.tiles),
        writable: _ids(controller.state.tiles),
        intents: {...intents, Drop},
      ),
      FreeArrangement() => controller.grant(
        visible: _ids(controller.state.items),
        writable: _ids(controller.state.items),
        intents: {...intents, Drop},
      ),
      Level() => controller.grant(
        visible: _ids(controller.state.items),
        writable: _ids(controller.state.items),
        intents: intents,
      ),
      Commands() => controller.grant(allowed: _ids(controller.state.commands)),
      _ => throw ArgumentError.value(
        controller,
        'controllers',
        'Has no grants, so it cannot repeat an agent step',
      ),
    };
    // Not revoked, because that would cancel a grab a later step moves.
    grant.apply(intent, revision: controller.revision);
  }

  static Iterable<String> _ids(Iterable<Item> items) =>
      items.map((item) => item.id);

  /// Runs [perform] and returns the attempts it made, each with the effects
  /// that followed. A step that behaves as recorded makes exactly one.
  List<RecordedStep> _observe(RecordedStep step, void Function() perform) {
    final family = _Family();
    final subscriptions = _listen(
      _controllers,
      (name, event) => family.add(name, event, step.elapsed),
    );
    _stepping = true;
    try {
      perform();
    } finally {
      _stepping = false;
      _cancel(subscriptions);
    }
    return family.steps();
  }

  static bool _sameBehavior(RecordedStep expected, RecordedStep actual) {
    if (expected.controller != actual.controller ||
        expected.intent != actual.intent ||
        expected.result != actual.result ||
        expected.effects.length != actual.effects.length) {
      return false;
    }
    for (final (index, effect) in expected.effects.indexed) {
      if (!_sameBehavior(effect, actual.effects[index])) {
        return false;
      }
    }
    return true;
  }
}
