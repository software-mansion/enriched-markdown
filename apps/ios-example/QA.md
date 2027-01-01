# QA fixture screens

Temporary. These screens back the main-vs-branch checks for the UIKit
`EnrichedMarkdownView` stack, and are removed once that stack lands.

The iOS example app has fixed documents ("fixtures") that render the same
pixels on every run, so a screenshot diff between `main` and a branch shows
only rendering changes.

## Fixtures

| Name | Covers |
|---|---|
| `prose` | Headings 1–6, inline styles, links, autolinks, a thematic break |
| `lists` | Nested bullets, ordered lists, tasks |
| `blocks` | Nested blockquotes, the five admonition types |
| `table` | Column alignment, inline styles in cells, a wide table that scrolls |
| `code` | A highlighted block, a plain block, a long line that wraps |
| `math` | Inline and display LaTeX, math in other blocks, the text fallback |
| `images` | A block image, inline images and a missing image, all local |
| `spoilers` | `.solid` spoilers in a paragraph, a list, a quote and a table |
| `themed` | `prose` with the app's `CustomMarkdownTheme` |
| `rtl` | Hebrew and Arabic paragraphs, lists, tasks, a quote, mixed-direction text |
| `sizing` | One document in hosts that size it differently, each outlined |
| `interactive` | Links, tasks, spoilers, a scrollable code block with its copy button and a table, with a `Last event:` log line (`qa-event-log`) |
| `updates` | A **Next** button that steps through new document, same text again, blank, whitespace, a ~60 KB document and back (`qa-update-step`) |

Each fits one iPhone screen and uses only bundled images. Changing a document
invalidates its baselines, so add a new case instead.

## Opening one

```sh
xcrun simctl launch <udid> swmansion.enriched.markdown.ios.example -QAFixture table
```

Launched this way the fixture fills the screen, without the status bar, with
a fixed top inset and scrolling turned off. Wait for the accessibility id
`qa-fixture-<name>`, or about 3 seconds, before capturing: the first frames
are blank. The QA Fixtures tile on the home screen lists them for manual
checks.

Launch options:

