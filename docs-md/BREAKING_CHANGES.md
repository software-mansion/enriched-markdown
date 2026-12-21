# Breaking changes

This file tracks breaking changes and how to migrate for each. Entries are newest first. Deprecations
(things that still work but are slated for removal) are noted alongside the change that introduces them.

## Unreleased

### EnrichedMarkdownTextInput supports admonitions

- `StyleState` has a new required member, `admonition`, and `EnrichedMarkdownTextInputInstance` has a new required
  method, `toggleAdmonition()`.
- A GitHub alert (`> [!NOTE]` and the other four types) loads as an admonition and is saved with its type line. It used
  to load as a plain quote, without the type line.
- On iOS, macOS and Android, `markdownShortcuts={true}` also turns `[!NOTE] ` and the other four markers at the start
  of a quote line into an admonition.

**Migrate:** if you build a `StyleState` or a ref object yourself, for example in a test mock, add the new members.
To keep the markers as text and the other shortcuts on, pass `markdownShortcuts` an object with every key except
`admonition` set to `true`.

### EnrichedMarkdownTextInput highlights code blocks

- `StyleState.codeBlock` has a new required member, `language`, and `EnrichedMarkdownTextInputInstance` has a new
  required method, `setCodeBlockLanguage()`.
- Code blocks with a language are colored. The default colors are made for the default dark code block.
- On iOS, macOS and Android, the code block shortcut also takes a language: three backticks, `js` and a space make a
  JavaScript code block. It used to stay text.

**Migrate:** if you build a `StyleState` or a ref object yourself, for example in a test mock, add the new members.
If you give `codeBlock` a light `backgroundColor`, set `codeBlock.syntaxColors` too. To keep code in one color, set
every key of `codeBlock.syntaxColors` to your `codeBlock.color`.

### EnrichedMarkdownTextInput supports tables

- `StyleState` has a new required member, `table`, and `EnrichedMarkdownTextInputInstance` has six new required
  methods: `insertTable()`, `insertTableRow()`, `insertTableColumn()`, `removeTableRow()`, `removeTableColumn()` and
  `setTableColumnAlignment()`.
- In the text from `onChangeText`, the cells of a table row are separated by a tab character.

**Migrate:** if you build a `StyleState` or a ref object yourself, for example in a test mock, add the new members.

### EnrichedMarkdownTextInput supports task lists

- `StyleState` has a new required member, `taskList`, and `EnrichedMarkdownTextInputInstance` has two new required
  methods, `toggleTaskList()` and `toggleTaskListItemChecked()`.
- On iOS, macOS and Android, `markdownShortcuts={true}` also turns `[ ] `, `[] `, `[x] ` and `[X] ` into a task item,
  at the start of a paragraph and at the start of a bullet or numbered item.

**Migrate:** if you build a `StyleState` or a ref object yourself, for example in a test mock, add the new members.
To keep the brackets as text and the other shortcuts on, replace `markdownShortcuts={true}` with:

```tsx
<EnrichedMarkdownTextInput
  markdownShortcuts={{
    heading: true,
    unorderedList: true,
    orderedList: true,
    blockquote: true,
    codeBlock: true,
  }}
/>
```

### EnrichedMarkdownTextInput supports code blocks

- `StyleState` has a new required member, `codeBlock`, and `EnrichedMarkdownTextInputInstance` has a new required
  method, `toggleCodeBlock()`.
- On iOS, macOS and Android, `markdownShortcuts={true}` also turns three backticks and a space into a code block.
- On iOS and macOS, Return on an empty list item or quote line turns that line into a paragraph. It used to add
  another empty line below it as well. Android and web already worked this way. A paragraph typed right after a
  list is still saved with a blank line before it (`- a`, blank line, `b`).

**Migrate:** if you build a `StyleState` or a ref object yourself, for example in a test mock, add the new members.
To keep three backticks as text and the other shortcuts on, replace `markdownShortcuts={true}` with:

