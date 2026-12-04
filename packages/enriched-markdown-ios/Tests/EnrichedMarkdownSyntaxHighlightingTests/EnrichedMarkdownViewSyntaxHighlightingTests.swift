import SwiftUI
import UIKit
import XCTest
@testable import EnrichedMarkdown
@testable import EnrichedMarkdownSyntaxHighlighting

/// A plugin of another type, for ordering and theme layering.
private struct MarkerPlugin: MarkdownRenderPlugin {
    static let keywordColor = UIColor(red: 0, green: 1, blue: 0, alpha: 1)

    var defaultTheme: MarkdownTheme? {
        MarkdownTheme { SyntaxToken(.keyword).foregroundStyle(Color(uiColor: Self.keywordColor)) }
    }
}

@MainActor
final class EnrichedMarkdownViewSyntaxHighlightingTests: XCTestCase {
    private let width: CGFloat = 390
    private let markdown = "```python\ndef f():\n    return 1\n```"
    private let appKeywordColor = UIColor(red: 0, green: 0, blue: 1, alpha: 1)
    private var appTheme: MarkdownTheme {
        MarkdownTheme { SyntaxToken(.keyword).foregroundStyle(Color(uiColor: appKeywordColor)) }
    }

    // MARK: - Helpers

    private func makeView() -> EnrichedMarkdownView {
        let view = EnrichedMarkdownView()
        view.markdown = markdown
        return view
    }

    private func measure(_ view: EnrichedMarkdownView) {
        _ = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }

    private func settle(_ view: EnrichedMarkdownView) {
        let deadline = Date(timeIntervalSinceNow: 10)
        while view.inFlightInputs != nil || view.needsRender, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        XCTAssertNil(view.inFlightInputs, "render never landed")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }

    private func pluginOrder(_ view: EnrichedMarkdownView) -> [String] {
        view.renderPlugins.map { String(describing: type(of: $0)) }
    }

    private func renderCount(_ view: EnrichedMarkdownView) -> Int {
        view.syncRenderCount + view.asyncRenderCount
    }

    private func keywordColor(_ view: EnrichedMarkdownView) -> UIColor? {
        view.controller.attributedText.foregroundColor(of: "def")
    }

    private func codeColor(_ view: EnrichedMarkdownView) -> UIColor? {
        view.controller.attributedText.foregroundColor(of: "f()")
    }

    private func appliedConfig(_ view: EnrichedMarkdownView) -> MarkdownStyleConfiguration? {
        view.lastAppliedInputs?.config
    }

    private func resolved(_ layers: [MarkdownTheme], for view: EnrichedMarkdownView) -> MarkdownStyleConfiguration {
        MarkdownStyleConfiguration.resolve(layers: layers, traitCollection: view.traitCollection)
    }

    // MARK: - Rendering

    func testEnableHighlightsCode() {
        let view = makeView()
        XCTAssertFalse(view.isSyntaxHighlightingEnabled)
        view.enableSyntaxHighlighting()
        XCTAssertTrue(view.isSyntaxHighlightingEnabled)
        measure(view)

        let expected = highlightingConfig(style: view.traitCollection.userInterfaceStyle).syntaxHighlight.colors[.keyword]
        XCTAssertNotNil(expected)
        XCTAssertEqual(hex(keywordColor(view)), hex(expected))
    }

    func testWithoutHighlightingCodeHasOneColor() {
        let view = makeView()
        measure(view)
        XCTAssertEqual(keywordColor(view), codeColor(view))
    }

    func testDisableRemovesTheColors() {
        let view = makeView()
        view.enableSyntaxHighlighting()
        measure(view)
        XCTAssertNotEqual(keywordColor(view), codeColor(view))

        view.disableSyntaxHighlighting()
        XCTAssertFalse(view.isSyntaxHighlightingEnabled)
        XCTAssertTrue(view.needsRender)
        measure(view)
        XCTAssertEqual(keywordColor(view), codeColor(view))
    }

