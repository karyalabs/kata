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
