import Combine
import UIKit
import XCTest
@testable import EnrichedMarkdown

@MainActor
final class TableSpoilerTests: XCTestCase {
    private var config: MarkdownStyleConfiguration!
    private var window: UIWindow?
    private let bodyCell = TableCellIndex(row: 1, column: 0)

    override func setUp() {
        super.setUp()
        config = MarkdownStyleConfiguration.baseline()
        StyleRecordingProvider.styles = []
    }

    override func tearDown() {
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    func testCellSpoilerIsConcealedWithItsColorStashed() throws {
        config.table.foregroundColor = .systemRed
        let cell = try XCTUnwrap(attachment("| A |\n|---|\n| ||secret|| shown |").model.cell(at: bodyCell))
        let secret = try XCTUnwrap(cell.plainText.range(of: "secret").map { NSRange($0, in: cell.plainText) })
        let shown = try XCTUnwrap(cell.plainText.range(of: "shown").map { NSRange($0, in: cell.plainText) })

        XCTAssertEqual(cell.drawnText.attribute(.foregroundColor, at: secret.location, effectiveRange: nil) as? UIColor, .clear)
        let stash = cell.attributedText.attribute(MarkdownAttribute.spoilerOriginalColors, at: secret.location, effectiveRange: nil)
        XCTAssertEqual((stash as? [NSAttributedString.Key: UIColor])?[.foregroundColor], .systemRed)
        XCTAssertEqual(cell.drawnText.attribute(.foregroundColor, at: shown.location, effectiveRange: nil) as? UIColor, .systemRed)
        XCTAssertEqual(cell.markdownText, "||secret|| shown")
    }

    func testTapRevealsTheSpoilerAndOnlyThenItsLink() throws {
        let table = try attachment("| A |\n|---|\n| ||[press](https://swmansion.com)|| |")
        let grid = try laidOutGrid(for: table)
        let overlay = try XCTUnwrap(overlays(in: grid).first)
        let tap = CGPoint(x: overlay.frame.midX, y: overlay.frame.midY)

        XCTAssertNil(grid.linkURL(at: tap))
        XCTAssertTrue(grid.revealSpoiler(at: tap))
        XCTAssertTrue(overlay.isRevealing)
        XCTAssertEqual(concealedCount(in: table, bodyCell), 0)
        XCTAssertEqual(grid.linkURL(at: tap), URL(string: "https://swmansion.com"))
    }

    func testStoreKeepsTableRevealsAcrossAConfigRerenderButNotNewMarkdown() throws {
        let markdown = "| A | B |\n|---|---|\n| ||kept|| | ||other|| |"
        let store = MarkdownRenderStore()
        renderSynchronously(store, markdown: markdown, config: config)
        XCTAssertTrue(try XCTUnwrap(tableAttachment(in: store.attributedText)).revealSpoiler(at: 0, in: bodyCell))

        var restyled = config!
        restyled.table.foregroundColor = .systemRed
        renderSynchronously(store, markdown: markdown, config: restyled)
        let rerendered = try XCTUnwrap(tableAttachment(in: store.attributedText))
        XCTAssertEqual(concealedCount(in: rerendered, bodyCell), 0)
        XCTAssertEqual(concealedCount(in: rerendered, TableCellIndex(row: 1, column: 1)), 1)

        renderSynchronously(store, markdown: markdown + "\n\nmore", config: restyled)
        XCTAssertEqual(concealedCount(in: try XCTUnwrap(tableAttachment(in: store.attributedText)), bodyCell), 1)
    }

    func testStoreDropsTableRevealsWhenTheMarkdownChangedUnderASupersededRender() throws {
        let markdown = "| A |\n|---|\n| ||kept|| |"
        let changed = markdown + "\n\nmore"
        let store = MarkdownRenderStore()
        renderSynchronously(store, markdown: markdown, config: config)
        XCTAssertTrue(try XCTUnwrap(tableAttachment(in: store.attributedText)).revealSpoiler(at: 0, in: bodyCell))

        var restyled = config!
        restyled.table.foregroundColor = .systemRed
        let applied = expectation(description: "changed markdown applied")
        let cancellable = store.$source.dropFirst().sink { source in
            if source?.markdown == changed { applied.fulfill() }
        }
        store.schedule(MarkdownRenderInputs(markdown: changed, config: config))
        store.schedule(MarkdownRenderInputs(markdown: changed, config: restyled))
        wait(for: [applied], timeout: 30)
        cancellable.cancel()

        XCTAssertEqual(concealedCount(in: try XCTUnwrap(tableAttachment(in: store.attributedText)), bodyCell), 1)
    }

    func testStoreDropsTableRevealsAfterARoundTripThroughOtherMarkdown() throws {
        let markdown = "| A |\n|---|\n| ||kept|| |"
        let store = MarkdownRenderStore()
        renderSynchronously(store, markdown: markdown, config: config)
        XCTAssertTrue(try XCTUnwrap(tableAttachment(in: store.attributedText)).revealSpoiler(at: 0, in: bodyCell))

        var restyled = config!
        restyled.table.foregroundColor = .systemRed
        let applied = expectation(description: "restyled render applied")
        let cancellable = store.$source.dropFirst().sink { _ in applied.fulfill() }
        store.schedule(MarkdownRenderInputs(markdown: markdown + "\n\nmore", config: config))
        store.schedule(MarkdownRenderInputs(markdown: markdown, config: config))
        store.schedule(MarkdownRenderInputs(markdown: markdown, config: restyled))
        wait(for: [applied], timeout: 30)
        cancellable.cancel()

        XCTAssertEqual(concealedCount(in: try XCTUnwrap(tableAttachment(in: store.attributedText)), bodyCell), 1)
    }

    func testOverlaysCoverTheDrawnTextInRightToLeftCells() throws {
        let header = "| A long header for width |\n"
        let cases: [(String, MarkdownWritingDirection)] = [
            (header + "|---|\n| שלום ||סוד|| עולם |", .firstStrong),
            (header + "|:---|\n| שלום ||סוד|| עולם |", .firstStrong),
            (header + "|---|\n| hello ||secret|| world |", .rightToLeft)
        ]
        for (markdown, direction) in cases {
            let rendered = MarkdownRenderer.render(markdown, config: config, writingDirection: direction)
            let grid = try laidOutGrid(for: try XCTUnwrap(tableAttachment(in: rendered)))
            let overlay = try XCTUnwrap(overlays(in: grid).first)
            let hidden = image(of: grid)
            XCTAssertTrue(grid.revealSpoiler(at: CGPoint(x: overlay.frame.midX, y: overlay.frame.midY)))

            let drawn = try XCTUnwrap(changedArea(from: hidden, to: image(of: grid)), markdown)
            XCTAssertEqual(drawn.minX, overlay.frame.minX, accuracy: 2, markdown)
            XCTAssertEqual(drawn.maxX, overlay.frame.maxX, accuracy: 2, markdown)
        }
    }

    func testTableSpoilersFollowTheHostsSpoilerHandler() throws {
        let (textView, table) = try hostedTable("| A |\n|---|\n| ||secret|| |")
        let overlay = try XCTUnwrap(overlays(in: try grid(of: table)).first)
        let tap = CGPoint(x: overlay.frame.midX, y: overlay.frame.midY)
        XCTAssertNil(textView.onSpoilerTap)

        table.handleTap(atGridPoint: tap)
        XCTAssertFalse(overlay.isRevealing)

        textView.onSpoilerTap = { _ in }
        table.handleTap(atGridPoint: tap)
        XCTAssertTrue(overlay.isRevealing)
    }

    func testParticleBackdropBlendsTheRowAndKeepsAPatternAsIs() throws {
        let markdown = "| A |\n|---|\n| ||secret|| |"
        config.spoiler.backgroundColor = .white
        config.table.rowEvenBackgroundColor = UIColor(white: 0, alpha: 0.5)
        let blended = try XCTUnwrap(overlays(in: laidOutGrid(for: attachment(markdown))).first?.backgroundColor)
        var white: CGFloat = 0, alpha: CGFloat = 0
        XCTAssertTrue(blended.resolvedColor(with: .current).getWhite(&white, alpha: &alpha))
        XCTAssertEqual(white, 0.5, accuracy: 0.01)
        XCTAssertEqual(alpha, 1, accuracy: 0.01)

        let pattern = UIColor(patternImage: makeImage())
        config.spoiler.backgroundColor = pattern
        let kept = try XCTUnwrap(overlays(in: laidOutGrid(for: attachment(markdown))).first?.backgroundColor)
        XCTAssertEqual(kept.resolvedColor(with: .current).cgColor.colorSpace?.model, .pattern)
    }

    func testCustomOverlaysInCellsGetTheThemeStyle() throws {
        config.spoiler.backgroundColor = nil
        config.table.rowEvenBackgroundColor = .systemYellow
        let grid = try laidOutGrid(for: attachment("| A |\n|---|\n| ||secret|| |"))

        grid.updateSpoilerOverlays(provider: StyleRecordingProvider())

        XCTAssertEqual(StyleRecordingProvider.styles, [config.spoiler])
    }

    func testProviderChangeReachesTableOverlays() throws {
        let (textView, table) = try hostedTable("| A |\n|---|\n| ||secret|| |")
        let grid = try self.grid(of: table)
        XCTAssertTrue(overlays(in: grid).first is ParticleSpoilerOverlayView)

        textView.spoilerOverlayProvider = SolidSpoilerOverlayProvider()
        table.layoutIfNeeded()

        XCTAssertEqual(overlays(in: grid).count, 1)
        XCTAssertTrue(overlays(in: grid).first is SolidSpoilerOverlayView)
    }

    // MARK: - Helpers

    private func attachment(_ markdown: String) throws -> TableAttachment {
        try XCTUnwrap(tableAttachment(in: MarkdownRenderer.render(markdown, config: config)))
    }

    private func tableAttachment(in text: NSAttributedString) -> TableAttachment? {
        var found: TableAttachment?
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, stop in
            if let table = value as? TableAttachment {
                found = table
                stop.pointee = true
            }
        }
        return found
    }

