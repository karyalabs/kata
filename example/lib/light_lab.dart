import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata/recording.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/identity.dart';
import 'package:kata_lab/lab_button.dart';
import 'package:kata_lab/light_room.dart';

const _lineHeight = 1.4;

const _glows = {
  'ceiling': Color(0xffffe2b0),
  'reading': Color(0xffa9c4ff),
  'floor': Color(0xffff9f5a),
};

/// Behind the lamps and in the faders, whatever the theme. Light needs dark
/// to show.
const _night = Color(0xff101012);

/// Move the lamps, set how bright they are, order and run scenes, and play
/// all of it back.
class LightLab extends StatefulWidget {
  const LightLab({super.key});

  @override
  State<LightLab> createState() => _LightLabState();
}

class _LightLabState extends State<LightLab> {
  var _room = LightRoom();
  var _status = 'Hold a lamp to move it. Pinch it to change its reach.';
  // Kata announces its own results. The page's words are only on screen, so
  // they are a live region.
  bool _isPageStatus = false;
  Timer? _playback;

  /// During playback the room belongs to the recording, so nothing on the
  /// page changes it.
  bool get _isPlaying => _playback != null;

  @override
  void initState() {
    super.initState();
    _follow(_room);
  }

  @override
  void dispose() {
    _playback?.cancel();
    _room.dispose();
    super.dispose();
  }

  // The widgets follow their own controllers. The page redraws for the glow
  // on the plan and the status, which read more than one.
  void _follow(LightRoom room) {
    room.light.transitions.listen((event) {
      if (event.origin != Origin.app) {
        _say(event.after.announcement);
      } else {
        setState(() {});
      }
    });
    room.plan.transitions.listen((event) => _say(event.after.announcement));
    room.order.transitions.listen((event) => _say(event.after.announcement));
    room.scenes.transitions.listen((event) {
      final scene = event.after[event.after.lastRun ?? ''];
      if (scene != null) {
        _say('${scene.label} scene on.', fromPage: true);
      }
    });
  }

  void _say(String status, {bool fromPage = false}) {
    if (status.isNotEmpty) {
      setState(() {
        _status = status;
        _isPageStatus = fromPage;
      });
    }
  }

  // The recording runs in a new room, which starts where this one did. A
  // finger may still hold something in this one.
  void _playBack() {
    _room.letGo();
    final recording = _room.recording;
    if (recording.steps.isEmpty) {
      _say('Nothing to play back yet. Move something first.', fromPage: true);
      return;
    }
    final before = _room;
    final room = LightRoom();
    _follow(room);
    setState(() => _room = room);
    WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
    _playNext(room.replayer(recording), Duration.zero);
  }

  // Keeps the original pace, without the pauses for thought.
  void _playNext(KataReplayer replayer, Duration previous) {
    final next = replayer.next;
    if (next == null) {
      _playback = null;
      final report = replayer.report;
      _say(
        'Played back ${report.steps.length} steps. '
        '${report.isMatch ? 'All matched.' : 'Some did not match.'}',
        fromPage: true,
      );
      return;
    }
    final pause = next.elapsed - previous;
    const longest = Duration(milliseconds: 500);
    _playback = Timer(pause < longest ? pause : longest, () {
      replayer.step();
      _playNext(replayer, next.elapsed);
    });
  }

  Widget _plan(Palette colors) => ClipRect(
    child: ColoredBox(
      color: _night,
      child: FittedBox(
        fit: BoxFit.fitWidth,
        child: KataFreeCanvas(
          controller: _room.plan,
          editable: !_isPlaying,
          itemSemanticLabel: (_, lamp) =>
              '${lamp.label}, ${_brightnessOf(lamp.id)}',
          itemBuilder: (_, lamp, {required focused, required grabbed}) =>
              CustomPaint(
                painter: _LampPainter(
                  color: _glows[lamp.id]!,
                  brightness: _room.light.state.valueOf(lamp.id)! / 100,
                  ring: grabbed
                      ? const Color(0xffffffff)
                      : focused
                      ? const Palette(true).action
                      : null,
                ),
              ),
        ),
      ),
    ),
  );

  String _brightnessOf(String id) {
    final light = _room.light;
    return light.textFor(light.state[id]!, light.state.valueOf(id)!);
  }

