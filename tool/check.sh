#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

flutter pub get
dart format --output=none --set-exit-if-changed packages example/lib example/test
dart analyze --fatal-infos

(cd packages/kata && dart test)
(cd packages/kata_flutter && flutter test --no-pub)
(
  cd example
  flutter test --no-pub
  flutter build web \
    --no-pub \
    --no-web-resources-cdn \
    --base-href /kata/app/ \
    --output ../build/site/kata/app
)

cp tool/lab-headers build/site/_headers
cp docs/brand/social.png build/site/kata/app/social.png
grep -q '<base href="/kata/app/">' build/site/kata/app/index.html
test -s build/site/kata/app/canvaskit/canvaskit.wasm
