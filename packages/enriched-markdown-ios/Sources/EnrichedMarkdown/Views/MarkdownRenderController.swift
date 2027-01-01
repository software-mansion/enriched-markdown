import SwiftUI
import UIKit

/// One render, resolved against the controller's state when it was
/// scheduled: what to render, and what `apply` needs to show the result.
private struct PreparedMarkdownRender {
    let inputs: MarkdownRenderInputs
    /// The caller's markdown, as scheduled.
    let baseMarkdown: String
    /// `baseMarkdown`, or the toggled text when the base is unchanged.
    let markdown: String
    /// Whether the base is the one already shown, so revealed spoilers carry over.
    let keepsReveals: Bool
    /// The parse options the renderer settles on; the source keeps them for copying.
    let effectiveOptions: MarkdownParsingOptions

    /// Renders `markdown`. Runs on any thread.
    func render() -> NSAttributedString {
        MarkdownRenderer.render(
            markdown,
            config: inputs.config,
            options: inputs.options,
            imageRequestHeaders: inputs.imageRequestHeaders,
            plugins: inputs.plugins.values,
            writingDirection: inputs.writingDirection,
            layoutDirection: UIUserInterfaceLayoutDirection(inputs.layoutDirection),
            codeBlockLayout: inputs.codeBlockLayout,
            admonitionTitles: inputs.admonitionTitles
        )
    }
}

/// The render state behind a markdown view: the shown text and its source,
/// the caller's base markdown with any task toggles, and revealed spoilers.
/// Every change is reported through `onUpdate`, naming the fields that
/// changed, so an observer can publish each field only when it changes.
///
/// Renders go through `schedule` (background) or `renderNow` (main thread).
/// Both resolve toggles and reveals the same way and both supersede any
/// render still in flight (except a blank `schedule`; see there).
@MainActor
final class MarkdownRenderController {
    /// Which fields changed. The payloads are the values as of the update;
    /// an observer that can re-enter the controller (a sink that toggles a
    /// task, say) should read `attributedText` and `source` back from the
    /// controller instead, as `MarkdownRenderStore` does.
    enum Update {
        /// Blank markdown: `attributedText` and `source` are both empty.
        case cleared
        /// A render landed: both fields changed.
        case rendered(NSAttributedString, RenderedSource)
        /// A spoiler was revealed in place: only the text changed.
        case revealed(NSAttributedString)
        /// A task item was toggled in place: the text changed, and the
        /// source too when one existed.
        case toggled(NSAttributedString, RenderedSource?)
    }

    private(set) var attributedText = NSAttributedString()
    private(set) var source: RenderedSource?

    var onUpdate: ((Update) -> Void)?

    /// The caller's markdown as last scheduled. A schedule for the same base
    /// re-renders `currentMarkdown` instead — toggles survive style/flag
    /// re-renders — while a new base always wins.
    private var baseMarkdown: String?

    /// `baseMarkdown` plus any checkbox toggles applied since, tracked
    /// synchronously (unlike `source`, which waits for the render).
    private var currentMarkdown: String?

    /// Ordinals (see `SpoilerInteraction.spoilerRanges`) of spoilers revealed
    /// since the markdown last changed. Re-applied after a re-render of the
    /// same source (a theme change, say) so a revealed spoiler does not snap
    /// shut; a new source starts concealed. Table cells keep theirs on the
    /// table attachment, carried over by the same rule.
    private var revealedSpoilers: Set<Int> = []

    /// The caller's markdown behind `attributedText`, while its table reveals
    /// still count. A change of markdown clears it, so a detour such as
    /// A → B → A whose renders never applied can't bring A's reveals back.
    private var shownBaseMarkdown: String?

    private let coordinator = AsyncRenderCoordinator()

    /// Renders `inputs` in the background and applies the result, unless a
    /// later schedule, `renderNow`, toggle or `invalidate` supersedes it.
    /// Blank markdown clears everything at once but leaves an in-flight
    /// render alone, as `EnrichedMarkdownText` always has: that render still
    /// lands, so "Hello" → "" before the first render shows "Hello". This is
    /// a known SwiftUI bug, kept here because this refactor changes no
    /// SwiftUI behaviour; `renderNow` does not share it.
    func schedule(_ inputs: MarkdownRenderInputs) {
        if Self.isBlank(inputs.markdown) {
            clear()
            return
        }
        let prepared = prepare(inputs)
        coordinator.scheduleRender {
            prepared.render()
        } apply: { [weak self] result in
            guard let self else { return }
            apply(result, for: prepared)
        }
    }

