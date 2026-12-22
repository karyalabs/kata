import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';

PickerController projects({PickerMode mode = PickerMode.single}) {
  final picker = PickerController(const [
    Choice('atlas', 'Atlas'),
    Choice('lumen', 'Lumen', enabled: false),
    Choice('orbit', 'Orbit'),
    Choice('mesa', 'Mesa'),
    Choice('nova', 'Nova'),
  ], mode: mode);
  addTearDown(picker.dispose);
  return picker;
}

Widget host(
  PickerController picker, {
  FocusNode? previous,
  FocusNode? next,
  FocusNode? trigger,
  double? itemExtent,
  double height = 144,
  VoidCallback? onBuildOption,
}) {
  return WidgetsApp(
    color: const Color(0xffffffff),
    builder: (context, child) => Column(
      children: [
        if (previous != null)
          Focus(focusNode: previous, child: const Text('Previous')),
        KataPicker(
          controller: picker,
          triggerFocusNode: trigger,
          itemExtent: itemExtent,
          label: 'Projects',
          triggerBuilder: (context, {required focused}) => const Text('Choose'),
          inputBuilder: (context, text, focus, submit) => EditableText(
            controller: text,
            focusNode: focus,
            style: const TextStyle(fontSize: 16),
            cursorColor: const Color(0xff000000),
            backgroundCursorColor: const Color(0xffffffff),
            onEditingComplete: submit,
          ),
          itemBuilder: (context, choice, {required active, required selected}) {
            onBuildOption?.call();
            return SizedBox(height: 48, child: Text(choice.label));
          },
          builder: (context, parts) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              parts.trigger,
              if (parts.isOpen) ...[
                parts.input!,
                SizedBox(height: height, child: parts.options),
              ],
            ],
          ),
        ),
        if (next != null)
          Focus(
            focusNode: next,
            child: GestureDetector(
              onTap: next.requestFocus,
              child: const Text('Next'),
            ),
          ),
      ],
    ),
  );
}

Future<void> openPicker(
  WidgetTester tester,
  PickerController picker, {
  FocusNode? next,
}) async {
  await tester.pumpWidget(host(picker, next: next));
  await tester.tap(find.text('Choose'));
  await tester.pumpAndSettle();
  expect(tester.testTextInput.hasAnyClients, isTrue);
}

