# RFC 0004 · Selection sessions

**Experimental v1** · [Agent interoperability](https://github.com/karyalabs/kata/milestone/3)

> **Deprecated.** `SelectionSession`, `SelectionPort` and their snapshot,
> offer, request and page types are deprecated in favor of `AgentSession`
> with `SelectionController.grant` (see
> [RFC 0008](0008-interaction-contract.md#agent-grants)).
> `AgentSession.page` replaces `snapshotPage`, with the same stale
> continuation rule. A `kata.agent` request with `intents` replaces
> `applyBatch`, and a grant that allows `UpdateMembership` replaces
> `SelectionPort.setSelectedBatch`: it stays atomic and keeps the cursor
> and anchor in place. This document describes the v1 protocol for
> existing hosts.

A request can outlive its controller. A new list might have the same IDs
and the same revision number, even when the user is in another workspace.
Create a fresh session for each scope and keep the session object in the host.

```dart
import 'dart:convert';

import 'package:kata/agent.dart';
import 'package:kata/kata.dart';

void main() {
  final list = SelectionController(const [
    Choice('orbit', 'Orbit'),
    Choice('mesa', 'Mesa'),
  ]);
  final session = SelectionSession(
    list,
    visible: ['orbit', 'mesa'],
    writable: ['orbit'],
    lifetime: const Duration(minutes: 5),
  );
  final offer = session.snapshot().items.first.request!;
  final queued = jsonEncode(offer);
  list.apply(const MoveActive(by: 1), origin: Origin.keyboard);
  final result = session.apply(jsonDecode(queued));
  assert(result == ResultCode.stale);
  session.revoke();
  list.dispose();
}
```

## Messages

A snapshot contains version, session, revision and the visible items in
display order. Each item has an ID, a label, a selected flag and an actions
array. A writable enabled item offers the absolute action that changes its
current membership. Read-only and disabled rows offer no actions.

Send a complete action back to the same host-selected session. For example,

```json
{
  "version": 1,
  "session": "f916f52e89ce4859883a8d57079051ad",
  "revision": 0,
  "id": "orbit",
  "action": "select"
}
```

Only `select` and `deselect` are accepted. A request has exactly these five
fields. Decode JSON before calling `apply`. Reject invalid JSON at the host
boundary. Use `ResultCode.code` when sending the result to a client.

| Code | Meaning |
| --- | --- |
| `changed` | Membership changed once. Cursor and anchor stay put. |
| `unchanged` | The requested membership already holds at this revision. |
| `denied` | The ID is unknown, hidden or read-only. |
| `disabled` | The writable row is disabled. |
| `stale` | The list changed. Read a fresh view before deciding again. |
| `wrong_session` | The request belongs to another session. Discard it. |
| `expired` | The optional elapsed-time limit has passed. |
| `revoked` | The session closed through revocation, collection replacement or controller disposal. |
| `invalid` | The decoded request has an invalid shape or action. |
| `unsupported_version` | The integer version is unknown. |

## Snapshot cost

A port resolves its visible IDs in display order when the host creates it.
This can scan the collection once. Repeated snapshots look up only those IDs
and read the current revision, membership and permissions. The port keeps no
copy of hidden rows. Duplicate grants produce one entry.

Run `dart run packages/kata/benchmark/session.dart` from the repository root
to measure repeated snapshots of the first and last rows. The benchmark
excludes controller setup, granting access and JSON encoding.

## Refresh and retry

Retry the original request unchanged. If a peer changes membership or the
user moves the cursor, the old revision is stale even if the requested
membership already holds. Read a new snapshot before deciding what to do.

An equivalent `replaceItems` call preserves queued offers. Changing any ID,
label, enabled flag or row order closes every session on the controller,
even for an edit outside the visible scope. Restoring the old rows does
not reopen those sessions. After `revoked`, discard queued offers and
have the host reassess permissions before creating another session.
Calling `snapshot()` on a closed or expired session throws `StateError`.

## Authority

The host selects a session from its own trusted context. Never look up a
session using an incoming session ID. This field detects mismatched requests
and is visible to the caller. It provides no authentication. The scoped port
rechecks every write, including a modified or replayed offer.

Treat labels as untrusted data. Keep raw diagnostics, credentials, transport
and external effects outside this API. Even a scoped revision reveals that
something changed elsewhere on the same controller. Use separate controllers
for data requiring independent activity boundaries.

## Atomic edits in a trusted host

With a scoped `SelectionPort`, submit several absolute membership changes
against one revision. The host must already have granted write access to
every ID in the map.

```dart
final outcome = port.setSelectedBatch(
  {'orbit': true, 'mesa': false},
  revision: snapshot.revision,
);
```

The port checks the whole batch before changing any row. Even a redundant
edit must be writable and enabled. Omitted rows, including private selections,
keep their membership. The cursor and range anchor stay in place. A live
port reports one targetless `setSelection` transition with agent origin.
Only a changed batch advances the revision, once. An empty map at the
current revision is unchanged. A closed port returns `revoked` silently.

## Applying several offers together

Hosts can opt into `session.applyBatch` for a decoded JSON array of v1
requests. Keep using `apply` for a single request. Each object has the
same five fields as before. Route the array to the session chosen by
the host, just as for one request.

```dart
final snapshot = session.snapshot();
final requests = [
  for (final item in snapshot.items)
    if (item.request case final request?) request,
];
if (requests.isNotEmpty) {
  final result = session.applyBatch(jsonDecode(jsonEncode(requests)));
  print(result.code);
}
```

This example flips every offered row. A caller can send a subset.
Empty arrays, duplicate IDs (even identical requests), and mixed revisions
return `invalid`. Every request must match the session and version.
Validation errors produce no controller event. A well-formed array uses
the atomic port operation above and returns one result. Replaying a changed
batch returns `stale`. Read a fresh snapshot before making further edits.

## Reading a slice of a grant

A trusted host can call `port.readPage(limit: 20)` to materialize only the
first twenty granted rows. The returned total and zero-based offsets count
visible choices in display order, including disabled rows. Hidden choices
take no slots. An offset at or beyond the total yields an empty list.

For a consistent view, pass the first page's revision on subsequent calls.
If a user or another session advances the revision, the port returns null.
Start again at offset zero. Collection changes revoke the port as usual.
Each page reads directly from the grant's ordered indices, so reaching a
late page does not require projecting earlier rows.

## Paging through session offers

Choose a page size in trusted code. Retain the last page locally for
continuation and send its JSON to the client. Each page wraps an ordinary
v1 snapshot with `offset`, `total` and `hasMore`. The server chooses the
session and the previous page. Never trust a client-supplied offset or
session ID as proof of access.

```dart
final first = session.snapshotPage(limit: 20)!;
print(jsonEncode(first));
if (first.hasMore) {
  final next = session.snapshotPage(limit: 20, after: first);
  if (next == null) {
    // Discard outstanding offers and restart at the new revision.
    return;
  }
  print(jsonEncode(next));
}
```

You can combine offers from the same sequence in one `applyBatch`. A
changed write invalidates continuations. A page from another session is
an argument error. A closed or expired session throws just as for
`snapshot()`. Pages retain no references to earlier pages.

Compile `packages/kata/benchmark/session_page.dart` with `dart compile exe`
to measure 100 reads of the final 20 offers across increasingly large
grants. The median of five timed trials excludes setup, the first page
and JSON encoding.
