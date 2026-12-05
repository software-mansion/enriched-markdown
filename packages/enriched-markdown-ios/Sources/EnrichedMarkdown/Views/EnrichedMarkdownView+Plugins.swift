import UIKit

/// The enabled plugins as values: each plugin's type and settings, in order.
/// Two equal identities render the same document, so a change and its undo
/// within one run loop turn render nothing (while a render runs, they
/// restart it: see `dropRunningRenderIfStale()`).
struct RenderPluginIdentity: Equatable {
    struct Entry: Equatable {
        let type: ObjectIdentifier
        let settings: AnyHashable
    }

    var entries: [Entry]
}

/// The seam the optional modules' `enable…` and `disable…` methods use. A
/// cross-module extension can't add stored properties, so the plugin list
/// and each plugin's settings live on the view.
extension EnrichedMarkdownView {
    /// Enables `plugin`: removes any plugin of its type and appends it. That
    /// is the order the SwiftUI modifiers give, except that a module skips
    /// a call whose settings are unchanged, so the plugin keeps its place
    /// where SwiftUI would move it to the end.
    ///
    /// `settings` says what the plugin renders: equal settings must render
    /// the same. Pass a fresh `UUID()` when they can't be compared (a
    /// closure); a plugin without settings keeps the default.
    ///
    /// `firstMeasureLimitBytes` caps the empty view's first-measurement
    /// sync limit while the plugin is enabled, for plugins that cost more per
    /// byte than tables on a cold cache.
    package func installRenderPlugin(
        _ plugin: any MarkdownRenderPlugin,
        settings: AnyHashable = AnyHashable(0),
        firstMeasureLimitBytes: Int? = nil
    ) {
        let key = ObjectIdentifier(type(of: plugin))
        renderPlugins.removeAll { ObjectIdentifier(type(of: $0)) == key }
        renderPlugins.append(plugin)
        renderPluginSettings[key] = settings
        renderPluginFirstMeasureLimits[key] = firstMeasureLimitBytes
        setNeedsRender()
    }

    /// Disables the plugin of `pluginType`, if one is enabled.
    package func removeRenderPlugin(ofType pluginType: any MarkdownRenderPlugin.Type) {
        guard hasRenderPlugin(ofType: pluginType) else { return }
        let key = ObjectIdentifier(pluginType)
        renderPlugins.removeAll { ObjectIdentifier(type(of: $0)) == key }
        renderPluginSettings[key] = nil
        renderPluginFirstMeasureLimits[key] = nil
        setNeedsRender()
    }

    package func hasRenderPlugin(ofType pluginType: any MarkdownRenderPlugin.Type) -> Bool {
        let key = ObjectIdentifier(pluginType)
        return renderPlugins.contains { ObjectIdentifier(type(of: $0)) == key }
    }

    /// The settings the enabled plugin of `pluginType` was installed with;
    /// nil when it isn't enabled.
    package func renderPluginSettings(for pluginType: any MarkdownRenderPlugin.Type) -> AnyHashable? {
        renderPluginSettings[ObjectIdentifier(pluginType)]
    }

    var renderPluginIdentity: RenderPluginIdentity {
        RenderPluginIdentity(entries: renderPlugins.map { plugin in
            let key = ObjectIdentifier(type(of: plugin))
            return RenderPluginIdentity.Entry(type: key, settings: renderPluginSettings[key] ?? AnyHashable(0))
        })
    }
}
