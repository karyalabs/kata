#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

flutter pub get
selection=$(dart run packages/kata/example/example.dart)
if [[ "$selection" != orbit ]]; then
  printf 'Expected the core example to select orbit, got %s\n' "$selection" >&2
  exit 1
fi
(cd packages/kata_flutter && flutter test --no-pub example/example.dart)

for package in packages/kata packages/kata_flutter; do
  cmp LICENSE "$package/LICENSE"
done
# pub rejects git dependencies when publishing, and kiso is a git dependency
# during development. Set KATA_RELEASE=1 at release time to run the dry runs.
if [[ "${KATA_RELEASE:-}" == 1 ]]; then
  (cd packages/kata && dart pub publish --dry-run)
  (cd packages/kata_flutter && flutter pub publish --dry-run)
fi
