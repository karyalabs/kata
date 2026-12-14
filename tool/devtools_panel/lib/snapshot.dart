import 'dart:math' show min;

import 'package:material_ui/material_ui.dart';

typedef InspectionEntry = ({
  String action,
  String origin,
  String outcome,
  String detail,
});

String _choice(int? id) => id == null ? 'None' : '#$id';

// Older services send every ID. A summary supplies just the displayed
// prefix and the full count, so both formats can render the same text.
String _choices(List<int> items, {int? total}) {
  const limit = 5;
  final count = total ?? items.length;
  if (total != null && items.length != min(total, limit)) {
    throw const FormatException('Invalid choice count');
  }
  if (items.isEmpty) {
    return 'None';
  }
  final prefix = items.take(limit).map(_choice).join(', ');
  return count <= limit ? prefix : '$prefix +${count - limit}';
}

String _activeChoice(Map<String, dynamic> data) {
  if (data['kind'] == 'grouped') {
    final grouped = data['grouped'] as Map<String, dynamic>;
    final item = grouped['item'] as int?;
    return item == null ? 'None' : '$item of ${grouped['itemCount'] as int}';
  }
  final active = data['active'] as int?;
  final label = _choice(active);
  if (active == null || data['kind'] == 'command') {
    return label;
  }

  // A legacy summary can prove membership, but an absent choice might
  // simply be outside its preview. Full snapshots always have all IDs.
  final preview = data['selected'] as List;
  final total = data['selectedCount'] as int? ?? preview.length;
  final selected = data['activeSelected'] as bool?;
  if (selected == null && total > preview.length && !preview.contains(active)) {
    return label;
  }
  return (selected ?? preview.contains(active))
      ? '$label · selected'
      : '$label · unselected';
}

// Stable choice numbers survive filtering and reordering.
// Only legacy full replies carry enough information to reconstruct it.
int? _row(Map<String, dynamic> data, String field) {
  final id = data[field] as int?;
  if (id == null) {
    return null;
  }
  final position = data['${field}Position'] as int?;
  if (position != null) {
    return position;
  }
  final visible = data['visible'] as List?;
  final index = visible?.indexOf(id) ?? -1;
  return index < 0 ? null : index + 1;
}

String _actionLabel(Map<String, dynamic> action) {
  final name = action['name'] as String;
  final targets = List<int>.from(action['targets'] as List);
  final label = _choices(targets, total: action['targetCount'] as int?);
  return targets.isEmpty ? name : '$name  $label';
}

/// Decode the whole frame before showing it. An incomplete reply is handled
/// by the panel just like a disconnected service.
class Snapshot {
  Snapshot.fromJson(Map<String, dynamic> data)
    : kind = switch (data['kind']) {
        'grouped' => 'Grouped list',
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
      groupCount = data['grouped']?['groupCount'] as int?,
      group = data['grouped']?['group'] as int?,
      active = _activeChoice(data),
      activePosition = _row(data, 'active'),
      anchorPosition = _row(data, 'anchor'),
      anchor = data['kind'] == 'selection'
          ? _choice(data['anchor'] as int?)
          : null,
      selected = _choices(
        List<int>.from(data['selected'] as List),
        total: data['selectedCount'] as int?,
      ),
      visible =
          data['visibleCount'] as int? ?? (data['visible'] as List).length,
      open = data['open'] as bool?,
      actions = [
        for (final action
            in (data['actions'] as List).cast<Map<String, dynamic>>())
          _actionLabel(action),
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
  final int? groupCount;
  final int? group;
  final String active;
  final int? activePosition;
  final int? anchorPosition;
  final String? anchor;
  final String selected;
  final int visible;
  final bool? open;
  final List<String> actions;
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
      if (snapshot.groupCount case final count?)
        count == 1 ? '1 group' : '$count groups'
      else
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
              for (final (label, value, position) in [
                ('Keyboard focus', snapshot.focus, null),
                if (snapshot.groupCount != null)
                  ('Active group', snapshot.group?.toString() ?? 'None', null),
                ('Active choice', snapshot.active, snapshot.activePosition),
                if (snapshot.anchor case final anchor?)
                  ('Range anchor', anchor, snapshot.anchorPosition),
                if (snapshot.groupCount == null)
                  ('Selected', snapshot.selected, null),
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
                    if (position != null)
                      Text(
                        'Row $position of ${snapshot.visible}',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
            ],
          ),
        ),
        if (snapshot.groupCount != null && snapshot.actions.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 20),
            child: Text('No enabled choices.'),
          )
        else ...[
          const SizedBox(height: 20),
          Text('Available actions', style: title),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [for (final action in snapshot.actions) Text(action)],
          ),
        ],
        if (snapshot.groupCount == null) ...[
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
