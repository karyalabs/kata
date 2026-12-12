#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
flutter pub get
dart format --output=none --set-exit-if-changed packages example/lib example/test
dart analyze --fatal-infos
(cd packages/kata && dart test)
(cd packages/kata_flutter && flutter test --no-pub)
(cd example && flutter test --no-pub && flutter build web --no-pub --no-web-resources-cdn)
