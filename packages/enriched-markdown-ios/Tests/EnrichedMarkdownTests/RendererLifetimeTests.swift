import UIKit
import XCTest
@testable import EnrichedMarkdown

/// A render frees its renderer graph: the factory, its renderers, the
/// config and the plugins it was given.
final class RendererLifetimeTests: XCTestCase {
    private final class Owner {}

    private struct HoldingPlugin: MarkdownRenderPlugin {
        let owner: Owner
    }

    func testRenderReleasesItsPlugins() {
        weak var released: Owner?
        autoreleasepool {
            let owner = Owner()
            released = owner
            let markdown = """
            # Title

            Some **bold**, *italic*, ~~struck~~ and `code` with a [link](https://swmansion.com).

            > A quote with ||a spoiler||.

            - [ ] A task
            1. A list

            | A | B |
            |---|---|
            | **x** | y |

            ```swift
            let x = 1
            ```
            """
            _ = MarkdownRenderer.render(
                markdown,
                config: .baseline(),
                options: .commonMark,
                imageRequestHeaders: [:],
                plugins: [HoldingPlugin(owner: owner)]
            )
        }
        XCTAssertNil(released, "the renderer graph outlived the render")
    }

    /// A node without a renderer of its own goes through the factory's
    /// children-only renderer, which is cached on the side.
    func testNodeWithoutRendererReleasesItsPlugins() {
        weak var released: Owner?
        autoreleasepool {
            let owner = Owner()
            released = owner
            let row = MarkdownASTNode(type: .tableRow, children: [MarkdownASTNode(type: .text, content: "x")])
            let root = MarkdownASTNode(type: .document, children: [row])
            let renderer = AttributedRenderer(config: .baseline(), plugins: [HoldingPlugin(owner: owner)])
            XCTAssertTrue(renderer.renderRoot(root).string.contains("x"))
        }
        XCTAssertNil(released, "the renderer graph outlived the render")
    }

    /// As while text streams in: nothing piles up.
    func testRepeatedRendersReleaseTheirPlugins() {
        var owners: [() -> Owner?] = []
        autoreleasepool {
            for count in 1 ... 50 {
                let owner = Owner()
                owners.append { [weak owner] in owner }
                _ = MarkdownRenderer.render(
                    String(repeating: "- a **b** `c`\n", count: count),
                    config: .baseline(),
                    options: .commonMark,
                    imageRequestHeaders: [:],
                    plugins: [HoldingPlugin(owner: owner)]
                )
            }
        }
        XCTAssertEqual(owners.filter { $0() != nil }.count, 0)
    }
}
