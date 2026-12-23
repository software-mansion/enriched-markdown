#!/bin/bash

# run-tests.sh - set up a device, build the example app, and run its Argent e2e tests.
#
# Usage:
#   ./run-tests.sh --platform <ios|android> [--app <rn|ios-native|android-native>]
#                  [--suite <all|smoke|advanced>] [--update-screenshots] [--rebuild] [tests...]
#
# Opts:
#   --platform            Required. Target platform, either ios or android.
#
#   --app                 Which app to test: rn (default), android-native, or ios-native.
#
#   --suite               all (default), smoke (the basic tests) or advanced.
#
#   --update-screenshots  Write the screenshot baselines instead of comparing against them.
#
#   --rebuild             Force a rebuild and install, even if the app is already
#                           installed on the device.
#
#   tests                 Test files or directories under .argent/e2e to run instead of
#                           the suite.
#
# Examples:
#   ./run-tests.sh --platform ios
#   ./run-tests.sh --platform android --suite smoke
#   ./run-tests.sh --platform ios .argent/e2e/react-native/text/basic/block_elements/table.yaml
#   ./run-tests.sh --platform android --update-screenshots --rebuild

set -euo pipefail

MIN_ARGENT_VERSION="0.39.0"

if ! command -v argent >/dev/null 2>&1; then
  echo "Error: argent CLI not found. Install it with: npm install -g @swmansion/argent" >&2
  exit 1
fi

ARGENT_VERSION=$(argent --version)
if ! printf '%s\n%s\n' "$MIN_ARGENT_VERSION" "$ARGENT_VERSION" | sort -VC; then
  echo "Error: argent $ARGENT_VERSION is too old, minimum required is $MIN_ARGENT_VERSION" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
E2E_ROOT=".argent/e2e"
APP="rn"

PLATFORM=""
SUITE="all"
UPDATE_SCREENSHOTS=""
REBUILD=""
TESTS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --platform)           PLATFORM="$2"; shift 2 ;;
    --app)                APP="$2"; shift 2 ;;
    --suite)              SUITE="$2"; shift 2 ;;
    --update-screenshots) UPDATE_SCREENSHOTS="true"; shift ;;
    --rebuild)            REBUILD="true"; shift ;;
    --)                   shift ;;
    *)                    TESTS+=("$1"); shift ;;
  esac
done

case "$APP" in
  rn)
    BUNDLE_ID="swmansion.enriched.markdown.example"
    APP_DIRS=("$E2E_ROOT/react-native/text" "$E2E_ROOT/react-native/input")
    ;;
  android-native)
    BUNDLE_ID="swmansion.enriched.markdown.android.example"
    APP_DIRS=("$E2E_ROOT/android-example")
    if [ "$PLATFORM" != android ]; then
      echo "Error: --app android-native requires --platform android" >&2
      exit 1
    fi
    ;;
  ios-native)
    BUNDLE_ID="swmansion.enriched.markdown.ios.example"
    APP_DIRS=("$E2E_ROOT/ios-example")
    if [ "$PLATFORM" != ios ]; then
      echo "Error: --app ios-native requires --platform ios" >&2
      exit 1
    fi
    ;;
  *)
    echo "Error: unknown --app value '$APP'. Use rn, android-native, or ios-native." >&2
    exit 1
    ;;
esac

if [ ${#TESTS[@]} -eq 0 ]; then
  for DIR in "${APP_DIRS[@]}"; do
    case "$SUITE" in
      all)      TESTS+=("$DIR") ;;
      smoke)    TESTS+=("$DIR/basic") ;;
      advanced) TESTS+=("$DIR/advanced") ;;
      *)        echo "Error: unknown --suite value '$SUITE'. Use all, smoke, or advanced." >&2; exit 1 ;;
    esac
  done
fi

case "$PLATFORM" in
  ios)      SETUP="$SCRIPT_DIR/setup-ios-simulator.sh" ;;
  android)  SETUP="$SCRIPT_DIR/setup-android-emulator.sh" ;;
  *)        echo "Error: --platform is required. (--platform <ios|android>)" >&2; exit 1 ;;
esac

