import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

const ink = Color(0xff19241f);
const muted = Color(0xff55645d);
const paper = Color(0xfff5f5ef);
const lime = Color(0xffc0f393);
const white = Color(0xffffffff);
const border = Color(0xffd9dfd7);
const mono = TextStyle(
  fontFamily: 'monospace',
  fontSize: 12,
  letterSpacing: 0.5,
);

void main() => runApp(const Lab());

class Lab extends StatelessWidget {
  const Lab({super.key});

  @override
  Widget build(BuildContext context) => WidgetsApp(
    color: paper,
    debugShowCheckedModeBanner: false,
    textStyle: const TextStyle(color: ink, fontSize: 16, height: 1.4),
    builder: (_, _) => const ColoredBox(
      color: paper,
      child: SafeArea(child: Workbench()),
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

  Widget panel({required Widget child, bool dark = false}) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: dark ? ink : white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: dark ? ink : border),
    ),
    child: child,
  );

  Widget choices() {
    final selected = controller.state.selected;
    return panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Projects',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 21),
                ),
              ),
              Text('${selected.length} / 4 selected', style: mono),
            ],
          ),
          const SizedBox(height: 20),
          KataList(
            controller: controller,
            autofocus: true,
            itemBuilder: (_, item, {required active, required selected}) =>
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 13,
                  ),
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: selected ? lime : white,
                    border: Border.all(
                      width: 2,
                      color: active
                          ? ink
                          : selected
                          ? lime
                          : border,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 19,
                        height: 19,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected ? ink : white,
                          border: Border.all(
                            color: item.enabled ? ink : border,
                          ),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: selected
                            ? const Text(
                                '✓',
                                style: TextStyle(color: white, fontSize: 12),
                              )
                            : null,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          item.label,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: item.enabled ? ink : muted,
                          ),
                        ),
                      ),
                      if (!item.enabled) const Text('Archived', style: mono),
                    ],
                  ),
                ),
          ),
          const SizedBox(height: 12),
          const Text(
            '↑ ↓ to move  ·  Space to toggle  ·  Shift + ↑ ↓ for a range',
            style: TextStyle(fontSize: 13, color: muted),
          ),
        ],
      ),
    );
  }

  Widget inspector() {
    final state = controller.state;
    final last = history.firstOrNull;
    return panel(
      dark: true,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Inspector',
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  'REV ${state.revision}',
                  style: mono.copyWith(color: lime),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              'active    ${state.active}\nanchor    ${state.anchor ?? "—"}\nselected  [${state.selected.join(", ")}]',
              style: mono.copyWith(height: 1.9, color: white),
            ),
            const SizedBox(height: 20),
            Text('RECENT EVENTS', style: mono.copyWith(color: lime)),
            const SizedBox(height: 8),
            if (history.isEmpty) const Text('Waiting for input…', style: mono),
            for (final event in history)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  '${event.origin.name}  /  ${event.action.name} ${event.target ?? ""}  /  ${event.outcome.name}',
                  style: mono.copyWith(
                    color: event.outcome == Outcome.changed
                        ? white
                        : const Color(0xffffbe8c),
                  ),
                ),
              ),
            const SizedBox(height: 22),
            const Text(
              'Agent simulator',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 5),
            Text(
              pending != null
                  ? 'Snapshot at revision ${pending!.revision}. Change a row to make this request stale.'
                  : last?.outcome == Outcome.stale
                  ? 'Rejected. Your selection changed after the snapshot.'
                  : 'The agent can edit Orbit and read Mesa. Other projects are hidden.',
              style: const TextStyle(fontSize: 14, color: Color(0xffd0d9d4)),
            ),
            const SizedBox(height: 14),
            _Button(
              label: pending == null
                  ? 'Queue Orbit request'
                  : pending!.selected
                  ? 'Apply · select Orbit'
                  : 'Apply · deselect Orbit',
              onTap: request,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 32),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ink,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'K',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      color: lime,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                const Text(
                  'Kata',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'KARYA LABS  /  01',
                    textAlign: TextAlign.end,
                    style: mono,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 32),
            const Text(
              'Selection lab',
              style: TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.w700,
                letterSpacing: -1.6,
              ),
            ),
            const Text(
              'Pick projects directly or queue an agent request. Both use the same controller.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 24),
            LayoutBuilder(
              builder: (_, box) => box.maxWidth < 740
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        choices(),
                        const SizedBox(height: 14),
                        inspector(),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: choices()),
                        const SizedBox(width: 18),
                        Expanded(child: inspector()),
                      ],
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Button extends StatefulWidget {
  const _Button({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  State<_Button> createState() => _ButtonState();
}

class _ButtonState extends State<_Button> {
  bool focused = false;
  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space])
        SingleActivator(key, includeRepeats: false): widget.onTap,
    },
    child: Focus(
      onFocusChange: (value) => setState(() => focused = value),
      child: Semantics(
        button: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: widget.onTap,
            child: Container(
              padding: const EdgeInsets.all(12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: lime,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(width: 3, color: focused ? white : lime),
              ),
              child: Text(
                widget.label,
                style: const TextStyle(
                  color: ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
