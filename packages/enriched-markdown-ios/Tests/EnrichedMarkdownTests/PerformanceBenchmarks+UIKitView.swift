import UIKit
import XCTest
@_spi(UIKit) @testable import EnrichedMarkdown

/// The UIKit view's sizing path, which the base branch of a comparison can't
/// build: `benchmark.mjs` copies only `PerformanceBenchmarks.swift` into the
/// base worktree, so nothing there may name `EnrichedMarkdownView`. The test
/// times the view and a reference that does the same work with a bare text
/// view, interleaved, and reports them as `Time` and `Reference Time`;
/// `benchmark.mjs` reads the second as a `…Reference` row and reports the
/// ratio between the two.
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

    /// Configure, render on the main thread and measure, as a self-sizing
    /// cell's first layout does: through the view (`Time`), and through
    /// main's API only (`Reference Time`: resolve the default theme, render,
    /// show and measure in a bare text view).
    ///
    /// Both run in every iteration in the order view, reference, reference,
    /// view, so neither always runs first and drift within an iteration
    /// affects both alike; each value is the mean of its two passes.
    @MainActor
    func testUIKitViewSizingOfSmallDocuments() {
        precondition(Self.smallDocuments.allSatisfy { $0.utf8.count <= EnrichedMarkdownView.defaultSyncRenderThresholdBytes })
        let timings = PairedTimings()
        Self.smallDocuments.forEach(Self.sizeWithView)
        Self.smallDocuments.forEach(Self.sizeWithTextView)
        Self.drainMainQueue()
        measure(metrics: [PairedTimeMetric(timings)]) {
            timings.reset()
            timings.view += Self.time(Self.sizeWithView)
            timings.reference += Self.time(Self.sizeWithTextView)
            timings.reference += Self.time(Self.sizeWithTextView)
            timings.view += Self.time(Self.sizeWithView)
        }
    }

    /// Seconds to size every document with `size`. The main queue drains
    /// afterwards, untimed, since the view schedules its batched flush there.
    @MainActor
    private static func time(_ size: (String) -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        autoreleasepool { smallDocuments.forEach(size) }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
        drainMainQueue()
        return elapsed
    }

    @MainActor
    private static func drainMainQueue() {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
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
}

/// The two totals of one iteration, in seconds, shared with the metric.
private final class PairedTimings {
    var view: Double = 0
    var reference: Double = 0

    func reset() {
        view = 0
        reference = 0
    }
}

/// Reports an iteration's view and reference timings, each the mean of its
/// two passes, as `Time` and `Reference Time`.
private final class PairedTimeMetric: NSObject, XCTMetric {
    private let timings: PairedTimings
    private var view: Double = 0
    private var reference: Double = 0

    init(_ timings: PairedTimings) {
        self.timings = timings
    }

    func didStopMeasuring() {
        view = timings.view / 2
        reference = timings.reference / 2
    }

    func reportMeasurements(
        from startTime: XCTPerformanceMeasurementTimestamp,
        to endTime: XCTPerformanceMeasurementTimestamp
    ) throws -> [XCTPerformanceMeasurement] {
        [
            XCTPerformanceMeasurement(
                identifier: "com.swmansion.enriched.markdown.benchmarks.time",
                displayName: "Time",
                value: Measurement(value: view, unit: UnitDuration.seconds),
                polarity: .prefersSmaller
            ),
            XCTPerformanceMeasurement(
                identifier: "com.swmansion.enriched.markdown.benchmarks.referenceTime",
                displayName: "Reference Time",
                value: Measurement(value: reference, unit: UnitDuration.seconds),
                polarity: .prefersSmaller
            )
        ]
    }

    func copy(with zone: NSZone? = nil) -> Any {
        PairedTimeMetric(timings)
    }
}
