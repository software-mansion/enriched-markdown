---
sidebar_label: Code-block highlighting
sidebar_position: 3
---

import SyntaxColorsSrc from '!!raw-loader!@site/src/examples/react-native/rich-text-formatting/code-highlighting/SyntaxColors';

# Code-block syntax highlighting

Fenced code blocks are syntax-highlighted via [tree-sitter](https://tree-sitter.github.io/). Highlighting is **foreground-only** - it recolors tokens and never changes text metrics, so a code block's measured height always matches its drawn height. In the React Native package it is on by default on iOS and Android with a curated set of languages, and can be trimmed or disabled to reduce binary size. The standalone iOS SDK ships it as an optional product you enable per view, and the standalone Android SDK as an optional artifact you enable with a plugin - see [iOS and Android SDKs](#ios-and-android-sdks).

:::note
The web build runs the same highlighter, compiled to WebAssembly and loaded on demand - see [Web](#web).
:::

## Usage

Highlighting is driven by the **language tag on the opening fence** - the identifier written immediately after the opening ` ``` `, known as the _info string_. Tagging a block as `python` is what selects the grammar and colors it:

````markdown
```python
def greet(name):
    return f"Hi, {name}"
```
````

A block with **no** language tag, or one whose grammar is not [compiled in](#supported-languages), renders as plain, uncolored code - the tag is the switch.

Highlighting itself is **independent of the [flavor](/react-native/guides/markdown-flavors)**: it works the same under `commonmark` and `github`. In the React Native package, only the header bar and copy button below need `flavor="github"`, and only on iOS, Android and macOS.

In the React Native package, set token colors through the `syntaxColors` map on the code-block style:

<LivePreview src={SyntaxColorsSrc} />

There are 14 token types, any of which you can color. Most of them ship with a color of their own, from a GitHub-dark palette tuned for the default `#1F2937` code background:

| Token | Default |
| --- | --- |
| `keyword` | `#FF7B72` |
| `string` | `#A5D6FF` |
| `number`, `constant`, `property`, `attribute` | `#79C0FF` |
| `comment` | `#8B949E` |
| `function` | `#D2A8FF` |
| `type` | `#FFA657` |
| `tag` | `#7EE787` |
| `operator`, `punctuation`, `variable`, `embedded` | inherit `codeBlock.color` |

Only those last four fall back to the normal code color when left unset; the other ten keep their palette default until you override them.

## Supported languages

A fence's info string maps to a grammar (for example `js` and `jsx` both select JavaScript). In the React Native package a curated default set is compiled in unless you override it; a block whose language is not compiled simply renders as plain, uncolored code.

| Default (compiled in) | Opt-in (add explicitly) |
|---|---|
| json, html, css, markdown, yaml, go, java, javascript, python, c, rust, bash, typescript, tsx | cpp, swift, php, ruby, c-sharp |

The default set is the smaller-footprint tier; the opt-in grammars are heavier and only compiled when you list them explicitly.

Several fence tags are aliases of the same grammar - `sh`, `shell` and `zsh` all select `bash`; `cc`, `cpp` and `cxx` select `cpp`; `cs` and `csharp` select `c-sharp`; and likewise `golang`, `js`/`jsx`, `md`, `py`, `rb`, `rs`, `ts`, `yml`. A handful of tags are recognized as **labels only** and never highlighted: `dockerfile`, `graphql`, `objc`, `objectivec`, `scss`, `sql`, `toml`, `xml`.

:::caution
The alias table and the `codeHighlightLanguages` ids are **not** the same list. `c-sharp` is the grammar id you must write in `codeHighlightLanguages`, but it is not a valid fence tag - in Markdown, write `cs` or `csharp`.
:::

## Copy button

In the React Native package, under [`flavor="github"`](/react-native/guides/markdown-flavors), a code block is rendered as its own block component and carries a header with the language label and a **copy button**, backed by a long-press menu offering **Copy** and **Copy as Markdown**.

[`onCopyPress`](/react-native/api-reference/enriched-markdown-text#oncopypress) fires for the header button, the long-press **Copy** action, and the assistive-technology copy action. It does **not** fire for **Copy as Markdown**, which copies the code without reporting it.

:::note
Under the default `flavor="commonmark"` the whole document is drawn as a single text view, where a code block is inline text with no header - and therefore no copy button. The web build ignores the flavor: every code block there has the header and the copy button - see [Web](#web).
:::

## iOS and Android SDKs {#ios-and-android-sdks}

The standalone native SDKs are configured in code rather than through `package.json`, and differ from the React Native package in a few ways.

**iOS** - highlighting is the optional `EnrichedMarkdownSyntaxHighlighting` product, and it is **off** until you enable it per view with [`.markdownSyntaxHighlighting()`](/ios/guides/syntax-highlighting#markdownsyntaxhighlighting) (it takes a `Bool`, so `.markdownSyntaxHighlighting(false)` turns it back off for a subtree). Outside SwiftUI, `MarkdownRenderer.renderSyntaxHighlighted` [renders a string with highlighting installed](/ios/guides/syntax-highlighting#rendering-without-a-view). Compared with the React Native package:

- The grammar set is fixed at the 14 [default languages](#supported-languages) above - there is nothing to trim or add, and the opt-in grammars are not available.
- Token colors are [`SyntaxToken(_:)`](/ios/api-reference/style-properties#syntaxtoken) theme elements. The default `.syntaxHighlightingDefault` palette is GitHub's and [adapts to light and dark mode](/ios/guides/syntax-highlighting#default-palette).
- The tokens of each block are [cached](/ios/guides/syntax-highlighting#caching), so a re-render that leaves a block's code unchanged does not parse it again. Blocks over 50 KB or 2,000 lines, or that take over 100 ms to highlight, stay plain.
- The header bar and copy button are independent of highlighting and of any flavor: [`.markdownCodeBlockLayout(.scrollable)`](/ios/api-reference/enriched-markdown-text#markdowncodeblocklayout) renders each block as a panel with a language header, a copy button and a long-press **Copy** / **Copy as Markdown** menu. [`.onCodeBlockCopy { }`](/ios/api-reference/enriched-markdown-text#oncodeblockcopy) fires for the button, the long-press **Copy** action and the VoiceOver "Copy code" action, never for **Copy as Markdown**.

See the [iOS syntax highlighting guide](/ios/guides/syntax-highlighting) for the full setup.

**Android** - highlighting is the optional `com.swmansion.enriched.markdown:code-highlight` artifact, and it does nothing until you enable `CodeHighlightPlugin` - as a Compose scope (`CodeHighlightPlugin { }`, or `MarkdownPlugins(...)` together with other plugins) or per instance through the `plugins` parameter. Compared with the React Native package:

- The grammar set is fixed at the same 14 [default languages](#supported-languages) - there is nothing to trim or add, and the opt-in grammars are not available. Info strings match case-insensitively.
- Token colors are set with the `codeHighlight { }` block of `markdownStyle`. The default palette is GitHub's dark one and does **not** follow light or dark mode: if you give `codeBlock` a light background, set the token colors too.
- The tokens of each block are cached, so a re-render that leaves a block's code unchanged - a lazy list item scrolled back into view, a configuration change - does not parse it again. Blocks over 50 KB or 2,000 lines, or that take over 100 ms to highlight, stay plain.
- The header bar and copy button are independent of highlighting: [`codeBlockLayout = CodeBlockLayout.Scrollable`](/android/api-reference/enriched-markdown-text#codeblocklayout) renders each top-level block as a panel with a language header, a copy button and a long-press **Copy** / **Copy as Markdown** menu; the default `Wrapping` layout has none. [`onCodeBlockCopy`](/android/api-reference/enriched-markdown-text#oncodeblockcopy) fires for the button and the long-press **Copy** action, never for **Copy as Markdown**. There is no per-block line-wrap toggle.

See the [Android code highlighting guide](/android/guides/code-highlighting) for the full setup.

## In the editor

[`EnrichedMarkdownTextInput`](/react-native/api-reference/enriched-markdown-text-input) highlights code blocks while the user types, with the same languages and `syntaxColors`. Set a block's language with [`setCodeBlockLanguage()`](/react-native/api-reference/enriched-markdown-text-input#setcodeblocklanguage).

## Web {#web}

The [web build](/react-native/guides/web-support) highlights with the same C++ highlighter, tree-sitter runtime and grammar versions as iOS and Android, compiled to WebAssembly, so a block gets the same tokens and the same `syntaxColors` on every platform. Compared with the native builds:

- The grammar set is fixed at the 14 [default languages](#supported-languages), and the opt-in grammars are not available. The `enableCodeHighlight` / `codeHighlightLanguages` keys in `package.json` do not reach a web bundle, so pass them to `configureCodeHighlight` once at startup instead: `configureCodeHighlight({ enableCodeHighlight: false })` loads nothing, and `configureCodeHighlight({ codeHighlightLanguages: ['javascript', 'tsx'] })` loads only those grammars. A bundler that inlines the chunks still bundles them all.
- The highlighter (about 100 KB gzipped) loads with the first code block in a [supported language](#supported-languages), and each grammar loads as its own chunk the first time a block uses it - from a few KB for JSON to about 260 KB gzipped for Bash. That takes a bundler that splits dynamic `import()` into chunks, as Vite, webpack, Rollup, Metro and esbuild with `--splitting` do; one that inlines them adds about 11 MB to your bundle. Until its grammar loads, a block renders plain. A chunk that fails to download is fetched again three times within about 10 seconds, and after that only when a block that needs it mounts or its code changes. Safari remembers a failed import of an ES module, so with a bundler that emits native ES modules (Vite, Rollup, esbuild) a failed chunk stays failed there until the page reloads. Highlighting only recolors text, so the layout does not shift when the colors arrive, but a text selection inside the block is cleared.
- Nothing is highlighted during server rendering, where the component renders nothing until the parser loads in the browser.
- Every code block has the header bar and copy button, whatever the flavor. The button copies the code as plain text and fires [`onCopyPress`](/react-native/api-reference/enriched-markdown-text#oncopypress). The [line wrap toggle](/react-native/api-reference/enriched-markdown-text#enablecodeblockwraptoggle) sits next to it. There is no long-press menu and no **Copy as Markdown**.

See [Web support](/react-native/guides/web-support#code-highlighting-wasm) for what this asks of your bundler.


## Reducing binary size

In the React Native package, only the grammars you compile end up in your binary, so trimming the language list is the main size lever - and because the highlighter degrades to plain code whenever a grammar is absent, nothing breaks when you remove one. You can also turn highlighting off entirely. On the standalone SDKs the size lever is the optional module itself: leave out `EnrichedMarkdownSyntaxHighlighting` (iOS) or the `code-highlight` artifact (Android) and no grammar ships. On Android the artifact's native library is about 8 MB per ABI uncompressed (what an installed app carries) and about 1.1 MB per ABI compressed (roughly what it adds to a download).

## How it works

In the React Native package, grammars and the tree-sitter runtime are vendored and compiled into the native build for exactly the languages you select, so the binary only references compiled grammars and the build stays offline and deterministic. The heavy grammar sources are not shipped in the npm package - they are [downloaded once at install time](/react-native/guides/native-assets#install-time-native-downloads).

Highlighting runs synchronously when a block is rendered, with a size cap (roughly 50 KB / 2000 lines) and a 100 ms time budget, beyond which a block falls back to plain rendering. The budget is measured on the device, so on a slow phone or in a debug build a large block (30-50 KB) can fall back too, and the same block can come out colored in one run and plain in another. On iOS and Android what is cached is the compiled highlight query per grammar, not the tokens of a given block - under `flavor="github"` an unchanged block keeps its view, which is what avoids the re-work in practice. On web a rendered block keeps its tokens until its code changes. While a fence is still unclosed during [streaming](/rich-text-formatting/markdown-streaming), highlighting is deferred until the closing fence arrives or the stream ends: on iOS and Android with `flavor="github"`, and on web when the text comes from a `stream` (web ignores the `streaming` prop).

## Reference

**Styling and callbacks**

- [`codeBlock.syntaxColors`](/react-native/api-reference/style-properties#syntax-colors) - the 14 token colors.
- [`onCopyPress`](/react-native/api-reference/enriched-markdown-text#oncopypress) - fires when code is copied.
- [`selectionMenuConfig`](/react-native/api-reference/enriched-markdown-text#selectionmenuconfig) - relabel or toggle the copy actions.
- [`enableBlockContextMenu`](/react-native/api-reference/enriched-markdown-text#enableblockcontextmenu) - turn the long-press menu off without touching the header button.

**iOS**

- [`.markdownSyntaxHighlighting(_:)`](/ios/guides/syntax-highlighting#markdownsyntaxhighlighting) - enable or disable highlighting per view.
- [`SyntaxToken(_:)`](/ios/api-reference/style-properties#syntaxtoken) - the 14 token colors.
- [`.markdownCodeBlockLayout(.scrollable)`](/ios/api-reference/enriched-markdown-text#markdowncodeblocklayout) - the header bar and copy button.
- [`.onCodeBlockCopy`](/ios/api-reference/enriched-markdown-text#oncodeblockcopy) - fires when code is copied.

**Android**

- [`CodeHighlightPlugin`](/android/guides/code-highlighting) - enable highlighting for a Compose subtree or a single instance.
- [`codeHighlight { }`](/android/guides/code-highlighting) - the 14 token colors, set in `markdownStyle`.
- [`codeBlockLayout`](/android/api-reference/enriched-markdown-text#codeblocklayout) - `Scrollable` adds the header bar and copy button.
- [`onCodeBlockCopy`](/android/api-reference/enriched-markdown-text#oncodeblockcopy) - fires when code is copied.

**Choosing languages / reducing binary size (React Native package)** - configure through the `enriched-markdown` block of your app's `package.json`:

```json
{
  "enriched-markdown": {
    "enableCodeHighlight": true,
    "codeHighlightLanguages": ["javascript", "tsx", "json", "bash"]
  }
}
```

`enableCodeHighlight` (default `true`) is the master switch; `codeHighlightLanguages` selects which grammars to compile - omit it for the curated default set, or pass `[]` to disable highlighting entirely. Re-run `pod install` (iOS) or rebuild (Android) after changing these. See [Native assets](/react-native/guides/native-assets#reducing-binary-size) for the full opt-out.

:::danger
`codeHighlightLanguages` takes **grammar ids**, not fence tags, and an unknown id is a hard error rather than a silent skip: the generator exits non-zero and the podspec raises, so a typo or an alias such as `"csharp"` instead of `"c-sharp"` **fails the build**.
:::

:::note
The same block works with Expo, but these are compile-time settings baked into the native build, so they cannot take effect in Expo Go. Use a [development build](https://docs.expo.dev/develop/development-builds/introduction/).
:::
