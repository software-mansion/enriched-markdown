import UIKit
import XCTest
@testable import EnrichedMarkdown

@MainActor
final class EnrichedMarkdownViewSizingTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    private func hostedWindow() -> UIWindow {
        let window = makeWindow()
        self.window = window
        return window
    }

    // MARK: - Measuring

    func testSizeThatFitsMatchesTheTextViewAtThreeWidths() {
        let window = hostedWindow()
        let view = EnrichedMarkdownView(markdown: ViewFixtures.medium)
        window.rootViewController!.view.addSubview(view)

        for width: CGFloat in [200, 320, 390] {
            let size = view.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
            let expected = referenceHeight(ViewFixtures.medium, width: width, traits: view.traitCollection)
            XCTAssertEqual(size.width, width)
            XCTAssertEqual(size.height, expected, accuracy: 0.5, "at \(width)")
        }
        XCTAssertEqual(view.renderCount, 1)
    }

    func testHeightIsRightAfterConfigurationWithoutARunLoopTurn() {
        let window = hostedWindow()
        let view = EnrichedMarkdownView()
        pin(view, in: window)
        window.layoutIfNeeded()
        XCTAssertEqual(view.frame.height, 0)

        view.markdown = ViewFixtures.medium
        window.layoutIfNeeded()

        let expected = referenceHeight(ViewFixtures.medium, width: 390, traits: view.traitCollection)
        XCTAssertEqual(view.frame.height, expected, accuracy: 0.5)
        XCTAssertEqual(view.syncRenderCount, 1)
        XCTAssertEqual(view.asyncRenderCount, 0)
    }

    func testEmptyViewMeasuresZero() {
        let view = EnrichedMarkdownView()
        XCTAssertEqual(view.sizeThatFits(CGSize(width: 300, height: 1000)).height, 0)
        view.markdown = ViewFixtures.short
        XCTAssertGreaterThan(view.sizeThatFits(CGSize(width: 300, height: 1000)).height, 0)
        view.markdown = ""
        XCTAssertEqual(view.sizeThatFits(CGSize(width: 300, height: 1000)).height, 0)
    }

    func testLargeDocumentRendersInTheBackgroundThenReportsItsSize() {
        let window = hostedWindow()
        let view = EnrichedMarkdownView()
        pin(view, in: window)
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }

        view.markdown = ViewFixtures.large
        window.layoutIfNeeded()
        XCTAssertEqual(view.frame.height, 0, "keeps the last height (none) until the render lands")
        XCTAssertEqual(view.syncRenderCount, 0)
        XCTAssertEqual(view.asyncRenderCount, 1)

        XCTAssertTrue(spin(until: { !reported.isEmpty }))
        window.layoutIfNeeded()
        let expected = referenceHeight(ViewFixtures.large, width: 390, traits: view.traitCollection)
        XCTAssertEqual(view.frame.height, expected, accuracy: 0.5)
        XCTAssertEqual(reported.last?.height ?? 0, expected, accuracy: 0.5)
        XCTAssertEqual(reported.last?.width, 390)
        spinRunLoop()
        XCTAssertEqual(reported.count, 1)
        XCTAssertEqual(view.syncRenderCount, 0)
    }

    func testResizesAfterAMarkdownChange() {
        let window = hostedWindow()
        let view = EnrichedMarkdownView(markdown: ViewFixtures.short)
        pin(view, in: window)
        window.layoutIfNeeded()

        view.markdown = ViewFixtures.medium
        window.layoutIfNeeded()

        let expected = referenceHeight(ViewFixtures.medium, width: 390, traits: view.traitCollection)
        XCTAssertEqual(view.frame.height, expected, accuracy: 0.5)
    }

    func testResizesAfterAThemeChange() {
        let window = hostedWindow()
        let view = EnrichedMarkdownView(markdown: ViewFixtures.medium)
        pin(view, in: window)
        window.layoutIfNeeded()
        let before = view.frame.height

        let large = MarkdownTheme { Paragraph().font(size: 30) }
        view.theme = large
        window.layoutIfNeeded()

        let expected = referenceHeight(ViewFixtures.medium, width: 390, themes: [large], traits: view.traitCollection)
        XCTAssertGreaterThan(expected, before)
        XCTAssertEqual(view.frame.height, expected, accuracy: 0.5)
    }

    func testImageLoadReportsTheNewSizeOnce() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        try XCTUnwrap(makeImage(width: 300, height: 100).pngData()).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let window = hostedWindow()
        let view = EnrichedMarkdownView()
        view.themes = [MarkdownTheme { BlockImage().maxHeight(150) }]
        pin(view, in: window)
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }

        view.markdown = "Before\n\n![](\(url.absoluteString))\n\nAfter"
        window.layoutIfNeeded()
        let placeholderHeight = view.frame.height
        XCTAssertTrue(reported.isEmpty)

        XCTAssertTrue(spin(until: { !reported.isEmpty }))
        spinRunLoop()
        window.layoutIfNeeded()
        XCTAssertEqual(reported.count, 1)
        XCTAssertLessThan(view.frame.height, placeholderHeight - 10)
        XCTAssertEqual(reported.first?.height ?? 0, view.frame.height, accuracy: 0.5)
    }

    func testBottomMarginChangeResizes() {
        let window = hostedWindow()
        let view = EnrichedMarkdownView(markdown: ViewFixtures.medium)
        pin(view, in: window)
        window.layoutIfNeeded()
        let before = view.frame.height

        view.isBottomMarginEnabled = true
        window.layoutIfNeeded()

        XCTAssertGreaterThan(view.frame.height, before)
    }

    // MARK: - Hosts

    func testStackViewSizesEachView() {
        let window = hostedWindow()
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        let first = EnrichedMarkdownView(markdown: ViewFixtures.short)
        let second = EnrichedMarkdownView(markdown: ViewFixtures.medium)
        let empty = EnrichedMarkdownView()
        [first, empty, second].forEach(stack.addArrangedSubview)
        pin(stack, in: window, inset: 16)

        window.layoutIfNeeded()

        let traits = first.traitCollection
        XCTAssertEqual(first.frame.height, referenceHeight(ViewFixtures.short, width: 358, traits: traits), accuracy: 0.5)
        XCTAssertEqual(second.frame.height, referenceHeight(ViewFixtures.medium, width: 358, traits: traits), accuracy: 0.5)
        XCTAssertEqual(empty.frame.height, 0)
    }

    func testManualFramesFromSizeThatFits() {
        let view = EnrichedMarkdownView(markdown: ViewFixtures.medium)
        let size = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        view.frame = CGRect(origin: .zero, size: size)
        view.layoutIfNeeded()

        XCTAssertEqual(size.height, referenceHeight(ViewFixtures.medium, width: 300, traits: view.traitCollection), accuracy: 0.5)
        XCTAssertEqual(view.textView.frame, view.bounds)
        spinRunLoop()
        XCTAssertEqual(view.renderCount, 1)
    }

    func testManualFrameHostHearsAboutABackgroundRender() {
        let window = hostedWindow()
        let view = EnrichedMarkdownView()
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 0)
        window.rootViewController!.view.addSubview(view)
        var reported: CGSize?
        view.onContentSizeChange = { size in
            reported = size
            view.frame.size = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        }

        view.markdown = ViewFixtures.large
        XCTAssertTrue(spin(until: { reported != nil }))

        XCTAssertEqual(view.frame.height, referenceHeight(ViewFixtures.large, width: 300, traits: view.traitCollection), accuracy: 0.5)
    }

    /// A manual-frame host that remeasures at a new width while a background
    /// render runs applies the old document's height at that width. The
    /// render must compare against that height, not the one from the old
    /// width, even when the new document at the new width happens to be
    /// exactly as tall as the old one was at the old width.
    func testWidthChangeDuringABackgroundRenderStillCallsBack() {
        let traits = makeWindow().traitCollection
        let sensitive = widthSensitiveMarkdown(narrow: 300, wide: 390, traits: traits)
        // One line per paragraph at 390, two at 300.
        let old = Array(repeating: sensitive, count: 20).joined(separator: "\n\n")
        // One line per paragraph at either width, and over the sync limit.
        let new = (1...20).map { "Paragraph \($0) is short." }.joined(separator: "\n\n")
        XCTAssertGreaterThan(new.utf8.count, EnrichedMarkdownView.defaultSyncRenderThresholdBytes)
        XCTAssertEqual(
            referenceHeight(new, width: 300, traits: traits),
            referenceHeight(old, width: 390, traits: traits),
            accuracy: 0.5,
            "the test needs the new document at 300 to match the old one at 390"
        )

        let window = hostedWindow()
        let view = EnrichedMarkdownView(markdown: old)
        window.rootViewController!.view.addSubview(view)
        view.frame.size = view.sizeThatFits(CGSize(width: 390, height: CGFloat.greatestFiniteMagnitude))
        view.layoutIfNeeded()
        spinRunLoop()
        var reported: [CGSize] = []
        view.onContentSizeChange = { size in
            reported.append(size)
            view.frame.size = size
        }

        view.markdown = new
        // Layout at the old width starts the background render; it lands on
        // a later run loop turn, after the host's remeasurement below.
        view.layoutIfNeeded()
        XCTAssertNotNil(view.inFlightInputs, "the new document must render in the background")
        view.frame.size = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        view.layoutIfNeeded()
        XCTAssertTrue(spin(until: { !reported.isEmpty }), "the host holds the old document's height at 300")

        XCTAssertEqual(view.frame.height, referenceHeight(new, width: 300, traits: view.traitCollection), accuracy: 0.5)
    }

    /// A size check that runs while a background render is in flight waits
    /// for it to land. When a change back to the shown inputs drops that
    /// render instead, the check must still run: here the bottom margin
    /// changed meanwhile, and the manual-frame host must hear about it.
    func testDroppingARenderStillReportsASizeChangeMadeWhileItRan() {
        let view = EnrichedMarkdownView()
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 0)
        var reported: [CGSize] = []
        view.onContentSizeChange = { size in
            reported.append(size)
            view.frame.size.height = size.height
        }
        view.markdown = ViewFixtures.large
        XCTAssertTrue(spin(until: { !reported.isEmpty }))
        spinRunLoop()
        let before = view.frame.height
        reported.removeAll()

        // Main-queue order: the size check, the setter's flush, then the
        // revert, all ahead of the render's completion.
        view.isBottomMarginEnabled = true
        view.themes = [MarkdownTheme { Paragraph().font(size: 24) }]
        view.renderPendingChange(.runLoop)
        XCTAssertNotNil(view.inFlightInputs, "precondition: rendering in the background")
        DispatchQueue.main.async { view.themes = [] }
        XCTAssertTrue(spin(until: { !reported.isEmpty }), "the bottom margin's height change is reported")
        spinRunLoop(0.3)

        XCTAssertGreaterThan(view.frame.height, before)
        XCTAssertEqual(view.frame.height, view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude)).height, accuracy: 0.5)
    }

    /// Rendered by the run-loop flush before it has any width, a view has no
    /// height to report. The host's first measurement is its baseline, so
    /// applying it and laying out calls nothing back.
    func testFlushRenderWithoutAWidthThenMeasureAndLayoutDoesNotCallBack() {
        let view = EnrichedMarkdownView(markdown: ViewFixtures.medium)
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }
        spinRunLoop()
        XCTAssertEqual(view.syncRenderCount, 1, "precondition: the flush rendered it on the main thread")
        XCTAssertNil(view.inFlightInputs)

        view.frame.size = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        view.layoutIfNeeded()
        spinRunLoop()

        XCTAssertTrue(reported.isEmpty, "\(reported)")
        XCTAssertEqual(view.renderCount, 1)
    }

    /// A host that applied the empty height of a cleared view, then set the
    /// same large document again before the clear's size check ran, still
    /// hears about the height when the background render lands, although it
    /// equals the height from before the clear.
    func testCallbackAfterAClearAndTheSameLargeDocumentAgain() {
        let view = EnrichedMarkdownView()
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 0)
        var reported: [CGSize] = []
        view.onContentSizeChange = { size in
            reported.append(size)
            view.frame.size.height = size.height
        }
        view.markdown = ViewFixtures.large
        view.frame.size = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        XCTAssertTrue(spin(until: { !reported.isEmpty }))
        let height = view.frame.height
        XCTAssertGreaterThan(height, 0)
        reported.removeAll()

        view.markdown = ""
        view.frame.size = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        XCTAssertEqual(view.frame.height, 0)
        view.markdown = ViewFixtures.large
        XCTAssertTrue(spin(until: { !reported.isEmpty }))

        XCTAssertEqual(reported.last?.height ?? 0, height, accuracy: 0.5)
        XCTAssertEqual(view.frame.height, height, accuracy: 0.5)
    }

    /// The cells' markdown views are 32 points narrower than the table, so
    /// the first measurement, taken at the table's width before the views
    /// have one, is wrong for the width-sensitive row. The view reports the
    /// corrected height once it is laid out, and the documented host call
    /// applies it (this test process doesn't run self-sizing invalidation).
    func testSelfSizingTableCells() {
        let window = hostedWindow()
        let width = window.bounds.width - 32
        let sensitive = widthSensitiveMarkdown(narrow: width, wide: window.bounds.width, traits: window.traitCollection)
        let documents = [ViewFixtures.short, sensitive, ViewFixtures.medium, "", ViewFixtures.tasks]
        let host = MarkdownTableHost(documents: documents, reportsSizeChanges: true)
        host.tableView.frame = window.bounds
        window.rootViewController!.view.addSubview(host.tableView)

        window.layoutIfNeeded()
        spinRunLoop(0.2)
        window.layoutIfNeeded()

        for (row, markdown) in documents.enumerated() {
            let cell = host.tableView.cellForRow(at: IndexPath(row: row, section: 0)) as? MarkdownTableHost.Cell
            let expected = markdown.isEmpty ? 0 : referenceHeight(markdown, width: width, traits: window.traitCollection)
            XCTAssertEqual(cell?.frame.height ?? 0, expected + 16, accuracy: 1, "row \(row)")
            XCTAssertEqual(cell?.markdownView.knownHeight ?? 0, expected, accuracy: 0.5, "row \(row)")
        }
        XCTAssertLessThanOrEqual(host.configuredCells, documents.count + 2, "measured at the table's width, not at zero")
    }

    /// Finding the cell's real width only at layout, the view calls back with
    /// the height for it, for a host whose table doesn't self-size on
    /// invalidation.
    func testInsetCellReportsTheHeightForItsRealWidth() {
        let window = hostedWindow()
        let width = window.bounds.width - 32
        let sensitive = widthSensitiveMarkdown(narrow: width, wide: window.bounds.width, traits: window.traitCollection)
        let host = MarkdownTableHost(documents: [sensitive], reportsSizeChanges: true)
        host.tableView.frame = window.bounds
        window.rootViewController!.view.addSubview(host.tableView)

        window.layoutIfNeeded()
        XCTAssertTrue(spin(until: { !host.reportedSizes.isEmpty }))
        window.layoutIfNeeded()

        let expected = referenceHeight(sensitive, width: width, traits: window.traitCollection)
        XCTAssertEqual(host.reportedSizes.count, 1)
        XCTAssertEqual(host.reportedSizes.first?.width, width)
        XCTAssertEqual(host.reportedSizes.first?.height ?? 0, expected, accuracy: 0.5)
        XCTAssertEqual(host.tableView.cellForRow(at: IndexPath(row: 0, section: 0))?.frame.height ?? 0, expected + 16, accuracy: 1)
    }

    /// iOS 16+ self-sizing cells resize when the cell itself is invalidated,
    /// so the view invalidates its cell when a background render lands. A
    /// window without a connected scene, as in this test process, doesn't
    /// process that invalidation, so the documented host call stands in.
    func testTableCellIsInvalidatedWhenABackgroundRenderLands() {
        let window = hostedWindow()
        let host = MarkdownTableHost(documents: [ViewFixtures.short, ViewFixtures.short])
        host.tableView.frame = window.bounds
        window.rootViewController!.view.addSubview(host.tableView)
        window.layoutIfNeeded()
        let cell = host.tableView.cellForRow(at: IndexPath(row: 0, section: 0)) as? MarkdownTableHost.Cell
        var reported: CGSize?
        cell?.markdownView.onContentSizeChange = { size in
            reported = size
            host.tableView.performBatchUpdates(nil)
        }

        host.documents[0] = ViewFixtures.large
        cell?.markdownView.markdown = ViewFixtures.large
        window.layoutIfNeeded()
        let invalidations = cell?.invalidations ?? 0
        XCTAssertTrue(spin(until: { reported != nil }))
        window.layoutIfNeeded()

        XCTAssertGreaterThan(cell?.invalidations ?? 0, invalidations)
        let expected = referenceHeight(ViewFixtures.large, width: host.tableView.bounds.width - 32, traits: window.traitCollection)
        XCTAssertEqual(reported?.height ?? 0, expected, accuracy: 0.5)
        XCTAssertEqual(cell?.frame.height ?? 0, expected + 16, accuracy: 1)
    }

    func testSelfSizingCollectionCells() {
        let window = hostedWindow()
        let width = window.bounds.width - 32
        let sensitive = widthSensitiveMarkdown(narrow: width, wide: window.bounds.width, traits: window.traitCollection)
        let documents = [ViewFixtures.short, sensitive, ViewFixtures.medium, ViewFixtures.tasks]
        let host = MarkdownCollectionHost(documents: documents)
        host.collectionView.frame = window.bounds
        window.rootViewController!.view.addSubview(host.collectionView)

        window.layoutIfNeeded()
        spinRunLoop(0.2)
        window.layoutIfNeeded()

        for (item, markdown) in documents.enumerated() {
            let cell = host.collectionView.cellForItem(at: IndexPath(item: item, section: 0))
            let expected = referenceHeight(markdown, width: width, traits: window.traitCollection)
            XCTAssertEqual(cell?.frame.height ?? 0, expected + 16, accuracy: 1, "item \(item)")
        }
    }

    /// Documents over the sync threshold still render on the main thread
    /// when a new or reused (empty) cell is first measured, so every row has
    /// its height in the first pass and the table builds only what fits.
    func testOverThresholdDocumentsSizeCellsInTheFirstPass() {
        let window = hostedWindow()
        let markdown = ViewFixtures.overThreshold
        XCTAssertGreaterThan(markdown.utf8.count, EnrichedMarkdownView.defaultSyncRenderThresholdBytes)
        XCTAssertLessThan(markdown.utf8.count, EnrichedMarkdownView.defaultFirstMeasureSyncThresholdBytes)
        let host = MarkdownTableHost(documents: Array(repeating: markdown, count: 40))
        host.tableView.frame = window.bounds
        window.rootViewController!.view.addSubview(host.tableView)

        window.layoutIfNeeded()

        let expected = referenceHeight(markdown, width: window.bounds.width - 32, traits: window.traitCollection) + 16
        let visible = host.tableView.visibleCells.compactMap { $0 as? MarkdownTableHost.Cell }
        XCTAssertFalse(visible.isEmpty)
        for cell in visible {
            XCTAssertEqual(cell.frame.height, expected, accuracy: 1)
            XCTAssertEqual(cell.markdownView.asyncRenderCount, 0)
        }
        let fit = Int((window.bounds.height / expected).rounded(.up))
        XCTAssertLessThanOrEqual(host.configuredCells, fit + 3, "built only the cells that fit")
    }

    /// A background render started by a flush before the first measurement
    /// is taken over by that measurement, for a document within the empty
    /// view's limit: the host gets the real height, not 0, and no callback.
    func testFirstMeasurementTakesOverAnEarlierBackgroundRender() {
        let view = EnrichedMarkdownView()
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }
        view.markdown = ViewFixtures.overThreshold
        view.renderPendingChange(.runLoop)
        XCTAssertNotNil(view.inFlightInputs, "precondition: the flush started a background render")
        XCTAssertEqual(view.asyncRenderCount, 1)
        var landed = 0
        let show = view.controller.onUpdate
        view.controller.onUpdate = { update in
            show?(update)
            if case .rendered = update { landed += 1 }
        }

        let height = view.sizeThatFits(CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude)).height
        view.frame = CGRect(x: 0, y: 0, width: 300, height: height)
        view.layoutIfNeeded()

        XCTAssertEqual(height, referenceHeight(ViewFixtures.overThreshold, width: 300, traits: view.traitCollection), accuracy: 0.5)
        XCTAssertEqual(view.syncRenderCount, 1)
        XCTAssertNil(view.inFlightInputs)
        spinRunLoop(0.5)
        XCTAssertTrue(reported.isEmpty, "\(reported)")
        XCTAssertEqual(landed, 1, "the background render never lands")
    }

    /// Updates to a view that already shows text keep the normal threshold.
    func testOverThresholdUpdateOfAShownDocumentRendersInTheBackground() {
        let window = hostedWindow()
        let view = EnrichedMarkdownView(markdown: ViewFixtures.short)
        pin(view, in: window)
        window.layoutIfNeeded()

        view.markdown = ViewFixtures.overThreshold
        window.layoutIfNeeded()

        XCTAssertEqual(view.asyncRenderCount, 1)
    }

    /// A cell measured at the table's width whose height is the same at its
    /// own, narrower width is not invalidated again by its first layout.
    func testFirstLayoutAtAWidthWithTheSameHeightDoesNotInvalidateTheCell() {
        let window = hostedWindow()
        let width = window.bounds.width - 32
        let sensitive = widthSensitiveMarkdown(narrow: width, wide: window.bounds.width, traits: window.traitCollection)
        let host = MarkdownTableHost(documents: ["One line.", sensitive])
        host.tableView.frame = window.bounds
        window.rootViewController!.view.addSubview(host.tableView)

        window.layoutIfNeeded()
        let cells = (0..<2).map { host.tableView.cellForRow(at: IndexPath(row: $0, section: 0)) as? MarkdownTableHost.Cell }
        let stable = cells[0]?.invalidations ?? 0
        let changed = cells[1]?.invalidations ?? 0

        XCTAssertEqual(changed, stable + 1, "only the row whose height changed at its own width is invalidated again")
    }

    // MARK: - Size callbacks

    /// There and back in one run loop turn: the host took the narrow height,
    /// so the return to the first width must invalidate again although it
    /// matches the height measured before.
    func testWidthThereAndBackInOneTurnEndsWithTheRightHeight() {
        let window = hostedWindow()
        let sensitive = widthSensitiveMarkdown(narrow: 300, wide: 390, traits: window.traitCollection)
        let view = EnrichedMarkdownView(markdown: sensitive)
        pin(view, in: window)

        window.layoutIfNeeded()
        window.frame.size.width = 300
        window.layoutIfNeeded()
        XCTAssertEqual(view.frame.height, referenceHeight(sensitive, width: 300, traits: view.traitCollection), accuracy: 0.5)
        window.frame.size.width = 390
        window.layoutIfNeeded()

        XCTAssertEqual(view.frame.height, referenceHeight(sensitive, width: 390, traits: view.traitCollection), accuracy: 0.5)
    }

    /// Two widths in one run loop turn: the size check queued by the first
    /// layout still compares against the height the host measured.
    func testSecondWidthChangeBeforeTheSizeCheckStillCallsBack() {
        let window = hostedWindow()
        let sensitive = widthSensitiveMarkdown(narrow: 300, wide: 390, traits: window.traitCollection)
        let view = EnrichedMarkdownView(markdown: sensitive)
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }
        let measured = view.sizeThatFits(CGSize(width: 390, height: CGFloat.greatestFiniteMagnitude))
        view.frame = CGRect(origin: .zero, size: measured)
        view.layoutIfNeeded()

        view.frame.size.width = 300
        view.layoutIfNeeded()
        spinRunLoop()

        let expected = referenceHeight(sensitive, width: 300, traits: view.traitCollection)
        XCTAssertEqual(reported.count, 1, "\(reported)")
        XCTAssertEqual(reported.first?.width, 300)
        XCTAssertEqual(reported.first?.height ?? 0, expected, accuracy: 0.5)
    }

    func testWidthChangeRefreshesTheKnownHeightWithoutACallback() throws {
        let window = hostedWindow()
        let sensitive = widthSensitiveMarkdown(narrow: 288, wide: 358, traits: window.traitCollection)
        let view = EnrichedMarkdownView(markdown: sensitive + "\n\nReveal ||this||.")
        pin(view, in: window, inset: 16)
        window.layoutIfNeeded()
        spinRunLoop()
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }

        window.frame.size.width = 320
        window.layoutIfNeeded()
        spinRunLoop()
        XCTAssertEqual(view.bounds.width, 288)
        XCTAssertEqual(view.knownHeight ?? 0, referenceHeight(view.markdown, width: 288, traits: view.traitCollection), accuracy: 0.5)

        let range = try XCTUnwrap(SpoilerInteraction.concealedRanges(in: view.controller.attributedText).first)
        try XCTUnwrap(view.textView.onSpoilerTap)(range)
        spinRunLoop()

        XCTAssertTrue(reported.isEmpty, "a width change and a reveal change no height the host doesn't know: \(reported)")
    }

    func testBlankThenNewTextNeverReportsAnEmptyHeight() {
        let window = hostedWindow()
        let view = EnrichedMarkdownView(markdown: ViewFixtures.short)
        pin(view, in: window)
        window.layoutIfNeeded()
        spinRunLoop()
        var reported: [CGSize] = []
        view.onContentSizeChange = { reported.append($0) }

        view.markdown = ""
        view.markdown = ViewFixtures.medium
        spinRunLoop(0.3)
        window.layoutIfNeeded()

        XCTAssertLessThanOrEqual(reported.count, 1)
        XCTAssertFalse(reported.contains { $0.height == 0 }, "\(reported)")
        XCTAssertEqual(view.frame.height, referenceHeight(ViewFixtures.medium, width: 390, traits: view.traitCollection), accuracy: 0.5)

        // Then a width change: the host's own, so no callback.
        let count = reported.count
        window.frame.size.width = 320
        window.layoutIfNeeded()
        spinRunLoop()
        XCTAssertEqual(reported.count, count)
    }

    func testUnconstrainedSizeThatFitsIsNotTakenAsTheWidth() {
        let view = EnrichedMarkdownView(markdown: ViewFixtures.short)

        let size = view.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        let again = view.sizeThatFits(.zero)

        XCTAssertEqual(again, size, "a second, cached measurement returns the same natural width")
        XCTAssertNil(view.lastRequestedWidth)
        XCTAssertGreaterThan(size.width, 0)
        XCTAssertLessThan(size.width, 10_000, "the text's own width")
        XCTAssertGreaterThan(size.height, 0)

        let window = hostedWindow()
        pin(view, in: window)
        window.layoutIfNeeded()
        XCTAssertEqual(view.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: 0)).width, 390)
        XCTAssertNil(view.lastRequestedWidth)
    }

    // MARK: - Layout passes

    func testMeasurementTriggeredRenderLaysOutOnceWithoutASizeCallback() {
        let window = hostedWindow()
        let container = LayoutCountingView()
        container.frame = window.bounds
        window.rootViewController!.view.addSubview(container)
        let view = EnrichedMarkdownView()
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])
        window.layoutIfNeeded()
        var callbacks = 0
        view.onContentSizeChange = { _ in callbacks += 1 }
        container.layoutCount = 0

        view.markdown = ViewFixtures.medium
        window.layoutIfNeeded()
        spinRunLoop(0.3)
        window.layoutIfNeeded()

        XCTAssertEqual(container.layoutCount, 1)
        XCTAssertEqual(callbacks, 0)
        XCTAssertEqual(view.syncRenderCount, 1)
        XCTAssertGreaterThan(view.frame.height, 0)
    }

    // MARK: - Lifecycle

    func testStoryboardInit() throws {
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 50)).encode(with: archiver)
        archiver.finishEncoding()
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
        unarchiver.requiresSecureCoding = false

        let view = try XCTUnwrap(EnrichedMarkdownView(coder: unarchiver))
        view.markdown = ViewFixtures.short

        XCTAssertTrue(view.textView.superview === view)
        XCTAssertEqual(
            view.sizeThatFits(CGSize(width: 300, height: 1000)).height,
            referenceHeight(ViewFixtures.short, width: 300, traits: view.traitCollection),
            accuracy: 0.5
        )
    }

    func testNoRetainCycle() {
        weak var weakView: EnrichedMarkdownView?
        autoreleasepool {
            let window = makeWindow()
            let view = EnrichedMarkdownView(markdown: ViewFixtures.tasks)
            view.onLinkPress = { _ in }
            view.onContentSizeChange = { _ in }
            pin(view, in: window)
            window.layoutIfNeeded()
            view.markdown = ViewFixtures.large
            window.layoutIfNeeded()
            view.removeFromSuperview()
            window.isHidden = true
            weakView = view
        }
        spinRunLoop(0.5)
        XCTAssertNil(weakView)
    }
}