```tsx
<EnrichedMarkdownTextInput
  markdownShortcuts={{
    heading: true,
    unorderedList: true,
    orderedList: true,
    blockquote: true,
    taskList: true,
  }}
/>
```

### EnrichedMarkdownTextInput on iOS and Android writes and reads markdown with the shared web rules

`getMarkdown()`, `onChangeMarkdown`, copy and `setValue()` now go through one implementation shared with the web
input, so a value saved on one platform loads unchanged on another. Documents still load; only a value that is
re-saved can come out different from what the previous version stored. If your app compares saved strings (dirty
checks, sync), expect one diff the first time a document is re-saved.

What changes in the markdown the input writes:

- Plain text that would read as markup is escaped: `*`, `_`, `~`, `|`, `[`, `]`, `` ` ``, `<`, `\`, `&` before an
  entity, `#`, `-`, `+`, `>` and `1.` at the start of a line, trailing `#` runs, and `!` before a link. `2 *x* 6`
  is saved as `2 \*x\* 6`, and a heading titled `Use #` as `## Use \#`. Previously this text came back as
  formatting after a reload.
- Link destinations are escaped, and wrapped in `<...>` when they contain whitespace or unbalanced parentheses.
- A delimiter next to a word character is written so it still reads as formatting (`***a***bcd`).
- Link and spoiler are written outside bold, italic, underline and strikethrough over the same text:
  `[**docs**](url)` instead of `**[docs](url)**`.
- Nested list items indent by the width of their parent's marker (`- ` is 2 columns, `1. ` is 3, `10. ` is 4)
  instead of 3 columns per level.
- A paragraph right below a list is written with a blank line before it (`- a`, blank line, `b`), so it does not
  become part of the last item after a reload. A line indented by two spaces or a tab belongs to the item above
  it, so it is written without the blank line.
- Spaces after a list marker are kept as text (`1.  x`) instead of collapsing to one.
- Text such as `- > x` (a list item that starts with a quote marker) is saved as `- \> x`; it is no longer stripped.

What changes in how markdown is read:

- An unclosed `*`, `_`, `~~`, `||` or `[` stays literal text. It used to be closed automatically, and an unclosed
  `[` dropped the rest of its block. `## Title [wip` followed by a paragraph now loads as both.
- Markdown the input has no formatting for is not kept as written. iOS used to keep the raw characters as text,
  so they survived a save; they no longer do:
  - Code spans and rules lose their markers and keep their content as plain lines
    (`` `code` `` loads as `code`).
  - A fenced code block stays a code block and keeps the language after its opening fence. Any text after the
    language is dropped (```` ```js title="x" ```` is saved as ```` ```js ````), and so is a language longer than
    256 bytes. Inside a quote or list item it loses the quote or list.
  - A quote stays a quote, one level deep. It loses its alert type, and a heading or list item inside it loses
    the quote (`> [!NOTE]` above `> x` loads as `> x`).
  - A table stays a table. Inside a quote or list item it loses the quote or list. Spaces at the start and end of
    a cell are dropped, and HTML in a cell, such as `<br>`, stays as text and is saved escaped. A line right under a
    table, with no empty line between them, loads as a row of it.
  - An image stays an image. It loses its title (`![logo](a.png "Home")` loads as `![logo](a.png)`).
  - An HTML block is dropped. HTML inside a line stays as text.
  - A task list item stays a task list item and keeps its tick. A numbered one loses its number, and the numbered
    items below it start again from 1 (`1. a`, `2. [x] b`, `3. c` is saved as `1. a`, `- [x] b`, `1. c`).
- A list item with no text is kept (`- a`, `- `, `- c` loads as three items) instead of being dropped.
- Blank lines between blocks are kept as empty lines, one per blank line. Between a list or quote and a paragraph
  below it, the first blank line only separates the two and is not shown. Below a list, it is shown when the
  paragraph is indented.
