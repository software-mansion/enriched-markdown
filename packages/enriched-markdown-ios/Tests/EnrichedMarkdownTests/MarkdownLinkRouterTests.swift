import UIKit
import XCTest
@testable import EnrichedMarkdown

/// `MarkdownLinkRouter` and `MarkdownTextViewDelegate` on their own, without
/// the representable's `Coordinator`, as the UIKit view uses them.
final class MarkdownLinkRouterTests: XCTestCase {
    private let url = URL(string: "https://swmansion.com")!

    // MARK: - Taps

    func testTapWithoutHandlersIsLeftToTheSystem() {
        let router = MarkdownLinkRouter()
        XCTAssertNil(router.tapHandler)
        XCTAssertFalse(router.handleLinkPress(url))
    }

    func testTapGoesToOpenURL() {
        let router = MarkdownLinkRouter()
        var opened: URL?
        router.openURL = { opened = $0 }

        XCTAssertTrue(router.handleLinkPress(url))
        XCTAssertEqual(opened, url)
    }

    func testPressHandlerTakesPrecedenceOverOpenURL() {
        let router = MarkdownLinkRouter()
        var calls: [String] = []
        router.openURL = { _ in calls.append("openURL") }
        router.onLinkPress = { _ in calls.append("press") }

        XCTAssertTrue(router.handleLinkPress(url))
        XCTAssertEqual(calls, ["press"])
    }

    // MARK: - Long presses

    func testLongPressWithOnlyOpenURLIsLeftToTheSystem() {
        let router = MarkdownLinkRouter()
        var opened = false
        router.openURL = { _ in opened = true }

        XCTAssertFalse(router.handleLinkLongPress(url))
        XCTAssertFalse(opened)
    }

    func testLongPressHandlerTakesPrecedenceOverPressHandler() {
        let router = MarkdownLinkRouter()
        var calls: [String] = []
        router.onLinkPress = { _ in calls.append("press") }
        router.onLinkLongPress = { _ in calls.append("longPress") }

        XCTAssertTrue(router.handleLinkLongPress(url))
        XCTAssertEqual(calls, ["longPress"])
    }

    /// Pre-existing behaviour: without a long-press handler, a press handler
    /// consumes the long-press too.
    func testLongPressFallsBackToPressHandler() {
        let router = MarkdownLinkRouter()
        var pressed: URL?
        router.onLinkPress = { pressed = $0 }

        XCTAssertTrue(router.handleLinkLongPress(url))
        XCTAssertEqual(pressed, url)
    }

    // MARK: - Delegate

    func testDelegateRoutesTapsAndLongPressesThroughItsRouter() {
        let delegate = MarkdownTextViewDelegate()
        var calls: [String] = []
        delegate.linkRouter.onLinkPress = { _ in calls.append("press") }
        delegate.linkRouter.onLinkLongPress = { _ in calls.append("longPress") }
        let textView = HandleReportingTextView()
        let range = NSRange(location: 0, length: 1)

        XCTAssertFalse(delegate.textView(textView, shouldInteractWith: url, in: range, interaction: .invokeDefaultAction))
        XCTAssertFalse(delegate.textView(textView, shouldInteractWith: url, in: range, interaction: .presentActions))
        XCTAssertEqual(calls, ["press", "longPress"])
    }

    func testDelegateLeavesUnhandledLinksToTheSystem() {
        let delegate = MarkdownTextViewDelegate()
        let textView = HandleReportingTextView()

        XCTAssertTrue(delegate.textView(
            textView,
            shouldInteractWith: url,
            in: NSRange(location: 0, length: 1),
            interaction: .invokeDefaultAction
        ))
    }

    /// A drag that starts on a selection handle parked over a link must
    /// neither fire the link nor open the system preview.
    func testDelegateIgnoresLinksWhileASelectionHandleIsGrabbed() {
        let delegate = MarkdownTextViewDelegate()
        var pressed = false
        delegate.linkRouter.onLinkPress = { _ in pressed = true }
        let textView = HandleReportingTextView()
        textView.isTouchOnSelectionHandle = true
        let range = NSRange(location: 0, length: 1)

        XCTAssertFalse(delegate.textView(textView, shouldInteractWith: url, in: range, interaction: .invokeDefaultAction))
        XCTAssertFalse(delegate.textView(textView, shouldInteractWith: url, in: range, interaction: .presentActions))
        XCTAssertFalse(pressed)
    }

    private final class HandleReportingTextView: UITextView, SelectionHandleTouchReporting {
        var isTouchOnSelectionHandle = false
    }
}
