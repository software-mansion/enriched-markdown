# Web Support

`EnrichedMarkdownText` and `EnrichedMarkdownTextInput` run on web using plain React and DOM primitives. They work in any React project (Next.js, Vite, Remix, CRA, etc.).

> [!NOTE]
> The web editor (`EnrichedMarkdownTextInput`) is documented separately in [Web Editor](WEB_INPUT.md). This page covers `EnrichedMarkdownText` and the setup both share.

React Native is not required on web: the `react-native` peer dependency is optional, and the web build never imports it. The package's `exports` map sends Metro builds for iOS, Android and macOS to the native build (`react-native` condition). Everything else gets the web build and its types: Metro for web (Expo web), which asserts the `browser` condition listed first, webpack, Vite, Next.js, Node, and TypeScript with `bundler`, `node16` or `nodenext` resolution. If you set `resolver.unstable_conditionNames` in your Metro config, include `react-native`: without `react-native` or `browser`, native bundles get the web build, with no build error. No other resolver configuration, `react-native` alias or `__DEV__` define is needed. For LaTeX math with any bundler other than Metro, call `registerKaTeX(katex)` once at startup (see [LaTeX math](LATEX_MATH.md#web)).

Markdown parsing is handled by [md4c](https://github.com/mity/md4c) compiled to WebAssembly. The WASM binary is inlined as base64 inside the bundle (`SINGLE_FILE=1`), so there is no separate `.wasm` file to serve and no build step required by consumers — just import the component and it works. On a page with a Content Security Policy, `script-src` needs `'wasm-unsafe-eval'` to compile the parser and the [code highlighter](CODE_HIGHLIGHT.md#web). `'unsafe-eval'` is not needed.

The web renderer uses semantic HTML elements (`<p>`, `<h1>`–`<h6>`, `<blockquote>`, `<ul>`, `<ol>`, `<table>`, etc.) for improved accessibility.

## Supported features

Most `EnrichedMarkdownText` features are supported on web (see [Not supported on web](#not-supported-on-web) for the exceptions), including:

- Full GFM: tables (with horizontal scroll), task lists (with checkbox interaction), strikethrough, links, images (block and inline), code blocks, LaTeX math (block and inline), admonitions (`> [!NOTE]` and the other GitHub alerts)
- Videos: `<video src>` renders as a `<video>` element with the browser's controls
- Most `markdownStyle` customisation options
- Spoilers (`||text||`), concealed by drifting particles (or a solid cover with `spoilerOverlay="solid"`, under `prefers-reduced-motion`, or when the browser can't draw on a canvas) and revealed by a click or Enter/Space. Links and images inside stay inert until then. A revealed spoiler stays revealed while more Markdown streams in after it, but conceals again when its own text, or the structure of the Markdown before it, changes
- `onLinkPress`, `onLinkLongPress` (mapped to `contextmenu` event), `onImagePress`, `onTaskListItemPress`, `onCodeBlockPress`, `onLatexError`, `onCopyPress` callbacks
- Code-block header — every code block has a header bar with the language name and a copy button, with no `flavor` needed. The button starts copying the block's code as plain text and fires `onCopyPress` right away, without waiting for the clipboard write to finish. It dims while pressed and is disabled while a streamed block has no closing fence yet. Copying uses `navigator.clipboard`, which needs a secure context (HTTPS or `localhost`). Elsewhere `onCopyPress` still fires but nothing is copied. A code block replaced through `renderers` has no header
- Code-block line wrap toggle — a button next to the copy button wraps that block's long lines at the block width instead of scrolling them, and a second click goes back to scrolling. The state belongs to the block's position in the document. It survives appended markdown and a ticked task checkbox, and resets when anything else in an earlier line changes. `enableCodeBlockWrapToggle={false}` hides the toggle. Its labels default to `"Wrap lines"` and `"Disable line wrap"`, and `accessibilityLabels.codeBlock` translates them. The other `accessibilityLabels` groups are ignored on web
- `onImagePress` — makes rendered images focusable and keyboard-activatable (Enter/Space) with a button role; the browser's right-click menu is preserved
- `onCodeBlockPress` — makes fenced code blocks clickable and keyboard-activatable (Enter/Space) with a button role, receiving the block's `code` and `language`; clicking while code text is selected does not fire
- `enableTaskListItemToggle` — set to `false` to render task list checkboxes read-only (the click is fully inert: no toggle, no `onTaskListItemPress`). The checkbox keeps its normal appearance, marked `readOnly` / `aria-disabled` and pointer-inert rather than `disabled`, matching iOS and Android
- `admonitionTitles` — localized or renamed admonition header titles, as on native
- `allowTrailingMargin`, `containerStyle`, `selectable`, `selectionColor`, `md4cFlags` (`underline`, `superscript`, `subscript`, `strikethrough`, `latexMath`, `highlight`, `hardSoftBreaks`, `preserveBlankLines`, `admonitions`; `strikethrough` is accepted but has no effect, because web always parses GFM)
- `streaming` and `streamingConfig`: the unfinished end of the markdown is held back or repaired by the same C++ streaming session as on native, so half-written `**` or `||` and half-arrived tables, code blocks and images do not show as raw text. `tableMode`, `codeBlockMode`, `mediaMode` and `smooth` apply, and a block drawn by `renderers.code` gets `isComplete: false` until its closing fence arrives. New content appears with `animation` as on native, and its gradient colors take any CSS color, `var()` included. A block drawn by `renderers` appears at once
- `stream` from `createMarkdownStream()`: the view renders the text appended so far and streams until `end()`, as on native
- `onStreamingEnd`: called after the final render shows the whole text, as on native. If a new stream starts before that, it is called right away
- RTL and mixed-direction (bidi) content, resolved per block as on native — see [RTL Support](RTL.md)

### Accessibility

- Semantic HTML elements for all markdown structures
- Images: `alt` text falls back to `title`, then URL filename, then `"Image"`
- Code blocks: `aria-label` with language when available (e.g. `"Code block: python"`)
- Math (KaTeX fallback): `role="math"` and `aria-label` with the expression content
- Task list checkboxes: `aria-label` with the task text (e.g. `"Task: Buy groceries"`)
- Spoilers: a concealed spoiler is a `role="button"` named by its own text (or an image's alt text), so screen readers still read it (as on native) and announce that it can be revealed. It is reachable with Tab and keeps focus after Enter/Space reveals it. Inside a link, focus moves to the link instead, so the next Enter follows it. A click does not reveal it while text on the page is selected, so ending a drag-selection on it does not either
- Videos: `aria-label` from the alt text, then `title`, then `"Video"`

### Web props

| Prop | Description |
|---|---|
| `dir` | Web-only. Text direction (`'ltr'`, `'rtl'`, or `'auto'`). Unset or `'auto'` resolves each block from its content; `'ltr'` / `'rtl'` force the whole document. |
| `testID` | Standard React Native prop; on web it is applied to the root container as `data-testid`. |

All of these are part of the exported `EnrichedMarkdownTextProps` type for web.

## Ignored props (native-only)

These props belong to the iOS/Android API and have no effect on web. Because a
cross-platform project is usually type-checked against the native prop interface,
the same JSX compiles for web; these props are stripped before the root element
is rendered, so they never reach the DOM or trigger React "unknown prop"
warnings.

| Prop | Reason |
|---|---|
| `flavor` | The web renderer always uses full GFM capabilities. On native, `flavor` controls whether a single `TextView` (CommonMark) or container-based renderer (GitHub) is used; the DOM has no such constraint. |
| `enableLinkPreview` | iOS-only feature (native link preview on long press). |
| `allowFontScaling` / `maxFontSizeMultiplier` | React Native text scaling props. Browsers handle font scaling natively via OS accessibility settings. |
| `streamingAnimation` | Deprecated name of `streaming`, kept only on native. Use `streaming`, which works on web. |
| `numberOfLines` / `ellipsizeMode` | Native text truncation. Not yet implemented on web. |
| `contextMenuItems` | Not supported - browsers don't allow extending the native context menu. |
| `selectionMenuConfig` | Not supported - native-only built-in selection menu actions. |
| `selectionHandleColor` | Android-only - desktop browsers don't render selection handles. |
| `linkContextMenuItems` | Native-only - link long-press menus (iOS 17+). |
| `imageRequestHeaders` | Not supported - browsers don't allow custom headers on `<img>` requests. |
| `textBreakStrategy` / `lineBreakStrategyIOS` / `writingDirection` | Native line-breaking and paragraph-direction controls. Use `dir` for web text direction. |
| `enableBlockContextMenu` | Native-only long-press copy popup on block views. |

The stripping covers this library's own props only. Generic React Native
`ViewProps` that the native interface inherits - `accessibilityLabel`,
`onLayout`, `pointerEvents`, `hitSlop`, `nativeID` and friends - are still
forwarded to the root element and will produce React "unknown prop" warnings on
web. Use the DOM equivalents (`aria-label`, `id`, CSS) instead. `testID` is the
exception: it is mapped to `data-testid`.

## Not supported on web

- Editor features — see [Web Editor](WEB_INPUT.md#not-supported-on-web) for what `EnrichedMarkdownTextInput` does not support on web.
- Configurable link `target` — all links open in a new tab (`target="_blank"`). Use `onLinkPress` for custom navigation.
- Link pills — plain copy copies the pill's visible label rather than the original link text; a rich-text paste keeps the link to the original URL. A tinted pill icon is drawn as a CSS mask, so its source must be same-origin, a `data:` URI or served with CORS headers; otherwise the pill shows no icon.
- Inline link icons — `linkVariants[pattern].inlineIcon` is ignored; such links render without the icon.
