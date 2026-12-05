import EnrichedMarkdown
import EnrichedMarkdownLaTeX
import EnrichedMarkdownSyntaxHighlighting
import UIKit

/// A table with automatic row heights. Each cell pins an
/// `EnrichedMarkdownView` to its margins and nothing else: rows size
/// themselves, including when a large document's background render lands
/// later.
final class UIKitTableViewController: UITableViewController {
    // MARK: - Properties

    private let report: (String) -> Void
    private let log: (String) -> Void
    private var documents = UIKitCellDocument.samples()

    // MARK: - Initialisers

    init(report: @escaping (String) -> Void, log: @escaping (String) -> Void) {
        self.report = report
        self.log = log
        super.init(style: .plain)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.accessibilityIdentifier = "uikit-table"
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 120
        tableView.register(MarkdownTableCell.self, forCellReuseIdentifier: MarkdownTableCell.reuseIdentifier)
    }

    // MARK: - UITableViewDataSource

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        documents.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: MarkdownTableCell.reuseIdentifier, for: indexPath)
        guard let cell = cell as? MarkdownTableCell else { return cell }
        let document = documents[indexPath.row]
        cell.accessibilityIdentifier = "uikit-table-row-\(document.id + 1)"
        events.configure(cell.markdownView, for: document)
        return cell
    }

    // MARK: - Events

    /// The handlers each cell's view gets, with the row id they belong to.
    private var events: UIKitCellEvents {
        UIKitCellEvents(
            report: { [weak self] in self?.report($0) },
            log: { [weak self] in self?.log($0) },
            openLink: { [weak self] in self?.presentLinkAlert(for: $0) },
            storeMarkdown: { [weak self] id, markdown in
                guard let index = self?.documents.firstIndex(where: { $0.id == id }) else { return }
                self?.documents[index].markdown = markdown
            }
        )
    }
}

// MARK: -

private final class MarkdownTableCell: UITableViewCell {
    static let reuseIdentifier = "MarkdownTableCell"

    let markdownView = EnrichedMarkdownView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        // Highlighting, then LaTeX: the order SwiftUI's
        // `.markdownLaTeX().markdownSyntaxHighlighting()` gives. Order only
        // matters when two plugins handle the same element; these don't.
        markdownView.enableSyntaxHighlighting()
        markdownView.enableLaTeX()
        // Scrollable code panels have a copy button.
        markdownView.codeBlockLayout = .scrollable

        // The only sizing code: pin the view to the content view's margins.
        markdownView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(markdownView)
        let margins = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            markdownView.topAnchor.constraint(equalTo: margins.topAnchor),
            markdownView.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            markdownView.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            markdownView.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        // The documented reuse recipe: clear, then configure. The next row
        // starts clean even when its text is the same.
        markdownView.markdown = ""
    }
}
