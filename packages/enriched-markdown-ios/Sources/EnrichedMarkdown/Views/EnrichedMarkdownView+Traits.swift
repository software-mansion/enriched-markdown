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

    override public func tintColorDidChange() {
        super.tintColorDidChange()
        resolutionMayHaveChanged()
    }

    /// A view configured off-window resolved against the traits and tint it
    /// had then; the window may bring others.
    override public func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        hasBeenInWindow = true
        resolutionMayHaveChanged()
    }

    /// Mirrors the layout for `.forceRightToLeft` and the like, which changes
    /// `effectiveUserInterfaceLayoutDirection` without a trait change.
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
    /// Two states wait instead of comparing:
    /// - Off-window after having been in one: the tint and traits it
    ///   inherited may be gone. `didMoveToWindow` compares on the way back,
    ///   so a detach and re-attach renders nothing. A view that was never in
    ///   a window follows its own tint and traits, for hosts that measure it
    ///   before attaching.
    /// - A dimmed tint (an alert or a sheet is up): any comparison would see
    ///   the grey tint, and rendering it costs a render on the way in and
    ///   another on the way out. `tintColorDidChange` compares again when
    ///   the tint comes back. A setter still renders while dimmed.
    func resolutionMayHaveChanged() {
        if window == nil, hasBeenInWindow { return }
        guard tintAdjustmentMode != .dimmed else { return }
        guard !needsRender, !baseMarkdown.isEmpty else { return }
        guard let current = inFlightInputs ?? lastAppliedInputs else { return }
        if resolvedInputs() != current {
            setNeedsRender()
        }
    }
}
