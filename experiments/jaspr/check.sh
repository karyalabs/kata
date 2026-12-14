#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ "${1:-}" != "" && "${1:-}" != "--build-only" ]]; then
  echo "Usage: bash experiments/jaspr/check.sh [--build-only]" >&2
  exit 2
fi
build_only=false
if [[ "${1:-}" == "--build-only" ]]; then
  build_only=true
fi

dart pub get --enforce-lockfile
if [[ "$build_only" == false ]]; then
  dart format --output=none --set-exit-if-changed bin lib web
  dart analyze --fatal-infos
fi

mkdir -p build/controlled
(
  dart compile js -O2 --no-source-maps web/main.client.dart -o build/main.client.dart.js
  dart run bin/render.dart
) &
pid_default=$!
(
  dart compile js -O2 --no-source-maps -Dcontrolled=true web/main.client.dart -o build/controlled/main.client.dart.js
  dart run -Dcontrolled=true bin/render.dart
) &
pid_controlled=$!
wait "$pid_default"
wait "$pid_controlled"

if [[ "$build_only" == false ]]; then
  node --test ../../tool/browser/jaspr-trial.test.js
fi
