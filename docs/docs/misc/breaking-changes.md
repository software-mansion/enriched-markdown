---
sidebar_label: Breaking changes
sidebar_position: 2
---

# Breaking changes

:::tip
Looking for the full release notes? See the [changelog](https://swmansion.com/changelog/react-native-enriched-markdown/). This page covers only breaking changes and how to migrate.
:::

This page tracks breaking changes and how to migrate for each, newest first, for the React Native package and the standalone [Android](#android-package) and [iOS](#ios-package) packages. Each package is versioned on its own. Deprecations (things that still work but are slated for removal) are noted alongside the change that introduces them.

The React Native sections come first. Its current release is **1.2.0**. No release after 1.0.2 introduced breaking changes; the [Unreleased](#unreleased) entry is for the next release.

## Unreleased

### The package now declares an `exports` map, and its default entry is the web build

This ships in **1.3.0**, a minor release: the package root and its documented `/jest` entry resolve as before in React Native, Expo and their standard TypeScript setups, and deep imports were never public API. The cases below are the ones that can still notice it.

The package works in plain React projects with no React Native installed (see [Web support](/react-native/guides/web-support)). To make that possible it now resolves through an `exports` map: Metro builds for iOS, Android and macOS pick the native build through the `react-native` condition, and everything else (Metro for web, other bundlers, Node, TypeScript) gets the web build. `react-native` is now an optional peer dependency. Four things can change for an existing project:

- **Deep imports stop resolving.** Paths other than the package root, `react-native-enriched-markdown/jest` and `react-native-enriched-markdown/package.json` are no longer exported. Node, webpack and Vite fail with `ERR_PACKAGE_PATH_NOT_EXPORTED`; Metro warns and falls back.
- **TypeScript without the `react-native` condition gets the web types.** Projects extending `@react-native/typescript-config` or `expo/tsconfig.base` already set it. A hand-written tsconfig using `moduleResolution: "bundler"`, `"node16"` or `"nodenext"` needs it added: otherwise imports still resolve, but the web prop types apply, so native-only props (such as `flavor`) are compile errors, `containerStyle` is typed as CSS, and `PlatformColor` values are rejected. `moduleResolution: "node"` still reads the native types.
- **Tools that resolve without the `react-native` condition get the web build.** That includes a Jest setup that does not use the React Native preset (the preset sets the condition).
- **Metro configs without the `react-native` or `browser` condition get the web build on native.** If you set `resolver.unstable_conditionNames` to a list with neither, such as `['require', 'import']`, iOS and Android bundles get the web build, with no build error. Default Metro configs, and lists that include `browser` or `react-native` in any order, still get the native build.

**Migrate:** import only from `react-native-enriched-markdown` (or its `/jest` entry), add `'react-native'` to any custom `unstable_conditionNames`, and make sure a hand-written tsconfig in a React Native project has:

```json
{
  "compilerOptions": {
    "customConditions": ["react-native"]
  }
}
```

### Web code blocks are syntax-highlighted with the dark default palette

On web, `codeBlock.syntaxColors` used to be ignored and code rendered in the code block's `color`. The web build now [highlights](/rich-text-formatting/code-highlighting#web) the default languages like iOS and Android, so the default `syntaxColors` apply there too. That palette is made for the default dark code block: on a light `codeBlock.backgroundColor` several token colors are hard to read. Nothing changes for code blocks without a [supported language](/rich-text-formatting/code-highlighting#supported-languages).

**Migrate:** if your code blocks are light on web, pass `codeBlock.syntaxColors` with colors for a light background, as iOS and Android already need. A key you omit keeps its dark default, except `operator`, `punctuation`, `variable` and `embedded`, which use `codeBlock.color`, so give that a color that contrasts with the background too. If you set them only for native (with `Platform.select`, say), set them for web too. To keep web code plain instead, call `configureCodeHighlight({ enableCodeHighlight: false })` once at startup.

### Web math outside Metro needs `registerKaTeX`

On web, the library used to find an installed `katex` with `require`, which bundlers resolve unevenly: webpack 5 and Vite 7 production builds never found it, so math silently fell back to raw `$...$`, sometimes only in production. Call the new `registerKaTeX` once at startup instead. Metro (Expo web) still finds `katex` on its own, so nothing changes there.

**Migrate:** in your web entry file:

```tsx
import katex from 'katex';
import { registerKaTeX } from 'react-native-enriched-markdown';

registerKaTeX(katex);
```

### Web holds back the unfinished end of a stream

On web, `streaming` used to be ignored and a `stream` showed its text as it grew, so the whole text always rendered. Web now [streams](/rich-text-formatting/markdown-streaming) like iOS and Android: while `streaming` is on, or until `stream.end()` is called, the end that has not finished arriving is held back, such as a bare URL on the last line, the last table row or a trailing `*` or `==`. With the `hidden` modes of `streamingConfig`, so are the last table, image or code block.

**Migrate:** turn `streaming` off, or call `stream.end()`, once the text is complete, as on iOS and Android.

### `streamingAnimation` is deprecated in favor of `streaming`, and no longer only animates

`streamingAnimation` still works as an alias of [`streaming`](/react-native/api-reference/enriched-markdown-text#streaming) and logs a warning in development. Like `streaming`, while it is on it holds back trailing blocks that have not finished arriving and repairs half-written inline syntax, as well as fading new text in. Set `streaming` while the text arrives and turn it off when the stream ends: a view that leaves it on renders a finished message with that handling.

[`streamingConfig`](/react-native/api-reference/enriched-markdown-text#streamingconfig) now applies under `flavor="commonmark"` too; before, it took effect only with `flavor="github"`. A `commonmark` view with `streamingAnimation` on therefore now holds back unfinished code blocks, images, videos, links and block math while the text streams. See [Incomplete blocks](/rich-text-formatting/markdown-streaming#incomplete-blocks).

**Migrate:** replace `streamingAnimation` with `streaming`, and turn it off when the stream ends.

Before:

```tsx
<EnrichedMarkdownText markdown={partialMarkdown} streamingAnimation />
```

After:

```tsx
<EnrichedMarkdownText markdown={partialMarkdown} streaming={isStreaming} />
```

`react-native-streamdown` is no longer needed: streaming is built into `react-native-enriched-markdown`, including repair of incomplete Markdown, with no Worklets setup. See [Migrating from `react-native-streamdown`](/rich-text-formatting/markdown-streaming#migrating-from-react-native-streamdown) for the steps.

### `markdown` is optional in `EnrichedMarkdownTextProps`

A view now takes its text from `markdown` or from [`stream`](/react-native/api-reference/enriched-markdown-text#stream), so `markdown` is typed `string | undefined`. TypeScript code that reads `props.markdown` as a `string`, in a wrapper that takes `EnrichedMarkdownTextProps`, no longer compiles under `strict`.

**Migrate:** handle `undefined` where you read it, for example `props.markdown ?? ''`.

## v1.0.2

### The Expo config plugin was removed

The built-in Expo config plugin (`app.plugin.js` and the `plugin/` folder) has been removed. Feature configuration now lives entirely in your app's `package.json`, read directly by the native build and by `postinstall` - the same approach `react-native-worklets` uses for its static feature flags.

Why: the plugin only wrote the (now deprecated) Podfile `ENV` / `gradle.properties` channels, it could never influence the install-time asset download (it runs during `expo prebuild`, _after_ `npm install`), and its option shape diverged from the `package.json` block. The `package.json` block supersedes it for both the download and the build, and it survives `expo prebuild`.

**Migrate:** remove the plugin entry from `app.json` / `app.config.js` and move the options into the `enriched-markdown` block of your `package.json`.

Before (`app.json`):

```json
{
  "expo": {
    "plugins": [
      [
        "react-native-enriched-markdown",
        {
          "enableMath": false,
          "codeHighlight": { "enabled": true, "languages": ["javascript", "tsx"] }
        }
      ]
    ]
  }
}
```

After (`package.json`):

```json
{
  "enriched-markdown": {
    "enableMath": false,
    "enableCodeHighlight": true,
    "codeHighlightLanguages": ["javascript", "tsx"]
  }
}
```

Note the key renames: the plugin's `codeHighlight.enabled` / `codeHighlight.languages` become `enableCodeHighlight` / `codeHighlightLanguages`. Then run `pod install` (iOS) or rebuild (Android). These are compile/link-time settings, so they apply only in builds you compile yourself (a custom dev client or `expo prebuild`) - they cannot be changed in Expo Go. The `@expo/config-plugins` peer dependency was dropped as part of this removal.

### Feature config moved to `package.json`; ENV vars and gradle properties are deprecated

The `enriched-markdown` block in your app's `package.json` is now the single source of truth for the compile-time feature flags - `enableMath`, `enableCodeHighlight`, `codeHighlightLanguages`, and since 1.1.0 `enableVideo` as well - on both platforms - the native build reads it directly at `pod install` / Gradle configuration time. The previous build flags still work as a fallback but are deprecated, print a warning, and are ignored when the matching `package.json` key is set:

| Deprecated flag | Replaced by (`enriched-markdown` in `package.json`) |
|---|---|
| `ENV['ENRICHED_MARKDOWN_ENABLE_MATH']` / `enrichedMarkdown.enableMath` | `enableMath` |
| `ENV['ENRICHED_MARKDOWN_ENABLE_CODE_HIGHLIGHT']` / `enrichedMarkdown.enableCodeHighlight` | `enableCodeHighlight` |
| `ENV['ENRICHED_MARKDOWN_CODE_HIGHLIGHT_LANGUAGES']` / `enrichedMarkdown.codeHighlightLanguages` | `codeHighlightLanguages` |

In a monorepo the _build_ flag is read from the app's `package.json` (beside `ios/` / `android/`), so each app configures independently; the _download_ opt-out is read where the install runs (usually the workspace root). See [Native assets](/react-native/guides/native-assets#reducing-binary-size).

:::caution
In 1.0.2 through 1.1.1 the download opt-out is read from the workspace root **only**: a block in a workspace app's `package.json` disables the feature at build time but does not stop the install-time download. 1.2.0 and later also read the workspace members that depend on the package, so an app-level block is enough when every consuming app opts out. See [Native assets](/react-native/guides/native-assets#reducing-binary-size).
:::

### Explicitly enabling a feature whose assets are missing now fails the build

Previously, a missing native asset (the [RaTeX](https://ratex.lites.dev/) XCFramework, or the tree-sitter grammars) always silently disabled the feature. Now, if you **explicitly** set `enableMath: true` or `enableCodeHighlight: true` but the asset was not downloaded (for example an install with `--ignore-scripts`, or a monorepo root opt-out that an app overrides), the build fails with an actionable error instead of degrading. Features left on by default still degrade to a clean build. To fix, restore the assets:

```sh
node node_modules/react-native-enriched-markdown/postinstall.mjs
# or: npm rebuild react-native-enriched-markdown
```

then re-run `pod install` (iOS) / rebuild (Android).

## Android package {#android-package}

### 0.2.0 to 0.3.0

#### `Md4cFlags` became `MarkdownOptions`, and `latexMath` was removed

The parsing switches moved from `Md4cFlags` to `MarkdownOptions`, and the
`EnrichedMarkdownText` parameter was renamed from `flags` to `options` (#980).
On the view, `setMd4cFlags(flags)` became `setOptions(options)`. There is no
deprecated alias, so both are compile errors until migrated. The fields keep
their names and defaults, except `latexMath`, which is gone: math is now
parsed and rendered by `LatexMathPlugin` from the new `math` artifact, and
only when that plugin is enabled. Drop the flag, and add the plugin if you
want equations typeset - see [LaTeX math](/android/guides/latex-math).

Before:

```kotlin
EnrichedMarkdownText(
  markdown = text,
  flags = Md4cFlags(underline = true, latexMath = true),
)
```

After:

```kotlin
LatexMathPlugin {
  EnrichedMarkdownText(
    markdown = text,
    options = MarkdownOptions(underline = true),
  )
}
```

#### `MarkdownTheme` now requires a style

`MarkdownTheme(style, content)` no longer defaults `style` to the enclosing
theme (#948), so `MarkdownTheme { ... }` with no argument stops compiling.
Pass the style you want the subtree to use. `EnrichedMarkdownText` with no
theme around it still renders with `MarkdownStyle.Default`, so a
`MarkdownTheme` that only wrapped content to get the defaults can be removed.

Before:

```kotlin
MarkdownTheme {
  EnrichedMarkdownText(markdown = text)
}
```

After:

```kotlin
MarkdownTheme(style = appMarkdownStyle) {
  EnrichedMarkdownText(markdown = text)
}
```

#### Style DSL scope types moved package

The builder scopes (`TextStyleScope`, `LinkStyleScope`, `CodeBlockStyleScope`,
`TableStyleScope` and the rest, plus the `ParagraphStyleScope` /
`HeadingStyleScope` aliases) moved from `com.swmansion.enriched.markdown.compose`
to `com.swmansion.enriched.markdown.compose.patches` (#900). Code that only
writes `markdownStyle { paragraph { ... } }` is unaffected; code that names a
scope type, for example in an extension function, needs its import updated.

#### `ui` module rendering internals

`Renderer.getCollectedImageSpans()` and `RenderedSegment.Text.imageSpans` were
removed from the `ui` module (#926); spans that need the hosting `TextView` now
register through `TextViewAwareSpan`. These are rendering internals that
`compose` re-exports only transitively - apps that use `EnrichedMarkdownText`
are unaffected.

### 0.1.0 to 0.2.0

0.2.0 aligned the Compose API with Compose naming conventions (#872). These are
hard renames with no deprecated aliases, so each is a compile error until
migrated:

| 0.1.0 | 0.2.0 |
|---|---|
| `onLinkPress: ((String) -> Unit)?` | `onLinkClick: (String) -> Unit` (defaults to `{}`, no longer nullable) |
| `onLinkLongPress: ((String) -> Unit)?` | `onLinkLongClick: (String) -> Unit` |
| `MarkdownStyle.copy { ... }` | `MarkdownStyle.merge { ... }` (also `merge(other)` and `+`) |
| `link { underline = true }` | `link { textDecoration = TextDecoration.Underline }` |
| `textAlign = TextAlignment.X` (library enum) | `textAlign = TextAlign.X` (Compose's `TextAlign`) |
| `list { marginLeft = ... }` | `list { marginStart = ... }` |
| `image { borderRadius = ... }` | `image { cornerRadius = ... }` |
| `Md4cFlags.DEFAULT` | `Md4cFlags.Default` |

The style scopes also gained `internal` constructors, so they can only be
reached through the `markdownStyle { }` builder. Task lists, tables and the
`flags` parameter first shipped in 0.2.0, so their names
(`onTaskListItemToggle`, `taskListToggleEnabled`, `table { alignment = ... }`)
have nothing to migrate from in a 0.1.0 app.

## iOS package {#ios-package}

### 0.1 to 0.4.0

0.4.0 aligned the public API with SwiftUI conventions. Every 0.1 name still
compiles as a deprecated alias that forwards to its replacement (most with an
Xcode fix-it); they will be removed in the next major version.

| 0.1 | 0.4.0 |
|---|---|
| `Md4cFlags`, `EnrichedMarkdownText(_:flags:)`, `MarkdownRenderer.render(_:config:flags:)`, `Parser.parseMarkdown(_:flags:)` | `MarkdownParsingOptions`, `options:` |
| `.onLinkPress { url in ... }` | `.environment(\.openURL, OpenURLAction { url in ...; return .handled })` |
| `.onLinkLongPress` | `.onMarkdownLinkLongPress` |
| `.onTaskListItemPress`, `TaskListItemPressEvent(index:checked:text:)`, `.checked` | `.onTaskListItemToggle`, `TaskListItemToggle(index:isChecked:text:)`, `.isChecked` |
| `.markdownSelectable(false)` | `.markdownTextSelection(.disabled)` |
| `MarkdownSelectionMenuConfig(copyImageUrl:)` | `MarkdownSelectionMenu(copyImageURL:)` |
| `rememberMarkdownTheme(colorScheme:dynamicTypeSize:) { ... }` | `MarkdownTheme { ... }` built in `body` (the old parameters were ignored) |
| `.textAlignment(_:)` | `.multilineTextAlignment(_:)` |
| `.borderRadius(_:)` on `BlockImage`, `CodeBlock`, `Table` | `.cornerRadius(_:)` |
| `TaskList().checkboxBorderRadius(_:)` | `.checkboxCornerRadius(_:)` |
| `List().marginLeft(_:)` | `.marginLeading(_:)` |
| `Table().align(_: TableAlignment)` | `.alignment(_: HorizontalAlignment)` |
| `ThematicBreak().color(_:)`, `Spoiler().color(_:)` | `.foregroundStyle(_:)` |
| `.borderColor(_:)` + `.borderWidth(_:)` on `CodeBlock`, `Blockquote`, `Table` | `.border(_:width:)` |
| `Table().cellPaddingHorizontal(_:)` / `.cellPaddingVertical(_:)` | `.cellPadding(horizontal:vertical:)` |
| `Spoiler().particleDensity(_:)` / `.particleSpeed(_:)` / `.solidBorderRadius(_:)` | `.markdownSpoilerOverlay(.particles(density:speed:))` / `.markdownSpoilerOverlay(.solid(cornerRadius:))` |
| `.fontSize(_:weight:)`, `.fontFamily(_:size:)` | `.font(size:weight:design:)`, `.font(custom:size:)` |
| `Table().headerFontFamily(_:size:)`, `.headerTextColor(_:)` | `.headerFont(custom:size:)`, `.headerForegroundStyle(_:)` |
| `MarkdownStyleConfig` | `MarkdownStyleConfiguration` (the `config:` label is unchanged) |
| `CodeBlockStyle.borderRadius`, `ImageStyle.borderRadius`, `TableStyle.borderRadius` / `.align`, `TaskListStyle.checkboxBorderRadius`, `ListStyle.marginLeft`, `SpoilerStyle.solidBorderRadius` | `cornerRadius`, `alignment`, `checkboxCornerRadius`, `marginLeading`, `solidCornerRadius` (fields and init labels) |

Two changes have no alias:

- **The last block's bottom margin is dropped by default.** 0.1 always laid it
  out below the text; the view now ends at its last line. Add
  `.markdownBottomMargin(.visible)` to bring it back.
- **The `EnrichedMarkdown` namespace enum was removed.** It shadowed the
  module name, so `EnrichedMarkdown.List()` now resolves as a module-qualified
  lookup.
