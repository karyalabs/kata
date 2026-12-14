#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

flutter pub get
bash tool/build_inspector.sh --check
dart format --output=none --set-exit-if-changed packages example/lib example/test example/browser example/tool
dart analyze --fatal-infos

(cd packages/kata && dart test)
(cd packages/kata_flutter && flutter test --no-pub)
(
  cd example
  flutter test --no-pub --enable-vmservice --dart-define=KATA_INSPECT=true tool/inspect_lab_test.dart
  flutter test --no-pub
  if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
    dart test -p chrome browser/form_values_test.dart
    # Each suite needs keyboard focus in its own frame.
    MOZ_HEADLESS=1 dart test -p firefox -j 1 \
      browser/form_values_test.dart browser/option_ids_test.dart
  fi
  flutter build web \
    --no-pub \
    --no-web-resources-cdn \
    --no-wasm-dry-run \
    --base-href /kata/app/flutter/ \
    --output ../build/site/kata/app/flutter
)

flutter_app=build/site/kata/app/flutter
grep -q '<base href="/kata/app/flutter/">' "$flutter_app/index.html"
test -s "$flutter_app/canvaskit/canvaskit.wasm"

dart compile js -O2 --no-source-maps example/browser/main.dart -o build/lab.js
python3 tool/package_lab.py
