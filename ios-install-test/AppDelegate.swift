import EnrichedMarkdown
import EnrichedMarkdownLaTeX
import EnrichedMarkdownSyntaxHighlighting
import SwiftUI
import UIKit

// A new UIKit app that installs enriched-markdown-ios and uses
// EnrichedMarkdownView the way the UIKit guide shows: Auto Layout in a scroll
// view, self-sizing table cells, and manual frames.

let appTheme = MarkdownTheme {
    Paragraph().lineHeight(24).marginBottom(12)
    Link().foregroundStyle(.tint)
}

let article = """
# UIKit install test

This is **enriched** markdown in an `EnrichedMarkdownView`, with a [link](https://swmansion.com).

- [x] Installed with Swift Package Manager
- [ ] Toggle me

> [!TIP]
> Admonitions, tables, math and code all render.

| Feature | Status |
|---|:---:|
| Tables | ✓ |
| Math | $e^{i\\pi} + 1 = 0$ |

Reveal ||the spoiler|| by tapping it.

```swift
let view = EnrichedMarkdownView(markdown: "# Hello")
view.enableLaTeX()
```

$$\\int_0^1 x^2\\,dx = \\frac{1}{3}$$
"""

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let tabs = UITabBarController()
        func tab(_ root: UIViewController, _ title: String, _ image: String) -> UIViewController {
            let navigation = UINavigationController(rootViewController: root)
            navigation.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: image), tag: 0)
            return navigation
        }
        tabs.viewControllers = [
            tab(ArticleViewController(), "Article", "doc.text"),
            tab(FeedViewController(), "Feed", "list.bullet"),
            tab(ManualFrameViewController(), "Manual", "ruler"),
        ]
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-Tab"), index + 1 < arguments.count, let tab = Int(arguments[index + 1]) {
            tabs.selectedIndex = tab
        }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = tabs
        window.makeKeyAndVisible()
        self.window = window
    }
}

// MARK: - Auto Layout in a scroll view

final class ArticleViewController: UIViewController {
    private let markdownView = EnrichedMarkdownView()
    private let eventLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Article"
        view.backgroundColor = .systemBackground

        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        markdownView.translatesAutoresizingMaskIntoConstraints = false
        eventLabel.translatesAutoresizingMaskIntoConstraints = false
        eventLabel.font = .preferredFont(forTextStyle: .footnote)
        eventLabel.textColor = .secondaryLabel
        eventLabel.text = "Last event: none"
        eventLabel.accessibilityIdentifier = "last-event"
        view.addSubview(scrollView)
        scrollView.addSubview(markdownView)
        scrollView.addSubview(eventLabel)
        let content = scrollView.contentLayoutGuide
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            markdownView.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            markdownView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            markdownView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            eventLabel.topAnchor.constraint(equalTo: markdownView.bottomAnchor, constant: 8),
            eventLabel.leadingAnchor.constraint(equalTo: markdownView.leadingAnchor),
            eventLabel.trailingAnchor.constraint(equalTo: markdownView.trailingAnchor),
            eventLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])

        markdownView.theme = appTheme
        markdownView.parsingOptions = MarkdownParsingOptions(admonitions: true)
        markdownView.spoilerOverlay = SolidSpoilerOverlayProvider()
        markdownView.isSelectable = true
        markdownView.enableLaTeX()
        markdownView.enableSyntaxHighlighting()
        markdownView.onLinkPress = { [weak self] url in self?.eventLabel.text = "Last event: opened \(url.absoluteString)" }
        markdownView.onTaskListItemToggle = { [weak self] toggle in
            self?.eventLabel.text = "Last event: task \(toggle.index) → \(toggle.isChecked)"
        }
        markdownView.onCodeBlockCopy = { [weak self] copy in
            self?.eventLabel.text = "Last event: copied \(copy.code.count) characters"
        }
        markdownView.markdown = article
    }
}

// MARK: - Self-sizing table cells

final class MarkdownCell: UITableViewCell {
    let markdownView = EnrichedMarkdownView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        markdownView.translatesAutoresizingMaskIntoConstraints = false
        markdownView.theme = appTheme
        contentView.addSubview(markdownView)
        NSLayoutConstraint.activate([
            markdownView.topAnchor.constraint(equalTo: contentView.layoutMarginsGuide.topAnchor),
            markdownView.bottomAnchor.constraint(equalTo: contentView.layoutMarginsGuide.bottomAnchor),
            markdownView.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            markdownView.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

final class FeedViewController: UITableViewController {
    private let rows: [String] = (1...40).map { index in
        switch index % 4 {
        case 0: return "**Post \(index)** with a task list:\n\n- [x] done\n- [ ] to do"
        case 1: return "**Post \(index)**: a short line with a [link](https://swmansion.com)."
        case 2: return "**Post \(index)** quotes someone:\n\n> A longer quote that wraps onto a second line on a phone screen, and maybe a third."
        default: return "**Post \(index)** with `code` and ~~strikethrough~~, long enough to wrap onto two lines."
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Feed"
        tableView.register(MarkdownCell.self, forCellReuseIdentifier: "cell")
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath) as! MarkdownCell
        cell.markdownView.markdown = rows[indexPath.row]
        return cell
    }
}

// MARK: - Manual frames

final class ManualFrameViewController: UIViewController {
    private let markdownView = EnrichedMarkdownView()
    private let heightLabel = UILabel()
    private var step = 0
    private let documents = [
        "# Manual frames\n\nThis view is laid out with `sizeThatFits(_:)` and `onContentSizeChange`. Tap **Next** for a longer document, rendered in the background.",
        (1...40).map { "Paragraph \($0) of a long document, rendered off the main thread, with **bold** text." }.joined(separator: "\n\n"),
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Manual"
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Next", style: .plain, target: self, action: #selector(showNext))
        heightLabel.font = .preferredFont(forTextStyle: .footnote)
        heightLabel.textColor = .secondaryLabel
        heightLabel.accessibilityIdentifier = "height"
        markdownView.layer.borderColor = UIColor.systemOrange.cgColor
        markdownView.layer.borderWidth = 1
        markdownView.theme = appTheme
        view.addSubview(markdownView)
        view.addSubview(heightLabel)
        markdownView.onContentSizeChange = { [weak self] _ in self?.view.setNeedsLayout() }
        markdownView.markdown = documents[0]
    }

    @objc private func showNext() {
        step += 1
        markdownView.markdown = documents[step % documents.count]
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let top = view.safeAreaInsets.top + 16
        let width = view.bounds.width - 32
        let size = markdownView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let height = min(size.height, view.bounds.height - top - view.safeAreaInsets.bottom - 48)
        markdownView.frame = CGRect(x: 16, y: top, width: width, height: height)
        heightLabel.text = "Measured height: \(Int(size.height)) pt"
        heightLabel.frame = CGRect(x: 16, y: markdownView.frame.maxY + 8, width: width, height: 20)
    }
}
