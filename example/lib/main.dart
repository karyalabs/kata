import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/identity.dart';

void main() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Geist',
    ], await rootBundle.loadString('assets/OFL.txt'));
  });
  runApp(const Lab());
}

class Lab extends StatelessWidget {
  const Lab({super.key});

  @override
  Widget build(BuildContext context) => WidgetsApp(
    color: const Color(0xfffafaf9),
    debugShowCheckedModeBanner: false,
    builder: (_, _) => FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: const Workbench(),
    ),
  );
}

class Workbench extends StatefulWidget {
  const Workbench({super.key});
  @override
  State<Workbench> createState() => _WorkbenchState();
}

class _WorkbenchState extends State<Workbench> {
  final controller = SelectionController(const [
    Choice('atlas', 'Atlas'),
    Choice('orbit', 'Orbit'),
    Choice('lumen', 'Lumen', enabled: false),
    Choice('mesa', 'Mesa'),
    Choice('nova', 'Nova'),
  ]);
  late final port = SelectionPort(
    controller,
    visible: ['orbit', 'mesa'],
    writable: ['orbit'],
  );
  final history = <Transition>[];
  ({int revision, bool selected})? pending;

  @override
  void initState() {
    super.initState();
    controller.events.listen((event) {
      setState(() {
        history.insert(0, event);
        if (history.length > 4) history.removeLast();
      });
    });
  }

  @override
  void dispose() {
    port.revoke();
    controller.dispose();
    super.dispose();
  }

  void request() {
    final queued = pending;
    if (queued == null) {
      final snapshot = port.snapshot();
      final items = snapshot['items']! as List<Object?>;
      final orbit = items.cast<Map<String, Object>>().singleWhere(
        (item) => item['id'] == 'orbit',
      );
      setState(
        () => pending = (
          revision: snapshot['revision']! as int,
          selected: orbit['selected'] == false,
        ),
      );
    } else {
      pending = null;
      port.setSelected(
        'orbit',
        selected: queued.selected,
        revision: queued.revision,
      );
    }
  }

  bool? dark;
  late Palette colors;

  TextStyle get muted => TextStyle(color: colors.muted, fontSize: 14);
  Widget get rule => Container(height: 1, color: colors.rule);

