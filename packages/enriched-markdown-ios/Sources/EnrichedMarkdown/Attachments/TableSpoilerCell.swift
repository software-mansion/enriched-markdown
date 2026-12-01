import UIKit

/// Spoiler overlays for one table cell, placed from a TextKit 2 copy of its text.
@MainActor
final class TableSpoilerCell: SpoilerOverlayLayout {
    private unowned let host: UIView
    private let contentStorage = NSTextContentStorage()
    private let layoutManager = NSTextLayoutManager()
    private let container = SnapshotTextContainer(size: .zero)
    private(set) var text = NSAttributedString()
    private var textRect: CGRect = .zero
    private(set) lazy var overlays = SpoilerOverlayManager(layout: self, style: style)
    private let style: SpoilerStyle

    init(host: UIView, style: SpoilerStyle, rowBackground: UIColor) {
        self.host = host
        self.style = style
        container.lineFragmentPadding = 0
        contentStorage.addTextLayoutManager(layoutManager)
        layoutManager.textContainer = container
        overlays.particleBackdrop = Self.color(rowBackground, over: style.backgroundColor ?? .systemBackground)
    }

    var spoilerText: NSAttributedString { text }
    var spoilerOverlayHost: UIView { host }
    var isSpoilerLayoutReady: Bool { textRect.width > 0 }

    func enumerateSpoilerSegments(of range: NSRange, _ body: (CGRect, NSRange, CGFloat) -> Void) {
        let origin = textRect.origin
        TextLayoutHelpers.enumerateSegmentFrames(of: range, in: layoutManager) { frame, segmentRange, baseline in
            body(frame.offsetBy(dx: origin.x, dy: origin.y), segmentRange, baseline)
        }
    }

    func update(text: NSAttributedString, in textRect: CGRect, provider: any SpoilerOverlayProvider) {
        if text !== self.text {
            self.text = text
            contentStorage.attributedString = Self.alignedAsDrawn(text)
            overlays.textDidChange()
        }
        if container.size.width != textRect.width {
            container.size = CGSize(width: textRect.width, height: .greatestFiniteMagnitude)
        }
        self.textRect = textRect
        overlays.provider = provider
        overlays.update()
    }

    private static func alignedAsDrawn(_ text: NSAttributedString) -> NSAttributedString {
        let aligned = NSMutableAttributedString(attributedString: text)
        aligned.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: aligned.length)) { value, range, _ in
            guard let style = value as? NSParagraphStyle, style.alignment == .natural,
                  let left = style.mutableCopy() as? NSMutableParagraphStyle
            else { return }
            left.alignment = .left
            aligned.addAttribute(.paragraphStyle, value: left, range: range)
        }
        return aligned
    }

    private static func color(_ top: UIColor, over bottom: UIColor) -> UIColor {
        UIColor { traits in
            let page = bottom.resolvedColor(with: traits)
            guard let upper = rgba(of: top.resolvedColor(with: traits)), let lower = rgba(of: page) else { return page }
            let lowerWeight = lower[3] * (1 - upper[3])
            let alpha = upper[3] + lowerWeight
            guard alpha > 0 else { return .clear }
            let blended = (0..<3).map { (upper[$0] * upper[3] + lower[$0] * lowerWeight) / alpha }
            return UIColor(red: blended[0], green: blended[1], blue: blended[2], alpha: alpha)
        }
    }

    private static func rgba(of color: UIColor) -> [CGFloat]? {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return [red, green, blue, alpha]
    }
}
