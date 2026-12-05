import UIKit
import XCTest
@testable import EnrichedMarkdown

/// `renderIfNeeded()`: the synchronous escape hatch for exact heights.
@MainActor
final class EnrichedMarkdownViewRenderIfNeededTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    func testRendersALargeDocumentAtOnceWithoutACallback() {
        let view = EnrichedMarkdownView()
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 0)
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }
        view.markdown = ViewFixtures.large

        view.renderIfNeeded()

        XCTAssertEqual(view.syncRenderCount, 1)
        XCTAssertEqual(view.asyncRenderCount, 0)
        XCTAssertTrue(view.shownString.contains("Section 60"))
        let height = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude)).height
        XCTAssertEqual(height, referenceHeight(ViewFixtures.large, width: 300, traits: view.traitCollection), accuracy: 0.5)
        spinRunLoop(0.3)
        XCTAssertTrue(reported.isEmpty, "\(reported)")
        XCTAssertEqual(view.renderCount, 1)
    }

    /// Rendered before the view has any width, the result becomes the
    /// host's baseline when it next measures: applying that size and laying
    /// out calls nothing back.
    func testWidthlessRenderThenMeasureAndLayoutDoesNotCallBack() {
        let view = EnrichedMarkdownView()
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }
        view.markdown = ViewFixtures.large

        view.renderIfNeeded()
        XCTAssertNil(view.layoutWidth, "precondition: rendered without a width")
        view.frame.size = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        view.layoutIfNeeded()
        spinRunLoop(0.3)

        XCTAssertEqual(view.frame.height, referenceHeight(ViewFixtures.large, width: 300, traits: view.traitCollection), accuracy: 0.5)
        XCTAssertTrue(reported.isEmpty, "\(reported)")
        XCTAssertEqual(view.renderCount, 1)
    }

    /// A background render already running is replaced, and never lands.
    func testReplacesARenderInFlight() {
        let window = makeWindow()
        self.window = window
        let view = EnrichedMarkdownView()
        pin(view, in: window)
        view.markdown = ViewFixtures.large
        window.layoutIfNeeded()
        XCTAssertNotNil(view.inFlightInputs, "precondition: rendering in the background")
        var landed = 0
        let show = view.controller.onUpdate
        view.controller.onUpdate = { update in
            show?(update)
            if case .rendered = update { landed += 1 }
        }

        view.renderIfNeeded()
        XCTAssertNil(view.inFlightInputs)
        XCTAssertEqual(landed, 1)
        window.layoutIfNeeded()

        XCTAssertEqual(view.frame.height, referenceHeight(ViewFixtures.large, width: 390, traits: view.traitCollection), accuracy: 0.5)
        spinRunLoop(0.5)
        XCTAssertEqual(landed, 1, "the background render never lands")
    }

    /// After a flush started a background render, it renders once on the
    /// main thread, and a later measurement renders nothing more.
    func testTakesOverAFlushStartedRenderOnce() {
        let view = EnrichedMarkdownView()
        view.markdown = ViewFixtures.large
        view.renderPendingChange(.runLoop)
        XCTAssertNotNil(view.inFlightInputs)

        view.renderIfNeeded()
        let renders = view.renderCount
        _ = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))

        XCTAssertEqual(view.syncRenderCount, 1)
        XCTAssertEqual(view.renderCount, renders)
        XCTAssertNil(view.inFlightInputs)
    }

    func testDoesNothingWhenNothingIsPending() {
        let view = EnrichedMarkdownView(markdown: ViewFixtures.short)
        _ = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        let renders = view.renderCount

        view.renderIfNeeded()

        XCTAssertEqual(view.renderCount, renders)
    }

    /// A pending setter (here a theme) renders through it too.
    func testRendersAPendingThemeChange() {
        let view = EnrichedMarkdownView(markdown: ViewFixtures.short)
        _ = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        let renders = view.renderCount

        view.theme = MarkdownTheme { Paragraph().font(size: 24) }
        view.renderIfNeeded()

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertFalse(view.needsRender)
    }
}
