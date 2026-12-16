# Package readiness review

[Issue #15](https://github.com/karyalabs/kata/issues/15) covers preparation.
**Release decision pending.** Both packages remain at `0.0.1-dev.0` with
`publish_to: none`. No package was uploaded.

## Compatibility

The [composition trial](0002-picker-composition.md) and
[shared widget tests](../example/test/picker_contract_test.dart) exercise
a dropdown, command palette and tag picker. Keep one picker controller for
query, cursor and commitment. The three hosts share navigation and filtering
while choosing their own layout and dismissal policy. Small fixed collections
provide limited evidence for async results or large datasets. Keep the API
experimental pending those trials and platform screen-reader checks.

For existing checkouts, move from `dispatch` to `apply` with typed
intents (a `Transition` with a null intent is a host collection change),
and review grants after changing a collection. Flutter hosts need
Flutter 3.50.0 or newer. The eager list remains available for variable-size
rows. See the [core](../packages/kata/CHANGELOG.md) and
[binding](../packages/kata_flutter/CHANGELOG.md) migration notes.

## Checks on 2026-12-13 UTC

The pub.dev package API returned HTTP 404 for both [kata](https://pub.dev/api/packages/kata)
and [kata_flutter](https://pub.dev/api/packages/kata_flutter). Neither lookup
found a public record at that time. This does not establish availability,
ownership or reservation of either name.

Dart 3.14.3 and Flutter 3.50.3 produced the following results from a clean
checkout. Both package licenses matched the root MIT license byte for byte.
The examples also passed in separate projects using the local path instructions.

| Package | Example | Dry run |
| --- | --- | --- |
| [kata](../packages/kata/README.md) | Printed `orbit` | Exit 0, no warnings, 20 KB |
| [kata_flutter](../packages/kata_flutter/README.md) | Tap selected Orbit and updated its label | Exit 0, no warnings, 17 KB |

CI runs [the package checks](../tool/check_packages.sh) after the lab build.
To repeat them locally, run the following from a clean repository root.
Uncommitted manifest changes can produce a warning and exit 65.

```sh
bash tool/check_packages.sh
```

During development kata depends on kiso's `main` branch through git, so the
publish dry runs are off by default. At a release milestone, switch kiso back
to a hosted version and run `KATA_RELEASE=1 bash tool/check_packages.sh`.

## Separate release decision

A [dry run](https://dart.dev/tools/pub/cmd/pub-lish#dry-run-or-n) validates
the local archive. It cannot confirm server acceptance or publisher rights.
Workspace resolution also masks a release blocker for `kata_flutter`. Its
dependency on `kata: ^0.0.1-dev.0` needs a compatible hosted core release.

Before changing either publication guard, maintainers must decide whether
to release, confirm names and publisher access, and choose versions and
compatibility commitments. If approved, review the core first. Verify that
the binding resolves the hosted core outside the workspace without overrides
and repeat validation against the final manifests.
