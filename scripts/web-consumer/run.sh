#!/usr/bin/env bash
# Installs a packed react-native-enriched-markdown tarball into a fresh
# web-only Vite app (no react-native) outside the workspace, the way an npm
# user gets it, and checks that:
#   - react-native is not installed and no native assets were downloaded;
#   - the package imports in plain Node;
#   - the app type-checks with skipLibCheck off (bundler and node16
#     resolution) and bundles with Vite.
#
# Usage: scripts/web-consumer/run.sh <tarball> <work dir>
set -euo pipefail

tarball="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
work="$2"
fixture="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/fixture"

rm -rf "$work"
mkdir -p "$work"
cp -R "$fixture/." "$work"
cd "$work"

npm install --no-audit --no-fund --foreground-scripts "$tarball" 2>&1 | tee install.log

pkg=node_modules/react-native-enriched-markdown
fail() { echo "FAIL: $*" >&2; exit 1; }

[ -d node_modules/react-native ] && fail "react-native was installed"
[ -e "$pkg/ios/vendor/.stamp" ] && fail "RaTeX was downloaded on a web-only install"
[ -e "$pkg/cpp/highlight/vendor/grammars/.stamp" ] && fail "grammars were downloaded on a web-only install"
# npm versions that block dependency scripts skip the postinstall; when it did
# run, it must have reported the web-only skip.
if grep -q "react-native-enriched-markdown\]" install.log; then
  grep -q "web-only install" install.log || fail "postinstall did not detect the web-only install"
fi

node --input-type=module -e "
  const m = await import('react-native-enriched-markdown');
  for (const name of ['EnrichedMarkdownText', 'EnrichedMarkdownTextInput', 'registerKaTeX', 'createMarkdownStream']) {
    if (!m[name]) throw new Error('missing export ' + name);
  }
  console.log('Node import OK:', Object.keys(m).length, 'exports');
"

npx tsc --noEmit
npx tsc --noEmit -p tsconfig.node16.json
npx vite build

grep -rl "md4c" dist/assets >/dev/null || fail "the WASM parser chunk is missing from the bundle"
echo "PASS: web-only consumer"
