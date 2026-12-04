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
            view.resolutionMayHaveChanged()
        }
    }

    /// Before iOS 17 trait changes arrive only here. From iOS 17 the
    /// registration above handles them, so a change never renders twice.
    override public func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if #unavailable(iOS 17.0) {
            resolutionMayHaveChanged()
        }
    }

    /// An alert or a sheet dims the tint; re-rendering the document for that
    /// would cost a render on the way in and another on the way out, for
    /// links and checkboxes greyed out under a dimming view.
    override public func tintColorDidChange() {
        super.tintColorDidChange()
        guard tintAdjustmentMode != .dimmed else { return }
        resolutionMayHaveChanged()
    }

    /// A view configured off-window resolved against the traits and tint it
    /// had then; the window may bring others.
    override public func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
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
    func resolutionMayHaveChanged() {
        guard !needsRender, !baseMarkdown.isEmpty else { return }
        guard let current = inFlightInputs ?? lastAppliedInputs else { return }
        if resolvedInputs() != current {
            setNeedsRender()
        }
    }
}
