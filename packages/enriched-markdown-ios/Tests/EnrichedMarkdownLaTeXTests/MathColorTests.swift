import SwiftUI
import UIKit
import XCTest
@testable import EnrichedMarkdown
@testable import EnrichedMarkdownLaTeX

/// RaTeX refuses a color with a part outside 0...1. Wide colors have such
/// parts, and so has `label` in dark mode: UIKit converts its gray white to
/// 1.0000001. The formula must be drawn all the same.
@MainActor
final class MathColorTests: XCTestCase {
    private struct RGBA: Equatable {
        var red: Int
        var green: Int
        var blue: Int
        var alpha: Int
    }

    private let source = "Inline $x^2$\n\n$$\\frac{a}{b}$$"
    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    // MARK: - Helpers

    /// The color of the formula's most opaque pixel, in sRGB.
    private func ink(of result: MathTypesetResult) -> RGBA? {
        let width = Int(result.size.width) * 4
        let height = Int(result.size.height) * 4
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.scaleBy(x: 4, y: 4)
        result.draw(context)

        guard let start = stride(from: 0, to: pixels.count, by: 4).max(by: { pixels[$0 + 3] < pixels[$1 + 3] }),
              pixels[start + 3] > 0 else { return nil }
        let alpha = Double(pixels[start + 3])
        let parts = (0..<3).map { Int((Double(pixels[start + $0]) * 255 / alpha).rounded()) }
        return RGBA(red: parts[0], green: parts[1], blue: parts[2], alpha: Int(alpha))
    }

    private func typesetInk(
        _ color: UIColor,
        displayMode: Bool = false,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> RGBA? {
        let result = MathRenderer.raTeXTypeset("x^2", displayMode: displayMode, fontSize: 17, color: color)
        XCTAssertNotNil(result, "not typeset", file: file, line: line)
        return result.flatMap(ink)
    }

    private func config(
        _ style: UIUserInterfaceStyle,
        @MarkdownThemeBuilder theme: () -> MarkdownThemeGroup = { MarkdownThemeGroup(contents: []) }
    ) -> MarkdownStyleConfiguration {
        MarkdownStyleConfiguration.resolve(
            layers: [.default, .latexDefault, MarkdownTheme(theme)],
            traitCollection: UITraitCollection(userInterfaceStyle: style)
        )
    }

    private func assertDrawsBothFormulas(
        _ rendered: NSAttributedString,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(mathAttachments(in: rendered).count, 2, file: file, line: line)
        XCTAssertFalse(rendered.string.contains("$"), "shows the source: \(rendered.string)", file: file, line: line)
    }

    // MARK: - Engine

    func testWhiteFromEveryColorSpaceIsDrawnWhite() {
        let white = RGBA(red: 255, green: 255, blue: 255, alpha: 255)
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        for displayMode in [false, true] {
            XCTAssertEqual(typesetInk(.label.resolvedColor(with: dark), displayMode: displayMode), white)
            XCTAssertEqual(typesetInk(.white, displayMode: displayMode), white)
            XCTAssertEqual(typesetInk(UIColor(displayP3Red: 1, green: 1, blue: 1, alpha: 1), displayMode: displayMode), white)
            // What `label` gives, should UIKit's conversion change.
            let justAbove = UIColor(red: 1.0000002, green: 1.0000002, blue: 1.0000002, alpha: 1)
            XCTAssertEqual(typesetInk(justAbove, displayMode: displayMode), white)
        }
    }

    func testWideColorIsDrawnLikeTheSRGBColorAtItsEdge() {
        XCTAssertEqual(
            typesetInk(UIColor(displayP3Red: 1, green: 0, blue: 0, alpha: 1)),
            typesetInk(UIColor(red: 1, green: 0, blue: 0, alpha: 1))
        )
        XCTAssertEqual(
            typesetInk(UIColor(displayP3Red: 0, green: 1, blue: 0, alpha: 1)),
            typesetInk(UIColor(red: 0, green: 1, blue: 0, alpha: 1))
        )
    }

    func testTransparencyIsKept() throws {
        let ink = try XCTUnwrap(typesetInk(UIColor(white: 1, alpha: 0.5)))
        XCTAssertEqual(ink.alpha, 128, accuracy: 1)
        XCTAssertEqual(ink.red, 255)
    }

    func testColorInsideTheRangeIsUnchanged() throws {
        let color = UIColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 0.8)
        let displayList = try RaTeXEngine.shared.parse("x^2", displayMode: false, color: color)
        let renderer = RaTeXRenderer(displayList: displayList, fontSize: 17)
        let untouched = MathTypesetResult(width: renderer.width, ascent: renderer.height, descent: renderer.depth) {
            renderer.draw(in: $0)
        }
        XCTAssertEqual(typesetInk(color), try XCTUnwrap(ink(of: untouched)))
    }

    // MARK: - Document

    func testDarkModeDrawsInlineAndBlockFormulas() {
        assertDrawsBothFormulas(MarkdownRenderer.renderLaTeX(source, config: config(.dark)))
        assertDrawsBothFormulas(MarkdownRenderer.renderLaTeX(source, config: config(.light)))
    }

    func testCustomWideFormulaColors() {
        let config = config(.light) {
            InlineMath().foregroundStyle(Color(.displayP3, red: 1, green: 0.2, blue: 0))
            MathBlock().foregroundStyle(Color(.displayP3, red: 0, green: 1, blue: 0.2, opacity: 0.6))
        }
        assertDrawsBothFormulas(MarkdownRenderer.renderLaTeX(source, config: config))
    }

    func testDarkEnrichedMarkdownViewDrawsFormulas() {
        let view = EnrichedMarkdownView()
        view.overrideUserInterfaceStyle = .dark
        view.markdown = source
        view.enableLaTeX()
        XCTAssertGreaterThan(view.sizeThatFits(CGSize(width: 390, height: CGFloat.greatestFiniteMagnitude)).height, 0)
        assertDrawsBothFormulas(view.controller.attributedText)
    }

    func testDarkEnrichedMarkdownTextDrawsFormulas() throws {
        let host = UIHostingController(rootView: EnrichedMarkdownText(source).markdownLaTeX())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
        self.window = window
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = host
        window.makeKeyAndVisible()

        var shown: NSAttributedString?
        let deadline = Date(timeIntervalSinceNow: 5)
        while shown == nil, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            shown = host.view.firstSubview(of: MarkdownTextView.self)?.attributedText.flatMap { $0.length > 0 ? $0 : nil }
        }
        assertDrawsBothFormulas(try XCTUnwrap(shown))
    }
}
