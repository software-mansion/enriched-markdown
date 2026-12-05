import SwiftUI
import UIKit
import XCTest
@_spi(UIKit) @testable import EnrichedMarkdown

@MainActor
final class EnrichedMarkdownViewContentTests: XCTestCase {
    private let red = MarkdownTheme { Paragraph().foregroundStyle(Color(uiColor: .systemRed)) }

    /// A view that rendered `markdown` and shows it.
    private func shownView(_ markdown: String, asynchronously: Bool = false) -> EnrichedMarkdownView {
        let view = EnrichedMarkdownView()
        if asynchronously { view.forcesBackgroundRenders() }
        view.markdown = markdown
        _ = view.sizeThatFits(CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude))
        view.awaitRenders(in: self)
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 600)
        view.layoutIfNeeded()
        return view
    }

    private func isChecked(_ view: EnrichedMarkdownView, _ index: Int) -> Bool? {
        view.taskHit(index)?.checked
    }

    private func concealedSpoilers(_ view: EnrichedMarkdownView) -> Int {
        SpoilerInteraction.concealedRanges(in: view.controller.attributedText).count
    }

    private func revealFirstSpoiler(_ view: EnrichedMarkdownView) throws {
        let range = try XCTUnwrap(SpoilerInteraction.concealedRanges(in: view.controller.attributedText).first)
        try XCTUnwrap(view.textView.onSpoilerTap)(range)
    }

    private func toggle(_ view: EnrichedMarkdownView, _ index: Int) throws {
        try XCTUnwrap(view.textView.onTaskListItemTap)(try XCTUnwrap(view.taskHit(index)))
    }

    // MARK: - Content rules

    func testSendingRenderedMarkdownBackDoesNothing() throws {
        let view = shownView(ViewFixtures.tasks)
        try toggle(view, 0)
        try revealFirstSpoiler(view)
        let toggled = view.renderedMarkdown
        XCTAssertTrue(toggled.hasPrefix("- [x] First task"))
        let renders = view.renderCount

        view.markdown = toggled
        spinRunLoop()

        XCTAssertEqual(view.renderCount, renders)
        XCTAssertEqual(view.markdown, ViewFixtures.tasks, "the getter keeps the base")
        XCTAssertEqual(view.renderedMarkdown, toggled)
        XCTAssertEqual(isChecked(view, 0), true)
        XCTAssertEqual(concealedSpoilers(view), 0)
    }

    func testThemeChangeAfterSendingTextBackKeepsTogglesAndReveals() throws {
        let view = shownView(ViewFixtures.tasks + "\n\n" + ViewFixtures.tableWithSpoiler)
        try toggle(view, 1)
        try revealFirstSpoiler(view)
        let cell = TableCellIndex(row: 1, column: 0)
        XCTAssertTrue(try XCTUnwrap(view.firstTable()).revealSpoiler(at: 0, in: cell))
        view.markdown = view.renderedMarkdown

        view.theme = red
        _ = view.sizeThatFits(CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude))

        XCTAssertEqual(view.syncRenderCount, 2)
        XCTAssertEqual(isChecked(view, 1), true)
        XCTAssertEqual(concealedSpoilers(view), 0)
        let table = try XCTUnwrap(view.firstTable())
        XCTAssertTrue(SpoilerInteraction.concealedRanges(in: table.text(of: cell) ?? NSAttributedString()).isEmpty)
        XCTAssertEqual(view.textView.styleConfig, redConfig(for: view))
    }

    private func redConfig(for view: EnrichedMarkdownView) -> MarkdownStyleConfiguration {
        MarkdownStyleConfiguration.resolve(layers: [.default, red], traitCollection: view.traitCollection)
    }

    func testOriginalTextWithoutTogglesKeepsRevealedSpoilers() throws {
        let view = shownView(ViewFixtures.tasks)
        try revealFirstSpoiler(view)

        view.markdown = ViewFixtures.tasks
        view.theme = red
        view.layoutIfNeeded()

        XCTAssertEqual(view.syncRenderCount, 2)
        XCTAssertEqual(concealedSpoilers(view), 0)
    }

    func testOriginalTextAfterAToggleStartsANewDocument() throws {
        let view = shownView(ViewFixtures.tasks)
        try toggle(view, 0)
        try revealFirstSpoiler(view)

        view.markdown = ViewFixtures.tasks
        XCTAssertEqual(view.renderedMarkdown, ViewFixtures.tasks)
        view.layoutIfNeeded()

        XCTAssertEqual(view.syncRenderCount, 2)
        XCTAssertEqual(isChecked(view, 0), false)
        XCTAssertEqual(concealedSpoilers(view), 1)
    }

    func testWhitespaceOnlyTextClears() {
        let view = shownView(ViewFixtures.medium)

        view.markdown = "  \n\t \n"

        XCTAssertEqual(view.markdown, "")
        XCTAssertEqual(view.renderedMarkdown, "")
        XCTAssertEqual(view.shownString, "")
        XCTAssertNil(view.textViewDelegate.menuBuilder.source)
        XCTAssertEqual(view.sizeThatFits(CGSize(width: 320, height: 1000)).height, 0)
    }

    func testSettersRunInOrderWithinOneTurn() {
        let view = shownView(ViewFixtures.short)

        view.markdown = ViewFixtures.medium
        view.markdown = ViewFixtures.short
        XCTAssertEqual(view.markdown, ViewFixtures.short)
        view.markdown = ""
        view.markdown = ViewFixtures.short
        XCTAssertEqual(view.renderedMarkdown, ViewFixtures.short)
        spinRunLoop()

        XCTAssertEqual(view.syncRenderCount, 2, "one render for the batch")
        XCTAssertTrue(view.shownString.hasPrefix("Some markdown"))
    }

    // MARK: - Reuse

    func testReuseThroughBlankWithTheSameTextStartsClean() throws {
        let view = shownView(ViewFixtures.tasks)
        try toggle(view, 0)
        try revealFirstSpoiler(view)

        view.markdown = ""
        view.markdown = ViewFixtures.tasks
        view.layoutIfNeeded()

        XCTAssertEqual(isChecked(view, 0), false)
        XCTAssertEqual(concealedSpoilers(view), 1)
        XCTAssertEqual(view.renderedMarkdown, ViewFixtures.tasks)
    }

    func testReuseWhileALargeRenderIsInFlightNeverShowsTheStaleResult() {
        let view = EnrichedMarkdownView()
        var shown: [String] = []
        let observer = view.controller.onUpdate
        view.controller.onUpdate = { update in
            observer?(update)
            shown.append(view.shownString)
        }
        view.markdown = ViewFixtures.large
        view.layoutIfNeeded()
        XCTAssertNotNil(view.inFlightInputs)

        view.markdown = ""
        view.markdown = ViewFixtures.short
        _ = view.sizeThatFits(CGSize(width: 320, height: 1000))
        spinRunLoop(1)

        XCTAssertFalse(shown.contains { $0.contains("Section 1") })
        XCTAssertTrue(view.shownString.hasPrefix("Some markdown"))
    }

    // MARK: - Batching and in-flight renders

    func testSettersInOneTurnRenderOnce() {
        let view = EnrichedMarkdownView()
        view.markdown = ViewFixtures.medium
        view.theme = red
        view.writingDirection = .leftToRight
        view.codeBlockLayout = .scrollable
        view.parsingOptions = MarkdownParsingOptions(highlight: true)
        XCTAssertEqual(view.renderCount, 0)

        spinRunLoop()

        XCTAssertEqual(view.renderCount, 1)
        XCTAssertEqual(view.lastAppliedInputs?.writingDirection, .leftToRight)
        XCTAssertEqual(view.lastAppliedInputs?.codeBlockLayout, .scrollable)
    }

    func testSetterThatChangesNothingDoesNotRestartALargeRender() {
        let view = EnrichedMarkdownView()
        view.markdown = ViewFixtures.large
        view.layoutIfNeeded()
        XCTAssertEqual(view.asyncRenderCount, 1)

        view.themes = []
        view.usesDefaultTheme = true
        view.markdown = ViewFixtures.large
        view.layoutIfNeeded()

        XCTAssertEqual(view.asyncRenderCount, 1)
        view.awaitRenders(in: self)
        XCTAssertTrue(view.shownString.contains("Section 60"))
    }

    func testToggleDuringARenderReschedulesItWithTheToggledText() throws {
        let view = shownView(ViewFixtures.tasks, asynchronously: true)
        view.theme = red
        view.layoutIfNeeded()
        XCTAssertNotNil(view.inFlightInputs)

        try toggle(view, 0)
        XCTAssertNil(view.inFlightInputs)
        view.awaitRenders(in: self)

        XCTAssertEqual(view.asyncRenderCount, 3)
        XCTAssertEqual(isChecked(view, 0), true)
        XCTAssertEqual(view.textView.styleConfig, redConfig(for: view))
    }

    /// The handlers are removed while a new document renders, and the old
    /// ones, if a tap already holds them, do nothing: tasks, text spoilers
    /// and table-cell spoilers all stay as they are.
    func testTaskAndSpoilerTapsAreIgnoredWhileANewDocumentRenders() throws {
        let window = makeWindow()
        defer { window.isHidden = true }
        let view = EnrichedMarkdownView()
        view.forcesBackgroundRenders()
        pin(view, in: window)
        let markdown = ViewFixtures.tasks + "\n\n" + ViewFixtures.tableWithSpoiler
        view.markdown = markdown
        window.layoutIfNeeded()
        view.awaitRenders(in: self)
        window.layoutIfNeeded()
        var toggles = 0
        view.onTaskListItemToggle = { _ in toggles += 1 }
        let taskTap = try XCTUnwrap(view.textView.onTaskListItemTap)
        let spoilerTap = try XCTUnwrap(view.textView.onSpoilerTap)
        let hit = try XCTUnwrap(view.taskHit(0))
        let spoiler = try XCTUnwrap(SpoilerInteraction.concealedRanges(in: view.controller.attributedText).first)
        let table = try XCTUnwrap(view.textView.firstSubview(of: TableAttachmentView.self))
        table.layoutIfNeeded()
        let grid = try XCTUnwrap(table.firstSubview(of: TableGridView.self))
        let overlay = try XCTUnwrap(grid.subviews.compactMap { $0 as? SpoilerOverlayView }.first)
        let concealed = concealedSpoilers(view)

        view.markdown = markdown + "\n\nMore."
        XCTAssertNil(view.textView.onTaskListItemTap)
        XCTAssertNil(view.textView.onSpoilerTap)
        taskTap(hit)
        spoilerTap(spoiler)
        table.handleTap(atGridPoint: CGPoint(x: overlay.frame.midX, y: overlay.frame.midY))

        XCTAssertEqual(toggles, 0)
        XCTAssertEqual(view.renderedMarkdown, markdown + "\n\nMore.")
        XCTAssertEqual(isChecked(view, 0), false)
        XCTAssertEqual(concealedSpoilers(view), concealed)
        XCTAssertFalse(overlay.isRevealing)

        view.awaitRenders(in: self)
        XCTAssertNotNil(view.textView.onTaskListItemTap)
        XCTAssertNotNil(view.textView.onSpoilerTap)
        XCTAssertEqual(isChecked(view, 0), false)
    }

    /// `reset()` drops the running render: a large document in flight never
    /// shows once another document is set, with no blank in between.
    func testNewDocumentDropsAStaleRenderInFlight() {
        let view = EnrichedMarkdownView()
        var shown: [String] = []
        let observer = view.controller.onUpdate
        view.controller.onUpdate = { update in
            observer?(update)
            shown.append(view.shownString)
        }
        view.markdown = ViewFixtures.large
        view.layoutIfNeeded()
        XCTAssertNotNil(view.inFlightInputs)

        view.markdown = ViewFixtures.short
        _ = view.sizeThatFits(CGSize(width: 320, height: 1000))
        spinRunLoop(1)

        XCTAssertFalse(shown.contains { $0.contains("Section") })
        XCTAssertTrue(view.shownString.hasPrefix("Some markdown"))
        XCTAssertEqual(view.asyncRenderCount, 1)
    }

    func testNewDocumentKeepsTheOldTextUntilItsRenderLands() {
        let view = shownView("# Old", asynchronously: true)

        view.markdown = "# New"

        XCTAssertEqual(view.markdown, "# New")
        XCTAssertEqual(view.renderedMarkdown, "# New")
        XCTAssertEqual(view.shownString, "Old")
        XCTAssertEqual(view.textViewDelegate.menuBuilder.source?.markdown, "# Old")
        view.awaitRenders(in: self)
        XCTAssertEqual(view.shownString, "New")
        XCTAssertEqual(view.textViewDelegate.menuBuilder.source?.markdown, "# New")
    }

    // MARK: - Appearance

    func testResolvesAgainstTheViewsTraitsAtRenderTime() {
        let window = makeWindow()
        defer { window.isHidden = true }
        let view = EnrichedMarkdownView()
        pin(view, in: window)
        view.overrideUserInterfaceStyle = .dark
        view.markdown = "Dark text"
        window.layoutIfNeeded()

        let dark = UITraitCollection(userInterfaceStyle: .dark)
        let expected = MarkdownStyleConfiguration.resolve(layers: [.default], traitCollection: dark)
        XCTAssertEqual(view.textView.styleConfig.paragraph.foregroundColor, expected.paragraph.foregroundColor)
        let color = view.controller.attributedText.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        XCTAssertEqual(color, expected.paragraph.foregroundColor)
    }

    func testUsesDefaultThemeDecidesTheBottomLayer() {
        let view = EnrichedMarkdownView(markdown: ViewFixtures.short)
        let theme = MarkdownTheme { Paragraph().font(size: 21) }
        view.theme = theme
        _ = view.sizeThatFits(CGSize(width: 320, height: 1000))
        let traits = view.traitCollection
        XCTAssertEqual(
            view.textView.styleConfig,
            MarkdownStyleConfiguration.resolve(layers: [.default, theme], traitCollection: traits)
        )

        view.usesDefaultTheme = false
        _ = view.sizeThatFits(CGSize(width: 320, height: 1000))
        XCTAssertEqual(view.textView.styleConfig, MarkdownStyleConfiguration.resolve(layers: [theme], traitCollection: traits))
        XCTAssertNotEqual(
            view.textView.styleConfig.link,
            MarkdownStyleConfiguration.resolve(layers: [.default, theme], traitCollection: traits).link
        )
        XCTAssertNotNil(view.theme)
        XCTAssertEqual(view.themes.count, 1)
    }

    func testSelectionColorDoesNotChangeTheLinkColour() {
        let view = EnrichedMarkdownView(markdown: "A [link](https://example.com).")
        view.selectionColor = .systemRed
        _ = view.sizeThatFits(CGSize(width: 320, height: 1000))

        XCTAssertEqual(view.textView.tintColor, .systemRed)
        let expected = MarkdownStyleConfiguration.resolve(layers: [.default], traitCollection: view.traitCollection)
        let text = view.controller.attributedText
        let linkIndex = (text.string as NSString).range(of: "link").location
        XCTAssertNotNil(text.attribute(.link, at: linkIndex, effectiveRange: nil))
        let linkColor = text.attribute(.foregroundColor, at: linkIndex, effectiveRange: nil) as? UIColor
        XCTAssertEqual(linkColor, expected.link.foregroundColor)
        XCTAssertNotEqual(linkColor, .systemRed)
        XCTAssertTrue(view.textView.linkTextAttributes.isEmpty, "the text view's own link styling would override the theme")

        view.selectionColor = nil
        view.tintColor = .systemGreen
        XCTAssertEqual(view.textView.tintColor, .systemGreen, "nil inherits the view's tint")
    }

    // MARK: - Stale renders

    /// A setter that changes what the view would render drops a running
    /// render at once: its completion may already be queued ahead of the
    /// flush, and would show the old theme until the replacement lands.
    func testSetterChangeDropsARunningRenderAtOnce() {
        let view = EnrichedMarkdownView(markdown: ViewFixtures.large)
        view.renderPendingChange(.runLoop)
        XCTAssertNotNil(view.inFlightInputs, "precondition: rendering in the background")

        view.themes = [MarkdownTheme { Paragraph().font(size: 24) }]

        XCTAssertTrue(view.inFlightInputs == nil, "the stale render is dropped before its completion can run")
        view.awaitRenders(in: self)
        XCTAssertEqual(view.textView.styleConfig.paragraph.font?.pointSize, 24)
    }

    /// A setter that changes nothing leaves a running render alone.
    func testUnchangedSetterKeepsARunningRender() {
        let view = EnrichedMarkdownView(markdown: ViewFixtures.large)
        view.renderPendingChange(.runLoop)
        XCTAssertNotNil(view.inFlightInputs)

        view.themes = []

        XCTAssertNotNil(view.inFlightInputs)
        view.awaitRenders(in: self)
        XCTAssertEqual(view.asyncRenderCount, 1)
    }
}