| Argument | Values | Default |
|---|---|---|
| `-QAAppearance` | `light`, `dark` | system |
| `-QAPlugins` | `on`, `off` (LaTeX and syntax highlighting) | `on` |
| `-QAWritingDirection` | `firstStrong`, `natural`, `ltr`, `rtl` | `firstStrong` |
| `-QARenderer` | `swiftui`, `uikit` (see [Renderers](#renderers)) | `swiftui` |

Dynamic Type and the interface direction use the system's own launch
arguments, so they reach UIKit traits as a user's settings would:
`-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL`,
and `-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES`.

### Renderers

`-QARenderer` picks the public entry point every fixture renders through,
with the same documents and settings:

- `swiftui`: `EnrichedMarkdownText`.
- `uikit`: `EnrichedMarkdownView`, hosted in SwiftUI by `QAUIKitMarkdown`.
  It takes the fixture's theme, parsing options and `-QAWritingDirection`,
  and the same environment values the SwiftUI view reads (link, long-press,
  task and code-copy handlers, code block layout, task toggling), so the
  `interactive` and `updates` fixtures log the same events through it. It
  sets `markdown` only when the fixture's document changes, as a bridge
  should.

The other launch options apply to both. `-QAPlugins` included: with `on`,
the UIKit host calls `enableSyntaxHighlighting()` and `enableLaTeX()` on
every update (a repeat call renders nothing), in the order SwiftUI's
`.markdownLaTeX().markdownSyntaxHighlighting()` gives; with `off` it calls
`disableLaTeX()` and `disableSyntaxHighlighting()`.

```sh
xcrun simctl launch <udid> swmansion.enriched.markdown.ios.example -QAFixture table -QARenderer uikit
```

## Comparing main and a branch

`scripts/qa-screens.mjs` captures every fixture in every variant and compares
two captures pixel by pixel. It needs macOS and a booted simulator. Use the
same simulator model and iOS version for both captures.

Both sides need this harness, so the base commit must include it: compare
against `main` from after it was added, not against an older commit.

```sh
cd apps/ios-example

# On main
node scripts/qa-screens.mjs capture --build --udid <udid> --out /tmp/qa/main

# On the branch
node scripts/qa-screens.mjs capture --build --udid <udid> --out /tmp/qa/branch

node scripts/qa-screens.mjs compare /tmp/qa/main /tmp/qa/branch
node scripts/qa-screens.mjs consistency /tmp/qa/branch
```

- `capture` sets the simulator to light mode and the default text size before
  each screenshot, and restores both at the end. Narrow it with
  `--fixtures prose,table` and `--variants default,dark`. It refuses an
  `--out` folder that already holds screenshots unless you pass `--overwrite`.
  `--launch-args "-QARenderer uikit"` adds launch arguments to every
  screenshot, for example to capture through another renderer.
- `compare` writes `report.md` and, for each changed screenshot, a copy with
  the changed pixels painted red. It exits with 1 when anything differs, and
  with 2 when there is nothing to compare.
  It skips the home indicator strip at the bottom centre, which iOS shows and
  hides on its own timer. Pass `--include-home-indicator` to compare it too.
- `consistency` checks that changing a setting while the app runs gives the
  same pixels as launching with it. `dark-live` must match `dark`, and
  `xxl-live` must match `xxl`.

Variants:

| Variant | How |
|---|---|
| `default` | Light, default text size, left-to-right |
| `dark` | `-QAAppearance dark` |
| `dark-live` | Launched light, then `simctl ui appearance dark` |
| `xxl` | Accessibility Large text size at launch |
| `xxl-live` | Launched at the default size, then `simctl ui content_size accessibility-large` |
| `rtl` | Interface forced right-to-left |
| `plugins-off` | `-QAPlugins off` |

### UIKit against SwiftUI

The same build, captured through each renderer, should give the same pixels
apart from the documented differences between the two APIs (UIKit renders
short documents synchronously, follows the view's tint, and so on; see the
iOS docs' UIKit interop guide):

```sh
node scripts/qa-screens.mjs capture --udid <udid> --out /tmp/qa/swiftui
node scripts/qa-screens.mjs capture --udid <udid> --out /tmp/qa/uikit --launch-args "-QARenderer uikit"
node scripts/qa-screens.mjs compare /tmp/qa/swiftui /tmp/qa/uikit
```

The `plugins-off` variant passes `-QAPlugins off`, which the UIKit host
honours too, so every variant compares like for like.

## Behaviour e2e tests

Three Argent e2e tests in `.argent/e2e/` drive the `interactive` and
`updates` fixtures. Each step is checked through the fixture's log or step
line, and the final states through snapshots.

| Test | Covers |
|---|---|
| `qa-interaction` | Link tap, link long-press, task toggle, spoiler reveal (paragraph and table cell), code block copy, table-cell link, code block horizontal scroll |
| `qa-selection` | Long-press selection, the library's Copy as Markdown and Select All menu items, Select All selecting the whole document |
| `qa-updates` | Same text again keeps toggles and revealed spoilers; a new document, blank and whitespace text, a large document rendered off the main thread, and a fresh document after it |

Snapshot baselines are not committed (`.argent/e2e/__baselines__/` is
git-ignored). Seed them from `main`, then run the branch against them:

```sh
# On main, with the main build installed
argent e2e run qa-interaction --platform ios --device <udid> --update-baselines
argent e2e run qa-selection --platform ios --device <udid> --update-baselines
argent e2e run qa-updates --platform ios --device <udid> --update-baselines

# On the branch, with the branch build installed
argent e2e run qa-interaction --platform ios --device <udid>
argent e2e run qa-selection --platform ios --device <udid>
argent e2e run qa-updates --platform ios --device <udid>
```

Taps inside the rendered text (links, checkboxes, spoilers) and on the
fixture's SwiftUI **Next** button use screen coordinates: they have no
element in the runner's view tree. The standalone fixture layout is fixed,
so the tests hold for one simulator model at a time; they were recorded on
an iPhone 18 Pro (iOS 27.2). Record again for another model.

## Known differences on main

The baselines record today's behaviour, including these issues:

- iOS ignores an ordered list's start number, so `9.` renders as `1.` (`lists`).
- At accessibility text sizes the font grows but the line height does not, so
  wrapped lines overlap (`--xxl`).
- In dark mode, highlighted text is white on the yellow highlight (`--dark`).
- In dark mode, the blockquote background stays light, so quote text almost disappears (`rtl--dark`, `blocks--dark`).
- In right-to-left paragraphs, inline code shows its letters reversed (`rtl`).
- Swift has no bundled highlighting grammar, so `code` uses Python.
