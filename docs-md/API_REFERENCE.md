# API Reference

## EnrichedMarkdownText

### Props

### `markdown`

The Markdown content to render. Ignored while `stream` is set.

| Type     | Default Value | Platform |
| -------- | ------------- | -------- |
| `string` | `''`          | Both     |

### `stream`

Markdown arriving in pieces, from `createMarkdownStream()`: an alternative to `markdown` for text that grows, such as an LLM answer. Appending doesn't re-render your component; the view updates once per frame, and on iOS and Android only each chunk crosses from JavaScript. The view streams until `end()`; an explicit `streaming` prop takes precedence.

- `append(chunk)` adds to the end of the text; ignored after `end()` or `dispose()`, with a warning in development.
- `getText()` returns the text appended so far; empty after `dispose()`, even while a view still shows it.
- `end()` marks the text complete: the view stops streaming and shows everything.
- `reset(text?)` replaces the text and streams again.
- `dispose()` ends the stream, if `end()` wasn't called, and frees the text once no view shows it.

| Type             | Default Value | Platform  |
| ---------------- | ------------- | --------- |
| `MarkdownStream` | -             | Both, Web |

### `markdownStyle`

Style configuration for Markdown elements. See the [Style Properties Reference](STYLES.md) for a detailed overview of all available style properties.

| Type             | Default Value | Platform |
| ---------------- | ------------- | -------- |
| `MarkdownStyle`  | `{}`          | Both     |

### `containerStyle`

Style for the container view.

| Type                    | Default Value | Platform |
| ----------------------- | ------------- | -------- |
| `ViewStyle \| TextStyle` | -             | Both     |

### `dir`

Text direction on web. Unset or `'auto'`, each block resolves its own direction from its content; `'ltr'` / `'rtl'` force the whole document. See [RTL Support](RTL.md). On iOS and Android use `writingDirection`.

| Type                         | Default Value | Platform |
| ---------------------------- | ------------- | -------- |
| `'ltr' \| 'rtl' \| 'auto'` | -             | Web      |

### `onLinkPress`

Callback when a link is pressed. Access URL via `event.url`.

| Type                                    | Default Value | Platform |
| --------------------------------------- | ------------- | -------- |
| `(event: LinkPressEvent) => void`       | -             | Both     |

