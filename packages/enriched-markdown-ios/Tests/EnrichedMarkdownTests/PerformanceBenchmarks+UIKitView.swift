import UIKit
import XCTest
@_spi(UIKit) @testable import EnrichedMarkdown

/// The UIKit view's sizing path, which the base branch of a comparison can't
/// build: `benchmark.mjs` copies only `PerformanceBenchmarks.swift` into the
/// base worktree, so nothing there may name `EnrichedMarkdownView`. Each test
/// here is paired with a `…Reference` test that does the same work with a
/// bare text view, and `benchmark.mjs` reports the ratio between the two.
extension PerformanceBenchmarks {
    /// Forty documents under the sync-render threshold, as the visible rows
    /// of a table: each one configured and measured once.
    private static let smallDocuments = (1...40).map { row in
        """
        ### Row \(row)

        Some **markdown** with *emphasis*, `code` and a [link](https://example.com/\(row)), \
        long enough to wrap onto a second line on a phone.

        - [ ] A task
        - An item
        """
    }

    private static let width: CGFloat = 390

    /// Configure, render on the main thread and measure: what a self-sizing
    /// cell's first layout costs.
    @MainActor
    func testUIKitViewSizingOfSmallDocuments() {
        precondition(Self.smallDocuments.allSatisfy { $0.utf8.count <= EnrichedMarkdownView.defaultSyncRenderThresholdBytes })
        measureSizing(timing: Self.sizeWithView, between: Self.sizeWithTextView)
    }

    /// The same work through main's API only: resolve the default theme,
    /// render, show and measure in a bare text view.
    @MainActor
    func testUIKitViewSizingOfSmallDocumentsReference() {
        measureSizing(timing: Self.sizeWithTextView, between: Self.sizeWithView)
    }

    @MainActor
    private static func sizeWithView(_ markdown: String) {
        let view = EnrichedMarkdownView()
        view.markdown = markdown
        _ = view.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
    }

    @MainActor
    private static func sizeWithTextView(_ markdown: String) {
        let config = MarkdownStyleConfiguration.resolve(layers: [.default], traitCollection: referenceTraits)
        let textView = MarkdownTextView()
        textView.styleConfig = config
        textView.setMarkdownAttributedText(MarkdownRenderer.render(markdown, config: config))
        _ = textView.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
    }

    /// What an off-window view resolves against.
    @MainActor
    private static let referenceTraits = UIView().traitCollection

    /// Times `timed` over every document. XCTest runs the two tests one after
    /// the other in a fixed order, so each iteration also runs the partner's
    /// workload, untimed, before and after the timed pass: both tests then see
    /// the same sequence of work and the same machine state, and drift over
    /// the run can't favour whichever test runs second. The main queue drains
    /// between iterations, outside the timing, since the view schedules its
    /// batched flush there.
    @MainActor
    private func measureSizing(timing timed: (String) -> Void, between partner: (String) -> Void) {
        Self.smallDocuments.forEach(timed)
        Self.smallDocuments.forEach(partner)
        RunLoop.main.run(until: Date())
        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        measure(metrics: [XCTClockMetric()], options: options) {
            autoreleasepool { Self.smallDocuments.forEach(partner) }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            startMeasuring()
            autoreleasepool { Self.smallDocuments.forEach(timed) }
            stopMeasuring()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            autoreleasepool { Self.smallDocuments.forEach(partner) }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }
}
