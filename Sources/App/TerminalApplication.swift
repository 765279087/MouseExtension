import AppKit

enum TerminalApplication: String, CaseIterable, Identifiable {
    case otty = "io.appmakes.otty"
    case system = "com.apple.Terminal"
    case iTerm = "com.googlecode.iterm2"

    static let preferenceKey = "terminalApplication"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .otty: return "Otty"
        case .system: return "终端（系统自带）"
        case .iTerm: return "iTerm2"
        }
    }

    var applicationURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue)
    }

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .otty
    }
}
