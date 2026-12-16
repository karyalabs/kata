/// Scoped, revocable agent access to kata controllers.
///
/// [AgentSession] combines [Grant]s from any controllers and speaks one
/// versioned JSON protocol. [SelectionSession] is the older selection-only
/// surface with paging and batches.
///
/// The session ID prevents accidental replay across controller lifetimes.
/// Host code still chooses the session and authorizes the caller.
library;

import 'dart:math';

import 'package:kata/kata.dart';
import 'package:kiso/kiso.dart' show Result;

export 'package:kiso/kiso.dart' show Result;

String _newSessionId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

/// Named grants behind one session ID, described and driven as JSON.
///
/// ```dart
/// final session = AgentSession(
///   grants: {'board': board.grant(visible: ids, writable: ids)},
///   lifetime: const Duration(minutes: 15),
/// );
/// send(session.describe());
/// final result = session.apply(request);
/// ```
///
/// [describe] returns a `kata.session` envelope listing each grant's kind,
/// revision, allowed intent types, writable IDs and visible state. A request
/// is a `kata.agent` envelope whose revision is the grant's revision:
///
/// ```json
/// {"format": "kata.agent", "version": 1, "revision": 4,
///  "body": {"session": "…", "grant": "board",
///           "intent": {"type": "arrangement.grab", "id": "weather"}}}
/// ```
final class AgentSession {
  AgentSession({required Map<String, Grant> grants, this.lifetime})
    : _grants = Map.unmodifiable(grants) {
    if (lifetime?.isNegative ?? false) {
      throw ArgumentError.value(
        lifetime,
        'lifetime',
        'Expected a nonnegative duration',
      );
    }
    for (final name in _grants.keys) {
      if (name.trim().isEmpty) {
        throw ArgumentError.value(
          name,
          'grants',
          'Grant names must not be blank',
        );
      }
    }
  }

  static const version = 1;
  static const descriptionFormat = 'kata.session';
  static const requestFormat = 'kata.agent';

  final Map<String, Grant> _grants;
  final String _id = _newSessionId();
  final Stopwatch _age = Stopwatch()..start();
  bool _revoked = false;

  /// Measured with elapsed time. Null keeps the session until revocation.
  final Duration? lifetime;

  /// The session ID that every request must carry.
  String get id => _id;

  ResultCode? get _closed {
    if (_revoked) {
      return ResultCode.revoked;
    }
    final limit = lifetime;
    if (limit != null && _age.elapsed >= limit) {
      return ResultCode.expired;
    }
    return null;
  }

  /// What the agent can see and do now, as a `kata.session` envelope.
  /// Closed grants are listed with `"closed": true` and nothing else.
  /// Throws [StateError] once the session expires or is revoked.
  JsonMap describe() {
    if (_closed case final reason?) {
      throw StateError(reason.code);
    }
    return Envelope<JsonMap>(
      format: descriptionFormat,
      version: version,
      body: {
        'session': _id,
        'grants': {
          for (final MapEntry(:key, :value) in _grants.entries)
            key: _describe(value),
        },
      },
    ).toJson();
  }

  JsonMap _describe(Grant grant) {
    if (grant.isClosed) {
      return {'closed': true};
    }
    return {
      'kind': grant.kind,
      'revision': grant.revision,
      'intents': grant.intents,
      'writable': grant.writable,
      'state': grant.view(),
    };
  }

  /// Checks a decoded `kata.agent` request and applies its intent through
  /// the named grant. An accepted result carries that grant's fresh
  /// description, so the agent can continue at the new revision.
  ///
  /// Rejections: [ResultCode.invalid] for a malformed request or unknown
  /// intent, [ResultCode.unsupportedVersion], [ResultCode.wrongSession],
  /// [ResultCode.expired], [ResultCode.revoked], [ResultCode.denied] for an
  /// unknown grant or an intent outside its scope, and [ResultCode.stale]
  /// for an old revision. The host must never route by fields in [request].
  Result<JsonMap> apply(Object? request) {
    if (_closed case final reason?) {
      return Result.rejected(reason);
    }

    final Envelope<Object?> envelope;
    try {
      envelope = Envelope.fromJson(request);
    } on DecodeException catch (error) {
      return Result.rejected(ResultCode.invalid, error.message);
    }
    if (envelope.format != requestFormat) {
      return Result.rejected(ResultCode.invalid, 'Expected $requestFormat');
    }
    if (envelope.version != version) {
      return Result.rejected(ResultCode.unsupportedVersion);
    }
    final body = envelope.body;
    final revision = envelope.revision;
    if (revision == null ||
        body is! Map<String, Object?> ||
        body.length != 3 ||
        body['session'] is! String ||
        body['grant'] is! String ||
        !body.containsKey('intent')) {
      return Result.rejected(
        ResultCode.invalid,
        'Expected a revision and a body with session, grant and intent',
      );
    }
    if (body['session'] != _id) {
      return Result.rejected(ResultCode.wrongSession);
    }

    final grant = _grants[body['grant']];
    if (grant == null) {
      return Result.rejected(ResultCode.denied);
    }
    final KataIntent intent;
    try {
      intent = KataIntent.fromJson(body['intent']);
    } on DecodeException catch (error) {
      return Result.rejected(ResultCode.invalid, error.message);
    }

    final code = grant.apply(intent, revision: revision);
    return switch (code) {
      ResultCode.changed => Result.changed(_describe(grant)),
      ResultCode.unchanged => Result.unchanged(_describe(grant)),
      _ => Result.rejected(code),
    };
  }

