#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

dart pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed bin lib web
dart analyze --fatal-infos
mkdir -p build
dart compile js -O2 --no-source-maps web/main.client.dart -o build/main.client.dart.js
dart run bin/render.dart
mkdir -p build/controlled
dart compile js -O2 --no-source-maps -Dcontrolled=true web/main.client.dart -o build/controlled/main.client.dart.js
dart run -Dcontrolled=true bin/render.dart
node --test ../../tool/browser/jaspr-trial.test.js
