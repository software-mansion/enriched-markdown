import UIKit
import XCTest
@testable import EnrichedMarkdown
@testable import EnrichedMarkdownLaTeX
@testable import EnrichedMarkdownSyntaxHighlighting

/// Which threads a label closure ran on.
private final class ThreadLog: @unchecked Sendable {
    private let lock = NSLock()
    private var main = 0
    private var background = 0

    func record() {
        lock.lock()
        defer { lock.unlock() }
        if Thread.isMainThread { main += 1 } else { background += 1 }
    }

    var counts: (main: Int, background: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (main, background)
    }
}

/// Plugin calls between renders: what renders, what doesn't, and what a
/// render running in the background ends up showing.
@MainActor
final class EnrichedMarkdownViewPluginUpdateTests: XCTestCase {
    private let width: CGFloat = 390

    /// About 6 KB: renders in the background.
    private let largeMath = (1...60)
        .map { "Paragraph \($0) with $x_{\($0)}$, long enough to wrap twice on a phone screen." }
        .joined(separator: "\n\n")

    // MARK: - Helpers

    private func makeView(_ markdown: String) -> EnrichedMarkdownView {
        let view = EnrichedMarkdownView()
        view.markdown = markdown
        return view
    }

    private func measure(_ view: EnrichedMarkdownView) {
        _ = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }

    /// Lets every pending flush run and every render land.
    private func settle(_ view: EnrichedMarkdownView) {
        let deadline = Date(timeIntervalSinceNow: 10)
        repeat {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        } while (view.inFlightInputs != nil || view.needsRender) && Date() < deadline
        XCTAssertNil(view.inFlightInputs, "render never landed")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }

    private func renderCount(_ view: EnrichedMarkdownView) -> Int {
        view.syncRenderCount + view.asyncRenderCount
    }

    private func firstLabel(_ view: EnrichedMarkdownView) -> String? {
        mathAttachments(in: view.controller.attributedText).first?.accessibilityLabel
    }

    private func shown(_ markdown: String, labelled template: String) -> EnrichedMarkdownView {
        let view = makeView(markdown)
        view.enableLaTeX(accessibilityLabel: template)
        measure(view)
        settle(view)
        return view
    }

    // MARK: - Changes that undo themselves

    func testEnableThenDisableInOneTurnRendersNothing() {
        let view = makeView("Inline $x^2$")
        measure(view)
        settle(view)
        let renders = renderCount(view)

        view.enableLaTeX()
        view.disableLaTeX()
        settle(view)
        XCTAssertEqual(renderCount(view), renders)
        XCTAssertTrue(mathAttachments(in: view.controller.attributedText).isEmpty)
    }

    func testLabelChangedAndBackInOneTurnRendersNothing() {
        let view = shown("$x^2$", labelled: "A {latex}")
        let renders = renderCount(view)

        view.enableLaTeX(accessibilityLabel: "B {latex}")
        view.enableLaTeX(accessibilityLabel: "A {latex}")
        settle(view)
        XCTAssertEqual(renderCount(view), renders)
        XCTAssertEqual(firstLabel(view), "A x^2")
    }

    /// Changed back while the new label's render runs: the running render
    /// is dropped and nothing new starts.
    func testLabelChangedBackDuringItsRenderCancelsIt() {
        let view = shown(largeMath, labelled: "A {latex}")
        let renders = renderCount(view)

        view.enableLaTeX(accessibilityLabel: "B {latex}")
        view.renderPendingChange(.runLoop)
        XCTAssertNotNil(view.inFlightInputs)

        view.enableLaTeX(accessibilityLabel: "A {latex}")
        view.renderPendingChange(.runLoop)
        XCTAssertNil(view.inFlightInputs)
        settle(view)
        XCTAssertEqual(renderCount(view), renders + 1)
        XCTAssertEqual(firstLabel(view), "A x_{1}")
    }

    /// Changed back while the new label's render runs: the render is dropped
    /// at once, not at the next flush, since its completion may already be
    /// queued ahead of that flush and would show the new label.
    func testLabelChangedBackDropsItsRenderAtOnce() {
        let view = shown(largeMath, labelled: "A {latex}")

        view.enableLaTeX(accessibilityLabel: "B {latex}")
        view.renderPendingChange(.runLoop)
        XCTAssertNotNil(view.inFlightInputs)
        view.enableLaTeX(accessibilityLabel: "A {latex}")

        XCTAssertTrue(view.inFlightInputs == nil, "the stale render is dropped before its completion can run")
        settle(view)
        XCTAssertEqual(firstLabel(view), "A x_{1}")
    }

