import UIKit

extension EnrichedMarkdownView {
    /// Proposed widths from here up count as no width at all.
    static let unconstrainedWidth: CGFloat = 100_000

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
    /// An empty view's 0 counts as seen too: a host that applied it after a
    /// clear must hear about the next document, even when that one is as tall
    /// as the document before the clear. Counting it where the host didn't
    /// apply it costs at most one extra callback.
    ///
    /// A measurement taken while a background render is still running is
    /// the host's baseline too: the host applies the old document's height
    /// at this width (a manual-frame host remeasuring at a new width), and
    /// the render, when it lands, must compare against that, not against a
    /// height for the previous width that may equal the new document's. A
    /// probe at another width that the host doesn't apply becomes the
    /// baseline then too: that costs one extra callback, or a missed one
    /// only when the new height happens to equal the probed one. Auto
    /// Layout measures at the layout width, so only explicit
    /// `sizeThatFits(_:)` probes are affected.
    ///
    /// With no height known yet (nothing measured, or a render that ran
    /// before the view had any width), the measurement is the first height
    /// the host sees, and becomes the baseline. As above, a probe the host
    /// doesn't apply, landing between such a render and its size check, is
    /// taken as seen too.
    func measuredHeight(forWidth width: CGFloat) -> CGFloat {
        // A pending change, or an empty view's running render that the
        // measurement takes over: either way the host sees the new height.
        let takesPendingChange = needsRender || (inFlightInputs != nil && controller.attributedText.length == 0)
        renderPendingChange(.measurement)
        let height = shownHeight(forWidth: width)
        if takesPendingChange || knownHeight == nil || inFlightInputs != nil || controller.attributedText.length == 0 {
            knownHeight = height
        }
        return height
    }

    /// The height of the text on screen. An empty document measures 0, not
    /// the text view's one empty line.
    func shownHeight(forWidth width: CGFloat) -> CGFloat {
        guard controller.attributedText.length > 0 else { return 0 }
        return textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    /// Before its first layout the view measured at a stand-in width (an
    /// ancestor's, or the last requested one), so the host may hold a height
    /// for the wrong width: check it, and call back if it differs. Later
    /// width changes come from the host, which measures again itself, so the
    /// height at the new width becomes the one the host knows.
    ///
    /// The refresh waits while a size check is queued or a render is running:
    /// that check (or the render's) compares against the height the host
    /// really holds, and must not find it already overwritten. Two widths in
    /// one run loop turn, as in a cell's first layout followed by a rotation,
    /// would otherwise lose the callback.
    func layoutWidthDidChange(from previousWidth: CGFloat) {
        guard bounds.width > 0 else { return }
        if previousWidth == 0 {
            scheduleSizeCheck()
        } else if knownHeight != nil, !needsRender, !isSizeCheckScheduled, inFlightInputs == nil {
            knownHeight = shownHeight(forWidth: bounds.width)
        }
    }

    /// Whether the height at the new width may differ from the one the host
    /// holds. A cell whose first measurement was already right needs no
    /// second self-sizing pass when it is laid out at that width. While a
    /// size check is queued `knownHeight` isn't refreshed on width changes,
    /// so it may not be the height the host holds now (390 → 300 → 390 in
    /// one turn): invalidate then too.
    func heightMayDifferFromKnown() -> Bool {
        guard bounds.width > 0, let knownHeight, !needsRender, inFlightInputs == nil, !isSizeCheckScheduled else {
            return true
        }
        return abs(shownHeight(forWidth: bounds.width) - knownHeight) > 0.5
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
        // A change still waiting for its render would report the text it
        // replaces (an empty view, after `""` and a new document): render it
        // first, and leave a background render to report when it lands.
        renderPendingChange(.runLoop)
        guard inFlightInputs == nil, let width = layoutWidth else { return }
        let height = shownHeight(forWidth: width)
        guard abs(height - (knownHeight ?? 0)) > 0.5 else { return }
        knownHeight = height
        onContentSizeChange?(CGSize(width: width, height: height))
    }
}