  /// Ends the session and revokes every grant in it. Safe to call again.
  void revoke() {
    _revoked = true;
    _age.stop();
    for (final grant in _grants.values) {
      grant.revoke();
    }
  }
}

/// A complete absolute operation. Send [toJson] and retain the original
/// session and revision on retries. A changed revision needs a new offer.
final class SelectionRequest {
  const SelectionRequest._(this.session, this.revision, this.id, this.selected);

  final String session;
  final int revision;
  final String id;
  final bool selected;

  static SelectionRequest? _parse(Map<String, Object?> value) {
    final session = value['session'];
    final revision = value['revision'];
    final id = value['id'];
    final action = value['action'];
    if (value.length != 5 ||
        session is! String ||
        revision is! int ||
        revision < 0 ||
        id is! String ||
        id.trim().isEmpty ||
        action is! String ||
        (action != 'select' && action != 'deselect')) {
      return null;
    }
    return SelectionRequest._(session, revision, id, action == 'select');
  }

  Map<String, Object> toJson() => {
    'version': SelectionSession.version,
    'session': session,
    'revision': revision,
    'id': id,
    'action': selected ? 'select' : 'deselect',
  };
}

/// One visible choice. An empty offer means that it is currently read-only.
final class SelectionOffer {
  const SelectionOffer._(this.id, this.label, this.selected, this.request);

  final String id;
  final String label;
  final bool selected;
  final SelectionRequest? request;

  Map<String, Object> toJson() => {
    'id': id,
    'label': label,
    'selected': selected,
    'actions': [if (request case final available?) available.toJson()],
  };
}

/// Authorized data only. No cursor, anchor, hidden choices or raw events.
final class SelectionSnapshot {
  SelectionSnapshot._(
    this.session,
    this.revision,
    Iterable<SelectionOffer> rows,
  ) : items = List.unmodifiable(rows);

  final String session;
  final int revision;
  final List<SelectionOffer> items;

  Map<String, Object> toJson() => {
    'version': SelectionSession.version,
    'session': session,
    'revision': revision,
    'items': [for (final item in items) item.toJson()],
  };
}

/// A slice of a session's visible choices. Keep the page in trusted code
/// for [SelectionSession.snapshotPage] and send [toJson] to the caller.
final class SelectionPage {
  const SelectionPage._(this.snapshot, this.offset, this.total);

  /// The ordinary v1 offers for this slice.
  final SelectionSnapshot snapshot;

  /// Number of granted rows preceding this page.
  final int offset;

  /// Number of granted rows in the whole session, including disabled rows.
  final int total;

  bool get hasMore => offset + snapshot.items.length < total;

  Map<String, Object> toJson() => {
    'offset': offset,
    'total': total,
    'hasMore': hasMore,
    'snapshot': snapshot.toJson(),
  };
}

/// A local adapter over one [SelectionPort]. Keep the session in trusted code.
/// Revoking this adapter leaves the controller and other sessions intact.
/// A change to the collection through [SelectionController.replaceItems]
/// closes all sessions, including sessions that cannot see the changed rows.
final class SelectionSession {
  SelectionSession(
    SelectionController controller, {
    required Iterable<String> visible,
    Iterable<String> writable = const [],
    this.lifetime,
  }) : _port = SelectionPort(controller, visible: visible, writable: writable) {
    if (lifetime?.isNegative ?? false) {
      throw ArgumentError.value(
        lifetime,
        'lifetime',
        'Expected a nonnegative duration',
      );
    }
  }

