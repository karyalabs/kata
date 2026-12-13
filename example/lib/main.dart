import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/command_palette.dart';
import 'package:kata_lab/identity.dart';
import 'package:kata_lab/lab_button.dart';
import 'package:kata_lab/project_picker.dart';
import 'package:kata_lab/selection_lab.dart';
import 'package:kata_lab/spatial_tv.dart';
import 'package:kata_lab/tag_picker.dart';
import 'package:kata_lab/task_board.dart';
import 'package:kata_lab/tv.dart';

void main() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Geist',
    ], await rootBundle.loadString('assets/OFL.txt'));
  });
  runApp(const Lab());
}

class Lab extends StatefulWidget {
  const Lab({super.key});

  @override
  State<Lab> createState() => _LabState();
}

class _LabState extends State<Lab> {
  // The full-page web demo must yield to the browser at either edge.
  final _scope = FocusScopeNode(
    traversalEdgeBehavior: kIsWeb
        ? TraversalEdgeBehavior.leaveFlutterView
        : TraversalEdgeBehavior.closedLoop,
  );

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WidgetsApp(
    color: const Color(0xfffafaf9),
    debugShowCheckedModeBanner: false,
    home: const Workbench(),
    routes: {
      '/board': (_) => const TaskBoard(),
      '/tv': (_) => const TvCatalog(),
      '/spatial': (_) => const SpatialTv(),
    },
    pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
      settings: settings,
      pageBuilder: (context, _, _) => builder(context),
    ),
    builder: (_, navigator) => FocusScope(
      node: _scope,
      child: FocusTraversalGroup(
        policy: WidgetOrderTraversalPolicy(),
        child: navigator!,
      ),
    ),
  );
}

class Workbench extends StatefulWidget {
  const Workbench({super.key});
  @override
  State<Workbench> createState() => _WorkbenchState();
}

class _WorkbenchState extends State<Workbench> {
  final lab = SelectionLab();

  @override
  void initState() {
    super.initState();
    lab.controller.events.listen((_) => setState(() {}));
  }

  @override
  void dispose() {
    lab.dispose();
    super.dispose();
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
    final state = lab.controller.state;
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
          controller: lab.controller,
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
    final state = lab.controller.state;
    final button = lab.requestLabel;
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
        Text(lab.agentLabel, style: heading(21)),
        for (final item in lab.agentView.items)
          label(item.label, item.description),
        const SizedBox(height: 8),
        Semantics(liveRegion: true, child: Text(lab.status, style: muted)),
        const SizedBox(height: 16),
        LabButton(
          colors: colors,
          onTap: () => setState(lab.request),
          label: button,
          filled: true,
          child: Text(button, textAlign: TextAlign.center),
        ),
        LabButton(
          colors: colors,
          label: 'New agent session',
          onTap: () => setState(lab.replaceSession),
          child: const Text('New agent session'),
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
      if (lab.history.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            'Select a project to record your first event.',
            style: muted,
          ),
        ),
      for (final e in lab.history) ...[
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
                      child: Padding(padding: inset, child: choices()),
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
                              if (box.maxWidth > 640)
                                LabButton(
                                  colors: colors,
                                  label: 'Open task board',
                                  onTap: () =>
                                      Navigator.of(context).pushNamed('/board'),
                                  child: const Text('Board'),
                                ),
                              LabButton(
                                colors: colors,
                                label: 'Open TV lab',
                                onTap: () =>
                                    Navigator.of(context).pushNamed('/tv'),
                                child: const Text('TV lab'),
                              ),
                              const SizedBox(width: 12),
                              if (box.maxWidth > 380)
                                LabButton(
                                  colors: colors,
                                  label: 'Open spatial lab',
                                  onTap: () => Navigator.of(
                                    context,
                                  ).pushNamed('/spatial'),
                                  child: const Text('Spatial'),
                                ),
                              if (box.maxWidth > 540)
                                Text('Karya Labs', style: muted),
                              const SizedBox(width: 14),
                              LabButton(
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
                        const SizedBox(height: 40),
                        ProjectPicker(
                          colors: colors,
                          items: lab.controller.state.items,
                        ),
                        const SizedBox(height: 40),
                        CommandPalette(
                          colors: colors,
                          onToggleTheme: () => setState(() => dark = !isDark),
                          onClearEvents: () => setState(lab.clearHistory),
                        ),
                        const SizedBox(height: 40),
                        TagPicker(
                          colors: colors,
                          items: lab.controller.state.items,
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
    );
  }
}
