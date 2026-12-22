part of '../kata.dart';

/// Picks up one item, so later intents change its proposal instead of the
/// committed state. Shared by [Arrangement], [FreeArrangement] and [Level].
///
/// A person always wins over an agent. Any grab takes over from an agent's
/// grab, from where the agent had moved the item, and an agent can never
/// change, drop or cancel what a person holds. Closing an agent's [Grant]
/// cancels its grab.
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

  // An agent may never come back to let go, so its grab blocks nobody.
  final free = holder == Origin.agent && held != item.id;
  if (held == null || free || _takesOver(holder, origin)) {
    return null;
  }
  final ownGrab = (holder == Origin.agent) == (origin == Origin.agent);
  return held == item.id && ownGrab ? ResultCode.unchanged : ResultCode.denied;
}

/// Whether [origin] is an agent reaching for what a person holds.
bool _heldByPerson(Origin? holder, Origin origin) =>
    origin == Origin.agent && holder != null && holder != Origin.agent;

/// Whether [origin] is a person reaching for what an agent holds.
bool _takesOver(Origin? holder, Origin origin) =>
    holder == Origin.agent && origin != Origin.agent;