void main() {
  testWidgets('a newer host focus request wins while the editor mounts', (
    tester,
  ) async {
    final picker = projects();
    final previous = FocusNode();
    final next = FocusNode();
    addTearDown(previous.dispose);
    addTearDown(next.dispose);
    await tester.pumpWidget(host(picker, previous: previous, next: next));
    previous.requestFocus();
    await tester.pumpAndSettle();

    picker.apply(const OpenPicker());
    picker.apply(const Search('orb'));
    next.requestFocus();
    await tester.pumpAndSettle();

    expect(next.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.hasAnyClients, isFalse);
  });

  testWidgets(
    'programmatic open can move from a stationary sibling after filtering',
    (tester) async {
      final picker = projects();
      final previous = FocusNode();
      addTearDown(previous.dispose);
      await tester.pumpWidget(host(picker, previous: previous));
      previous.requestFocus();
      await tester.pumpAndSettle();

      picker.apply(const OpenPicker());
      picker.apply(const Search('orb'));
      await tester.pumpAndSettle();

      final editor = tester.widget<EditableText>(find.byType(EditableText));
      expect(editor.focusNode.hasPrimaryFocus, isTrue);
      expect(editor.controller.text, 'orb');
    },
  );

  testWidgets('bare editable inputs expose an enabled text field', (
    tester,
  ) async {
    await openPicker(tester, projects());

    expect(
      tester.getSemantics(find.byType(EditableText)),
      isSemantics(isTextField: true, hasEnabledState: true, isEnabled: true),
    );
  });

  testWidgets('a host can enter the picker and recover its trigger on Escape', (
    tester,
  ) async {
    final picker = projects();
    final trigger = FocusNode();
    addTearDown(trigger.dispose);
    await tester.pumpWidget(host(picker, trigger: trigger));
    trigger.requestFocus();
    await tester.pumpAndSettle();
    expect(trigger.hasPrimaryFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(trigger.skipTraversal, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(trigger.hasPrimaryFocus, isTrue);
    expect(trigger.skipTraversal, isFalse);

    picker.apply(const OpenPicker());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      Focus.withExternalFocusNode(focusNode: trigger, child: const SizedBox()),
    );
    trigger.requestFocus();
    await tester.pumpAndSettle();
    expect(trigger.hasPrimaryFocus, isTrue);
    expect(trigger.skipTraversal, isFalse);
  });

  final editor = find.byType(EditableText);

  testWidgets('arrows skip disabled rows and Enter commits once', (
    tester,
  ) async {
    final picker = projects();
    await openPicker(tester, picker);
    final events = <PickerTransition>[];
    picker.transitions.listen(events.add);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(picker.state.selected, {'orbit'});
    expect(picker.state.isOpen, isFalse);
    expect(events.map((event) => event.intent), [
      isA<MoveActive>(),
      isA<Commit>(),
    ]);
  });

  testWidgets(
    'holding Select toggles a tag only once and leaves editing active',
    (tester) async {
      final picker = projects(mode: PickerMode.multiple);
      await openPicker(tester, picker);
      final commits = <PickerTransition>[];
      picker.transitions.where((e) => e.intent is Commit).listen(commits.add);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(commits, isEmpty);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(commits.single.origin, Origin.keyboard);
      expect(picker.state.selected, {'atlas'});
      expect(
        tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
        isTrue,
      );
    },
  );

  testWidgets('Escape restores the opener and clears the filter', (
    tester,
  ) async {
    final picker = projects();
    await openPicker(tester, picker);
    await tester.enterText(editor, 'orb');
    await tester.pump();
    expect(find.text('Atlas'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editor, findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.text('Atlas'), findsOneWidget);
    expect(tester.widget<EditableText>(editor).controller.text, isEmpty);
  });

  for (final extent in [null, 48.0]) {
    final layout = extent == null ? 'eager' : 'lazy';
    testWidgets(
      '$layout pages measure the options and keep focus in the editor',
      (tester) async {
        final picker = projects();
        await tester.pumpWidget(host(picker, itemExtent: extent, height: 110));
        picker.apply(const OpenPicker());
        await tester.pumpAndSettle();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(picker.state.active, 'atlas');

        await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
        await tester.pumpAndSettle();
        expect(picker.state.active, 'orbit');
        expect(find.text('Orbit').hitTestable(), findsOneWidget);
        expect(
          tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
          isTrue,
        );
        expect(picker.state.selected, isEmpty);

        await tester.pumpWidget(host(picker, itemExtent: extent, height: 144));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
        expect(picker.state.active, 'atlas');
        await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(picker.state.selected, {'mesa'});
      },
    );

    testWidgets('a held press cannot run a replaced $layout command', (
      tester,
    ) async {
      final picker = projects(mode: PickerMode.command);
      await tester.pumpWidget(host(picker, itemExtent: extent));
      picker.apply(const OpenPicker());
      await tester.pumpAndSettle();

      final press = await tester.startGesture(
        tester.getCenter(find.text('Atlas')),
      );
      picker.replaceItems(const [Choice('atlas', 'Replacement')]);
      await tester.pumpAndSettle();
      await press.up();
      expect(picker.state.isOpen, isTrue);

      await tester.tap(find.text('Replacement'));
      expect(picker.state.isOpen, isFalse);
    });
  }

  testWidgets('a stale option cannot invoke a command with a recycled ID', (
    tester,
  ) async {
    final picker = projects(mode: PickerMode.command);
    await openPicker(tester, picker);
    final old = tester.getSemantics(find.bySemanticsLabel('Orbit'));
    final owner = old.owner!;
    picker.replaceItems(const [Choice('orbit', 'New command')]);

    owner.performAction(old.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(picker.state.isOpen, isTrue);
    expect(find.text('New command'), findsOneWidget);

    owner.performAction(old.id, SemanticsAction.tap);
    expect(picker.state.isOpen, isTrue);
  });

  testWidgets(
    'late results cannot replace the focused editor’s current match',
    (tester) async {
      final picker = projects();
      await openPicker(tester, picker);
      final editor = find.byType(EditableText);
      final originalFocus = tester.widget<EditableText>(editor).focusNode;

      await tester.enterText(editor, 'or');
      final earlier = Completer<List<Choice>>();
      final stale = picker.refreshItems(earlier.future);
      await tester.enterText(editor, 'me');
      final current = picker.refreshItems(
        Future.value(const [Choice('mercury', 'Mercury')]),
      );
      await tester.pumpAndSettle();
      expect(await current, ResultCode.changed);

      earlier.complete(const [Choice('orbit', 'Orbit')]);
      await tester.pumpAndSettle();
      expect(await stale, ResultCode.stale);
      expect(originalFocus.hasPrimaryFocus, isTrue);
      expect(tester.widget<EditableText>(editor).controller.text, 'me');
      expect(find.text('Mercury').hitTestable(), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(picker.state.selected, {'mercury'});
    },
  );

  testWidgets('refresh keeps the composing range and draft text intact', (
    tester,
  ) async {
    final picker = projects();
    await openPicker(tester, picker);
    const draft = TextEditingValue(
      text: 'orb',
      composing: TextRange(start: 0, end: 3),
      selection: TextSelection.collapsed(offset: 3),
    );
    tester.testTextInput.updateEditingValue(draft);
    await tester.pump();
    picker.replaceItems(const [
      Choice('orbit', 'Orbit'),
      Choice('nova', 'Nova'),
    ]);
    await tester.pumpAndSettle();
    final field = tester.widget<EditableText>(editor);
    expect(field.controller.value, draft);
    expect(field.focusNode.hasPrimaryFocus, isTrue);
    expect(picker.state.query.text, isEmpty);
    await tester.enterText(editor, 'orb');
    await tester.pumpAndSettle();
    expect(picker.state.visible.single.id, 'orbit');
  });

  testWidgets('only committed aliases match and keep the spoken label', (
    tester,
  ) async {
    final queries = <String>{};
    final picker = PickerController(
      const [Choice('fr', 'Paris'), Choice('jp', '東京')],
      matcher: (query, city) {
        queries.add(query.text);
        return query.matches(city) ||
            (city.id == 'jp' && query.matchesText('Tokyo'));
      },
    );
    addTearDown(picker.dispose);
    await openPicker(tester, picker);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'tok',
        composing: TextRange(start: 0, end: 3),
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    expect(queries, isEmpty);
    expect(picker.state.active, 'fr');

    await tester.enterText(editor, 'tokyo');
    await tester.pump();
    expect(queries, {'tokyo'});
    expect(picker.state.active, 'jp');
    expect(find.bySemanticsLabel('東京'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picker.state.selected, {'jp'});
  });

  testWidgets('a failed matcher restores the last committed editor text', (
    tester,
  ) async {
    final picker = PickerController(
      const [Choice('fr', 'Paris'), Choice('jp', 'Tokyo')],
      matcher: (query, city) {
        if (query.text == 'fail') {
          throw FormatException('Invalid alias');
        }
        return query.matches(city);
      },
    );
    addTearDown(picker.dispose);
    await openPicker(tester, picker);
    await tester.enterText(editor, 'tok');
    await tester.pump();

    await tester.enterText(editor, 'fail');
    expect(tester.takeException(), isA<FormatException>());
    await tester.pump();
    final field = tester.widget<EditableText>(editor);
    expect(field.controller.text, 'tok');
    expect(field.focusNode.hasFocus, isTrue);
    expect(picker.state.active, 'jp');

    await tester.enterText(editor, 'par');
    await tester.pump();
    expect(picker.state.active, 'fr');
  });

  testWidgets('IME edits reach the query only after composition ends', (
    tester,
  ) async {
    final picker = projects();
    await openPicker(tester, picker);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'orb',
        composing: TextRange(start: 0, end: 3),
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(picker.state.query.text, isEmpty);
    expect(picker.state.active, 'atlas');
    expect(picker.state.isOpen, isTrue);
    expect(picker.state.selected, isEmpty);

    await tester.enterText(editor, 'orb');
    await tester.pump();
    expect(picker.state.active, 'orbit');
  });

  for (final outside in [true, false]) {
    final gesture = outside ? 'Outside tap' : 'Tab';
    testWidgets('$gesture dismisses without stealing destination focus', (
      tester,
    ) async {
      final next = FocusNode();
      addTearDown(next.dispose);
      final picker = projects();
      await openPicker(tester, picker, next: next);

      if (outside) {
        await tester.tap(find.text('Next'));
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      }
      await tester.pumpAndSettle();

      expect(picker.state.isOpen, isFalse);
      expect(next.hasPrimaryFocus, isTrue);
    });
  }

  testWidgets('Shift+Tab leaves the entire picker in one step', (tester) async {
    final previous = FocusNode();
    final next = FocusNode();
    addTearDown(previous.dispose);
    addTearDown(next.dispose);
    final picker = projects();
    await tester.pumpWidget(host(picker, previous: previous, next: next));
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();

    expect(picker.state.isOpen, isFalse);
    expect(previous.hasPrimaryFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
      isTrue,
    );
  });

  testWidgets('a distant option mounts without building the entire list', (
    tester,
  ) async {
    final picker = PickerController(
      List.generate(2000, (i) => Choice('$i', 'Row $i')),
    );
    addTearDown(picker.dispose);
    var builds = 0;
    await tester.pumpWidget(
      host(picker, itemExtent: 48, onBuildOption: () => builds++),
    );
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    expect(builds, lessThan(50));
    expect(find.text('Row 1999'), findsNothing);

    builds = 0;
    picker.apply(const MoveActive(by: 1999));
    await tester.pumpAndSettle();
    expect(builds, lessThan(50));
    expect(find.text('Row 0'), findsNothing);
    expect(find.text('Row 1999').hitTestable(), findsOneWidget);
    expect(
      tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
      isTrue,
    );

    await tester.enterText(editor, '1999');
    await tester.pumpAndSettle();
    expect(find.text('Row 1999').hitTestable(), findsOneWidget);
    await tester.enterText(editor, '');
    await tester.pumpAndSettle();
    expect(find.text('Row 1999').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picker.state.selected, {'1999'});
  });

  testWidgets(
    'a mounted lazy row follows its ID through filtering and reorder',
    (tester) async {
      final picker = projects()..apply(const OpenPicker());
      await tester.pumpWidget(host(picker, itemExtent: 48, height: 240));
      await tester.pumpAndSettle();
      final mesa = tester.element(find.text('Mesa'));

      picker.apply(const Search('a'));
      await tester.pumpAndSettle();
      expect(tester.element(find.text('Mesa')), same(mesa));
      expect(picker.state.visibleIndexOf('mesa'), 1);

      picker.replaceItems([
        picker.items[3],
        ...picker.items.take(3),
        picker.items.last,
      ]);
      await tester.pumpAndSettle();
      expect(tester.element(find.text('Mesa')), same(mesa));
      expect(picker.state.visibleIndexOf('mesa'), 0);
      expect(find.text('Lumen'), findsNothing);
      await tester.tap(find.text('Mesa'));
      await tester.pumpAndSettle();
      expect(picker.state.selected, {'mesa'});
    },
  );

  testWidgets(
    'switching lazy and eager layouts preserves the filtered cursor',
    (tester) async {
      final picker = projects()
        ..apply(const OpenPicker())
        ..apply(const Search('a'))
        ..apply(const MoveActive(by: 2));
      for (final extent in [48.0, null, 48.0]) {
        await tester.pumpWidget(host(picker, itemExtent: extent, height: 48));
        await tester.pumpAndSettle();
        expect(picker.state.active, 'nova');
        expect(find.text('Nova').hitTestable(), findsOneWidget);
      }
    },
  );

  testWidgets('a lazy picker reveals the cursor after resizing and scrolling', (
    tester,
  ) async {
    final picker = projects();
    picker.apply(const OpenPicker());
    picker.apply(const MoveActive(by: 3));
    await tester.pumpWidget(host(picker, itemExtent: 48));
    await tester.pumpAndSettle();
    expect(find.text('Nova').hitTestable(), findsOneWidget);

    await tester.pumpWidget(host(picker, itemExtent: 48, height: 48));
    await tester.pumpAndSettle();
    expect(find.text('Nova').hitTestable(), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.text('Nova').hitTestable(), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('Nova').hitTestable(), findsOneWidget);
    expect(picker.state.active, 'nova');
  });

  testWidgets('changing row layout and controller discards old indices', (
    tester,
  ) async {
    final picker = projects();
    picker.apply(const OpenPicker());
    picker.apply(const MoveActive(by: 3));
    await tester.pumpWidget(host(picker));
    await tester.pumpAndSettle();

    await tester.pumpWidget(host(picker, itemExtent: 48, height: 48));
    await tester.pumpAndSettle();
    expect(find.text('Nova').hitTestable(), findsOneWidget);

    final replacement = PickerController(const [
      Choice('nova', 'First'),
      Choice('last', 'Last'),
    ]);
    addTearDown(replacement.dispose);
    replacement.apply(const OpenPicker());
    await tester.pumpWidget(host(replacement, itemExtent: 48, height: 48));
    await tester.pumpAndSettle();
    expect(find.text('First').hitTestable(), findsOneWidget);

    replacement.apply(const MoveActive(by: 1));
    await tester.pumpWidget(host(replacement, height: 48));
    await tester.pumpAndSettle();
    expect(find.text('Last').hitTestable(), findsOneWidget);
    expect(
      tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
      isTrue,
    );
  });

  testWidgets('lazy disabled matches keep their label and reject activation', (
    tester,
  ) async {
    final picker = projects();
    await tester.pumpWidget(host(picker, itemExtent: 48));
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.enterText(editor, 'lum');
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.bySemanticsLabel('Lumen')),
      isSemantics(hasEnabledState: true, isEnabled: false, hasTapAction: false),
    );
    await tester.tap(find.text('Lumen'));
    await tester.pumpAndSettle();
    expect(picker.state.active, isNull);
    expect(picker.state.selected, isEmpty);
    expect(picker.state.isOpen, isTrue);
  });

  testWidgets('a boundary arrow reveals the scrolled-away first option', (
    tester,
  ) async {
    final picker = projects();
    await openPicker(tester, picker);
    final revision = picker.state.revision;
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    expect(find.text('Atlas').hitTestable(), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();

    expect(find.text('Atlas').hitTestable(), findsOneWidget);
    expect(picker.state.revision, revision);
    expect(picker.state.active, 'atlas');
    expect(tester.testTextInput.hasAnyClients, isTrue);
  });

  testWidgets('keyboard navigation reveals a clipped option', (tester) async {
    final picker = projects();
    await openPicker(tester, picker);
    expect(find.text('Nova').hitTestable(), findsNothing);

    for (var step = 0; step < 3; step++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }

    expect(picker.state.active, 'nova');
    expect(find.text('Nova').hitTestable(), findsOneWidget);
  });

  testWidgets('semantic and pointer activation keep multiple selection open', (
    tester,
  ) async {
    final picker = projects(mode: PickerMode.multiple);
    await openPicker(tester, picker);
    final origins = <Origin>[];
    picker.transitions.listen((event) => origins.add(event.origin));

    await tester.tap(find.text('Lumen'));
    await tester.tap(find.text('Atlas'));
    await tester.pumpAndSettle();
    final orbit = tester.getSemantics(find.bySemanticsLabel('Orbit'));
    orbit.owner!.performAction(orbit.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(
      find.semantics.descendant(
        of: find.semantics.byFlag(SemanticsFlag.isButton),
        matching: find.semantics.byFlag(SemanticsFlag.isTextField),
      ),
      findsNothing,
      reason: 'the editor is beside the trigger, not in it',
    );

    expect(origins, [Origin.pointer, Origin.accessibility]);
    expect(picker.state.selected, {'atlas', 'orbit'});
    expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
  });

  testWidgets('software submit invokes a filtered command once', (
    tester,
  ) async {
    final picker = projects(mode: PickerMode.command);
    await openPicker(tester, picker);
    await tester.enterText(editor, 'orb');
    final events = <PickerTransition>[];
    picker.transitions.listen(events.add);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(events.single.committed, 'orbit');
    expect(picker.state.isOpen, isFalse);
  });

  testWidgets('replacement and disposal detach the previous controller', (
    tester,
  ) async {
    final previous = projects();
    final current = projects();
    await openPicker(tester, previous);
    await tester.enterText(editor, 'orb');

    current.apply(const OpenPicker());
    current.apply(const Search('mesa'));
    await tester.pumpWidget(host(current));
    await tester.pumpAndSettle();

    previous.apply(const DismissPicker());
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.widget<EditableText>(editor).controller.text, 'mesa');
    await tester.pumpWidget(const SizedBox());
    current.apply(const DismissPicker());
    expect(tester.takeException(), isNull);
  });
}
