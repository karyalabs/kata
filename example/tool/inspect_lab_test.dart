// Run with the VM service and KATA_INSPECT enabled, as in tool/check.sh.
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kata_lab/main.dart' as lab;

// Flutter tests ordinarily replace HTTP with a fake client. This probe only
// connects to the VM service provided by the current test process.
class _LocalService extends HttpOverrides {}

Future<Map<String, dynamic>> _read([
  Map<String, String> params = const {},
]) async {
  final service = (await Service.getInfo()).serverUri;
  if (service == null ||
      InternetAddress.tryParse(service.host)?.isLoopback != true) {
    throw StateError('Run flutter test with --enable-vmservice on loopback');
  }
  final uri = service
      .resolve('ext.kata.inspect')
      .replace(
        queryParameters: {
          'isolateId': Service.getIsolateId(Isolate.current)!,
          ...params,
        },
      );
  final client = _LocalService().createHttpClient(null);
  try {
    final request = await client.getUrl(uri);
    final response = await request.close().timeout(const Duration(seconds: 5));
    final body = await utf8.decoder.bind(response).join();
    final envelope = jsonDecode(body) as Map<String, dynamic>;
    return envelope['result'] as Map<String, dynamic>;
  } finally {
    client.close(force: true);
  }
}

void main() {
  // The VM delivers extension callbacks asynchronously in the registration
  // zone. Keep that zone running while the HTTP client waits for the result.
  LiveTestWidgetsFlutterBinding();
  testWidgets('the VM exposes real lab selections only while connected', (
    tester,
  ) async {
    lab.main();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      final listing = await _read();
      final targets = listing['targets'] as List<dynamic>;
      expect(targets, hasLength(4));
      final frames = <Map<String, dynamic>>[];
      for (final target in targets) {
        final result = await _read({
          'session': '${listing['session']}',
          'target': '$target',
        });
        frames.add(result['snapshot'] as Map<String, dynamic>);
      }
      final list = frames.singleWhere((frame) => frame['hasFocus'] == true);
      expect(listing['focusedTarget'], list['target']);
      expect(list['kind'], 'selection');
      expect(list['selected'], [1]);
      expect(jsonEncode(frames).toLowerCase(), isNot(contains('atlas')));
    });
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final listing = await _read();
      expect(listing['focusedTarget'], isNull);
    });

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      final listing = await _read();
      expect(listing['session'], isNull);
      expect(listing['targets'], isEmpty);
    });
  });
}
