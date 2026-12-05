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

    /// Set while `publish` assigns, so a nested update is queued, not
    /// published mid-assignment.
    private var isPublishing = false
    private var pendingText = false
    private var pendingSource = false

    /// Publishes exactly the fields `update` names, text first, read back
    /// from the controller.
    ///
    /// `@Published` emits before it stores, so a subscriber that re-enters
    /// the store from a sink (toggling a task, say) would otherwise have its
    /// nested update overwritten when the outer assignment completes. A
    /// nested update is therefore queued and published after the outer one,
    /// in order, so the store always ends on the controller's state.
    private func publish(_ update: MarkdownRenderController.Update) {
        let changesSource: Bool
        switch update {
        case .cleared, .rendered: changesSource = true
        case .revealed: changesSource = false
        case let .toggled(_, toggledSource): changesSource = toggledSource != nil
        }
        pendingText = true
        pendingSource = pendingSource || changesSource
        guard !isPublishing else { return }

        isPublishing = true
        defer { isPublishing = false }
        var firstPass = true
        while pendingText || pendingSource {
            let publishesText = pendingText
            let publishesSource = pendingSource
            pendingText = false
            pendingSource = false
            // Snapshot both before assigning: a sink may move the controller
            // on, and each pass must publish a text and source that belong
            // together. The queued pass then publishes the newer pair.
            let text = controller.attributedText
            let source = controller.source
            if publishesText {
                attributedText = text
            }
            // A queued pass names the source again even when the nested
            // update left it where it was; publish it only if it moved.
            if publishesSource, firstPass || self.source != source {
                self.source = source
            }
            firstPass = false
        }
    }
}