  static const version = 1;
  final SelectionPort _port;
  final String _id = _newSessionId();
  final Stopwatch _age = Stopwatch()..start();

  /// Measured with elapsed time. Null keeps the session until revocation.
  final Duration? lifetime;

  ResultCode? get _closed {
    if (_port.isClosed) {
      return ResultCode.revoked;
    }
    final limit = lifetime;
    if (limit != null && _age.elapsed >= limit) {
      return ResultCode.expired;
    }
    return null;
  }

  /// Read the permitted choices and their next actions in display order.
  /// Throws [StateError] once the session expires or closes.
  SelectionSnapshot snapshot() {
    if (_closed case final reason?) {
      throw StateError(reason.code);
    }
    final view = _port.read();
    return _snapshot(view.revision, view.items);
  }

  /// Read up to [limit] offers. Pass a previous page as [after] to continue
  /// at its revision. A stale continuation returns null. Starting a new
  /// sequence always reads the current revision.
  ///
  /// Throws [ArgumentError] for a foreign page or nonpositive limit, and
  /// [StateError] after expiry or revocation. Continuing past the last row
  /// yields an empty page at the same revision.
  SelectionPage? snapshotPage({required int limit, SelectionPage? after}) {
    if (_closed case final reason?) {
      throw StateError(reason.code);
    }
    if (after != null && after.snapshot.session != _id) {
      throw ArgumentError('Page belongs to another session');
    }
    final offset = after == null
        ? 0
        : after.offset + after.snapshot.items.length;
    final view = _port.readPage(
      limit: limit,
      offset: offset,
      revision: after?.snapshot.revision,
    );
    if (view == null) {
      return null;
    }
    return SelectionPage._(
      _snapshot(view.revision, view.items),
      offset,
      view.total,
    );
  }

  SelectionSnapshot _snapshot(int revision, List<PortItem> items) {
    return SelectionSnapshot._(_id, revision, [
      for (final item in items)
        SelectionOffer._(
          item.id,
          item.label,
          item.selected,
          _offer(item, revision),
        ),
    ]);
  }

  SelectionRequest? _offer(PortItem item, int revision) {
    if (item.action == null) {
      return null;
    }
    final selected = item.action is Select;
    return SelectionRequest._(_id, revision, item.id, selected);
  }

  /// Validate a decoded JSON value before delegating permission and revision
  /// checks to the port. The host must never route requests by the supplied ID.
  ResultCode apply(Object? value) {
    if (_closed case final reason?) {
      return reason;
    }
    final (request, error) = _decode(value);
    if (request == null) {
      return error!;
    }
    final outcome = _port.setSelected(
      request.id,
      selected: request.selected,
      revision: request.revision,
    );
    return _result(outcome);
  }

  /// Apply a nonempty JSON array of distinct requests from one snapshot.
  /// A duplicate ID or mixed revision invalidates the entire array.
  /// Refresh the snapshot after a successful change, even for a retry.
  ResultCode applyBatch(Object? value) {
    if (_closed case final reason?) {
      return reason;
    }
    if (value is! List<Object?> || value.isEmpty) {
      return ResultCode.invalid;
    }
    final edits = <String, bool>{};
    int? revision;
    for (final item in value) {
      final (request, error) = _decode(item);
      if (request == null) {
        return error!;
      }
      revision ??= request.revision;
      if (revision != request.revision || edits.containsKey(request.id)) {
        return ResultCode.invalid;
      }
      edits[request.id] = request.selected;
    }
    if (_closed case final reason?) {
      return reason;
    }
    return _result(_port.setSelectedBatch(edits, revision: revision!));
  }

  (SelectionRequest?, ResultCode?) _decode(Object? value) {
    if (value is! Map<String, Object?> || value['version'] is! int) {
      return (null, ResultCode.invalid);
    }
    if (value['version'] != version) {
      return (null, ResultCode.unsupportedVersion);
    }
    final request = SelectionRequest._parse(value);
    if (request == null) {
      return (null, ResultCode.invalid);
    }
    if (request.session != _id) {
      return (null, ResultCode.wrongSession);
    }
    return (request, null);
  }

  // An agent cannot tell an ID outside its scope from one that does not
  // exist, so both read as denied.
  ResultCode _result(ResultCode outcome) {
    return outcome == ResultCode.unknown ? ResultCode.denied : outcome;
  }

  void revoke() {
    _age.stop();
    _port.revoke();
  }
}
