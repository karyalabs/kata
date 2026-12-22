import 'package:kata/agent.dart';
import 'package:kata/kata.dart';

/// One project as the agent sees it, read from the session's JSON.
typedef AgentRow = ({String id, String label, bool selected, bool writable});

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

  late AgentSession _session = _connect();
  int _generation = 1;

  // The queued intent, with the session and revision it was decided on.
  ({KataIntent intent, String session, int revision})? _pending;
  ResultCode? _lastResult;

  AgentSession _connect() => AgentSession(
    grants: {
      'projects': controller.grant(
        visible: ['orbit', 'mesa'],
        writable: ['orbit'],
        intents: {Select, Deselect},
      ),
    },
  );

  final _history = <SelectionTransition>[];

  // All the agent knows comes from this description.
  JsonMap get _description {
    final body = _session.describe()['body']! as JsonMap;
    return (body['grants']! as JsonMap)['projects']! as JsonMap;
  }

  /// Public example data comes from the authorized projection alone.
  List<AgentRow> get agentView {
    final description = _description;
    final writable = description['writable']! as List<Object?>;
    final items = (description['state']! as JsonMap)['items']! as List<Object?>;
    return [
      for (final item in items.whereType<JsonMap>())
        (
          id: item['id']! as String,
          label: item['label']! as String,
          selected: item['selected'] == true,
          writable: writable.contains(item['id']),
        ),
    ];
  }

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

  String get requestLabel => switch (_pending?.intent) {
    null => 'Queue Orbit request',
    Select() => 'Apply · select Orbit',
    _ => 'Apply · deselect Orbit',
  };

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
      _lastResult = _session
          .applyIntent(
            queued.intent,
            session: queued.session,
            grant: 'projects',
            revision: queued.revision,
          )
          .code;
      return;
    }

    final orbit = agentView.singleWhere((item) => item.id == 'orbit');
    _pending = (
      intent: orbit.selected ? const Deselect('orbit') : const Select('orbit'),
      session: _session.id,
      revision: _description['revision']! as int,
    );
    _lastResult = null;
  }

  void dispose() {
    _session.revoke();
    controller.dispose();
  }
}

/// Both hosts present the same permissions and membership.
extension AgentRowText on AgentRow {
  String get description {
    final membership = selected ? 'Selected' : 'Unselected';
    final permission = switch ((writable, selected)) {
      (false, _) => 'read only',
      (true, false) => 'can select',
      (true, true) => 'can deselect',
    };
    return '$membership · $permission';
  }
}
