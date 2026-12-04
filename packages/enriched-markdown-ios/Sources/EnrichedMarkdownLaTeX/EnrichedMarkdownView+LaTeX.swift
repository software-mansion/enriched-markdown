import EnrichedMarkdown
import UIKit

public extension EnrichedMarkdownView {
    /// Parses and renders LaTeX math (`$…$` inline, `$$…$$` display) with
    /// the bundled RaTeX engine, styled by `MarkdownTheme.latexDefault`
    /// directly above `MarkdownTheme.default`, below every layer in `themes`.
    /// The UIKit counterpart of `.markdownLaTeX(accessibilityLabel:)`.
    ///
    /// `accessibilityLabel` is what VoiceOver speaks for a formula:
    /// `{speech}` is replaced by an English reading of the source
    /// (`LaTeXSpeech`, e.g. "x squared over 2"), `{latex}` by the raw
    /// source.
    ///
    /// Calling it again with the same label does nothing, so a bridge can
    /// call it on every update; a new label renders again.
    func enableLaTeX(accessibilityLabel: String = "Math: {speech}") {
        guard renderPluginSettings(for: LaTeXRenderPlugin.self) != AnyHashable(accessibilityLabel) else { return }
        installRenderPlugin(LaTeXRenderPlugin(accessibilityLabel: accessibilityLabel), settings: accessibilityLabel)
    }

    /// `enableLaTeX()` with a custom VoiceOver label per formula, for apps
    /// that bring their own LaTeX-to-speech conversion. The closure receives
    /// the raw source and may run on the main thread or the render queue:
    /// small documents render synchronously.
    ///
    /// Closures can't be compared, so every call renders again.
    func enableLaTeX(accessibilityLabel: @escaping (String) -> String) {
        installRenderPlugin(LaTeXRenderPlugin(accessibilityLabel: accessibilityLabel))
    }

    /// Turns LaTeX off: `$…$` renders as plain text again.
    func disableLaTeX() {
        removeRenderPlugin(ofType: LaTeXRenderPlugin.self)
    }

    var isLaTeXEnabled: Bool {
        hasRenderPlugin(ofType: LaTeXRenderPlugin.self)
    }
}
