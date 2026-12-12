import 'dart:convert';

import 'package:kata/agent.dart';
import 'package:kata/kata.dart';
import 'package:test/test.dart';

SelectionController projects() {
  final controller = SelectionController(const [
    Choice('private', 'Hidden project'),
    Choice('orbit', 'Orbit'),
    Choice('mesa', 'Mesa'),
    Choice('lumen', 'Lumen', enabled: false),
  ]);
  addTearDown(controller.dispose);
  return controller;
}

SelectionSession connect(SelectionController controller, {Duration? lifetime}) {
  final session = SelectionSession(
    controller,
    visible: ['orbit', 'mesa', 'lumen'],
    writable: ['orbit', 'lumen'],
    lifetime: lifetime,
  );
  addTearDown(session.revoke);
  return session;
}

void main() {
  late SelectionController controller;
  late SelectionSession session;
  late Map<String, Object> request;

  setUp(() {
    controller = projects();
    session = connect(controller);
    request = session.snapshot().items.first.request!.toJson();
  });

  test('JSON round trip keeps only permitted items and absolute actions', () {
    final view = session.snapshot();
    expect(view.items.map((item) => item.id), ['orbit', 'mesa', 'lumen']);
    expect(view.items.skip(1).every((item) => item.request == null), isTrue);
    expect(view.items.clear, throwsUnsupportedError);
    final encoded = jsonEncode(view);
    expect(encoded, isNot(contains('private')));
    expect(encoded, isNot(contains('Hidden project')));
    expect(encoded, isNot(contains('active')));

    expect(
      session.apply(jsonDecode(jsonEncode(request))),
      SelectionResult.changed,
    );
    expect(controller.state.selected, {'orbit'});
    expect(controller.state.active, 'private');
    expect(controller.state.anchor, isNull);
    expect(session.snapshot().items.first.request!.selected, isFalse);
    expect(view.items.first.selected, isFalse);
  });

  test('a recreated list rejects a request even at the same revision', () {
    final fresh = projects();
    final replacement = connect(fresh);
    expect(replacement.snapshot().revision, request['revision']);
    expect(replacement.apply(request), SelectionResult.wrongSession);
    expect(fresh.state.selected, isEmpty);
    expect(fresh.state.revision, 0);
  });

  test('sessions over one controller cannot exchange offers', () {
    final second = connect(controller);
    expect(second.apply(request), SelectionResult.wrongSession);
    second.revoke();
    expect(session.apply(request), SelectionResult.changed);
  });

  test(
    'duplicate submission cannot toggle and navigation invalidates a retry',
    () {
      expect(session.apply(request), SelectionResult.changed);
      expect(session.apply(request), SelectionResult.stale);
      expect(
        session.apply({...request, 'revision': 1}),
        SelectionResult.unchanged,
      );

      final remove = session.snapshot().items.first.request!;
      controller.move(1, origin: Origin.keyboard);
      expect(session.apply(remove.toJson()), SelectionResult.stale);
      expect(controller.state.selected, {'orbit'});
    },
  );

  test('unknown, hidden and read-only IDs receive the same denial', () {
    for (final id in ['unlisted', 'private', 'mesa']) {
      expect(session.apply({...request, 'id': id}), SelectionResult.denied);
    }
    expect(
      session.apply({...request, 'id': 'lumen'}),
      SelectionResult.disabled,
    );
    expect(controller.state.revision, 0);
  });

  test('invalid envelopes never enter the interaction stream', () {
    final events = <Transition>[];
    final subscription = controller.events.listen(events.add);
    addTearDown(subscription.cancel);
    for (final value in <Object?>[
      null,
      'select',
      {},
      {...request, 'action': 'toggle'},
      {...request, 'action': null},
      {...request, 'revision': -1},
      {...request, 'revision': 0.5},
      {...request, 'revision': '0'},
      {...request, 'id': ' '},
      {...request, 'authority': 'owner'},
      {...request}..remove('session'),
    ]) {
      expect(session.apply(value), SelectionResult.invalidRequest);
    }
    expect(
      session.apply({...request, 'version': 2}),
      SelectionResult.unsupportedVersion,
    );
    expect(events, isEmpty);
    expect(controller.state.revision, 0);
  });

  test('expired sessions reject reads and writes before dispatch', () {
    final expired = connect(controller, lifetime: Duration.zero);
    expect(expired.snapshot, throwsStateError);
    expect(expired.apply(request), SelectionResult.expired);
    expect(controller.state.revision, 0);
  });

  test('revocation and owner disposal invalidate outstanding offers', () {
    session.revoke();
    expect(session.apply(request), SelectionResult.revoked);
    expect(session.snapshot, throwsStateError);

    final owner = SelectionController(const [Choice('a', 'A')]);
    final live = SelectionSession(owner, visible: ['a'], writable: ['a']);
    final action = live.snapshot().items.single.request!;
    owner.dispose();
    expect(live.snapshot, throwsStateError);
    expect(live.apply(action.toJson()), SelectionResult.revoked);
  });
}
