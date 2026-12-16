# RFC 0007 · Grouped navigation

**Experimental** · [Tracking issue](https://github.com/karyalabs/kata/issues/57)

On a task board, moving to Review and back should return to the same task in
Drafts. A document browser can apply the same rule to folders and files.
The binding decides which arrow means “next group”. The Dart cursor needs
only the order of groups and the choices inside each one.

~~~dart
final cursor = GroupedCursor([
  ChoiceGroup(id: 'draft', label: 'Drafts', items: const [
    Choice('notes', 'Publish notes'),
    Choice('tests', 'Add tests'),
  ]),
  ChoiceGroup(id: 'review', label: 'Review', items: const [
    Choice('docs', 'Check examples'),
  ]),
]);

cursor.apply(const MoveActive(by: 1));
cursor.apply(const MoveGroup(by: 1));
cursor.apply(const MoveGroup(by: -1));
assert(cursor.active == (groupId: 'draft', itemId: 'tests'));
cursor.dispose();
~~~

An empty or fully disabled group stays in the layout and is skipped on
entry. If none are eligible, `active` is null. Group IDs must be unique.
Choice IDs are scoped to each group. Moving a task between groups changes
its location. To follow a task into another group, name its new location
when replacing the groups.

~~~dart
cursor.replaceGroups(
  updatedColumns,
  active: (groupId: 'review', itemId: 'tests'),
);
~~~

Observers see the new groups and active task in one revision. The cursor
also remembers that task for the next visit to Review. An unknown group,
missing item or disabled task throws `ArgumentError` before the change
takes effect. Omit `active` for the usual restoration behavior.

Replacing a group retains the remembered ID when eligible. Otherwise
Kata tries the next survivor in the old order, then a previous survivor,
then the first available choice. Removing or emptying a group forgets
its choice. A new group with the same ID starts fresh.

Read `active` synchronously when activating. The `changes` stream lets a
binding schedule rendering and observers cannot write during delivery.
The host owns platform focus, scrolling, and the action itself. All choice
data must be available in memory. The cursor has no knowledge of mounted
widgets, geometry, operations on the selected entity or data fetching.

## Paging within one group

When three cards fit in a column, apply
`MoveActive(by: 3, countDisabled: true)` to page forward or `by: -3` to page
back. Disabled cards take up space. If the
destination is disabled, the cursor continues in the same direction up to
the last eligible card in that direction. Paging stays in the column and
remembers the resulting card. Without `countDisabled`, `MoveActive` steps between enabled cards.

## Keyboard navigation in Flutter

`KataGroupedList` uses one Tab stop. On a board, Left and Right switch
columns and Up and Down move through tasks. With vertically stacked rows,
Up and Down switch rows. Horizontal arrows respect the text direction.

By default, Page Down moves by the whole groups that fit along the group
axis, with a minimum of one. Page Up goes back. On a right-to-left board,
Page Down advances toward the left. The cursor restores the remembered
choice in the destination group, even if its cards are offscreen.

Use `MoveGroup(by: delta, countEmpty: true)` for this layout distance. Empty and disabled
groups occupy space. If a page lands on one, continue in the same direction
to an available group, stopping at the outermost available group.
Arrow navigation uses `MoveGroup(by: delta)` to count only available groups.

To page within the active group, set `pageAxis` perpendicular to `groupAxis`.
The [task board](../example/lib/task_board.dart) sets `groupAxis: Axis.horizontal`
and `pageAxis: Axis.vertical`. Left and Right change columns. Page Down
moves through tasks by the number of whole cards that fit below the heading,
with a minimum of one. Page Up moves backward. If an arrow enters an
offscreen column and a page key follows before layout, the previous column’s
page size applies until the new column mounts.

Home and End move to the first and last enabled choice in the current
group, in reading order. Returning to the group restores that choice.
An arrow followed by End uses the new group even when Flutter has yet to
draw it.

Enter, keypad Enter, Space and Select activate once per press. If manual
scrolling has hidden the active choice, activation reveals it again while
the list retains focus. Modified shortcuts remain available to the host.

## Pointer and accessibility actions in Flutter

An accessibility request for input focus moves the cursor and reveals the
card without invoking `onActivate`. The entire list still has one Tab stop.
Following Flutter’s `Focus` behavior, the focus action is omitted on iOS.
Disabled cards offer neither focus nor activation.

Use `itemHint` to describe the result of activating an enabled card in the
host’s language. The binding already labels the card with its group and
choice. In the [task board](../example/lib/task_board.dart), the hint
names the destination column. The column heading includes its task count.

A press on one task must never open another task that reused its IDs.
Replacing a `ChoiceGroup` or swapping the cursor cancels pending taps and
retires the old accessibility nodes for those cards. Flutter remounts the
affected card content. Reuse unchanged group instances across refreshes
to preserve their mounted cards and accessibility nodes.
