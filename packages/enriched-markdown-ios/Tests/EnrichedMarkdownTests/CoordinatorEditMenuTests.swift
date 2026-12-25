import UIKit
import XCTest
@testable import EnrichedMarkdown

/// The edit menu as the text view gets it, through the representable's
/// `Coordinator`.
final class CoordinatorEditMenuTests: XCTestCase {
    private var coordinator: MarkdownTextViewRepresentable.Coordinator!
    private var textView: UITextView!
    private let markdown = "Forests cover **31%** of land."

    override func setUp() {
        super.setUp()
        coordinator = MarkdownTextViewRepresentable.Coordinator()
        coordinator.source = RenderedSource(markdown: markdown, options: .commonMark)
        textView = UITextView()
        textView.isEditable = false
        textView.attributedText = MarkdownRenderer.render(markdown, config: .baseline())
    }

    private var standardEdit: UIMenu {
        UIMenu(title: "", identifier: .standardEdit, children: [
            UICommand(title: "Copy", action: #selector(UIResponder.copy(_:)))
        ])
    }

    private func editMenu(selecting word: String, suggestedActions: [UIMenuElement]) throws -> UIMenu {
        let range = (textView.attributedText.string as NSString).range(of: word)
        return try XCTUnwrap(coordinator.textView(textView, editMenuForTextIn: range, suggestedActions: suggestedActions))
    }

    private func identifiers(_ elements: [UIMenuElement]) -> [String] {
        elements.map { element in
            (element as? UIAction)?.identifier.rawValue ?? (element as? UIMenu)?.identifier.rawValue ?? ""
        }
    }

    func testCopyAsMarkdownIsSplicedAfterStandardEditAndSelectAllAdded() throws {
        let lookUp = UIMenu(title: "", identifier: .lookup, children: [])

        let menu = try editMenu(selecting: "31%", suggestedActions: [standardEdit, lookUp])

        XCTAssertEqual(identifiers(menu.children), [
            UIMenu.Identifier.standardEdit.rawValue,
            SelectionMenuItems.copyMarkdownIdentifier,
            "com.swmansion.enriched.markdown.selectAll",
            UIMenu.Identifier.lookup.rawValue
        ])
        XCTAssertEqual((menu.children[1] as? UIAction)?.title, "Copy as Markdown")
    }

    func testMenuConfigLabelAndToggleReachTheMenu() throws {
        coordinator.selectionMenuConfig = MarkdownSelectionMenu(copyAsMarkdownLabel: "Copy MD")
        var menu = try editMenu(selecting: "31%", suggestedActions: [standardEdit])
        XCTAssertEqual((menu.children[1] as? UIAction)?.title, "Copy MD")

        coordinator.selectionMenuConfig = MarkdownSelectionMenu(copyAsMarkdown: false)
        menu = try editMenu(selecting: "31%", suggestedActions: [standardEdit])
        XCTAssertFalse(identifiers(menu.children).contains(SelectionMenuItems.copyMarkdownIdentifier))
    }

    func testSelectAllIsNotAddedForAFullSelection() throws {
        let fullRange = NSRange(location: 0, length: textView.attributedText.length)

        let menu = try XCTUnwrap(coordinator.textView(textView, editMenuForTextIn: fullRange, suggestedActions: [standardEdit]))

        XCTAssertFalse(identifiers(menu.children).contains("com.swmansion.enriched.markdown.selectAll"))
        XCTAssertTrue(identifiers(menu.children).contains(SelectionMenuItems.copyMarkdownIdentifier))
    }

    func testSelectAllActionSelectsTheWholeDocument() throws {
        let menu = try editMenu(selecting: "31%", suggestedActions: [standardEdit])
        let selectAll = try XCTUnwrap(menu.children.compactMap { $0 as? UIAction }.first {
            $0.identifier.rawValue == "com.swmansion.enriched.markdown.selectAll"
        })

        selectAll.performWithSender(nil, target: nil)

        XCTAssertEqual(textView.selectedRange, NSRange(location: 0, length: textView.attributedText.length))
    }

    func testWithoutCustomItemsTheSuggestedActionsAreKept() throws {
        coordinator.selectionMenuConfig = MarkdownSelectionMenu(copyAsMarkdown: false, copyImageURL: false)
        let fullRange = NSRange(location: 0, length: textView.attributedText.length)

        let menu = try XCTUnwrap(coordinator.textView(textView, editMenuForTextIn: fullRange, suggestedActions: [standardEdit]))

        XCTAssertEqual(identifiers(menu.children), [UIMenu.Identifier.standardEdit.rawValue])
    }

    func testSourceAndConfigPassThroughTheCoordinator() {
        let source = RenderedSource(markdown: "# Other", options: .commonMark)
        coordinator.source = source
        coordinator.selectionMenuConfig = MarkdownSelectionMenu(copyImageURL: false)

        XCTAssertEqual(coordinator.source, source)
        XCTAssertEqual(coordinator.selectionMenuConfig, MarkdownSelectionMenu(copyImageURL: false))
    }
}
