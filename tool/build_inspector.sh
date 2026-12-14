#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/devtools_panel"

# DevTools discovers local extensions inside packages. Pub checks that
# directory even when Git excludes the generated files from the archive.
case "${1:-}" in
  --check) destination=../../build/inspector ;;
  "") destination=../../packages/kata/extension/devtools ;;
  *) echo "Usage: bash tool/build_inspector.sh [--check]" >&2; exit 2 ;;
esac

flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub --fatal-infos
flutter test --no-pub
flutter build web --no-pub --no-web-resources-cdn --no-wasm-dry-run --output "$destination/build"
cp config.yaml "$destination/"
