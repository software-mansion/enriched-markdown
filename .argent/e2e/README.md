# E2E tests

End-to-end UI tests for the example apps, run with [Argent](https://argent.swmansion.com) on an iOS simulator and an Android emulator.

```
.argent/e2e/
├── react-native/
│   ├── text/      ← EnrichedMarkdownText in the React Native example
│   └── input/     ← EnrichedMarkdownTextInput in the React Native example
├── ios-example/     ← the native iOS example app
├── android-example/ ← the native Android example app
└── qa-*.yaml        ← iOS QA fixtures, see apps/ios-example/QA.md
```

Each of these folders has `basic/` (the smoke suite) and `advanced/`. Screenshot baselines sit next to the tests, in `__baselines__/<test>/`, one image per platform.

## Running

Install the CLI once with `npm install -g @swmansion/argent` (0.39.0 or newer). Then use the yarn scripts from the repository root:

| Script | What it runs |
|---|---|
| `yarn test:e2e:ios` / `:android` | All React Native tests on one platform. |
| `yarn test:e2e:mobile` | All React Native tests, iOS then Android. |
| `yarn test:e2e:smoke:ios` / `:android` / `:mobile` | Only the `basic/` tests. |
| `yarn test:e2e:advanced:ios` / `:android` / `:mobile` | Only the `advanced/` tests. |
| `yarn test:e2e:ios-native`, `yarn test:e2e:android-native` | The native example apps (add `:smoke` for `basic/` only). |
| `...:update-screenshots` | Write new baselines instead of comparing. |

The scripts create and boot a pinned device (iPhone 17 on iOS 27.3, Pixel 9 on API 36), set it to US English with autocorrect off, and build the app when it is not installed. Pass `--rebuild` to force a build.

To run one test or folder, pass its path:

```sh
scripts/e2e/run-tests.sh --platform ios .argent/e2e/react-native/text/basic/block_elements/table.yaml
```

When a test fails, its screenshots (baseline, current and diff) are in `.argent/e2e-output/<platform>-<app>/`, for example `.argent/e2e-output/ios-rn/`. Each run clears only its own folder.

## Writing a test

Copy a test close to what you need. Most `text/` tests paste Markdown into the playground and compare the preview:

```yaml
version: 3
requires:
  platform: [ios, android]
steps:
  - launch: swmansion.enriched.markdown.example
  - await: { visible: { id: home-block-playground }, timeout: 60000 }
  - tap: { id: home-block-playground }
  - await: { visible: { id: set-markdown-button } }
  - tap: { id: set-markdown-button }
  - tap: { id: set-markdown-input }
  - await: { idle: true }
  - tool: paste
    args:
      text: |
        | col1 | col2 |
        | ---- | ---- |
        | a    | b    |
  - tap: { id: set-markdown-confirm }
  - await: { hidden: { id: set-markdown-input } }
  - await: { idle: true }
  - swipe: up
  - swipe: up
  - await: { idle: true }
  - snapshot: { name: table_display, cropOn: { id: preview-container }, maxMismatch: 0 }
```

- Find elements by `id` (the `testID`, `accessibilityIdentifier` or `testTag`).
- `input/` tests type into the editor with `tool: keyboard` instead of pasting, because typing is what they test.
- Wait with `await: { idle: true }` before a paste, a swipe or a tap that follows a screen change. Without it, the step can land too early, mostly on Android.
- Swipe up before a preview snapshot. A snapshot only shows what is on screen.
- Limit a test to one platform with `requires: { platform: ios }`.
- Run the new test once with `--update-screenshots`, look at the baseline it wrote, and commit it with the test.

`argent e2e check <file>` checks a test without a device. The [Argent docs](https://docs.swmansion.com/argent/) list every step.

## Good to know

- A snapshot ignores pixels whose color moves by less than about 10%. It catches layout, size and text changes, but not a slightly different shade.
- Android captures are scaled down to 2048 px on the long side.
- Run one platform at a time. The Android emulator shares its clipboard with your Mac, and the simulator copies your Mac's clipboard. A paste on one device can end up in a test on the other.
- An Android run also replaces what is on your Mac's clipboard.
