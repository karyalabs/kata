# RFC 0005 · Ordered focus regions

**Experimental** · [Tracking issue](https://github.com/karyalabs/kata/issues/43)

A shelf can remember a title without knowing which shelf comes next. The
region handles movement between shelves. Flutter owns physical focus and
route history. The app supplies the layout, content and activation behavior.

## Compose a region

This example accepts ordinary focusable Flutter widgets. A horizontal
`KataList` also works as the child of any group.

```dart
import 'package:flutter/widgets.dart';
import 'package:kata_flutter/kata_flutter.dart';

Widget catalog({
  required Widget recent,
  required Widget? saved,
  required Widget films,
}) {
  return KataFocusRegion(
    autofocus: true,
    groups: [
      KataFocusGroup(id: 'recent', child: recent),
      if (saved != null) KataFocusGroup(id: 'saved', child: saved),
      KataFocusGroup(id: 'films', child: films),
    ],
    builder: (_, groups) => Column(children: groups),
  );
}
```

Use stable IDs independent of position and translated labels. Place each
supplied widget once and keep it mounted. Use `enabled: false` to keep an
unavailable group visible. The region excludes its descendants from focus.

## Nested regions on the same axis

A delivery form can treat the address as one group while its inner region
moves through Street and City. Set `bubbleAtEdge: true` on the inner region
to let the same Down key continue to the next group after City. Up from
the next group returns to City. The outer region remembers the last field
that actually received focus.

```dart
KataFocusGroup address(Widget street, Widget city) {
  return KataFocusGroup(
    id: 'address',
    child: KataFocusRegion(
      bubbleAtEdge: true,
      groups: [
        KataFocusGroup(id: 'street', child: street),
        KataFocusGroup(id: 'city', child: city),
      ],
      builder: (_, fields) => Column(children: fields),
    ),
  );
}
```

Both ordered and spatial regions hold arrows at their edges by default.
When bubbling is enabled, a successful local move still consumes the key,
including a wrap to a different stop. A single eligible stop can yield
to an ancestor. Flutter delivers the original event, so an ancestor can
use its own axis, reading direction or shortcut. Keep the outermost region
at the default if focus should stop there.

## When a field becomes unavailable

Both ordered and spatial regions skip fields under Flutter's `Offstage`
when choosing an entry. If a region rebuild removes, disables or hides the
focused field, the region prefers an eligible sibling in the same group.
If no field in the group remains eligible, it restores a neighboring group.
A newer host focus request takes precedence when a field goes offstage.
If every field is hidden, the region releases focus to the enclosing scope
so the hidden control no longer receives keys. A field clipped by scrolling
can still receive focus and scroll into view.

This applies to region entry and arrows. Flutter still handles Tab and
explicit focus requests. Use `ExcludeFocus` when a mounted subtree must
also stay out of Flutter's own traversal.

## What happens on a key press

1. Child controls get the first chance to handle the key. A vertical region
   handles unconsumed Up and Down. A horizontal region follows text direction.
   Tab stays with Flutter.
2. The binding collects eligible groups with mounted, traversable descendants
   into a one-level `FocusGraph` tree. `FocusGraph.move` steps through them. At an edge the
   region stays put by default. Set `wrap: true` to cross to the opposite end.
3. The region requests the remembered descendant if it is still eligible.
   Otherwise it uses the first eligible descendant in the Flutter focus tree.
   After movement or restoration, the region reveals the destination in
   enclosing scroll views if it still has primary focus. A `KataList` has
   one focus stop and reveals its own active choice.

When a focused group disappears during a region rebuild, the region waits
for Flutter to attach the new children. `FocusGraph.replace` tries the
next survivor in the previous order, then a previous survivor, then the first
new stop. With no eligible destination it does not choose an outside control.
The app decides where focus goes if the entire region leaves the screen.

## The rules in pure Dart

`FocusGraph` in `package:kata` holds every rule above without Flutter: a
tree of `FocusRegion.linear` and `FocusRegion.spatial` regions with
`FocusStop` leaves. It moves by physical direction, lets an off-axis or
bubbling edge pass to the parent region, remembers the last child of each
region and recovers focus when `replace` removes or disables it. A grouped
layout is a vertical region of horizontal regions. The Flutter region is a
one-level binding of the same graph, so nested Flutter regions still bubble
through Flutter's own key propagation.

```dart
import 'package:kata/kata.dart';

void main() {
  final catalog = FocusGraph(
    FocusRegion.linear(
      id: 'catalog',
      children: [
        FocusRegion.linear(
          id: 'recent',
          axis: FocusAxis.horizontal,
          children: const [FocusStop('Sunward'), FocusStop('Night Swim')],
        ),
        FocusRegion.linear(
          id: 'films',
          axis: FocusAxis.horizontal,
          children: const [FocusStop('After Rain'), FocusStop('Monsoon')],
        ),
      ],
    ),
  )..apply(const FocusOn('catalog'));

  catalog.move(FocusDirection.right); // Night Swim
  catalog.move(FocusDirection.down); // After Rain
  catalog.move(FocusDirection.up); // Night Swim, remembered by its shelf
  catalog.dispose();
}
```

The [graph tests](../packages/kata/test/focus_graph_test.dart) replay the
Kata TV catalog and the spatial board below in plain Dart.

## Verify it in Kata TV

From Sunward, press Right, Down, Right. Monsoon now has focus. Press Up
and save Night Swim. Press Down and remove the only saved title. Short
films should regain focus on Monsoon. This path runs in the
[TV tests](../example/test/tv_test.dart) and was exercised on a Fire TV Stick.

This policy uses declared order. [Geometry-based movement](https://github.com/karyalabs/kata/issues/44)
and virtualized, unmounted groups need separate policies. A focus region
does not determine screen-reader reading order.