# Suppress the RN example's LogBox for this run so warning overlays never corrupt
# the screenshot assertions. The flag file is a bundled source input, so the
# build/Metro picks it up. Only the RN app uses it, so leave the native-example
# apps untouched; the original file bytes are restored on exit.
E2E_FLAG_FILE="$REPO_ROOT/apps/react-native-example/e2e-config.json"
E2E_FLAG_BACKUP=""
if [ "$APP" = "rn" ]; then
  E2E_FLAG_BACKUP="$(mktemp)"
  cp "$E2E_FLAG_FILE" "$E2E_FLAG_BACKUP"
  node -e 'const f=process.argv[1],fs=require("fs");const c=JSON.parse(fs.readFileSync(f,"utf8"));c.disableLogBox=true;fs.writeFileSync(f,JSON.stringify(c,null,2)+"\n");' "$E2E_FLAG_FILE"
fi

cleanup() {
  if [ -n "$E2E_FLAG_BACKUP" ] && [ -f "$E2E_FLAG_BACKUP" ]; then
    mv "$E2E_FLAG_BACKUP" "$E2E_FLAG_FILE"
  fi
  if [ -n "${DEVICE_ID:-}" ]; then
    if [ "$PLATFORM" = ios ]; then
      xcrun simctl shutdown "$DEVICE_ID" 2>/dev/null || true
    else
      adb -s "$DEVICE_ID" emu kill 2>/dev/null || true
    fi
  fi
}
trap cleanup EXIT

SETUP_OUTPUT=$("$SETUP" 2>&1)
echo "$SETUP_OUTPUT"
DEVICE_ID=$(echo "$SETUP_OUTPUT" | grep "^DEVICE_ID=" | cut -d= -f2)

app_installed() {
  if [ "$PLATFORM" = ios ]; then
    xcrun simctl listapps "$DEVICE_ID" 2>/dev/null | grep -q "$BUNDLE_ID"
  else
    adb -s "$DEVICE_ID" shell pm list packages "$BUNDLE_ID" 2>/dev/null | grep -q "$BUNDLE_ID"
  fi
}

if [ -n "$REBUILD" ] || ! app_installed; then
  [ -n "$REBUILD" ] && echo "=== rebuild forced, building and installing ==="
  [ -z "$REBUILD" ] && echo "=== App ($BUNDLE_ID) not found, building and installing ==="
  if [ "$APP" = "android-native" ]; then
    yarn workspace enriched-markdown-android-example build:android-native
    adb -s "$DEVICE_ID" install -r "$REPO_ROOT/apps/android-example/app/build/outputs/apk/debug/app-debug.apk"
  elif [ "$APP" = "ios-native" ]; then
    IOS_SIMULATOR_UDID="$DEVICE_ID" yarn workspace enriched-markdown-ios-example build
    IOS_APP=$(find "$REPO_ROOT/apps/ios-example/build" -name 'EnrichedMarkdownExample.app' -path '*Debug-iphonesimulator*' | head -1)
    if [ -z "$IOS_APP" ]; then
      echo "Error: EnrichedMarkdownExample.app not found after build" >&2
      exit 1
    fi
    xcrun simctl install "$DEVICE_ID" "$IOS_APP"
  elif [ "$PLATFORM" = ios ]; then
    yarn react-native-example ios --udid "$DEVICE_ID"
  else
    yarn react-native-example android --device "$DEVICE_ID"
  fi
else
  echo "=== App ($BUNDLE_ID) already installed, skipping build ==="
fi

# The setup can reboot the device, which leaves Argent's services for it stale.
argent run stop-all-simulator-servers --devices "$DEVICE_ID" >/dev/null 2>&1 || true

OUTPUT_DIR="$REPO_ROOT/.argent/e2e-output/$PLATFORM-$APP"
RUN_FLAGS=(--platform "$PLATFORM" --device "$DEVICE_ID" --output "$OUTPUT_DIR")
[ -n "$UPDATE_SCREENSHOTS" ] && RUN_FLAGS+=(--update-baselines)

cd "$REPO_ROOT"
rm -rf "$OUTPUT_DIR"
FAILED=0
for TEST in "${TESTS[@]}"; do
  echo "=== Running $TEST ==="
  if [ -d "$TEST" ]; then
    argent e2e run "$TEST" --recursive "${RUN_FLAGS[@]}" || FAILED=1
  else
    argent e2e run "$TEST" "${RUN_FLAGS[@]}" || FAILED=1
  fi
done

if [ "$FAILED" -ne 0 ]; then
  echo "Some tests failed. Failed screenshots and steps are in $OUTPUT_DIR"
fi
exit "$FAILED"