  Widget label(String title, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 2, child: Text(title, style: muted)),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 14),
          ),
        ),
      ],
    ),
  );

  Widget choices() {
    final state = controller.state;
    final count = state.items.where((e) => e.enabled).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 6,
          children: [
            Text('Projects', style: heading(28)),
            Text('${state.selected.length} of $count selected', style: muted),
          ],
        ),
        const SizedBox(height: 22),
        KataList(
          controller: controller,
          autofocus: true,
          itemBuilder: (_, item, {required active, required selected}) {
            final color = !item.enabled
                ? colors.muted
                : active || selected
                ? colors.action
                : colors.ink;
            return Container(
              foregroundDecoration: active
                  ? BoxDecoration(
                      border: Border.all(width: 2, color: colors.action),
                    )
                  : null,
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: colors.rule)),
              ),
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
              child: Row(
                children: [
                  CustomPaint(
                    size: const Size.square(22),
                    painter: ChoiceMark(color, selected),
                  ),
                  const SizedBox(width: 15),
                  Expanded(
                    child: Text(
                      item.label,
                      style: TextStyle(fontSize: 19, color: color),
                    ),
                  ),
                  if (!item.enabled || selected)
                    Expanded(
                      child: Text(
                        item.enabled ? 'Selected' : 'Archived',
                        style: muted,
                        textAlign: TextAlign.end,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        rule,
        const SizedBox(height: 20),
        Text(
          'Move with ↑ and ↓. Press Space to toggle a row or hold Shift and use the arrows to select a range.',
          style: muted,
        ),
      ],
    );
  }

  Widget inspector() {
    final state = controller.state;
    final last = history.firstOrNull;
    final queued = pending;
    final button = queued == null
        ? 'Queue Orbit request'
        : queued.selected
        ? 'Apply · select Orbit'
        : 'Apply · deselect Orbit';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text('Inspector', style: heading(28)),
            Text('Revision ${state.revision}', style: muted),
          ],
        ),
        const SizedBox(height: 22),
        rule,
        label('Selected', '[${state.selected.join(", ")}]'),
        rule,
        label('Active', state.active ?? '—'),
        rule,
        label('Anchor', state.anchor ?? '—'),
        rule,
        const SizedBox(height: 22),
        Text('Agent simulator', style: heading(21)),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            queued != null
                ? 'Queued at revision ${queued.revision}. Change a row before applying to test a stale request.'
                : last?.outcome == Outcome.stale
                ? 'Rejected. Your selection changed after the snapshot. Queue a new request to retry.'
                : 'The agent can edit Orbit and read Mesa. Other projects are hidden.',
            style: muted,
          ),
        ),
        const SizedBox(height: 16),
        _Button(
          colors: colors,
          onTap: request,
          label: button,
          filled: true,
          child: Text(button, textAlign: TextAlign.center),
        ),
      ],
    );
  }

  Widget events() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Recent events', style: heading(22)),
      const SizedBox(height: 12),
      rule,
      if (history.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            'Select a project to record your first event.',
            style: muted,
          ),
        ),
      for (final e in history) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Wrap(
            spacing: 20,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text('${e.origin.name}  /  ${e.action.name} ${e.target ?? ""}'),
              Text(
                '${e.outcome.name}  ·  rev ${e.after.revision}',
                style: muted,
              ),
            ],
          ),
        ),
        rule,
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final isDark =
        dark ?? MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    colors = Palette(isDark);
    return ColoredBox(
      color: colors.paper,
      child: SafeArea(
        child: DefaultTextStyle(
          style: TextStyle(
            fontFamily: 'Geist',
            color: colors.ink,
            fontSize: 16,
            height: 1.4,
            letterSpacing: -.25,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final narrow = box.maxWidth < 740;
                    final inset = EdgeInsets.all(narrow ? 20 : 32);
                    final projects = ColoredBox(
                      color: colors.surface,
                      child: FocusTraversalOrder(
                        order: const NumericFocusOrder(1),
                        child: Padding(padding: inset, child: choices()),
                      ),
                    );
                    final details = Padding(padding: inset, child: inspector());
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 76,
                          child: Row(
                            children: [
                              Image.asset(
                                'assets/kata.png',
                                semanticLabel: 'Kata',
                                color: colors.ink,
                                width: 98,
                              ),
                              const Spacer(),
                              if (box.maxWidth > 340)
                                Text('Karya Labs', style: muted),
                              const SizedBox(width: 14),
                              _Button(
                                colors: colors,
                                label: isDark
                                    ? 'Use light theme'
                                    : 'Use dark theme',
                                onTap: () => setState(() => dark = !isDark),
                                child: CustomPaint(
                                  size: const Size.square(17),
                                  painter: ThemeMark(colors.ink),
                                ),
                              ),
                            ],
                          ),
                        ),
                        rule,
                        SizedBox(height: narrow ? 28 : 40),
                        Text('Selection lab', style: heading(narrow ? 42 : 64)),
                        const SizedBox(height: 10),
                        Text(
                          'Select projects yourself or queue an agent request. Both use the same controller.',
                          style: TextStyle(
                            fontSize: narrow ? 16 : 19,
                            color: colors.muted,
                            letterSpacing: -.42,
                          ),
                        ),
                        SizedBox(height: narrow ? 24 : 34),
                        Container(
                          decoration: BoxDecoration(
                            color: colors.panel,
                            border: Border.all(color: colors.rule),
                          ),
                          child: narrow
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [projects, rule, details],
                                )
                              : IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(child: projects),
                                      Container(width: 1, color: colors.rule),
                                      Expanded(child: details),
                                    ],
                                  ),
                                ),
                        ),
                        const SizedBox(height: 30),
                        events(),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Button extends StatefulWidget {
  const _Button({
    required this.colors,
    required this.label,
    required this.onTap,
    required this.child,
    this.filled = false,
  });
  final Palette colors;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final bool filled;
  @override
  State<_Button> createState() => _ButtonState();
}

class _ButtonState extends State<_Button> {
  bool focused = false;
  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return CallbackShortcuts(
      bindings: {
        for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space])
          SingleActivator(key, includeRepeats: false): widget.onTap,
      },
      child: Focus(
        onFocusChange: (value) => setState(() => focused = value),
        child: Semantics(
          button: true,
          label: widget.label,
          excludeSemantics: true,
          onTap: widget.onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: Container(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  border: Border.all(
                    width: 2,
                    color: focused ? colors.action : const Color(0),
                  ),
                ),
                child: ColoredBox(
                  color: widget.filled ? colors.ink : const Color(0),
                  child: Padding(
                    padding: EdgeInsets.all(widget.filled ? 12 : 4),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: DefaultTextStyle.merge(
                        style: TextStyle(
                          color: widget.filled ? colors.paper : colors.ink,
                        ),
                        child: widget.child,
                      ),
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
