import UIKit
import XCTest
@_spi(UIKit) @testable import EnrichedMarkdown

@MainActor
final class EnrichedMarkdownViewEventTests: XCTestCase {
    private let url = URL(string: "https://swmansion.com")!
    private var window: UIWindow?
    private var pasteboard: UIPasteboard!

    override func setUp() {
        super.setUp()
        // UIPasteboard.general is not accessible from a headless test process.
        pasteboard = UIPasteboard.withUniqueName()
    }

    override func tearDown() {
        UIPasteboard.remove(withName: pasteboard.name)
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    /// A view laid out in a window, its opener recorded in `opened`.
    private func hostedView(_ markdown: String, opened: @escaping (URL) -> Void = { _ in }) -> EnrichedMarkdownView {
        let window = makeWindow()
        self.window = window
        let view = EnrichedMarkdownView(markdown: markdown)
        view.urlOpener = opened
        view.textView.pasteboard = pasteboard
        pin(view, in: window)
        window.layoutIfNeeded()
        return view
    }

    private func interact(_ view: EnrichedMarkdownView, _ interaction: UITextItemInteraction) -> Bool {
        view.textView.delegate?.textView?(
            view.textView,
            shouldInteractWith: url,
            in: NSRange(location: 0, length: 1),
            interaction: interaction
        ) ?? true
    }

    // MARK: - Links

    func testLinkTapGoesToOnLinkPress() {
        var pressed: [URL] = []
        var opened: [URL] = []
        let view = hostedView(ViewFixtures.short) { opened.append($0) }
        view.onLinkPress = { pressed.append($0) }

        XCTAssertFalse(interact(view, .invokeDefaultAction), "consumed")
        XCTAssertEqual(pressed, [url])
        XCTAssertTrue(opened.isEmpty)
    }

    func testLinkTapWithoutAHandlerLeavesItToTheSystem() {
        var opened: [URL] = []
        let view = hostedView(ViewFixtures.short) { opened.append($0) }

        XCTAssertTrue(interact(view, .invokeDefaultAction), "system default")
        XCTAssertTrue(opened.isEmpty, "the system opens it, not the view")
    }

    func testLongPressGoesToOnLinkLongPressOnly() {
        var pressed: [URL] = []
        var longPressed: [URL] = []
        let view = hostedView(ViewFixtures.short)
        view.onLinkPress = { pressed.append($0) }

        XCTAssertTrue(interact(view, .presentActions), "onLinkPress takes taps only")
        XCTAssertTrue(pressed.isEmpty)

        view.onLinkLongPress = { longPressed.append($0) }
        XCTAssertFalse(interact(view, .presentActions))
        XCTAssertFalse(interact(view, .preview))
        XCTAssertEqual(longPressed, [url, url])
        XCTAssertTrue(pressed.isEmpty)
    }

    func testTableCellLinkUsesOnLinkPressElseTheOpener() throws {
        var pressed: [URL] = []
        var opened: [URL] = []
        let view = hostedView(ViewFixtures.tableWithSpoiler) { opened.append($0) }
        view.textView.layoutIfNeeded()
        let table = try XCTUnwrap(view.textView.firstSubview(of: TableAttachmentView.self))
        let cellURL = URL(string: "https://example.com/cell")!

        table.openLink(cellURL)
        XCTAssertEqual(opened, [cellURL])

        view.onLinkPress = { pressed.append($0) }
        table.openLink(cellURL)
        XCTAssertEqual(pressed, [cellURL])
        XCTAssertEqual(opened, [cellURL])
    }

    func testVoiceOverLinkActivationUsesOnLinkPressElseTheOpener() throws {
        var pressed: [URL] = []
        var opened: [URL] = []
        let view = hostedView(ViewFixtures.short) { opened.append($0) }
        let element = try XCTUnwrap(
            view.textView.accessibilityElements?.compactMap { $0 as? MarkdownAccessibilityElement }.first { $0.url != nil }
        )

        XCTAssertTrue(element.accessibilityActivate())
        XCTAssertEqual(opened, [url])

        view.onLinkPress = { pressed.append($0) }
        XCTAssertTrue(element.accessibilityActivate())
        XCTAssertEqual(pressed, [url])
        XCTAssertEqual(opened, [url])
    }

    // MARK: - Tasks, code and menu

    func testTaskToggleReportsAndUpdatesRenderedMarkdown() throws {
        let view = hostedView(ViewFixtures.tasks)
        var toggles: [TaskListItemToggle] = []
        view.onTaskListItemToggle = { toggles.append($0) }

        try XCTUnwrap(view.textView.onTaskListItemTap)(try XCTUnwrap(view.taskHit(1)))

        XCTAssertEqual(toggles, [TaskListItemToggle(index: 1, isChecked: true, text: "Second task")])
        XCTAssertTrue(view.renderedMarkdown.contains("- [x] Second task"))
        XCTAssertEqual(view.markdown, ViewFixtures.tasks)
        XCTAssertEqual(view.textViewDelegate.menuBuilder.source?.markdown, view.renderedMarkdown)
        XCTAssertEqual(view.taskHit(1)?.checked, true)
    }

    func testDisabledTaskTogglesAreInert() {
        let view = hostedView(ViewFixtures.tasks)
        view.isTaskListItemToggleEnabled = false
        XCTAssertNil(view.textView.onTaskListItemTap)
        XCTAssertNotNil(view.textView.onSpoilerTap)

        view.isTaskListItemToggleEnabled = true
        XCTAssertNotNil(view.textView.onTaskListItemTap)
    }

    func testCodeBlockCopyReportsTheCode() {
        let view = hostedView("```swift\nlet x = 1\n```")
        var copies: [CodeBlockCopy] = []
        view.onCodeBlockCopy = { copies.append($0) }

        view.textView.copyCode("let x = 1", language: "swift")

        XCTAssertEqual(copies, [CodeBlockCopy(code: "let x = 1", language: "swift")])
        XCTAssertEqual(pasteboard.string, "let x = 1")
    }

    func testInteractionPropertiesReachTheTextView() {
        let view = hostedView(ViewFixtures.short)
        view.isSelectable = false
        view.selectionMenu = MarkdownSelectionMenu(copyAsMarkdown: false)
        view.spoilerOverlay = .solid
        var labels = MarkdownAccessibilityLabels.default
        labels.image.fallback = "Bild"
        view.accessibilityLabels = labels

        XCTAssertFalse(view.textView.isSelectionEnabled)
        XCTAssertFalse(view.textViewDelegate.menuBuilder.config.copyAsMarkdown)
        XCTAssertTrue(view.textView.spoilerOverlayProvider is SolidSpoilerOverlayProvider)
        XCTAssertEqual(view.textView.accessibilityLabels.image.fallback, "Bild")
        XCTAssertTrue(view.textView.delegate === view.textViewDelegate)
    }
}
