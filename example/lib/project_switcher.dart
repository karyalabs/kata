import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

const ink = Color(0xff102c32);
const accent = Color(0xff076455);
const paper = Color(0xfff3f6ef);
const white = Color(0xffffffff);

void main() => runApp(const SwitcherApp());

/// Standalone Flutter entry point for the public API trial.
class SwitcherApp extends StatelessWidget {
  const SwitcherApp({super.key});

  @override
  Widget build(BuildContext context) => WidgetsApp(
    color: paper,
    debugShowCheckedModeBanner: false,
    pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
      settings: settings,
      pageBuilder: (context, _, _) => builder(context),
    ),
    home: const _ProjectSwitcher(),
  );
}

class _ProjectSwitcher extends StatefulWidget {
  const _ProjectSwitcher();

  @override
  State<_ProjectSwitcher> createState() => _ProjectSwitcherState();
}

class _ProjectSwitcherState extends State<_ProjectSwitcher> {
  final picker = PickerController(const [
    Choice('fern', 'Fern'),
    Choice('moss', 'Moss', enabled: false),
    Choice('reed', 'Reed'),
  ]);

  @override
  void initState() {
    super.initState();
    // Refresh the trigger label when the committed project changes.
    picker.transitions.listen((_) => setState(() {}));
  }

  @override
  void dispose() {
    picker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: paper,
    child: SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          36,
          20,
          MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Center(
          child: SizedBox(
            width: 400,
            child: DefaultTextStyle(
              style: const TextStyle(color: ink, fontSize: 17),
              child: _switcher(),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _switcher() {
    final project = picker.selectedItems.firstOrNull?.label ?? 'Choose project';
    return KataPicker(
      controller: picker,
      label: 'Switch project, $project',
      triggerBuilder: (_, {required focused}) => Container(
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused ? const Color(0xffe77b26) : ink,
            width: 3,
          ),
        ),
        padding: const EdgeInsets.all(14),
        child: DefaultTextStyle(
          style: const TextStyle(color: white, fontSize: 18),
          child: Row(
            children: [
              Expanded(child: Text(project)),
              Text(picker.state.isOpen ? 'Close' : 'Switch'),
            ],
          ),
        ),
      ),
      inputBuilder: (context, text, focus, submit) => Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Text('Find'),
            const SizedBox(width: 8),
            Expanded(
              child: EditableText(
                controller: text,
                focusNode: focus,
                onEditingComplete: submit,
                style: DefaultTextStyle.of(context).style,
                cursorColor: accent,
                backgroundCursorColor: white,
                autocorrect: false,
              ),
            ),
          ],
        ),
      ),
      itemBuilder: (_, item, {required active, required selected}) => Container(
        color: active ? accent : white,
        padding: const EdgeInsets.all(15),
        child: DefaultTextStyle(
          style: TextStyle(color: active ? white : ink, fontSize: 17),
          child: Row(
            children: [
              Expanded(child: Text(item.label)),
              if (!item.enabled) const Text('Archived'),
              if (selected) const Text('Current'),
            ],
          ),
        ),
      ),
      builder: (_, parts) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Studio projects',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Text('Type to filter. Enter selects. Escape cancels.'),
          ),
          parts.trigger,
          if (parts.isOpen) ...[
            parts.input!,
            if (parts.hasResults)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: parts.options,
              )
            else
              Semantics(
                liveRegion: true,
                child: const Text('No matching projects'),
              ),
          ],
        ],
      ),
    );
  }
}
