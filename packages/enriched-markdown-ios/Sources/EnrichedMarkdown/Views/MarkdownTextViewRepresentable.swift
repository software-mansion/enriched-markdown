import SwiftUI
import UIKit

struct MarkdownTextViewRepresentable: UIViewRepresentable {
    let attributedText: NSAttributedString
    let source: RenderedSource?
    let isBottomMarginEnabled: Bool
    let styleConfig: MarkdownStyleConfiguration
    /// The SwiftUI `openURL` action: where a tap goes when no legacy
    /// `onLinkPress` handler is installed.
    let openURL: (URL) -> Void
    let onLinkPress: ((URL) -> Void)?
    let onLinkLongPress: ((URL) -> Void)?
    let selectionMenuConfig: MarkdownSelectionMenu
    let isSelectionEnabled: Bool
    let selectionColor: Color?
    let onTaskListItemTap: ((TaskListInteraction.Hit) -> Void)?
    let spoilerOverlay: any SpoilerOverlayProvider
    let onSpoilerTap: ((NSRange) -> Void)?
    let onCodeBlockCopy: ((CodeBlockCopy) -> Void)?
    let accessibilityLabels: MarkdownAccessibilityLabels

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MarkdownTextView {
        let textView = MarkdownTextView()
        textView.delegate = context.coordinator
        textView.styleConfig = styleConfig
        return textView
    }

    func updateUIView(_ textView: MarkdownTextView, context: Context) {
        context.coordinator.openURL = openURL
        context.coordinator.onLinkPress = onLinkPress
        context.coordinator.onLinkLongPress = onLinkLongPress
        context.coordinator.source = source
        context.coordinator.selectionMenuConfig = selectionMenuConfig
        textView.onLinkPress = onLinkPress ?? openURL
        textView.styleConfig = styleConfig
        textView.isSelectionEnabled = isSelectionEnabled
        textView.tintColor = selectionColor.map { UIColor($0) }
        textView.onTaskListItemTap = onTaskListItemTap
        textView.spoilerOverlayProvider = spoilerOverlay
        textView.onSpoilerTap = onSpoilerTap
        textView.onCodeBlockCopy = onCodeBlockCopy
        textView.accessibilityLabels = accessibilityLabels
        textView.isBottomMarginEnabled = isBottomMarginEnabled
        textView.setMarkdownAttributedText(attributedText)
    }

    static func dismantleUIView(_ uiView: MarkdownTextView, coordinator: Coordinator) {
        uiView.delegate = nil
        uiView.onTaskListItemTap = nil
        uiView.onSpoilerTap = nil
        uiView.onCodeBlockCopy = nil
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MarkdownTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? UIScreen.main.bounds.width
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: size.height)
    }

    /// Forwards the text view's delegate calls to a `MarkdownTextViewDelegate`,
    /// and the representable's link handlers, source and menu config to its
    /// router and menu builder. The forwarding keeps the coordinator's
    /// existing surface, which `LinkInteractionTests` and
    /// `CoordinatorEditMenuTests` drive unchanged; the UIKit view installs a
    /// `MarkdownTextViewDelegate` directly and needs none of it.
    final class Coordinator: NSObject, UITextViewDelegate {
        private let textViewDelegate: MarkdownTextViewDelegate
        private let linkRouter: MarkdownLinkRouter

        override init() {
            textViewDelegate = MarkdownTextViewDelegate()
            linkRouter = textViewDelegate.linkRouter
            super.init()
        }

        /// nil only in tests; the view always installs the environment's action.
        var openURL: ((URL) -> Void)? {
            get { linkRouter.openURL }
            set { linkRouter.openURL = newValue }
        }

        var onLinkPress: ((URL) -> Void)? {
            get { linkRouter.onLinkPress }
            set { linkRouter.onLinkPress = newValue }
        }

        var onLinkLongPress: ((URL) -> Void)? {
            get { linkRouter.onLinkLongPress }
            set { linkRouter.onLinkLongPress = newValue }
        }

        var source: RenderedSource? {
            get { textViewDelegate.menuBuilder.source }
            set { textViewDelegate.menuBuilder.source = newValue }
        }

        var selectionMenuConfig: MarkdownSelectionMenu {
            get { textViewDelegate.menuBuilder.config }
            set { textViewDelegate.menuBuilder.config = newValue }
        }

        /// See `MarkdownLinkRouter.handleLinkPress`.
        func handleLinkPress(_ url: URL) -> Bool {
            linkRouter.handleLinkPress(url)
        }

        /// See `MarkdownLinkRouter.handleLinkLongPress`.
        func handleLinkLongPress(_ url: URL) -> Bool {
            linkRouter.handleLinkLongPress(url)
        }

        func textView(
            _ textView: UITextView,
            shouldInteractWith URL: URL,
            in characterRange: NSRange,
            interaction: UITextItemInteraction
        ) -> Bool {
            textViewDelegate.textView(textView, shouldInteractWith: URL, in: characterRange, interaction: interaction)
        }

        @available(iOS 17.0, *)
        func textView(
            _ textView: UITextView,
            primaryActionFor textItem: UITextItem,
            defaultAction: UIAction
        ) -> UIAction? {
            textViewDelegate.textView(textView, primaryActionFor: textItem, defaultAction: defaultAction)
        }

        @available(iOS 17.0, *)
        func textView(
            _ textView: UITextView,
            menuConfigurationFor textItem: UITextItem,
            defaultMenu: UIMenu
        ) -> UITextItem.MenuConfiguration? {
            textViewDelegate.textView(textView, menuConfigurationFor: textItem, defaultMenu: defaultMenu)
        }

        func textView(
            _ textView: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            textViewDelegate.textView(textView, editMenuForTextIn: range, suggestedActions: suggestedActions)
        }

        static func makeAction(for spec: MenuItemSpec) -> UIAction {
            SelectionMenuBuilder.makeAction(for: spec)
        }

        static func makeSelectAllAction(for textView: UITextView) -> UIAction {
            SelectionMenuBuilder.makeSelectAllAction(for: textView)
        }

        static func selectEntireDocument(in textView: UITextView) {
            SelectionMenuBuilder.selectEntireDocument(in: textView)
        }

        static func containsSelectAll(_ elements: [UIMenuElement]) -> Bool {
            SelectionMenuBuilder.containsSelectAll(elements)
        }

        static func splice(_ actions: [UIMenuElement], into suggestedActions: [UIMenuElement]) -> [UIMenuElement] {
            SelectionMenuBuilder.splice(actions, into: suggestedActions)
        }
    }
}