> **Note:** For handling long-press gestures on links, see [`onLinkLongPress`](#onlinklongpress). On iOS, providing `onLinkLongPress` automatically disables the system link preview.

**Example:**

```tsx
<EnrichedMarkdownText
  markdown="Check out [React Native](https://reactnative.dev)!"
  onLinkPress={({ url }) => {
    Alert.alert('Link pressed', url);
    Linking.openURL(url);
  }}
/>
```

### `onLinkLongPress`

Callback when a link is long pressed. Access URL via `event.url`. On iOS, automatically disables the system link preview.

| Type                                         | Default Value | Platform |
| -------------------------------------------- | ------------- | -------- |
| `(event: LinkLongPressEvent) => void`       | -             | Both     |

**Example:**

```tsx
<EnrichedMarkdownText
  markdown="Check out [React Native](https://reactnative.dev)!"
  onLinkLongPress={({ url }) => {
    Alert.alert('Link long pressed', url);
  }}
/>
```

### `linkContextMenuItems`

Items of the native menu shown when a link is long-pressed, on iOS 17 and later.

| Type                                    | Default Value | Platform |
| --------------------------------------- | ------------- | -------- |
| `Record<string, LinkContextMenuItem[]>` | -             | iOS 17+  |

Keys are URL regex patterns, matched like `markdownStyle.linkVariants`: the longest pattern that matches a link's URL supplies its menu, so one entry covers every link of a kind. To give one link its own menu, use a pattern anchored to its URL.

A link with a menu shows it instead of `onLinkLongPress` and the system link preview. The menu holds only your items and is titled with the link's text, or its pill label. A link that matches no pattern, or whose pattern has no visible items, keeps its existing long-press behavior.

Each item has `text`, `onPress({ url })`, and optional `icon`, `visible`, `disabled` and `destructive` fields. `icon` is an SF Symbol name, as with `contextMenuItems`. `text` identifies the item, so it must be unique within one pattern.

`onPress` receives the link's original URL, including relative paths. The library does not navigate or copy for these items; do that in JavaScript. A menu can stay open while the prop changes: a press on an item the current value no longer offers (removed, hidden or disabled) is ignored.

```tsx
<EnrichedMarkdownText
  markdown="Open [README.md](https://example.com/files/README.md) or ask [@gregory](user:gregory)."
  linkContextMenuItems={{
    '^https://example\\.com/files/': [
      {
        text: 'Copy path',
        icon: 'doc.on.doc',
        onPress: ({ url }) => copyPath(url),
      },
      {
        text: 'Delete',
        icon: 'trash',
        destructive: true,
        onPress: ({ url }) => deleteFile(url),
      },
    ],
    '^user:': [
      { text: 'Mention', icon: 'at', onPress: ({ url }) => mention(url) },
    ],
  }}
  onLinkLongPress={({ url }) => showFallbackMenu(url)}
/>
```

Works in CommonMark text and GitHub-flavor text segments, including blockquotes and table cells. The text-selection menu stays controlled by `contextMenuItems` and `selectionMenuConfig`, and block copy menus by `enableBlockContextMenu`. Android, macOS and iOS below 17 ignore this prop; use `onLinkLongPress` there.

### `onImagePress`

Callback when a rendered image is tapped or clicked. Access the image URL via `event.url` and its Markdown alt text via `event.altText` (`""` when the image has no alt text). Use it to open a lightbox or full-screen viewer.

Fires for block and inline images, including images inside headings, lists, blockquotes, and GFM table cells. An image that is also a link (`[![alt](img)](dest)`) keeps link behavior and fires [`onLinkPress`](#onlinkpress) instead, so a single tap never fires both.

Setting this callback makes images interactive on the native side; leaving it unset keeps the existing tap, text-selection, and long-press menu behavior unchanged. On web the image becomes focusable, exposes a button role for screen readers, and can be activated with Enter/Space, while the browser's right-click menu is preserved.

| Type                                  | Default Value | Platform         |
| ------------------------------------- | ------------- | ---------------- |
| `(event: ImagePressEvent) => void`    | -             | Both, macOS, Web |

**Example:**

```tsx
<EnrichedMarkdownText
  markdown="![A cat](https://example.com/cat.png)"
  onImagePress={({ url, altText }) => openLightbox({ url, altText })}
/>
```

### `onTextPress`

Callback when plain text is tapped, anywhere a link, image, checkbox or other interactive element doesn't take the tap. Receives `index`, the UTF-16 index of the tapped character, and `text`, the rendered text of the tapped block. `index` points into `text`, which is the rendered text rather than the Markdown source, so map it back yourself if you need a source position (for example, to place a caret when switching to an editor).

A tap in the empty space beside a line reports that line's nearest character. Taps that only clear a selection, and taps inside table cells, don't fire it.

Setting this callback makes plain text interactive on the native side; leaving it unset keeps the existing tap and text-selection behavior unchanged.

| Type                                  | Default Value | Platform |
| ------------------------------------- | ------------- | -------- |
| `(event: TextPressEvent) => void`     | -             | Both     |

### `onTaskListItemPress`

Callback when a task list checkbox is tapped. Receives `index` (0-based), `checked` (new state after toggling), and `text` (item text).

| Type                                            | Default Value | Platform |
| ----------------------------------------------- | ------------- | -------- |
| `(event: TaskListItemPressEvent) => void`      | -             | Both     |

### `enableTaskListItemToggle`

Controls whether tapping a task list checkbox toggles its checked state.

When `false`, the checkbox renders its markdown state read-only and the tap is **fully inert** — there is no visual toggle and `onTaskListItemPress` does not fire. Text selection and links in the same row are unaffected.

| Type      | Default Value | Platform          |
| --------- | ------------- | ----------------- |
| `boolean` | `true`        | Both, Web         |

**Example:**

```tsx
// Render checkboxes that reflect the markdown but cannot be toggled by the user
<EnrichedMarkdownText
  markdown={content}
  flavor="github"
  enableTaskListItemToggle={false}
/>
```

> **Note:** On web the checkbox keeps its normal appearance and is marked `readOnly` / `aria-disabled` rather than `disabled`, so it stays visually consistent with iOS and Android. It is also made pointer-inert (`pointer-events: none`), so the browser paints no hover or active state on a checkbox that cannot be toggled.

### `onCopyPress`

Callback when code is copied from a fenced code block, via the header copy button, the long-press context-menu **Copy** action, or the VoiceOver copy action. Receives `code` (the copied code) and `language` (the fence language, or `""` if none). Does not fire for **Copy as Markdown**.

On iOS, Android and macOS it only fires when `flavor="github"` — the copy button is part of the GitHub flavor's code block renderer. On web every code block has the header copy button, the only thing that fires the callback there. It fires even when the browser refuses the clipboard write (outside a secure context).

| Type                                  | Default Value | Platform         |
| ------------------------------------- | ------------- | ---------------- |
| `(event: CopyPressEvent) => void`     | -             | Both, macOS, Web |

**Example:**

```tsx
<EnrichedMarkdownText
  flavor="github"
  markdown={"```ts\nconst x = 1;\n```"}
  onCopyPress={({ code, language }) => {
    console.log(`Copied ${language} code:`, code);
  }}
/>
```

### `copyLinksAs`

How links appear in copied plain text: a copied selection, and a table's or quote's long-press **Copy**. `'label'` copies the link's text; `'markdown'` copies `[label](url)`, escaping only what would break the link, so the URL survives a paste. Other clipboard formats and **Copy as Markdown** are unchanged. Recognized links (`linkRecognition`) and autolinks, whose text is the URL, copy as their text either way.

| Type                      | Default Value | Platform    |
| ------------------------- | ------------- | ----------- |
| `'label' \| 'markdown'`   | `'label'`     | Both, macOS |

### `onSelectionCopy`

Callback after a text selection is copied, from the selection menu's **Copy**, **Copy as Markdown**, or **Copy Image URL** item, the keyboard shortcut (⌘C / Ctrl+C), or TalkBack's copy action. Receives `text` (the copied plain text), `markdown` (the copied selection as Markdown, whatever the format), `format` (`'plain'`, also used by keyboard and TalkBack copies, `'markdown'`, or `'imageUrls'`), and `selection` (`{ start, end }` in the rendered text; with `flavor="github"`, they restart at each block that renders as its own view, such as a table, code block or quote, so consecutive paragraphs count as one run of text). Code block copies are reported by `onCopyPress` instead.

| Type                                    | Default Value | Platform    |
| --------------------------------------- | ------------- | ----------- |
| `(event: SelectionCopyEvent) => void`   | -             | Both, macOS |

**Example:**

```tsx
<EnrichedMarkdownText
  markdown="Select some of this **text** and copy it."
  onSelectionCopy={({ text, format }) => {
    console.log(`Copied ${format}:`, text);
  }}
/>
```

### `onLatexError`

Callback when a math expression cannot be parsed or rendered by the LaTeX engine. Receives `source` (the raw LaTeX of the failing expression, without `$`/`$$` delimiters), `message` (the engine's error message, or `undefined` when the engine provides none), and `displayMode` (`false` for inline `$...$`, `true` for block `$$...$$`).

The whole expression is the unit of failure - the engine either renders an expression in full or rejects it, so there is no single offending command and therefore no `command` field. Use `source` to report the failing formula to your own error tracker without maintaining an allowlist that goes stale on engine upgrades.

Fires **at most once per distinct failing expression** per component instance - the callback is de-duplicated (keyed by `displayMode` + `source`) and the cache is kept across `markdown` changes, so streaming content does not re-report the same failure on every update. Requires `md4cFlags.latexMath` (on by default).

> [!CAUTION]
> De-duplication is per component **instance**. If the component unmounts and remounts (new instance - navigation, a changed React `key`, or list recycling), it reports the same failures again. De-duplicate on your side (e.g. by `source`) if you aggregate these app-wide. See [LaTeX Math - De-duplication and re-mounts](LATEX_MATH.md#de-duplication-and-re-mounts).

| Type                                  | Default Value | Platform     |
| ------------------------------------- | ------------- | ------------ |
| `(event: LatexErrorEvent) => void`    | -             | iOS, Android, Web |

**Example:**

```tsx
<EnrichedMarkdownText
  markdown={"Inline $\\foo$ and block:\n\n$$\\bar$$"}
  onLatexError={({ source, message, displayMode }) => {
    reportToErrorTracker('latex-render-failed', { source, message, displayMode });
  }}
/>
```

### `onStreamingEnd`

Callback when the view stops streaming: once `streaming` turns `false` or the `stream` ends, and with `streamingConfig.smooth`, once the last words have appeared. It fires after the final render shows the whole text, so a handler can scroll to the end or measure. Fires once per stream, and not when the view unmounts while streaming.

| Type         | Default Value | Platform     |
| ------------ | ------------- | ------------ |
| `() => void` | -             | iOS, Android |

### `onCodeBlockPress`

Callback fired when a fenced code block is tapped anywhere in its body. Receives `code` (the block's source) and `language` (the fence language, or `""` if none). Useful for building custom actions such as copy-to-clipboard or opening the code in a viewer.

Setting this prop arms the code block for taps. When it is unset the block stays inert - text selection, the header copy button, and the long-press context menu behave exactly as before. A tap never fires while text is being selected; selection still happens via long-press.

Works in both flavors: `flavor="github"` fires on the container-based code block renderer, and `flavor="commonmark"` fires on the inline code-block region drawn inside the single text view. On web the code block is rendered as a clickable, keyboard-activatable element (the `flavor` prop is ignored on web).

| Type                                   | Default Value | Platform          |
| -------------------------------------- | ------------- | ----------------- |
| `(event: CodeBlockPressEvent) => void` | -             | iOS, Android, Web |

**Example:**

```tsx
<EnrichedMarkdownText
  flavor="github"
  markdown={"```ts\nconst x = 1;\n```"}
  onCodeBlockPress={({ code, language }) => {
    Clipboard.setString(code);
    console.log(`Copied ${language} code`);
  }}
/>
```

### `enableCodeBlockWrapToggle`

Shows a line wrap toggle next to the copy button in each fenced code block header (`flavor="github"`). Set it to `false` to hide the toggle. Blocks start unwrapped and scroll horizontally. Tapping the toggle wraps that block's lines at the block width, and tapping again goes back to scrolling. The state belongs to the block's position in the document: it survives streaming appends and resets when the markdown is replaced rather than appended to. The toggle's spoken labels come from [`accessibilityLabels.codeBlock`](#accessibilitylabels). On web every fenced code block has the toggle, whatever the flavor. macOS accepts the prop but shows no toggle.

| Type      | Default Value | Platform          |
| --------- | ------------- | ----------------- |
| `boolean` | `true`        | iOS, Android, Web |

### `enableBlockContextMenu`

Controls the long-press copy popup on code blocks, tables, block math, and blockquotes/admonitions.
Setting it to `false` leaves the code-block header copy button, accessibility
copy action, and system text-selection menu unchanged.

| Type      | Default Value | Platform            |
| --------- | ------------- | ------------------- |
| `boolean` | `true`        | iOS, Android, macOS |

```tsx
<EnrichedMarkdownText
  flavor="github"
  markdown={content}
  enableBlockContextMenu={false}
/>
```

### `enableLinkPreview`

Controls the native link preview on long press (iOS only). Automatically set to `false` when `onLinkLongPress` is provided.

| Type      | Default Value | Platform |
| --------- | ------------- | -------- |
| `boolean` | `true`         | iOS      |

By default, long-pressing a link on iOS shows the native system link preview. When you provide `onLinkLongPress`, the system preview is automatically disabled so your handler can fire instead.

You can also control this behavior explicitly without providing a handler:

```tsx
// Disable system link preview without providing a handler
<EnrichedMarkdownText
  markdown={content}
  enableLinkPreview={false}
/>
```

### `selectable`

Whether text can be selected.

| Type      | Default Value | Platform |
| --------- | ------------- | -------- |
| `boolean` | `true`         | Both     |

### `selectionColor`

Color of the text selection highlight. On iOS, this also affects the caret and selection handle colors (they share a single tint). On macOS, only the selection background is affected. On Android, use `selectionHandleColor` to override the handle color independently.

| Type         | Default Value | Platform           |
| ------------ | ------------- | ------------------ |
| `ColorValue` | -             | Both, macOS, Web   |

### `selectionHandleColor`

Color of the selection handles (drag anchors). No-op on Android API levels below 29.

| Type         | Default Value | Platform |
| ------------ | ------------- | -------- |
| `ColorValue` | -             | Android  |

### `md4cFlags`

Configuration for md4c parser extension flags.

| Type          | Default Value            | Platform |
| ------------- | ------------------------ | -------- |
| `Md4cFlags`   | `{ underline: false, superscript: false, subscript: false, strikethrough: false, highlight: false, latexMath: true, hardSoftBreaks: false, preserveBlankLines: false, admonitions: true }` | Both |

**Properties:**

- **`underline`**: When `true`, treats `_text_` as underline instead of emphasis. When enabled, only `*text*` works for italic emphasis.
- **`superscript`**: When `true`, parses `^text^` as superscript. Visual appearance can be tuned with the `superscript` style prop — see [Superscript-specific](./STYLES.md#superscript-specific).
- **`subscript`**: When `true`, parses `~text~` as subscript. When disabled, single and double tildes are strikethrough markers under `flavor="github"` or with `strikethrough` enabled, and plain text otherwise. Visual appearance can be tuned with the `subscript` style prop — see [Subscript-specific](./STYLES.md#subscript-specific).
- **`strikethrough`**: When `true`, enables `~~text~~` and single-tilde `~text~` strikethrough under `flavor="commonmark"`, without enabling tables or task lists or changing the rendering flavor. With `subscript` also on, `~text~` is subscript and only `~~text~~` strikes. `flavor="github"` always enables strikethrough, so the flag has no effect there. Web always parses GFM and ignores it.
- **`highlight`**: When `true`, parses `==text==` as highlighted spans. When disabled, double equals signs are treated as plain text. Visual appearance can be tuned with the `highlight` style prop — see [Highlight-specific](./STYLES.md#highlight-specific).
- **`latexMath`**: When `true`, parses `$...$` and `$$...$$` as LaTeX math spans.
- **`hardSoftBreaks`**: When `true`, treats single newlines (soft breaks) as hard breaks, rendering them as visible line breaks instead of collapsing them to spaces. Useful when displaying content authored in `EnrichedMarkdownTextInput`, where pressing Enter produces a single newline. See [Line Breaks](./ELEMENTS_STRUCTURE.md#line-breaks) for details.
- **`admonitions`**: When `true` (default), GitHub alert blockquotes (`> [!NOTE]`, `> [!TIP]`, `> [!IMPORTANT]`, `> [!WARNING]`, `> [!CAUTION]`) render as themed callouts. Only takes effect with `flavor="github"`; ignored for CommonMark.
- **`preserveBlankLines`**: When `true`, preserves runs of consecutive blank lines from the source instead of collapsing them into a single paragraph break (per CommonMark). Each blank line renders as one empty line, so the output keeps the exact line count that was typed. See [Blank Lines](./ELEMENTS_STRUCTURE.md#blank-lines) for details.

**Example:**

```tsx
// Default: _text_ is treated as italic
<EnrichedMarkdownText
  markdown="This is _italic_ text"
/>

// With underline enabled: _text_ is underlined, *text* is italic
<EnrichedMarkdownText
  markdown="This is _underlined_ and *italic* text"
  md4cFlags={{ underline: true }}
/>

// Preserve single newlines as visible line breaks
<EnrichedMarkdownText
  markdown={markdownFromInput}
  md4cFlags={{ hardSoftBreaks: true }}
/>
```

### `allowFontScaling`

Whether fonts should scale to respect Text Size accessibility settings.

| Type      | Default Value | Platform |
| --------- | ------------- | -------- |
| `boolean` | `true`         | Both     |

### `maxFontSizeMultiplier`

Maximum font scale multiplier when `allowFontScaling` is enabled.

| Type     | Default Value | Platform |
| -------- | ------------- | -------- |
| `number` | `undefined`   | Both     |

### `allowTrailingMargin`

Whether to preserve the bottom margin of the last block element.

| Type      | Default Value | Platform |
| --------- | ------------- | -------- |
| `boolean` | `false`        | Both     |

### `numberOfLines`

Clamps the rendered markdown to a maximum number of lines, truncating with an ellipsis (see [`ellipsizeMode`](#ellipsizemode)) when it overflows. `0` (the default) means unlimited. Mirrors the prop of the same name on React Native's core `Text`, and is handy for previews such as chat-list rows or reply quotes. The clamp is applied to both the measurement pass and the rendered view, so the measured and rendered heights stay in sync.

Only applies to CommonMark (the default flavor). When [`flavor`](#flavor) is `'github'` the content is laid out as independent block segments that cannot honor a document-wide line cap, so the prop is ignored - see [issue #786](https://github.com/software-mansion/enriched-markdown/issues/786).

> **Android note:** while a view is clamped (`numberOfLines > 0`) it is not selectable and its links are not tappable, regardless of [`selectable`](#selectable). This is a platform constraint, not a choice: Android draws the truncation ellipsis only through `StaticLayout`, but enabling text selection or a link movement method promotes the text to a `Spannable`, which forces `TextView` onto `DynamicLayout` - and `DynamicLayout` has no `maxLines` support, so the clamp and its ellipsis are silently dropped (confirmed against AOSP `TextView`/`DynamicLayout` on API 35/36; React Native's own `Text` hits the same limitation). Selection and links are restored automatically once the clamp is removed. iOS keeps selection and links while clamped.

| Type     | Default Value | Platform |
| -------- | ------------- | -------- |
| `number` | `0`           | Both     |

### `ellipsizeMode`

Controls where the ellipsis is placed when the text is truncated by [`numberOfLines`](#numberoflines). Only takes effect when `numberOfLines` is set. Mirrors the prop of the same name on React Native's core `Text`.

| Type                                        | Default Value | Platform |
| ------------------------------------------- | ------------- | -------- |
| `'head' \| 'middle' \| 'tail' \| 'clip'`    | `'tail'`      | Both     |

- **`'head'`**: ellipsis at the start (`...d of the text`).
- **`'middle'`**: ellipsis in the middle (`start...end`).
- **`'tail'`** (default): ellipsis at the end (`start of the...`).
- **`'clip'`**: truncate at the line boundary with no ellipsis glyph.

> **Multi-line note:** `'head'` and `'middle'` are single-line truncation modes. They only place the ellipsis as described when [`numberOfLines`](#numberoflines) is `1`. With `numberOfLines > 1`, Android only truncates through `StaticLayout`'s `TruncateAt.END`, so `'head'` and `'middle'` fall back to tail-style behavior; iOS multi-line truncation with these modes is likewise unreliable. This mirrors React Native's core `Text`, where only `'tail'` is documented to work correctly past one line. Use `'tail'` (or `'clip'`) for multi-line clamps.

Ignored when [`flavor`](#flavor) is `'github'` (see [`numberOfLines`](#numberoflines)).

### `textBreakStrategy`

Controls how Android breaks lines within paragraphs. Mirrors the prop of the same name on React Native's core `Text`. The same value is used for both the measurement pass (`StaticLayout.Builder`) and the rendered `TextView`, so measured and rendered line counts stay in sync. Requires API 23+; ignored on older Android versions.

| Type                                          | Default Value   | Platform |
| --------------------------------------------- | --------------- | -------- |
| `'simple' \| 'highQuality' \| 'balanced'`     | `'highQuality'` | Android  |

- **`'simple'`**: greedy, no hyphenation; cheapest.
- **`'highQuality'`** (default): full paragraph optimization with hyphenation.
- **`'balanced'`**: balances line lengths across the paragraph; no hyphenation.

### `lineBreakStrategyIOS`

Controls iOS line-breaking refinements. Mirrors the prop of the same name on React Native's core `Text`. Maps to `NSParagraphStyle.lineBreakStrategy`. Requires iOS 14+; on earlier versions the prop is ignored.

| Type                                                       | Default Value | Platform |
| ---------------------------------------------------------- | ------------- | -------- |
| `'none' \| 'standard' \| 'hangul-word' \| 'push-out'`      | `'none'`      | iOS      |

- **`'none'`** (default): no additional line-break strategy.
- **`'standard'`**: enables the system's standard line-break refinements.
- **`'hangul-word'`**: prefers breaking at Korean word boundaries.
- **`'push-out'`**: avoids orphaned short trailing lines by pushing words to the next line.

### `writingDirection`

Paragraph writing direction. iOS only — Android already resolves direction per paragraph via the platform Bidi heuristic and is unaffected by this prop.

| Type                                            | Default Value    | Platform |
| ----------------------------------------------- | ---------------- | -------- |
| `'auto' \| 'ltr' \| 'rtl' \| 'first-strong'`    | `'first-strong'` | iOS      |

- **`'first-strong'`** (default): library extension. Each paragraph resolves its base direction from its first strong directional character — mixed Arabic/Hebrew/English documents render correctly out of the box. Paragraphs with no strong character (numbers, punctuation, block spacers) fall back to the view's Yoga-resolved layout direction, which inherits from any ancestor `<View style={{ direction: 'rtl' }}>` (defaults to `I18nManager.isRTL`). Mirrors Android's `TEXT_DIRECTION_FIRST_STRONG`.
- **`'auto'`**: React Native parity (matches `<Text writingDirection="auto">`). TextKit follows the app's `userInterfaceLayoutDirection`; mixed-direction paragraphs do not auto-resolve.
- **`'ltr'` / `'rtl'`**: forces the base direction on every paragraph in the document.

Code blocks are always rendered left-to-right regardless of this prop. Per-paragraph direction also drives list markers, blockquote borders, task-list tap targets, and the `dir` attribute emitted when copying as HTML. See [RTL Support](RTL.md) for the full behavior matrix and the copy-as-HTML caveat for mixed-direction documents.

**Example:**

```tsx
// Mixed-direction document — each paragraph picks its own side.
<EnrichedMarkdownText
  markdown={
    'هذه فقرة عربية\n\n' +
    'This English paragraph stays LTR.\n\n' +
    '123 456 789.' // neutral — follows the view's layout direction
  }
/>

// Force RTL on every paragraph regardless of content.
<EnrichedMarkdownText writingDirection="rtl" markdown={content} />
```

### `flavor`

Markdown flavor. Set to `'github'` to enable GitHub Flavored Markdown features: tables, block-style code blocks, and block-style blockquotes.

| Type                              | Default Value   | Platform |
| --------------------------------- | --------------- | -------- |
| `'commonmark' \| 'github'`        | `'commonmark'`  | Both     |

> **Note:** 
> - **`'commonmark'`**: All Markdown content is rendered as a single TextView. Selecting text will select all content in the view.
> - **`'github'`**: The Markdown AST is split into segments. Consecutive text blocks (paragraphs, headings, lists, etc.) are grouped into separate TextView segments, while tables, fenced code blocks, math blocks, and blockquotes are rendered as separate block views. This allows for granular text selection within each segment and enables interactive block features (horizontal table scrolling, context menus, the code block header). Text selection cannot span across segments.
>
> With `'github'`, a fenced code block renders as a dedicated component: a header bar with the language display name (` ```python ` shows "Python") and a copy-code button, a divider, and the code below. Long lines do not wrap — the code pane scrolls horizontally while the header stays fixed. Long-pressing the block opens the Copy / Copy as Markdown menu. With `'commonmark'`, code blocks stay inside the single TextView, styled via spans, and long lines wrap.
>
> With `'github'`, a blockquote also renders as a dedicated component — a recursive container that draws its own box (padding, `backgroundColor`, and accent border with `borderRadius`) and splits its own content into segments. A code block, table, or math block quoted inside therefore becomes a real nested block component, and each nesting level is its own box. Long-pressing a blockquote or admonition opens the Copy / Copy as Markdown menu. With `'commonmark'`, blockquotes stay inside the single TextView, styled via spans.

### `streaming`

Set to `true` while `markdown` is still arriving (an LLM answer streaming in). Incomplete syntax at the end is held back or repaired instead of rendering as raw markdown, and new content fades in. Set it back to `false` when the stream ends: the final render shows everything. Replaces `streamingAnimation`, which still works but is deprecated; when both are set, `streaming` wins.

| Type      | Default Value | Platform |
| --------- | ------------- | -------- |
| `boolean` | `false`       | Both     |

### `streamingConfig`

Configuration for streaming behavior. Controls how incomplete tables, fenced code blocks and media are handled during streaming, in both flavors (tables exist only in `github`). The settings only take effect when `streaming` is `true`.

| Type                                        | Default Value                                          | Platform |
| ------------------------------------------- | ------------------------------------------------------ | -------- |
| `StreamingConfig` (`{ tableMode?: 'hidden' \| 'progressive'; codeBlockMode?: 'hidden' \| 'progressive'; mediaMode?: 'hidden' \| 'progressive'; animation?: StreamingAnimation; smooth?: boolean }`) | `{ tableMode: 'progressive', codeBlockMode: 'progressive', mediaMode: 'progressive', animation: 'fade', smooth: false }` | Both     |

#### `tableMode`

Controls how incomplete (still-streaming) tables are rendered:

- **`'progressive'`** (default): The table is rendered row-by-row as content arrives. Requires at least a header row and separator line before anything is shown. Incomplete trailing rows (missing closing `|` or fewer columns than the header) are trimmed. New rows fade in unless `animation` is `'none'`.
- **`'hidden'`**: The entire table is hidden until it is complete (followed by a blank line). This prevents visual jank from partially formed tables.

```tsx
<EnrichedMarkdownText
  markdown={streamingMarkdown}
  flavor="github"
  streaming
  streamingConfig={{ tableMode: 'hidden' }}
/>
```

#### `codeBlockMode`

Controls how a fenced code block whose closing fence has not arrived yet is rendered:

- **`'progressive'`** (default): The code streams in line-by-line; with `flavor="github"` its header (language label + copy button) is visible but non-interactive — copying is disabled until the block completes. Syntax highlighting is deferred until the closing fence arrives, so it applies once instead of flickering on every token.
- **`'hidden'`**: The entire code block is hidden until its closing fence arrives, then it appears complete (the same all-or-nothing behavior block math uses).

#### `mediaMode`

Controls how a trailing image paragraph, link paragraph or `<video>` block is rendered while it streams:

- **`'progressive'`** (default): The block is shown as soon as its syntax is complete (the closing `)` or `>`); until then the partial line is withheld instead of rendering as text. A bare URL on its own line can always grow, so it is withheld until the next line arrives.
- **`'hidden'`**: The block is withheld until a blank line or another block follows it, like `tableMode: 'hidden'`, so it never appears before the content after it. Applies to native images and to blocks drawn by `renderers` alike.

An unterminated block-math (`$$`) block is always withheld until its closing `$$` arrives; that behavior has no key.

#### `animation`

Controls how newly arrived content appears while `streaming` is `true`. Reduce Motion turns it off.

- **`'fade'`** (default): each new word fades in over its own 200 ms; new blocks and table rows fade in, and blocks drawn by `renderers` grow into place. `{ type: 'fade', duration }` sets the time in milliseconds for text and the objects in it (images, inline math, `---` rules, link icons and pills). Blocks and table rows keep a 200 ms fade.
- **`'gradient'`**: the last 20 characters run from their own color to transparent, following the end of the text. Images, inline math, `---` rules, link icons and pills fade in over 200 ms instead. `{ type: 'gradient', length, startColor, endColor }` sets how many characters it covers and its colors.
- **`'none'`**: new content appears at once, as with a `duration` or `length` of 0.

#### `smooth`

Reveals new text word by word at a steady pace instead of in the bursts it arrives in, with any `animation`: the view shows the text revealed so far, so its layout and blocks grow with the words. Each chunk spreads over the time until the next one, at most a second behind. Reduce Motion keeps the pacing and turns off only the animation. Defaults to `false`.

### `spoilerOverlay`

Controls how spoiler text (`||hidden text||`) is displayed before being revealed.

| Type                          | Default Value | Platform |
| ----------------------------- | ------------- | -------- |
| `'particles' \| 'solid'`     | `'particles'` | Both, Web |

- **`'particles'`**: Animated particle overlay (CAEmitterLayer on iOS, Choreographer-driven Canvas particles on Android, a `<canvas>` on web).
- **`'solid'`**: Opaque rectangle covering the text (Discord-style).

Both modes support tap-to-reveal.

### `imageRequestHeaders`

HTTP headers attached to remote image requests, e.g. a `Referer` required by CDN hotlink protection or an `Authorization` token.

| Type                     | Default Value | Platform |
| ------------------------ | ------------- | -------- |
| `Record<string, string>` | -             | Both     |

Headers participate in image cache identity, so the same URL requested with different headers is fetched and cached separately — see [Image Caching](./IMAGE_CACHING.md).

> **Web**: Not supported — browsers don't allow custom headers on `<img>` requests.

**Example:**

```tsx
<EnrichedMarkdownText
  markdown={markdown}
  imageRequestHeaders={{
    Referer: 'https://example.com',
  }}
/>
```

### `linkPillContent`

Per-link content for [link pills](./MENTIONS.md#native-link-pills): a label, icon and icon tint for one exact link URL. It only affects links whose `markdownStyle.linkVariants` entry enables `pill`, and wins over that variant's `pill.label`, `pill.iconUri` and `pill.iconTintColor`. It does not apply to a variant's [`inlineIcon`](./MENTIONS.md#inline-icons-linkvariantspatterninlineicon).

| Type                                                                           | Default Value | Platform     |
| ------------------------------------------------------------------------------ | ------------- | ------------ |
| `Record<string, { label?: string; iconUri?: string; iconTintColor?: string }>` | -             | iOS, Android |

This is content, not style: keep `markdownStyle` stable and change this map as links appear. Keep the object reference stable between renders when its content has not changed.

**Example:**

```tsx
<EnrichedMarkdownText
  markdown={markdown}
  markdownStyle={markdownStyle}
  linkPillContent={{
    'https://example.com/files/src/components/Button.tsx': {
      label: 'Button.tsx',
    },
  }}
/>
```

### `linkRecognition`

Opt-in link recognition for text that is not written as a Markdown link, such as `#1234`, `@name`, `$skill` or a file path. Off by default. Works in both flavors on every platform.

| Key | Type | Matches |
| --- | ---- | ------- |
| `text` | `RegExp` | Every nonempty, non-overlapping match inside a plain-text run |
| `inlineCode` | `RegExp` | An inline-code span whose whole content matches becomes one link |

A recognized link's URL is the matched text itself, so `linkVariants`, `linkPillContent`, `linkContextMenuItems`, `onLinkPress` and `onLinkLongPress` apply to it like to any other link. Existing links, autolinks, code blocks, images, video and math are never touched. The Markdown source is unchanged: copying, including Copy as Markdown, returns the original text without link syntax.

Matching happens per parsed text run, after Markdown parsing, so a pattern cannot match across formatting. `__init__.py` as plain text is split by emphasis parsing and will not match, while `` `__init__.py` `` as inline code matches whole. With the `latexMath` flag on (the default), two `$` on one line form a math span, so `$deploy ... $test` is math, not two skills; turn the flag off or escape the `$` in such content.

Only the regex source and the `i` and `s` flags are used. Patterns must be valid for `NSRegularExpression` and `java.util.regex.Pattern` as well as JavaScript; an invalid pattern turns that recognizer off. This is different from the input's `linkRegex`, which detects URLs and is on by default. Pass the object inline or hoisted as you like: an equal config does not re-send the prop.

```tsx
<EnrichedMarkdownText
  markdown="Fixed in #1284, see `src/App.tsx`"
  linkRecognition={{ text: /#\d+/, inlineCode: /[\w./-]+\.tsx?/ }}
  markdownStyle={{ linkVariants: { '^#\\d+$': { pill: true } } }}
  onLinkPress={({ url }) => openReference(url)}
/>
```

### `contextMenuItems`

Custom items to add to the text selection context menu. Items appear before the system actions (Copy, etc.). Items with `visible: false` are hidden from the menu.

> **iOS**: Requires iOS 16+. On earlier versions the prop is ignored.

| Type                 | Default Value | Platform |
| -------------------- | ------------- | -------- |
| `ContextMenuItem[]`  | -             | Both     |

**`ContextMenuItem` shape:**

```ts
interface ContextMenuItem {
  /** Label shown in the context menu. */
  text: string;
  /**
   * SF Symbol name for the icon shown next to the item label.
   * Supported on iOS and macOS. Ignored on Android.
   * Example: 'sparkles', 'translate', 'doc.text'
   */
  icon?: string;
  /** Called when the item is tapped. */
  onPress: (event: {
    /** The selected text at the time of the press. */
    text: string;
    /** Absolute character range of the selection within the full content. */
    selection: { start: number; end: number };
  }) => void;
  /** When false, the item is not shown in the menu. Defaults to true. */
  visible?: boolean;
}
```

**Example:**

```tsx
<EnrichedMarkdownText
  markdown={content}
  contextMenuItems={[
    {
      text: 'Summarize with AI',
      onPress: ({ text }) => {
        console.log('Selected:', text);
      },
    },
    {
      text: 'Translate',
      onPress: ({ text }) => {
        translate(text);
      },
    },
  ]}
/>
```

### `selectionMenuConfig`

Controls built-in actions added to the native text selection menu. Custom app-provided actions are controlled separately with `contextMenuItems`.

| Type                 | Default Value                                  | Platform |
| -------------------- | ---------------------------------------------- | -------- |
| `SelectionMenuConfig` | `{}` (see shape below for per-field defaults) | iOS, Android, macOS |

Each item takes an object: `{ enabled }` toggles visibility (the system `copy` item can't be hidden — only relabeled) and `label` overrides the English default. The labels apply to the main text selection menu as well as the table and math block copy menus.

> **Deprecation:** the previous boolean shape (`copyAsMarkdown: false`) is still accepted at runtime for backward compatibility but logs a one-time warning. It will be removed in 0.8 — migrate to `{ enabled: false }`.

**`SelectionMenuConfig` shape:**

```ts
interface SelectionMenuConfig {
  /** System "Copy" item — can't be hidden, only relabeled. @default { label: "Copy" } */
  copy?: { label?: string };
  /** "Copy as Markdown" action. @default { enabled: true, label: "Copy as Markdown" } */
  copyAsMarkdown?: { enabled?: boolean; label?: string };
  /** "Copy Image URL" action, shown when the selection contains images. */
  copyImageUrl?: {
    enabled?: boolean;
    /** Label for a single image. @default "Copy Image URL" */
    label?: string;
    /** Forms for multiple images, chosen with Intl.PluralRules. @default { other: "Copy {count} Image URLs" } */
    pluralLabels?: SelectionMenuPluralLabels;
  };
}

interface SelectionMenuPluralLabels {
  /** CLDR plural categories. `{count}` is replaced by the image count. Missing
   *  categories fall back to `other`, so only `other` is required. */
  other: string;
  zero?: string;
  one?: string;
  two?: string;
  few?: string;
  many?: string;
}
```

**Example:**

```tsx
<EnrichedMarkdownText
  markdown={content}
  selectionMenuConfig={{
    // Hide an action:
    copyAsMarkdown: { enabled: false },
    // Localize the labels:
    copy: { label: t('copy') },
    copyImageUrl: {
      label: t('copyImageUrl'),
      pluralLabels: { other: t('copyImageUrls') }, // "{count}" → image count
    },
  }}
/>
```

See [COPY_OPTIONS.md](./COPY_OPTIONS.md#localizing-menu-labels) for details.

> **Note:** When using `flavor="github"`, `selection.start` and `selection.end` are relative to the text segment the selection is in, not the full markdown string. With `flavor="commonmark"` (default) they are always absolute within the full rendered text.

---

### `admonitionTitles`

Header titles for GitHub admonitions/alerts (`> [!NOTE]`, `> [!TIP]`, `> [!IMPORTANT]`, `> [!WARNING]`, `> [!CAUTION]`), keyed by type, to localize or rename them. A type left out keeps its English title (`DEFAULT_ADMONITION_TITLES`); an empty string shows the icon alone. The header is one line high, so a title wider than the callout ends in an ellipsis. The title is laid out in its own direction, so a right-to-left title reads correctly in a left-to-right callout.

| Type               | Default Value                                    | Platform           |
| ------------------ | ------------------------------------------------ | ------------------ |
| `AdmonitionTitles` | `Note`, `Tip`, `Important`, `Warning`, `Caution` | iOS, Android, macOS, Web |

```ts
type AdmonitionType = 'note' | 'tip' | 'important' | 'warning' | 'caution';
type AdmonitionTitles = Partial<Record<AdmonitionType, string>>;
```

**Example:**

```tsx
<EnrichedMarkdownText
  flavor="github"
  markdown={content}
  admonitionTitles={{ note: 'Uwaga', warning: 'Ostrzeżenie' }}
/>
```

---

### `accessibilityLabels`

Translates every string spoken by VoiceOver (iOS) and TalkBack (Android) when navigating the rendered markdown. All fields are optional. Omitted fields fall back to the English defaults defined in `accessibilityLabelDefaults.ts`. On web only the `codeBlock` group applies, where it labels the [line wrap toggle](#enablecodeblockwraptoggle). See the [Accessibility guide](ACCESSIBILITY.md#translating-announcements--accessibilitylabels) for the full defaults table and placeholder syntax.

| Type                  | Default Value                | Platform          |
| --------------------- | ---------------------------- | ----------------- |
| `AccessibilityLabels` | English strings (see guide)  | iOS, Android, Web |

**`AccessibilityLabels` shape:**

```ts
interface AccessibilityLabels {
  list?: {
    bulletPoint?: string;          // "Bullet point"
    nestedBulletPoint?: string;    // "Nested bullet point"
    orderedItem?: string;          // "List item {n}"
    nestedOrderedItem?: string;    // "Nested list item {n}"
  };
  blockquote?: {
    quote?: string;                // "Blockquote"
    nestedQuote?: string;          // "Nested blockquote"
  };
  table?: {
    row?: string;                  // "Row {n}: {content}"
  };
  math?: {
    equation?: string;             // "Math: {speech}"
  };
  codeBlock?: {                    // enableCodeBlockWrapToggle, also on web
    wrap?: string;                 // "Wrap lines"
    unwrap?: string;               // "Disable line wrap"
  };
  rotor?: {                        // iOS only
    headings?: string;             // "Headings"
    links?: string;                // "Links"
    images?: string;               // "Images"
  };
}
```

Placeholders (`{n}`, `{content}`, `{speech}`, `{latex}`) are substituted on the native side at speak time and must be preserved in translations; `{speech}` reads the formula in English.

**Example:**

```tsx
<EnrichedMarkdownText
  markdown={content}
  accessibilityLabels={{
    list: { bulletPoint: 'Punkt', orderedItem: 'Element {n}' },
    blockquote: { quote: 'Zitat' },
    math: { equation: 'Formel: {speech}' },
  }}
/>
```

---

## EnrichedMarkdownTextInput

### Props

### `defaultValue`

Initial Markdown content for the input. The Markdown is parsed and formatting is applied on mount.

| Type     | Default Value | Platform |
| -------- | ------------- | -------- |
| `string` | -             | Both     |

### `placeholder`

Placeholder text displayed when the input is empty.

| Type     | Default Value | Platform |
| -------- | ------------- | -------- |
| `string` | -             | Both     |

### `placeholderTextColor`

Color of the placeholder text.

| Type         | Default Value | Platform |
| ------------ | ------------- | -------- |
| `ColorValue` | -             | Both     |

### `editable`

Whether the input is editable.

| Type      | Default Value | Platform |
| --------- | ------------- | -------- |
| `boolean` | `true`        | Both     |

### `autoFocus`

Whether the input should be focused on mount.

| Type      | Default Value | Platform |
| --------- | ------------- | -------- |
| `boolean` | `false`       | Both     |

### `scrollEnabled`

Whether the input is scrollable when content exceeds the visible area.

| Type      | Default Value | Platform |
| --------- | ------------- | -------- |
| `boolean` | `true`        | Both     |

### `markdownShortcuts`

Converts markdown block prefixes typed at the start of a paragraph into blocks and removes the prefix: `#`–`######` + space → heading, `-`/`*`/`+` + space → bullet item, `1.`/`1)` + space → numbered item, `>` + space → quote, ```` ``` ```` + space → code block (```` ```js ```` + space also sets its language), `[ ]`/`[]`/`[x]`/`[X]` + space, alone or after `-`/`*`/`+` → task item, `[!NOTE]`/`[!TIP]`/`[!IMPORTANT]`/`[!WARNING]`/`[!CAUTION]` + space at the start of a quote line → admonition. Only fires on a plain paragraph (for a task item, also at the start of a bullet or numbered item; for an admonition, on a quote line), and only for text that was typed.

`true` enables all seven families; a config object enables a subset, where an omitted key is off:

```ts
type MarkdownShortcutsConfig = {
  heading?: boolean;
  unorderedList?: boolean;
  orderedList?: boolean;
  blockquote?: boolean;
  codeBlock?: boolean;
  taskList?: boolean;
  admonition?: boolean;
};
```

See [INPUT — Markdown Shortcuts](INPUT.md#markdown-shortcuts).

| Type                                  | Default Value | Platform |
| ------------------------------------- | ------------- | -------- |
| `boolean \| MarkdownShortcutsConfig`   | `false`       | Both     |

### `autoCapitalize`

Auto-capitalization behavior.

| Type     | Default Value  | Platform |
| -------- | -------------- | -------- |
| `string` | `'sentences'`  | Both     |

### `multiline`

Whether the input supports multiple lines.

| Type      | Default Value | Platform |
| --------- | ------------- | -------- |
| `boolean` | `true`        | Both     |

### `cursorColor`

Color of the text cursor.

| Type         | Default Value | Platform |
| ------------ | ------------- | -------- |
| `ColorValue` | -             | Both     |

### `selectionColor`

Color of the text selection highlight. On Android, use `selectionHandleColor` to color the handles.

| Type         | Default Value | Platform |
| ------------ | ------------- | -------- |
| `ColorValue` | -             | Both     |

### `selectionHandleColor`

Color of the selection handles: the drag anchors at both ends of a selection and the single handle under the caret. No-op on Android API levels below 29. On iOS the handles share a single tint with the caret and selection highlight, so use `selectionColor` there.

| Type         | Default Value | Platform |
| ------------ | ------------- | -------- |
| `ColorValue` | -             | Android  |

### `markdownStyle`

Style configuration for formatted text in the input.

| Type                 | Default Value | Platform |
| -------------------- | ------------- | -------- |
| `MarkdownTextInputStyle` | `{}`          | Both     |

On web, the [web editor](WEB_INPUT.md#styling) honors every key except `linkVariants`.

**Properties:**

- `strong.color` — text color for bold text (defaults to the input's text color).
- `em.color` — text color for italic text (defaults to the input's text color).
- `link.color` — text color for links (defaults to `#2563EB`).
- `link.underline` — whether links are underlined (defaults to `true`).
- `link.backgroundColor` — background color for links (defaults to `transparent`).
- `linkVariants` — per-URL-pattern style overrides. Each key is a regex tested against the link URL. See [Mentions — Link Variants](MENTIONS.md#link-variants-mention-styling).
- `spoiler.color` — text color for spoiler text.
- `spoiler.backgroundColor` — background color for spoiler text.
- `h1`–`h6` — per-level heading styling, each accepting `fontSize`, `fontWeight`, and `color`. Defaults match the read-only renderer (sizes `30/24/20/18/16/14`, bold).
- `list.itemSpacing` — vertical spacing (points) added above each list item (bullet, numbered and task items alike) so items read as separate rows; defaults to `0`. iOS applies it via `paragraphSpacingBefore`; Android via a `LineHeightSpan`.
- `blockquote.borderColor`, `blockquote.borderWidth` — the bar at the start of quote lines; default to `#D1D5DB` and `3`.
- `blockquote.gapWidth` — space between the bar and the text; defaults to `16`.
- `blockquote.color` — text color in quotes; defaults to `#4B5563`. Text that has its own color, like a link, keeps it.
- `blockquote.admonitions` — colors of [admonitions](INPUT.md#admonitions), keyed by type (`note`, `tip`, `important`, `warning`, `caution`). Each type accepts `color` (the bar, the icon and the title; defaults to GitHub's alert colors) and `backgroundColor` (defaults to `transparent`).
- `inlineImage.size` — width and height of the box an image is drawn in; defaults to `20`.
- `codeBlock.color`, `codeBlock.backgroundColor` — text and background color of code blocks; default to `#F3F4F6` and `#1F2937`.
- `codeBlock.borderColor`, `codeBlock.borderWidth`, `codeBlock.borderRadius` — the border of the box; default to `#374151`, `1` and `8`.
- `codeBlock.padding` — space between the box and the code; defaults to `16`.
- `codeBlock.fontFamily`, `codeBlock.fontSize` — the font of the code; default to the platform's monospaced font and `14`.
- `codeBlock.syntaxColors` — colors of the syntax tokens in a code block with a language, with the same [14 keys and defaults](CODE_HIGHLIGHT.md#usage) as in `EnrichedMarkdownText`.
- `taskList.checkedColor` — fill of a ticked checkbox; defaults to `#2196F3` on Android and `#007AFF` elsewhere.
- `taskList.borderColor` — border of an unticked checkbox; defaults to `#9E9E9E`.
- `taskList.checkmarkColor` — color of the checkmark; defaults to `#FFFFFF`.
- `taskList.checkboxSize`, `taskList.checkboxBorderRadius` — size and corner radius of the checkbox; default to 90% of the font size and `3`.
- `taskList.checkedTextColor` — text color of ticked items; defaults to the input's text color. Text that has its own color, like a link, keeps it.
- `taskList.checkedStrikethrough` — draws a line through the text of ticked items; defaults to `false`.
- `table.borderColor`, `table.borderWidth` — the lines between and around table cells; default to `#E5E7EB` and `1`.
- `table.headerBackgroundColor` — background of the header row; defaults to `#9CA3AF1F`.
- `table.headerTextColor` — text color of the header row; defaults to the input's text color. Text that has its own color, like a link, keeps it.
- `table.cellPaddingHorizontal`, `table.cellPaddingVertical` — space between a cell's border and its text; default to `12` and `8`.

### `admonitionTitles`

Header titles of [admonitions](INPUT.md#admonitions) in the input, keyed by type. It works like [`admonitionTitles`](#admonitiontitles) of `EnrichedMarkdownText`: a type left out keeps its English title, and an empty string shows the icon alone.

| Type               | Default Value                                    | Platform |
| ------------------ | ------------------------------------------------ | -------- |
| `AdmonitionTitles` | `Note`, `Tip`, `Important`, `Warning`, `Caution` | iOS, Android, macOS, Web |

### `mentionIndicators`

List of trigger strings that start a mention flow (e.g. `['@', '#']`). See [Mentions](MENTIONS.md).

| Type       | Default Value | Platform |
| ---------- | ------------- | -------- |
| `string[]` | `[]`          | Both     |

### `linkRegex`

Pattern that decides which typed text is detected as a link. Omit it to use the built-in URL detection; pass `null` to turn detection off. See [Auto-Link Detection](INPUT.md#auto-link-detection).

| Type             | Default Value       | Platform |
| ---------------- | ------------------- | -------- |
| `RegExp \| null` | built-in detection  | Both     |

### `onLinkDetected`

Fires when a new link is detected in the text, with the matched text, its URL and its character range. See [Auto-Link Detection](INPUT.md#auto-link-detection).

| Type                                                                         | Default Value | Platform |
| ---------------------------------------------------------------------------- | ------------- | -------- |
| `(event: { text: string; url: string; start: number; end: number }) => void` | -             | Both     |

### `style`

Style for the input view. Accepts `ViewStyle` and `TextStyle` properties (e.g., `fontSize`, `color`, `padding`).

| Type                    | Default Value | Platform |
| ----------------------- | ------------- | -------- |
| `ViewStyle \| TextStyle` | -             | Both     |

### Events

### `onChangeText`

Fires when the plain text content changes. Returns the text without Markdown syntax.

| Type                            | Default Value | Platform |
| ------------------------------- | ------------- | -------- |
| `(text: string) => void`       | -             | Both     |

### `onChangeMarkdown`

Fires when the Markdown representation changes. Returns the full Markdown string. Only active when the callback is provided — omitting it skips the serialization for better performance.

| Type                                | Default Value | Platform |
| ----------------------------------- | ------------- | -------- |
| `(markdown: string) => void`       | -             | Both     |

### `onChangeSelection`

Fires when the text selection changes.

| Type                                                  | Default Value | Platform |
| ----------------------------------------------------- | ------------- | -------- |
| `(selection: { start: number; end: number }) => void` | -             | Both     |

### `onChangeState`

Fires when the active style state changes. The payload provides a nested object for each style with an `isActive` property; `heading` additionally carries the cursor paragraph's `level` (1–6, read only while `isActive` is true) and `unorderedList` / `orderedList` their 0-based nesting `depth`. `admonition` carries the `type` of the admonition at the cursor. `taskList` carries `depth` too, and `checked`, whether the task item at the start of the selection is ticked. `table` carries the 0-based `row` and `column` of the cell at the start of the selection (row `0` is the header) and the `alignment` of its column.

| Type                              | Default Value | Platform |
| --------------------------------- | ------------- | -------- |
| `(state: StyleState) => void`    | -             | Both     |

**`StyleState` shape:**

```ts
interface StyleState {
  bold: { isActive: boolean };
  italic: { isActive: boolean };
  underline: { isActive: boolean };
  strikethrough: { isActive: boolean };
  spoiler: { isActive: boolean };
  // The link at the selection: the one containing the first selected
  // character, or, for a collapsed caret, the one the caret is inside or
  // right after. setLink and removeLink act on this same link. `destination`
  // is "" when there is no link, and can also be "" for a link with an empty
  // URL, so read `isActive` to tell whether there is a link.
  link: { isActive: boolean; destination: string };
  // Heading level of the cursor's paragraph (1-6) while `isActive` is true.
  // When the paragraph is not a heading, `isActive` is false and `level` is
  // 1, so read `level` only when `isActive` is true.
  heading: { isActive: boolean; level: 1 | 2 | 3 | 4 | 5 | 6 };
  // `depth` is the 0-based nesting level while `isActive` is true, and is
  // always `0` when `isActive` is false (i.e. the cursor is not in a list);
  // read `depth` only when `isActive` is true.
  unorderedList: { isActive: boolean; depth: number };
  orderedList: { isActive: boolean; depth: number };
  blockquote: { isActive: boolean };
  // `type` is the type of the admonition at the start of the selection. It
  // is 'note' when `isActive` is false. `blockquote.isActive` is false in an
  // admonition.
  admonition: {
    isActive: boolean;
    type: 'note' | 'tip' | 'important' | 'warning' | 'caution';
  };
  // `language` is the word after the opening fence of the code block at the
  // start of the selection. It is "" when there is none.
  codeBlock: { isActive: boolean; language: string };
  taskList: { isActive: boolean; depth: number; checked: boolean };
  table: {
    isActive: boolean;
    row: number;
    column: number;
    alignment: 'left' | 'center' | 'right' | 'none';
  };
}
```

### `onChangeHistoryState`

Fires when whether [`undo()`](#undo) or [`redo()`](#redo) has a step to take changes. It fires only when one of the two values flips, not on every edit, so it is cheap to drive toolbar buttons from. Web-only for now, part of the [web editor](WEB_INPUT.md): iOS and Android never call it.

| Type                                                         | Default Value | Platform |
| ------------------------------------------------------------ | ------------- | -------- |
| `(state: { canUndo: boolean; canRedo: boolean }) => void`    | -             | Web      |

### `onKeyPress`

Fires on every keystroke, before the change is applied to the input content — mirroring React Native TextInput's `onKeyPress`. `nativeEvent.key` is the pressed character, or a named key: `Backspace`, `Enter`, `Tab` (iOS additionally reports `Escape`). On Android the key reported for soft keyboard input may lag actual typing when autocomplete suggestions are involved. Paste operations do not fire the event.

| Type                                                          | Default Value | Platform |
| ------------------------------------------------------------- | ------------- | -------- |
| `(e: NativeSyntheticEvent<{ key: string }>) => void`          | -             | Both     |

**Example:**

```tsx
<EnrichedMarkdownTextInput
  onKeyPress={({ nativeEvent: { key } }) => {
    console.log('Pressed key:', key);
  }}
/>
```

### `onCaretRectChange`

Fires when the caret's pixel position changes (typing, selection change, content reflow). The rect is relative to the input's top-left corner, in density-independent pixels. The native side diffs the rect before emitting, so redundant events are suppressed.

| Type                              | Default Value | Platform |
| --------------------------------- | ------------- | -------- |
| `(rect: CaretRect) => void`      | -             | Both     |

**`CaretRect` shape:**

```ts
interface CaretRect {
  x: number;
  y: number;
  width: number;
  height: number;
}
```

All values are in density-independent pixels, relative to the input's top-left corner.

**Example:**

```tsx
<EnrichedMarkdownTextInput
  scrollEnabled={false}
  onCaretRectChange={(rect) => {
    console.log('Caret at:', rect.x, rect.y);
  }}
/>
```

### `onFocus`

Fires when the input gains focus.

| Type           | Default Value | Platform |
| -------------- | ------------- | -------- |
| `() => void`   | -             | Both     |

### `onBlur`

Fires when the input loses focus.

| Type           | Default Value | Platform |
| -------------- | ------------- | -------- |
| `() => void`   | -             | Both     |

The input participates in React Native's text-input focus tracking (`TextInput.State`), so blur also happens through the platform's standard keyboard-dismiss paths: taps outside the input inside a `ScrollView` (per its `keyboardShouldPersistTaps` setting) and `Keyboard.dismiss()`. See [Keyboard Dismissal](INPUT.md#keyboard-dismissal).

### `onPress`, `onPressIn`, `onPressOut`

Fire for taps on the input, like React Native `TextInput`. The input claims the JS touch responder, so a tap that focuses it does not also fire the `onPress` of an ancestor `Pressable`. A tap focuses the input, unless `editable` is `false`. On Android the input focuses after `onPress` runs, without changing the current selection. On iOS a tap on the padding or the `hitSlop` area also moves the caret, and a drag does not focus the input, so a scroll that starts on it leaves the keyboard dismissed. As on `TextInput`, responder props passed through `ViewProps` (`onStartShouldSetResponder`, `onResponderGrant`, and the rest) are overridden by the input's press handling.

| Type                                        | Default Value | Platform |
| ------------------------------------------- | ------------- | -------- |
| `(event: GestureResponderEvent) => unknown` | -             | Both     |

### `hitSlop`

Extends the touchable area for the press handlers above. Same as `hitSlop` on React Native `TextInput`.

| Type                   | Default Value | Platform |
| ---------------------- | ------------- | -------- |
| `ViewProps['hitSlop']` | -             | Both     |

### `rejectResponderTermination`

When `true`, a parent scroll view or pressable can't take over the touch responder while the input is being pressed. Same as React Native `TextInput`.

| Type      | Default Value | Platform |
| --------- | ------------- | -------- |
| `boolean` | `true`        | iOS      |

### `onStartMention`

Fires when a new mention flow starts. See [Mentions](MENTIONS.md#events).

| Type | Default Value | Platform |
| ---- | ------------- | -------- |
| `(event: { indicator: string }) => void` | - | Both |

### `onChangeMention`

Fires on every keystroke while a mention flow is active.

| Type | Default Value | Platform |
| ---- | ------------- | -------- |
| `(event: { indicator: string; text: string }) => void` | - | Both |

### `onEndMention`

Fires when the active mention flow ends.

| Type | Default Value | Platform |
| ---- | ------------- | -------- |
| `(event: { indicator: string }) => void` | - | Both |

### `writingDirection`

Paragraph writing direction in the input. iOS only — Android's `EditText` already resolves direction per paragraph via `TEXT_DIRECTION_FIRST_STRONG` and is unaffected by this prop.

| Type                                            | Default Value    | Platform |
| ----------------------------------------------- | ---------------- | -------- |
| `'auto' \| 'ltr' \| 'rtl' \| 'first-strong'`    | `'first-strong'` | iOS      |

- **`'first-strong'`** (default): each paragraph resolves its base direction from its first strong directional character. Neutral-only paragraphs fall back to the view's Yoga-resolved layout direction. Mirrors Android's platform behavior.
- **`'auto'`**: React Native parity. TextKit follows the app's `userInterfaceLayoutDirection`; mixed-direction paragraphs do not auto-resolve.
- **`'ltr'` / `'rtl'`**: forces the base direction on every paragraph in the input.

See [INPUT — RTL Support](INPUT.md#rtl-support) for caveats (placeholder direction, mixed-paragraph typing).

### `contextMenuItems`

Custom items to add to the text selection context menu. Items appear before the system actions (Copy, Cut, etc.). Items with `visible: false` are hidden from the menu.

> **iOS**: Requires iOS 16+. On earlier versions the prop is ignored.

| Type                 | Default Value | Platform |
| -------------------- | ------------- | -------- |
| `ContextMenuItem[]`  | -             | Both     |

**`ContextMenuItem` shape:**

```ts
interface ContextMenuItem {
  /** Label shown in the context menu. */
  text: string;
  /**
   * SF Symbol name for the icon shown next to the item label.
   * Supported on iOS and macOS. Ignored on Android.
   * Example: 'sparkles', 'translate', 'doc.text'
   */
  icon?: string;
  /** Called when the item is tapped. */
  onPress: (event: {
    /** The selected text at the time of the press. */
    text: string;
    /** Absolute character range of the selection within the full content. */
    selection: { start: number; end: number };
    /** Active formatting styles at the time of the press (see `onChangeState`). */
    styleState: StyleState;
  }) => void;
  /** When false, the item is not shown in the menu. Defaults to true. */
  visible?: boolean;
}
```

**Example:**

```tsx
<EnrichedMarkdownTextInput
  contextMenuItems={[
    {
      text: 'Summarize with AI',
      onPress: ({ text, styleState }) => {
        console.log('Selected:', text, 'Bold:', styleState.bold.isActive);
      },
    },
  ]}
/>
```

### `selectionMenuConfig`

Controls built-in items in the text selection context menu — the **Format** submenu (Bold, Italic, …) and the **Copy as Markdown** action. Each item takes an object: `{ enabled }` toggles visibility and `label` overrides the English default; `format.label` controls the submenu title itself. Custom app-provided actions are controlled separately with `contextMenuItems`.

| Type                       | Default Value                          | Platform            |
| -------------------------- | -------------------------------------- | ------------------- |
| `InputSelectionMenuConfig` | `{}` (see shape below for per-field defaults) | iOS, Android, macOS |

**`InputSelectionMenuConfig` shape:**

```ts
interface InputSelectionMenuConfig {
  /** The "Format" submenu. @default { enabled: true, label: "Format" } */
  format?: { enabled?: boolean; label?: string };
  /** "Copy as Markdown" action. @default { enabled: true, label: "Copy as Markdown" } */
  copyAsMarkdown?: { enabled?: boolean; label?: string };
}
```

**Example:**

```tsx
// Hide both the Format submenu and the Copy as Markdown action
<EnrichedMarkdownTextInput
  selectionMenuConfig={{
    format: { enabled: false },
    copyAsMarkdown: { enabled: false },
  }}
/>

// Localize the visible labels
<EnrichedMarkdownTextInput
  selectionMenuConfig={{
    format: { label: t('format') },
    copyAsMarkdown: { label: t('copyAsMarkdown') },
  }}
/>
```

See [COPY_OPTIONS.md](./COPY_OPTIONS.md#localizing-menu-labels) for details on the localization pattern.

### `formatMenuConfig`

Controls which items appear inside the Format submenu and the label for each. Only effective when `selectionMenuConfig.format` is enabled (the default). Same `{ enabled?, label? }` shape as `selectionMenuConfig` above.

| Type               | Default Value                                  | Platform            |
| ------------------ | ---------------------------------------------- | ------------------- |
| `FormatMenuConfig` | `{}` (see shape below for per-field defaults)  | iOS, Android, macOS |

**`FormatMenuConfig` shape:**

```ts
interface FormatMenuConfig {
  /** @default { enabled: true, label: "Bold" } */
  bold?: { enabled?: boolean; label?: string };
  /** @default { enabled: true, label: "Italic" } */
  italic?: { enabled?: boolean; label?: string };
  /** @default { enabled: true, label: "Underline" } */
  underline?: { enabled?: boolean; label?: string };
  /** @default { enabled: true, label: "Strikethrough" } */
  strikethrough?: { enabled?: boolean; label?: string };
  /** @default { enabled: true, label: "Spoiler" } */
  spoiler?: { enabled?: boolean; label?: string };
  /** @default { enabled: true, label: "Link" } */
  link?: { enabled?: boolean; label?: string };
}
```

**Example:**

```tsx
// Hide Spoiler and Link from the Format submenu
<EnrichedMarkdownTextInput
  formatMenuConfig={{
    spoiler: { enabled: false },
    link: { enabled: false },
  }}
/>

// Localize every item
<EnrichedMarkdownTextInput
  formatMenuConfig={{
    bold: { label: t('bold') },
    italic: { label: t('italic') },
    underline: { label: t('underline') },
    strikethrough: { label: t('strikethrough') },
    spoiler: { label: t('spoiler') },
    link: { label: t('link') },
  }}
/>
```

> System **Cut / Copy / Paste / Select All** items come from the platform (UIKit `UITextView`, Android `ActionMode`) and are already localized by the device language — they are not exposed through `selectionMenuConfig`.

### Ref Methods

All methods are called imperatively on the ref (`ref.current?.methodName()`).

### `focus()`

Focuses the input.

### `blur()`

Blurs the input.

### `setValue(markdown: string)`

Sets the input content from a Markdown string. Parses the Markdown and applies formatting.

### `getMarkdown(): Promise<string>`

Returns a Promise that resolves with the current Markdown content. The async nature is due to the native bridge — the request is sent to the native side and the result is returned via an event.

### `getCaretRect(): Promise<CaretRect>`

Returns a Promise that resolves with the current caret's pixel position relative to the input. Useful for one-off queries; for continuous tracking, prefer `onCaretRectChange`.

### `setSelection(start: number, end: number)`

Sets the text selection range.

### `toggleBold()`

Toggles bold on the current selection. When no text is selected, the style is queued and applied to the next characters typed.

### `toggleItalic()`

Toggles italic on the current selection or cursor.

### `toggleUnderline()`

Toggles underline on the current selection or cursor.

### `toggleStrikethrough()`

Toggles strikethrough on the current selection or cursor.

### `toggleSpoiler()`

Toggles spoiler on the current selection or cursor.

### `toggleHeading(level: number)`

Toggles a heading of the given level (`1`–`6`) on the cursor's paragraph. Calling it with the level already applied turns the paragraph back into regular text. Unlike the inline `toggle*` methods, this operates on the whole paragraph, not a character range.

### `toggleUnorderedList()`

Turns the cursor's paragraph(s) into bullet list items, or back into regular paragraphs if they already are. Operates on the whole paragraph. List items are single-line — each item is exactly one paragraph, and Markdown imported with multi-paragraph (loose) items keeps only each item's first line as a list item.

### `toggleOrderedList()`

Turns the cursor's paragraph(s) into numbered list items, or back into regular paragraphs if they already are. Numbering derives from an item's position among its adjacent same-depth siblings. Toggling one list type on a line carrying the other replaces it, keeping the item's nesting depth.

### `toggleBlockquote()`

Turns the cursor's paragraph(s) into quote lines, or back into regular paragraphs if they already are. Operates on the whole paragraph, and replaces a heading or list item on those lines. Quotes are one level deep.

### `toggleAdmonition(type: AdmonitionType)`

Turns the cursor's paragraph(s) into an admonition of the given type (`'note'`, `'tip'`, `'important'`, `'warning'` or `'caution'`), or back into regular paragraphs if they already are one of that type. Called with another type, it changes the type. Operates on the whole paragraph, and replaces a heading, list item or quote on those lines. Lines of the same type next to each other are saved as one admonition. See [INPUT — Admonitions](INPUT.md#admonitions).

### `toggleCodeBlock()`

Turns the cursor's paragraph(s) into code lines, or back into regular paragraphs if they already are. Operates on the whole paragraph, and replaces a heading, list item or quote on those lines. Code lines next to each other are saved as one fenced code block. Inline styles are removed from the lines. See [INPUT — Code Blocks](INPUT.md#code-blocks).

### `setCodeBlockLanguage(language: string)`

Sets the language of every code block the selection touches, for example `'ts'`. It applies to the whole block, wherever the cursor is in it. Only the first word is used, and an empty string removes the language. Outside a code block it does nothing. The language is the word after the opening fence when markdown is saved, and it decides how the code is [colored](CODE_HIGHLIGHT.md). Read the current one from `codeBlock.language` in [`onChangeState`](#onchangestate).

### `toggleTaskList()`

Turns the cursor's paragraph(s) into task list items, or back into regular paragraphs if they already are. Operates on the whole paragraph. A bullet or numbered item becomes a task item at the same depth, and a heading, quote or code line becomes a task item at depth 0. New task items are unticked. See [INPUT — Task Lists](INPUT.md#task-lists).

### `toggleTaskListItemChecked()`

Ticks or unticks the task items the selection touches. If the first of them is unticked, all of them are ticked; otherwise all are unticked. Other lines are left alone, and with no task item in the selection it does nothing. Tapping a checkbox does the same for its item. A tick is reported through [`onChangeMarkdown`](#onchangemarkdown); the plain text does not change, so `onChangeText` does not fire.

### `indentList()`

Nests the current list item one level deeper (up to a maximum depth). Called on a non-list paragraph, it starts a bullet list at depth 0. Equivalent to pressing **Tab** with a hardware keyboard.

### `outdentList()`

Lifts the current list item out one nesting level. Outdenting a depth-0 item removes the bullet, turning it back into a regular paragraph. Equivalent to **Shift+Tab**.

### `setLink(url: string)`

Updates the URL of the link at the selection if the selection lies within that link, or otherwise applies a link to the selected text. "The link at the selection" is the same one `onChangeState` reports: the link containing the first selected character, or, for a collapsed caret, the link the caret is inside or right after.

### `insertLink(text: string, url: string)`

Inserts a link with the given text and URL at the current cursor position. Useful when there is no text selection.

### `removeLink()`

Removes the link at the selection (the same link `onChangeState` reports).

### `insertImage(url: string, alt?: string)`

Inserts an image at the current cursor position, replacing the selection if there is one. The image takes one character in the input and is saved as `![alt](url)`. `alt` defaults to an empty string.

### `insertTable(rows?: number, columns?: number)`

Inserts an empty table and puts the cursor in its first cell. `rows` and `columns` default to `2` and are limited to 1–64; the first row is the header. On an empty paragraph the table takes that line, otherwise it goes below the cursor's line. Next to another table, an empty line keeps the two apart. Does nothing when the cursor is already in a table. See [INPUT — Tables](INPUT.md#tables).

### `insertTableRow()`

Adds an empty row below the cursor's row and puts the cursor in its first cell. Does nothing outside a table.

### `insertTableColumn()`

Adds an empty column to the right of the cursor's column and puts the cursor in the new cell of its row. Does nothing outside a table.

### `removeTableRow()`

Removes the cursor's row. Removing the only row removes the table and leaves an empty paragraph. Does nothing outside a table.

### `removeTableColumn()`

Removes the cursor's column from every row. Removing the only column removes the table and leaves an empty paragraph. Does nothing outside a table.

### `setTableColumnAlignment(alignment: TableColumnAlignment)`

Aligns the cursor's column. `alignment` is `'left'`, `'center'`, `'right'` or `'none'`, saved as `:--`, `:-:`, `--:` and `---`. Does nothing outside a table.

### `insertText(text: string)`

Parses the given string as Markdown and inserts it literally at the current cursor position, replacing the selection if there is one. In a code block the string is inserted as it is, without parsing. Leading and trailing newlines are preserved, so wrap block content (lists, headings) in newlines to keep it on its own lines when inserting mid-paragraph — `insertText('\n- item\n')` in the middle of `test` yields `te`, a `- item` bullet, and `st` on separate lines. Calling it with an empty string is a no-op.

### `copyToClipboard()`

Copies the input's full content to the system clipboard, matching the result of selecting all text and pressing the context menu's copy action. The selection is left unchanged, and calling it on an empty input is a no-op.

On iOS, macOS and Android the clipboard receives both plain text and the Markdown source (a private pasteboard type on Apple platforms, a vendor MIME type on Android), so pasting back into an `EnrichedMarkdownTextInput` restores the formatting; external apps receive plain text only.

### `undo()`

Steps back over the last edit: typing up to a pause or a caret move, a single Backspace run, a paste, a cut, a newline, an IME composition, or one formatting command. Text, formatting and selection all return to how they were before it. Web-only for now, part of the [web editor](WEB_INPUT.md): a no-op on iOS and Android. On web, **Cmd+Z** / **Ctrl+Z** and the browser's Edit menu do the same.

### `redo()`

Re-applies the last step `undo()` took back. Any new edit clears what is left to redo. Web-only for now, part of the [web editor](WEB_INPUT.md): a no-op on iOS and Android. On web, **Cmd+Shift+Z** / **Ctrl+Shift+Z** / **Ctrl+Y** and the browser's Edit menu do the same.

### `startMention(indicator: string)`

Programmatically triggers a mention flow by inserting the indicator character at the current cursor position. The indicator must be listed in the `mentionIndicators` prop. Useful for toolbar buttons.

### `insertMention(displayText: string, url: string)`

Replaces the active mention token with a formatted link. Only works when a mention flow is active. The mention is serialized as `[displayText](url)` in Markdown output.

### `measure(callback)`, `measureInWindow(callback)`, `measureLayout(relativeTo, onSuccess, onFail?)`

Same as the React Native host-component methods of the same names.

---

## Mentions

For full documentation on the mention system — setup, events, styling, and best practices — see [Mentions](MENTIONS.md).
