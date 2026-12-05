import EnrichedMarkdown
import EnrichedMarkdownLaTeX
import EnrichedMarkdownSyntaxHighlighting
import UIKit

/// One row of the self-sizing list examples. `markdown` is what the row
/// shows: a task toggle stores the view's `renderedMarkdown` here, so the
/// toggle survives the cell being reused for another row.
struct UIKitCellDocument: Hashable {
    let id: Int
    var markdown: String

    /// The sample documents, repeated so the list is long enough to reuse
    /// cells. Each row is numbered, so stale text from another row shows.
    static func samples(rounds: Int = 3) -> [UIKitCellDocument] {
        let bodies = sampleBodies()
        return (0..<rounds * bodies.count).map { index in
            let body = bodies[index % bodies.count]
            return UIKitCellDocument(id: index, markdown: "**Row \(index + 1)** · \(body.title)\n\n\(body.markdown)")
        }
    }

    private static func sampleBodies() -> [(title: String, markdown: String)] {
        let localImage = Bundle.main.imageURI(named: "logo", extension: "png") ?? ""
        return [
            ("one line", "Just one short line."),
            ("tasks", """
            - [ ] Water the seedlings
            - [x] Order mulch
            - [ ] Mark the old oak
            """),
            ("spoilers", """
            The oldest tree is ||Methuselah||, and it is ||over 4,850 years old||. \
            Tap a spoiler to reveal it.
            """),
            ("links", """
            Read the [field guide](https://example.com/forests/guide) or ask \
            [@alice](user://alice) in [#forest-watch](channel://forest-watch).
            """),
            ("large document", largeDocument),
            ("local image", """
            A bundled image:

            ![Logo](\(localImage))
            """),
            ("code", """
            ```swift
            let view = EnrichedMarkdownView()
            view.markdown = "# Hello"
            ```
            """),
            ("remote image", """
            A remote image, loaded after the row is configured:

            ![Mountain lake](https://picsum.photos/id/1018/600/300)
            """),
            ("math", "Euler's identity, $e^{i\\pi} + 1 = 0$, and a display block:\n\n$$\\sum_{n=1}^{\\infty} \\frac{1}{n^2} = \\frac{\\pi^2}{6}$$"),
            ("paragraph", """
            Forests cover about a third of the land on Earth. They hold most of its \
            land-based species, store carbon in wood and soil, and shape the rain that \
            falls downwind of them. A single mature tree can move hundreds of litres of \
            water from the soil to the air on a summer day.
            """),
            ("table", """
            | Tree | Age |
            | --- | --- |
            | Methuselah | 4,850+ |
            | Old Tjikko | 9,550+ |
            """),
        ]
    }

    /// Well over the view's synchronous threshold (384 UTF-8 bytes), so it
    /// renders in the background and its row grows when the render lands.
    private static let largeDocument = """
    ## The forest floor

    Under the canopy, the forest floor is a world of its own. Fallen leaves, \
    needles and branches build a layer of litter that fungi and bacteria break \
    down, returning nutrients to the soil. Earthworms, beetles and millipedes \
    mix it in, and the roots of the trees above take it up again.

    > A handful of forest soil holds more living things than there are people on Earth.

    ### What lives there

    1. **Fungi**, whose threads link the roots of neighbouring trees
    2. *Springtails* and mites, by the million per square metre
    3. Salamanders, which hunt in the damp leaf litter
    4. Seeds waiting for a gap in the canopy

    | Layer | Depth | Main residents |
    | --- | --- | --- |
    | Litter | 0–5 cm | Insects, fungi |
    | Humus | 5–15 cm | Worms, bacteria |
    | Topsoil | 15–40 cm | Roots, moles |

    ```python
    def decay(mass, rate=0.3, years=5):
        for _ in range(years):
            mass *= 1 - rate
        return mass
    ```

    - [ ] Count the beetles under one log
    - [x] Photograph the bracket fungus

    The answer to the riddle is ||mycorrhiza||. Read more on \
    [Wikipedia](https://en.wikipedia.org/wiki/Forest_floor).
    """
}

// MARK: -

/// A cell's markdown view, configured the same way for the table and the
/// collection view.
extension EnrichedMarkdownView {
    static func makeCellView() -> EnrichedMarkdownView {
        let view = EnrichedMarkdownView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.enableSyntaxHighlighting()
        view.enableLaTeX()
        // Scrollable panels have a copy button.
        view.codeBlockLayout = .scrollable
        return view
    }

    /// Pins the view to the cell's content view margins: the only sizing code
    /// the cells have.
    func pin(to contentView: UIView) {
        contentView.addSubview(self)
        let margins = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: margins.topAnchor),
            bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            trailingAnchor.constraint(equalTo: margins.trailingAnchor),
        ])
    }
}

/// Wires a cell's markdown view to its row. The handlers capture the row's
/// id, not an index path, so they stay right while rows move.
@MainActor
struct UIKitCellEvents {
    let report: (String) -> Void
    let openLink: (URL) -> Void
    let storeMarkdown: (Int, String) -> Void

    func configure(_ view: EnrichedMarkdownView, for document: UIKitCellDocument) {
        let row = document.id + 1
        view.onLinkPress = openLink
        view.onTaskListItemToggle = { [weak view] toggle in
            guard let view else { return }
            storeMarkdown(document.id, view.renderedMarkdown)
            report("Row \(row): task \(toggle.index) \(toggle.isChecked ? "checked" : "unchecked")")
        }
        view.onCodeBlockCopy = { copy in
            report("Row \(row): copied \(copy.language ?? "plain") code (\(copy.code.count) characters)")
        }
        // Logging only: the cell resizes without host code.
        view.onContentSizeChange = { size in
            report("Row \(row) resized to \(Int(size.height.rounded())) pt")
        }
        view.markdown = document.markdown
    }
}
