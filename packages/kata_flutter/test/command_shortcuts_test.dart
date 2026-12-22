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
        child: const Focus(autofocus: true, child: SizedBox()),
      ),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    final removeHandled = await tester.sendKeyEvent(LogicalKeyboardKey.delete);

    expect(ran, ['tile.refresh']);
    expect(removeHandled, isFalse);
  });
}
