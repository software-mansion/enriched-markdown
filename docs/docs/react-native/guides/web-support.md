---
sidebar_label: Web support
sidebar_position: 3
---

import Tabs from '@theme/Tabs';
import TabItem from '@theme/TabItem';

# Web support

`EnrichedMarkdownText` runs on web as plain React and DOM primitives - the
renderer emits semantic HTML elements (`<p>`, `<h1>`-`<h6>`, `<blockquote>`,
`<ul>`, `<ol>`, `<table>`, etc.) styled with CSS. That keeps the output
accessible and lets browser features (text selection, the native context menu,
OS font scaling) work on their own.

Markdown parsing is handled by [md4c](https://github.com/mity/md4c) compiled to
WebAssembly. The WASM binary is inlined inside the JavaScript bundle
(`SINGLE_FILE=1`), so there is no separate `.wasm` asset to host or configure
and no build step is required by consumers.

:::note
This page covers `EnrichedMarkdownText` (the renderer) and the setup it shares
with the editor. `EnrichedMarkdownTextInput` also runs on web, as an
editor with a smaller feature set - see
[Web editor](/react-native/guides/web-editor). The
[Feature support](/introduction/supported-features) overview has the full
matrix.
:::

## Setup

### Install the library

<Tabs groupId="package-managers">
  <TabItem value="npm" label="npm">

```bash
npm install react-native-enriched-markdown
```

  </TabItem>
  <TabItem value="yarn" label="yarn">

```bash
yarn add react-native-enriched-markdown
```

  </TabItem>
  <TabItem value="pnpm" label="pnpm">

```bash
pnpm add react-native-enriched-markdown
```

  </TabItem>
</Tabs>

The same install-time caveats apply as on native - notably that pnpm skips the
package's `postinstall` unless you allow it. See
[Installation](/react-native/basics/installation#install-the-package).

React Native is **not** required on web. The package's web build is plain
React and DOM, so it installs into any React project (Vite, webpack, Next.js,
Remix, ...) as well as into an Expo or React Native app that also targets web.
The `react-native` peer dependency is optional; a web-only project needs only
`react` and the `react-dom` it already renders with.

On a web-only install, the package's `postinstall` sees no `react-native` and
skips downloading its native assets (tree-sitter grammars and RaTeX). It looks
for `react-native` in the project you install from and, in a monorepo, in every
workspace member, and downloads whenever it is unsure. If your iOS or Android
build ever lacks code highlighting or math after a web-first install, run the
download once with `--force`, from the folder you install in:

```bash
INIT_CWD="$PWD" node node_modules/react-native-enriched-markdown/postinstall.mjs --force
```

See [Web-only installs](/react-native/guides/native-assets#web-only-installs)
for how the check works and what `--force` does and doesn't override.

### Set up a web target

The package's `exports` map picks the build for you: Metro builds for iOS,
Android and macOS get the native build through the `react-native` condition,
and everything else - Metro for web (it asserts the `browser` condition, which
is listed first), other bundlers and Node - gets the web build. Follow the path
that matches your project.

:::note Custom Metro conditions
If you set `resolver.unstable_conditionNames` in your Metro config, include
`react-native`. Without `react-native` or `browser`, as in
`['require', 'import']`, iOS and Android bundles get the web build, with no
build error. If the list includes `browser`, Metro still picks the native build
on iOS, Android and macOS, whatever the order.
:::

:::note TypeScript
TypeScript picks the web types with `moduleResolution` set to `"bundler"` (the
default in Vite and Next.js projects), `"node16"` or `"nodenext"`. The legacy
`"node"` resolution ignores the `exports` map and reads the native types, which
need `react-native` installed.
:::

#### Plain React (Vite, webpack, Next.js, ...)

No bundler configuration is needed. Import the components and render them:

```tsx
import { EnrichedMarkdownText } from 'react-native-enriched-markdown';
```

There is no `__DEV__` define, `react-native` alias or `.web` extension rule to
add, and the WebAssembly parser is inlined in the JavaScript. Vite and webpack 5
are tested this way. For LaTeX math, see [Math (KaTeX)](#math-katex) -
strict-ESM bundlers need one line.

The components use React hooks and the browser DOM, and render nothing on the
server. In a framework with Server Components, such as the Next.js App Router,
render them from a Client Component (a module starting with `'use client'`), and
call `registerKaTeX` there too.

#### Expo

Expo ships web support through Metro. Add the web dependencies and start the web
server:

```bash
npx expo install react-dom react-native-web @expo/metro-runtime
npx expo start --web
```

Metro resolves the web build through the `browser` condition with no extra
configuration.

[Exact](https://github.com/expo/exact) is a different Expo product, not
React Native. To use the web build there, see
[Using Enriched Markdown in Exact](/integrations/exact).

#### Bare React Native with react-native-web

Your bundler needs the usual react-native-web setup for your own app code (for
example webpack's `alias: { 'react-native$': 'react-native-web' }`). This
library needs nothing on top of it: its web build does not import
`react-native`.

### Parser (WASM)

The inlined WebAssembly parser described above decodes and compiles once, on the
first render. There is nothing to configure.

On a page with a Content Security Policy, `script-src` needs
`'wasm-unsafe-eval'` to compile the parser and the
[code highlighter](#code-highlighting-wasm). `'unsafe-eval'` is not needed.

### Code highlighting (WASM)

Code blocks are syntax-highlighted by the native highlighter compiled to
WebAssembly. The highlighter and each language's grammar are separate chunks,
loaded the first time a block needs them - see
[Code-block highlighting](/rich-text-formatting/code-highlighting#web). That
relies on your bundler splitting dynamic `import()` into chunks, which Vite,
webpack, Rollup, Metro and esbuild with `--splitting` do with no configuration.
To load no highlighter, or only some grammars, call
[`configureCodeHighlight`](/rich-text-formatting/code-highlighting#web) once at
startup.

The chunks are imported as `react-native-enriched-markdown/web-highlight/<name>.js`.
If your bundler aliases the package name to a file, alias only the exact name
(`'react-native-enriched-markdown$'` in webpack) so these imports still resolve.

The grammar chunks are larger than bundlers expect of a JavaScript chunk, so
Vite, for one, warns about chunks over 500 kB when it builds your app. The
warning is harmless - the chunks are only downloaded when used - and
`build.chunkSizeWarningLimit` silences it.

### Math (KaTeX)

LaTeX math (`md4cFlags.latexMath`, on by default) renders with
[KaTeX](https://katex.org/) in **MathML output mode**, which browsers render
natively. KaTeX is an **optional** peer dependency. Install it to enable web
math:

<Tabs groupId="package-managers">
  <TabItem value="npm" label="npm">

```bash
npm install katex
```

  </TabItem>
  <TabItem value="yarn" label="yarn">

```bash
yarn add katex
```

  </TabItem>
  <TabItem value="pnpm" label="pnpm">

```bash
pnpm add katex
```

  </TabItem>
</Tabs>

Then hand it to the library once - ideally in your app's
entry file:

```tsx
import katex from 'katex';
import 'katex/dist/katex.min.css';
import { registerKaTeX } from 'react-native-enriched-markdown';

registerKaTeX(katex);
```

Components already on screen re-render with it, so registering late (for
example after loading KaTeX lazily) also works.

Call `registerKaTeX` with every web bundler except Metro. The library can only
look up an optional package with `require`, which bundlers handle unevenly: in
our tests webpack 5 and Vite 7's production build show the raw source, while
Vite 7's dev server and Vite 8 happen to find `katex` - so an app can render
math in development and lose it in production. Under Metro (Expo web) an
installed `katex` is found reliably, so the call is optional there. It is a
no-op on iOS and Android, which render math with RaTeX, so shared code can call
it unconditionally. In development, the library warns once when it meets math
with no KaTeX available.

If `katex` is not installed, the library skips math rendering and falls back to
the raw `$...$` / `$$...$$` source text - everything else keeps working. Setting
`md4cFlags={{ latexMath: false }}` stops math parsing altogether, so KaTeX is
never loaded.

:::note
MathML is supported natively in Chrome 109+, Firefox, and Safari; older browsers
show the raw LaTeX source as a text fallback. Importing
`katex/dist/katex.min.css` once in your web entry is **recommended** rather than
strictly required: KaTeX's stylesheet sets the font and metrics on the `.katex`
wrapper that it emits even in MathML mode, so without it equations render with
the wrong font and spacing.
:::

See [LaTeX math](/rich-text-formatting/latex-math) for the authoring syntax and
the `markdownStyle.math` / `inlineMath` options.

### Render

Import and use `EnrichedMarkdownText` as on native - the bundler serves the web
build automatically:

```tsx
import { EnrichedMarkdownText } from 'react-native-enriched-markdown';

export default function App() {
  return (
    <EnrichedMarkdownText
      markdown={'# Hello web\n\nRendered as **native** HTML.'}
    />
  );
}
```

:::caution
`containerStyle` is typed as React's `CSSProperties` here and is spread straight
onto the root `<div>`, so React Native shorthands do not apply - write
`paddingLeft`/`paddingRight` rather than `paddingHorizontal`, and
`fontWeight: 'bold'` rather than `fontWeight: 700`. The web props type also
`Omit`s `style` entirely, so `containerStyle` is the only way to style the
container.

The web build does **not** implement React Native `View` props either. Its props
type is `HTMLAttributes<HTMLDivElement>` plus `testID`, and anything it does not
recognize is spread onto the root `<div>`, so generic `ViewProps` such as
`pointerEvents` or `hitSlop` leak into the DOM and produce React unknown-prop
warnings. Use `id`, `aria-*` and CSS instead.
:::

:::note
Words longer than the line, such as URLs, wrap by default through
`overflow-wrap: break-word`. In a flex item that keeps the default
`min-width: auto`, a long word still widens the item instead, so set
`min-width: 0` on that item. Passing `overflowWrap: 'anywhere'` through
`containerStyle` also fixes it, but short words can then break mid-word when the
layout gets tight.
:::

:::note
The WASM parser loads once per page, starting when the package is imported. An
instance mounted before that load finishes renders nothing until it does. From
then on, every render shows the markdown it was given in the same commit.
Nothing is emitted during server-side rendering - wrap the component in a
client-only boundary if your framework pre-renders. (Style injection itself is
SSR-safe.)
:::

If parsing fails, the component does not crash: it renders the raw `markdown`
string in a `<pre style="white-space: pre-wrap">` and logs the error in
development.

## Supported features

All core `EnrichedMarkdownText` features are supported on web, including:

- Full GFM: tables (with horizontal scroll), task lists (with checkbox interaction), strikethrough, links, images (block and inline), code blocks, LaTeX math (block and inline)
- [Videos](/react-native/api-reference/element-structure#videos) - a block-level `<video src="url" />` tag renders as the browser's own `<video>` element with `controls`, `playsInline` and `preload="metadata"`. All five [`markdownStyle.video`](/react-native/api-reference/style-properties#video-specific) keys apply. Neither `flavor` nor the native `enableVideo` build flag exists here, so the player is always on
- Most `markdownStyle` options - see [Ignored style keys](#ignored-style-keys) for the exceptions
- Spoilers (`||text||`) - concealed under drifting particles in `spoiler.color`, tuned by `spoiler.particles`, as on native (`spoilerOverlay="solid"` draws a box with `spoiler.solid.borderRadius` corners instead), and revealed by a click or by Enter/Space. The particles fly apart and the text fades in over 450 ms. Particles off screen are not animated. While the reader prefers reduced motion, or when the browser can't draw on a canvas, a spoiler gets the solid cover instead, and under reduced motion it shows its text at once. As on native, a link or pressable image inside a concealed spoiler does nothing until the spoiler is revealed. A concealed spoiler inside a link reveals instead of following the link: a click on it, or Enter on a link whose whole label is concealed, reveals it first, and a right-click on it does not fire `onLinkLongPress`. A revealed spoiler stays revealed while more Markdown streams in after it (native conceals on any new `markdown`), but conceals again when its own text changes or when the Markdown before it changes structure, for example when a closing `**` wraps it in bold.
- `onLinkPress`, `onLinkLongPress` (mapped to the `contextmenu` event), `onImagePress`, `onTaskListItemPress`, `onCodeBlockPress`, `onLatexError` and `onCopyPress`
- Modified link clicks - a Cmd/Ctrl/Shift/Alt-click on a relative link or an `http`, `https`, `mailto`, `tel` or `sms` link is left to the browser (new tab, new window) and does not fire `onLinkPress`. Links with other schemes, such as custom mentions, still fire `onLinkPress`
- `onCodeBlockPress` - makes fenced code blocks clickable and keyboard-activatable (Enter/Space) with a button role; it does not fire while code text is selected
- Code-block header - every code block has a header bar with the language name and a copy button. There is no `flavor` to set. The button starts copying the block's code as plain text and fires [`onCopyPress`](/react-native/api-reference/enriched-markdown-text#oncopypress) right away, without waiting for the clipboard write to finish. It dims while pressed, and it is disabled while a block that is still streaming in has no closing fence. Copying goes through `navigator.clipboard`, which needs a secure context (HTTPS or `localhost`): elsewhere `onCopyPress` still fires but nothing reaches the clipboard. A code block replaced through `renderers` has no header
- Code-block line wrap toggle - a button next to the copy button wraps that block's long lines at the block width instead of scrolling them, and a second click goes back to scrolling. The state belongs to the block's position in the document. It survives appended Markdown and a ticked task checkbox, and resets when anything else in an earlier line changes. [`enableCodeBlockWrapToggle={false}`](/react-native/api-reference/enriched-markdown-text#enablecodeblockwraptoggle) hides the toggle. Its labels default to `"Wrap lines"` and `"Disable line wrap"`, and [`accessibilityLabels.codeBlock`](/react-native/api-reference/enriched-markdown-text#accessibilitylabels) translates them
- `onImagePress` - makes rendered images focusable and keyboard-activatable (Enter/Space) with a button role; the browser's right-click menu is preserved
- [`renderers`](/react-native/guides/custom-block-renderers) - React replacements for standalone images, standalone links, `<video>` blocks and code blocks, with the same block ids and placements as native; the element replaces the block in the DOM and keeps its spacing
- `resolveImageSource` - swaps the `src` of every image occurrence, synchronously or from a promise; headers are dropped because `<img>` requests cannot carry them, and a pending or failed resolution renders the image without a source
- `enableTaskListItemToggle` - set to `false` to render task list checkboxes read-only (the click is fully inert: no toggle, no `onTaskListItemPress`). The checkbox keeps its normal appearance, marked `readOnly` / `aria-disabled` and made pointer-inert rather than `disabled`, matching iOS and Android
- `allowTrailingMargin`, `containerStyle`, `selectable`, `selectionColor`, `md4cFlags` (`underline`, `superscript`, `subscript`, `strikethrough`, `latexMath`, `highlight`, `hardSoftBreaks`, `preserveBlankLines`, `admonitions`; `strikethrough` is accepted but has no effect, because web always parses GFM)
- [`streaming`](/react-native/api-reference/enriched-markdown-text#streaming) and [`streamingConfig`](/react-native/api-reference/enriched-markdown-text#streamingconfig) - the unfinished end of the Markdown is held back or repaired by the same C++ streaming session as on native, so half-written `**`, `||` or `==` and half-arrived tables, code blocks and images do not show as raw text. `tableMode`, `codeBlockMode` and `mediaMode` apply, and a block drawn by `renderers.code` gets `isComplete: false` until its closing fence arrives. New content appears with `animation` as on native, and its gradient colors take any CSS color, `var()` included. A block drawn by `renderers` appears at once. `smooth` is ignored, and `onStreamingEnd` does not fire
- `stream` from `createMarkdownStream()`: the view renders the text appended so far and streams until `end()`, as on native
- GitHub admonitions (`> [!NOTE]`) - rendered as callouts with the same icon set, `blockquote.admonitions` palette and `admonitionTitles` as native. There is no `flavor` prop on web, so they are always on unless `md4cFlags={{ admonitions: false }}`
- [RTL and mixed-direction (bidi) content](/user-experience/rtl), resolved per block as on native
- Arbitrary DOM attributes, which pass through to the root `<div>`

### Ignored style keys

Most of `markdownStyle` applies, but these keys are accepted and ignored:

| Key | Why |
| --- | --- |
| `linkVariants[pattern].inlineIcon` | [Inline link icons](/react-native/guides/link-pills#inline-icons) are native-only; such links render without the icon |

### Accessibility

- Semantic HTML elements for all Markdown structures. Two near-misses worth knowing: admonitions are a `<div>` rather than an `<aside>`, and a paragraph inside a list item renders as a `<span>`.
- Images: `alt` text falls back to `title`, then URL filename, then `"Image"`
- Code blocks: `aria-label` with language when available (e.g. `"Code block: python"`). The header's copy button is a `<button>` labeled `"Copy"`
- Math: `role="math"` and `aria-label` with the expression source, on both the KaTeX MathML output and the plain-text fallback
- Task list checkboxes: `aria-label` with the task text (e.g. `"Task: Buy groceries"`)
- Spoilers: a concealed spoiler is a `role="button"` named by its own text (or an image's alt text), so screen readers still read it (as on native) and announce that it can be revealed. It is reachable with Tab and keeps focus after Enter/Space reveals it. Inside a link, focus moves to the link instead, so the next Enter follows it. A click does not reveal it while text on the page is selected, so ending a drag-selection on it does not either
- Videos: `aria-label` from the tag's text content, falling back to `title`, then `"Video"`

:::caution
Every one of those strings is **hard-coded English** on web.
[`accessibilityLabels`](/react-native/api-reference/enriched-markdown-text#accessibilitylabels) - the prop that localizes them on native - only translates the code-block wrap toggle here.
There is no way to translate the rest today, which is a hard limit for non-English
apps. Setting `onCodeBlockPress` or `onImagePress` also puts `role="button"` on
the `<pre>` / `<img>`, which replaces their code and image semantics.
:::

### Web-only props

| Prop     | Description                                                                                                                                               |
| -------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `dir`    | Text direction (`'ltr'`, `'rtl'`, or `'auto'`). Unset or `'auto'` resolves each block from its content; `'ltr'` / `'rtl'` force the whole document. |
| `testID` | Rendered as `data-testid`, so DOM testing libraries can query it.                                                                                         |

The web entry point exports its own `EnrichedMarkdownTextProps` type. It drops
the native-only props and `style`, and adds the ones above. Note that `dir` is
declared on **both** the native and the web props type - deliberately, so a
project typed against the native interface can pass it without switching types.
It is a no-op on native.

## Ignored props (native-only)

These props are recognized and **stripped** before anything reaches the DOM, so
passing them is harmless but has no effect. The list is derived from the type, so
it is exactly the native-only surface:

| Prop                                         | Reason                                                                                                                                                                                                  |
| -------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `flavor`                                     | The web renderer always uses full GFM capabilities. On native, `flavor` controls whether a single text view (CommonMark) or a container-based renderer (GitHub) is used; the DOM has no such constraint. |
| `enableLinkPreview`                          | iOS-only feature (native link preview on long press).                                                                                                                                                   |
| `enableBlockContextMenu`                     | The long-press block menu is a native interaction.                                                                                                                                                      |
| `allowFontScaling` / `maxFontSizeMultiplier` | React Native text scaling props. Browsers handle font scaling through zoom and OS accessibility settings instead.                                                                                       |
| `streamingAnimation`                         | Deprecated name of `streaming`, kept only on native. Use `streaming`, which works on web.                                                                                                               |
| `contextMenuItems`                           | Not supported - browsers don't allow extending the native context menu.                                                                                                                                 |
| `linkContextMenuItems`                       | iOS 17+ [link menus](/react-native/guides/link-menus). On web a link long press is the `contextmenu` event, delivered to `onLinkLongPress`.                                                                  |
| `selectionMenuConfig`                        | Not supported - native-only built-in selection menu actions.                                                                                                                                            |
| `onStreamingEnd`                             | Not yet implemented on web.                                                                                                                                                                             |
| `imageRequestHeaders`                        | Browsers do not allow custom headers on `<img>` requests.                                                                                                                                               |
| `selectionHandleColor`                       | Android-only - desktop browsers don't render selection handles.                                                                                                                                         |
| `textBreakStrategy`                          | Android-only line-breaking control.                                                                                                                                                                     |
| `lineBreakStrategyIOS`                       | iOS-only line-breaking control.                                                                                                                                                                         |
| `writingDirection`                           | Native per-paragraph direction resolution. Use [`dir`](#web-only-props) on web.                                                                                                                         |
| `numberOfLines` / `ellipsizeMode`            | The web build does not clamp.                                                                                                                                                                           |

:::caution
Only the library's **own** props are stripped. Generic React Native `ViewProps`
are not, so they are forwarded to the root `<div>` and React will warn about
unknown DOM attributes. Use `id`, `aria-label` and CSS rather than `nativeID`,
`accessibilityLabel` and `style`.
:::

## Not supported on web

- Editor features - `EnrichedMarkdownTextInput` runs on web but covers less than on native. See [Web editor](/react-native/guides/web-editor#not-supported-on-web).
- Code-block menu - code blocks have the header bar, the copy button and the line wrap toggle, but the long-press **Copy** / **Copy as Markdown** menu is native-only
- Configurable link `target` - all links open in a new tab (`target="_blank" rel="noopener noreferrer"`). Use `onLinkPress` for custom navigation.
- [Link pills](/react-native/guides/link-pills) - plain-text copy copies the pill's visible label rather than the original link text; a rich-text paste keeps the link to the original URL. A tinted pill icon (`iconTintColor`) is drawn as a CSS mask, so its source must be same-origin, a `data:` URI or served with CORS headers; otherwise the pill shows no icon. Untinted icons have no such requirement.
- Line clamping - `numberOfLines` and `ellipsizeMode` are native-only and are not part of the web props type
- Clipboard integration - apart from the code-block copy button, the web build never writes to the clipboard, so none of the other [copy options](/user-experience/copy-options) apply
