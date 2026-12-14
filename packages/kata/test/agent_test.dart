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

  test('one JSON array applies opposite offers once and retries go stale', () {
    controller.dispatch(SelectionAction.toggle, target: 'private');
    controller.dispatch(SelectionAction.toggle, target: 'mesa');
    final editor = SelectionSession(
      controller,
      visible: ['orbit', 'mesa'],
      writable: ['orbit', 'mesa'],
    );
    addTearDown(editor.revoke);
    final snapshot = editor.snapshot();
    final batch = jsonDecode(
      jsonEncode([for (final item in snapshot.items) item.request!]),
    );
    final events = <Transition>[];
    controller.events.listen(events.add);

    expect(editor.applyBatch(batch), SelectionResult.changed);
    expect(events.single.after.revision, snapshot.revision + 1);
    expect(controller.state.selected, {'private', 'orbit'});
    expect(controller.state.active, 'mesa');
    expect(editor.applyBatch(batch), SelectionResult.stale);
    expect(controller.state.selected, {'private', 'orbit'});
  });

  test('invalid arrays never reach the controller', () {
    final events = <Transition>[];
    controller.events.listen(events.add);
    final other = {...request, 'id': 'mesa'};
    for (final invalid in <Object?>[
      request,
      [],
      [request, null],
      [request, request],
      [
        request,
        {...request, 'action': 'deselect'},
      ],
      [
        request,
        {...other, 'revision': 1},
      ],
      [
        request,
        {...other, 'extra': true},
      ],
    ]) {
      expect(session.applyBatch(invalid), SelectionResult.invalidRequest);
    }
    expect(
      session.applyBatch([
        request,
        {...other, 'version': 2},
      ]),
      SelectionResult.unsupportedVersion,
    );
    expect(
      session.applyBatch([
        request,
        {...other, 'session': 'other'},
      ]),
      SelectionResult.wrongSession,
    );
    expect(events, isEmpty);
    expect(controller.state.selected, isEmpty);
  });

  test('the complete batch obeys scope, availability and lifetime', () {
    for (final id in ['private', 'mesa', 'unknown']) {
      expect(
        session.applyBatch([
          request,
          {...request, 'id': id},
        ]),
        SelectionResult.denied,
      );
    }
    expect(
      session.applyBatch([
        request,
        {...request, 'id': 'lumen'},
      ]),
      SelectionResult.disabled,
    );
    expect(
      session.applyBatch([
        {...request, 'action': 'deselect'},
      ]),
      SelectionResult.unchanged,
    );
    final expired = connect(controller, lifetime: Duration.zero);
    expect(expired.applyBatch([request]), SelectionResult.expired);
    session.revoke();
    expect(session.applyBatch([request]), SelectionResult.revoked);
    expect(controller.state.selected, isEmpty);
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

  test('a sparse grant keeps display order and reads live peer changes', () {
    final visible = ['lumen', 'orbit', 'orbit'];
    final writable = ['orbit', 'lumen'];
    final peer = SelectionSession(
      controller,
      visible: visible,
      writable: writable,
    );
    addTearDown(peer.revoke);
    visible.add('private');
    writable.add('private');

    final before = peer.snapshot();
    expect(before.items.map((row) => row.id), ['orbit', 'lumen']);
    expect(before.items.last.request, isNull);
    expect(before.items.first.request!.selected, isTrue);
    expect(session.apply(request), SelectionResult.changed);

    final after = peer.snapshot();
    expect(after.revision, before.revision + 1);
    expect(after.items.first.selected, isTrue);
    expect(after.items.first.request!.selected, isFalse);
    expect(after.items.first.request!.revision, after.revision);
    expect(before.items.first.selected, isFalse);
    expect(jsonEncode(after), isNot(contains('private')));

    final hidden = {...after.items.first.request!.toJson(), 'id': 'private'};
    expect(peer.apply(hidden), SelectionResult.denied);
    expect(controller.state.selected, {'orbit'});
  });

  test('empty scopes expose revision changes without exposing any rows', () {
    final empty = SelectionSession(controller, visible: const []);
    addTearDown(empty.revoke);
    expect(empty.snapshot().items, isEmpty);

    controller.move(1);
    final view = empty.snapshot();
    expect(view.revision, 1);
    expect(view.items, isEmpty);
  });

  test('mixed known and unknown visible IDs reject the entire grant', () {
    expect(
      () => SelectionSession(controller, visible: ['orbit', 'unknown']),
      throwsArgumentError,
    );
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

  test('equivalent rows preserve a queued offer and its retry history', () {
    final rows = [
      for (final row in controller.state.items)
        Choice(row.id, row.label, enabled: row.enabled),
    ];
    expect(controller.replaceItems(rows), Outcome.unchanged);
    expect(session.apply(request), SelectionResult.changed);
    final remove = session.snapshot().items.first.request!.toJson();

    expect(controller.replaceItems(rows), Outcome.unchanged);
    expect(session.apply(request), SelectionResult.stale);
    expect(session.apply(remove), SelectionResult.changed);
    expect(session.apply(remove), SelectionResult.stale);
    expect(controller.state.selected, isEmpty);
    expect(controller.state.revision, 2);
  });

  test('a hidden edit permanently closes all sessions before notification', () {
    final peer = connect(controller);
    final pending = peer.snapshot().items.first.request!.toJson();
    final original = controller.state.items;
    final events = <Transition>[];
    final subscription = controller.events.listen((event) {
      events.add(event);
      expect(session.snapshot, throwsStateError);
      expect(peer.snapshot, throwsStateError);
    });
    addTearDown(subscription.cancel);

    controller.replaceItems([
      const Choice('private', 'Renamed'),
      ...original.skip(1),
    ]);
    controller.replaceItems(original);
    expect(session.apply(request), SelectionResult.revoked);
    expect(
      peer.apply({...pending, 'revision': controller.state.revision}),
      SelectionResult.revoked,
    );
    expect(events.map((event) => event.action), [
      SelectionAction.replace,
      SelectionAction.replace,
    ]);
    expect(controller.state.selected, isEmpty);
    final fresh = connect(controller);
    expect(fresh.apply(request), SelectionResult.wrongSession);
  });

  test('a peer write invalidates a retry without moving the user anchor', () {
    controller.dispatch(SelectionAction.toggle, target: 'mesa');
    final peer = connect(controller);
    final queued = session.snapshot().items.first.request!.toJson();
    final current = peer.snapshot().items.first.request!.toJson();
    expect(peer.apply(current), SelectionResult.changed);
    expect(session.apply(queued), SelectionResult.stale);
    peer.revoke();
    final remove = session.snapshot().items.first.request!.toJson();
    expect(session.apply(remove), SelectionResult.changed);
    expect(controller.state.active, 'mesa');
    expect(controller.state.anchor, 'mesa');
    expect(controller.state.selected, {'mesa'});
  });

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
