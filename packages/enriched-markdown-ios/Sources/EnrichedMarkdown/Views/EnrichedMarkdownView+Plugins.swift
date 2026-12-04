import UIKit

/// The seam the optional modules' `enable…` and `disable…` methods use. A
/// cross-module extension can't add stored properties, so the plugin list
/// and each plugin's settings live on the view.
extension EnrichedMarkdownView {
    /// Enables `plugin`: removes any plugin of its type and appends it, the
    /// order the SwiftUI modifiers give. `settings` is stored for
    /// `renderPluginSettings(for:)`; pass nil when it can't be compared.
    ///
    /// Always renders: plugins compare by type, so a new plugin of an enabled
    /// type would otherwise look like no change. A module skips the call when
    /// its settings are unchanged.
    package func installRenderPlugin(_ plugin: any MarkdownRenderPlugin, settings: AnyHashable? = nil) {
        let key = ObjectIdentifier(type(of: plugin))
        renderPlugins.removeAll { ObjectIdentifier(type(of: $0)) == key }
        renderPlugins.append(plugin)
        renderPluginSettings[key] = settings
        renderPluginsDidChange()
    }

    /// Disables the plugin of `pluginType`, if one is enabled.
    package func removeRenderPlugin(ofType pluginType: any MarkdownRenderPlugin.Type) {
        guard hasRenderPlugin(ofType: pluginType) else { return }
        let key = ObjectIdentifier(pluginType)
        renderPlugins.removeAll { ObjectIdentifier(type(of: $0)) == key }
        renderPluginSettings[key] = nil
        renderPluginsDidChange()
    }

    package func hasRenderPlugin(ofType pluginType: any MarkdownRenderPlugin.Type) -> Bool {
        let key = ObjectIdentifier(pluginType)
        return renderPlugins.contains { ObjectIdentifier(type(of: $0)) == key }
    }

    /// The settings the enabled plugin of `pluginType` was installed with;
    /// nil when it isn't enabled or its settings can't be compared.
    package func renderPluginSettings(for pluginType: any MarkdownRenderPlugin.Type) -> AnyHashable? {
        renderPluginSettings[ObjectIdentifier(pluginType)]
    }

    private func renderPluginsDidChange() {
        pluginRevision += 1
        setNeedsRender()
    }
}
