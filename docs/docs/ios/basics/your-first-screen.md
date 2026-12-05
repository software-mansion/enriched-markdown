---
sidebar_label: Your first markdown screen
sidebar_position: 2
---

# Your first markdown screen

With the package [installed](/ios/basics/installation), let's get Markdown onto the screen. By the end of this page you'll have rendered your first document and restyled it.

## Rendering Markdown

`EnrichedMarkdownText` is a SwiftUI view that takes a Markdown string and paints it as **fully native text** - no WebView, and no intermediate HTML. It parses with [md4c](https://github.com/mity/md4c) and renders through TextKit, so selection, VoiceOver, and Dynamic Type behave the way they do in any other text view.

```swift
import EnrichedMarkdown
import SwiftUI

struct ArticleView: View {
  var body: some View {
    ScrollView {
      EnrichedMarkdownText("# Hello\n\nA paragraph with **bold** and a [link](https://swmansion.com).")
        .padding()
    }
    .environment(\.openURL, OpenURLAction { url in
      print("Opening \(url)")
      return .systemAction
    })
  }
}
```

That's the whole setup. The view sizes itself to its content, which is why it belongs inside a `ScrollView` for anything longer than a screen. Links open with the system out of the box, through SwiftUI's [`openURL`](/ios/api-reference/enriched-markdown-text#openurl) action; install your own `OpenURLAction` only when you want to route or observe them yourself, returning `.systemAction` for the ones you do not handle.

The initializer takes the Markdown string and, optionally, [`options:`](/ios/api-reference/enriched-markdown-text#options) - the `MarkdownParsingOptions` that turn on syntax beyond CommonMark. Everything else is configured through **view modifiers**, and each one reads from the SwiftUI environment. That means you can set a handler once on a container and have every `EnrichedMarkdownText` beneath it pick it up - which is why the link handler above sits on the `ScrollView` rather than on the text. The [`EnrichedMarkdownText` reference](/ios/api-reference/enriched-markdown-text) covers every modifier.

:::note
Parsing happens **off the main thread**, on a private serial queue, and the finished text is applied back on the main thread. Every document takes that hop, so the view's first frame is empty and the text is swapped in a moment later. You will not notice it on a paragraph; you will on a long article. And because the view sizes itself to its text, it starts out short and grows to the document's full height when the text arrives, so anything below it shifts down.
:::

## Styling it

Every element is styled through the `MarkdownTheme { }` builder. Build a theme once and apply it with `.markdownTheme` - on a container to set the default for a subtree, or on a single view when one has to differ:

```swift
import EnrichedMarkdown
import SwiftUI

let appTheme = MarkdownTheme {
  Paragraph()
    .font(.body)
    .lineHeight(26)
    .marginBottom(16)

  Heading(1)
    .font(.largeTitle)
    .bold()

  Link()
    .foregroundStyle(.blue)
    .underline()
}

struct RootView: View {
  var body: some View {
    ArticleView()
      .markdownTheme(appTheme)
  }
}
```

Themes **layer**: each `.markdownTheme` stacks on top of the ones above it and on the built-in `MarkdownTheme.default`, and a layer overrides only the properties it sets. So a theme is a set of differences rather than a full stylesheet you have to fill in. For the elements you can open and the properties each takes, see [Style properties](/ios/api-reference/style-properties); for how themes are provided and layered, see [`MarkdownTheme`](/ios/api-reference/markdown-theme).

## Editor on iOS

This package **renders** Markdown; it does not edit it. There is no editable rich text field yet - no live formatting as the reader types, no format bar, no imperative editing API. If you need one today, you'll have to build it over a `UITextView` or `TextEditor` yourself and render the result with `EnrichedMarkdownText`. An editor is on the [roadmap](/misc/roadmap).

## Next steps

You have a working screen. From here:

- [`EnrichedMarkdownText`](/ios/api-reference/enriched-markdown-text) - every modifier, callback, and parsing option.
- [Style properties](/ios/api-reference/style-properties) - every element you can style and the properties each takes.
- [Parser extensions](/ios/guides/parser-extensions) - turning on the syntax that is off by default, such as underline, super/subscript, and GitHub alerts.

The **Guides** section covers the rest of the package task by task: [syntax highlighting](/ios/guides/syntax-highlighting) and [LaTeX math](/ios/guides/latex-math) (both optional products), [custom fonts](/ios/guides/custom-fonts), [image caching](/ios/guides/image-caching), and [rendering from UIKit](/ios/guides/uikit-interop) with the `EnrichedMarkdownView` `UIView`.