    private func laidOutGrid(for table: TableAttachment) throws -> TableGridView {
        let view = TableAttachmentView(attachment: table)
        view.frame = CGRect(x: 0, y: 0, width: 380, height: table.layout.totalHeight)
        view.layoutIfNeeded()
        return try grid(of: view)
    }

    /// A table inside a SwiftUI-hosted text view that has no spoiler handler.
    private func hostedTable(_ markdown: String) throws -> (MarkdownTextView, TableAttachmentView) {
        let representable = MarkdownTextViewRepresentable.fixture(
            attributedText: MarkdownRenderer.render(markdown, config: .baseline())
        )
        let (window, textView) = try host(representable, size: CGSize(width: 380, height: 800))
        self.window = window
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        textView.layoutIfNeeded()
        let table = try XCTUnwrap(textView.firstSubview(of: TableAttachmentView.self))
        table.layoutIfNeeded()
        return (textView, table)
    }

    private func grid(of table: TableAttachmentView) throws -> TableGridView {
        try XCTUnwrap(table.firstSubview(of: TableGridView.self))
    }

    private func overlays(in grid: TableGridView) -> [SpoilerOverlayView] {
        grid.subviews.compactMap { $0 as? SpoilerOverlayView }
    }

    private func image(of grid: TableGridView) -> UIImage {
        UIGraphicsImageRenderer(bounds: grid.bounds).image { context in
            UIColor.white.setFill()
            context.fill(grid.bounds)
            grid.draw(grid.bounds)
        }
    }

