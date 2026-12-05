import SwiftUI
import UIKit

/// The view follows what its render resolves against: its trait collection
/// (colour scheme, Dynamic Type, contrast, interface level, legibility
/// weight, layout direction), its tint and its `semanticContentAttribute`.
/// Each change compares the inputs it would render now with the ones shown
/// (or running), so a change that makes no difference renders nothing.
extension EnrichedMarkdownView {
    /// The traits that theme resolution reads: `resolvedColor(with:)` reads
    /// the colour-appearance traits, `preferredFont(compatibleWith:)` the
    /// text size and legibility weight, and the render the layout direction.
    @available(iOS 17.0, *)
    static var resolutionTraits: [UITrait] {
        UITraitCollection.systemTraitsAffectingColorAppearance + [
            UITraitPreferredContentSizeCategory.self,
            UITraitLegibilityWeight.self,
            UITraitLayoutDirection.self
        ]
    }

    func registerForResolutionChanges() {
        guard #available(iOS 17.0, *) else { return }
        registerForTraitChanges(Self.resolutionTraits) { (view: Self, _: UITraitCollection) in
            view.traitsDidChange()
        }
    }

    /// Before iOS 17 trait changes arrive only here. From iOS 17 the
    /// registration above handles them, so a change never renders twice.
    override public func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if #unavailable(iOS 17.0) {
            traitsDidChange()
        }
    }

    private func traitsDidChange() {
        traitChangeCount += 1
        resolutionMayHaveChanged()
    }

    /// Dimming (an alert, a sheet, a popover) renders nothing: the grey tint
    /// would cost a render on the way in and another on the way out. The
    /// view remembers what it resolves while dimmed, so a trait or direction
    /// change during the dim still renders, and undimming compares again.
    override public func tintColorDidChange() {
        super.tintColorDidChange()
        // Detached, a snapshot would describe traits the view may not have
        // when it is attached again, and could hide a change there:
        // `didMoveToWindow` compares with what is shown instead.
        if window == nil, hasBeenInWindow { return }
        if tintAdjustmentMode == .dimmed, dimmedResolution == nil {
            // Attaching into a dimmed window delivers this before
            // `didMoveToWindow`: a snapshot now would describe the window's
            // traits rather than what is shown, and hide the difference
            // `didMoveToWindow` is about to compare.
            if isAttachingToWindow { return }
            // The dim beginning. A later tint callback while dimmed falls
            // through and compares, so whatever order UIKit delivers tint and
            // trait callbacks in, none can absorb a change unseen.
            dimmedResolution = Resolution(resolvedInputs())
            return
        }
        if tintAdjustmentMode != .dimmed {
            dimmedResolution = nil
        }
        resolutionMayHaveChanged()
    }

    /// A view configured off-window resolved against the traits and tint it
    /// had then; the window may bring others.
    override public func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        isAttachingToWindow = newWindow != nil
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        isAttachingToWindow = false
        guard window != nil else { return }
        if !hasBeenInWindow {
            // A first attach compares with what is shown: a snapshot taken
            // under the window's traits before this call would hide the
            // off-window rendering. A re-attach keeps it, so moving back
            // into a dimmed window renders nothing.
            dimmedResolution = nil
        }
        hasBeenInWindow = true
        resolutionMayHaveChanged()
    }

    /// `.forceRightToLeft` and the like change
    /// `effectiveUserInterfaceLayoutDirection` without a trait change. The
    /// direction decides neutral paragraphs under `.firstStrong` only.
    override public var semanticContentAttribute: UISemanticContentAttribute {
        get { super.semanticContentAttribute }
        set {
            let oldValue = super.semanticContentAttribute
            super.semanticContentAttribute = newValue
            if newValue != oldValue { resolutionMayHaveChanged() }
        }
    }

    /// Schedules a render when the inputs resolved now differ from the ones
    /// shown, or from the running render's. With a render already pending,
    /// or nothing rendered yet, that render resolves the new values itself.
    ///
    /// Off-window after having been in one, the view waits instead: the tint
    /// and traits it inherited may be gone, and `didMoveToWindow` compares on
    /// the way back, so a detach and re-attach renders nothing. That also
    /// means its own tint, style or direction changes are ignored while
    /// detached. A view that was never in a window follows its own tint and
    /// traits, for hosts that measure it before attaching.
    ///
    /// While dimmed, a comparison with what is shown would always see the
    /// grey tint, so it compares with what it resolved when the dim began
    /// instead: only a real trait or direction change renders (with the
    /// grey tint, as UIKit's own controls show it), and undimming renders
    /// the real tint back.
    func resolutionMayHaveChanged() {
        if window == nil, hasBeenInWindow { return }
        guard !needsRender, !baseMarkdown.isEmpty else { return }
        guard let current = inFlightInputs ?? lastAppliedInputs else { return }
        let inputs = resolvedInputs()
        if tintAdjustmentMode != .dimmed {
            // A dim that ended while the view was detached left its snapshot.
            dimmedResolution = nil
        }
        if tintAdjustmentMode == .dimmed {
            let resolution = Resolution(inputs)
            let reference = dimmedResolution ?? Resolution(current)
            dimmedResolution = resolution
            if resolution != reference { resolutionDidChange() }
            return
        }
        if inputs != current {
            resolutionDidChange()
        }
    }

    /// Drops a running render at once, as a markdown change does: its
    /// completion may already be queued on the main thread, ahead of the
    /// flush `setNeedsRender()` schedules, and would show the old traits or
    /// tint until the replacement lands.
    private func resolutionDidChange() {
        if inFlightInputs != nil {
            controller.invalidate()
            inFlightInputs = nil
        }
        setNeedsRender()
    }

    /// What traits, tint and direction decide in a render's inputs.
    struct Resolution: Equatable {
        let config: MarkdownStyleConfiguration
        let layoutDirection: LayoutDirection

        init(_ inputs: MarkdownRenderInputs) {
            config = inputs.config
            layoutDirection = inputs.layoutDirection
        }
    }
}
