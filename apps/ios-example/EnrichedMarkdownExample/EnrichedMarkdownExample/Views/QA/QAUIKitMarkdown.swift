import EnrichedMarkdown
import EnrichedMarkdownLaTeX
import EnrichedMarkdownSyntaxHighlighting
import SwiftUI

/// Renders a QA document through the UIKit `EnrichedMarkdownView`, so the
/// fixtures can compare it with `EnrichedMarkdownText`. It reads the same
/// environment values the SwiftUI view reads (event handlers, code block
/// layout, task toggling), so a fixture's modifiers reach both renderers.
///
/// It sets `markdown` only when its own input changes, as a bridge should:
/// setting the original text again after a task toggle would start a new
/// document.
struct QAUIKitMarkdown: UIViewRepresentable {
    let markdown: String
    let theme: MarkdownTheme
    let options: MarkdownParsingOptions
    let writingDirection: MarkdownWritingDirection
    /// LaTeX and syntax highlighting, as `-QAPlugins` sets them for the
    /// SwiftUI view.
    let pluginsEnabled: Bool

    final class Coordinator {
        var markdown: String?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> EnrichedMarkdownView {
        let view = EnrichedMarkdownView()
        view.spoilerOverlay = .solid
        return view
    }

    func updateUIView(_ view: EnrichedMarkdownView, context: Context) {
        let environment = context.environment
        // The view follows its traits (`.preferredColorScheme` among them)
        // by itself. A theme that resolves the same as before renders nothing.
        view.theme = theme
        view.parsingOptions = options
        view.writingDirection = writingDirection
        // Called on every update, as a bridge would: a repeat call renders
        // nothing. In the order SwiftUI's `.markdownLaTeX()
        // .markdownSyntaxHighlighting()` gives: the environment flows inward,
        // so the outer modifier's plugin is appended first.
        if pluginsEnabled {
            view.enableSyntaxHighlighting()
            view.enableLaTeX()
        } else {
            view.disableLaTeX()
            view.disableSyntaxHighlighting()
        }
        view.codeBlockLayout = environment.markdownCodeBlockLayout
        view.isTaskListItemToggleEnabled = environment.markdownTaskListItemToggleEnabled
        let openURL = environment.openURL
        view.onLinkPress = { openURL($0) }
        view.onLinkLongPress = environment.markdownLinkLongPressHandler
        view.onTaskListItemToggle = environment.markdownTaskListItemToggleHandler
        view.onCodeBlockCopy = environment.markdownCodeBlockCopyHandler
        if context.coordinator.markdown != markdown {
            context.coordinator.markdown = markdown
            view.markdown = markdown
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: EnrichedMarkdownView, context: Context) -> CGSize? {
        // The same fallback width as the SwiftUI view's representable.
        let width = proposal.width ?? UIScreen.main.bounds.width
        return uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }
}
