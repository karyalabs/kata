/// Versioned selection requests for a trusted host and its scoped agent view.
///
/// The session ID prevents accidental replay across controller lifetimes.
/// Host code still chooses the session and authorizes the caller.
library;

import 'dart:math';

import 'package:kata/kata.dart';

/// Stable results for version 1. Validation failures never enter the controller.
enum SelectionResult {
  changed('changed'),
  unchanged('unchanged'),
  denied('denied'),
  disabled('disabled'),
  stale('stale'),
  expired('expired'),
  revoked('revoked'),
  wrongSession('wrong_session'),
  invalidRequest('invalid_request'),
  unsupportedVersion('unsupported_version');

  const SelectionResult(this.code);
  final String code;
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
  final String _id = _newId();
  final Stopwatch _age = Stopwatch()..start();

  /// Measured with elapsed time. Null keeps the session until revocation.
  final Duration? lifetime;

  static String _newId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  SelectionResult? get _closed {
    if (_port.isClosed) {
      return SelectionResult.revoked;
    }
    final limit = lifetime;
    if (limit != null && _age.elapsed >= limit) {
      return SelectionResult.expired;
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
    final selected = item.action == SelectionAction.select;
    return SelectionRequest._(_id, revision, item.id, selected);
  }

  /// Validate a decoded JSON value before delegating permission and revision
  /// checks to the port. The host must never route requests by the supplied ID.
  SelectionResult apply(Object? value) {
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
  SelectionResult applyBatch(Object? value) {
    if (_closed case final reason?) {
      return reason;
    }
    if (value is! List<Object?> || value.isEmpty) {
      return SelectionResult.invalidRequest;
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
        return SelectionResult.invalidRequest;
      }
      edits[request.id] = request.selected;
    }
    if (_closed case final reason?) {
      return reason;
    }
    return _result(_port.setSelectedBatch(edits, revision: revision!));
  }

  (SelectionRequest?, SelectionResult?) _decode(Object? value) {
    if (value is! Map<String, Object?> || value['version'] is! int) {
      return (null, SelectionResult.invalidRequest);
    }
    if (value['version'] != version) {
      return (null, SelectionResult.unsupportedVersion);
    }
    final request = SelectionRequest._parse(value);
    if (request == null) {
      return (null, SelectionResult.invalidRequest);
    }
    if (request.session != _id) {
      return (null, SelectionResult.wrongSession);
    }
    return (request, null);
  }

  SelectionResult _result(Outcome outcome) {
    return switch (outcome) {
      Outcome.changed => SelectionResult.changed,
      Outcome.unchanged => SelectionResult.unchanged,
      Outcome.stale => SelectionResult.stale,
      Outcome.disabled => SelectionResult.disabled,
      Outcome.revoked => SelectionResult.revoked,
      Outcome.denied || Outcome.unknown => SelectionResult.denied,
    };
  }

  void revoke() {
    _age.stop();
    _port.revoke();
  }
}