- If the line right below a list item's text has no indent, it loads with two spaces before it, so it stays in the item
  (`- a` above `b` is saved as `- a` above two spaces and `b`). The lines after it load as they are.
- On Android, an empty list item loaded this way shows its marker right away, like one created by pressing Enter.
  Copying part of an ordered list keeps the numbers (items 3 and 4 copy as `3.` and `4.`).

**Migrate:** nothing is required. If you store markdown and compare it, re-save once, or compare the parsed value.

### Web code blocks are syntax-highlighted with the dark default palette

On web, `codeBlock.syntaxColors` used to be ignored and code rendered in the code block's `color`. The web build now
[highlights](./CODE_HIGHLIGHT.md#web) the default languages like iOS and Android, so the default `syntaxColors` apply
there too. That palette is made for the default dark code block: on a light `codeBlock.backgroundColor` several token
colors are hard to read. Nothing changes for code blocks without a
[supported language](./CODE_HIGHLIGHT.md#supported-languages).

**Migrate:** if your code blocks are light on web, pass `codeBlock.syntaxColors` with colors for a light background, as
iOS and Android already need. A key you omit keeps its dark default, except `operator`, `punctuation`, `variable` and
`embedded`, which use `codeBlock.color`, so give that a color that contrasts with the background too. If you set them
only for native (with `Platform.select`, say), set them for web too. To keep web code plain instead, call
`configureCodeHighlight({ enableCodeHighlight: false })` once at startup.

### `streamingAnimation` is deprecated in favor of `streaming`, and no longer only animates

`streamingAnimation` still works as an alias of `streaming` and logs a warning in development. Like
`streaming`, while it is on it holds back trailing blocks that have not finished arriving and repairs
half-written inline syntax, as well as fading new text in. Set `streaming` while the text arrives and turn
it off when the stream ends: a view that leaves it on renders a finished message with that handling.

`streamingConfig` now applies under `flavor="commonmark"` too; before, it took effect only with
`flavor="github"`. A `commonmark` view with `streamingAnimation` on therefore now holds back unfinished code
blocks, images, videos, links and block math while the text streams.

**Migrate:** replace `streamingAnimation` with `streaming`, and turn it off when the stream ends.

Before:

```tsx
<EnrichedMarkdownText markdown={partialMarkdown} streamingAnimation />
```

After:

```tsx
<EnrichedMarkdownText markdown={partialMarkdown} streaming={isStreaming} />
```

`react-native-streamdown` is no longer needed: streaming is built into `react-native-enriched-markdown`,
including repair of incomplete Markdown, with no Worklets setup. See
[Migrating from react-native-streamdown](./MARKDOWN_STREAMING.md#migrating-from-react-native-streamdown)
for the steps.

### `markdown` is optional in `EnrichedMarkdownTextProps`

A view now takes its text from `markdown` or from `stream`, so `markdown` is typed `string | undefined`.
TypeScript code that reads `props.markdown` as a `string`, in a wrapper that takes
`EnrichedMarkdownTextProps`, no longer compiles under `strict`.

**Migrate:** handle `undefined` where you read it, for example `props.markdown ?? ''`.

## v1.2.0

No breaking changes. v1.2.0 is additive over v1.1.1 - every public prop, method, event and style key
from v1.1.1 keeps its name and behaviour, and no deprecation was introduced or removed.

## v1.1.1

No breaking changes. v1.1.1 is a patch release over v1.1.0 - every public prop, method, event and style
key from v1.1.0 keeps its name and behaviour, and no deprecation was introduced or removed.

## v1.1.0

No breaking changes. v1.1.0 is additive over v1.0.2 - every public prop, method, event and style key
from v1.0.2 keeps its name and behaviour, and no deprecation was introduced or removed.

## v1.0.2

### The Expo config plugin was removed

The built-in Expo config plugin (`app.plugin.js` and the `plugin/` folder) has been removed. Feature
configuration now lives entirely in your app's `package.json`, read directly by the native build and by
`postinstall` — the same approach `react-native-worklets` uses for its static feature flags.

Why: the plugin only wrote the (now deprecated) Podfile `ENV` / `gradle.properties` channels, it could
never influence the install-time asset download (it runs during `expo prebuild`, _after_ `npm install`),
and its option shape diverged from the `package.json` block. The `package.json` block supersedes it for
both the download and the build, and it survives `expo prebuild`.

**Migrate:** remove the plugin entry from `app.json` / `app.config.js` and move the options into the
`enriched-markdown` block of your `package.json`.

Before (`app.json`):

```json
{
  "expo": {
    "plugins": [
      [
        "react-native-enriched-markdown",
        {
          "enableMath": false,
          "codeHighlight": {
            "enabled": true,
            "languages": ["javascript", "tsx"]
          }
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

Note the key renames: the plugin's `codeHighlight.enabled` / `codeHighlight.languages` become
`enableCodeHighlight` / `codeHighlightLanguages`. Then run `pod install` (iOS) or rebuild (Android).
These are compile/link-time settings, so they apply only in builds you compile yourself (a custom dev
client or `expo prebuild`) — they cannot be changed in Expo Go, which ships a fixed prebuilt binary.

The `@expo/config-plugins` peer dependency was dropped as part of this removal.

### Feature config moved to `package.json`; ENV vars and gradle properties are deprecated

The `enriched-markdown` block in your app's `package.json` is now the single source of truth for
`enableMath`, `enableCodeHighlight`, and `codeHighlightLanguages` on both platforms — the native build
reads it directly at `pod install` / Gradle configuration time. The previous build flags still work as a
fallback but are deprecated, print a warning, and are ignored when the matching `package.json` key is set:

| Deprecated flag                                                                                                | Replaced by (`package.json` `enriched-markdown`) |
| -------------------------------------------------------------------------------------------------------------- | ------------------------------------------------ |
| Podfile `ENV['ENRICHED_MARKDOWN_ENABLE_MATH']` / gradle `enrichedMarkdown.enableMath`                          | `enableMath`                                     |
| Podfile `ENV['ENRICHED_MARKDOWN_ENABLE_CODE_HIGHLIGHT']` / gradle `enrichedMarkdown.enableCodeHighlight`       | `enableCodeHighlight`                            |
| Podfile `ENV['ENRICHED_MARKDOWN_CODE_HIGHLIGHT_LANGUAGES']` / gradle `enrichedMarkdown.codeHighlightLanguages` | `codeHighlightLanguages`                         |

In a monorepo the _build_ flag is read from the app's `package.json` (the one beside `ios/`/`android/`),
so each app configures independently. The _download_ opt-out is read where the install runs — usually the
workspace root — so put it in the root `package.json` to skip a download for the whole repo. See
[Native assets](./NATIVE_ASSETS.md).

> [!CAUTION]
> In 1.0.2 through 1.1.1 the download opt-out is read from the workspace root **only**: a block in a
> workspace app's `package.json` disables the feature at build time but does not stop the install-time
> download. 1.2.0 and later also read the workspace members that depend on the package, so an app-level
> block is enough when every consuming app opts out. See
> [Which `package.json`?](./NATIVE_ASSETS.md#skipping-the-download-opt-out).

### Explicitly enabling a feature whose assets are missing now fails the build

Previously, a missing native asset (the [RaTeX](https://ratex.lites.dev/) XCFramework, or the tree-sitter grammars) always silently
disabled the feature. Now, if you **explicitly** set `enableMath: true` (iOS) or `enableCodeHighlight: true` (iOS and Android) but
the asset was not downloaded (for example an install with `--ignore-scripts`, or a monorepo root opt-out
that an app overrides), the build fails with an actionable error instead of degrading. Features left on by
default still degrade to a clean build. To fix, restore the assets:

```sh
node node_modules/react-native-enriched-markdown/postinstall.mjs
# or: npm rebuild react-native-enriched-markdown
```

then re-run `pod install` (iOS) / rebuild (Android).
