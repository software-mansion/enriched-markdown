import Foundation

/// Decides where a link tap or long-press goes: the legacy press handler,
/// the long-press handler, or `openURL`.
final class MarkdownLinkRouter {
    /// Where a tap goes when no legacy `onLinkPress` handler is installed.
    /// nil leaves the tap to the system.
    var openURL: ((URL) -> Void)?
    var onLinkPress: ((URL) -> Void)?
    var onLinkLongPress: ((URL) -> Void)?

    /// The handler a tap goes to, if any.
    var tapHandler: ((URL) -> Void)? {
        onLinkPress ?? openURL
    }

    /// Routes a link tap to the legacy press handler, else to `openURL`;
    /// returns true when either consumed it.
    func handleLinkPress(_ url: URL) -> Bool {
        guard let handler = tapHandler else { return false }
        handler(url)
        return true
    }

    /// Routes a link long-press; returns true when a handler consumed it.
    /// Without a long-press handler, a legacy press handler consumes
    /// every link interaction (pre-existing behavior: suppresses the
    /// system menu/preview and fires the press). `openURL` alone leaves
    /// the long-press to the system menu.
    func handleLinkLongPress(_ url: URL) -> Bool {
        if let onLinkLongPress {
            onLinkLongPress(url)
            return true
        }
        guard let onLinkPress else { return false }
        onLinkPress(url)
        return true
    }
}
