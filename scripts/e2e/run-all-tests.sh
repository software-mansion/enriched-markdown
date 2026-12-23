#!/bin/bash
# run-all-tests.sh - run e2e tests on both iOS and Android sequentially.
#
# Usage:
#   ./run-all-tests.sh [options] [test ...]
#
# All options (--suite, --update-screenshots, --rebuild, test files, etc.) are
# forwarded to run-tests.sh for each platform.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "=== iOS ==="
"$SCRIPT_DIR/run-tests.sh" --platform ios "$@"

echo ""
echo "=== Android ==="
"$SCRIPT_DIR/run-tests.sh" --platform android "$@"
