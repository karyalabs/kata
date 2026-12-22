/// Scoped, revocable agent access to kata controllers.
///
/// [AgentSession] combines [Grant]s from any controllers and speaks one
/// versioned JSON protocol, with paging for large views and batches of
/// intents.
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
///
/// A body may carry `intents`, a nonempty list, in place of `intent`; see
/// [apply]. Read a large grant in slices with [page], or pass a limit to
/// [describe].
final class AgentSession {
  AgentSession({required Map<String, Grant> grants, this.lifetime})
    : _grants = {...grants} {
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
  ///
  /// The session has no timer: it closes at the first call after this time.
  /// If an agent may stop calling while it holds an item, call [revoke] when
  /// the time is up, so that the item does not stay lifted on the screen.
  final Duration? lifetime;

  /// The session ID that every request must carry.
  String get id => _id;

  ResultCode? get _closed {
    if (_revoked) {
      return ResultCode.revoked;
    }
    final limit = lifetime;
    if (limit != null && _age.elapsed >= limit) {
      // Lets go of anything the agent still holds.
      _revokeGrants();
      return ResultCode.expired;
    }
    return null;
  }

  /// What the agent can see and do now, as a `kata.session` envelope.
  /// Closed grants are listed with `"closed": true` and nothing else.
  /// Throws [StateError] once the session expires or is revoked.
  ///
  /// With a [limit], each grant lists only its first [limit] items, as
  /// for [page], and a `page` object with a cursor to continue from.
  JsonMap describe({int? limit}) {
    _checkLimit(limit);
    if (_closed case final reason?) {
      throw StateError(reason.code);
    }
    return Envelope<JsonMap>(
      format: descriptionFormat,
      version: version,
      body: {
        'session': _id,
        'grants': {
          for (final name in _grants.keys)
            name: _describe(name, _grants[name]!, limit: limit),
        },
      },
    ).toJson();
  }

  JsonMap _describe(String name, Grant grant, {int offset = 0, int? limit}) {
    if (grant.isClosed) {
      return {'closed': true};
    }
    final state = grant.view();
    final description = {
      'kind': grant.kind,
      'revision': grant.revision,
      'intents': grant.intents,
      'writable': grant.writable,
      'state': state,
    };
    if (limit == null) {
      return description;
    }

    // Slice only the item list. Writable IDs follow the slice, so a page
    // of a large grant stays small.
    final items = state[grant.itemsKey]! as List<Object?>;
    final total = items.length;
    final start = min<int>(offset, total);
    final end = start + min<int>(limit, total - start);
    final slice = items.sublist(start, end);
    final ids = {for (final item in slice) (item! as JsonMap)['id']};
    return {
      ...description,
      'writable': [
        for (final id in grant.writable)
          if (ids.contains(id)) id,
      ],
      'state': {...state, grant.itemsKey: slice},
      'page': {
        'offset': start,
        'total': total,
        if (end < total) 'after': '$_id.${grant.revision}.$end.$name',
      },
    };
  }

  static void _checkLimit(int? limit) {
    if (limit != null && limit <= 0) {
      throw RangeError.value(limit, 'limit', 'Expected a positive page size');
    }
  }

  /// Reads up to [limit] items of the grant named [grant], with its scalar
  /// state, intents and the writable IDs among those items.
  ///
  /// The value's `page` object has the zero-based `offset`, the `total`
  /// number of visible items and, while more remain, an opaque `after`
  /// cursor. Pass it back as [after] to continue at the same revision.
  /// Continuing past the last item yields an empty page. The host chooses
  /// [limit]; a nonpositive one throws [RangeError].
  ///
  /// An accepted page is [ResultCode.unchanged]. Rejections:
  /// [ResultCode.stale] when the grant's revision moved since the cursor
  /// was issued (read the first page again), [ResultCode.wrongSession] for
  /// another session's cursor, [ResultCode.invalid] for a malformed one or
  /// one from another grant,
  /// [ResultCode.denied] for an unknown grant, and [ResultCode.expired] or
  /// [ResultCode.revoked] once the session or grant has closed.
  Result<JsonMap> page(String grant, {required int limit, String? after}) {
    _checkLimit(limit);
    if (_closed case final reason?) {
      return Result.rejected(reason);
    }
    final target = _grants[grant];
    if (target == null) {
      return Result.rejected(ResultCode.denied);
    }
    if (target.isClosed) {
      return Result.rejected(ResultCode.revoked);
    }

    var offset = 0;
    if (after != null) {
      // The grant name comes last because it may contain dots.
      final parts = after.split('.');
      final revision = parts.length > 3 ? int.tryParse(parts[1]) : null;
      final start = parts.length > 3 ? int.tryParse(parts[2]) : null;
      if (revision == null || start == null || start < 0) {
        return Result.rejected(ResultCode.invalid, 'Unknown cursor');
      }
      if (parts[0] != _id) {
        return Result.rejected(ResultCode.wrongSession);
      }
      if (parts.skip(3).join('.') != grant) {
        return Result.rejected(ResultCode.invalid, 'Cursor of another grant');
      }
      if (revision != target.revision) {
        return Result.rejected(ResultCode.stale);
      }
      offset = start;
    }
    return Result.unchanged(
      _describe(grant, target, offset: offset, limit: limit),
    );
  }

  /// Checks a decoded `kata.agent` request and applies its intent through
  /// the named grant. An accepted result carries that grant's fresh
  /// description, so the agent can continue at the new revision.
  ///
  /// A body with `intents` applies a batch to one grant. Kata cannot undo
  /// an intent across controllers, so a batch is checked first and then
  /// applied in order, stopping at the first rejection:
  ///
  /// 1. Every intent must decode, or the request is [ResultCode.invalid].
  /// 2. Every intent type must be allowed by the grant, or it is
  ///    [ResultCode.denied], and the revision must be current, or it is
  ///    [ResultCode.stale]. Nothing has been applied yet.
  /// 3. Each intent then runs at the revision the previous one left, with
  ///    the same scope checks as a single request.
  ///
  /// The accepted value adds `results`, the wire codes of the intents that
  /// ran, in order; a list shorter than the batch ends with the rejection
  /// that stopped it. The batch is [ResultCode.changed] when any intent
  /// changed state, so an agent must check `results` before going on. When
  /// nothing changed, the stopping rejection is the result.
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
        body.containsKey('intent') == body.containsKey('intents')) {
      return Result.rejected(
        ResultCode.invalid,
        'Expected a revision and a body with session, grant and either '
        'intent or intents',
      );
    }
    if (body['session'] != _id) {
      return Result.rejected(ResultCode.wrongSession);
    }

