#!/usr/bin/env bash
# Compile md4c + the WASM wrapper to a single self-contained JS file.
#
# Prerequisites:
#   brew install emscripten    # macOS
#   # or follow https://emscripten.org/docs/getting_started/downloads.html
#
# Usage:
#   bash packages/core/cpp/wasm/build.sh
#
# Output:
#   packages/react-native-enriched-markdown/src/web/wasm/md4c.js
#
# NOTE: the committed md4c.js is an artifact, and the docs under docs/ describe
# what the *committed* one can do - not what this source can. Nothing rebuilds
# it on install, prepare or prepack, so a change under packages/core/cpp reaches
# native immediately and web only once someone runs this script. It had been
# behind by a release cycle and a whole feature (#765's video blocks, which the
# web renderer already had a VideoRenderer for) before anyone noticed, which is
# why scripts/test-web-bundle.mjs now compares the committed bundle against the
# same golden AST dump as the host parser, in CI.
#
# That test catches a stale bundle, not stale prose: after rebuilding, re-read
# whatever docs/ says about what web does and does not support, and update it in
# the same commit as the artifact.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CPP_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../../.." && pwd)"
OUT_DIR="${OUT_DIR:-$REPO_ROOT/packages/react-native-enriched-markdown/src/web/wasm}"

mkdir -p "$OUT_DIR"

# Intermediates stay out of the source tree: a failed link used to leave
# enrmrkd.o sitting next to the bundle.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PREFIX_MAP="-ffile-prefix-map=$REPO_ROOT=."

EMSCRIPTEN_VERSION=7.0.1
EMSCRIPTEN_FOUND="$(emcc -dumpversion)"
if [ "${EMSCRIPTEN_FOUND%%-*}" != "$EMSCRIPTEN_VERSION" ]; then
  echo "warning: the committed md4c.js is built with emscripten $EMSCRIPTEN_VERSION, this is $EMSCRIPTEN_FOUND, so the bundle will differ byte for byte" >&2
fi

echo "Building md4c WASM…"

# Compile the C file separately (no -std=c++17)
emcc \
  -I "$CPP_ROOT" \
  "$PREFIX_MAP" \
  -Oz \
  -flto \
  -c "$CPP_ROOT/enrmrkd/enrmrkd.c" \
  -o "$WORK/enrmrkd.o"

emcc \
  -I "$CPP_ROOT" \
  "$PREFIX_MAP" \
  -Oz \
  -flto \
  -c "$CPP_ROOT/enrmrkd/enrmrkd-entity.c" \
  -o "$WORK/enrmrkd-entity.o"

# Compile C++ sources and link everything together. em++, not emcc: emscripten
# 6.0.6 turned DEFAULT_TO_CXX off, so emcc no longer links the C++ runtime.
em++ \
  "$SCRIPT_DIR/md4c_wasm.cpp" \
  "$SCRIPT_DIR/ASTSerializer.cpp" \
  "$SCRIPT_DIR/StreamingParse.cpp" \
  "$SCRIPT_DIR/StreamingAnimation.cpp" \
  "$CPP_ROOT/parser/MD4CParser.cpp" \
  "$CPP_ROOT/parser/StreamingSession.cpp" \
  "$CPP_ROOT/parser/StreamingFilter.cpp" \
  "$CPP_ROOT/parser/BlockKinds.cpp" \
  "$CPP_ROOT/parser/BlockSlots.cpp" \
  "$CPP_ROOT/parser/DocumentStore.cpp" \
  "$CPP_ROOT/parser/StreamingEffects.cpp" \
  "$CPP_ROOT/parser/StreamingPacer.cpp" \
  "$CPP_ROOT/highlight/CodeBlockLanguages.cpp" \
  "$CPP_ROOT"/repair/*.cpp \
  "$CPP_ROOT"/input/*.cpp \
  "$WORK/enrmrkd.o" \
  "$WORK/enrmrkd-entity.o" \
  -I "$CPP_ROOT" \
  -I "$CPP_ROOT/enrmrkd" \
  -I "$CPP_ROOT/parser" \
  -I "$CPP_ROOT/repair" \
  -I "$CPP_ROOT/input" \
  -I "$SCRIPT_DIR" \
  "$PREFIX_MAP" \
  -Oz \
  -flto \
  -std=c++17 \
  -Wswitch \
  -s WASM=1 \
  -s SINGLE_FILE=1 \
  -s TEXTDECODER=1 \
  -s EXPORTED_FUNCTIONS='["_parseMarkdown","_parseStreamingMarkdown","_displayLanguageName","_parseInput","_serializeInput","_streamingEffectsCreate","_streamingEffectsDestroy","_streamingEffectsConfigure","_streamingEffectsNoteArrival","_streamingEffectsFinish","_streamingEffectsReset","_streamingEffectsChangesOverTime","_streamingEffectsAnimatedRange","_streamingEffectsLookEnd","_streamingEffectsLooks","_streamingPacerCreate","_streamingPacerDestroy","_streamingPacerUpdate","_streamingPacerDrained","_streamingPacerRevealed","_streamingPacerWaiting","_malloc","_free"]' \
  -s EXPORTED_RUNTIME_METHODS='["ccall","cwrap","UTF8ToString","HEAP16","HEAPU16","HEAP32","HEAPF32"]' \
  -s ENVIRONMENT='web' \
  -s MODULARIZE=1 \
  -s EXPORT_NAME='createMd4cModule' \
  -s STACK_SIZE=8MB \
  -s INITIAL_MEMORY=16MB \
  -s MAXIMUM_MEMORY=512MB \
  -s ALLOW_MEMORY_GROWTH=1 \
  -s GROWABLE_ARRAYBUFFERS=0 \
  -o "$OUT_DIR/md4c.js"

# Ship the glue as an ES module. The package's `lib/module` is `"type": "module"`,
# where strict-ESM bundlers (Vite, webpack) do not run the UMD footer emscripten
# writes, so the factory never gets exported. `-s EXPORT_ES6` would fix that too
# but reads `import.meta.url`, which Metro does not transform; with SINGLE_FILE
# the script URL is unused anyway, so swap only the footer.
node -e '
  const fs = require("fs");
  const file = process.argv[1];
  const umd = ";if(typeof exports===\"object\"&&typeof module===\"object\"){module.exports=createMd4cModule;module.exports.default=createMd4cModule}else if(typeof define===\"function\"&&define[\"amd\"])define([],()=>createMd4cModule);";
  const src = fs.readFileSync(file, "utf8");
  if (src.split(umd).length !== 2) {
    console.error("md4c.js: emscripten UMD footer not found; update build.sh for this emscripten version.");
    process.exit(1);
  }
  fs.writeFileSync(file, src.replace(umd, ";export default createMd4cModule;"));
' "$OUT_DIR/md4c.js"

echo "Done → $OUT_DIR/md4c.js"
