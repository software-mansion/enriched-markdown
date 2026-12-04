import EnrichedMarkdown
import UIKit

public extension EnrichedMarkdownView {
    /// Colors fenced code blocks by their info string's language, styled by
    /// `MarkdownTheme.syntaxHighlightingDefault` directly above
    /// `MarkdownTheme.default`, below every layer in `themes`. The UIKit
    /// counterpart of `.markdownSyntaxHighlighting()`.
    ///
    /// Calling it while highlighting is on does nothing, so a bridge can call
    /// it on every update.
    func enableSyntaxHighlighting() {
        guard !isSyntaxHighlightingEnabled else { return }
        installRenderPlugin(SyntaxHighlightingPlugin())
    }

    /// Turns highlighting off: code blocks use the theme's code colour.
    /// Does nothing when it is off.
    func disableSyntaxHighlighting() {
        removeRenderPlugin(ofType: SyntaxHighlightingPlugin.self)
    }

    /// Whether `enableSyntaxHighlighting()` was called since the view was
    /// created or highlighting last disabled.
    var isSyntaxHighlightingEnabled: Bool {
        hasRenderPlugin(ofType: SyntaxHighlightingPlugin.self)
    }
}
