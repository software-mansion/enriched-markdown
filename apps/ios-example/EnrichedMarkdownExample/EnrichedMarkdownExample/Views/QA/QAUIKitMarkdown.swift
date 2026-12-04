@_spi(UIKit) import EnrichedMarkdown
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

    final class Coordinator {
        var markdown: String?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> EnrichedMarkdownView {
        let view = EnrichedMarkdownView()
        view.theme = theme
        view.spoilerOverlay = .solid
        return view
    }

    func updateUIView(_ view: EnrichedMarkdownView, context: Context) {
        let environment = context.environment
        // `.preferredColorScheme` reaches the environment only after the
        // first render, and the view doesn't follow trait changes yet (a
        // trait change shows at the next render), so the host hands the
        // scheme over and asks for that render itself.
        let style: UIUserInterfaceStyle = environment.colorScheme == .dark ? .dark : .light
        if view.overrideUserInterfaceStyle != style {
            view.overrideUserInterfaceStyle = style
            view.theme = theme
        }
        view.parsingOptions = options
        view.writingDirection = writingDirection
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
