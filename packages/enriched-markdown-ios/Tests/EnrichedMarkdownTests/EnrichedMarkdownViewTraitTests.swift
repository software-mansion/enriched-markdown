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
        // Start light whatever the simulator's appearance, so a switch to dark
        // is always a real change.
        window.overrideUserInterfaceStyle = .light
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
        let traitChanges = view.traitChangeCount

        window!.traitOverrides.userInterfaceLevel = .elevated
        settle(view)

        XCTAssertEqual(view.traitCollection.userInterfaceLevel, .elevated)
        XCTAssertEqual(view.traitChangeCount, traitChanges + 1, "the trait handler ran")
        XCTAssertEqual(expectedConfig(view), config, "precondition: the level changes no colour")
        XCTAssertEqual(view.renderCount, renders)
    }

    func testTraitChangeDuringALargeRenderRestartsItWithTheNewTraits() {
        let window = makeWindow()
        window.overrideUserInterfaceStyle = .light
        self.window = window
        let view = EnrichedMarkdownView()
        pin(view, in: window)
        view.markdown = ViewFixtures.large
        window.layoutIfNeeded()
        XCTAssertNotNil(view.inFlightInputs)
        XCTAssertEqual(view.asyncRenderCount, 1)
        var shownStyles: [UIUserInterfaceStyle] = []
        let show = view.controller.onUpdate
        view.controller.onUpdate = { update in
            show?(update)
            if case .rendered = update {
                let color = view.controller.attributedText.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
                let dark = UIColor.label.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
                shownStyles.append(color == dark ? .dark : .light)
            }
        }

        window.overrideUserInterfaceStyle = .dark
        settle(view)
        view.awaitRenders(in: self)
        spinRunLoop(0.3)

        XCTAssertEqual(view.asyncRenderCount, 2)
        XCTAssertEqual(view.syncRenderCount, 0)
        XCTAssertEqual(shownStyles, [.dark], "the stale light render never lands")
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view))
        XCTAssertEqual(color(of: "Paragraph 1", in: view), expectedConfig(view).paragraph.foregroundColor)
    }

    func testLegibilityWeightChangeRendersAgain() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let view = shownView()
        let renders = view.renderCount
        let regularFont = view.textView.styleConfig.paragraph.font

        window!.traitOverrides.legibilityWeight = .bold
        settle(view)

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view))
        XCTAssertNotEqual(view.textView.styleConfig.paragraph.font, regularFont, "Bold Text changes the body font")
        assertHeightMatchesTraits(view)
    }

    /// The pre-iOS 17 way to override traits, which is what an iOS 16 host
    /// uses: text size and layout direction through a parent controller.
    @available(iOS, deprecated: 17.0)
    func testParentOverrideTraitCollectionRendersAgain() {
        let window = makeWindow()
        window.overrideUserInterfaceStyle = .light
        self.window = window
        let parent = window.rootViewController!
        let child = UIViewController()
        parent.addChild(child)
        child.view.frame = parent.view.bounds
        parent.view.addSubview(child.view)
        child.didMove(toParent: parent)
        let view = EnrichedMarkdownView(markdown: "123\n\nSome text that is long enough to wrap at the larger text size.")
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 0)
        child.view.addSubview(view)
        view.frame.size = view.sizeThatFits(CGSize(width: 390, height: CGFloat.greatestFiniteMagnitude))
        let renders = view.renderCount
        let before = view.frame.height
        var reported: CGSize?
        view.onContentSizeChange = { reported = $0 }

        parent.setOverrideTraitCollection(
            UITraitCollection(traitsFrom: [
                UITraitCollection(preferredContentSizeCategory: .accessibilityExtraLarge),
                UITraitCollection(layoutDirection: .rightToLeft)
            ]),
            forChild: child
        )
        window.layoutIfNeeded()
        XCTAssertTrue(spin(until: { reported != nil }))

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view))
        XCTAssertEqual(writingDirection(of: "123", in: view), .rightToLeft)
        XCTAssertGreaterThan(reported?.height ?? 0, before)
    }

    // MARK: - State across trait renders

    func testTogglesAndRevealedSpoilersSurviveATraitRender() throws {
        let view = shownView(ViewFixtures.tasks)
        let hit = try XCTUnwrap(view.taskHit(0))
        try XCTUnwrap(view.textView.onTaskListItemTap)(hit)
        let spoiler = try XCTUnwrap(SpoilerInteraction.concealedRanges(in: view.controller.attributedText).first)
        try XCTUnwrap(view.textView.onSpoilerTap)(spoiler)
        settle(view)
        let renders = view.renderCount

        window!.overrideUserInterfaceStyle = .dark
        settle(view)

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(view.taskHit(0)?.checked, true)
        XCTAssertTrue(SpoilerInteraction.concealedRanges(in: view.controller.attributedText).isEmpty)
        XCTAssertTrue(view.renderedMarkdown.hasPrefix("- [x] First task"))
    }

    /// A large document re-rendered for Dynamic Type reports its new height
    /// once, when the background render lands.
    func testLargeDocumentReportsItsHeightOnceAfterADynamicTypeChange() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let view = shownView(ViewFixtures.large)
        view.awaitRenders(in: self)
        settle(view)
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }

        window!.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
        settle(view)
        XCTAssertTrue(spin(until: { !reported.isEmpty }))
        spinRunLoop(0.3)
        window!.layoutIfNeeded()

        XCTAssertEqual(reported.count, 1, "\(reported)")
        let expected = referenceHeight(ViewFixtures.large, width: view.bounds.width, traits: view.traitCollection)
        XCTAssertEqual(reported.first?.height ?? 0, expected, accuracy: 0.5)
        XCTAssertEqual(view.frame.height, expected, accuracy: 0.5)
    }

    /// Dark and back to light while the dark render is still running: the
    /// running render is dropped and nothing new starts.
    func testDarkAndBackDuringALargeRenderDropsIt() {
        let view = shownView(ViewFixtures.large)
        view.awaitRenders(in: self)
        settle(view)
        let light = view.textView.styleConfig
        let renders = view.renderCount
        var landed = 0
        let show = view.controller.onUpdate
        view.controller.onUpdate = { update in
            show?(update)
            if case .rendered = update { landed += 1 }
        }

        window!.overrideUserInterfaceStyle = .dark
        window!.layoutIfNeeded()
        XCTAssertNotNil(view.inFlightInputs, "precondition: the dark render is running")
        window!.overrideUserInterfaceStyle = .light
        window!.layoutIfNeeded()
        XCTAssertNil(view.inFlightInputs)
        spinRunLoop(0.5)

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(landed, 0)
        XCTAssertEqual(view.textView.styleConfig, light)
    }

    /// iOS 17+: a measurement right after a trait override renders with it.
    func testMeasurementRightAfterATraitOverrideUsesIt() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let view = shownView()

        view.traitOverrides.preferredContentSizeCategory = .accessibilityExtraLarge
        let height = view.sizeThatFits(CGSize(width: view.bounds.width, height: CGFloat.greatestFiniteMagnitude)).height

        let expected = referenceHeight(ViewFixtures.medium, width: view.bounds.width, traits: view.traitCollection)
        XCTAssertEqual(view.traitCollection.preferredContentSizeCategory, .accessibilityExtraLarge)
        XCTAssertEqual(height, expected, accuracy: 0.5)
    }

    // MARK: - Moving to a window

    /// A table in a window with its own tint and style renders each new
    /// cell's document once, not once off-window and again on attaching.
    func testCellsInATintedDarkWindowRenderOnce() {
        let window = makeWindow()
        window.overrideUserInterfaceStyle = .dark
        window.tintColor = .systemOrange
        self.window = window
        let documents = (0..<12).map { "Row \($0) with a [link](https://swmansion.com) and **bold** text." }
        let host = MarkdownTableHost(documents: documents)
        host.tableView.frame = window.bounds
        window.rootViewController!.view.addSubview(host.tableView)

        window.layoutIfNeeded()
        spinRunLoop(0.2)
        window.layoutIfNeeded()
        // Checked while the table is still attached.
        let rows = host.tableView.visibleCells.compactMap { ($0 as? MarkdownTableHost.Cell)?.markdownView }
        XCTAssertGreaterThan(rows.count, 4)
        assertRenderedOnceWithTheirTraits(rows)

        let collection = MarkdownCollectionHost(documents: documents)
        collection.collectionView.frame = window.bounds
        host.tableView.removeFromSuperview()
        window.rootViewController!.view.addSubview(collection.collectionView)
        window.layoutIfNeeded()
        spinRunLoop(0.2)
        window.layoutIfNeeded()

        let items = collection.collectionView.visibleCells.compactMap { ($0 as? MarkdownCollectionHost.Cell)?.markdownView }
        XCTAssertGreaterThan(items.count, 4)
        assertRenderedOnceWithTheirTraits(items)
    }

    private func assertRenderedOnceWithTheirTraits(
        _ views: [EnrichedMarkdownView],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for view in views {
            XCTAssertEqual(view.renderCount, 1, "row \(view.markdown.prefix(6))", file: file, line: line)
            XCTAssertEqual(view.textView.styleConfig, expectedConfig(view), file: file, line: line)
        }
    }

    func testOffWindowConfigurationRendersAgainInAWindowWithOtherTraits() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let view = EnrichedMarkdownView(markdown: ViewFixtures.medium)
        let offWindowHeight = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude)).height
        view.frame = CGRect(x: 0, y: 0, width: 300, height: offWindowHeight)
        let renders = view.renderCount
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }

        let window = makeWindow()
        window.overrideUserInterfaceStyle = .light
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

    /// Leaving a window takes its tint and traits away; the view must not
    /// render for that, nor again on coming back.
    func testDetachingAndReattachingDoesNotRender() {
        let view = shownView()
        window!.tintColor = .systemRed
        window!.overrideUserInterfaceStyle = .dark
        settle(view)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view), "precondition: red and dark are shown")
        let renders = view.renderCount
        var reported = 0
        view.onContentSizeChange = { _ in reported += 1 }

        view.removeFromSuperview()
        XCTAssertNotEqual(view.tintColor, .systemRed, "precondition: detaching drops the tint")
        if #available(iOS 17.0, *) {
            view.updateTraitsIfNeeded()
        }
        // iOS 27 sends no callback on a detach (and keeps the last traits);
        // send the one another UIKit version may send.
        view.tintColorDidChange()
        view.setNeedsLayout()
        view.layoutIfNeeded()
        spinRunLoop()
        _ = view.sizeThatFits(CGSize(width: 390, height: CGFloat.greatestFiniteMagnitude))
        XCTAssertEqual(view.renderCount, renders, "detached")

        pin(view, in: window!)
        settle(view)
        XCTAssertEqual(view.renderCount, renders, "re-attached")
        XCTAssertEqual(reported, 0)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view))
    }

    /// A view that has never been in a window follows its own tint, so a
    /// measurement before attaching sees it.
    func testNeverAttachedViewFollowsItsTint() {
        let view = EnrichedMarkdownView(markdown: ViewFixtures.short)
        _ = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        let renders = view.renderCount

        view.tintColor = .systemRed
        _ = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(color(of: "link", in: view), UIColor.systemRed.resolvedColor(with: view.traitCollection))
    }

    /// Traits that reach the view while a measurement renders a pending
    /// change are taken by that render, which leaves nothing pending and
    /// schedules no layout.
    func testTraitsDeliveredDuringAMeasurementRenderLeaveNothingPending() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let window = makeWindow()
        window.overrideUserInterfaceStyle = .light
        self.window = window
        let cell = InvalidationCountingCell()
        cell.frame = CGRect(x: 0, y: 0, width: 390, height: 200)
        window.rootViewController!.view.addSubview(cell)
        let view = EnrichedMarkdownView(markdown: ViewFixtures.medium)
        view.frame = cell.contentView.bounds
        cell.contentView.addSubview(view)
        window.layoutIfNeeded()
        spinRunLoop()
        let renders = view.renderCount

        view.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
        view.theme = MarkdownTheme { Paragraph().foregroundStyle(Color(UIColor.red)) }
        let invalidations = cell.invalidations
        _ = view.sizeThatFits(CGSize(width: 390, height: CGFloat.greatestFiniteMagnitude))

        XCTAssertEqual(cell.invalidations, invalidations, "measuring invalidated the cell")
        XCTAssertFalse(view.needsRender, "the trait callback asked for another render")
        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(view.traitCollection.preferredContentSizeCategory, .accessibilityLarge)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view, themes: [view.theme!]))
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

    /// A tint change that arrives after a background render finished, with
    /// its completion already queued on the main thread, drops that render
    /// at once. Waiting for the flush would let the completion, queued ahead
    /// of it, show the old tint until the replacement lands (a real app's
    /// main queue may drain both in one batch, with no layout pass between).
    func testTintChangeDropsARenderWhoseCompletionIsQueued() {
        assertTintChangeDropsARenderWhoseCompletionIsQueued()
    }

    /// The same with a render already pending from a setter that changed
    /// nothing: the tint change still drops the running render at once,
    /// rather than leaving it to the pending flush.
    func testTintChangeWithARenderPendingDropsARenderWhoseCompletionIsQueued() {
        assertTintChangeDropsARenderWhoseCompletionIsQueued(beforeTint: { $0.themes = [] })
    }

    private func assertTintChangeDropsARenderWhoseCompletionIsQueued(
        beforeTint: @escaping (EnrichedMarkdownView) -> Void = { _ in },
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let window = makeWindow()
        window.overrideUserInterfaceStyle = .light
        window.tintColor = .systemBlue
        self.window = window
        let view = EnrichedMarkdownView()
        pin(view, in: window)
        view.markdown = ViewFixtures.overThreshold + "\n\n" + ViewFixtures.overThreshold + "\n\nA [link](https://swmansion.com)."
        var linkColors: [UIColor?] = []
        let show = view.controller.onUpdate
        view.controller.onUpdate = { update in
            show?(update)
            if case .rendered = update { linkColors.append(self.color(of: "link", in: view)) }
        }

        // One main-queue block, queued before the render starts, holds the
        // main thread while the render finishes and queues its completion
        // behind it, then changes the tint. XCTest's run loop lays out
        // between main-queue blocks, which would drop the stale render
        // anyway, so the check is that the tint callback drops it itself.
        var droppedAtOnce = false
        DispatchQueue.main.async {
            Thread.sleep(forTimeInterval: 1)
            beforeTint(view)
            window.tintColor = .systemOrange
            droppedAtOnce = view.inFlightInputs == nil
        }
        window.layoutIfNeeded()
        XCTAssertNotNil(view.inFlightInputs, file: file, line: line)
        XCTAssertTrue(spin(until: { linkColors.contains { $0 != nil } }), file: file, line: line)
        XCTAssertTrue(droppedAtOnce, "the stale render is dropped before its queued completion runs", file: file, line: line)
        view.awaitRenders(in: self)
        spinRunLoop(0.3)

        let orange = UIColor.systemOrange.resolvedColor(with: view.traitCollection)
        XCTAssertEqual(linkColors, [orange], "only the render with the new tint lands", file: file, line: line)
        XCTAssertEqual(color(of: "link", in: view), orange, file: file, line: line)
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

    /// While a sheet is up, a dark-mode and direction change renders at
    /// once (with the dimmed tint), so the document never shows light
    /// colours on a dark screen; undimming renders the real tint back.
    func testTraitChangesWhileDimmedRenderAtOnce() {
        let view = shownView("123")
        let renders = view.renderCount
        window!.rootViewController!.view.tintAdjustmentMode = .dimmed
        settle(view)
        XCTAssertEqual(view.renderCount, renders, "dimming alone renders nothing")

        window!.overrideUserInterfaceStyle = .dark
        view.semanticContentAttribute = .forceRightToLeft
        settle(view)
        XCTAssertEqual(view.renderCount, renders + 1, "one render for both changes")
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view), "dark, with the dimmed tint")
        XCTAssertEqual(writingDirection(of: "123", in: view), .rightToLeft)

        window!.rootViewController!.view.tintAdjustmentMode = .automatic
        settle(view)
        XCTAssertEqual(view.renderCount, renders + 2)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view), "dark, with the real tint")
    }

    /// A trait change that changes nothing renders nothing while dimmed
    /// either, although the shown tint differs from the dimmed one.
    func testTraitChangeThatMakesNoDifferenceWhileDimmedDoesNotRender() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let view = shownView()
        let renders = view.renderCount
        window!.rootViewController!.view.tintAdjustmentMode = .dimmed
        settle(view)

        window!.traitOverrides.userInterfaceLevel = .elevated
        settle(view)
        XCTAssertEqual(view.renderCount, renders)

        window!.rootViewController!.view.tintAdjustmentMode = .automatic
        settle(view)
        XCTAssertEqual(view.renderCount, renders)
    }

    /// A setter render while dimmed leaves the dim's snapshot behind; a
    /// later trait change that changes nothing still renders nothing.
    func testSetterRenderWhileDimmedThenANoOpTraitChangeRendersNothing() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides needs iOS 17") }
        let view = shownView()
        window!.rootViewController!.view.tintAdjustmentMode = .dimmed
        settle(view)
        view.theme = MarkdownTheme { Paragraph().font(size: 20) }
        settle(view)
        let renders = view.renderCount

        window!.traitOverrides.userInterfaceLevel = .elevated
        settle(view)

        XCTAssertEqual(view.renderCount, renders)
    }

    /// A tint set while dimmed compares instead of only updating the
    /// snapshot. (iOS 27 reports the dimmed tint either way, so this renders
    /// nothing visible; it guards the callback path.)
    func testTintChangeWhileDimmedComparesAgain() {
        let view = shownView(ViewFixtures.short)
        window!.rootViewController!.view.tintAdjustmentMode = .dimmed
        settle(view)
        let snapshot = view.dimmedResolution
        XCTAssertNotNil(snapshot)

        view.tintColorDidChange()

        XCTAssertNotNil(view.dimmedResolution)
        XCTAssertFalse(view.needsRender, "the same dimmed resolution renders nothing")
    }

    /// A render while dimmed resolves a direction change that the callback
    /// skipped because the render was pending; reverting that change later
    /// must still render.
    func testDirectionRevertAfterADimmedRenderRendersAgain() {
        let view = shownView("123")
        window!.rootViewController!.view.tintAdjustmentMode = .dimmed
        settle(view)

        view.markdown = "456"
        view.semanticContentAttribute = .forceRightToLeft
        settle(view)
        XCTAssertEqual(writingDirection(of: "456", in: view), .rightToLeft)

        view.semanticContentAttribute = .forceLeftToRight
        settle(view)

        XCTAssertEqual(writingDirection(of: "456", in: view), .leftToRight)
    }

    /// Dimmed while detached, a view must not record a snapshot that hides a
    /// style change from the attach: dark text must not stay on a light view.
    /// On iOS 27 the attach also delivers a trait change that renders, so
    /// this passes without the guard too; it covers UIKit versions that
    /// deliver the tint callback but no trait change.
    func testStyleChangeWhileDetachedAndDimmedRendersOnAttach() {
        let view = shownView()
        window!.overrideUserInterfaceStyle = .dark
        settle(view)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view), "precondition: dark is shown")

        view.removeFromSuperview()
        view.overrideUserInterfaceStyle = .light
        view.tintAdjustmentMode = .dimmed
        view.tintColorDidChange()
        pin(view, in: window!)
        settle(view)

        XCTAssertEqual(view.traitCollection.userInterfaceStyle, .light)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view))
    }

    /// A view that rendered while detached and is attached again into a
    /// dimmed window compares with what it shows, not with a snapshot taken
    /// during the attach.
    func testReattachIntoADimmedWindowAfterADetachedRenderComparesWithTheShownText() {
        let view = shownView("123")
        window!.rootViewController!.view.tintAdjustmentMode = .dimmed
        settle(view)

        view.removeFromSuperview()
        view.semanticContentAttribute = .forceRightToLeft
        view.markdown = "456"
        spinRunLoop()
        XCTAssertEqual(writingDirection(of: "456", in: view), .rightToLeft, "precondition: rendered while detached")
        view.semanticContentAttribute = .forceLeftToRight
        pin(view, in: window!)
        settle(view)

        XCTAssertEqual(writingDirection(of: "456", in: view), .leftToRight)
    }

    /// A direction set while detached, with the view itself dimmed, renders
    /// on attach.
    func testDirectionSetWhileDetachedAndDimmedRendersOnAttach() {
        let view = shownView("123")
        view.removeFromSuperview()
        view.semanticContentAttribute = .forceRightToLeft
        view.tintAdjustmentMode = .dimmed
        pin(view, in: window!)
        settle(view)

        XCTAssertEqual(writingDirection(of: "123", in: view), .rightToLeft)
    }

    /// A host that dims a container for good still gets trait changes.
    func testPermanentlyDimmedViewFollowsDarkMode() {
        let view = shownView()
        view.tintAdjustmentMode = .dimmed
        settle(view)
        let renders = view.renderCount

        window!.overrideUserInterfaceStyle = .dark
        settle(view)

        XCTAssertEqual(view.renderCount, renders + 1)
        XCTAssertEqual(view.textView.styleConfig, expectedConfig(view))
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

private final class InvalidationCountingCell: UITableViewCell {
    var invalidations = 0

    override func invalidateIntrinsicContentSize() {
        invalidations += 1
        super.invalidateIntrinsicContentSize()
    }
}