    final name = body['grant']! as String;
    final grant = _grants[name];
    if (grant == null) {
      return Result.rejected(ResultCode.denied);
    }
    if (body.containsKey('intents')) {
      return _applyBatch(name, grant, body['intents'], revision: revision);
    }
    final KataIntent intent;
    try {
      intent = KataIntent.fromJson(body['intent']);
    } on DecodeException catch (error) {
      return Result.rejected(ResultCode.invalid, error.message);
    }
    return applyIntent(intent, session: _id, grant: name, revision: revision);
  }

  /// Applies a typed [intent] for an agent in this isolate, such as a local
  /// model or a scripted demo, with no JSON request to build or decode.
  ///
  /// [session], [grant] and [revision] are the ones the agent read from
  /// [describe]. The checks and results are those of [apply] with a single
  /// intent.
  Result<JsonMap> applyIntent(
    KataIntent intent, {
    required String session,
    required String grant,
    required int revision,
  }) {
    if (_closed case final reason?) {
      return Result.rejected(reason);
    }
    if (session != _id) {
      return Result.rejected(ResultCode.wrongSession);
    }
    final target = _grants[grant];
    if (target == null) {
      return Result.rejected(ResultCode.denied);
    }

    final code = target.apply(intent, revision: revision);
    return switch (code) {
      ResultCode.changed => Result.changed(_describe(grant, target)),
      ResultCode.unchanged => Result.unchanged(_describe(grant, target)),
      _ => Result.rejected(code),
    };
  }

  Result<JsonMap> _applyBatch(
    String name,
    Grant grant,
    Object? value, {
    required int revision,
  }) {
    if (value is! List<Object?> || value.isEmpty) {
      return Result.rejected(
        ResultCode.invalid,
        'Expected a nonempty intents list',
      );
    }
    final intents = <KataIntent>[];
    for (final (index, item) in value.indexed) {
      try {
        intents.add(KataIntent.fromJson(item));
      } on DecodeException catch (error) {
        return Result.rejected(
          ResultCode.invalid,
          'intents/$index: ${error.message}',
        );
      }
    }

    // Reject what can be known up front before anything changes. Scope
    // checks that depend on state, such as a drop's pushed tiles, run as
    // each intent is applied. The grant itself refuses the first offending
    // intent, so the host sees this attempt like any other.
    final allowed = grant.intents.toSet();
    final refused = intents.firstWhere(
      (intent) => !allowed.contains(intent.type),
      orElse: () => intents.first,
    );
    if (!allowed.contains(refused.type) || revision != grant.revision) {
      return Result.rejected(grant.apply(refused, revision: revision));
    }

    final results = <ResultCode>[];
    for (final intent in intents) {
      final code = grant.apply(intent, revision: grant.revision);
      results.add(code);
      if (!code.isAccepted) {
        break;
      }
    }

    if (!results.contains(ResultCode.changed)) {
      final last = results.last;
      if (!last.isAccepted) {
        return Result.rejected(last, 'intents/${results.length - 1}');
      }
    }
    final description = {
      ..._describe(name, grant),
      'results': [for (final code in results) code.code],
    };
    return results.contains(ResultCode.changed)
        ? Result.changed(description)
        : Result.unchanged(description);
  }

  /// Ends the session and revokes every grant in it. Safe to call again.
  void revoke() {
    _revoked = true;
    _age.stop();
    _revokeGrants();
  }

  void _revokeGrants() {
    for (final grant in _grants.values) {
      grant.revoke();
    }
  }
}
