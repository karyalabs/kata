part of '../kata.dart';

/// A request to change a [SelectionController].
///
/// Absolute intents ([Select], [Deselect], [SetSelection]) are safe to
/// retry. [Toggle] is relative and reserved for local callers.
sealed class SelectionIntent extends KataIntent {
  const SelectionIntent();
}

/// An intent that names one choice.
sealed class TargetedSelectionIntent extends SelectionIntent {
  const TargetedSelectionIntent(this.id);

  final String id;

  @override
  JsonMap get _fields => {'id': id};
}

/// Move the active row to [id] without changing membership.
final class Highlight extends TargetedSelectionIntent {
  const Highlight(super.id);

  @override
  String get type => 'selection.highlight';
}

/// Add [id] without moving the active row or range anchor.
final class Select extends TargetedSelectionIntent {
  const Select(super.id);

  @override
  String get type => 'selection.select';
}

/// Remove [id] without moving the active row or range anchor.
final class Deselect extends TargetedSelectionIntent {
  const Deselect(super.id);

  @override
  String get type => 'selection.deselect';
}

/// Flip membership of [id], make it active and start a new range there.
final class Toggle extends TargetedSelectionIntent {
  const Toggle(super.id);

  @override
  String get type => 'selection.toggle';
}

/// Select the enabled range from the anchor to [id] and make it active.
/// Without an anchor, the range starts at the active row.
final class Extend extends TargetedSelectionIntent {
  const Extend(super.id);

  @override
  String get type => 'selection.extend';
}

/// Move the active row by [by] enabled rows, stopping at either end.
///
/// Shared with [PickerController], which moves within the filtered list and
/// rejects [extend] as [ResultCode.invalid].
///
/// With [countDisabled], disabled rows count toward the distance, and a
/// disabled destination continues in the same direction to an enabled row.
/// With [extend], the move also extends the range as [Extend] does.
final class MoveActive extends SelectionIntent
    implements PickerIntent, GroupedIntent {
  const MoveActive({
    required this.by,
    this.extend = false,
    this.countDisabled = false,
  });

  final int by;
  final bool extend;
  final bool countDisabled;

  @override
  String get type => 'selection.move';

  @override
  JsonMap get _fields => {
    'by': by,
    if (extend) 'extend': true,
    if (countDisabled) 'countDisabled': true,
  };
}

/// Clear membership and the range anchor. Keep the active row.
final class ClearSelection extends SelectionIntent {
  const ClearSelection();

  @override
  String get type => 'selection.clear';
}

/// Select every enabled choice. Keep the active row and clear the anchor.
final class SelectAll extends SelectionIntent {
  const SelectAll();

  @override
  String get type => 'selection.select_all';
}

/// Replace membership in one transition without moving the active row.
///
/// Duplicate IDs collapse. Unknown or disabled IDs reject the whole write.
/// A changed value resets the range anchor. Replaying the same membership
/// in any order preserves an in-progress range.
final class SetSelection extends SelectionIntent implements PickerIntent {
  SetSelection(Iterable<String> ids) : ids = Set.unmodifiable(ids);

  final Set<String> ids;

  @override
  String get type => 'selection.set';

  @override
  JsonMap get _fields => {'ids': ids.toList()};
}

/// Set several memberships at once, leaving other rows, the active row and
/// the range anchor alone. Scoped ports issue this for agents.
final class UpdateMembership extends SelectionIntent {
  UpdateMembership(Map<String, bool> values)
    : values = Map.unmodifiable(values);

  final Map<String, bool> values;

  @override
  String get type => 'selection.update';

  @override
  JsonMap get _fields => {'values': values};
}

const _selectionIntentTypes = <Type, String>{
  Highlight: 'selection.highlight',
  Select: 'selection.select',
  Deselect: 'selection.deselect',
  Toggle: 'selection.toggle',
  Extend: 'selection.extend',
  MoveActive: 'selection.move',
  ClearSelection: 'selection.clear',
  SelectAll: 'selection.select_all',
  SetSelection: 'selection.set',
  UpdateMembership: 'selection.update',
};

final _selectionIntentDecoders = <String, _IntentDecoder>{
  'selection.highlight': (body) => body.done(Highlight(body.id())),
  'selection.select': (body) => body.done(Select(body.id())),
  'selection.deselect': (body) => body.done(Deselect(body.id())),
  'selection.toggle': (body) => body.done(Toggle(body.id())),
  'selection.extend': (body) => body.done(Extend(body.id())),
  'selection.move': (body) => body.done(
    MoveActive(
      by: body.integer('by'),
      extend: body.flag('extend'),
      countDisabled: body.flag('countDisabled'),
    ),
  ),
  'selection.clear': (body) => body.done(const ClearSelection()),
  'selection.select_all': (body) => body.done(const SelectAll()),
  'selection.set': (body) => body.done(SetSelection(body.ids('ids'))),
  'selection.update': (body) =>
      body.done(UpdateMembership(body.flags('values'))),
};
