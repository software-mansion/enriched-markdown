import UIKit

extension EnrichedMarkdownView {
    /// The width to measure at: the view's own, else (before its first
    /// layout, as in a cell's first sizing pass) the nearest sized
    /// ancestor's, else the last width a `sizeThatFits(_:)` asked for.
    /// Without the ancestor's width a self-sizing table would first see every
    /// cell as empty and build many more cells than fit on screen.
    var layoutWidth: CGFloat? {
        if bounds.width > 0 { return bounds.width }
        var view = superview
        while let current = view {
            if current.bounds.width > 0 { return current.bounds.width }
            view = current.superview
        }
        return lastRequestedWidth
    }

    /// The height at `width`, rendering a pending small change first. A
    /// request that takes a pending change sees the new content, so its
    /// height needs no callback; a background render it starts reports later.
    func measuredHeight(forWidth width: CGFloat) -> CGFloat {
        let takesPendingChange = needsRender
        renderPendingChange(.measurement)
        let height = shownHeight(forWidth: width)
        if takesPendingChange { knownHeight = height }
        return height
    }

    /// The height of the text on screen. An empty document measures 0, not
    /// the text view's one empty line.
    func shownHeight(forWidth width: CGFloat) -> CGFloat {
        guard controller.attributedText.length > 0 else { return 0 }
        return textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    /// The text view changed its text or an attachment resized.
    func textLayoutDidInvalidate() {
        switch renderTrigger {
        case .measurement:
            // The caller is measuring right now.
            return
        case .layout:
            scheduleSizeCheck()
        case .runLoop, nil:
            contentSizeMayHaveChanged()
        }
    }

    /// Asks the host to measure again, and reports the new height on the
    /// next run loop turn if it changed.
    func contentSizeMayHaveChanged() {
        invalidateIntrinsicContentSize()
        invalidateEnclosingCell()
        scheduleSizeCheck()
    }

    /// Self-sizing cells listen only to their own and their content view's
    /// invalidations, not to a subview's.
    func invalidateEnclosingCell() {
        var view = superview
        while let current = view {
            if current is UITableViewCell || current is UICollectionViewCell {
                current.invalidateIntrinsicContentSize()
                return
            }
            view = current.superview
        }
    }

    /// Coalesces height checks to one per run loop turn.
    func scheduleSizeCheck() {
        guard !isSizeCheckScheduled else { return }
        isSizeCheckScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isSizeCheckScheduled = false
            reportContentSizeIfChanged()
        }
    }

    private func reportContentSizeIfChanged() {
        guard let width = layoutWidth else { return }
        let height = shownHeight(forWidth: width)
        guard abs(height - (knownHeight ?? 0)) > 0.5 else { return }
        knownHeight = height
        onContentSizeChange?(CGSize(width: width, height: height))
    }
}
