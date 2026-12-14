import 'dart:ui' show SemanticsAction;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/main.dart';

void main() {
  Future<void> openCatalog(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(640, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const Lab());
    await tester.pumpAndSettle();
    await tester.tap(find.text('TV lab'));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  void expectCursor(WidgetTester tester, String title) {
    final card = find.bySemanticsLabel(title);
    expect(card.hitTestable(), findsOneWidget);
    expect(
      tester.getSemantics(card),
      matchesSemantics(
        label: title,
        isFocused: true,
        isFocusable: true,
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
  }

  testWidgets(
    'saving changes what a card announces without replacing its source row',
    (tester) async {
      await openCatalog(tester);
      final source = tester
          .widgetList<KataList>(find.byType(KataList))
          .firstWhere((list) => list.controller.state.active == 'Sunward')
          .controller;
      final title = tester.getSemantics(find.bySemanticsLabel('Night Swim'));
      title.owner!.performAction(title.id, SemanticsAction.focus);
      await tester.pumpAndSettle();
      expectCursor(tester, 'Night Swim');
      final before = source.state;

      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.enter);
      expectCursor(tester, 'Night Swim, saved');
      expect(source.state, same(before));
      await press(tester, LogicalKeyboardKey.arrowDown);
      expectCursor(tester, 'Night Swim, saved in My list');
      await press(tester, LogicalKeyboardKey.delete);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expectCursor(tester, 'Night Swim');
      expect(source.state, same(before));
    },
  );

  testWidgets('the exit button is separate from the catalog shelves', (
    tester,
  ) async {
    await openCatalog(tester);
    final exit = tester.getSemantics(find.bySemanticsLabel('Exit TV lab'));
    expect(
      exit,
      isSemantics(label: 'Exit TV lab', isButton: true, hasTapAction: true),
    );
    expect(exit.childrenCount, 0);
    exit.owner!.performAction(exit.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(find.text('TV lab'), findsOneWidget);
  });

  testWidgets('each shelf remembers its cursor and reveals clipped titles', (
    tester,
  ) async {
    await openCatalog(tester);
    expectCursor(tester, 'Sunward');
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectCursor(tester, 'Night Swim');
    await press(tester, LogicalKeyboardKey.end);
    expectCursor(tester, 'Halcyon');
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectCursor(tester, 'Monsoon');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expectCursor(tester, 'Halcyon');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectCursor(tester, 'Monsoon');
    for (var i = 0; i < 3; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    expectCursor(tester, 'Blue Hour');
  });

  testWidgets(
    'Select opens details and platform Back restores the same title',
    (tester) async {
      await openCatalog(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      final activate = defaultTargetPlatform == TargetPlatform.android
          ? LogicalKeyboardKey.select
          : LogicalKeyboardKey.enter;
      await press(tester, activate);
      expect(find.text('Back to titles'), findsOneWidget);
      expect(find.text('Night Swim'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expectCursor(tester, 'Night Swim');
      await press(tester, LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.browserBack,
        platform: 'web',
      );
      await tester.pumpAndSettle();
      if (defaultTargetPlatform == TargetPlatform.android) {
        // The Fire TV remote sends a key event followed by a route pop.
        expect(find.text('Back to titles'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expectCursor(tester, 'Night Swim');
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('Selection lab'), findsOneWidget);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'Fire TV keeps complete shelves and cards inside the safe frame',
    (tester) async {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(1920, 1080);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const Lab());
      await tester.pumpAndSettle();
      await tester.tap(find.text('TV lab'));
      await tester.pumpAndSettle();

      void expectInside(String title, String heading) {
        expectCursor(tester, title);
        final tile = tester.getRect(find.bySemanticsLabel(title));
        final label = tester.getRect(find.text(heading));
        expect(tile.left, greaterThanOrEqualTo(48));
        expect(tile.right, lessThanOrEqualTo(912));
        expect(tile.bottom, lessThanOrEqualTo(513));
        expect(label.top, greaterThanOrEqualTo(27));
        expect(label.bottom, lessThan(tester.getTopLeft(find.text(title)).dy));
      }

      expectInside('Sunward', 'Continue watching');
      final start = tester.getTopLeft(find.text('Continue watching'));
      await press(tester, LogicalKeyboardKey.end);
      expectInside('Halcyon', 'Continue watching');
      for (var i = 0; i < 3; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expectInside('Blue Hour', 'Late night');
      expect(tester.getTopLeft(find.text('Late night')).dx, start.dx);
      for (var i = 0; i < 3; i++) {
        await press(tester, LogicalKeyboardKey.arrowUp);
      }
      expectInside('Halcyon', 'Continue watching');
    },
  );

  Future<void> toggleSaved(WidgetTester tester) async {
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.select);
  }

  testWidgets(
    'removing a shelf restores the remembered title in its successor',
    (tester) async {
      await openCatalog(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expectCursor(tester, 'Monsoon');

      await press(tester, LogicalKeyboardKey.arrowUp);
      expectCursor(tester, 'Night Swim');
      await toggleSaved(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expectCursor(tester, 'Night Swim, saved in My list');

      await toggleSaved(tester);
      expect(find.text('My list'), findsNothing);
      expectCursor(tester, 'Monsoon');
    },
  );

  testWidgets('the last removal transfers focus and the shelf can return', (
    tester,
  ) async {
    await openCatalog(tester);
    await toggleSaved(tester);
    expect(find.text('My list'), findsOneWidget);
    expectCursor(tester, 'Sunward, saved');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectCursor(tester, 'Sunward, saved in My list');
    await press(tester, LogicalKeyboardKey.select);
    expectCursor(tester, 'Remove from my list');
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('My list'), findsNothing);
    expectCursor(tester, 'After Rain');

    await toggleSaved(tester);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.delete);
    expect(find.text('My list'), findsNothing);
    expectCursor(tester, 'After Rain');
  });

  testWidgets('removing a saved title keeps its neighbor in the same shelf', (
    tester,
  ) async {
    await openCatalog(tester);
    await toggleSaved(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await toggleSaved(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await toggleSaved(tester);
    expect(find.text('My list'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Night Swim'), findsOneWidget);
    expectCursor(tester, 'Remove from my list');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectCursor(tester, 'Back to titles');
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.delete);
    expectCursor(tester, 'After Rain');
  });
}
