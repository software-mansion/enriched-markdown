import EnrichedMarkdown
import EnrichedMarkdownLaTeX
import EnrichedMarkdownSyntaxHighlighting
import SwiftUI

// A new SwiftUI app that installs enriched-markdown-ios and uses its public
// SwiftUI API exactly as it exists on `main` (README examples plus every
// public modifier, deprecated ones included). It must compile unchanged
// against both `main` and the UIKit stack.

let AppMarkdownTheme = MarkdownTheme {
    Paragraph()
        .font(.body)
        .lineHeight(24)
        .marginBottom(12)
    Heading(1)
        .font(.largeTitle)
        .bold()
    Link()
        .foregroundStyle(Color(red: 37 / 255, green: 99 / 255, blue: 235 / 255))
        .underline()
    CodeBlock()
        .font(.system(.body, design: .monospaced))
        .cornerRadius(8)
        .padding(12)
}

let document = """
# SwiftUI install test

This is **enriched** markdown with *emphasis*, `code`, ~~strikethrough~~ and a [link](https://swmansion.com).

- [x] Installed with Swift Package Manager
- [ ] Toggle me

> [!NOTE]
> Admonitions render with custom titles.

| Feature | Status |
|---|:---:|
| Tables | ✓ |
| Math | $e^{i\\pi} + 1 = 0$ |

Reveal ||the spoiler|| by tapping it.

```swift
let greeting = "Hello"
print(greeting)
```

$$\\int_0^1 x^2\\,dx = \\frac{1}{3}$$
"""

@main
struct SwiftUIInstallTestApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var lastEvent = "none"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EnrichedMarkdownText(document, options: MarkdownParsingOptions(admonitions: true))
                    .markdownLaTeX()
                    .markdownSyntaxHighlighting()
                    .markdownTheme(AppMarkdownTheme)
                    .markdownAdmonitionTitles(MarkdownAdmonitionTitles(note: "Heads up"))
                    .markdownCodeBlockLayout(.wrapping)
                    .markdownSpoilerOverlay(SolidSpoilerOverlayProvider())
                    .markdownSelectionMenu(MarkdownSelectionMenu(copyAsMarkdownLabel: "Copy Markdown"))
                    .markdownTextSelection(.enabled)
                    .markdownSelectionColor(.orange)
                    .markdownBottomMargin(.hidden)
                    .markdownWritingDirection(.firstStrong)
                    .markdownImageRequestHeaders(["Authorization": "Bearer test"])
                    .markdownTaskListItemToggleEnabled(true)
                    .onTaskListItemToggle { lastEvent = "task \($0.index) → \($0.isChecked)" }
                    .onMarkdownLinkLongPress { lastEvent = "long-pressed \($0.absoluteString)" }
                    .onCodeBlockCopy { lastEvent = "copied \($0.code.count) characters" }
                    .environment(\.openURL, OpenURLAction { url in
                        lastEvent = "opened \(url.absoluteString)"
                        return .handled
                    })

                // Inline theme builder and the deprecated modifiers, which
                // apps written against older releases still call.
                EnrichedMarkdownText("Deprecated API: [still compiles](https://example.com) and - [ ] works")
                    .markdownTheme {
                        Link().foregroundStyle(.red)
                    }
                    .onLinkPress { lastEvent = "deprecated onLinkPress \($0.absoluteString)" }
                    .onLinkLongPress { _ in }
                    .onTaskListItemPress { _ in }
                    .markdownSelectable(true)

                Text("Last event: \(lastEvent)")
                    .font(.footnote)
                    .accessibilityIdentifier("last-event")
            }
            .padding()
        }
    }
}
