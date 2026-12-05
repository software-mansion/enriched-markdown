import EnrichedMarkdown
import UIKit

/// A compositional list layout (estimated heights) whose cells pin an
/// `EnrichedMarkdownView` to their margins and nothing else: cells size
/// themselves, including when a large document's background render or a
/// remote image lands later.
final class UIKitCollectionViewController: UIViewController {
    // MARK: - Properties

    private let report: (String) -> Void
    private var documents = UIKitCellDocument.samples()
    private var collectionView: UICollectionView?
    private var dataSource: UICollectionViewDiffableDataSource<Int, Int>?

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

        let layout = UICollectionViewCompositionalLayout.list(
            using: UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        )
        let collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.accessibilityIdentifier = "uikit-collection"
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        self.collectionView = collectionView

        let registration = UICollectionView.CellRegistration<MarkdownListCell, Int> { [weak self] cell, _, id in
            guard let self, let document = documents.first(where: { $0.id == id }) else { return }
            cell.accessibilityIdentifier = "uikit-collection-row-\(id + 1)"
            events.configure(cell.markdownView, for: document)
        }
        let dataSource = UICollectionViewDiffableDataSource<Int, Int>(collectionView: collectionView) {
            collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: id)
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
        snapshot.appendSections([0])
        snapshot.appendItems(documents.map(\.id))
        dataSource.apply(snapshot, animatingDifferences: false)
        self.dataSource = dataSource
    }

    // MARK: - Methods

    private var events: UIKitCellEvents {
        UIKitCellEvents(
            report: { [weak self] in self?.report($0) },
            openLink: { [weak self] in self?.presentLinkAlert(for: $0) },
            storeMarkdown: { [weak self] id, markdown in
                guard let index = self?.documents.firstIndex(where: { $0.id == id }) else { return }
                self?.documents[index].markdown = markdown
            }
        )
    }
}

// MARK: -

private final class MarkdownListCell: UICollectionViewListCell {
    let markdownView = EnrichedMarkdownView.makeCellView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        markdownView.pin(to: contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        // The documented reuse recipe: clear, then configure.
        markdownView.markdown = ""
    }
}