    /// Renders `inputs` on the calling (main) thread and applies the result
    /// at once, with the same prepare and apply steps as `schedule`. Drops
    /// any in-flight render first, so it can't land on top of this one.
    /// Blank markdown clears everything, as in `schedule`.
    func renderNow(_ inputs: MarkdownRenderInputs) {
        coordinator.invalidate()
        if Self.isBlank(inputs.markdown) {
            clear()
            return
        }
        let prepared = prepare(inputs)
        apply(prepared.render(), for: prepared)
    }

    /// The same-base preamble every render runs before rendering: resolves
    /// the markdown to render and forgets revealed spoilers for a new base.
    /// It commits that state at once (a new base drops toggles and reveals
    /// even if the render never applies), so only `schedule` and
    /// `renderNow` call it, each pairing it with `apply`.
    private func prepare(_ inputs: MarkdownRenderInputs) -> PreparedMarkdownRender {
        let markdown = inputs.markdown
        let keepsReveals = markdown == baseMarkdown
        let resolved = keepsReveals ? (currentMarkdown ?? markdown) : markdown
        if !keepsReveals {
            revealedSpoilers = []
            shownBaseMarkdown = nil
        }
        baseMarkdown = markdown
        currentMarkdown = resolved
        return PreparedMarkdownRender(
            inputs: inputs,
            baseMarkdown: markdown,
            markdown: resolved,
            keepsReveals: keepsReveals,
            effectiveOptions: MarkdownRenderer.effectiveParsingOptions(inputs.options, plugins: inputs.plugins.values)
        )
    }

    /// Shows a render's result: re-reveals the spoilers revealed so far,
    /// carries table-cell reveals over from the shown text, and records the
    /// source.
    private func apply(_ result: NSAttributedString, for prepared: PreparedMarkdownRender) {
        let shown = SpoilerInteraction.revealing(in: result, ordinals: revealedSpoilers) ?? result
        if prepared.keepsReveals, shownBaseMarkdown == prepared.baseMarkdown {
            TableAttachment.carryRevealedSpoilers(from: attributedText, to: shown)
        }
        let renderedSource = RenderedSource(markdown: prepared.markdown, options: prepared.effectiveOptions)
        attributedText = shown
        shownBaseMarkdown = prepared.baseMarkdown
        source = renderedSource
        onUpdate?(.rendered(shown, renderedSource))
    }

    /// Shows the concealed spoiler covering `range` in place.
    func revealSpoiler(in range: NSRange) {
        guard let ordinal = SpoilerInteraction.spoilerRanges(in: attributedText)
            .firstIndex(where: { NSLocationInRange(range.location, $0) }),
            let revealed = SpoilerInteraction.revealing(in: attributedText, ordinals: [ordinal])
        else { return }
        attributedText = revealed
        revealedSpoilers.insert(ordinal)
        onUpdate?(.revealed(revealed))
    }

    /// Flips one task item's checked state in place: rendered text and
    /// tracked source, no re-parse. Drops any in-flight render so a stale
    /// result can't revert the toggle.
    func applyTaskListToggle(index: Int, checked: Bool, config: MarkdownStyleConfiguration) {
        guard let toggled = TaskListInteraction.togglingItem(
            in: attributedText,
            index: index,
            checked: checked,
            config: config
        ) else { return }

        coordinator.invalidate()
        attributedText = toggled
        var toggledSource: RenderedSource?
        if let markdown = currentMarkdown {
            let updatedSource = TaskListInteraction.togglingSource(markdown, index: index, checked: checked)
            currentMarkdown = updatedSource
            if let options = source?.options {
                toggledSource = RenderedSource(markdown: updatedSource, options: options)
                source = toggledSource
            }
        }
        onUpdate?(.toggled(toggled, toggledSource))
    }

    /// Starts a new document: drops any in-flight render and forgets the
    /// base, toggles and revealed spoilers. The shown text and its source
    /// stay until the next render replaces them, so the old document never
    /// flashes blank and Copy as Markdown still matches what is on screen.
    func reset() {
        coordinator.invalidate()
        baseMarkdown = nil
        currentMarkdown = nil
        revealedSpoilers = []
        shownBaseMarkdown = nil
    }

    /// Drops any in-flight render.
    func invalidate() {
        coordinator.invalidate()
    }

    /// Empty or whitespace-only markdown, which shows nothing.
    static func isBlank(_ markdown: String) -> Bool {
        markdown.isEmpty || markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Forgets the document: text, source, base, toggles and reveals.
    private func clear() {
        attributedText = NSAttributedString()
        source = nil
        baseMarkdown = nil
        currentMarkdown = nil
        revealedSpoilers = []
        shownBaseMarkdown = nil
        onUpdate?(.cleared)
    }
}

private extension UIUserInterfaceLayoutDirection {
    init(_ layoutDirection: LayoutDirection) {
        switch layoutDirection {
        case .rightToLeft: self = .rightToLeft
        case .leftToRight: self = .leftToRight
        @unknown default: self = .leftToRight
        }
    }
}
