/// Optional, read-only VM service access for trusted local development tools.
///
/// Importing this library does not install a handler. See [exposeInspection].
library;

import 'dart:convert';
import 'dart:developer';

import 'package:kata/inspection.dart';

const _debugVm =
    bool.fromEnvironment('dart.library.io') &&
    !bool.fromEnvironment('dart.vm.product') &&
    !bool.fromEnvironment('dart.vm.profile');

InteractionInspector? _inspector;
int _session = 0;

/// Expose one inspector in the current debug isolate until the returned
/// callback is invoked. Calling the callback more than once is safe.
///
/// The caller owns [inspector] and must disconnect before disposing it.
/// A second concurrent attachment throws [StateError]. Returns null in
/// web, profile and release builds. Keep the VM service private. Any client with
/// service access can read activity and counts across all watched targets.
void Function()? exposeInspection(InteractionInspector inspector) {
  if (!_debugVm) {
    return null;
  }
  if (_inspector != null) {
    throw StateError('An inspector is already attached to this isolate');
  }

  // Dart registrations last for the isolate lifetime. Keep the handler
  // independent of the host so detaching releases its controllers.
  if (_session == 0) {
    registerExtension('ext.kata.inspect', _inspect);
  }
  _inspector = inspector;
  final session = ++_session;
  return () {
    if (session == _session) {
      _inspector = null;
    }
  };
}

Future<ServiceExtensionResponse> _inspect(
  String method,
  Map<String, String> parameters,
) async {
  final args = {...parameters}..remove('isolateId');
  final inspector = _inspector;
  if (args.isEmpty) {
    return _result({
      'session': inspector == null ? null : _session,
      'targets': inspector?.targets ?? const <int>[],
      'focusedTarget': inspector?.focusedTarget,
      'supportsSummary': true,
    });
  }

  final session = int.tryParse(args['session'] ?? '');
  final target = int.tryParse(args['target'] ?? '');
  final summary = args.remove('summary');
  if ((summary != null && summary != 'true') ||
      args.length != 2 ||
      session == null ||
      session < 1 ||
      target == null ||
      target < 1) {
    return ServiceExtensionResponse.error(
      ServiceExtensionResponse.invalidParams,
      'Expected positive session and target, optionally summary=true',
    );
  }

  // IDs are local to a registry. A delayed request from an old session
  // must never resolve a reused target number in the new registry.
  if (inspector == null || session != _session) {
    return _result({'snapshot': null});
  }
  try {
    final snapshot = inspector.read(target);
    if (snapshot == null) {
      return _result({'snapshot': null});
    }
    return _result({
      'snapshot': summary == null ? snapshot.toJson() : _summary(snapshot),
    });
  } catch (_) {
    // Focus readers belong to the host. Their errors can contain private data.
    return ServiceExtensionResponse.error(
      ServiceExtensionResponse.extensionError,
      'Could not read the inspection target',
    );
  }
}

// The panel shows at most five ordinals per group. Keep the full projection
// available to other tools without encoding thousands of IDs on every poll.
Map<String, Object?> _summary(InspectionSnapshot snapshot) {
  const limit = 5;
  final data = snapshot.toJson();
  data.remove('visible');
  data['visibleCount'] = snapshot.visible.length;
  data['activeSelected'] = snapshot.activeSelected;
  data['selectedCount'] = snapshot.selected.length;
  data['selected'] = snapshot.selected.take(limit).toList();
  data['actions'] = [
    for (final action in snapshot.actions)
      {
        'name': action.name,
        'targetCount': action.targets.length,
        'targets': action.targets.take(limit).toList(),
      },
  ];
  return data;
}

ServiceExtensionResponse _result(Map<String, Object?> fields) {
  return ServiceExtensionResponse.result(
    jsonEncode({'type': 'KataInspection', 'version': 1, ...fields}),
  );
}