    /// Disabling LaTeX while a render with it runs drops that render at once:
    /// math must not appear after the plugin is gone. (The plugin types in
    /// the inputs differ here, so the input comparison alone catches it.)
    func testDisablingLaTeXDropsARunningRenderAtOnce() {
        let view = makeView(largeMath)
        measure(view)
        settle(view)

        view.enableLaTeX()
        view.renderPendingChange(.runLoop)
        XCTAssertNotNil(view.inFlightInputs)
        view.disableLaTeX()

        XCTAssertTrue(view.inFlightInputs == nil, "the stale render is dropped before its completion can run")
        settle(view)
        XCTAssertTrue(mathAttachments(in: view.controller.attributedText).isEmpty)
    }

    // MARK: - Background renders

    func testLabelChangeDuringABackgroundRenderShowsTheNewLabel() {
        let view = shown(largeMath, labelled: "A {latex}")
        XCTAssertGreaterThan(view.asyncRenderCount, 0)

        view.enableLaTeX(accessibilityLabel: "B {latex}")
        view.renderPendingChange(.runLoop)
        XCTAssertNotNil(view.inFlightInputs)
        view.enableLaTeX(accessibilityLabel: "C {latex}")
        settle(view)
        XCTAssertEqual(firstLabel(view), "C x_{1}")
    }

    func testClosureLabelOnABackgroundRender() {
        let log = ThreadLog()
        let view = makeView(largeMath)
        view.enableLaTeX { latex in
            log.record()
            return "Formula \(latex)"
        }
        measure(view)
        XCTAssertEqual(view.asyncRenderCount, 1)
        settle(view)

        XCTAssertEqual(firstLabel(view), "Formula x_{1}")
        XCTAssertEqual(log.counts.main, 0)
        XCTAssertGreaterThan(log.counts.background, 0)
    }

    // MARK: - Combined changes

    /// The resolution change is a tint change, which reaches the theme's
    /// `.tint` links. (Not dark mode: math in a dark config falls back to
    /// text in the shared renderer, for both APIs.)
    func testPluginAndResolutionChangeBeforeTheFlushRenderOnce() {
        let view = shown("Inline $x^2$ and a [link](https://example.com).", labelled: "A {latex}")
        let config = { MarkdownStyleConfiguration.resolve(layers: [.default, .latexDefault], traitCollection: view.traitCollection) }
        let lightConfig = config()
        let renders = renderCount(view)

        view.enableLaTeX(accessibilityLabel: "B {latex}")
        view.tintColor = .systemRed
        settle(view)

        XCTAssertEqual(renderCount(view), renders + 1)
        XCTAssertEqual(firstLabel(view), "B x^2")
        XCTAssertNotEqual(config(), lightConfig)
        XCTAssertEqual(view.lastAppliedInputs?.config, config())
    }

    func testLaTeXAndHighlightingOnOneView() {
        let view = makeView("Math $x^2$.\n\n```python\ndef f():\n    return 1\n```")
        view.enableSyntaxHighlighting()
        view.enableLaTeX()
        measure(view)

        XCTAssertEqual(view.renderPlugins.map { String(describing: type(of: $0)) }, ["SyntaxHighlightingPlugin", "LaTeXRenderPlugin"])
        XCTAssertEqual(mathAttachments(in: view.controller.attributedText).count, 1)
        let config = MarkdownStyleConfiguration.resolve(
            layers: [.default, .syntaxHighlightingDefault, .latexDefault],
            traitCollection: view.traitCollection
        )
        XCTAssertEqual(view.lastAppliedInputs?.config, config)
        let text = view.controller.attributedText
        let keywordRange = (text.string as NSString).range(of: "def")
        let keywordColor = text.attribute(.foregroundColor, at: keywordRange.location, effectiveRange: nil) as? UIColor
        XCTAssertEqual(keywordColor, config.syntaxHighlight.colors[.keyword])

        view.disableSyntaxHighlighting()
        measure(view)
        XCTAssertEqual(view.renderPlugins.map { String(describing: type(of: $0)) }, ["LaTeXRenderPlugin"])
        XCTAssertEqual(mathAttachments(in: view.controller.attributedText).count, 1)
    }
}
