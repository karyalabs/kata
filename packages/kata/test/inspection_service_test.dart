@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:kata/inspection.dart';
import 'package:kata/inspection_service.dart';
import 'package:test/test.dart';

typedef _Json = Map<String, dynamic>;

// Registration persists for the lifetime of an isolate. Start a fresh VM
// for each build configuration and verify its actual extensionRPCs list.
Future<_Json> _probe({String? define}) async {
  final library = await Isolate.resolvePackageUri(
    Uri.parse('package:kata/inspection_service.dart'),
  );
  final probe = library!.resolve('../test/support/inspection_probe.dart');
  final result = await Process.run('dart', [
    '--enable-vm-service=0',
    if (define != null) '-D$define=true',
    probe.toFilePath(),
  ]);
  expect(result.exitCode, 0, reason: result.stderr.toString());
  final output = const LineSplitter().convert(result.stdout as String);
  final report = output.singleWhere((line) => line.startsWith('{'));
  expect(report.toLowerCase(), isNot(contains('private')));
  return jsonDecode(report) as _Json;
}

void main() {
  test('a second host cannot replace a live inspector', () {
    final first = InteractionInspector();
    final second = InteractionInspector();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    final disconnect = exposeInspection(first)!;
    addTearDown(disconnect);
    expect(() => exposeInspection(second), throwsStateError);
  });

  test(
    'the VM exposes only live targets and redacted, read-only state',
    () async {
      final report = await _probe();
      expect(report['before'], isFalse);
      expect(report['after'], isTrue);
      expect(report['attached'], isTrue);
      const listing = {
        'type': 'KataInspection',
        'version': 1,
        'session': 1,
        'targets': [1],
        'focusedTarget': 1,
        'supportsSummary': true,
      };
      expect(report['listing'], listing);
      expect(report['unfocused'], {...listing, 'focusedTarget': null});
      expect(report['withBrokenReader'], {
        ...listing,
        'targets': [1, 2],
      });

      final snapshot = (report['read'] as _Json)['snapshot'] as _Json;
      expect(snapshot, report['local']);
      expect(snapshot['kind'], 'single');
      expect(snapshot['active'], 1);
      expect(snapshot['hasFocus'], isTrue);
      expect(snapshot['actions'], isNotEmpty);
      expect(snapshot['history'], hasLength(2));
      expect((report['blurred'] as _Json)['snapshot'], {
        ...snapshot,
        'hasFocus': false,
      });

      final summary = (report['summary'] as _Json)['snapshot'] as _Json;
      expect(summary['hasFocus'], snapshot['hasFocus']);
      expect(summary['history'], snapshot['history']);
      expect(summary['active'], snapshot['active']);
      expect(snapshot['activePosition'], 1);
      expect(summary['activePosition'], snapshot['activePosition']);
      expect(summary['selectedCount'], 0);
      expect(summary['activeSelected'], isFalse);
      expect(summary['visibleCount'], 1);
      expect(summary.containsKey('visible'), isFalse);
      expect((report['invalidSummary'] as _Json)['code'], -32602);
      expect((report['staleSummary'] as _Json)['snapshot'], isNull);
      final grouped = (report['grouped'] as _Json)['snapshot'] as _Json;
      expect(grouped['kind'], 'grouped');
      expect(grouped['grouped'], {
        'groupCount': 1,
        'group': 1,
        'item': 1,
        'itemCount': 1,
      });
      _checkLargeList(report['large'] as _Json);

      expect((report['extra'] as _Json)['code'], -32602);
      expect((report['broken'] as _Json)['code'], -32000);
      expect((report['disposed'] as _Json)['targets'], isEmpty);
      expect(report['offline'], {
        ...listing,
        'session': null,
        'targets': <int>[],
        'focusedTarget': null,
      });
      expect((report['stale'] as _Json)['snapshot'], isNull);
      final reconnected = report['reconnected'] as _Json;
      expect(reconnected['session'], 2);
      expect(reconnected['targets'], [1]);
    },
  );

  for (final flag in ['dart.vm.profile', 'dart.vm.product']) {
    test('$flag excludes service registration', () async {
      expect(await _probe(define: flag), {
        'before': false,
        'after': false,
        'attached': false,
      });
    });
  }
}

void _checkLargeList(_Json measurement) {
  final result = measurement['result'] as _Json;
  final snapshot = result['snapshot'] as _Json;
  expect(measurement['summaryBytes'], lessThan(2000));
  expect(measurement['fullBytes'], greaterThan(100000));
  expect(snapshot.containsKey('visible'), isFalse);
  expect(snapshot['visibleCount'], 10000);
  expect(snapshot['active'], 9999);
  expect(snapshot['activePosition'], 9999);
  expect(snapshot['anchorPosition'], 1);
  expect(snapshot['activeSelected'], isTrue);
  expect(snapshot['anchor'], 1);
  expect(snapshot['selectedCount'], 5000);
  expect(snapshot['selected'], [1, 3, 5, 7, 9]);

  final edited = (measurement['edited'] as _Json)['snapshot'] as _Json;
  expect(edited['revision'], (snapshot['revision'] as int) + 1);
  expect(edited['activePosition'], 9997);
  expect(edited['activeSelected'], isTrue);
  expect(edited['selectedCount'], 4999);
  expect(edited['selected'], snapshot['selected']);
  expect(measurement['fullSelected'], 4999);
  expect(measurement['fullVisible'], 10000);

  final actions = (snapshot['actions'] as List).cast<_Json>();
  final select = actions.singleWhere((action) => action['name'] == 'select');
  expect(select['targetCount'], 5000);
  expect(select['targets'], [1, 3, 5, 7, 9]);
  final clear = actions.singleWhere((action) => action['name'] == 'clear');
  expect(clear['targetCount'], 0);
  expect(clear['targets'], isEmpty);
}
