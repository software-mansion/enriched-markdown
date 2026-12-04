import Foundation

/// Fixed documents for screenshot comparisons between `main` and a branch.
///
/// Temporary: these screens back the QA for the UIKit `EnrichedMarkdownView`
/// stack and are removed once it lands. See `apps/ios-example/QA.md`.
///
/// Each document fits one iPhone screen, uses only bundled images and never
/// changes between runs, so two screenshots of the same fixture differ only
/// when rendering does. Open one directly with the `-QAFixture <rawValue>`
/// launch argument, or from the QA Fixtures home tile.
///
/// Editing a document invalidates every saved baseline of that fixture, so
/// add a new case instead of changing an existing one.
enum QAFixture: String, CaseIterable, Identifiable {
    case prose
    case lists
    case blocks
    case table
    case code
    case math
    case images
    case spoilers
    case themed
    case rtl
    case sizing
    case interactive
    case updates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .prose: return "Prose"
        case .lists: return "Lists and tasks"
        case .blocks: return "Quotes and admonitions"
        case .table: return "Table"
        case .code: return "Code"
        case .math: return "Math"
        case .images: return "Local images"
        case .spoilers: return "Solid spoilers"
        case .themed: return "Custom theme"
        case .rtl: return "Right-to-left text"
        case .sizing: return "Sizing hosts"
        case .interactive: return "Interaction"
        case .updates: return "Content updates"
        }
    }

    /// Fixtures that draw their own screen instead of one static document.
    var isDynamic: Bool {
        switch self {
        case .sizing, .interactive, .updates: return true
        default: return false
        }
    }

    /// The launch argument value, e.g. `-QAFixture prose`.
    static var launchArgument: QAFixture? {
        UserDefaults.standard.string(forKey: "QAFixture").flatMap(QAFixture.init(rawValue:))
    }

    func markdown(in bundle: Bundle = .main) -> String {
        let logo = bundle.imageURI(named: "logo", extension: "png") ?? ""
        let icon = bundle.imageURI(named: "logo_icon", extension: "png") ?? ""
        return source
            .replacingOccurrences(of: "{{logo}}", with: logo)
            .replacingOccurrences(of: "{{icon}}", with: icon)
    }

    private var source: String {
        switch self {
        case .prose: return Self.proseSource
        case .lists: return Self.listsSource
        case .blocks: return Self.blocksSource
        case .table: return Self.tableSource
        case .code: return Self.codeSource
        case .math: return Self.mathSource
        case .images: return Self.imagesSource
        case .spoilers: return Self.spoilersSource
        case .themed: return Self.proseSource
        case .rtl: return Self.rtlSource
        case .sizing: return QASizingFixture.sample
        case .interactive: return Self.interactiveSource
        case .updates: return QAUpdateStep.documentA
        }
    }

    // MARK: - Documents

    private static let proseSource = #"""
    # Heading one
    ## Heading two
    ### Heading three

    A paragraph with **bold**, *italic*, ***both***, ~~strikethrough~~, `inline code`, ==highlight==, x^2^ and H~2~O. It wraps onto several lines so line height and paragraph spacing show up in the diff.

    A [link](https://swmansion.com) and an autolink https://example.com sit in the middle of a sentence that keeps going after them.

    ---

    #### Heading four
    ##### Heading five
    ###### Heading six

    The last paragraph ends the document without a trailing blank line.
    """#

    private static let listsSource = #"""
    ## Unordered

    - First item
    - Second item with **bold** text that wraps onto a second line to show the hanging indent
      - Nested item
        - Deeper item
    - Third item

    ## Ordered

    1. One
    2. Two

    Starting at nine:

    9. Nine
    10. Ten, a wider marker
    11. Eleven

    ## Tasks

    - [x] Done task
    - [ ] Open task
      - [x] Nested done task
    - [ ] Task with a [link](https://swmansion.com)
    """#

    private static let blocksSource = #"""
    > A blockquote with *italic* text that runs long enough to wrap onto a second line.
    >
    > > A nested blockquote.

    > [!NOTE]
    > Useful information.

    > [!TIP]
    > A helpful suggestion.

    > [!IMPORTANT]
    > Key information.

    > [!WARNING]
    > Needs attention.

    > [!CAUTION]
    > Possible negative outcome.
    """#

    private static let tableSource = #"""
    ## Table

    | Left | Center | Right |
    |:-----|:------:|------:|
    | `code` | **bold** | 1 |
    | A longer cell that wraps | *italic* | 22 |
    | [link](https://swmansion.com) | ~~struck~~ | 333 |

    ## Wide table

    | Column one | Column two | Column three | Column four | Column five | Column six |
    |---|---|---|---|---|---|
    | a | b | c | d | e | f |
    | g | h | i | j | k | l |

    Text after the tables.
    """#

    private static let codeSource = #"""
    ## Highlighted

    ```python
    class User:
        age: int = 0  # a comment

        def greet(self, name: str) -> str:
            return f"Hello, {name}!"
    ```

    ## Plain

    ```
    no language here
    ```

    ## Long line

    ```json
    {"name": "enriched-markdown", "private": true, "tags": ["markdown", "ios", "swiftui", "uikit"]}
    ```
    """#

    private static let mathSource = #"""
    ## Inline

    The roots of $ax^2 + bx + c = 0$ are $x = \frac{-b \pm \sqrt{b^2-4ac}}{2a}$.

    ## Display

    $$\int_{-\infty}^{\infty} e^{-x^2}\,dx = \sqrt{\pi}$$

    $$\sum_{n=1}^{\infty} \frac{1}{n^2} = \frac{\pi^2}{6}$$

    ## In other blocks

    > A quote with $E = mc^2$.

    - A list item with $a^2 + b^2 = c^2$

    ## Fallback

    Broken source stays as text: $\frac{1}{$
    """#

    private static let imagesSource = #"""
    ## Block image

    ![Logo]({{logo}})

    ## Inline images

    Text with an inline image ![icon]({{icon}}) in the middle of a sentence, and another ![icon]({{icon}}) near the end.

    ## Missing image

    ![Missing](file:///does-not-exist.png)

    Text after the images.
    """#

    private static let spoilersSource = #"""
    ## Spoilers

    The answer is ||forty-two||, and the ending is ||a surprise that wraps onto the next line of the paragraph||.

    - A list item with a ||hidden|| word

    > A quote with a ||hidden|| word

    | Cell | Value |
    |---|---|
    | Secret | ||hidden|| |
    """#

    private static let rtlSource = #"""
    # כותרת ראשית

    פסקה עם **מודגש**, *נטוי* ו־`קוד`, וגם [קישור](https://swmansion.com) באמצע המשפט.

    - פריט ראשון
    - פריט שני
      - פריט מקונן

    1. אחד
    2. שתיים

    - [x] משימה שבוצעה
    - [ ] משימה פתוחה

    > ציטוט בעברית שנמשך מספיק כדי לעבור לשורה השנייה של הפסקה.

    مرحبا بالعالم، هذه فقرة باللغة العربية مع **نص غامق**.

    An English paragraph with עברית in the middle of it.

    ```python
    print("code stays left-to-right")
    ```
    """#

    private static let interactiveSource = #"""
    ## Links

    Tap [first link](https://example.com/first) or [second link](https://example.com/second).

    ## Tasks

    - [ ] Task one
    - [x] Task two

    ## Spoiler

    Tap to reveal: ||hidden text||.

    ## Code

    ```python
    print("copy me")
    print("a long line that is wider than the screen, so the code block scrolls sideways")
    ```

    ## Table

    | Name | Value |
    |---|---|
    | Spoiler | ||cell secret|| |
    | Link | [cell link](https://example.com/cell) |
    """#
}
