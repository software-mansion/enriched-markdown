import SwiftUI
import UIKit

/// The UIKit examples, hosted in the SwiftUI navigation stack.
struct UIKitScreen: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIKitExamplesViewController {
        UIKitExamplesViewController()
    }

    func updateUIViewController(_ viewController: UIKitExamplesViewController, context: Context) {}
}

/// Switches between the UIKit pages: the example documents in one
/// `EnrichedMarkdownView`, and self-sizing table and collection view cells.
/// The last event any page reports (a task toggle, a code copy, a cell
/// resize) shows under the switcher.
final class UIKitExamplesViewController: UIViewController {
    // MARK: - Types

    private enum Page: Int, CaseIterable {
        case documents
        case table
        case collection

        var title: String {
            switch self {
            case .documents: return "Documents"
            case .table: return "Table"
            case .collection: return "Collection"
            }
        }
    }

    // MARK: - Properties

    private let pageControl = UISegmentedControl(items: Page.allCases.map(\.title))
    private let eventLabel = UILabel()
    private let contentContainer = UIView()
    private var pages: [Page: UIViewController] = [:]
    private var currentPage: UIViewController?

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.accessibilityIdentifier = "uikit-screen"

        pageControl.selectedSegmentIndex = Page.documents.rawValue
        pageControl.accessibilityIdentifier = "uikit-page-control"
        pageControl.addTarget(self, action: #selector(pageChanged), for: .valueChanged)

        eventLabel.font = .preferredFont(forTextStyle: .footnote)
        eventLabel.adjustsFontForContentSizeCategory = true
        eventLabel.textColor = .secondaryLabel
        eventLabel.numberOfLines = 0
        eventLabel.text = "Events show here."
        eventLabel.accessibilityIdentifier = "uikit-event-log"

        let header = UIStackView(arrangedSubviews: [pageControl, eventLabel])
        header.axis = .vertical
        header.spacing = 8
        header.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)
        view.addSubview(contentContainer)

        let margins = view.layoutMarginsGuide
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            header.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            contentContainer.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            contentContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        show(.documents)
    }

    // MARK: - Methods

    @objc private func pageChanged() {
        guard let page = Page(rawValue: pageControl.selectedSegmentIndex) else { return }
        show(page)
    }

    private func show(_ page: Page) {
        let next = pages[page] ?? makePage(page)
        pages[page] = next
        guard next !== currentPage else { return }

        if let currentPage {
            currentPage.willMove(toParent: nil)
            currentPage.view.removeFromSuperview()
            currentPage.removeFromParent()
        }
        addChild(next)
        next.view.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(next.view)
        NSLayoutConstraint.activate([
            next.view.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            next.view.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            next.view.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            next.view.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
        ])
        next.didMove(toParent: self)
        currentPage = next
    }

    private func makePage(_ page: Page) -> UIViewController {
        // A user action is announced, so VoiceOver users hear what a tap
        // did; a size change is only shown.
        let report: (String) -> Void = { [weak self] event in
            self?.eventLabel.text = event
            UIAccessibility.post(notification: .announcement, argument: event)
        }
        let log: (String) -> Void = { [weak self] event in
            self?.eventLabel.text = event
        }
        switch page {
        case .documents: return UIKitDocumentViewController(report: report)
        case .table: return UIKitTableViewController(report: report, log: log)
        case .collection: return UIKitCollectionViewController(report: report, log: log)
        }
    }
}

// MARK: -

extension UIViewController {
    /// The alert the SwiftUI Text screen shows for a link tap.
    func presentLinkAlert(for url: URL) {
        let alert = UIAlertController(
            title: "Link Pressed!",
            message: "You tapped on: \(url.absoluteString)",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Open in Browser", style: .default) { _ in
            UIApplication.shared.open(url)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }
}
