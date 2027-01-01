---
sidebar_label: UIKit interop
sidebar_position: 5
---

# UIKit interop

The package has two views on the same renderer. `EnrichedMarkdownText` is the SwiftUI one, configured through view modifiers; [`EnrichedMarkdownView`](/ios/api-reference/enriched-markdown-view) is a `UIView`, configured through properties. Both draw every feature - links, task toggles, spoilers, the selection menu, the accessibility tree - so a UIKit screen does not have to go through SwiftUI to get them.

That gives a UIKit codebase four routes, from the most common to the most specialized:

- **[`EnrichedMarkdownView`](#enriched-markdown-view)** - the UIKit view. It sizes itself in Auto Layout and in self-sizing cells with no extra code.
- **[Hosting `EnrichedMarkdownText`](#hosting)** in a `UIHostingController` or `UIHostingConfiguration`, when the content is already SwiftUI.
- **[`MarkdownRenderer.render`](#rendering)** to an `NSAttributedString`, for tests and short labels. It leaves out everything the views draw around the text.
- **[`Parser`](#parser)**, for inspecting a document's structure rather than displaying it.

## `EnrichedMarkdownView` {#enriched-markdown-view}

<ComingSoonBadge>Coming in the next release</ComingSoonBadge>

:::note
`EnrichedMarkdownView` is not in a release yet: it is not in 0.4.0, which [Installation](/ios/basics/installation) pins. Until the next release, use [`EnrichedMarkdownText` in a hosting controller](/ios/guides/uikit-interop#hosting).
:::

### Quick start

```swift
import EnrichedMarkdown
import SwiftUI
import UIKit

let appTheme = MarkdownTheme {
  Paragraph().lineHeight(26).marginBottom(16)
  Link().foregroundStyle(.tint)
}

final class ArticleViewController: UIViewController {
  private let markdownView = EnrichedMarkdownView()

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground

    let scrollView = UIScrollView()
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    markdownView.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scrollView)
    scrollView.addSubview(markdownView)

    let content = scrollView.contentLayoutGuide
    NSLayoutConstraint.activate([
      scrollView.topAnchor.constraint(equalTo: view.topAnchor),
      scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

      // Vertical scrolling only: the content is as wide as the scroll view.
      content.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
      markdownView.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
      markdownView.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
      markdownView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
      markdownView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
    ])

    markdownView.theme = appTheme
    markdownView.onLinkPress = { url in
      print("Tapped \(url)")
    }
    markdownView.markdown = "# Hello\n\nA paragraph with **bold** and a [link](https://swmansion.com)."
  }
}
```

The view has **no height constraint**: like a multi-line `UILabel`, it reports its height for the width it is given, through its `intrinsicContentSize`. Pin its edges and Auto Layout does the rest - here the scroll view's content size follows the document.

Everything is a property, set in any order. Changes are batched, so the assignments above cost one render, and a short document renders before the first layout pass reads its height. There is also an initializer that takes the text, `EnrichedMarkdownView(markdown:options:)`, and the view can come from a storyboard or nib.

`EnrichedMarkdownView` is `@MainActor`, like every `UIView`. For the full list of properties, see [its reference page](/ios/api-reference/enriched-markdown-view).

### From SwiftUI to UIKit {#mapping}

Every `EnrichedMarkdownText` modifier has a property or method on `EnrichedMarkdownView`, so code and knowledge move across in both directions:

| `EnrichedMarkdownText` | `EnrichedMarkdownView` |
| --- | --- |
| `EnrichedMarkdownText(markdown, options:)` | `init(markdown:options:)`, or `markdown` and `parsingOptions` |
| `.markdownTheme(_:)`, stacked | `themes`, or `theme` for a single layer |
| `\.markdownThemeLayers` replaced without `.default` | `usesDefaultTheme = false` |
| `.markdownTextSelection(.enabled)` | `isSelectable` |
| `.markdownSelectionColor(_:)` | `selectionColor` |
| `.markdownSelectionMenu(_:)` | `selectionMenu` |
| `.markdownTaskListItemToggleEnabled(_:)` | `isTaskListItemToggleEnabled` |
| `.onTaskListItemToggle` | `onTaskListItemToggle` |
| `\.openURL` | `onLinkPress` |
| `.onMarkdownLinkLongPress` | `onLinkLongPress` |
| `.onCodeBlockCopy` | `onCodeBlockCopy` |
| `.markdownSpoilerOverlay`, `.markdownImageRequestHeaders`, `.markdownAccessibilityLabels`, `.markdownAdmonitionTitles`, `.markdownWritingDirection`, `.markdownCodeBlockLayout` | The same name without the `markdown` prefix: `spoilerOverlay`, `imageRequestHeaders`, and so on |
| `.markdownBottomMargin(.visible)` | `isBottomMarginEnabled = true` |
| `.markdownLaTeX(accessibilityLabel:)`, string or closure | `enableLaTeX(accessibilityLabel:)` / `disableLaTeX()` |
| `.markdownSyntaxHighlighting(_:)` | `enableSyntaxHighlighting()` / `disableSyntaxHighlighting()` |
| Theme colours as `Color` | The same theme DSL; wrap a `UIColor` in `Color(uiColor:)` |
| `colorScheme`, `dynamicTypeSize`, `layoutDirection`, `.tint` | The view's own `traitCollection`, `semanticContentAttribute` and `tintColor` |
| - | `renderedMarkdown`, `onContentSizeChange` |

The values themselves - `MarkdownParsingOptions`, `MarkdownTheme`, `MarkdownSelectionMenu`, `MarkdownAccessibilityLabels`, the spoiler providers, `TaskListItemToggle`, `CodeBlockCopy` - are the same types, documented once on the [`EnrichedMarkdownText` page](/ios/api-reference/enriched-markdown-text).

There is no environment in UIKit, so nothing is inherited: a theme or a handler set on one view applies to that view only. To configure many views alike, build them in one factory function, or wrap the view in a small container view of your own; `EnrichedMarkdownView` is `final`, so it can't be subclassed.

### Content: `markdown` and `renderedMarkdown` {#content}

`markdown` is the input. What setting it does depends on how the new value compares with what is shown, in this order:

| You set `markdown` to | What happens |
| --- | --- |
| Blank text - empty or whitespace only | The view clears at once, and any render in progress is dropped. Its height becomes 0 |
| The current `renderedMarkdown` | Nothing. No render, and task toggles and revealed spoilers stay as the reader left them |
| Anything else | A **new document**: toggles and revealed spoilers are forgotten and the view renders the new text. The old text stays on screen until the new render replaces it, so a long document never flashes blank. Taps on its tasks and spoilers are ignored meanwhile |

`renderedMarkdown` is `markdown` with the reader's task toggles applied: tick the second item of `- [ ] a\n- [ ] b` and it becomes `- [ ] a\n- [x] b`, updated as the tap lands, before `onTaskListItemToggle` is called. That is the row in the middle: a host that saves the toggled text and sends it back - the usual round trip through a model or a bridge - neither renders again nor closes the reader's spoilers.

Two consequences to keep in mind:

- **The getter returns the text that started the current document**, not the value last set. After you send the toggled text back, `markdown` still returns the original and `renderedMarkdown` returns what is shown. A bridge that compares its new value against the getter to decide whether to set it will see a difference that is not there; compare against your own last value instead, or against `renderedMarkdown`.
- **Setting the original text again after a toggle starts over.** Once an item is ticked, the original is no longer what is shown, so it falls in the last row: the toggles are reset. Set `markdown` only when your own content changes, not on every update pass.

```swift
markdownView.onTaskListItemToggle = { [weak self] _ in
  guard let self else { return }
  store.save(noteID, markdown: markdownView.renderedMarkdown)   // already includes this toggle
}
```

The rules run inside the setter, so the getters are up to date as soon as it returns, and two assignments in a row behave as if made one at a time. Only the render itself waits for the batch.

### Sizing {#view-sizing}

The view measures its document at its own width. Short documents render on the main thread at the moment a height is asked for, so the very first layout pass gets the right height. An empty view, such as a new or reused cell, does the same for documents of up to about 2 KB (640 bytes with LaTeX on), so a table sizes its rows in the first pass. Longer ones render in the background: until the render lands, a size request returns the last height (0 for a first render), then the view invalidates its intrinsic size and calls `onContentSizeChange`. The main thread never waits on a long document. An empty view measures 0.

How each kind of host picks the height up:

| Host | What to do |
| --- | --- |
| Auto Layout, `UIStackView` | Pin the edges, or put the view in the stack. No height constraint |
| Self-sizing `UITableView` and `UICollectionView` cells | Pin the view to the cell's `contentView`. Late height changes resize the cell on their own - see [cells](#view-cells) |
| Manual frames | Ask `sizeThatFits(_:)` for a width, and again from `onContentSizeChange` |

```swift
// Manual frames: measure at the width you lay the view out at.
override func viewDidLayoutSubviews() {
  super.viewDidLayoutSubviews()
  let width = view.bounds.width - 32
  let size = markdownView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
  markdownView.frame = CGRect(x: 16, y: 16, width: width, height: size.height)
}

// In viewDidLoad: a background render or an image load changed the height.
markdownView.onContentSizeChange = { [weak self] _ in
  self?.view.setNeedsLayout()
}
```

`onContentSizeChange` reports what the host cannot see coming: a background render landing, a remote image loading, a view configured off-window resolving again in its window. It fires at most once per run loop turn, and only when the height moved by more than half a point. Changes you cause yourself - a new `markdown`, theme, or width - invalidate the intrinsic size like any `UIView` property would; under Auto Layout you need no callback at all. The callback compares against the last height you measured, so with manual frames it also covers your own changes if you have not measured since.

`sizeThatFits(_:)` treats a zero or unbounded width (`.greatestFiniteMagnitude`) as "no width given": it measures at the view's current width, else the nearest sized ancestor's, else the last width passed to `sizeThatFits(_:)`, and with none of those, at the text's natural width. Before its first layout - as in a cell's first sizing pass - the view measures at the nearest sized ancestor's width, so a table does not first see every row as empty.

When you need the exact height straight away for a longer document - a snapshot test, an image or PDF export, a height cache - call [`renderIfNeeded()`](/ios/api-reference/enriched-markdown-view#renderifneeded) first. It renders on the main thread whatever the size, so keep it out of scrolling and streaming paths.

### In table and collection view cells {#view-cells}

Pin the view to the cell's `contentView` and leave the height to it. No height cache and no `systemLayoutSizeFitting` override: the view invalidates its enclosing cell itself when its height changes later, which is what UIKit's default `selfSizingInvalidation` listens for.

```swift
import EnrichedMarkdown
import UIKit

final class MessageCell: UITableViewCell {
  static let reuseIdentifier = "MessageCell"

  let markdownView = EnrichedMarkdownView()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    markdownView.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(markdownView)
    NSLayoutConstraint.activate([
      markdownView.topAnchor.constraint(equalTo: contentView.layoutMarginsGuide.topAnchor),
      markdownView.bottomAnchor.constraint(equalTo: contentView.layoutMarginsGuide.bottomAnchor),
      markdownView.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
      markdownView.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
    ])
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func prepareForReuse() {
    super.prepareForReuse()
    markdownView.markdown = ""   // start every row clean
  }

  func configure(with message: String) {
    markdownView.markdown = message
  }
}
```

**Set `markdown = ""` in `prepareForReuse()`**, then configure. Blank text clears the view and drops a render still in progress, so a long document from the previous row can never land in this one. Without it, a row whose text equals the previous row's rendered text would keep that row's task toggles and revealed spoilers - the "nothing happens" rule from [Content](#content).

Set the theme and the handlers once, in the cell's initializer, unless they differ per row: a setter that changes nothing renders nothing, but there is nothing to gain from repeating it. If a handler needs the row, capture an identifier rather than the index path, which can be stale by the time the reader taps.

For a host that turned `selfSizingInvalidation` off, call `tableView.performBatchUpdates(nil)` (or invalidate the collection view layout) from `onContentSizeChange`.

### Themes and colours {#view-themes}

Themes are the same `MarkdownTheme` values the SwiftUI view takes, built with the same DSL. `themes` is the stack, later layers overriding earlier ones, on top of `MarkdownTheme.default`; `theme` is the shortcut for one layer. Set `usesDefaultTheme = false` to drop `.default` from the bottom of the stack, as a SwiftUI host does when it replaces `markdownThemeLayers`.

```swift
markdownView.themes = [brandTheme, articleTheme]   // articleTheme wins where both set a property
markdownView.theme = articleTheme                 // the same as themes = [articleTheme]
```

The DSL takes SwiftUI `Color`s. From UIKit, wrap a `UIColor` in `Color(uiColor:)`. A dynamic colour, such as one from an asset catalog or `.label`, keeps adapting: themes resolve against the view's traits at every render.

```swift
import EnrichedMarkdown
import SwiftUI
import UIKit

let brandTheme = MarkdownTheme {
  Paragraph().foregroundStyle(Color(uiColor: .label))
  Link().foregroundStyle(Color(uiColor: UIColor(named: "Brand") ?? .systemBlue))
  CodeBlock().background(Color(uiColor: .secondarySystemBackground))
}
```

There are deliberately no `UIColor` overloads on the DSL: they would make existing calls such as `.foregroundStyle(.red)` ambiguous.

### Traits, tint and direction {#view-traits}

Where `EnrichedMarkdownText` reads the SwiftUI environment, `EnrichedMarkdownView` reads the view's own UIKit state, and renders again when it changes:

- **`traitCollection`**: colour scheme, Dynamic Type size, increased contrast, legibility weight, layout direction. A trait change that would not change the result renders nothing.
- **`tintColor`**: theme colours given as `.tint` - in `MarkdownTheme.default`, links, checked checkboxes and blockquote bars - follow the view's effective tint, set on the view or inherited from a superview or the window. While the tint is dimmed (an alert or a sheet is up) the view keeps its colours, so presenting an alert does not re-render the document. A dark-mode or text-size change under the sheet still renders at once, with the dimmed tint, and dismissing it brings the real tint back. `Color.accentColor` is the app's accent colour and does not follow the view's tint; use `.tint` for that.
- **`semanticContentAttribute`**: set `.forceRightToLeft` to mirror the view. Under the default [`writingDirection`](/ios/api-reference/enriched-markdown-text#markdownwritingdirection), `.firstStrong`, each paragraph still follows its own first strong character, and a paragraph without one (digits, punctuation) follows the view's direction. Under `.natural` or an explicit direction, the attribute changes nothing in the text.
- **Detached views**: a view that has been in a window follows these changes only while it is in one; detached, it keeps what it showed and compares again when it is attached. A view that has never been in a window follows its own `tintColor`, `overrideUserInterfaceStyle` and `semanticContentAttribute`, so it can be measured before it is attached.

`tintColor` also colours the selection, unless you set [`selectionColor`](/ios/api-reference/enriched-markdown-view#selectioncolor).

A view configured before it is in a window - common in cells - resolves against the traits and tint it has then, and renders again if its window brings different ones, calling `onContentSizeChange` if the height changed.

### LaTeX and syntax highlighting {#view-plugins}

The optional products add methods to `EnrichedMarkdownView`, in place of the SwiftUI modifiers. Import the product and call them on the view:

```swift
import EnrichedMarkdown
import EnrichedMarkdownLaTeX
import EnrichedMarkdownSyntaxHighlighting
import UIKit

@MainActor
func makeDocsView() -> EnrichedMarkdownView {
  let view = EnrichedMarkdownView()
  view.enableLaTeX()                 // VoiceOver: "Math: x squared over 2"
  view.enableSyntaxHighlighting()
  return view
}
```

- **`enableLaTeX(accessibilityLabel:)`** takes the same template as [`.markdownLaTeX`](/ios/guides/latex-math#accessibility): `{speech}` for the spoken form, `{latex}` for the source, `"Math: {speech}"` by default.
- **`enableLaTeX(accessibilityLabel:)` with a closure** builds each formula's label yourself. The closure is `@Sendable` and **may run on any thread**, several calls at once: short documents render on the main thread, longer ones on the render queue. Keep it cheap and free of main-thread state, and capture the view, or an owner of it, weakly - the view keeps the closure until LaTeX is disabled or the label replaced.
- **`enableSyntaxHighlighting()`** colours fenced code blocks by language, as [`.markdownSyntaxHighlighting()`](/ios/guides/syntax-highlighting) does.
- **`disableLaTeX()`, `disableSyntaxHighlighting()`** turn them off; **`isLaTeXEnabled`, `isSyntaxHighlightingEnabled`** say whether they are on.

```swift
view.enableLaTeX { latex in
  LocalizedSpeech.read(latex)   // runs on the main thread or the render queue
}
```

A call that changes nothing renders nothing, so a bridge can call them on every update. The exception is the closure form: closures cannot be compared, so each call renders again.

Each product's default theme sits directly above `MarkdownTheme.default` and below every layer in `themes`, so your theme always wins. With `usesDefaultTheme = false` they sit at the bottom of the stack.

### Differences from `EnrichedMarkdownText` {#differences}

The two views render the same document the same way. Where they behave differently, it is because UIKit has no environment and no view tree diffing:

- **Short documents render synchronously.** `EnrichedMarkdownView` lays out at its full height on the first pass; `EnrichedMarkdownText` renders every document off the main thread and grows when the text arrives.
- **Sending the rendered text back is free.** On `EnrichedMarkdownView`, setting `markdown` to `renderedMarkdown` does nothing; `EnrichedMarkdownText` renders again and closes revealed spoilers. In return, setting the original text again after a toggle resets the toggles on `EnrichedMarkdownView`, where `EnrichedMarkdownText` keeps them.
- **`renderedMarkdown` and `onContentSizeChange` exist only on `EnrichedMarkdownView`.** SwiftUI sizes the text view itself.
- **`onLinkPress` handles taps only.** Long-presses go to `onLinkLongPress`, or show the system menu when it is nil.
- **`.tint` follows the view.** On `EnrichedMarkdownView`, theme colours given as `.tint` take the view's `tintColor`; on `EnrichedMarkdownText` they take the app's global tint, not a `.tint(_:)` modifier.
- **A new LaTeX label renders again.** Changing only the `accessibilityLabel` template re-renders `EnrichedMarkdownView`; `EnrichedMarkdownText` keeps the old labels until something else changes.
- **Plugin themes without the default theme.** With `usesDefaultTheme = false`, the LaTeX and highlighting defaults sit below every app theme. A SwiftUI host that replaces `markdownThemeLayers` gets them above its first layer instead.

## Hosting `EnrichedMarkdownText` {#hosting}

When the content around the document is already SwiftUI, host that SwiftUI hierarchy rather than rebuilding it in UIKit. `UIHostingController` keeps every feature:

```swift
import EnrichedMarkdown
import SwiftUI
import UIKit

let appTheme = MarkdownTheme {
  Paragraph().lineHeight(26).marginBottom(16)
  Link().foregroundStyle(.tint)
}

final class ArticleViewController: UIViewController {
  private let markdown: String

  init(markdown: String) {
    self.markdown = markdown
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidLoad() {
    super.viewDidLoad()

    let root = ScrollView {
      EnrichedMarkdownText(markdown)
        .padding()
    }
    .markdownTheme(appTheme)

    let host = UIHostingController(rootView: root)
    addChild(host)
    host.view.frame = view.bounds
    host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(host.view)
    host.didMove(toParent: self)
  }
}
```

Two things to get right:

- **Apply the modifiers inside the SwiftUI hierarchy**, on `rootView`, not on the hosting controller's `view`. They are environment values, and a `UIView` has no way to set one. The same goes for link routing: install an `OpenURLAction` with `.environment(\.openURL, …)` on `rootView` rather than reaching for a UIKit delegate.
- **`EnrichedMarkdownText` sizes itself to its content** - its height is the document's height, with no internal scrolling. Inside a `ScrollView` as above, that is exactly what you want.

### Sizing inside a UIKit layout {#sizing}

If you need the hosting view to report the document's height to a UIKit layout - a stack view, say - consider [`EnrichedMarkdownView`](#view-sizing) first, which does that by itself. Otherwise set `host.sizingOptions = .intrinsicContentSize` so it publishes an intrinsic content size, and let your own scroll view do the scrolling. Two caveats:

- **The height is measured at the width SwiftUI proposes.** An intrinsic-size query proposes no width, and the view then measures itself at the full screen width. Constrain the hosting view's width (pin its leading and trailing edges) so the height matches the width it is actually laid out at.
- **The height grows after the first layout.** The document renders off the main thread, so the first pass measures an empty view; the height updates when the render lands, and again when a remote image settles its size. Do not cache the first height you see.

### In table and collection view cells {#cells}

An [`EnrichedMarkdownView` in the cell](#view-cells) needs no hosting at all. To host the SwiftUI view instead, use `UIHostingConfiguration`, available from iOS 16 - the package's minimum. It hosts the view in the cell without a child view controller and lets self-sizing cells pick up the height, including the late updates above:

```swift
import EnrichedMarkdown
import SwiftUI
import UIKit

func configure(_ cell: UICollectionViewListCell, with markdown: String, theme: MarkdownTheme) {
  cell.contentConfiguration = UIHostingConfiguration {
    EnrichedMarkdownText(markdown)
      .markdownTheme(theme)
  }
}
```

## Rendering to an `NSAttributedString` {#rendering}

[`MarkdownRenderer.render`](/ios/api-reference/markdown-theme#markdownrenderer) turns a document into an `NSAttributedString` with no view involved:

```swift
public static func render(
  _ markdown: String,
  config: MarkdownStyleConfiguration,
  options: MarkdownParsingOptions = .commonMark,
  imageRequestHeaders: [String: String] = [:],
  writingDirection: MarkdownWritingDirection = .firstStrong,
  layoutDirection: UIUserInterfaceLayoutDirection = .leftToRight,
  codeBlockLayout: MarkdownCodeBlockLayout = .wrapping,
  admonitionTitles: MarkdownAdmonitionTitles = .default
) -> NSAttributedString
```

Resolve `config` from the same theme your SwiftUI screens use, against the view's trait collection, and pass the view's layout direction - the view does both for you, `render` does neither:

```swift
import EnrichedMarkdown
import SwiftUI
import UIKit

let appTheme = MarkdownTheme {
  Paragraph().font(.subheadline)
  Strong().foregroundStyle(.tint)
}

final class NoticeViewController: UIViewController {
  private let label = UILabel()

  override func viewDidLoad() {
    super.viewDidLoad()
    label.numberOfLines = 0
    label.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
      label.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
      label.topAnchor.constraint(equalTo: view.layoutMarginsGuide.topAnchor),
    ])

    let config = MarkdownStyleConfiguration.resolve(
      layers: [.default, appTheme],
      traitCollection: traitCollection
    )
    label.attributedText = MarkdownRenderer.render(
      "**Heads up:** sync is paused until you sign in again.",
      config: config,
      layoutDirection: view.effectiveUserInterfaceLayoutDirection
    )
  }
}
```

The config is resolved once, so it does not follow later appearance or text-size changes by itself: render again when the trait collection changes if your label has to track them.

This is genuinely useful for tests, for a short label, or for measuring text. It is **not** a way to render the library in a `UITextView`, because a large part of the rendering is not in the string.

### What is in the string

Fonts, colors, and inline backgrounds; paragraph styles, indents, and block margins; links as `.link` attributes; and everything implemented as a text attachment - images, thematic breaks, tables, and, with `codeBlockLayout: .scrollable`, code blocks. The table and scrollable code block attachments register their view providers globally, so a TextKit 2 text view (`UITextView(usingTextLayoutManager: true)`) will even lay those out and scroll them.

Images need a TextKit 2 text view as well. They start as grey placeholders and are swapped in when the download finishes, and that refresh goes through the text view's TextKit 2 layout manager. In a `UILabel`, or a TextKit 1 text view, an image stays a placeholder for good - which is why the example above uses an image-free document.

The string ends at its last visible character, so a `UITextView` of your own gets the content height and nothing below it: neither the last block's bottom margin nor the bottom padding of a code block that ends the document. The views lay both out below the text, the margin only with [`.markdownBottomMargin(.visible)`](/ios/api-reference/enriched-markdown-text#markdownbottommargin) or [`isBottomMarginEnabled`](/ios/api-reference/enriched-markdown-view#isbottommarginenabled).

### Math and syntax highlighting {#optional-products}

Plain `render` runs none of the optional products, even when they are linked: `$…$` math stays as its source text, and code blocks are not colored. Each product adds its own counterpart, and each needs its default theme among the layers you resolve - the view inserts those for you, `resolve(layers:)` does not:

```swift
import EnrichedMarkdown
import EnrichedMarkdownLaTeX
import EnrichedMarkdownSyntaxHighlighting
import UIKit

func renderWithMath(_ markdown: String, theme: MarkdownTheme, traits: UITraitCollection) -> NSAttributedString {
  MarkdownRenderer.renderLaTeX(
    markdown,
    config: .resolve(layers: [.default, .latexDefault, theme], traitCollection: traits)
  )
}

func renderWithColoredCode(_ markdown: String, theme: MarkdownTheme, traits: UITraitCollection) -> NSAttributedString {
  MarkdownRenderer.renderSyntaxHighlighted(
    markdown,
    config: .resolve(layers: [.default, .syntaxHighlightingDefault, theme], traitCollection: traits)
  )
}
```

The two cannot be combined in one call. See [LaTeX math](/ios/guides/latex-math#rendering-without-a-view) and [Syntax highlighting](/ios/guides/syntax-highlighting) for their parameters.

### What is not

Everything the view draws **around** the text, and everything the view handles:

| Missing | Why |
| --- | --- |
| List bullets and numbers | Drawn in the text view's margins, not stored as glyphs |
| Task list checkboxes | Same, and their taps are the view's |
| Admonition icons | Drawn at the start of the title line, like list markers |
| Blockquote and admonition bars and fills | Drawn behind the text |
| Code block fills and borders | Drawn behind the text |
| Spoiler overlays | Overlay views managed by the text view |
| Link taps, task toggles, spoiler reveals | Gesture handling lives in the view |
| Copy as Markdown, Copy Image URL, the HTML pasteboard flavor | Edit-menu and pasteboard overrides on the view |
| The VoiceOver element tree and rotors | Built by the view from the layout |

A document of headings, paragraphs, inline styles, and links survives the trip well. One with lists, quotes, callouts, or wrapping code blocks comes out as **unmarked indented text** - the content is all there, the structure is not.

Spoilers are the exception: their content is **not** all there. Spoiler text is rendered with a transparent color and its links are removed, so without the view's overlay and tap-to-reveal it shows up as a blank gap that nothing can reveal.

:::caution
If you are reaching for `render` to put Markdown in a UIKit layout, expect to reimplement the decoration and interaction layers yourself. [`EnrichedMarkdownView`](#enriched-markdown-view) is a `UIView` with all of them, and almost always the shorter path.
:::

## Using the parser directly {#parser}

`Parser` is public and returns the AST, which is the right tool when you want to inspect a document rather than display it - counting headings, extracting the first image, validating links in a test:

```swift
import EnrichedMarkdown

let ast = Parser.shared.parseMarkdown("# Title\n\n![hero](hero.png)", options: .commonMark)

let heroURL = ast.first(ofType: .image)?.attribute("url")
let imageURLs = ast.all(ofType: .image).compactMap { $0.attribute("url") }
```

`MarkdownASTNode` gives you `type`, `content`, `attributes` (through `attribute(_:)`), and `children`, plus three traversal helpers:

- **`first(ofType:)`** - the first node of that type in document order, the node itself included.
- **`all(ofType:)`** - every node of that type in the subtree, in document order.
- **`child(ofType:)`** - the first **direct** child of that type, without descending further.

Parsing is pure and has no UIKit dependency of its own - though the package as a whole is iOS-only, so this still runs on a simulator or device rather than in a macOS unit test process.

## See also

- [`EnrichedMarkdownView`](/ios/api-reference/enriched-markdown-view) - every property and method of the UIKit view.
- [`MarkdownTheme`](/ios/api-reference/markdown-theme#markdownrenderer) - `MarkdownRenderer` and `MarkdownStyleConfiguration`.
- [`EnrichedMarkdownText`](/ios/api-reference/enriched-markdown-text) - the modifiers you apply to `rootView`.
