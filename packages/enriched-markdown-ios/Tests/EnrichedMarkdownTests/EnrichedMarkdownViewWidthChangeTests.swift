import UIKit
import XCTest
@_spi(UIKit) @testable import EnrichedMarkdown

/// After a width change (a rotation) the view must look exactly as one laid
/// out at the new width from the start: spoiler overlays over the re-wrapped
/// text, decorations (checkboxes, quote borders) tiled over the new bounds,
/// and the height measured at the new width.
@MainActor
final class EnrichedMarkdownViewWidthChangeTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    private static let markdown = """
    - [ ] A task whose label is long enough to wrap onto another line when narrow
    - [x] A second task

    > A quote with a ||spoiler that is long enough to wrap differently at two widths|| and more text after it.

    The secret is ||hidden here|| and the code is ||1234||.
    """

    /// A view in a scroll view in a window, laid out at `width` with its
    /// fitted height, as a scrolling screen hosts it.
    private func hosted(width: CGFloat) -> (UIScrollView, EnrichedMarkdownView) {
        let window = makeWindow(width: 800, height: 900)
        self.window = window
        let scrollView = UIScrollView(frame: window.bounds)
        window.rootViewController!.view.addSubview(scrollView)
        let view = EnrichedMarkdownView(markdown: Self.markdown)
        view.spoilerOverlay = .solid
        scrollView.addSubview(view)
        resize(view, in: scrollView, to: width)
        return (scrollView, view)
    }

    /// Gives the view `width` and its fitted height, inside an animation, as
    /// a manual-frames host does when it rotates.
    private func resize(_ view: EnrichedMarkdownView, in scrollView: UIScrollView, to width: CGFloat) {
        UIView.animate(withDuration: 0.2) {
            view.frame = CGRect(x: 0, y: 0, width: width, height: view.frame.height)
            view.layoutIfNeeded()
            let height = view.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height
            view.frame.size.height = height
            scrollView.contentSize = view.frame.size
            self.window?.layoutIfNeeded()
        }
        spinRunLoop(0.5)
    }

    private func overlayFrames(_ view: EnrichedMarkdownView) -> [CGRect] {
        view.textView.subviews.compactMap { $0 as? SpoilerOverlayView }
            .map(\.frame)
            .sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }

    private func decorationFrames(_ view: EnrichedMarkdownView) -> [CGRect] {
        view.textView.subviews.filter { $0 is MarkdownDecorationView }.map(\.frame)
    }

    private func assertMatchesFresh(_ view: EnrichedMarkdownView, width: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        let changedOverlays = overlayFrames(view)
        let changedDecorations = decorationFrames(view)
        let changedHeight = view.frame.height
        let changedTextFrame = view.textView.frame
        let (_, fresh) = hosted(width: width)

        XCTAssertEqual(changedHeight, fresh.frame.height, accuracy: 0.5, "height", file: file, line: line)
        XCTAssertEqual(changedTextFrame, fresh.textView.frame, "text view frame", file: file, line: line)
        XCTAssertEqual(changedOverlays.count, overlayFrames(fresh).count, "overlay count", file: file, line: line)
        for (changed, expected) in zip(changedOverlays, overlayFrames(fresh)) {
            XCTAssertEqual(changed, expected, accuracy: 0.5, "overlay", file: file, line: line)
        }
        XCTAssertEqual(changedDecorations, decorationFrames(fresh), "decoration tiles", file: file, line: line)
    }

    func testNarrowingMatchesAFreshLayout() {
        let (scrollView, view) = hosted(width: 700)
        XCTAssertFalse(overlayFrames(view).isEmpty)

        resize(view, in: scrollView, to: 320)

        assertMatchesFresh(view, width: 320)
    }

    func testWideningMatchesAFreshLayout() {
        let (scrollView, view) = hosted(width: 320)

        resize(view, in: scrollView, to: 700)

        assertMatchesFresh(view, width: 700)
    }

    func testRoundTripMatchesAFreshLayout() {
        let (scrollView, view) = hosted(width: 320)

        resize(view, in: scrollView, to: 700)
        resize(view, in: scrollView, to: 320)

        assertMatchesFresh(view, width: 320)
    }

    // MARK: - Auto Layout in a scroll view, the window resized

    /// A long document, as on the example app's documents screen: it renders
    /// in the background and is many screens tall.
    private static let longMarkdown = (1...30).map { "## Section \($0)\n\n" + markdown }.joined(separator: "\n\n")

    /// A view pinned inside a vertical scroll view whose width follows the
    /// window, like the example app's documents screen, scrolled into the
    /// document.
    private func pinnedInScrollView(windowWidth: CGFloat) -> EnrichedMarkdownView {
        let window = makeWindow(width: windowWidth, height: 900)
        self.window = window
        let root = window.rootViewController!.view!
        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(scrollView)
        let view = EnrichedMarkdownView(markdown: Self.longMarkdown)
        view.spoilerOverlay = .solid
        view.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(view)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: root.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            view.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            view.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -16),
            view.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            view.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16)
        ])
        window.layoutIfNeeded()
        view.awaitRenders(in: self)
        spinRunLoop()
        scrollView.contentOffset.y = 2000
        window.layoutIfNeeded()
        return view
    }

    /// Resizes the window inside an animation, as a rotation does.
    private func resizeWindow(to width: CGFloat) {
        guard let window else { return }
        UIView.animate(withDuration: 0.2) {
            window.frame.size.width = width
            window.layoutIfNeeded()
        }
        spinRunLoop(0.5)
    }

    private func assertPinnedMatchesFresh(_ view: EnrichedMarkdownView, windowWidth: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        let changedOverlays = overlayFrames(view)
        let changedDecorations = decorationFrames(view)
        let changedFrame = view.frame
        let changedTextFrame = view.textView.frame
        let fresh = pinnedInScrollView(windowWidth: windowWidth)

        XCTAssertEqual(changedFrame, fresh.frame, "view frame", file: file, line: line)
        XCTAssertEqual(changedTextFrame, fresh.textView.frame, "text view frame", file: file, line: line)
        XCTAssertEqual(changedOverlays.count, overlayFrames(fresh).count, "overlay count", file: file, line: line)
        for (changed, expected) in zip(changedOverlays, overlayFrames(fresh)) {
            XCTAssertEqual(changed, expected, accuracy: 0.5, "overlay", file: file, line: line)
        }
        XCTAssertEqual(changedDecorations, decorationFrames(fresh), "decoration tiles", file: file, line: line)
    }

    func testPinnedViewNarrowingMatchesAFreshLayout() {
        let view = pinnedInScrollView(windowWidth: 844)
        resizeWindow(to: 390)
        assertPinnedMatchesFresh(view, windowWidth: 390)
    }

    func testPinnedViewWideningMatchesAFreshLayout() {
        let view = pinnedInScrollView(windowWidth: 390)
        resizeWindow(to: 844)
        assertPinnedMatchesFresh(view, windowWidth: 844)
    }

    func testPinnedViewRoundTripMatchesAFreshLayout() {
        let view = pinnedInScrollView(windowWidth: 390)
        resizeWindow(to: 844)
        resizeWindow(to: 390)
        assertPinnedMatchesFresh(view, windowWidth: 390)
    }
}
