# RFC 0004 · Agent sessions

**Experimental** · [Agent interoperability](https://github.com/karyalabs/kata/milestone/3)

A request can outlive its controller. A new list might have the same IDs
and the same revision number, even when the user is in another workspace.
So an agent never holds a controller. The host gives it an `AgentSession`: a
random session ID, an optional lifetime and named grants. Create a fresh
session for each scope and keep the session object in the host.

This document covers how long a request stays valid and whom to trust.
[RFC 0008](0008-interaction-contract.md#agent-grants) describes what a grant
allows, the request format, paging and batches.

```dart
import 'dart:convert';

import 'package:kata/agent.dart';
import 'package:kata/kata.dart';

void main() {
  final projects = SelectionController(const [
    Choice('orbit', 'Orbit'),
    Choice('mesa', 'Mesa'),
  ]);
  final session = AgentSession(
    grants: {
      'projects': projects.grant(
        visible: ['orbit', 'mesa'],
        writable: ['orbit'],
      ),
    },
    lifetime: const Duration(minutes: 5),
  );
  print(jsonEncode(session.describe()));

  // The agent decides on revision 0, then the user moves the cursor.
  final queued = jsonEncode({
    'format': AgentSession.requestFormat,
    'version': AgentSession.version,
    'revision': 0,
    'body': {
      'session': session.id,
      'grant': 'projects',
      'intent': const Select('orbit').toJson(),
    },
  });
  projects.apply(const MoveActive(by: 1), origin: Origin.keyboard);
  final result = session.apply(jsonDecode(queued));
  assert(result.code == ResultCode.stale);

  session.revoke();
  projects.dispose();
}
```

Decode JSON before calling `apply`, and reject invalid JSON at the host
boundary. An agent in the same isolate can skip the JSON and pass a typed
intent to `applyIntent`, with the same checks.

## Results

Send `Result.code.code` to the client. An accepted result also carries the
grant's new description, so the agent can continue without another read.

| Code | Meaning |
| --- | --- |
| `changed` | The intent changed state once. |
| `unchanged` | The requested state already holds at this revision. |
| `denied` | The ID is unknown, hidden or read-only, or the grant does not allow the intent. |
| `disabled` | The item is writable but disabled. |
| `unavailable` | The intent does not apply now, such as a drop with nothing grabbed. |
| `stale` | The controller changed. Read a fresh view before deciding again. |
| `wrong_session` | The request belongs to another session. Discard it. |
| `expired` | The optional elapsed-time limit has passed. |
| `revoked` | The session or grant closed through revocation, a data change or controller disposal. |
| `invalid` | The request has an invalid shape or an unknown intent. |
| `unsupported_version` | The integer version is unknown. |

Calling `describe()` on an expired or revoked session throws `StateError`. A
closed grant in an open session is listed as `{"closed": true}`.

## Refresh and retry

Retry the original request unchanged. If a peer changes membership or the
user moves the cursor, the old revision is stale even if the requested
state already holds. Read a new description before deciding what to do.
Prefer absolute intents such as `Select` and `Deselect` over `Toggle`, so a
retry at a fresh revision cannot undo the first attempt.

Replacing the data with equivalent data (`replaceItems`, `replaceTiles`,
`replaceCommands`) keeps queued requests alive. Any real change closes every
grant on that controller, even for an edit outside the visible scope, and
before observers hear of the new data. Restoring the old rows does not reopen
them. After `revoked`, discard queued requests and have the host reassess
permissions before creating another session.

## Authority

The host selects a session from its own trusted context. Never look up a
session using an incoming session ID. This field detects mismatched requests
and is visible to the caller. It provides no authentication. The grant
rechecks every write, including a modified or replayed request.

Treat labels as untrusted data. Keep raw transitions, credentials, transport
and external effects outside this API. Even a scoped revision reveals that
something changed elsewhere on the same controller. Use separate controllers
for data requiring independent activity boundaries.

The host does see everything. Each attempt on an open grant, including a
stale or denied one, is a transition with `Origin.agent`, so a log or the
[inspector](0003-inspection.md) can show what an agent tried. A malformed
request, a wrong session, a closed grant or an intent for another kind of
controller never reaches the controller.
