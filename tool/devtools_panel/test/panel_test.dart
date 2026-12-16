import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:kata_devtools/panel.dart';
import 'package:material_ui/material_ui.dart';

const _items = [Choice('secret', 'Hidden name'), Choice('other', 'Other')];
const _header = {'type': 'KataInspection', 'version': 1};

Future<void> _show(WidgetTester tester, Request request) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: InspectionPanel(request: request)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late InteractionInspector inspector;
  late SelectionController list;
  late PickerController picker;

  setUp(() {
    inspector = InteractionInspector();
    list = SelectionController(_items);
    picker = PickerController(_items, mode: PickerMode.multiple);
  });

  tearDown(() {
    inspector.dispose();
    list.dispose();
    picker.dispose();
  });

  Future<Map<String, dynamic>> request(Map<String, String> parameters) async {
    if (parameters.isEmpty) {
      return {..._header, 'session': 7, 'targets': inspector.targets};
    }
    final id = int.parse(parameters['target']!);
    return {..._header, 'snapshot': inspector.read(id)?.toJson()};
  }

  testWidgets('grouped positions update when no choices remain', (
    tester,
  ) async {
    final cursor = GroupedCursor([
      ChoiceGroup(id: 'empty', label: 'Empty', items: const []),
      ChoiceGroup(id: 'secret', label: 'Private', items: _items),
    ]);
    addTearDown(cursor.dispose);
    inspector.watchGrouped(cursor);
    await _show(tester, request);

    expect(find.text('Grouped list'), findsOneWidget);
    expect(find.textContaining('2 groups'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.text('Selected'), findsNothing);
    expect(find.text('Recent activity'), findsNothing);

    cursor.replaceGroups([]);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('No enabled choices.'), findsOneWidget);
    expect(find.text('None'), findsNWidgets(2));
  });

  testWidgets('the cursor and range anchor can move independently', (
    tester,
  ) async {
    inspector.watchSelection(list);
    list.apply(const Toggle('secret'));
    list.apply(const MoveActive(by: 1));
    await _show(tester, request);

    expect(find.text('Range anchor'), findsOneWidget);
    expect(find.text('#1'), findsNWidgets(2));
    expect(find.text('#2 · unselected'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);

    list.apply(const SelectAll());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.text('#2 · selected'), findsOneWidget);
    expect(find.text('None'), findsOneWidget);
    expect(find.text('#1, #2'), findsOneWidget);
  });

  testWidgets('reordering updates rows without renumbering choices', (
    tester,
  ) async {
    inspector.watchSelection(list);
    list.apply(const Toggle('secret'));
    list.apply(const MoveActive(by: 1));
    list.replaceItems(_items.reversed);
    await _show(tester, request);
    final active = find
        .ancestor(of: find.text('Active choice'), matching: find.byType(Column))
        .first;
    final anchor = find
        .ancestor(of: find.text('Range anchor'), matching: find.byType(Column))
        .first;
    expect(
      find.descendant(of: active, matching: find.text('Row 1 of 2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: anchor, matching: find.text('Row 2 of 2')),
      findsOneWidget,
    );
    expect(find.text('#2 · unselected'), findsOneWidget);
  });

  testWidgets(
    'an older full response can locate a filtered result in a narrow panel',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(260, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      inspector.watchPicker(picker);
      picker.apply(const OpenPicker());
      picker.apply(const Search('Other'));
      await _show(tester, (params) async {
        final reply = await request(params);
        (reply['snapshot'] as Map?)?.remove('activePosition');
        return reply;
      });
      expect(find.text('#2 · unselected'), findsOneWidget);
      expect(find.text('Row 1 of 1'), findsOneWidget);
      picker.apply(const Search('missing'));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.textContaining('Row '), findsNothing);
    },
  );

  testWidgets('summary reads preserve totals and fall back on older services', (
    tester,
  ) async {
    final id = inspector.watchSelection(list);
    final reads = <Map<String, String>>[];
    var supportsSummary = true;
    var reportsMembership = true;
    await _show(tester, (params) async {
      final result = await request(params);
      if (params.isEmpty) {
        return {...result, if (supportsSummary) 'supportsSummary': true};
      }
      reads.add(params);
      if (!supportsSummary) {
        return result;
      }
      final snapshot = inspector.read(id)!.toJson()
        ..remove('visible')
        ..remove('activePosition');
      return {
        ..._header,
        'snapshot': {
          ...snapshot,
          'visibleCount': 10000,
          'active': 9000,
          if (reportsMembership) 'activeSelected': true,
          if (reportsMembership) 'activePosition': 42,
          'selectedCount': 12,
          'selected': [2, 3, 4, 5, 6],
          'actions': [
            {
              'name': 'select',
              'targets': [1, 2, 3, 4, 5],
              'targetCount': 9999,
            },
            {'name': 'clear', 'targets': <int>[], 'targetCount': 0},
          ],
        },
      };
    });

    expect(reads.single, {'session': '7', 'target': '1', 'summary': 'true'});
    expect(find.textContaining('10000 visible'), findsOneWidget);
    expect(find.text('#2, #3, #4, #5, #6 +7'), findsOneWidget);
    expect(find.text('select  #1, #2, #3, #4, #5 +9994'), findsOneWidget);
    expect(find.text('clear'), findsOneWidget);

    expect(find.text('#9000 · selected'), findsOneWidget);
    expect(find.text('Row 42 of 10000'), findsOneWidget);

    // An older, truncated summary does not prove that a row is unselected.
    reportsMembership = false;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('#9000'), findsOneWidget);
    expect(find.textContaining('Row '), findsNothing);

    supportsSummary = false;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(reads.last, {'session': '7', 'target': '1'});
    expect(find.textContaining('2 visible'), findsOneWidget);
    expect(find.text('#1 · unselected'), findsOneWidget);
    expect(find.text('select  #1, #2'), findsOneWidget);
  });

  testWidgets(
    'follow focus reads one snapshot and keeps the last target between controls',
    (tester) async {
      final first = inspector.watchSelection(list);
      final second = inspector.watchPicker(picker);
      int? focused = second;
      final reads = <String>[];
      await _show(tester, (params) async {
        final result = await request(params);
        if (params.isEmpty) {
          return {...result, 'focusedTarget': focused};
        }
        reads.add(params['target']!);
        return result;
      });
      expect(find.text('Multi-select picker'), findsOneWidget);
      expect(find.text('Range anchor'), findsNothing);
      expect(reads, ['$second']);

      for (final next in [null, 999, first]) {
        focused = next;
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
      }
      expect(reads, ['$second', '$second', '$second', '$first']);
      expect(find.text('Selection'), findsOneWidget);
    },
  );

  testWidgets('pinning, following and detaching work while polling is paused', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(260, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    inspector.watchSelection(list);
    final second = inspector.watchPicker(picker);
    await _show(tester, (params) async {
      final result = await request(params);
      return {...result, if (params.isEmpty) 'focusedTarget': second};
    });
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Target 1'));
    await tester.pumpAndSettle();
    expect(find.text('Selection'), findsOneWidget);
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('Selection'), findsOneWidget);

    await tester.tap(find.text('Follow focus'));
    await tester.pumpAndSettle();
    expect(find.text('Multi-select picker'), findsOneWidget);
    await tester.tap(find.text('Target 2'));
    await tester.pumpAndSettle();
    inspector.detach(second);
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('Selection'), findsOneWidget);
    expect(tester.widget<FilterChip>(find.byType(FilterChip)).selected, isTrue);
  });

  testWidgets('a pin made during a delayed read cannot cross sessions', (
    tester,
  ) async {
    inspector.watchSelection(list);
    inspector.watchPicker(picker);
    final waiting = Completer<void>();
    var session = 7;
    await _show(tester, (params) async {
      if (session == 8) {
        await waiting.future;
      }
      final result = await request(params);
      return {
        ...result,
        if (params.isEmpty) ...{'session': session, 'focusedTarget': 1},
      };
    });
    session = 8;
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Target 2'));
    waiting.complete();
    await tester.pumpAndSettle();
    expect(find.text('Selection'), findsOneWidget);
    expect(tester.widget<FilterChip>(find.byType(FilterChip)).selected, isTrue);
  });

  testWidgets(
    'reenabling follow during a delayed snapshot honors the latest choice',
    (tester) async {
      inspector.watchSelection(list);
      final second = inspector.watchPicker(picker);
      final waiting = Completer<void>();
      var hold = false;
      await _show(tester, (params) async {
        if (hold && params.isNotEmpty) {
          await waiting.future;
        }
        final result = await request(params);
        return {...result, if (params.isEmpty) 'focusedTarget': second};
      });
      hold = true;
      await tester.tap(find.text('Target 1'));
      await tester.pump();
      await tester.tap(find.text('Follow focus'));
      waiting.complete();
      await tester.pumpAndSettle();
      expect(find.text('Multi-select picker'), findsOneWidget);
      expect(
        tester.widget<FilterChip>(find.byType(FilterChip)).selected,
        isTrue,
      );
    },
  );

  testWidgets('focus refreshes without a new controller revision', (
    tester,
  ) async {
    var focused = false;
    inspector.watchSelection(list, readFocus: () => focused);
    list.apply(const Select('secret'));
    await _show(tester, request);
    expect(find.text('Outside'), findsOneWidget);
    expect(find.text('Follow focus'), findsNothing);
    expect(find.text('changed'), findsOneWidget);
    expect(find.textContaining('Hidden name'), findsNothing);

    focused = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Inside'), findsOneWidget);
    expect(find.textContaining('Revision 1'), findsOneWidget);
  });

  testWidgets(
    'switching targets reads only the chosen snapshot and falls back on detach',
    (tester) async {
      inspector.watchSelection(list);
      final id = inspector.watchPicker(picker);
      picker.apply(const OpenPicker());
      picker.apply(const Search('private query'));
      final requests = <Map<String, String>>[];
      await _show(tester, (parameters) {
        requests.add(parameters);
        return request(parameters);
      });
      expect(find.text('Unknown'), findsOneWidget);

      await tester.tap(find.text('Target 2'));
      await tester.pumpAndSettle();
      expect(requests, [
        <String, String>{},
        {'session': '7', 'target': '1'},
        <String, String>{},
        {'session': '7', 'target': '2'},
      ]);
      expect(find.text('Multi-select picker'), findsOneWidget);
      expect(find.textContaining('private query'), findsNothing);
      expect(
        tester.getTopLeft(find.text('search').last).dy,
        lessThan(tester.getTopLeft(find.text('open')).dy),
      );

      inspector.detach(id);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Selection'), findsOneWidget);
      expect(find.text('Target 2'), findsNothing);
    },
  );

  testWidgets('a target click during polling survives the pending read', (
    tester,
  ) async {
    inspector.watchSelection(list);
    inspector.watchPicker(picker);
    final waiting = Completer<void>();
    var hold = false;
    await _show(tester, (parameters) async {
      if (hold) {
        await waiting.future;
      }
      return request(parameters);
    });

    hold = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Target 2'));
    waiting.complete();
    await tester.pumpAndSettle();
    expect(find.text('Multi-select picker'), findsOneWidget);
  });

  testWidgets(
    'a paused narrow panel accepts manual reads and resumes polling',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(260, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _show(tester, request);
      expect(find.textContaining('No live targets'), findsOneWidget);
      await tester.tap(find.text('Pause'));
      await tester.pumpAndSettle();

      inspector.watchSelection(list);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Selection'), findsNothing);
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text('Selection'), findsOneWidget);

      inspector.dispose();
      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No live targets'), findsOneWidget);
    },
  );

  testWidgets('missing services and inactive sessions clear stale activity', (
    tester,
  ) async {
    inspector.watchSelection(list);
    var calls = 0;
    await _show(tester, (parameters) async {
      if (parameters.isEmpty) {
        calls++;
      }
      if (calls == 2) {
        throw StateError('private connection details');
      }
      if (calls == 3) {
        return {..._header, 'session': null, 'targets': <int>[]};
      }
      return request(parameters);
    });
    expect(find.text('Selection'), findsOneWidget);

    for (final text in [
      'Inspection unavailable',
      'No inspector attached',
      'Selection',
    ]) {
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      if (text != 'Selection') {
        expect(find.text('Selection'), findsNothing);
      }
    }
  });
}
