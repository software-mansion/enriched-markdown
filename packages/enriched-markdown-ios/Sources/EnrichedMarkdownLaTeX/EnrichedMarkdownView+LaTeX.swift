import EnrichedMarkdown
import Foundation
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
    /// call it on every update. A new label renders again, and so does
    /// `enableLaTeX()` with no argument on a view that has a custom label:
    /// it goes back to the default one. A new label also moves LaTeX after
    /// the other enabled plugins, as re-applying a SwiftUI modifier does.
    ///
    /// The first formula in the app's process costs a one-time setup (fonts
    /// and the engine, roughly 20 ms on a simulator). Small documents render
    /// on the main thread, so it can land on the first layout. Enabling LaTeX
    /// starts loading the fonts in the background, which takes about half of
    /// that off the main thread when the first render comes later.
    func enableLaTeX(accessibilityLabel: String = "Math: {speech}") {
        guard renderPluginSettings(for: LaTeXRenderPlugin.self) != AnyHashable(accessibilityLabel) else { return }
        LaTeXWarmUp.start()
        installRenderPlugin(
            LaTeXRenderPlugin(accessibilityLabel: accessibilityLabel),
            settings: accessibilityLabel,
            firstMeasureLimitBytes: LaTeXWarmUp.firstMeasureLimitBytes
        )
    }

    /// `enableLaTeX()` with a custom VoiceOver label per formula, for apps
    /// that bring their own LaTeX-to-speech conversion. The closure receives
    /// the raw source. It may be called on any thread, possibly concurrently:
    /// small documents render on the main thread, larger ones on the render
    /// queue, and a new render can start while an earlier one still runs.
    ///
    /// Closures can't be compared, so every call renders again. The view
    /// keeps the closure until the render after LaTeX is disabled or the
    /// label replaced has landed, so capture the view, or an owner of it,
    /// weakly.
    func enableLaTeX(accessibilityLabel: @escaping @Sendable (String) -> String) {
        LaTeXWarmUp.start()
        installRenderPlugin(
            LaTeXRenderPlugin(accessibilityLabel: accessibilityLabel),
            settings: UUID(),
            firstMeasureLimitBytes: LaTeXWarmUp.firstMeasureLimitBytes
        )
    }

    /// Turns LaTeX off: `$…$` renders as plain text again. Does nothing
    /// when it is off.
    func disableLaTeX() {
        removeRenderPlugin(ofType: LaTeXRenderPlugin.self)
    }

    /// Whether `enableLaTeX` was called since the view was created or LaTeX
    /// last disabled.
    var isLaTeXEnabled: Bool {
        hasRenderPlugin(ofType: LaTeXRenderPlugin.self)
    }
}

/// Registers RaTeX's fonts off the main thread, once per process, so a
/// later first render on the main thread doesn't pay for it. Registration
/// takes a lock and is what every render's first typeset does anyway.
private enum LaTeXWarmUp {
    private static let once: Void = {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = RaTeXFontLoader.ensureLoaded()
        }
    }()

    static func start() {
        _ = once
    }

    /// The empty view's first-measurement sync limit while LaTeX is on.
    /// Formulas that miss the typesetting cache cost about 6 µs a byte
    /// (Release, simulator), three times a table, so this keeps a cell's
    /// first measurement near the same 4 ms.
    static let firstMeasureLimitBytes = 640
}
