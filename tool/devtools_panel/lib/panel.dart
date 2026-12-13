import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'snapshot.dart';

typedef Request = Future<Map<String, dynamic>> Function(Map<String, String>);

class PanelMessage implements Exception {
  const PanelMessage(this.text);
  final String text;
}

/// Pull the target list and only the selected snapshot. Keep the session
/// with the choice so a new inspector cannot silently inherit the selection.
class InspectionPanel extends StatefulWidget {
  const InspectionPanel({super.key, required this.request});

  final Request request;

  @override
  State<InspectionPanel> createState() => _InspectionPanelState();
}

class _InspectionPanelState extends State<InspectionPanel> {
  Timer? _timer;
  bool _busy = false;
  bool _refreshQueued = false;
  bool _supportsFocus = false;
  int? _focused;
  int? _pinned;
  int? _session;
  List<int> _targets = const [];
  int? _selected;
  Snapshot? _snapshot;
  String? _message;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_busy) {
        unawaited(_refresh());
      }
    });
    _refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(Map<String, String> params) async {
    final result = await widget
        .request(params)
        .timeout(const Duration(seconds: 4));
    if (result['type'] != 'KataInspection' || result['version'] != 1) {
      throw const PanelMessage('Unsupported Kata inspection protocol.');
    }
    return result;
  }

  void _select(int? pin) {
    setState(() => _pinned = pin);
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (_busy) {
      _refreshQueued = true;
      return;
    }
    _busy = true;
    try {
      final list = await _request(const {});
      if (!mounted) {
        return;
      }
      final session = list['session'] as int?;
      final targets = List<int>.from(list['targets'] as List);
      final sameSession = session == _session;
      final hint = list['focusedTarget'];
      final focused = hint is int && targets.contains(hint) ? hint : null;
      final requestedPin = _pinned;
      final pin = sameSession && targets.contains(requestedPin)
          ? requestedPin
          : null;
      final previous = sameSession && targets.contains(_selected)
          ? _selected
          : null;
      final id = pin ?? focused ?? previous ?? targets.firstOrNull;
      Snapshot? snapshot;
      if (session != null && id != null) {
        final result = await _request({
          'session': '$session',
          'target': '$id',
          if (list['supportsSummary'] == true) 'summary': 'true',
        });
        if (!mounted) {
          return;
        }
        if (result['snapshot'] case final Map<String, dynamic> data) {
          snapshot = Snapshot.fromJson(data);
        }
      }
      // A click during the snapshot request wins over its stale reply.
      // Numeric IDs only identify a view within the same session.
      if (sameSession && requestedPin != _pinned) {
        return;
      }
      _pinned = pin;
      _supportsFocus = list.containsKey('focusedTarget');
      _focused = focused;
      _session = session;
      _targets = targets;
      _selected = id;
      _snapshot = snapshot;
      _message = switch (session) {
        null =>
          'No inspector attached. Call exposeInspection in your debug app.',
        _ when targets.isEmpty =>
          'No live targets. Watch a list, grouped cursor or picker.',
        _ when snapshot == null => 'Target detached. Refresh the target list.',
        _ => null,
      };
    } catch (error) {
      // Never expose VM errors, connection strings or host exceptions.
      _message = error is PanelMessage
          ? error.text
          : 'Inspection unavailable. Check that the app exposes ext.kata.inspect.';
      _snapshot = null;
      _targets = const [];
      _selected = null;
      _session = null;
      _pinned = null;
      _focused = null;
      _supportsFocus = false;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_refreshQueued) {
          _refreshQueued = false;
          unawaited(_refresh());
        }
      }
    }
  }

  void _toggle() {
    setState(() {
      if (_timer == null) {
        _start();
      } else {
        _timer!.cancel();
        _timer = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snapshot = _snapshot;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text(
              'Interactions',
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  onPressed: _toggle,
                  icon: Icon(_timer == null ? Icons.play_arrow : Icons.pause),
                  label: Text(_timer == null ? 'Resume' : 'Pause'),
                ),
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ],
        ),
        const Divider(),
        if (_targets.isNotEmpty)
          Wrap(
            spacing: 8,
            children: [
              if (_supportsFocus)
                FilterChip(
                  label: const Text('Follow focus'),
                  selected: _pinned == null,
                  onSelected: (follow) => _select(follow ? null : _selected),
                ),
              for (final id in _targets)
                ChoiceChip(
                  showCheckmark: !_supportsFocus,
                  avatar: id == _focused
                      ? const Icon(
                          Icons.keyboard,
                          semanticLabel: 'Keyboard focus',
                        )
                      : null,
                  label: Text('Target $id'),
                  selected: id == _selected,
                  onSelected: (_) => _select(id),
                ),
            ],
          ),
        const SizedBox(height: 16),
        if (snapshot != null)
          SnapshotView(snapshot: snapshot)
        else
          Text(_message ?? 'Reading targets…'),
      ],
    );
  }
}
