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
        measureSizing { markdown in
            let view = EnrichedMarkdownView()
            view.markdown = markdown
            _ = view.sizeThatFits(CGSize(width: Self.width, height: CGFloat.greatestFiniteMagnitude))
        }
    }

    /// The same work through main's API only: resolve the default theme,
    /// render, show and measure in a bare text view.
    @MainActor
    func testUIKitViewSizingOfSmallDocumentsReference() {
        let traits = UIView().traitCollection
        measureSizing { markdown in
            let config = MarkdownStyleConfiguration.resolve(layers: [.default], traitCollection: traits)
            let textView = MarkdownTextView()
            textView.styleConfig = config
            textView.setMarkdownAttributedText(MarkdownRenderer.render(markdown, config: config))
            _ = textView.sizeThatFits(CGSize(width: Self.width, height: CGFloat.greatestFiniteMagnitude))
        }
    }

    /// Times `size` over every document after one untimed warm-up pass, and
    /// drains the main queue between iterations, outside the timing: the view
    /// schedules its batched flush there.
    @MainActor
    private func measureSizing(_ size: (String) -> Void) {
        Self.smallDocuments.forEach(size)
        RunLoop.main.run(until: Date())
        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        measure(metrics: [XCTClockMetric()], options: options) {
            startMeasuring()
            autoreleasepool { Self.smallDocuments.forEach(size) }
            stopMeasuring()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }
}
