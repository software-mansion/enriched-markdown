import EnrichedMarkdown
import SwiftUI

// MARK: - Interaction

/// Links, tasks, a spoiler, a scrollable code block (with its copy button)
/// and a table, with a log line under
/// them that names the last event. An e2e test taps each element and reads
/// `qa-event-log`, so the same steps prove the same behaviour on `main` and
/// on a branch.
struct QAInteractiveFixture: View {
    @State private var lastEvent = "none"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            QAMarkdown(markdown: QAFixture.interactive.markdown())
                .markdownCodeBlockLayout(.scrollable)
                .environment(\.openURL, OpenURLAction { url in
                    lastEvent = "link \(url.absoluteString)"
                    return .handled
                })
                .onMarkdownLinkLongPress { url in
                    lastEvent = "long press \(url.absoluteString)"
                }
                .onTaskListItemToggle { toggle in
                    lastEvent = "task \(toggle.index) \(toggle.isChecked ? "checked" : "unchecked")"
                }
                .onCodeBlockCopy { copy in
                    lastEvent = "copy \(copy.language ?? "plain")"
                }

            Text("Last event: \(lastEvent)")
                .font(.system(size: 15, design: .monospaced))
                .accessibilityIdentifier("qa-event-log")
        }
    }
}

// MARK: - Content updates

/// A fixed sequence of `markdown` values. Each step covers one content rule:
/// a new document, the same text again, blank and whitespace-only text, and
/// a document large enough to render off the main thread.
struct QAUpdateStep {
    let name: String
    let markdown: String

    static let documentA = #"""
    # Document A

    A paragraph and a task list.

    - [ ] First task
    - [ ] Second task

    Reveal this: ||spoiler A||.
    """#

    static let documentB = #"""
    # Document B

    A different document with a table.

    | Key | Value |
    |---|---|
    | one | 1 |
    | two | 2 |
    """#

    /// About 60 KB of markdown, generated the same way on every run.
    static let largeDocument: String = (1...120).map { index in
        """
        ## Section \(index)

        Paragraph \(index) with **bold**, *italic* and `code`, long enough to wrap onto a second line on a phone screen.

        - Item \(index).1
        - Item \(index).2

        | Column | Value |
        |---|---|
        | row | \(index) |

        """
    }.joined(separator: "\n")

    static let all: [QAUpdateStep] = [
        QAUpdateStep(name: "document A", markdown: documentA),
        QAUpdateStep(name: "document A again", markdown: documentA),
        QAUpdateStep(name: "document B", markdown: documentB),
        QAUpdateStep(name: "blank", markdown: ""),
        QAUpdateStep(name: "whitespace", markdown: "  \n\t \n"),
        QAUpdateStep(name: "large document", markdown: largeDocument),
        QAUpdateStep(name: "document A after large", markdown: documentA),
    ]
}

struct QAUpdatesFixture: View {
    @State private var stepIndex = 0

    private var step: QAUpdateStep { QAUpdateStep.all[stepIndex] }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Step \(stepIndex + 1)/\(QAUpdateStep.all.count): \(step.name)")
                    .font(.system(size: 15, design: .monospaced))
                    .accessibilityIdentifier("qa-update-step")
                Spacer()
                Button("Next") {
                    stepIndex = (stepIndex + 1) % QAUpdateStep.all.count
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("qa-update-next")
            }

            QAMarkdown(markdown: step.markdown)
                .border(Color.gray.opacity(0.4))
                .accessibilityIdentifier("qa-update-markdown")

            Text("End of content")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("qa-update-end")
        }
    }
}
