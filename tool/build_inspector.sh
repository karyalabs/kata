#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/devtools_panel"

destination=../../packages/kata/extension/devtools
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub --fatal-infos
flutter test --no-pub
flutter build web --no-pub --no-web-resources-cdn --output "$destination/build"
cp config.yaml "$destination/"