    func testRepeatEnableRendersNothing() {
        let view = makeView()
        view.enableSyntaxHighlighting()
        measure(view)
        settle(view)
        let renders = renderCount(view)
        let revision = view.pluginRevision

        view.enableSyntaxHighlighting()
        XCTAssertFalse(view.needsRender)
        XCTAssertEqual(view.pluginRevision, revision)
        settle(view)
        XCTAssertEqual(renderCount(view), renders)
    }

    func testDisableWhenOffRendersNothing() {
        let view = makeView()
        measure(view)
        settle(view)
        let renders = renderCount(view)

        view.disableSyntaxHighlighting()
        XCTAssertFalse(view.needsRender)
        settle(view)
        XCTAssertEqual(renderCount(view), renders)
    }

    // MARK: - Plugin order

    func testEnablingAppendsAfterOtherPlugins() {
        let view = makeView()
        view.installRenderPlugin(MarkerPlugin())
        view.enableSyntaxHighlighting()
        XCTAssertEqual(pluginOrder(view), ["MarkerPlugin", "SyntaxHighlightingPlugin"])

        view.disableSyntaxHighlighting()
        view.installRenderPlugin(MarkerPlugin())
        view.enableSyntaxHighlighting()
        XCTAssertEqual(pluginOrder(view), ["MarkerPlugin", "SyntaxHighlightingPlugin"])
    }

    func testPluginDefaultsLayerInPluginOrder() {
        let view = makeView()
        view.enableSyntaxHighlighting()
        view.installRenderPlugin(MarkerPlugin())
        measure(view)
        XCTAssertEqual(hex(keywordColor(view)), hex(MarkerPlugin.keywordColor))

        view.disableSyntaxHighlighting()
        view.enableSyntaxHighlighting()
        measure(view)
        // Highlighting's defaults are now above the marker's.
        let expected = highlightingConfig(style: view.traitCollection.userInterfaceStyle).syntaxHighlight.colors[.keyword]
        XCTAssertEqual(hex(keywordColor(view)), hex(expected))
    }

    // MARK: - Theme layering

    func testDefaultsSitBelowAppThemes() {
        let view = makeView()
        view.theme = appTheme
        view.enableSyntaxHighlighting()
        measure(view)

        XCTAssertEqual(hex(keywordColor(view)), hex(appKeywordColor))
        XCTAssertEqual(appliedConfig(view), resolved([.default, .syntaxHighlightingDefault, appTheme], for: view))
    }

    func testWithoutDefaultThemeDefaultsStayBelowEveryAppTheme() {
        let view = makeView()
        view.usesDefaultTheme = false
        view.themes = [appTheme, MarkdownTheme { Paragraph().font(size: 15) }]
        view.enableSyntaxHighlighting()
        measure(view)

        // SwiftUI's `min(1, count)` would put the defaults above the first
        // app theme, so GitHub's keyword colour would win.
        XCTAssertEqual(hex(keywordColor(view)), hex(appKeywordColor))
        XCTAssertEqual(appliedConfig(view), resolved([.syntaxHighlightingDefault] + view.themes, for: view))
    }

    func testWithoutDefaultThemeOrAppThemesDefaultsApply() {
        let view = makeView()
        view.usesDefaultTheme = false
        view.enableSyntaxHighlighting()
        measure(view)
        XCTAssertEqual(appliedConfig(view), resolved([.syntaxHighlightingDefault], for: view))
    }

    // MARK: - Sync threshold

    func testHighlightedCodeUnderTheThresholdRendersWhileMeasuring() {
        var code = "```javascript\n"
        while code.utf8.count < EnrichedMarkdownView.defaultSyncRenderThresholdBytes - 48 {
            code += "const value = compute(42, 'text'); // note\n"
        }
        code += "```"
        XCTAssertLessThanOrEqual(code.utf8.count, EnrichedMarkdownView.defaultSyncRenderThresholdBytes)
        let view = EnrichedMarkdownView()
        view.markdown = code
        view.enableSyntaxHighlighting()

        measure(view)
        XCTAssertEqual(view.syncRenderCount, 1)
        XCTAssertEqual(view.asyncRenderCount, 0)
        XCTAssertNotEqual(view.controller.attributedText.foregroundColor(of: "const"), view.controller.attributedText.foregroundColor(of: "value"))
    }
}
