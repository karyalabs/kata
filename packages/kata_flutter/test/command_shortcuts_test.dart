import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

void main() {
  testWidgets('should run an enabled command and skip a disabled one', (
    tester,
  ) async {
    final commands = Commands(const [
      Command('tile.refresh', 'Refresh tile', shortcut: 'Ctrl+R'),
      Command('tile.remove', 'Remove tile', enabled: false),
    ]);
    addTearDown(commands.dispose);
    final ran = <String>[];
    commands.transitions.listen((event) {
      if (event.intent case RunCommand(:final id)
          when event.result == ResultCode.changed) {
        ran.add(id);
      }
    });
    await tester.pumpWidget(
      KataCommandShortcuts(
        commands: commands,
        bindings: const {
          'tile.refresh': SingleActivator(
            LogicalKeyboardKey.keyR,
            control: true,
          ),
          'tile.remove': SingleActivator(LogicalKeyboardKey.delete),
        },
        // Nothing on the page asks for focus.
        autofocus: true,
        child: const SizedBox(),
      ),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    final removeHandled = await tester.sendKeyEvent(LogicalKeyboardKey.delete);

    expect(ran, ['tile.refresh']);
    expect(removeHandled, isFalse);
  });

  testWidgets('should leave focus to a field that asks for it', (tester) async {
    final commands = Commands(const []);
    final focus = FocusNode();
    final text = TextEditingController();
    addTearDown(commands.dispose);
    addTearDown(focus.dispose);
    addTearDown(text.dispose);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => KataCommandShortcuts(
          commands: commands,
          bindings: const {},
          autofocus: true,
          child: EditableText(
            controller: text,
            focusNode: focus,
            autofocus: true,
            style: const TextStyle(),
            cursorColor: const Color(0xff000000),
            backgroundCursorColor: const Color(0xff000000),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('should run each nested shortcut in its own registry', (
    tester,
  ) async {
    // Both know the same command IDs, and the inner delete is disabled.
    final page = Commands(const [
      Command('open', 'Open page'),
      Command('delete', 'Delete page'),
    ]);
    final tile = Commands(const [
      Command('open', 'Open tile'),
      Command('delete', 'Delete tile', enabled: false),
    ]);
    addTearDown(page.dispose);
    addTearDown(tile.dispose);
    final opened = <String>[];
    await tester.pumpWidget(
      KataCommandShortcuts(
        commands: page,
        bindings: const {
          'open': SingleActivator(LogicalKeyboardKey.keyO),
          'delete': SingleActivator(LogicalKeyboardKey.delete),
        },
        paletteActivator: const SingleActivator(LogicalKeyboardKey.keyK),
        onOpenPalette: () => opened.add('page'),
        child: KataCommandShortcuts(
          commands: tile,
          bindings: const {
            'delete': SingleActivator(LogicalKeyboardKey.delete),
          },
          paletteActivator: const SingleActivator(LogicalKeyboardKey.keyJ),
          onOpenPalette: () => opened.add('tile'),
          child: const Focus(autofocus: true, child: SizedBox()),
        ),
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    expect(page.state.lastRun, 'open');
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    expect(page.state.lastRun, 'delete');
    expect(tile.state.lastRun, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    expect(opened, ['page', 'tile']);
  });
}
