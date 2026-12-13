# RFC 0006 · Spatial focus

**Experimental** · [Tracking issue](https://github.com/karyalabs/kata/issues/44)

Use an [ordered region](0005-focus-regions.md) when the application knows the
next group. Use `KataFocusRegion.spatial` when moving a target on screen should
change its neighbors. A physical Right always moves right, including in RTL.

## Try the board

Open **Spatial** in the Flutter lab. The board has two cards on one side, a
tall center card and three cards on the other side. Frost is unavailable.

- From Sunward, press Down, Right, Left. Monsoon regains focus even though
  the center card has two equally good neighbors on that side.
- Press Select to mirror the board without changing declaration order.
  Focus stays on the same title. The new geometry determines the next move.
- From Alpine, press Down. Transit receives focus, skipping Frost.

## Compose the targets

Use one group per focusable entry. The layout builder receives the groups
in declaration order and can arrange them in a Stack, Row or custom layout.
A group can contain a regular Flutter control. For custom artwork,
`KataFocusTarget` supplies button semantics and activation without consuming
directional keys. Give the child a real layout size, not just a paint effect.

```dart
KataFocusRegion.spatial(
  autofocus: true,
  groups: [
    for (final movie in movies)
      KataFocusGroup(
        id: movie.id,
        child: KataFocusTarget(
          label: movie.title,
          onActivate: movie.available ? () => open(movie) : null,
          builder: (_, {required focused}) => PosterCard(movie, focused),
        ),
      ),
  ],
  builder: (_, children) => Wrap(children: children),
)
```

## Why a direction won

The Flutter binding measures entry boxes on each arrow press and applies
their transforms to get axis-aligned bounds in screen coordinates. Disabled,
offstage and zero-sized entries are unavailable. The Dart resolver applies four rules.

1. Keeps candidates whose near and far edges both advance in that direction.
2. Prefers candidates overlapping the source on the perpendicular axis.
   Even a narrow overlap beats a diagonal. Touching edges do not overlap.
3. Compares squared edge distance, then perpendicular center drift, then
   declaration order. A small relative tolerance absorbs rounding in ties.
4. Honors an immediate reversal when the last move ended here and every
   measured bound, eligible ID and declaration position is unchanged.

At an edge, focus holds. The binding requests the destination and reveals
it in enclosing scrollables. Tab and controls that consume their own arrow
keys keep Flutter's behavior. Removal uses the region's ordered fallback.

For local debugging, `onDecision` reports the source, physical direction,
destination, reversal flag and each candidate's relation and distances.
These values include host IDs. Do not forward them to untrusted consumers.

The resolver visits all supplied targets per move. It cannot discover
unmounted children of lazy lists or infer occlusion by unrelated overlays.
Exclude hidden targets explicitly. This first policy does not implement
multi-step undo or predict a destination in a virtualized collection.