  Widget _faders(Palette colors) => Row(
    children: [
      for (final LevelItem(:id, :label) in _room.light.state.items) ...[
        if (id != 'ceiling') const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 168,
                child: KataLevelControl(
                  controller: _room.light,
                  editable: !_isPlaying,
                  id: id,
                  builder:
                      (_, item, value, {required focused, required grabbed}) =>
                          _Fader(
                            colors: colors,
                            color: _glows[id]!,
                            fraction: item.fractionOf(value),
                            active: focused || grabbed,
                          ),
                ),
              ),
              const SizedBox(height: 8),
              // The slider already says both.
              ExcludeSemantics(
                child: Text(
                  '${label.split(' ').first}\n${_brightnessOf(id)}',
                  style: TextStyle(color: colors.muted, fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      ],
    ],
  );

  Widget _scenes(Palette colors) {
    final scenes = _room.scenes;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    void run(String id, Origin origin) {
      if (!_isPlaying) {
        scenes.apply(RunCommand(id), origin: origin);
      }
    }

    return KataArrangementGrid(
      controller: _room.order,
      editable: !_isPlaying,
      rowHeight: 48 * math.max(1, scale),
      tileSemanticActions: (_, tile) => {
        const CustomSemanticsAction(label: 'Turn on'): () =>
            run(tile.id, Origin.accessibility),
      },
      placeholderBuilder: (_, _) => ColoredBox(color: colors.panel),
      tileBuilder:
          (_, tile, {required focused, required grabbed, required proposal}) =>
              GestureDetector(
                onTap: () => run(tile.id, Origin.pointer),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: Border.all(
                      color: focused || grabbed ? colors.action : colors.rule,
                      width: focused || grabbed ? 2 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tile.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        scenes.state[tile.id]!.shortcut ?? '',
                        style: TextStyle(color: colors.muted, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ),
    );
  }

  Widget _actions(Palette colors) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final (label, onTap) in [
        ('Let the agent dim it', () => _say(_room.askAgent(), fromPage: true)),
        ('Play it back', _playBack),
      ])
        LabButton(
          colors: colors,
          label: label,
          filled: true,
          onTap: () => _isPlaying ? null : onTap(),
          child: Text(label),
        ),
    ],
  );

  Widget _header(BuildContext context, Palette colors) => Row(
    children: [
      Expanded(
        child: Semantics(
          container: true,
          header: true,
          child: Text('Light', style: heading(32)),
        ),
      ),
      LabButton(
        colors: colors,
        label: 'Back to lab',
        onTap: () => Navigator.maybePop(context),
        child: const Text('Back'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final colors = Palette(
      MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    );
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _faders(colors),
        const SizedBox(height: 24),
        _scenes(colors),
        const SizedBox(height: 20),
        _actions(colors),
      ],
    );
    final status = Semantics(
      container: true,
      liveRegion: _isPageStatus,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        // Two lines even for a short status, so the faders below stay put.
        // A longer one is worth moving them for.
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight:
                2 * _lineHeight * MediaQuery.textScalerOf(context).scale(16),
          ),
          child: Text(_status, style: TextStyle(color: colors.muted)),
        ),
      ),
    );

    return KataCommandShortcuts(
      commands: _room.scenes,
      bindings: {
        if (!_isPlaying) ...const {
          'dinner': SingleActivator(LogicalKeyboardKey.digit1),
          'film': SingleActivator(LogicalKeyboardKey.digit2),
          'morning': SingleActivator(LogicalKeyboardKey.digit3),
        },
      },
      // The number keys work at once, before anything on the page has focus.
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        includeSemantics: false,
        child: ColoredBox(
          color: colors.paper,
          child: SafeArea(
            child: DefaultTextStyle(
              style: TextStyle(
                fontFamily: 'Geist',
                fontSize: 16,
                height: _lineHeight,
                color: colors.ink,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1080),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final plan = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [_plan(colors), status],
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _header(context, colors),
                            const SizedBox(height: 12),
                            if (box.maxWidth < 740) ...[
                              plan,
                              controls,
                            ] else
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 3, child: plan),
                                  const SizedBox(width: 32),
                                  Expanded(flex: 2, child: controls),
                                ],
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A lamp from above: a small shade and the pool of light around it, which
/// fills the lamp's box and fades past its edge.
class _LampPainter extends CustomPainter {
  const _LampPainter({
    required this.color,
    required this.brightness,
    required this.ring,
  });

  final Color color;
  final double brightness;
  final Color? ring;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final reach = size.shortestSide / 2;
    final pool = Rect.fromCircle(center: center, radius: reach * 1.6);
    canvas.drawOval(
      pool,
      Paint()
        // Light adds up where two pools meet.
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            for (final (_, strength) in _falloff)
              color.withValues(alpha: brightness * strength),
          ],
          stops: [for (final (stop, _) in _falloff) stop],
        ).createShader(pool),
    );
    canvas.drawCircle(
      center,
      7,
      Paint()..color = Color.lerp(const Color(0xff5a5a5e), color, brightness)!,
    );
    if (ring case final ring?) {
      canvas.drawCircle(
        center,
        reach - 1,
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  static const _falloff = [(0.0, .85), (.2, .5), (.5, .18), (1.0, 0.0)];

  @override
  bool shouldRepaint(_LampPainter old) =>
      old.color != color || old.brightness != brightness || old.ring != ring;
}

/// Lamplight rising in a dark track. The border stands clear of the light,
/// so it shows the active fader at any value.
class _Fader extends StatelessWidget {
  const _Fader({
    required this.colors,
    required this.color,
    required this.fraction,
    required this.active,
  });

  final Palette colors;
  final Color color;
  final double fraction;
  final bool active;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: _night,
      border: Border.all(
        color: active ? colors.action : colors.rule,
        width: active ? 2 : 1,
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.all(5),
      child: FractionallySizedBox(
        alignment: Alignment.bottomCenter,
        heightFactor: fraction,
        child: ColoredBox(color: color),
      ),
    ),
  );
}
