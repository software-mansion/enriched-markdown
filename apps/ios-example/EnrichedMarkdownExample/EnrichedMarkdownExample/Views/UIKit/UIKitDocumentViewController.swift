import EnrichedMarkdown
import EnrichedMarkdownLaTeX
import EnrichedMarkdownSyntaxHighlighting
import SwiftUI
import UIKit

/// The documents of the SwiftUI Text, Math, Code and Links screens, in one
/// `EnrichedMarkdownView` inside a scroll view. The view sizes itself: the
/// scroll view's content height comes from its constraints alone.
final class UIKitDocumentViewController: UIViewController {
    // MARK: - Types

    private enum Document: Int, CaseIterable {
        case text
        case math
        case code
        case links

        var title: String {
            switch self {
            case .text: return "Text"
            case .math: return "Math"
            case .code: return "Code"
            case .links: return "Links"
            }
        }

        var markdown: String {
            switch self {
            case .text: return Bundle.main.sampleMarkdown
            case .math: return sampleMathMarkdown
            case .code: return sampleCodeMarkdown
            case .links: return sampleLinksMarkdown
            }
        }

        /// The parsing options the matching SwiftUI screen uses.
        var options: MarkdownParsingOptions {
            switch self {
            case .text:
                return MarkdownParsingOptions(superscript: true, subscript: true, highlight: true, admonitions: true)
            case .links:
                return MarkdownParsingOptions(highlight: true)
            case .math, .code:
                return .commonMark
            }
        }

        var theme: MarkdownTheme? {
            switch self {
            case .text: return CustomMarkdownTheme
            case .links: return linksTheme
            case .math, .code: return nil
            }
        }

        /// Scrollable panels have the copy button that `onCodeBlockCopy`
        /// reports; the Code screen offers them behind a toggle.
        var codeBlockLayout: MarkdownCodeBlockLayout {
            self == .code ? .scrollable : .wrapping
        }

        /// The Text and Math screens are always light, as their SwiftUI
        /// counterparts are white: the Text screen's custom theme has colours
        /// for a light background. The view resolves themes against its own
        /// traits, so forcing light on the page keeps text and background
        /// matching in dark mode.
        var interfaceStyle: UIUserInterfaceStyle {
            switch self {
            case .text, .math: return .light
            case .code, .links: return .unspecified
            }
        }
    }

    // MARK: - Properties

    private let report: (String) -> Void
    private let documentControl = UISegmentedControl(items: Document.allCases.map(\.title))
    private let scrollView = UIScrollView()
    private let markdownView = EnrichedMarkdownView()

    // MARK: - Initialisers

    init(report: @escaping (String) -> Void) {
        self.report = report
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        documentControl.selectedSegmentIndex = Document.text.rawValue
        documentControl.accessibilityIdentifier = "uikit-document-control"
        documentControl.addTarget(self, action: #selector(documentChanged), for: .valueChanged)
        documentControl.translatesAutoresizingMaskIntoConstraints = false

        scrollView.alwaysBounceVertical = true
        scrollView.accessibilityIdentifier = "uikit-document-scroll"
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        markdownView.translatesAutoresizingMaskIntoConstraints = false
        markdownView.accessibilityIdentifier = "uikit-document-markdown"
        view.addSubview(documentControl)
        view.addSubview(scrollView)
        scrollView.addSubview(markdownView)

        let content = scrollView.contentLayoutGuide
        NSLayoutConstraint.activate([
            documentControl.topAnchor.constraint(equalTo: view.topAnchor),
            documentControl.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            documentControl.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: documentControl.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            // Pinned to the content guide on every edge, with the content as
            // wide as the scroll view: it scrolls vertically only, and the
            // markdown view's height sets the content height.
            content.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            markdownView.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            markdownView.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            markdownView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            markdownView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
        ])

        configureMarkdownView()
        show(.text)
    }

    // MARK: - Methods

    private func configureMarkdownView() {
        // Highlighting, then LaTeX: the order SwiftUI's
        // `.markdownLaTeX().markdownSyntaxHighlighting()` gives. Order only
        // matters when two plugins handle the same element; these don't.
        markdownView.enableSyntaxHighlighting()
        markdownView.enableLaTeX()
        markdownView.selectionColor = UIColor(Color.selectionPurple)
        markdownView.onLinkPress = { [weak self] url in
            self?.presentLinkAlert(for: url)
        }
        markdownView.onTaskListItemToggle = { [weak self] toggle in
            let state = toggle.isChecked ? "checked" : "unchecked"
            self?.report("Task \(toggle.index) \(state): \(toggle.text)")
        }
        markdownView.onCodeBlockCopy = { [weak self] copy in
            let lines = copy.code.split(separator: "\n", omittingEmptySubsequences: false).count
            self?.report("Copied \(lines) lines of \(copy.language ?? "plain text")")
        }
    }

    @objc private func documentChanged() {
        guard let document = Document(rawValue: documentControl.selectedSegmentIndex) else { return }
        show(document)
    }

    private func show(_ document: Document) {
        view.overrideUserInterfaceStyle = document.interfaceStyle
        markdownView.theme = document.theme
        markdownView.parsingOptions = document.options
        markdownView.codeBlockLayout = document.codeBlockLayout
        markdownView.markdown = document.markdown
        scrollView.setContentOffset(CGPoint(x: 0, y: -scrollView.adjustedContentInset.top), animated: false)
    }
}

// MARK: -

/// The Links screen's default look: indigo chips for `user:` and `channel:`
/// links.
private let linksTheme = MarkdownTheme {
    Paragraph().lineHeight(26)
    InlineImage().size(24)
    EnrichedMarkdown.Link().underline(true)
    mention(matching: "^user:")
    mention(matching: "^channel:")
}

private func mention(matching pattern: String) -> EnrichedMarkdown.Link {
    EnrichedMarkdown.Link(matching: pattern)
        .foregroundStyle(Color.tileIndigo)
        .underline(false)
        .background(Color.tileIndigo.opacity(0.15))
        .border(Color.tileIndigo, width: 1)
        .cornerRadius(4)
}
