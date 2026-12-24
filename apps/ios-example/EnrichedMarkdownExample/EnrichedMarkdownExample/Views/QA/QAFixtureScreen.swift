import SwiftUI

/// Renders one `QAFixture` through `QAMarkdown`, with the settings from
/// `QAOptions`: every parsing option on, LaTeX and syntax highlighting on
/// unless `-QAPlugins off`, and `.solid` spoilers instead of the animated
/// particles, so screenshots are stable between runs.
///
/// Launched on its own (`isStandalone`), the screen ignores the safe area and
/// uses a fixed top inset instead: the safe area changes while the status bar
/// hides after launch, which would move the content between two screenshots.
struct QAFixtureScreen: View {
    let fixture: QAFixture
    var isStandalone: Bool = false
    var options: QAOptions = .launchArguments

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .padding(.top, isStandalone ? 48 : 0)
            }
            .scrollDisabled(isStandalone)
            .clipped()
            // Keep content out of the home indicator strip, which the
            // screenshot comparison skips: a blank 20 pt band at the bottom.
            Color.clear.frame(height: isStandalone ? 20 : 0)
        }
        .background(Color(UIColor.systemBackground))
        .ignoresSafeArea(edges: isStandalone ? .all : [])
        .preferredColorScheme(options.colorScheme)
        .accessibilityIdentifier("qa-fixture-\(fixture.rawValue)")
    }

    @ViewBuilder
    private var content: some View {
        switch fixture {
        case .sizing:
            QASizingFixture()
        case .interactive:
            QAInteractiveFixture()
        case .updates:
            QAUpdatesFixture()
        case .themed:
            QAMarkdown(markdown: fixture.markdown(), theme: CustomMarkdownTheme, options: options)
        default:
            QAMarkdown(markdown: fixture.markdown(), options: options)
        }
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
