part of '../kata.dart';

/// Picks up one item, so later intents change its proposal instead of the
/// committed state. Shared by [Arrangement], [FreeArrangement] and [Level].
///
/// A person always wins over an agent: a grab with any origin but
/// [Origin.agent] takes over from an agent's grab, and an agent can never
/// change, drop or cancel what a person holds.
final class Grab extends ArrangementIntent
    implements FreeArrangementIntent, LevelIntent {
  const Grab(this.id);

  final String id;

  @override
  String get type => 'arrangement.grab';

  @override
  JsonMap get _fields => {'id': id};
}

/// Commits the grabbed item's proposal and releases it.
final class Drop extends ArrangementIntent
    implements FreeArrangementIntent, LevelIntent {
  const Drop();

  @override
  String get type => 'arrangement.drop';
}

/// Releases the grabbed item and keeps the committed state.
final class Cancel extends ArrangementIntent
    implements FreeArrangementIntent, LevelIntent {
  const Cancel();

  @override
  String get type => 'arrangement.cancel';
}

/// Why [item] cannot be grabbed now, or null if it can. [held] is the ID
/// grabbed at the moment and [holder] who grabbed it.
ResultCode? _grabRefusal(
  Item? item, {
  required String? held,
  required Origin? holder,
  required Origin origin,
}) {
  if (item == null) {
    return ResultCode.unknown;
  }
  if (!item.enabled) {
    return ResultCode.disabled;
  }

  final takesOver = holder == Origin.agent && origin != Origin.agent;
  if (held == null || takesOver) {
    return null;
  }
  final ownGrab = (holder == Origin.agent) == (origin == Origin.agent);
  return held == item.id && ownGrab ? ResultCode.unchanged : ResultCode.denied;
}

/// Whether [origin] is an agent reaching for what a person holds.
bool _heldByPerson(Origin? holder, Origin origin) =>
    origin == Origin.agent && holder != null && holder != Origin.agent;
