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

    /// Publishes exactly the fields `update` carries, text first. The source is
    /// read back from the controller rather than the payload, so a subscriber
    /// that re-enters the store from its `attributedText` sink (a reveal or a
    /// toggle) can't leave the store holding a source older than the
    /// controller's.
    private func publish(_ update: MarkdownRenderController.Update) {
        switch update {
        case .cleared:
            attributedText = controller.attributedText
            source = nil
        case let .rendered(text, _):
            attributedText = text
            source = controller.source
        case let .revealed(text):
            attributedText = text
        case let .toggled(text, toggledSource):
            attributedText = text
            if toggledSource != nil {
                source = controller.source
            }
        }
    }
}
