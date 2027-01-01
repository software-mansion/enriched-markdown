import EnrichedMarkdown
import EnrichedMarkdownLaTeX
import EnrichedMarkdownSyntaxHighlighting
import SwiftUI

/// Settings a screenshot run varies, read once from launch arguments:
///
/// - `-QAAppearance light|dark`: forces the color scheme (default: system).
/// - `-QAPlugins on|off`: LaTeX and syntax highlighting (default: on).
/// - `-QAWritingDirection firstStrong|natural|ltr|rtl` (default: firstStrong).
/// - `-QARenderer swiftui|uikit`: which public entry point renders the
///   fixture (default: swiftui). The UIKit view has no LaTeX or syntax
///   highlighting yet, so compare it with `-QAPlugins off`.
///
/// Dynamic Type and the interface direction come from the system launch
/// arguments instead (`-UIPreferredContentSizeCategoryName …`,
/// `-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES`), so
/// they reach UIKit traits exactly as a user's settings would.
struct QAOptions {
    var colorScheme: ColorScheme?
    var pluginsEnabled: Bool
    var writingDirection: MarkdownWritingDirection
    var renderer: QARenderer

    static let launchArguments = QAOptions(defaults: .standard)

    init(defaults: UserDefaults) {
        switch defaults.string(forKey: "QAAppearance") {
        case "dark": colorScheme = .dark
        case "light": colorScheme = .light
        default: colorScheme = nil
        }
        pluginsEnabled = defaults.string(forKey: "QAPlugins") != "off"
        switch defaults.string(forKey: "QAWritingDirection") {
        case "natural": writingDirection = .natural
        case "ltr": writingDirection = .leftToRight
        case "rtl": writingDirection = .rightToLeft
        default: writingDirection = .firstStrong
        }
        renderer = defaults.string(forKey: "QARenderer").flatMap(QARenderer.init(rawValue:)) ?? .swiftUI
    }
}

/// The public entry point a fixture renders through, so every fixture can be
/// compared between the two APIs with the same documents and settings.
enum QARenderer: String {
    case swiftUI = "swiftui"
    case uikit
}

private let allParsingOptions = MarkdownParsingOptions(
    superscript: true,
    subscript: true,
    highlight: true,
    admonitions: true
)

private let noOverrides = MarkdownTheme {}

/// One markdown document rendered with the fixture settings. Every QA screen
/// goes through this view, so a new renderer only has to be added here.
struct QAMarkdown: View {
    let markdown: String
    var theme: MarkdownTheme = noOverrides
    var options: QAOptions = .launchArguments

    var body: some View {
        switch options.renderer {
        case .swiftUI:
            swiftUIText
        case .uikit:
            QAUIKitMarkdown(
                markdown: markdown,
                theme: theme,
                options: allParsingOptions,
                writingDirection: options.writingDirection
            )
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var swiftUIText: some View {
        let text = EnrichedMarkdownText(markdown, options: allParsingOptions)
            .markdownTheme(theme)
            .markdownSpoilerOverlay(.solid)
            .markdownWritingDirection(options.writingDirection)
        if options.pluginsEnabled {
            text
                .markdownLaTeX()
                .markdownSyntaxHighlighting()
        } else {
            text
                .markdownSyntaxHighlighting(false)
        }
    }
}
