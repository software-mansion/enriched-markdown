import SwiftUI

@main
struct EnrichedMarkdownExampleApp: App {
    init() {
        ExampleFontRegistrar.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            if let fixture = QAFixture.launchArgument {
                QAFixtureScreen(fixture: fixture, isStandalone: true)
                    .statusBarHidden()
                    .persistentSystemOverlays(.hidden)
            } else {
                AppShell()
            }
        }
    }
}
