import SwiftUI
import UIKit

/// A rendered document's original markdown paired with the parse options it
/// was rendered with — one value, so consumers can never pair a source with
/// the wrong options.
struct RenderedSource: Equatable {
    let markdown: String
    let options: MarkdownParsingOptions
}

/// What a render depends on, as one value so a change to any of it
/// schedules exactly one re-render.
struct MarkdownRenderInputs: Equatable {
    var markdown: String
    var config: MarkdownStyleConfiguration
    var options: MarkdownParsingOptions = .commonMark
    var imageRequestHeaders: [String: String] = [:]
    var plugins = RenderPluginList()
    var writingDirection: MarkdownWritingDirection = .firstStrong
    var layoutDirection: LayoutDirection = .leftToRight
    var codeBlockLayout: MarkdownCodeBlockLayout = .wrapping
    var admonitionTitles: MarkdownAdmonitionTitles = .default
}

struct RenderPluginList: Equatable {
    var values: [any MarkdownRenderPlugin] = []

    static func == (lhs: RenderPluginList, rhs: RenderPluginList) -> Bool {
        lhs.values.elementsEqual(rhs.values) { type(of: $0) == type(of: $1) }
    }
}

/// Publishes a `MarkdownRenderController`'s text and source for SwiftUI.
/// Each update assigns exactly the fields it carries, `attributedText`
/// first, so a subscriber sees one emission per field that changed.
@MainActor
final class MarkdownRenderStore: ObservableObject {
    @Published private(set) var attributedText = NSAttributedString()
    // Published together with `attributedText` so consumers never pair a new
    // source with a stale render result.
    @Published private(set) var source: RenderedSource?

    private let controller = MarkdownRenderController()

    init() {
        controller.onUpdate = { [weak self] update in
            self?.publish(update)
        }
    }

    func schedule(_ inputs: MarkdownRenderInputs) {
        controller.schedule(inputs)
    }

    /// Shows the concealed spoiler covering `range` in place.
    func revealSpoiler(in range: NSRange) {
        controller.revealSpoiler(in: range)
    }

    /// Flips one task item's checked state in place: rendered text and
    /// tracked source, no re-parse. Drops any in-flight render so a stale
    /// result can't revert the toggle.
    func applyTaskListToggle(index: Int, checked: Bool, config: MarkdownStyleConfiguration) {
        controller.applyTaskListToggle(index: index, checked: checked, config: config)
    }

    func invalidate() {
        controller.invalidate()
    }

    /// One update's fields, captured when the update arrives.
    private struct PendingPublish {
        let text: NSAttributedString
        let source: RenderedSource?
        let publishesSource: Bool
    }

    /// Set while `publish` assigns, so a nested update is queued, not
    /// published mid-assignment.
    private var isPublishing = false
    private var pending: [PendingPublish] = []

    /// Publishes exactly the fields `update` names, text first.
    ///
    /// `@Published` emits before it stores, so a subscriber that re-enters
    /// the store from a sink (toggling a task, say) would otherwise have its
    /// nested update overwritten when the outer assignment completes. Each
    /// update's text and source are therefore snapshotted when it arrives
    /// and published in arrival order, so every update gets its own
    /// emissions (two nested toggles publish both states) and the store
    /// ends on the controller's state.
    private func publish(_ update: MarkdownRenderController.Update) {
        let publishesSource: Bool
        switch update {
        case .cleared, .rendered: publishesSource = true
        case .revealed: publishesSource = false
        case let .toggled(_, toggledSource): publishesSource = toggledSource != nil
        }
        pending.append(PendingPublish(
            text: controller.attributedText,
            source: controller.source,
            publishesSource: publishesSource
        ))
        guard !isPublishing else { return }

        isPublishing = true
        defer { isPublishing = false }
        while !pending.isEmpty {
            let next = pending.removeFirst()
            attributedText = next.text
            // Every update that names the source publishes it, even when
            // the value is unchanged, as an update outside a sink does.
            if next.publishesSource {
                source = next.source
            }
        }
    }
}
