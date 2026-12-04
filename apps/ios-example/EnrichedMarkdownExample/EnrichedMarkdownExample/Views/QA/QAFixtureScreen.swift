import EnrichedMarkdown
import EnrichedMarkdownLaTeX
import EnrichedMarkdownSyntaxHighlighting
import SwiftUI

private let allParsingOptions = MarkdownParsingOptions(
    superscript: true,
    subscript: true,
    highlight: true,
    admonitions: true
)

private let noOverrides = MarkdownTheme {}

/// Renders one `QAFixture` with fixed settings: every parsing option on,
/// LaTeX and syntax highlighting on, and `.solid` spoilers instead of the
/// animated particles, so screenshots are stable between runs.
///
/// Launched on its own (`isStandalone`), the screen ignores the safe area and
/// uses a fixed top inset instead: the safe area changes while the status bar
/// hides after launch, which would move the content between two screenshots.
struct QAFixtureScreen: View {
    let fixture: QAFixture
    var isStandalone: Bool = false

    var body: some View {
        ScrollView {
            EnrichedMarkdownText(fixture.markdown(), options: allParsingOptions)
                .markdownTheme(fixture == .themed ? CustomMarkdownTheme : noOverrides)
                .markdownLaTeX()
                .markdownSyntaxHighlighting()
                .markdownSpoilerOverlay(.solid)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .padding(.top, isStandalone ? 48 : 0)
        }
        .scrollDisabled(isStandalone)
        .background(Color.white)
        .ignoresSafeArea(edges: isStandalone ? .all : [])
        .accessibilityIdentifier("qa-fixture-\(fixture.rawValue)")
    }
}

/// Lists the fixtures for manual checks. Screenshot runs skip it and launch
/// a fixture directly with `-QAFixture <name>`.
struct QAFixtureListScreen: View {
    var body: some View {
        List(QAFixture.allCases) { fixture in
            NavigationLink(fixture.title) {
                QAFixtureScreen(fixture: fixture)
                    .navigationTitle(fixture.title)
                    .navigationBarTitleDisplayMode(.inline)
            }
            .accessibilityIdentifier("qa-fixture-link-\(fixture.rawValue)")
        }
        .accessibilityIdentifier("qa-fixture-list")
    }
}

// MARK: -

#Preview {
    QAFixtureScreen(fixture: .prose)
}
