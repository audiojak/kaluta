import AppKit
import SwiftUI

/// The look. A theme is a second set of values for the same tokens; it
/// never adds a token of its own (ADR 0010, design review 2026-12).
/// `standard` is the default and always will be; `paper` is chosen in
/// Settings.
enum Theme: String, CaseIterable, Identifiable, Sendable {
    case standard
    case paper

    static let key = "theme"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "Standard"
        case .paper: "Paper"
        }
    }

    /// The theme in force: what Settings stored, or a snapshot asked for.
    static var current: Theme { CoreClient.theme }

    /// Paper's values. Light and dark are both chosen, and follow the
    /// system's appearance.
    enum Paper {
        static let groundHex = (light: "#fbf8f1", dark: "#1d1b16")
        static let ruleHex = (light: "#e2dccd", dark: "#36332a")
        static let ink = (light: "#23211c", dark: "#efeadc")
        static let second = (light: "#6f6a5e", dark: "#a59f8f")
        static let ground = pair(light: groundHex.light, dark: groundHex.dark)
        static let rule = pair(light: ruleHex.light, dark: ruleHex.dark)
        /// The reading face, for the web view.
        static let serifCSS = "ui-serif, 'New York', Georgia, serif"

        private static func pair(light: String, dark: String) -> NSColor {
            NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return NSColor(hex: isDark ? dark : light) ?? .windowBackgroundColor
            }
        }
    }
}

extension Tone {
    /// What a page sits on. The standard look uses the ground the
    /// reader and Today draw themselves (the text ground): in dark the
    /// window's own ground takes a tint from the desktop picture, and a
    /// page on it showed a seam against them (real-window walk,
    /// oagc-0y3a.12). In light the two are the same white.
    static func groundNS(_ theme: Theme = .current) -> NSColor {
        theme == .paper ? Theme.Paper.ground : .textBackgroundColor
    }

    /// The ground as a fill for SwiftUI.
    static func ground(_ theme: Theme = .current) -> AnyShapeStyle {
        AnyShapeStyle(Color(nsColor: groundNS(theme)))
    }

    /// Every division: a hairline.
    static func ruleNS(_ theme: Theme = .current) -> NSColor {
        theme == .paper ? Theme.Paper.rule : .separatorColor
    }
}

extension View {
    /// Paints the theme's ground behind a page, so the list, an open
    /// conversation, Today and the strip under them are one surface.
    func themeGround(_ theme: Theme) -> some View {
        background(Color(nsColor: Tone.groundNS(theme)).ignoresSafeArea())
    }
}
