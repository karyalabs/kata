import 'package:kata/kata.dart';

/// Both views run the same local simulation. Only the host sees raw events.
final class SelectionLab {
  SelectionLab() {
    controller.events.listen((event) {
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

  late final _port = SelectionPort(
    controller,
    visible: ['orbit', 'mesa'],
    writable: ['orbit'],
  );

  final _history = <Transition>[];
  ({int revision, bool selected})? _pending;

  Iterable<Transition> get history => _history;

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
    if (_history.firstOrNull?.outcome == Outcome.stale) {
      return 'Rejected. Your selection changed after the snapshot. '
          'Queue a new request to retry.';
    }
    return 'The agent can edit Orbit and read Mesa. Other projects are hidden.';
  }

  /// The second press submits the original revision, even after a user edit.
  void request() {
    final queued = _pending;
    if (queued != null) {
      _pending = null;
      _port.setSelected(
        'orbit',
        selected: queued.selected,
        revision: queued.revision,
      );
      return;
    }

    final snapshot = _port.snapshot();
    final items = snapshot['items']! as List<Object?>;
    final orbit = items.cast<Map<String, Object>>().singleWhere(
      (item) => item['id'] == 'orbit',
    );
    _pending = (
      revision: snapshot['revision']! as int,
      selected: orbit['selected'] == false,
    );
  }

  void dispose() {
    _port.revoke();
    controller.dispose();
  }
}
