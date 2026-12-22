// The lab still demonstrates the v1 selection session protocol until it
// moves to AgentSession.
// ignore_for_file: deprecated_member_use

import 'package:kata/agent.dart';
import 'package:kata/kata.dart';

/// Both views run the same local simulation. Only the host sees raw events.
final class SelectionLab {
  SelectionLab() {
    controller.transitions.listen((event) {
      _history.insert(0, event);
      if (_history.length > 4) {
        _history.removeLast();
      }
    });
  }

  final controller = SelectionController(const [
    Choice('atlas', 'Atlas'),
    Choice('orbit', 'Orbit'),
    Choice('lumen', 'Lumen', enabled: false),
    Choice('mesa', 'Mesa'),
    Choice('nova', 'Nova'),
  ]);

  late SelectionSession _session = _connect();
  int _generation = 1;
  SelectionRequest? _pending;
  ResultCode? _lastResult;

  SelectionSession _connect() => SelectionSession(
    controller,
    visible: ['orbit', 'mesa'],
    writable: ['orbit'],
  );

  final _history = <SelectionTransition>[];

  /// Public example data comes from the authorized projection alone.
  SelectionSnapshot get agentView => _session.snapshot();

  String get agentLabel => 'Agent view · session $_generation';

  /// Leave any queued message intact so its old session can be tested.
  void replaceSession() {
    _session.revoke();
    _session = _connect();
    _generation++;
    _lastResult = null;
  }

  Iterable<SelectionTransition> get history => _history;

  /// Clear the visible event log without resetting selection or permissions.
  void clearHistory() => _history.clear();

  String get requestLabel {
    final queued = _pending;
    if (queued == null) {
      return 'Queue Orbit request';
    }
    return queued.selected ? 'Apply · select Orbit' : 'Apply · deselect Orbit';
  }

  String get status {
    final queued = _pending;
    if (queued != null) {
      return 'Queued at revision ${queued.revision}. '
          'Change a row before applying to test a stale request.';
    }
    return switch (_lastResult) {
      ResultCode.stale =>
        'Rejected. The list changed after the snapshot. Queue a new request.',
      ResultCode.wrongSession =>
        'Rejected. This request belongs to a previous session.',
      ResultCode.changed => 'Applied. The list cursor stayed in place.',
      null => 'Queue a request, then change a row or start a new session.',
      final result => 'Request result · ${result.code}',
    };
  }

  /// The second press submits the original revision, even after a user edit.
  void request() {
    final queued = _pending;
    if (queued != null) {
      _pending = null;
      _lastResult = _session.apply(queued.toJson());
      return;
    }

    final orbit = agentView.items.singleWhere((item) => item.id == 'orbit');
    _pending = orbit.request!;
    _lastResult = null;
  }

  void dispose() {
    _session.revoke();
    controller.dispose();
  }
}

/// Both hosts present the same permissions and membership.
extension AgentRow on SelectionOffer {
  String get description {
    final membership = selected ? 'Selected' : 'Unselected';
    final permission = switch (request?.selected) {
      true => 'can select',
      false => 'can deselect',
      null => 'read only',
    };
    return '$membership · $permission';
  }
}
