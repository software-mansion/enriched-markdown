enum ExampleRoute {
    case home
    case playground
    case text
    case math
    case code
    case links
    case uikit
    case input
    case stream
    case storybook
    case qaFixtures

    var title: String {
        switch self {
        case .home: return "Enriched Markdown Examples"
        case .playground: return "Playground"
        case .text: return "Text"
        case .math: return "Math"
        case .code: return "Code"
        case .links: return "Links"
        case .uikit: return "UIKit"
        case .input: return "Input"
        case .stream: return "Stream"
        case .storybook: return "Storybook"
        case .qaFixtures: return "QA Fixtures"
        }
    }
}
