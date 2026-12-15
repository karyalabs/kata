import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/identity.dart';
import 'package:kata_lab/lab_button.dart';

const _stages = ['Backlog', 'In progress', 'Review', 'Done'];
const _tints = [
  Color(0xffbfc5ee),
  Color(0xffffc17c),
  Color(0xffedb0da),
  Color(0xff96dcbf),
];

ChoiceGroup _column(int index, List<String> titles) {
  return ChoiceGroup(
    id: '$index',
    label: _stages[index],
    items: [
      for (final (number, title) in titles.indexed)
        Choice('K-${100 + index * 10 + number}', title),
    ],
  );
}

/// The board owns task changes. Kata owns both axes and focus memory.
class TaskBoard extends StatefulWidget {
  const TaskBoard({super.key});

  @override
  State<TaskBoard> createState() => _TaskBoardState();
}

class _TaskBoardState extends State<TaskBoard> {
  final _cursor = GroupedCursor([
    _column(0, [
      'Draft release notes',
      'Add keyboard shortcuts',
      'Review error messages',
      'Check contrast',
      'Polish empty states',
      'Test large text',
    ]),
    _column(1, ['Document the API', 'Build the inspector', 'Test focus order']),
    _column(2, ['Update examples', 'Review translations']),
    _column(3, ['Choose typefaces', 'Publish the roadmap']),
  ]);

  String _status =
      'Enter or tap to advance a task. Done tasks return to Backlog.';

  @override
  void dispose() {
    _cursor.dispose();
    super.dispose();
  }

  int _nextStage(int index) => (index + 1) % _stages.length;

  void _advance(GroupedLocation location) {
    final groups = _cursor.groups;
    final from = _cursor.indexOf(location.groupId)!;
    final to = _nextStage(from);
    final task = groups[from].items[groups[from].indexOf(location.itemId)!];
    final updated = [...groups];
    for (final index in [from, to]) {
      final group = groups[index];
      updated[index] = ChoiceGroup(
        id: group.id,
        label: group.label,
        items: [
          if (index == to) task,
          for (final item in group.items)
            if (item.id != task.id) item,
        ],
      );
    }
    _cursor.replaceGroups(
      updated,
      active: (groupId: groups[to].id, itemId: task.id),
    );
    setState(() => _status = '${task.label} moved to ${groups[to].label}.');
  }

  Widget _buildColumn(BuildContext context, ChoiceGroup group, Widget items) {
    final count = group.items.length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            header: true,
            excludeSemantics: true,
            label: "${group.label}, $count ${count == 1 ? 'task' : 'tasks'}",
            child: Container(
              padding: const EdgeInsets.all(12),
              color: _tints[int.parse(group.id)],
              child: Text(
                '${group.label}   $count',
                style: const TextStyle(color: Color(0xff171717)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          Expanded(child: items),
        ],
      ),
    );
  }

  Widget _buildBoard(Palette colors, double scale) {
    return LayoutBuilder(
      builder: (_, box) {
        final width = math.min(
          box.maxWidth,
          math.max(270.0 * scale, box.maxWidth / 4),
        );
        return KataGroupedList(
          cursor: _cursor,
          autofocus: true,
          groupAxis: Axis.horizontal,
          pageAxis: Axis.vertical,
          groupExtent: width,
          itemExtent: 110 * scale,
          onActivate: _advance,
          groupBuilder: _buildColumn,
          itemHint: (_, group, _) =>
              'Move to ${_stages[_nextStage(int.parse(group.id))]}.',
          itemBuilder: (_, group, item, {required active}) =>
              _TaskCard(colors: colors, task: item, active: active),
        );
      },
    );
  }

  Widget _content(BuildContext context, Palette colors, double scale) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                header: true,
                child: Text(
                  'Task board',
                  style: heading(32),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            Semantics(
              container: true,
              child: LabButton(
                colors: colors,
                label: 'Back to lab',
                onTap: () => Navigator.maybePop(context),
                child: const Text('Back'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(_status, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(height: 24),
        Expanded(child: _buildBoard(colors, scale)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Palette(
      MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    );
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: ColoredBox(
        color: colors.paper,
        child: SafeArea(
          minimum: const EdgeInsets.all(16),
          child: DefaultTextStyle(
            style: TextStyle(
              fontFamily: 'Geist',
              fontSize: 16,
              color: colors.ink,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: _content(context, colors, scale),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({
    required this.colors,
    required this.task,
    required this.active,
  });

  final Palette colors;
  final Choice task;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(
          color: active ? colors.action : colors.rule,
          width: active ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            task.id,
            style: TextStyle(
              color: active ? colors.action : colors.muted,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Text(
              task.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
