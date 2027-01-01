---
name: verify
description: How to prove a change in enriched-markdown is correct, looks the same, and that a claimed gain is real - the commands, the rules for comparing pictures and streamed text, the bar for speed, and the checks that people forget. Use before calling any change in this repository done, before a PR, and whenever asked to verify, test or benchmark here.
---

# verify: enriched-markdown

Run what the changed files need, on the final code. CI (`.github/workflows/ci.yml`) runs a job only for the paths it reads; its `changes` job is the full list of which path needs which job. CI does a few things that are not in the table, because they are slow by hand: the SwiftPM build of React Native with features turned off, and the npm package packed, installed and built in a fresh web app.

## Setup

`yarn install --immutable`, then `yarn prepare` (it also fetches the LaTeX engine and the highlighting grammars, which are not committed; without them the native packages do not build and the highlight tests are skipped). Node version: `.nvmrc`. The Android commands need `ANDROID_HOME`.

## Correct

All from the root of the repository.

| Changed                             | Command                                                                                                                                                                                                                                                                                                                                                                                                                  |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| C++ (`packages/core/cpp/`)          | `./scripts/test-core-parser.sh` (parser, streaming, golden tree, symbols; downloads upstream MD4C once)                                                                                                                                                                                                                                                                                                                  |
|                                     | `yarn core:test` (repair, LaTeX speech, effects, input, highlighting)                                                                                                                                                                                                                                                                                                                                                    |
|                                     | `CORE_CMAKE_ARGS="-DCMAKE_BUILD_TYPE=Debug -DCORE_SANITIZE=undefined" yarn core:test` (CI adds `address`, which can hang on a Mac)                                                                                                                                                                                                                                                                                       |
|                                     | `node scripts/test-web-bundle.mjs` and, with Emscripten 7.0.1, `bash packages/core/cpp/wasm/build.sh`: the committed web parser must equal a fresh build. After a change in `highlight/`, `wasm/` or the grammars also `node packages/core/cpp/wasm/build-highlight.mjs`, for the web highlighter: `git diff` of `web-highlight/` and `src/web/codeHighlightGrammars.ts` in the React Native package must stay empty too |
|                                     | `yarn lint-clang:core-parser` and `yarn workspace @enriched-markdown/core lint-clang`                                                                                                                                                                                                                                                                                                                                    |
| iOS package                         | `IOS_SIMULATOR_UDID=<udid> yarn test:ios-native`                                                                                                                                                                                                                                                                                                                                                                         |
|                                     | `swiftlint lint --strict` in `packages/enriched-markdown-ios`                                                                                                                                                                                                                                                                                                                                                            |
|                                     | `yarn workspace enriched-markdown-ios-example build:ios-native` (with the same variable)                                                                                                                                                                                                                                                                                                                                 |
| Android package                     | `yarn test:android-native`                                                                                                                                                                                                                                                                                                                                                                                               |
|                                     | `yarn workspace @enriched-markdown/android lint:android-native` (ktlint and Android lint)                                                                                                                                                                                                                                                                                                                                |
|                                     | `yarn workspace enriched-markdown-android-example build:android-native`                                                                                                                                                                                                                                                                                                                                                  |
| React Native, native code           | `pod install` in `apps/react-native-example/ios`, then `yarn test:ios`; `yarn test:ios-spm` (writes local paths into the library's `Package.swift`: undo those, keep your own edits); `yarn test:android`; `yarn lint-clang:android`, `yarn lint-clang:ios` (also reads the downloaded headers in `ios/vendor/`; errors there are not yours), `yarn lint-kotlin`                                                         |
| JS, TS, web                         | `yarn typecheck`, `yarn test`, `yarn workspace react-native-enriched-markdown-web-example typecheck`, `yarn workspace react-native-enriched-markdown-vite-example build`, `yarn lint` (after `yarn core:test` remove `build/core-tests` first: ESLint trips over its `compiler_depend.ts` files)                                                                                                                         |
| `package.json`, entry points, types | `node scripts/check-web-entry.mjs`, `node scripts/check-native-types.mjs` after `yarn prepare`                                                                                                                                                                                                                                                                                                                           |
| `.github/workflows/`, `turbo.json`  | `node scripts/check-ci-filters.mjs`, `node scripts/check-ci-gate.mjs`                                                                                                                                                                                                                                                                                                                                                    |
| `docs/`                             | `yarn`, `yarn build`, `yarn check-llms`, `yarn check-examples` in `docs/`                                                                                                                                                                                                                                                                                                                                                |
| What a user sees in an app          | the E2E flows named in `CONTRIBUTING.md`, with `-- --rebuild`, or they test the app that is already installed                                                                                                                                                                                                                                                                                                            |

**The C++ core is shared.** iOS, Android, React Native and web compile the same files, and React Native publishes a nightly from `main`. So a change in `packages/core/cpp`:

- needs the C++ rows above **and** the tests of every platform that compiles it;
- leaves the golden tree (`packages/core/cpp/tests/golden/ast.txt`) and the committed web parser as they are, unless changing them is the point of the PR and its description says so;
- puts new behaviour of a shared function behind an option that is off by default;
- when it touches parsing or streaming, is compared with `main`: build the same small program at `origin/main` and at the branch, give both the same documents in the same random pieces (write down the seeds), write out what each update would show, and diff the two outputs. They are equal, or every difference is listed.

**Forgotten before:** a new C++ file that one build does not know about (the iOS package links it through a symlink, others list files: `Package.swift`, the podspecs, `CMakeLists.txt`, `scripts/test-core-parser.sh`, the web build, `yarn generate-spm-header-paths`); formatting of C++; grammars missing in a fresh worktree; a path that CI does not watch.

## Looks the same

Nobody should see a difference that the PR does not announce. A test that compares attributes is not enough: equal attributes can still draw differently, so compare pictures, and look at them.

1. Same device, same OS, same settings for both sides. Capture `main`, then the branch. iOS has a tool for it, `apps/ios-example/scripts/qa-screens.mjs` (`capture`, `compare`, `consistency`; see `apps/ios-example/QA.md`).
2. First compare `main` with itself. What differs there is noise, and only that is allowed.
3. Run a control that must fail, for example the same page with text 2% larger. If it passes, the comparison proves nothing.
4. Cover light and dark, default and unusual styles (each style key you touched with a value that is not the default), two widths, a large font size, right to left. Not every combination, but each setting at least once.
5. Equal means: lines start with the same words, heights are within 1 pixel, taps hit the same things, copied text is the same.
6. Every difference gets a name, a cause and both pictures in the PR. Fix it, or let a maintainer say that it is fine.

**Streaming.** What is shown depends only on the text so far, never on the pieces it came in. Send the same text whole, letter by letter and in random pieces: the finished blocks are the same after every piece, and everything is the same at the end. Use texts that end with a table, with code and with a formula, and nested lists as models write them. Look at what the view shows, not only at what the parser returns.

## Faster (or lighter)

- **Where to look:** `node scripts/benchmark.mjs --base origin/main` in `packages/enriched-markdown-ios` (simulator), `node display-benchmark/tools/compare.mjs --base origin/main` in `packages/enriched-markdown-android` (emulator or phone), `./scripts/test-core-parser.sh` (prints the cost of a streamed update). Both compare scripts build the base next to the branch and print a ratio. A maintainer can run them on a PR with `/benchmark ios` or `/benchmark android`.
- **What decides:** a Release build on real phones, a screen that people really use, both versions on the same phone in turn, at least 5 runs each. Report median and range, device and OS. Simulator, emulator and debug builds only show where to look; their numbers do not go into a PR as proof.
- **The bar:** the ranges do not overlap, or the same direction in two sessions; no other scene, no memory and no late frames get worse; nothing looks different. Less work on one thread with the same frames and the same total is a hint, not a gain. If it is inside the noise, say so and drop it.
- Streaming is measured with the pieces and pauses of a real answer, not only with a steady stream.
- Compile the Android app again after every install (`adb shell cmd package compile -m speed -f <package>`), or the first runs are slower.

## What a PR carries

The template in `.github/PULL_REQUEST_TEMPLATE.md`: what and why, and how it was tested, with the commands above. Pictures before and after for anything that is drawn. A performance PR also has the table and a video of both versions side by side. Titles and commits follow conventional commits (`feat(ios): ...`); a hook checks them. Say what you did not check.

## Known gaps (2027-01-01)

- No command compares two text engines of a native package with each other (pictures, lines, heights, streamed text) yet. It comes with the first PR of the new engine, and then belongs in "Looks the same".
- Android has no picture comparison like the one for iOS. Until then: screenshots by hand.
- The limit for "noise" in pictures is to be measured: each side against itself, 3 captures, largest difference per page.
- iOS 16 and 17 and Android 7 to 9: CI runs on newer systems only.
