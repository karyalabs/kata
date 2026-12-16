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
# kata depends on kiso through git until kiso is on pub.dev, and pub
# rejects git dependencies. Restore this dry run once kiso is published.
if ! grep -q 'url: https://github.com/karyalabs/kiso.git' packages/kata/pubspec.yaml; then
  (cd packages/kata && dart pub publish --dry-run)
fi
(cd packages/kata_flutter && flutter pub publish --dry-run)
