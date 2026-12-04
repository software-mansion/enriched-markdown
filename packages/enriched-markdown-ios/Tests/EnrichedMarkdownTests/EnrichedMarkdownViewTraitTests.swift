import SwiftUI
import UIKit
import XCTest
@_spi(UIKit) @testable import EnrichedMarkdown

/// Trait, tint and direction changes after the first render.
@MainActor
final class EnrichedMarkdownViewTraitTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    /// A view pinned in a window, rendered and laid out.
    private func shownView(_ markdown: String = ViewFixtures.medium, themes: [MarkdownTheme] = []) -> EnrichedMarkdownView {
        let window = makeWindow()
        self.window = window
        let view = EnrichedMarkdownView(markdown: markdown)
        view.themes = themes
        pin(view, in: window)
        window.layoutIfNeeded()
        spinRunLoop()
        return view
    }

    /// Lets trait changes propagate, then lays out and runs the run loop.
    private func settle(_ view: EnrichedMarkdownView) {
        window?.layoutIfNeeded()
        spinRunLoop()
        window?.layoutIfNeeded()
    }

    private func expectedConfig(_ view: EnrichedMarkdownView, themes: [MarkdownTheme] = []) -> MarkdownStyleConfiguration {
        MarkdownStyleConfiguration.resolve(layers: [.default] + themes, traitCollection: view.traitCollection)
    }

    private func color(of text: String, in view: EnrichedMarkdownView) -> UIColor? {
        let shown = view.controller.attributedText
        let location = (shown.string as NSString).range(of: text).location
        guard location != NSNotFound else { return nil }
        return shown.attribute(.foregroundColor, at: location, effectiveRange: nil) as? UIColor
    }

    private func assertHeightMatchesTraits(
        _ view: EnrichedMarkdownView,
        _ markdown: String = ViewFixtures.medium,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let expected = referenceHeight(markdown, width: view.bounds.width, traits: view.traitCollection)
        XCTAssertEqual(view.frame.height, expected, accuracy: 0.5, file: file, line: line)
    }

    // MARK: - Trait changes

    func testDarkModeChangeRendersAgain() {
        let view = shownView()
        let renders = view.renderCount
        let lightColor = view.textView.styleConfig.paragraph.foregroundColor

        window!.overrideUserInterfaceStyle = .dark
        settle(view)

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(view.traitCollection.userInterfaceStyle, .dark)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view))
        XCTAssertNotEqual(view.textView.styleConfig.paragraph.foregroundColor, lightColor)
        XCTAssertEqual(color(of: "paragraph", in: view), expectedConfig(view).paragraph.foregroundColor)
        assertHeightMatchesTraits(view)
    }

    func testContentSizeCategoryChangeRendersAgainAndResizes() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let view = shownView()
        let renders = view.renderCount
        let before = view.frame.height

        window!.traitOverrides.preferredContentSizeCategory = .accessibilityExtraLarge
        settle(view)

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view))
        XCTAssertGreaterThan(view.frame.height, before + 20)
        assertHeightMatchesTraits(view)
    }

    func testIncreasedContrastRendersAgain() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let view = shownView(ViewFixtures.short)
        let renders = view.renderCount
        let normalLink = color(of: "link", in: view)

        window!.traitOverrides.accessibilityContrast = .high
        settle(view)

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view))
        XCTAssertNotEqual(color(of: "link", in: view), normalLink, "the tint has a high-contrast variant")
        assertHeightMatchesTraits(view, ViewFixtures.short)
    }

    func testLayoutDirectionTraitChangeRendersAgain() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let view = shownView("123\n\nHello")
        let renders = view.renderCount
        XCTAssertEqual(writingDirection(of: "123", in: view), .leftToRight)

        window!.traitOverrides.layoutDirection = .rightToLeft
        settle(view)

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(writingDirection(of: "123", in: view), .rightToLeft)
        XCTAssertEqual(writingDirection(of: "Hello", in: view), .leftToRight)
        assertHeightMatchesTraits(view, "123\n\nHello")
    }

    /// Light mode resolves the default theme's colours the same at either
    /// interface level, so the change renders nothing.
    func testTraitChangeThatMakesNoDifferenceDoesNotRender() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let view = shownView()
        let renders = view.renderCount
        let config = view.textView.styleConfig

        window!.traitOverrides.userInterfaceLevel = .elevated
        settle(view)

        XCTAssertEqual(view.traitCollection.userInterfaceLevel, .elevated)
        XCTAssertEqual(expectedConfig(view), config, "precondition: the level changes no colour")
        XCTAssertEqual(view.renderCount, renders)
    }

    func testTraitChangeDuringALargeRenderRestartsItWithTheNewTraits() {
        let window = makeWindow()
        self.window = window
        let view = EnrichedMarkdownView()
        pin(view, in: window)
        view.markdown = ViewFixtures.large
        window.layoutIfNeeded()
        XCTAssertNotNil(view.inFlightInputs)

        window.overrideUserInterfaceStyle = .dark
        settle(view)
        view.awaitRenders(in: self)

        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view))
        XCTAssertEqual(color(of: "Paragraph 1", in: view), expectedConfig(view).paragraph.foregroundColor)
    }

    // MARK: - Moving to a window

    func testOffWindowConfigurationRendersAgainInAWindowWithOtherTraits() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let view = EnrichedMarkdownView(markdown: ViewFixtures.medium)
        let offWindowHeight = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude)).height
        view.frame = CGRect(x: 0, y: 0, width: 300, height: offWindowHeight)
        let renders = view.renderCount
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }

        let window = makeWindow()
        self.window = window
        window.overrideUserInterfaceStyle = .dark
        window.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
        window.rootViewController!.view.addSubview(view)
        XCTAssertTrue(spin(until: { !reported.isEmpty }))
        spinRunLoop()

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view))
        let expected = referenceHeight(ViewFixtures.medium, width: 300, traits: view.traitCollection)
        XCTAssertGreaterThan(expected, offWindowHeight)
        XCTAssertEqual(reported.count, 1)
        XCTAssertEqual(reported.last?.height ?? 0, expected, accuracy: 0.5)
    }

    func testReattachingToTheSameWindowDoesNotRender() {
        let view = shownView()
        let renders = view.renderCount

        view.removeFromSuperview()
        spinRunLoop()
        pin(view, in: window!)
        settle(view)

        XCTAssertEqual(view.renderCount, renders)
    }

    // MARK: - Tint

    func testTintChangeRendersLinksAndCheckboxesAgain() {
        let view = shownView("A [link](https://example.com).\n\n- [x] Done")
        let renders = view.renderCount

        view.tintColor = .systemRed
        settle(view)

        XCTAssertEqual(view.renderCount, renders + 1)
        let red = UIColor.systemRed.resolvedColor(with: view.traitCollection)
        XCTAssertEqual(color(of: "link", in: view), red)
        XCTAssertEqual(view.textView.styleConfig.taskList.checkedColor, red)
        XCTAssertEqual(view.textView.styleConfig.blockquote.borderColor, red)
    }

    func testAncestorTintChangeRendersAgain() {
        let view = shownView(ViewFixtures.short)
        let renders = view.renderCount

        window!.tintColor = .systemGreen
        settle(view)

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(color(of: "link", in: view), UIColor.systemGreen.resolvedColor(with: view.traitCollection))
    }

    func testDimmedTintDoesNotRender() {
        let view = shownView(ViewFixtures.short)
        let renders = view.renderCount
        let link = color(of: "link", in: view)

        window!.rootViewController!.view.tintAdjustmentMode = .dimmed
        settle(view)
        XCTAssertEqual(view.tintAdjustmentMode, .dimmed)
        XCTAssertEqual(view.renderCount, renders, "dimming renders nothing")

        window!.rootViewController!.view.tintAdjustmentMode = .automatic
        settle(view)
        XCTAssertEqual(view.renderCount, renders, "undimming back to the shown tint renders nothing")
        XCTAssertEqual(color(of: "link", in: view), link)
    }

    /// A render that runs while dimmed (here, a theme change) resolves the
    /// dimmed tint; undimming brings the real one back.
    func testUndimmingAfterADimmedRenderRestoresTheTint() {
        let view = shownView(ViewFixtures.short)
        let link = color(of: "link", in: view)
        window!.rootViewController!.view.tintAdjustmentMode = .dimmed
        settle(view)

        view.theme = MarkdownTheme { Paragraph().font(size: 20) }
        settle(view)
        let renders = view.renderCount
        XCTAssertNotEqual(color(of: "link", in: view), link, "resolved while dimmed")

        window!.rootViewController!.view.tintAdjustmentMode = .automatic
        settle(view)
        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(color(of: "link", in: view), link)
    }

    // MARK: - Direction

    func testSemanticContentAttributeMirrorsNeutralText() throws {
        let markdown = "123\n\n> 456\n\n- 789\n- [ ] 0"
        let theme = MarkdownTheme {
            Blockquote().border(Color(UIColor.red), width: 6)
            List().bulletColor(Color(UIColor.blue))
        }
        let view = shownView(markdown, themes: [theme])
        XCTAssertEqual(view.writingDirection, .firstStrong)
        try assertMarkers(of: view, onTheRight: false)
        let renders = view.renderCount

        view.semanticContentAttribute = .forceRightToLeft
        settle(view)

        XCTAssertEqual(view.renderCount, renders + 1)
        for text in ["123", "456", "789", "0"] {
            XCTAssertEqual(writingDirection(of: text, in: view), .rightToLeft, text)
        }
        try assertMarkers(of: view, onTheRight: true)

        view.semanticContentAttribute = .forceRightToLeft
        settle(view)
        XCTAssertEqual(view.renderCount, renders + 1, "setting the same value renders nothing")

        view.semanticContentAttribute = .unspecified
        settle(view)
        XCTAssertEqual(view.renderCount, renders + 2)
        XCTAssertEqual(writingDirection(of: "123", in: view), .leftToRight)
        try assertMarkers(of: view, onTheRight: false)
    }

    // MARK: - Helpers

    private func writingDirection(of text: String, in view: EnrichedMarkdownView) -> NSWritingDirection? {
        let shown = view.controller.attributedText
        let location = (shown.string as NSString).range(of: text).location
        guard location != NSNotFound else { return nil }
        return (shown.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)?.baseWritingDirection
    }

    /// The red blockquote bar and blue bullet sit on the given side, and the
    /// checkbox is tappable on that side only.
    private func assertMarkers(
        of view: EnrichedMarkdownView,
        onTheRight right: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let textView = view.textView
        textView.layoutIfNeeded()
        textView.layer.displayIfNeeded()
        let rows = try renderedRows(size: textView.bounds.size) { textView.layer.render(in: $0) }
        let width = Int(textView.bounds.width)
        func columns(matching test: ([UInt8]) -> Bool) -> [Int] {
            rows.indices.flatMap { row in (0..<width).filter { test(pixel(in: rows, column: $0, row: row)) } }
        }
        let bar = columns { $0[0] > 200 && $0[1] < 60 && $0[2] < 60 }
        let bullet = columns { $0[2] > 200 && $0[0] < 60 && $0[1] < 60 }
        XCTAssertFalse(bar.isEmpty, "no blockquote bar drawn", file: file, line: line)
        XCTAssertFalse(bullet.isEmpty, "no bullet drawn", file: file, line: line)
        let middle = width / 2
        if right {
            XCTAssertGreaterThan(bar.min() ?? 0, middle, "bar", file: file, line: line)
            XCTAssertGreaterThan(bullet.min() ?? 0, middle, "bullet", file: file, line: line)
        } else {
            XCTAssertLessThan(bar.max() ?? width, middle, "bar", file: file, line: line)
            XCTAssertLessThan(bullet.max() ?? width, middle, "bullet", file: file, line: line)
        }

        let checkbox = try XCTUnwrap(checkboxLineY(in: view), file: file, line: line)
        let leading = CGPoint(x: 4, y: checkbox)
        let trailing = CGPoint(x: textView.bounds.width - 4, y: checkbox)
        XCTAssertEqual(textView.taskListHit(at: right ? trailing : leading)?.index, 0, "checkbox side", file: file, line: line)
        XCTAssertNil(textView.taskListHit(at: right ? leading : trailing), "opposite side", file: file, line: line)
    }

    /// The middle of the task item's line, in text view coordinates.
    private func checkboxLineY(in view: EnrichedMarkdownView) -> CGFloat? {
        let textView = view.textView
        let shown = textView.textStorage.string as NSString
        let range = shown.range(of: "0", options: .backwards)
        guard range.location != NSNotFound,
              let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
              let end = textView.position(from: start, offset: range.length),
              let textRange = textView.textRange(from: start, to: end)
        else { return nil }
        return textView.firstRect(for: textRange).midY
    }
}
