# Code-block syntax highlighting

Fenced code blocks are syntax-highlighted natively via [tree-sitter](https://tree-sitter.github.io/).
Highlighting is **foreground-only** (it recolors tokens and never changes text metrics), so a code
block's measured height always matches its drawn height. It is enabled by default on iOS and Android
with a curated set of languages, and can be trimmed or disabled to reduce binary size. The web build
runs the same highlighter compiled to WebAssembly, with the default languages only (see
[Web](#web)).

## Usage

Highlighting activates automatically for a fenced block whose info string names a supported language:

````tsx
<EnrichedMarkdownText
  flavor="github"
  markdown={String.raw`
\`\`\`python
def greet(name: str) -> str:
    return f"Hello, {name}!"  # a comment
\`\`\`
`}
  markdownStyle={{
    codeBlock: {
      syntaxColors: {
        keyword: '#C678DD',
        string: '#98C379',
        number: '#D19A66',
        comment: '#7F848E',
        function: '#61AFEF',
        type: '#E5C07B',
        // ...any of the 14 token types
      },
    },
  }}
/>
````

Token colors are set through `codeBlock.syntaxColors`. The 14 token types are: `keyword`,
`operator`, `punctuation`, `string`, `number`, `constant`, `comment`, `function`, `type`,
`variable`, `property`, `tag`, `attribute`, `embedded`. Any type left unset uses the built-in
(GitHub-dark) palette; `operator`, `punctuation`, `variable` and `embedded` default to the code
block's `color`.

## In the editor

[`EnrichedMarkdownTextInput`](./INPUT.md#code-blocks) highlights code blocks while the user types, with the same
languages and the same `codeBlock.syntaxColors`. Set a block's language with
[`setCodeBlockLanguage()`](./API_REFERENCE.md#setcodeblocklanguagelanguage-string).

## Copy button

With `flavor="github"`, each code block's header shows a copy button (and a long-press context
menu with **Copy** / **Copy as Markdown**). The CommonMark flavor renders code blocks inline with
no header, so it has no copy button. The web build ignores the flavor: every code block there has
the header, the copy button and the line wrap toggle, but no context menu. To observe when a user
copies code, pass [`onCopyPress`](./API_REFERENCE.md#oncopypress) — it fires with the copied `code`
and its `language` for the header button, the context-menu **Copy** action, and the VoiceOver copy
action.
On iOS and Android the copy label shown to assistive technologies is configurable via
[`selectionMenuConfig`](./COPY_OPTIONS.md). On web the label is always "Copy".

To react to a tap anywhere on a code block (for example to build your own copy-to-clipboard
action), pass [`onCodeBlockPress`](./API_REFERENCE.md#oncodeblockpress) instead — it fires with the
block's `code` and `language`, in both the `commonmark` and `github` flavors.

## Supported languages

Fence info strings map to a grammar (for example `js` and `jsx` both select JavaScript). The **curated default
set** is compiled in unless you override it. It is defined by `default:true` in
`vendor/grammar-versions.json` (the single source of truth the iOS podspec and Android build both
derive from), so the table below tracks that manifest:

| Default (on) | Opt-in (heavier) |
|---|---|
| json, html, css, markdown, yaml, go, java, javascript, python, c, rust, bash, typescript, tsx | cpp, swift, php, ruby, c-sharp |

Grammar sources are large (generated parsers run to several MB each); the opt-in grammars include
the largest ones and are only compiled when you list them explicitly.
A block whose language is not compiled in simply renders as plain (uncolored) code.

## Choosing languages / reducing binary size

Only the grammars you compile end up in your binary, so trimming the list is the main size lever.
The seam degrades to plain code whenever a grammar is absent, so nothing breaks when you remove one.

Configure everything through the `enriched-markdown` block of your app's `package.json` — it is the
single source of truth for both platforms and both the install-time download and the build:

```json
{
  "enriched-markdown": {
    "enableCodeHighlight": true,
    "codeHighlightLanguages": ["javascript", "tsx", "json", "bash"]
  }
}
```

How the two keys interact:

- **`enableCodeHighlight`** (default `true`) is the master switch. When `false`, the grammar download is
  skipped **and** the tree-sitter runtime is excluded from the native build. In that state
  **`codeHighlightLanguages` is ignored — it is a no-op**, because there is no highlighter compiled in for
  languages to feed.
- **`codeHighlightLanguages`** selects which grammars to compile *when highlighting is enabled*. Omit it
  for the curated default set, or pass a subset to shrink the binary. An empty array (`[]`) compiles no
  grammars, which disables highlighting entirely — equivalent to `enableCodeHighlight: false`.

Re-run `pod install` (iOS) / rebuild (Android) after changing these. The same block works with Expo —
`node_modules` survives `npx expo prebuild`, so no config plugin is needed (highlighting is compiled in,
so it can't be changed in **Expo Go**; use a dev client or `expo prebuild`). See
[Skipping the download](./NATIVE_ASSETS.md#skipping-the-download-opt-out).

> [!NOTE]
> **Deprecated:** the `ENV['ENRICHED_MARKDOWN_*']` Podfile variables and the `enrichedMarkdown.*` gradle
> properties still work as a fallback but are deprecated and print a warning; they are ignored when the
> corresponding `package.json` key is set. The Expo config plugin was removed — see
> [Breaking changes](./BREAKING_CHANGES.md). Prefer the `package.json` block above.

## Web

The web build highlights with the same `CodeBlockHighlighter`, tree-sitter runtime and grammar pins,
compiled to WebAssembly by `packages/core/cpp/wasm/build-highlight.mjs`: the highlighter is one
emscripten main module and each default grammar a side module, committed under
`packages/react-native-enriched-markdown/web-highlight/`. `src/` and `lib/` both import them by
package name (`react-native-enriched-markdown/web-highlight/<id>.js`), so the package ships one copy.
A bundler that splits dynamic `import()` (Vite, webpack, Rollup, Metro, esbuild with `--splitting`)
puts each in its own chunk, loaded the first time a block needs it, one that inlines them adds about
11 MB to the bundle. A chunk that fails to download is fetched again three times within about 10 s,
and after that only when a block that needs it mounts or its code changes, its blocks stay plain until it loads. Safari remembers a failed import of an ES module, so with a bundler that emits native ES
modules (Vite, Rollup, esbuild) a failed chunk stays failed there until the page reloads. Only the
default languages are built. The `package.json` keys do not reach a web bundle, so pass the same ones to
`configureCodeHighlight` once at startup: with `enableCodeHighlight: false` nothing loads, and
`codeHighlightLanguages` loads only the grammars it lists. A bundler that inlines the chunks still
bundles them all. A block
streaming in through `stream` stays plain until its closing fence arrives or the stream ends, as
natively with `flavor="github"`. Web ignores the `streaming` prop, so with a growing `markdown` an
unclosed block is colored while it grows and highlighted again on every update.

## How it works

Grammars are **vendored** into `packages/core/cpp/highlight/vendor/` (only each grammar's
`parser.c`/`scanner.c` + `highlights.scm`/`locals.scm`, never whole npm packages), so the native build itself is
fully offline and deterministic. The stable tree-sitter runtime is vendored the same way and compiled
with WebAssembly support left out. A build-time codegen emits a registry for exactly the selected
languages, so the binary and link step only ever reference compiled grammars.

The entire `vendor/` tree is **gitignored** to keep the repo and PRs small — nothing generated lives
in git. `vendor/vendor-grammars.mjs` restores all of it from the pins in `vendor/grammar-versions.json`:
the tree-sitter runtime (`vendor/tree-sitter/`) is fetched and sha256-verified from the pinned GitHub
release tarball, the ~178 MB of grammar `parser.c` tables (`vendor/grammars/`) are copied from the
pinned grammar devDependencies, and the default registry (`vendor/generated/`) is codegen'd from them.
It is wired into the package `prepare` script (so a plain `yarn install` restores everything, with
`.stamp` guards making repeats a no-op).

The published npm tarball ships only the small default registry and the web build's compiled
grammars (`web-highlight/`, ~11 MB), **not** the heavy grammar/runtime source — that would bloat
every install to ~230 MB. Instead a `postinstall` script downloads the
grammar sources (from the npm registry) and the tree-sitter runtime (from the pinned GitHub release)
into the installed package, sha256-verified and idempotent. See [Native assets](./NATIVE_ASSETS.md)
for the install-time behavior, network requirements, and how to recover an offline/pnpm install.

Highlighting runs synchronously when a code block is applied and is cached per block, with a size cap
(~50 KB / ~2000 lines) and a 100 ms time budget that fall back to plain rendering for pathological inputs.
The budget is measured on the device, so on a slow phone or in a debug build a large block (30–50 KB)
can fall back too, and the same block can come out colored in one run and plain in another. Maintainers re-pin
by editing `vendor/grammar-versions.json` (for a runtime bump, also update `runtime.sha256` — a full
`node vendor/vendor-grammars.mjs --force` run prints the correct digest on mismatch) and re-running
the script; for native there is nothing generated to commit. Web's compiled highlighter is
committed, so a re-pin or a change under `packages/core/cpp/highlight` also needs
`node packages/core/cpp/wasm/build-highlight.mjs` (Emscripten 7.0.1 required, the version the
`web-highlight` CI check rebuilds with, installed with `emsdk install 7.0.1 && emsdk activate 7.0.1`)
and a commit of
`packages/react-native-enriched-markdown/web-highlight/` and
`packages/react-native-enriched-markdown/src/web/codeHighlightGrammars.ts`. To vendor the runtime
from a local tree-sitter checkout instead of the network, set `TREE_SITTER_SRC` to its `lib/` directory,
or pass `--runtime-src <path to tree-sitter/lib>` to `vendor-grammars.mjs`. `build-highlight.mjs`
re-runs the vendoring without flags, so for a web rebuild use `TREE_SITTER_SRC`: after
`--runtime-src` alone, it replaces the local runtime with the downloaded one.
