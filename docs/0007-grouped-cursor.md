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

cursor.moveItem(1);
cursor.moveGroup(1);
cursor.moveGroup(-1);
assert(cursor.active == (groupId: 'draft', itemId: 'tests'));
cursor.dispose();
~~~

An empty or fully disabled group stays in the layout and is skipped on
entry. If none are eligible, `active` is null. Group IDs must be unique.
Choice IDs are scoped to each group. Moving a task between groups changes
its location. Use `highlight` after `replaceGroups` to follow a moved task.

Replacing a group retains the remembered ID when eligible. Otherwise
Kata tries the next survivor in the old order, then a previous survivor,
then the first available choice. Removing or emptying a group forgets
its choice. A new group with the same ID starts fresh.

Read `active` synchronously when activating. The `changes` stream lets a
binding schedule rendering and observers cannot write during delivery.
The host owns platform focus, scrolling, and the action itself. All choice
data must be available in memory. The cursor has no knowledge of mounted
widgets, geometry, operations on the selected entity or data fetching.
