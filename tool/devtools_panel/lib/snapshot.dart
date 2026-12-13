import 'package:material_ui/material_ui.dart';

typedef InspectionEntry = ({
  String action,
  String origin,
  String outcome,
  String detail,
});

String _choice(int? id) => id == null ? 'None' : '#$id';

String _choices(List<int> items) {
  if (items.isEmpty) {
    return 'None';
  }
  final prefix = items.take(5).map(_choice).join(', ');
  return items.length <= 5 ? prefix : '$prefix +${items.length - 5}';
}

/// Decode the whole frame before showing it. An incomplete reply is handled
/// by the panel just like a disconnected service.
class Snapshot {
  Snapshot.fromJson(Map<String, dynamic> data)
    : kind = switch (data['kind']) {
        'selection' => 'Selection',
        'single' => 'Single picker',
        'multiple' => 'Multi-select picker',
        'command' => 'Command palette',
        _ => 'Interaction',
      },
      revision = data['revision'] as int,
      focus = switch (data['hasFocus']) {
        true => 'Inside',
        false => 'Outside',
        _ => 'Unknown',
      },
      active = _choice(data['active'] as int?),
      selected = _choices(List<int>.from(data['selected'] as List)),
      visible = (data['visible'] as List).length,
      open = data['open'] as bool?,
      actions = [
        for (final action
            in (data['actions'] as List).cast<Map<String, dynamic>>())
          (
            name: action['name'] as String,
            targets: List<int>.from(action['targets'] as List),
          ),
      ],
      history = [
        for (final event
            in (data['history'] as List).reversed.cast<Map<String, dynamic>>())
          (
            action: event['action'] as String,
            origin: event['origin'] as String,
            outcome: event['outcome'] as String,
            detail: [
              if (event['target'] != null) _choice(event['target'] as int),
              "r${event['before']} → r${event['after']}",
            ].join('   ·   '),
          ),
      ];

  final String kind;
  final int revision;
  final String focus;
  final String active;
  final String selected;
  final int visible;
  final bool? open;
  final List<({String name, List<int> targets})> actions;
  final List<InspectionEntry> history;
}

class SnapshotView extends StatelessWidget {
  const SnapshotView({super.key, required this.snapshot});

  final Snapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = theme.textTheme.titleMedium?.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w600,
    );
    final status = [
      'Revision ${snapshot.revision}',
      if (snapshot.open != null) snapshot.open! ? 'Open' : 'Closed',
      '${snapshot.visible} visible',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          snapshot.kind,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(status.join('   ·   '), style: theme.textTheme.bodyMedium),
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: 0.07),
            border: Border.all(color: colors.primary.withValues(alpha: 0.18)),
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 40,
            runSpacing: 12,
            children: [
              for (final (label, value) in [
                ('Keyboard focus', snapshot.focus),
                ('Active choice', snapshot.active),
                ('Selected', snapshot.selected),
              ])
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.labelMedium),
                    const SizedBox(height: 4),
                    Text(
                      value,
                      style: title?.copyWith(
                        color: colors.primary,
                        fontSize: 18,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text('Available actions', style: title),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            for (final action in snapshot.actions)
              Text(
                action.targets.isEmpty
                    ? action.name
                    : '${action.name}  ${_choices(action.targets)}',
              ),
          ],
        ),
        const SizedBox(height: 24),
        Text('Recent activity', style: title),
        if (snapshot.history.isEmpty)
          const Text('No recorded events.')
        else ...[
          const SizedBox(height: 12),
          if (MediaQuery.sizeOf(context).width >= 560) const _Activity(),
        ],
        for (final event in snapshot.history) ...[
          const Divider(height: 20),
          _Activity(event: event),
        ],
      ],
    );
  }
}

class _Activity extends StatelessWidget {
  const _Activity({this.event});

  final InspectionEntry? event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final entry = event;
    final style = entry == null
        ? theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant)
        : theme.textTheme.bodyMedium;
    final outcomeColor = switch (entry?.outcome) {
      'changed' => colors.primary,
      null || 'unchanged' => colors.onSurfaceVariant,
      _ => colors.error,
    };
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 6,
      children: [
        SizedBox(
          width: 100,
          child: Text(entry?.action ?? 'Action', style: style),
        ),
        SizedBox(
          width: 112,
          child: Text(entry?.origin ?? 'Origin', style: style),
        ),
        SizedBox(
          width: 150,
          child: Text(entry?.detail ?? 'Choice / revision', style: style),
        ),
        SizedBox(
          width: 90,
          child: Text(
            entry?.outcome ?? 'Outcome',
            style: style?.copyWith(color: outcomeColor),
          ),
        ),
      ],
    );
  }
}
