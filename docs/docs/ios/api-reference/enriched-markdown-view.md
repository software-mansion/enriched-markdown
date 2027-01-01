---
sidebar_label: EnrichedMarkdownView
sidebar_position: 2
---

# EnrichedMarkdownView

<ComingSoonBadge>Coming in the next release</ComingSoonBadge>

:::note
`EnrichedMarkdownView` is not in a release yet: it is not in 0.4.0, which [Installation](/ios/basics/installation) pins. Until the next release, use [`EnrichedMarkdownText` in a hosting controller](/ios/guides/uikit-interop#hosting).
:::

`EnrichedMarkdownView` is the UIKit view of the package: a `UIView` on the same renderer as [`EnrichedMarkdownText`](/ios/api-reference/enriched-markdown-text), with the same features - links, task toggles, spoilers, the selection menu, VoiceOver - configured through properties instead of view modifiers.

```swift
@MainActor
public final class EnrichedMarkdownView: UIView {
  public override init(frame: CGRect)
  public convenience init(markdown: String, options: MarkdownParsingOptions = .commonMark)
  public required init?(coder: NSCoder)
}
```

It sizes itself: its `intrinsicContentSize` is the document's height at the view's width, so pinned edges, stack views, and self-sizing table and collection view cells work with no height constraint and no host code. Properties can be set in any order, before or after the view is in a window, and several changes in one run loop turn cost one render.

```swift
import EnrichedMarkdown
import UIKit

let markdownView = EnrichedMarkdownView(markdown: "# Hello\n\nA paragraph with **bold** and a [link](https://swmansion.com).")
markdownView.theme = appTheme
markdownView.onLinkPress = { url in
  route(url)
}
```

:::note
A **short** document - up to a few hundred bytes of Markdown - renders on the main thread when the view is first measured, so the first layout pass already has its height. So does a document of up to about 2 KB (640 bytes with LaTeX on) measured while the view is **empty**, as in a new or reused cell, so a table sizes every row in its first pass. A longer one renders off the main thread: until it lands the view keeps its last height (0 the first time), then it invalidates its size and calls [`onContentSizeChange`](#oncontentsizechange). A superseded render is discarded rather than shown late.
:::

For a walkthrough - Auto Layout, cells, the SwiftUI-to-UIKit mapping, and how this view differs from `EnrichedMarkdownText` - see [UIKit interop](/ios/guides/uikit-interop#enriched-markdown-view).

The event properties (`onLinkPress`, `onTaskListItemToggle` and the rest) hold their closures strongly, so capture the object that owns the view weakly (`[weak self]`), or the closure keeps it alive.

## Content

### `markdown` {#markdown}

The Markdown source to render. Setting it:

- to **blank** text (empty or whitespace only) clears the view at once and drops any render in progress;
- to the current [`renderedMarkdown`](#renderedmarkdown) does **nothing** - no render, and task toggles and revealed spoilers stay;
- to **anything else** starts a new document: toggles and revealed spoilers are forgotten, and the old text stays on screen until the new render replaces it. Taps on the old text's tasks and spoilers are ignored meanwhile.

The getter returns the text that started the current document, not the value last set: after you set `renderedMarkdown` back, `markdown` still returns the original. See [Content](/ios/guides/uikit-interop#content) for why, and for what it means for a bridge.

<PropInfo type="String" default='""' />

```swift
markdownView.markdown = article.body
```

In a cell, start every row from a clean view:

```swift
override func prepareForReuse() {
  super.prepareForReuse()
  markdownView.markdown = ""
}
```

### `parsingOptions` {#parsingoptions}

Toggles for the parser's extensions - underline, superscript and subscript, highlight, admonitions, and the rest. The same struct as `EnrichedMarkdownText`'s [`options`](/ios/api-reference/enriched-markdown-text#options), where each field is described.

<PropInfo type="MarkdownParsingOptions" default=".commonMark" />

```swift
markdownView.parsingOptions = MarkdownParsingOptions(underline: true, admonitions: true)
```

### `renderedMarkdown` {#renderedmarkdown}

`markdown` with the reader's task toggles applied since, updated as a checkbox is tapped and before [`onTaskListItemToggle`](#ontasklistitemtoggle) runs. Read-only. Setting it back as `markdown` does nothing, so a host can save it and send it back on its next update without a re-render.

<PropInfo type="String" default='""' />

```swift
markdownView.onTaskListItemToggle = { [weak self] _ in
  guard let self else { return }
  store.save(noteID, markdown: markdownView.renderedMarkdown)
}
```

## Links

### `onLinkPress` {#onlinkpress}

Called with the `URL` when the reader taps a link, including a link inside a table and a link activated with VoiceOver. With `nil` the system opens the link.

Taps only: a long press goes to [`onLinkLongPress`](#onlinklongpress).

<PropInfo type="((URL) -> Void)?" default="nil" />

```swift
markdownView.onLinkPress = { [weak self] url in
  if url.host == "myapp.example" {
    self?.navigate(to: url)
  } else {
    UIApplication.shared.open(url)
  }
}
```

Once set, the handler gets **every** link: there is no "hand it back to the system" result, so open the links you do not route yourself, as above.

### `onLinkLongPress` {#onlinklongpress}

Called with the `URL` when the reader long-presses a link, **replacing** the system link preview and menu. With `nil` the system menu appears.

<PropInfo type="((URL) -> Void)?" default="nil" />

```swift
markdownView.onLinkLongPress = { [weak self] url in
  self?.presentShareSheet(for: url)
}
```

## Task lists

### `onTaskListItemToggle` {#ontasklistitemtoggle}

Called after a tap on a task list checkbox toggles the item, with its index, new state, and text - the same [`TaskListItemToggle`](/ios/api-reference/enriched-markdown-text#ontasklistitemtoggle) as the SwiftUI view. Not called when [`isTaskListItemToggleEnabled`](#istasklistitemtoggleenabled) is `false`.

The toggle is kept in [`renderedMarkdown`](#renderedmarkdown), and it survives theme and trait changes. Your own copy of the text is not touched: save the change from the handler if it has to survive a new document.

<PropInfo type="((TaskListItemToggle) -> Void)?" default="nil" />

```swift
markdownView.onTaskListItemToggle = { [weak self] item in
  self?.store.setDone(item.index, item.isChecked)
}
```

### `isTaskListItemToggleEnabled` {#istasklistitemtoggleenabled}

Whether tapping a task list checkbox toggles it. With `false`, checkbox taps are inert: no visual toggle and no `onTaskListItemToggle`. Selection and links are unaffected.

<PropInfo type="Bool" default="true" />

```swift
markdownView.isTaskListItemToggleEnabled = false   // a read-only checklist
```

## Selection and copying

### `isSelectable` {#isselectable}

Whether the reader can select and copy text. Links stay tappable either way. A selection can run across the whole document, but not into another view.

<PropInfo type="Bool" default="true" />

### `selectionColor` {#selectioncolor}

Tints the selection highlight and its handles. With `nil` the selection inherits the view's `tintColor` - so setting `tintColor` colours the selection too, along with the theme's `.tint` colours. Link colours come from the theme, never from this.

<PropInfo type="UIColor?" default="nil" />

```swift
markdownView.selectionColor = .systemOrange
```

### `selectionMenu` {#selectionmenu}

Configures the two items the package adds to the selection edit menu: Copy as Markdown and Copy Image URL. The same [`MarkdownSelectionMenu`](/ios/api-reference/enriched-markdown-text#markdownselectionmenu) as the SwiftUI view, where both items and what the system Copy writes are described.

<PropInfo type="MarkdownSelectionMenu" default="MarkdownSelectionMenu()" />

```swift
markdownView.selectionMenu = MarkdownSelectionMenu(copyImageURL: false, copyAsMarkdownLabel: "Als Markdown kopieren")
```

## Spoilers

### `spoilerOverlay` {#spoileroverlay}

Chooses how `||spoiler||` text is concealed until it is tapped: the built-in particles or solid box, or an overlay of your own. See [`.markdownSpoilerOverlay`](/ios/api-reference/enriched-markdown-text#markdownspoileroverlay) for the providers and [custom overlays](/ios/api-reference/enriched-markdown-text#custom-spoiler-overlays) for writing one.

A revealed spoiler stays revealed across theme and trait changes, and across setting [`renderedMarkdown`](#renderedmarkdown) back; a new document conceals them all again.

<PropInfo type="any SpoilerOverlayProvider" default="ParticleSpoilerOverlayProvider()" />

```swift
markdownView.spoilerOverlay = .solid
markdownView.spoilerOverlay = .particles(density: 12, speed: 30)
```

## Code blocks

### `codeBlockLayout` {#codeblocklayout}

Lays fenced code blocks out as wrapping text, or as scrollable panels with a language header and a copy button. See [`.markdownCodeBlockLayout`](/ios/api-reference/enriched-markdown-text#markdowncodeblocklayout).

<PropInfo type="MarkdownCodeBlockLayout" default=".wrapping" />

```swift
markdownView.codeBlockLayout = .scrollable
```

### `onCodeBlockCopy` {#oncodeblockcopy}

Called after a code block's code is copied: by a panel's copy button, its long-press **Copy**, or the VoiceOver "Copy code" action. Not called for Copy as Markdown. Receives a [`CodeBlockCopy`](/ios/api-reference/enriched-markdown-text#oncodeblockcopy).

<PropInfo type="((CodeBlockCopy) -> Void)?" default="nil" />

```swift
markdownView.onCodeBlockCopy = { copy in
  print("Copied \(copy.code.count) characters of \(copy.language ?? "plain") code")
}
```

## Images

### `imageRequestHeaders` {#imagerequestheaders}

HTTP headers attached to every **remote** image request the document makes. They take part in the cache key - see [Images and caching](/ios/guides/image-caching).

<PropInfo type="[String: String]" default="[:]" />

```swift
markdownView.imageRequestHeaders = ["Authorization": "Bearer \(token)"]
```

## Layout

### Sizing {#sizing}

The view is measured the UIKit way, with nothing to configure:

- **`intrinsicContentSize`** has no intrinsic width and the document's height at the view's width. Before its first layout - a cell's first sizing pass - it measures at the nearest sized ancestor's width.
- **`sizeThatFits(_:)`** returns the height for the proposed width. A zero or unbounded width (`.greatestFiniteMagnitude`) counts as no width: the view measures at its own width, else the nearest sized ancestor's, else the last width passed to `sizeThatFits(_:)`, and with none of those, at the text's natural width.
- **An empty view** measures 0, not one empty line.
- **A view with no width** - none of its own, no sized ancestor, no width passed to `sizeThatFits(_:)` - has no intrinsic height, so `systemLayoutSizeFitting(_:)` on a detached view returns 0. Measure such a view with `sizeThatFits(_:)` at the target width.
- **Inside a `UITableViewCell` or `UICollectionViewCell`**, a later height change also invalidates the cell, so self-sizing cells resize without host code.

See [Sizing](/ios/guides/uikit-interop#view-sizing) for each kind of host.

### `onContentSizeChange` {#oncontentsizechange}

Called with the new size when the view's height differs from the last height the host measured: mostly for reasons the host cannot see, such as a background render landing, a remote image loading, or the view re-rendering in a window with other traits than it was configured with. At most once per run loop turn, and only for a change of more than half a point.

Changes you make yourself invalidate the intrinsic size as usual, so under Auto Layout or in self-sizing cells you do not need this callback. Use it with manual frames, or to call `performBatchUpdates(nil)` when a table or collection view has `selfSizingInvalidation` turned off. It compares against the last height you measured, so it also fires after your own change (a new `markdown` or theme) if you have not measured since: a manual-frames host needs only this callback.

<PropInfo type="((CGSize) -> Void)?" default="nil" />

```swift
markdownView.onContentSizeChange = { [weak self] _ in
  self?.view.setNeedsLayout()
}
```

### `renderIfNeeded()` {#renderifneeded}

Renders any pending change now, on the main thread, whatever the document's size, and replaces a background render still in flight. Afterwards `sizeThatFits(_:)` and `intrinsicContentSize` describe the current `markdown`, and `onContentSizeChange` isn't called for it.

Use it where you need the exact height before the next run loop turn: snapshot tests, drawing into an image or PDF, filling a height cache. Don't call it for every chunk of streamed text or from `tableView(_:cellForRowAt:)` while scrolling: the cost grows with the document (a few milliseconds per kilobyte, more with LaTeX) and blocks the main thread. Remote images still load later and can change the height; `onContentSizeChange` reports that.

```swift
let view = EnrichedMarkdownView(markdown: report)
view.renderIfNeeded()
let size = view.sizeThatFits(CGSize(width: 600, height: .greatestFiniteMagnitude))
view.frame = CGRect(origin: .zero, size: size)
let image = UIGraphicsImageRenderer(bounds: view.bounds).image { _ in
  view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
}
```

The size limits behind the automatic choice between main-thread and background rendering aren't public: they come from measurements and may change between versions.

### `writingDirection` {#writingdirection}

How each paragraph's base writing direction is resolved. See [`.markdownWritingDirection`](/ios/api-reference/enriched-markdown-text#markdownwritingdirection) for the cases. Under `.firstStrong`, a paragraph with no strong character follows the view's [layout direction](#inherited-uikit-properties).

<PropInfo type="MarkdownWritingDirection" default=".firstStrong" />

```swift
markdownView.writingDirection = .rightToLeft
```

### `isBottomMarginEnabled` {#isbottommarginenabled}

Whether the last block's bottom margin is laid out below the text. Off by default: the view ends at its last line, and the gap below it is the container's to decide. See [`.markdownBottomMargin`](/ios/api-reference/enriched-markdown-text#markdownbottommargin) for which margin is used.

<PropInfo type="Bool" default="false" />

## Admonitions

### `admonitionTitles` {#admonitiontitles}

Renames or translates the admonition header titles. See [`.markdownAdmonitionTitles`](/ios/api-reference/enriched-markdown-text#markdownadmonitiontitles).

<PropInfo type="MarkdownAdmonitionTitles" default=".default" />

```swift
markdownView.parsingOptions = MarkdownParsingOptions(admonitions: true)
markdownView.admonitionTitles = MarkdownAdmonitionTitles(note: "Uwaga", warning: "Ostrzeżenie")
```

## Accessibility

### `accessibilityLabels` {#accessibilitylabels}

Overrides the strings VoiceOver speaks for lists, quotes, tables, images, code blocks and the rotors. See [`.markdownAccessibilityLabels`](/ios/api-reference/enriched-markdown-text#markdownaccessibilitylabels) for every field and its default. The label for a formula is a parameter of [`enableLaTeX`](#enablelatex) instead.

<PropInfo type="MarkdownAccessibilityLabels" default=".default" />

```swift
var labels = MarkdownAccessibilityLabels()
labels.list.top.bulletPoint = "Punkt"
markdownView.accessibilityLabels = labels
```

## Theming

### `themes` {#themes}

The theme layers, later layers overriding earlier ones, on top of `MarkdownTheme.default` while [`usesDefaultTheme`](#usesdefaulttheme) is `true`. The layering is the same as stacked [`.markdownTheme`](/ios/api-reference/markdown-theme) modifiers. Theme colours are SwiftUI `Color`s; wrap a `UIColor` in `Color(uiColor:)`.

<PropInfo type="[MarkdownTheme]" default="[]" />

```swift
markdownView.themes = [brandTheme, articleTheme]
```

### `theme` {#theme}

The top layer of `themes`. Setting it replaces `themes` with that one theme, or with none for `nil`.

<PropInfo type="MarkdownTheme?" default="nil" />

```swift
markdownView.theme = MarkdownTheme {
  Link().foregroundStyle(Color(uiColor: .systemPink))
}
```

### `usesDefaultTheme` {#usesdefaulttheme}

Whether `MarkdownTheme.default` is the bottom layer. `false` leaves the unthemed baseline under `themes`, as a SwiftUI host gets when it replaces [`markdownThemeLayers`](/ios/api-reference/markdown-theme#markdownthemelayers).

<PropInfo type="Bool" default="true" />

## LaTeX math

Added by the `EnrichedMarkdownLaTeX` product. See [LaTeX math](/ios/guides/latex-math) for what renders and how to style it.

### `enableLaTeX(accessibilityLabel:)` {#enablelatex}

Turns on `$…$` and `$$…$$` math. `accessibilityLabel` is what VoiceOver speaks for a formula: `{speech}` is replaced by an English reading of the source, `{latex}` by the source itself.

The second form takes a closure that builds the label from the raw source. It is `@Sendable` and **may be called on any thread**, several times at once: short documents render on the main thread, longer ones on the render queue. The view keeps the closure until LaTeX is disabled or the label replaced, so capture the view, or an owner of it, weakly.

```swift
public func enableLaTeX(accessibilityLabel: String = "Math: {speech}")
public func enableLaTeX(accessibilityLabel: @escaping @Sendable (String) -> String)
```

```swift
import EnrichedMarkdownLaTeX

markdownView.enableLaTeX()
markdownView.enableLaTeX(accessibilityLabel: "Formel: {speech}")
markdownView.enableLaTeX { latex in LocalizedSpeech.read(latex) }
```

Calling it again with the same template does nothing, so a bridge can call it on every update; a new template renders again. The closure form always renders, since closures cannot be compared.

### `disableLaTeX()` {#disablelatex}

Turns math off: `$…$` renders as plain text again. Does nothing when it is off.

### `isLaTeXEnabled` {#islatexenabled}

Whether `enableLaTeX` has been called since the view was created or LaTeX last disabled. Read-only.

<PropInfo type="Bool" default="false" />

## Syntax highlighting

Added by the `EnrichedMarkdownSyntaxHighlighting` product. See [Syntax highlighting](/ios/guides/syntax-highlighting) for the languages and the token theme.

### `enableSyntaxHighlighting()` {#enablesyntaxhighlighting}

Colours fenced code blocks by the language their fence names. Calling it while highlighting is on does nothing.

```swift
import EnrichedMarkdownSyntaxHighlighting

markdownView.enableSyntaxHighlighting()
```

### `disableSyntaxHighlighting()` {#disablesyntaxhighlighting}

Turns highlighting off: code blocks use the theme's code colour. Does nothing when it is off.

### `isSyntaxHighlightingEnabled` {#issyntaxhighlightingenabled}

Whether `enableSyntaxHighlighting()` has been called since the view was created or highlighting last disabled. Read-only.

<PropInfo type="Bool" default="false" />

### Plugin order and themes

The LaTeX and highlighting default themes sit directly above `MarkdownTheme.default` and below every layer in [`themes`](#themes), so your themes always win. With `usesDefaultTheme = false` they sit at the bottom of the stack.

## Inherited UIKit properties {#inherited-uikit-properties}

The view follows three things it inherits from `UIView`, where `EnrichedMarkdownText` reads the SwiftUI environment, and renders again when one of them changes the result:

| Property | What it drives |
| --- | --- |
| `traitCollection` | Colour scheme, Dynamic Type size, increased contrast, legibility weight, and the layout direction - everything themes resolve against |
| `tintColor` | Theme colours given as `.tint` (in `MarkdownTheme.default`: links, checked checkboxes, blockquote bars), and the selection while [`selectionColor`](#selectioncolor) is `nil`. A dimmed tint, while an alert or sheet is up, does not re-render on its own. A trait change meanwhile renders with the dimmed tint, and undimming brings the real one back |
| `semanticContentAttribute` | The layout direction, which decides paragraphs without strong text (digits, punctuation) under `.firstStrong`. Under other writing directions it changes nothing in the text |

A view configured before it is in a window resolves against what it has then, and renders again if its window brings different traits or tint. `Color.accentColor` in a theme is the app's accent colour and does not follow `tintColor`.

## See also

- [UIKit interop](/ios/guides/uikit-interop) - Auto Layout, cells, content rules, and the differences from `EnrichedMarkdownText`.
- [`EnrichedMarkdownText`](/ios/api-reference/enriched-markdown-text) - the SwiftUI view, and the shared value types.
- [`MarkdownTheme`](/ios/api-reference/markdown-theme) - building and layering themes.
- [Style properties](/ios/api-reference/style-properties) - every styleable element and modifier.
