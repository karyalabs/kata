import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';

import 'package:kata/inspection.dart';
import 'package:kata/inspection_service.dart';
import 'package:kata/kata.dart';

const _method = 'ext.kata.inspect';

Future<void> main() async {
  final info = await Service.getInfo();
  final vm = _VmClient(info.serverUri!, Service.getIsolateId(Isolate.current)!);
  final inspector = InteractionInspector();
  try {
    final before = await vm.registered();
    final disconnect = exposeInspection(inspector);
    final report = <String, Object?>{
      'before': before,
      'after': await vm.registered(),
      'attached': disconnect != null,
    };
    if (disconnect != null) {
      await _exercise(vm, inspector, disconnect, report);
    }
    stdout.writeln(jsonEncode(report));
  } finally {
    inspector.dispose();
    vm.close();
  }
}

Future<void> _exercise(
  _VmClient vm,
  InteractionInspector inspector,
  void Function() disconnect,
  Map<String, Object?> report,
) async {
  final picker = PickerController(const [
    Choice('private-id', 'Private label'),
  ]);
  var focused = true;
  final id = inspector.watchPicker(picker, readFocus: () => focused);
  picker.apply(const OpenPicker());
  picker.apply(const Search('Private'));

  final listing = await vm.invoke(_method);
  report['listing'] = listing['result'];
  final session = (listing['result'] as Map<String, dynamic>)['session'];
  final params = {'session': '$session', 'target': '$id'};
  report['local'] = inspector.read(id)!.toJson();
  report['read'] = (await vm.invoke(_method, params))['result'];
  report['summary'] = (await vm.invoke(_method, {
    ...params,
    'summary': 'true',
  }))['result'];
  report['invalidSummary'] = (await vm.invoke(_method, {
    ...params,
    'summary': 'unexpected',
  }))['error'];
  focused = false;
  report['unfocused'] = (await vm.invoke(_method))['result'];
  report['blurred'] = (await vm.invoke(_method, params))['result'];
  report['extra'] = (await vm.invoke(_method, {
    ...params,
    'action': 'commit',
  }))['error'];

  final broken = inspector.watchPicker(
    picker,
    readFocus: () => throw StateError('Private error'),
  );
  focused = true;
  report['withBrokenReader'] = (await vm.invoke(_method))['result'];
  report['broken'] = (await vm.invoke(_method, {
    ...params,
    'target': '$broken',
  }))['error'];
  inspector.detach(broken);
  picker.dispose();
  await Future<void>.delayed(Duration.zero);
  report['disposed'] = (await vm.invoke(_method))['result'];

  report['large'] = await _measureList(vm, inspector, '$session');
  final cursor = GroupedCursor([
    ChoiceGroup(
      id: 'private',
      label: 'Private',
      items: const [Choice('private', 'Private')],
    ),
  ]);
  final grouped = inspector.watchGrouped(cursor);
  report['grouped'] = (await vm.invoke(_method, {
    'session': '$session',
    'target': '$grouped',
    'summary': 'true',
  }))['result'];
  cursor.dispose();
  disconnect();
  report['offline'] = (await vm.invoke(_method))['result'];
  final other = InteractionInspector();
  final selection = SelectionController(const [Choice('reuse', 'Reused')]);
  other.watchSelection(selection);
  final close = exposeInspection(other)!;
  disconnect();
  report['stale'] = (await vm.invoke(_method, params))['result'];
  report['staleSummary'] = (await vm.invoke(_method, {
    ...params,
    'summary': 'true',
  }))['result'];
  report['reconnected'] = (await vm.invoke(_method))['result'];
  close();
  other.dispose();
  selection.dispose();
}

Future<Map<String, Object?>> _measureList(
  _VmClient vm,
  InteractionInspector inspector,
  String session,
) async {
  final list = SelectionController([
    for (var i = 0; i < 10000; i++)
      Choice('private-$i', 'Private label', enabled: i.isEven),
  ]);
  final id = inspector.watchSelection(list);
  try {
    list.apply(const MoveActive(by: 4999, extend: true));
    final params = {'session': session, 'target': '$id'};
    final preview = {...params, 'summary': 'true'};
    final compact = await vm.invoke(_method, preview);
    list.apply(const MoveActive(by: -1, extend: true));
    final edited = await vm.invoke(_method, preview);
    final full = await vm.invoke(_method, params);
    final result = full['result'] as Map<String, dynamic>;
    final snapshot = result['snapshot'] as Map<String, dynamic>;
    return {
      'edited': edited['result'],
      'fullSelected': (snapshot['selected'] as List).length,
      'fullVisible': (snapshot['visible'] as List).length,
      'fullBytes': utf8.encode(jsonEncode(full['result'])).length,
      'summaryBytes': utf8.encode(jsonEncode(compact['result'])).length,
      'result': compact['result'],
    };
  } finally {
    inspector.detach(id);
    list.dispose();
  }
}

class _VmClient {
  _VmClient(this.service, this.isolate);

  final Uri service;
  final String isolate;
  final client = HttpClient();

  void close() => client.close(force: true);

  Future<Map<String, dynamic>> invoke(
    String method, [
    Map<String, String> params = const {},
  ]) async {
    final url = service
        .resolve(method)
        .replace(queryParameters: {'isolateId': isolate, ...params});
    final request = await client.getUrl(url);
    final response = await request.close();
    final json = await utf8.decoder.bind(response).join();
    return jsonDecode(json) as Map<String, dynamic>;
  }

  Future<bool> registered() async {
    final response = await invoke('getIsolate');
    final result = response['result'] as Map<String, dynamic>;
    final methods = result['extensionRPCs'] as List<dynamic>?;
    return methods?.contains(_method) ?? false;
  }
}