    /// Where the two images differ, in points.
    private func changedArea(from before: UIImage, to after: UIImage) throws -> CGRect? {
        let old = try rgbaRows(of: try XCTUnwrap(before.cgImage))
        let new = try rgbaRows(of: try XCTUnwrap(after.cgImage))
        var changed = CGRect.null
        for row in old.indices {
            for column in 0..<(old[row].count / 4) {
                let oldPixel = pixel(in: old, column: column, row: row)
                let newPixel = pixel(in: new, column: column, row: row)
                guard zip(oldPixel, newPixel).contains(where: { abs(Int($0) - Int($1)) > 40 }) else { continue }
                changed = changed.union(CGRect(x: column, y: row, width: 1, height: 1))
            }
        }
        guard !changed.isNull else { return nil }
        let scale = before.scale
        return CGRect(x: changed.minX / scale, y: changed.minY / scale, width: changed.width / scale, height: changed.height / scale)
    }

    private func concealedCount(in table: TableAttachment, _ cell: TableCellIndex) -> Int {
        SpoilerInteraction.concealedRanges(in: table.text(of: cell) ?? NSAttributedString()).count
    }

    private func renderSynchronously(_ store: MarkdownRenderStore, markdown: String, config: MarkdownStyleConfiguration) {
        let rendered = expectation(description: "render applied for \(markdown)")
        let cancellable = store.$source
            .dropFirst()
            .sink { _ in rendered.fulfill() }
        store.schedule(MarkdownRenderInputs(markdown: markdown, config: config))
        wait(for: [rendered], timeout: 30)
        cancellable.cancel()
    }
}

private struct StyleRecordingProvider: SpoilerOverlayProvider {
    @MainActor static var styles: [SpoilerStyle] = []

    func makeOverlay(charRange: NSRange, style: SpoilerStyle) -> SpoilerOverlayView {
        Self.styles.append(style)
        return SpoilerOverlayView(charRange: charRange)
    }
}
