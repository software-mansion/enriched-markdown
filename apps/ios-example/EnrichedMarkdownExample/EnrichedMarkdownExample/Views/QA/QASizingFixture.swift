import SwiftUI

// MARK: - Sizing

/// The same short document in hosts that size it differently. The borders
/// show the size each host gives the view, so a sizing change shows up in a
/// screenshot diff even when the text itself does not move.
struct QASizingFixture: View {
    static let sample = "Some **markdown** that wraps when the host is narrow, with a [link](https://swmansion.com)."

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            host("Full width") {
                QAMarkdown(markdown: Self.sample)
            }
            host("Fixed width 200") {
                QAMarkdown(markdown: Self.sample)
                    .frame(width: 200, alignment: .leading)
            }
            host("Next to an icon") {
                HStack(alignment: .top) {
                    Image(systemName: "star.fill")
                    QAMarkdown(markdown: Self.sample)
                }
            }
            host("Two side by side") {
                HStack(alignment: .top) {
                    QAMarkdown(markdown: "Left **column**.")
                    QAMarkdown(markdown: "Right column with more text that wraps.")
                }
            }
            host("Fixed size, vertical") {
                QAMarkdown(markdown: Self.sample)
                    .fixedSize(horizontal: false, vertical: true)
            }
            host("Empty markdown") {
                QAMarkdown(markdown: "")
            }
        }
    }

    private func host(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
                .border(Color.red.opacity(0.6))
        }
    }
}
