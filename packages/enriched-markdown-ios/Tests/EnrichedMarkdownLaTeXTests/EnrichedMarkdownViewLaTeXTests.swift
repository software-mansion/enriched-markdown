import UIKit
import XCTest
@testable import EnrichedMarkdown
@testable import EnrichedMarkdownLaTeX

/// A plugin of another type, for ordering and theme layering.
private struct MarkerPlugin: MarkdownRenderPlugin {
    var defaultTheme: MarkdownTheme? {
        MarkdownTheme { MathBlock().padding(30) }
    }
}

@MainActor
final class EnrichedMarkdownViewLaTeXTests: XCTestCase {
    private let width: CGFloat = 390

    // MARK: - Helpers

    private func makeView(_ markdown: String) -> EnrichedMarkdownView {
        let view = EnrichedMarkdownView()
        view.markdown = markdown
        return view
    }

    /// Asks for a size, which renders a small pending change on the spot.
    @discardableResult
    private func measure(_ view: EnrichedMarkdownView) -> CGFloat {
        view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    private func spin(until condition: () -> Bool, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while !condition(), Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        return condition()
    }

    private func settle(_ view: EnrichedMarkdownView) {
        XCTAssertTrue(spin { view.inFlightInputs == nil && !view.needsRender }, "render never landed")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }

    private func pluginOrder(_ view: EnrichedMarkdownView) -> [String] {
        view.renderPlugins.map { String(describing: type(of: $0)) }
    }

    private func renderCount(_ view: EnrichedMarkdownView) -> Int {
        view.syncRenderCount + view.asyncRenderCount
    }

    private func shownMath(_ view: EnrichedMarkdownView) -> [MathAttachment] {
        mathAttachments(in: view.controller.attributedText)
    }

    private func appliedConfig(_ view: EnrichedMarkdownView) -> MarkdownStyleConfiguration? {
        view.lastAppliedInputs?.config
    }

    private func resolved(_ layers: [MarkdownTheme], for view: EnrichedMarkdownView) -> MarkdownStyleConfiguration {
        MarkdownStyleConfiguration.resolve(layers: layers, traitCollection: view.traitCollection)
    }

    // MARK: - Rendering

    func testEnableLaTeXRendersMath() {
        let view = makeView("Inline $x^2$ and $$\\frac{a}{b}$$")
        XCTAssertFalse(view.isLaTeXEnabled)
        view.enableLaTeX()
        XCTAssertTrue(view.isLaTeXEnabled)

        XCTAssertGreaterThan(measure(view), 0)
        XCTAssertEqual(shownMath(view).count, 2)
        XCTAssertFalse(view.controller.attributedText.string.contains("$"))
    }

    func testWithoutLaTeXDollarsStayText() {
        let view = makeView("Inline $x^2$")
        measure(view)
        XCTAssertTrue(shownMath(view).isEmpty)
        XCTAssertTrue(view.controller.attributedText.string.contains("$x^2$"))
    }

    func testDefaultLabelSpeaksTheFormula() {
        let view = makeView("$x^2$")
        view.enableLaTeX()
        measure(view)
        XCTAssertEqual(shownMath(view).first?.accessibilityLabel, LaTeXRenderPlugin.label(template: "Math: {speech}")("x^2"))
    }

    func testDisableLaTeXRendersPlainTextAgain() {
        let view = makeView("Inline $x^2$")
        view.enableLaTeX()
        measure(view)
        XCTAssertEqual(shownMath(view).count, 1)

        view.disableLaTeX()
        XCTAssertFalse(view.isLaTeXEnabled)
        XCTAssertTrue(view.renderPluginSettings.isEmpty)
        measure(view)
        XCTAssertTrue(shownMath(view).isEmpty)
        XCTAssertTrue(view.controller.attributedText.string.contains("$x^2$"))
    }

    func testDisableWhenOffRendersNothing() {
        let view = makeView("Inline $x^2$")
        measure(view)
        settle(view)
        let renders = renderCount(view)

        view.disableLaTeX()
        XCTAssertFalse(view.needsRender)
        settle(view)
        XCTAssertEqual(renderCount(view), renders)
    }

    // MARK: - Labels

    func testClosureLabel() {
        let view = makeView("$x^2$")
        view.enableLaTeX { "Formula \($0)" }
        measure(view)
        XCTAssertEqual(shownMath(view).first?.accessibilityLabel, "Formula x^2")
    }

    func testClosureLabelAlwaysRenders() {
        let view = makeView("$x^2$")
        view.enableLaTeX { "First \($0)" }
        measure(view)
        settle(view)
        let renders = renderCount(view)

        view.enableLaTeX { "Second \($0)" }
        measure(view)
        XCTAssertEqual(renderCount(view), renders + 1)
        XCTAssertEqual(shownMath(view).first?.accessibilityLabel, "Second x^2")
    }

    /// The view drops the label closure once the render after it was
    /// replaced or LaTeX disabled has landed. The renderer graph itself
    /// leaks on `main` (a factory and renderer retain cycle), which keeps
    /// the closure alive for any render, SwiftUI's too; the fix is on its
    /// own branch, `fix/ios-renderer-factory-leak`. Until it lands this
    /// failure is expected, and the strict expectation fails once it passes.
    func testClosureLabelIsReleasedAfterDisableAndReplacement() {
        XCTExpectFailure("renderer graph leak on main, fixed in fix/ios-renderer-factory-leak", strict: true)
        final class Owner: Sendable {}
        for replaces in [false, true] {
            let view = makeView("$x^2$")
            weak var released: Owner?
            autoreleasepool {
                let owner = Owner()
                released = owner
                view.enableLaTeX { [owner] in _ = owner; return "Formula \($0)" }
                measure(view)
                settle(view)
            }
            XCTAssertNotNil(released, "kept while it is the label")

            autoreleasepool {
                if replaces { view.enableLaTeX(accessibilityLabel: "Plain") } else { view.disableLaTeX() }
                measure(view)
                settle(view)
            }

            XCTAssertNil(released, replaces ? "replaced" : "disabled")
        }
    }

    /// With LaTeX on, an empty view's first measurement renders on the main
    /// thread only up to LaTeX's lower limit; above it, in the background.
    func testLaTeXLowersTheFirstMeasurementLimit() {
        let limit = 640
        XCTAssertLessThan(limit, EnrichedMarkdownView.defaultFirstMeasureSyncThresholdBytes)
        let under = makeView(Self.latexFixture(bytes: limit - 32))
        under.enableLaTeX()
        measure(under)
        XCTAssertEqual(under.syncRenderCount, 1)

        let over = makeView(Self.latexFixture(bytes: limit + 64))
        over.enableLaTeX()
        measure(over)
        XCTAssertEqual(over.syncRenderCount, 0)
        XCTAssertEqual(over.asyncRenderCount, 1)

        over.disableLaTeX()
        let plain = makeView(Self.latexFixture(bytes: limit + 64))
        measure(plain)
        XCTAssertEqual(plain.syncRenderCount, 1, "without LaTeX the normal first-measurement limit applies")
    }

    /// The first measurement takes over a background render a flush started
    /// only within LaTeX's lower limit; above it the render stays in the
    /// background and the measurement reports the empty height.
    func testFirstMeasurementTakeoverHonoursTheLaTeXLimit() {
        let under = makeView(Self.latexFixture(bytes: 500))
        under.enableLaTeX()
        under.renderPendingChange(.runLoop)
        XCTAssertEqual(under.asyncRenderCount, 1, "precondition: over 384 B, so the flush renders in the background")
        XCTAssertGreaterThan(measure(under), 0)
        XCTAssertEqual(under.syncRenderCount, 1)

        let over = makeView(Self.latexFixture(bytes: 1000))
        over.enableLaTeX()
        over.renderPendingChange(.runLoop)
        XCTAssertEqual(measure(over), 0)
        XCTAssertEqual(over.syncRenderCount, 0)
        settle(over)
        XCTAssertGreaterThan(shownMath(over).count, 10)
    }

    /// A label change moves LaTeX after the other plugins, as SwiftUI does
    /// when the modifier is applied again.
    func testLabelChangeMovesLaTeXLast() {
        let view = makeView("$x^2$")
        view.enableLaTeX(accessibilityLabel: "A")
        view.installRenderPlugin(MarkerPlugin())
        XCTAssertEqual(pluginOrder(view), ["LaTeXRenderPlugin", "MarkerPlugin"])

        view.enableLaTeX(accessibilityLabel: "B")

        XCTAssertEqual(pluginOrder(view), ["MarkerPlugin", "LaTeXRenderPlugin"])
    }

    func testLabelChangeAloneRenders() {
        let view = makeView("$x^2$")
        view.enableLaTeX(accessibilityLabel: "A {latex}")
        measure(view)
        settle(view)
        let renders = renderCount(view)

        view.enableLaTeX(accessibilityLabel: "B {latex}")
        XCTAssertTrue(view.needsRender)
        measure(view)
        XCTAssertEqual(renderCount(view), renders + 1)
        XCTAssertEqual(shownMath(view).first?.accessibilityLabel, "B x^2")
    }

    func testRepeatCallWithSameLabelRendersNothing() {
        let view = makeView("$x^2$")
        view.enableLaTeX(accessibilityLabel: "A {latex}")
        measure(view)
        settle(view)
        let renders = renderCount(view)

        view.enableLaTeX(accessibilityLabel: "A {latex}")
        XCTAssertFalse(view.needsRender)
        settle(view)
        XCTAssertEqual(renderCount(view), renders)
    }

    func testStringLabelAfterClosureRenders() {
        let view = makeView("$x^2$")
        view.enableLaTeX { "Closure \($0)" }
        measure(view)
        settle(view)

        view.enableLaTeX()
        XCTAssertTrue(view.needsRender)
        measure(view)
        XCTAssertEqual(shownMath(view).first?.accessibilityLabel, LaTeXRenderPlugin.label(template: "Math: {speech}")("x^2"))
    }

    /// A label change on a large document renders in the background; a task
    /// toggle drops that render, and the re-scheduled one still carries the
    /// new label even though plugins compare by type.
    func testLabelChangeSurvivesAToggleDuringItsRender() {
        let body = (1...60).map { "Paragraph \($0) with $x_{\($0)}$, long enough to wrap twice on a phone screen." }
        let view = makeView((["- [ ] Task"] + body).joined(separator: "\n\n"))
        view.enableLaTeX(accessibilityLabel: "A {latex}")
        measure(view)
        settle(view)
        XCTAssertGreaterThan(view.asyncRenderCount, 0)

        view.enableLaTeX(accessibilityLabel: "B {latex}")
        // Starts the background render; it can't land before the toggle,
        // which runs in the same main-queue turn.
        view.renderPendingChange(.runLoop)
        XCTAssertNotNil(view.inFlightInputs)
        view.controller.applyTaskListToggle(index: 0, checked: true, config: view.textView.styleConfig)
        settle(view)

        XCTAssertEqual(shownMath(view).first?.accessibilityLabel, "B x_{1}")
        XCTAssertTrue(view.renderedMarkdown.hasPrefix("- [x] Task"))
    }

    // MARK: - Plugin order

    func testEnablingAgainMovesThePluginToTheEnd() {
        let view = makeView("$x$")
        view.installRenderPlugin(MarkerPlugin())
        view.enableLaTeX(accessibilityLabel: "A")
        XCTAssertEqual(pluginOrder(view), ["MarkerPlugin", "LaTeXRenderPlugin"])

        view.installRenderPlugin(MarkerPlugin())
        XCTAssertEqual(pluginOrder(view), ["LaTeXRenderPlugin", "MarkerPlugin"])

        view.enableLaTeX(accessibilityLabel: "B")
        XCTAssertEqual(pluginOrder(view), ["MarkerPlugin", "LaTeXRenderPlugin"])

        // Unchanged settings leave the list alone.
        view.installRenderPlugin(MarkerPlugin())
        view.enableLaTeX(accessibilityLabel: "B")
        XCTAssertEqual(pluginOrder(view), ["LaTeXRenderPlugin", "MarkerPlugin"])
    }

    func testPluginDefaultsLayerInPluginOrder() {
        let view = makeView("$$x$$")
        view.enableLaTeX()
        view.installRenderPlugin(MarkerPlugin())
        measure(view)
        // The marker's padding (30) is above `.latexDefault`'s (12).
        XCTAssertEqual(appliedConfig(view)?.mathBlock.padding, 30)
        XCTAssertEqual(appliedConfig(view), resolved([.default, .latexDefault, MarkerPlugin().defaultTheme!], for: view))
    }

    // MARK: - Theme layering

    private let appTheme = MarkdownTheme { MathBlock().font(size: 31) }

    func testLaTeXDefaultsSitBelowAppThemes() {
        let view = makeView("$$x$$")
        view.themes = [appTheme]
        view.enableLaTeX()
        measure(view)

        XCTAssertEqual(appliedConfig(view)?.mathBlock.fontSize, 31)
        XCTAssertEqual(appliedConfig(view)?.mathBlock.padding, 12)
        XCTAssertEqual(appliedConfig(view), resolved([.default, .latexDefault, appTheme], for: view))
    }

    func testWithoutDefaultThemeLaTeXDefaultsStayBelowEveryAppTheme() {
        let view = makeView("$$x$$")
        view.usesDefaultTheme = false
        view.themes = [appTheme, MarkdownTheme { Paragraph().font(size: 15) }]
        view.enableLaTeX()
        measure(view)

        // SwiftUI's `min(1, count)` would put `.latexDefault` above the first
        // app theme, and its 20 pt would win.
        XCTAssertEqual(appliedConfig(view)?.mathBlock.fontSize, 31)
        XCTAssertEqual(appliedConfig(view), resolved([.latexDefault] + view.themes, for: view))
    }

    func testWithoutDefaultThemeOrAppThemesLaTeXDefaultsApply() {
        let view = makeView("$$x$$")
        view.usesDefaultTheme = false
        view.enableLaTeX()
        measure(view)
        XCTAssertEqual(appliedConfig(view)?.mathBlock.fontSize, 20)
        XCTAssertEqual(appliedConfig(view), resolved([.latexDefault], for: view))
    }

    // MARK: - Sync threshold

    /// Formulas typeset with RaTeX, about as dense as math prose gets: the
    /// slowest content per byte with LaTeX on.
    static func latexFixture(bytes: Int) -> String {
        let formulas = ["$x^2 + y^2 = r^2$", "$\\frac{a}{b}$", "$\\sqrt{2}$", "$\\sum_{i=1}^{n} i$", "$e^{i\\pi}$"]
        var text = ""
        var index = 0
        while text.utf8.count < bytes {
            text += (text.isEmpty ? "" : " ") + "Then \(formulas[index % formulas.count])."
            index += 1
        }
        return text
    }

    func testLaTeXFixtureUnderTheThresholdRendersWhileMeasuring() {
        let fixture = Self.latexFixture(bytes: EnrichedMarkdownView.defaultSyncRenderThresholdBytes - 32)
        XCTAssertLessThanOrEqual(fixture.utf8.count, EnrichedMarkdownView.defaultSyncRenderThresholdBytes)
        let view = makeView(fixture)
        view.enableLaTeX()

        let height = measure(view)
        XCTAssertEqual(view.syncRenderCount, 1)
        XCTAssertEqual(view.asyncRenderCount, 0)
        XCTAssertGreaterThan(height, 0)
        XCTAssertGreaterThan(shownMath(view).count, 10)
    }

    /// Over the first-measurement limit, which an empty view's first
    /// measurement uses, so the view renders in the background.
    func testLaTeXFixtureOverTheThresholdRendersInTheBackground() {
        let fixture = Self.latexFixture(bytes: EnrichedMarkdownView.defaultFirstMeasureSyncThresholdBytes + 64)
        let view = makeView(fixture)
        view.enableLaTeX()

        measure(view)
        XCTAssertEqual(view.syncRenderCount, 0)
        XCTAssertEqual(view.asyncRenderCount, 1)
        settle(view)
        XCTAssertGreaterThan(shownMath(view).count, 10)
    }
}
