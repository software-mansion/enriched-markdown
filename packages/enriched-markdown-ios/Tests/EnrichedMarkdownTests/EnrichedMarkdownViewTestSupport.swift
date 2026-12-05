import UIKit
import XCTest
@_spi(UIKit) @testable import EnrichedMarkdown

enum ViewFixtures {
    /// Well under the sync-render threshold.
    static let short = "Some **markdown** that wraps when the host is narrow, with a [link](https://swmansion.com)."

    static let medium = """
    # Heading

    A paragraph with **bold**, *italic* and `code`, long enough to wrap.

    - First item
    - Second item

    > A quote.
    """

    static let tasks = """
    - [ ] First task
    - [ ] Second task

    Reveal ||this spoiler|| here.
    """

    static let tableWithSpoiler = "| A | B |\n|---|---|\n| ||kept|| | [cell link](https://example.com/cell) |"

    /// About 1.5 KB: over the sync-render threshold, under the
    /// first-measurement one.
    static let overThreshold = (1...12)
        .map { "Paragraph \($0) with **bold**, *italic* and `code`, long enough to wrap twice on a phone screen." }
        .joined(separator: "\n\n")

    /// About 9 KB: renders in the background.
    static let large = (1...60)
        .map { "## Section \($0)\n\nParagraph \($0) with **bold**, *italic* and `code`, long enough to wrap twice on a phone." }
        .joined(separator: "\n\n")
}

extension XCTestCase {
    /// The height a plain text view gives `markdown` at `width`, rendered
    /// synchronously with the default theme (plus `themes`) and `traits`.
    func referenceHeight(
        _ markdown: String,
        width: CGFloat,
        themes: [MarkdownTheme] = [],
        traits: UITraitCollection
    ) -> CGFloat {
        let config = MarkdownStyleConfiguration.resolve(layers: [.default] + themes, traitCollection: traits)
        let textView = MarkdownTextView()
        textView.styleConfig = config
        textView.setMarkdownAttributedText(MarkdownRenderer.render(markdown, config: config))
        return textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    /// A paragraph one line long at `wide` that wraps at `narrow`, so a
    /// measurement at the wrong one of the two widths shows in the height.
    func widthSensitiveMarkdown(narrow: CGFloat, wide: CGFloat, traits: UITraitCollection) -> String {
        for count in 4...60 {
            let markdown = Array(repeating: "word", count: count).joined(separator: " ")
            if referenceHeight(markdown, width: narrow, traits: traits) > referenceHeight(markdown, width: wide, traits: traits) + 1 {
                return markdown
            }
        }
        XCTFail("no paragraph wraps at \(narrow) but not at \(wide)")
        return ""
    }

    /// A window with a container view controller, so trait collections are
    /// the ones a real screen has.
    func makeWindow(width: CGFloat = 390, height: CGFloat = 844) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: height))
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        return window
    }

    /// `view` pinned to the top, leading and trailing edges of `window`'s
    /// root view, with Auto Layout deciding its height.
    func pin(_ view: UIView, in window: UIWindow, inset: CGFloat = 0) {
        let root = window.rootViewController!.view!
        view.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: root.topAnchor, constant: inset),
            view.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            view.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset)
        ])
    }

    /// Spins the main run loop until `condition` holds or `timeout` passes.
    /// Every caller asserts the condition does come true, so a generous
    /// timeout only slows a test that is already failing; background renders
    /// of the large fixtures can take well over 5 s on a busy CI runner.
    @discardableResult
    func spin(until condition: () -> Bool, timeout: TimeInterval = 30) -> Bool {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while !condition(), Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        return condition()
    }

    /// Runs whatever is on the main queue now, and what that schedules.
    func spinRunLoop(_ seconds: TimeInterval = 0.1) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }
}

extension EnrichedMarkdownView {
    var renderCount: Int { syncRenderCount + asyncRenderCount }

    /// The string on screen.
    var shownString: String { controller.attributedText.string }

    /// Waits for every render started so far to land.
    func awaitRenders(in test: XCTestCase, timeout: TimeInterval = 30) {
        XCTAssertTrue(test.spin(until: { inFlightInputs == nil && !needsRender }, timeout: timeout), "render never landed")
    }

    /// The task hit at `index` of the shown text, as a checkbox tap reports it.
    func taskHit(_ index: Int) -> TaskListInteraction.Hit? {
        let text = controller.attributedText
        var hit: TaskListInteraction.Hit?
        text.enumerateAttribute(MarkdownAttribute.taskListIndex, in: NSRange(location: 0, length: text.length)) { value, range, stop in
            guard MarkdownAttributeValue.intValue(from: value) == index,
                  let checked = text.attribute(MarkdownAttribute.taskListItem, at: range.location, effectiveRange: nil)
            else { return }
            hit = TaskListInteraction.Hit(
                index: index,
                checked: MarkdownAttributeValue.boolValue(from: checked),
                itemText: TaskListInteraction.itemText(in: text, index: index)
            )
            stop.pointee = true
        }
        return hit
    }

    func firstTable() -> TableAttachment? {
        var found: TableAttachment?
        let text = controller.attributedText
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, stop in
            if let table = value as? TableAttachment {
                found = table
                stop.pointee = true
            }
        }
        return found
    }
}

extension EnrichedMarkdownView {
    /// Every render goes to the background, including an empty view's first
    /// measurement.
    func forcesBackgroundRenders() {
        syncRenderThresholdBytes = 0
        firstMeasurementSyncThresholdBytes = 0
    }
}
