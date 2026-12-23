#!/bin/bash
set -euo pipefail

DEVICE_TYPE="com.apple.CoreSimulator.SimDeviceType.iPhone-17"
IOS_VERSION="27.3"
RUNTIME="com.apple.CoreSimulator.SimRuntime.iOS-$(echo "$IOS_VERSION" | tr '.' '-')"
RUNTIME_LABEL="iOS $IOS_VERSION"
DEVICE_NAME="iPhone17-iOS${IOS_VERSION}-Enriched-Markdown"

if ! xcrun simctl list runtimes | grep -q "$RUNTIME"; then
  echo "Error: $RUNTIME_LABEL runtime not found."
  echo "Install it in Xcode."
  exit 1
fi

if ! xcrun simctl list devices | grep -q "$DEVICE_NAME ("; then
  echo "Creating simulator '$DEVICE_NAME'..."
  xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE" "$RUNTIME"
fi

UDID=$(xcrun simctl list devices | grep "$DEVICE_NAME (" | head -1 | grep -oE '[A-F0-9-]{36}')

if [ -z "$UDID" ]; then
  echo "Error: Could not find UDID for '$DEVICE_NAME'"
  exit 1
fi

boot_simulator() {
  echo "Booting '$DEVICE_NAME' ($UDID)..."
  xcrun simctl boot "$UDID"
  # `bootstatus -b` exits before the app registry is ready on some runtimes.
  # Polling listapps for a built-in app is better signal that SpringBoard is up.
  echo "Waiting for simulator to finish booting (max 20s)..."
  SECONDS=0
  until xcrun simctl listapps "$UDID" 2>/dev/null | grep -q "com.apple.Preferences"; do
    if (( SECONDS >= 20 )); then
      echo "Timed out waiting for SpringBoard; continuing to build step to unstick the simulator."
      break
    fi
    sleep 2
  done
}

STATE=$(xcrun simctl list devices | grep "$UDID" | grep -oE '\(Booted\)|\(Shutdown\)' || true)
if [ "$STATE" != "(Booted)" ]; then
  boot_simulator
fi

# Typing must not depend on the host's region or keyboard: pin US English and
# turn off autocorrect, capitalization, spell-check and predictions, for the
# hardware keyboard too. They apply at boot, so the first setup reboots once.
sim_defaults() { xcrun simctl spawn "$UDID" defaults "$@"; }
KEYBOARD_KEYS=(KeyboardAutocapitalization KeyboardAutocorrection KeyboardCheckSpelling KeyboardPeriodShortcut
  SmartTyping HWKeyboardAutocapitalization HWKeyboardAutocorrection HWKeyboardPeriodShortcut)
PREDICTIVE_KEYS=(KeyboardPrediction KeyboardInlineCompletion)
keyboard_is_pinned() {
  [ "$(sim_defaults read -g AppleLocale 2>/dev/null || true)" = "en_US" ] || return 1
  for KEY in "${KEYBOARD_KEYS[@]}"; do
    [ "$(sim_defaults read com.apple.keyboard.preferences "$KEY" 2>/dev/null || true)" = "0" ] || return 1
  done
  for KEY in "${PREDICTIVE_KEYS[@]}"; do
    [ "$(sim_defaults read com.apple.keyboard.predictive "$KEY" 2>/dev/null || true)" = "0" ] || return 1
  done
}
if ! keyboard_is_pinned; then
  echo "Setting the simulator to US English with autocorrect off..."
  sim_defaults write -g AppleLanguages -array en-US
  sim_defaults write -g AppleLocale en_US
  sim_defaults write -g AppleKeyboards -array "en_US@sw=QWERTY;hw=Automatic" "emoji@sw=Emoji"
  for KEY in "${KEYBOARD_KEYS[@]}"; do
    sim_defaults write com.apple.keyboard.preferences "$KEY" -bool false
  done
  for KEY in "${PREDICTIVE_KEYS[@]}"; do
    sim_defaults write com.apple.keyboard.predictive "$KEY" -bool false
  done
  xcrun simctl shutdown "$UDID"
  boot_simulator
fi

# Xcode 26+ renamed Simulator.app to DeviceHub.app; fall back so setup does not abort.
open -a Simulator 2>/dev/null || open -a DeviceHub 2>/dev/null || true

echo "Simulator ready: $DEVICE_NAME ($UDID)"
echo "DEVICE_ID=$UDID"