/// Counts its own layout passes.
private final class LayoutCountingView: UIView {
    var layoutCount = 0

    override func layoutSubviews() {
        layoutCount += 1
        super.layoutSubviews()
    }
}

/// A self-sizing table whose cells each hold one markdown view, reused
/// through `""` as the docs recommend.
@MainActor
final class MarkdownTableHost: NSObject, UITableViewDataSource {
    final class Cell: UITableViewCell {
        let markdownView = EnrichedMarkdownView()
        private(set) var invalidations = 0

        override func invalidateIntrinsicContentSize() {
            invalidations += 1
            super.invalidateIntrinsicContentSize()
        }

        override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
            super.init(style: style, reuseIdentifier: reuseIdentifier)
            markdownView.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(markdownView)
            NSLayoutConstraint.activate([
                markdownView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
                markdownView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
                markdownView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
                markdownView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16)
            ])
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func prepareForReuse() {
            super.prepareForReuse()
            markdownView.markdown = ""
        }
    }

    let tableView = UITableView(frame: .zero, style: .plain)
    var documents: [String]
    private(set) var configuredCells = 0
    private(set) var reportedSizes: [CGSize] = []
    private let reportsSizeChanges: Bool

    /// With `reportsSizeChanges`, self-sizing invalidation is off and every
    /// `onContentSizeChange` makes the documented `performBatchUpdates(nil)`.
    init(documents: [String], reportsSizeChanges: Bool = false) {
        self.documents = documents
        self.reportsSizeChanges = reportsSizeChanges
        super.init()
        if reportsSizeChanges { tableView.selfSizingInvalidation = .disabled }
        tableView.register(Cell.self, forCellReuseIdentifier: "cell")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        tableView.dataSource = self
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        documents.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath) as? Cell else {
            return UITableViewCell()
        }
        configuredCells += 1
        if reportsSizeChanges {
            cell.markdownView.onContentSizeChange = { [weak self] size in
                self?.reportedSizes.append(size)
                self?.tableView.performBatchUpdates(nil)
            }
        }
        cell.markdownView.markdown = documents[indexPath.row]
        return cell
    }
}

/// A compositional-layout collection view with estimated heights.
@MainActor
final class MarkdownCollectionHost: NSObject, UICollectionViewDataSource {
    final class Cell: UICollectionViewCell {
        let markdownView = EnrichedMarkdownView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            markdownView.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(markdownView)
            NSLayoutConstraint.activate([
                markdownView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
                markdownView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
                markdownView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
                markdownView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16)
            ])
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func prepareForReuse() {
            super.prepareForReuse()
            markdownView.markdown = ""
        }
    }

    let collectionView: UICollectionView
    let documents: [String]

    init(documents: [String]) {
        self.documents = documents
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(44))
        let item = NSCollectionLayoutItem(layoutSize: size)
        let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [item])
        let layout = UICollectionViewCompositionalLayout(section: NSCollectionLayoutSection(group: group))
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init()
        collectionView.register(Cell.self, forCellWithReuseIdentifier: "cell")
        collectionView.dataSource = self
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        documents.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cell", for: indexPath) as? Cell else {
            return UICollectionViewCell()
        }
        cell.markdownView.onContentSizeChange = { [weak collectionView] _ in
            collectionView?.collectionViewLayout.invalidateLayout()
        }
        cell.markdownView.markdown = documents[indexPath.item]
        return cell
    }
}
