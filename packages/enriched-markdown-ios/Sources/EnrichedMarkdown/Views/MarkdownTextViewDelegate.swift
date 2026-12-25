import UIKit

/// The `UITextViewDelegate` logic of a markdown text view: link routing,
/// the edit menu and the selection-handle guard, over a `MarkdownLinkRouter`
/// and a `SelectionMenuBuilder`.
final class MarkdownTextViewDelegate: NSObject, UITextViewDelegate {
    let linkRouter: MarkdownLinkRouter
    let menuBuilder: SelectionMenuBuilder

    init(linkRouter: MarkdownLinkRouter = MarkdownLinkRouter(), menuBuilder: SelectionMenuBuilder = SelectionMenuBuilder()) {
        self.linkRouter = linkRouter
        self.menuBuilder = menuBuilder
        super.init()
    }

    /// See `MarkdownTextView.isTouchOnSelectionHandle`: a selection knob
    /// parked over a link would otherwise fire it on drag start.
    private func isGrabbingSelectionHandle(_ textView: UITextView) -> Bool {
        (textView as? SelectionHandleTouchReporting)?.isTouchOnSelectionHandle ?? false
    }

    // iOS 16 (and 17+ fallback when the UITextItem methods are
    // unavailable): tap arrives as .invokeDefaultAction, long-press as
    // .presentActions or .preview.
    func textView(
        _ textView: UITextView,
        shouldInteractWith URL: URL,
        in characterRange: NSRange,
        interaction: UITextItemInteraction
    ) -> Bool {
        // `false` suppresses the system preview, as `nil` does for the two
        // UITextItem callbacks below.
        guard !isGrabbingSelectionHandle(textView) else { return false }

        switch interaction {
        case .invokeDefaultAction:
            return !linkRouter.handleLinkPress(URL)
        case .presentActions, .preview:
            return !linkRouter.handleLinkLongPress(URL)
        @unknown default:
            return true
        }
    }

    @available(iOS 17.0, *)
    func textView(
        _ textView: UITextView,
        primaryActionFor textItem: UITextItem,
        defaultAction: UIAction
    ) -> UIAction? {
        guard !isGrabbingSelectionHandle(textView) else { return nil }
        guard case .link(let url) = textItem.content, let handler = linkRouter.tapHandler else {
            return defaultAction
        }
        return UIAction { _ in handler(url) }
    }

    @available(iOS 17.0, *)
    func textView(
        _ textView: UITextView,
        menuConfigurationFor textItem: UITextItem,
        defaultMenu: UIMenu
    ) -> UITextItem.MenuConfiguration? {
        guard !isGrabbingSelectionHandle(textView) else { return nil }
        guard case .link(let url) = textItem.content else {
            return UITextItem.MenuConfiguration(menu: defaultMenu)
        }
        return linkRouter.handleLinkLongPress(url) ? nil : UITextItem.MenuConfiguration(menu: defaultMenu)
    }

    func textView(
        _ textView: UITextView,
        editMenuForTextIn range: NSRange,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        menuBuilder.menu(for: textView, range: range, suggestedActions: suggestedActions)
    }
}
