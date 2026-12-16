import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/identity.dart';
import 'package:kata_lab/poster.dart';

const _accent = Color(0xffd2ff70);
const _paper = Color(0xff101119);
const _ink = Color(0xfffafafa);

// Keep declaration order fixed when the layout is mirrored.
const _tiles = [
  (title: 'Sunward', column: 0, row: 0, span: 3, enabled: true),
  (title: 'Monsoon', column: 0, row: 3, span: 3, enabled: true),
  (title: 'Night Swim', column: 1, row: 0, span: 6, enabled: true),
  (title: 'Alpine', column: 2, row: 0, span: 2, enabled: true),
  (title: 'Frost', column: 2, row: 2, span: 2, enabled: false),
  (title: 'Transit', column: 2, row: 4, span: 2, enabled: true),
];

/// A remote-controlled layout experiment with a live decision readout.
class SpatialTv extends StatefulWidget {
  const SpatialTv({super.key});

  @override
  State<SpatialTv> createState() => _SpatialTvState();
}

class _SpatialTvState extends State<SpatialTv> {
  bool mirrored = false;
  SpatialDecision<String>? decision;

  void _mirror() {
    setState(() {
      mirrored = !mirrored;
      decision = null;
    });
  }

  String get _summary {
    final move = decision;
    if (move == null) {
      return mirrored
          ? 'Layout flipped. Arrows still follow the screen.'
          : 'Try Down, Right, Left to return to Monsoon.';
    }
    final path =
        '${move.source}   ·   ${move.direction.name}   ·   ${move.destination}';
    if (move.source == move.destination) {
      return '${move.source}   ·   ${move.direction.name}   ·   Edge reached';
    }
    if (move.retraced) {
      return '$path     /     Return path';
    }
    final lane =
        move.candidates[move.destination]?.relation == SpatialRelation.lane;
    return '$path     /     ${lane ? "Aligned" : "Diagonal"}';
  }

  Widget _board(BuildContext context, List<Widget> targets) {
    return LayoutBuilder(
      builder: (_, box) {
        final width = box.maxWidth / 3;
        final unit = box.maxHeight / 6;
        return Stack(
          children: [
            for (final (i, tile) in _tiles.indexed)
              Positioned(
                key: ValueKey(tile.title),
                left: (mirrored ? 2 - tile.column : tile.column) * width,
                top: tile.row * unit,
                width: width,
                height: tile.span * unit,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: targets[i],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _header() {
    return SizedBox(
      height: 54,
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Kata TV   /   Spatial', style: heading(26)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Semantics(
            button: true,
            child: GestureDetector(
              onTap: _mirror,
              behavior: HitTestBehavior.opaque,
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Select to flip', style: TextStyle(color: _accent)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _region() {
    return KataFocusRegion.spatial(
      autofocus: true,
      onDecision: (next) => setState(() => decision = next),
      groups: [
        for (final tile in _tiles)
          KataFocusGroup(
            id: tile.title,
            enabled: tile.enabled,
            child: _PosterTile(
              title: tile.title,
              enabled: tile.enabled,
              onFlip: _mirror,
            ),
          ),
      ],
      builder: _board,
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return CallbackShortcuts(
      bindings: {
        if (kIsWeb || defaultTargetPlatform != TargetPlatform.android)
          const SingleActivator(LogicalKeyboardKey.goBack): () =>
              Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: ColoredBox(
        color: _paper,
        child: SafeArea(
          minimum: EdgeInsets.symmetric(
            horizontal: size.width * .05,
            vertical: size.height * .05,
          ),
          child: DefaultTextStyle(
            style: const TextStyle(
              fontFamily: 'Geist',
              fontSize: 17,
              color: _ink,
            ),
            child: Column(
              children: [
                _header(),
                Expanded(child: _region()),
                SizedBox(
                  height: 50,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(_summary),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PosterTile extends StatelessWidget {
  const _PosterTile({
    required this.title,
    required this.enabled,
    required this.onFlip,
  });
  final String title;
  final bool enabled;
  final VoidCallback onFlip;

  @override
  Widget build(BuildContext context) {
    return KataFocusTarget(
      label: title,
      hint: 'Flip the layout',
      onActivate: enabled ? onFlip : null,
      builder: (_, {required focused}) => Opacity(
        opacity: enabled ? 1 : .5,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: focused ? _accent : const Color(0),
              width: 3,
            ),
          ),
          child: _art(focused),
        ),
      ),
    );
  }

  Widget _art(bool focused) {
    final style = heading(24).copyWith(color: focused ? _accent : _ink);
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: CustomPaint(
        painter: Poster(title),
        child: Container(
          alignment: Alignment.bottomLeft,
          padding: const EdgeInsets.all(12),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0), Color(0xbb080919)],
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              enabled ? title : '$title   ·   Unavailable',
              style: style,
            ),
          ),
        ),
      ),
    );
  }
}
