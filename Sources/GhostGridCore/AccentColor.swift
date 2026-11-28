import Foundation

/// The accent color: ghostgrid's highlight for the focused pane (its outline,
/// header and menu keys), drop targets and landing flashes. Settings >
/// Accent color picks one of these, from the palettes terminals are themed
/// with; the default is the Catppuccin Mocha blue ghostgrid always had.
///
/// The Windows app offers the same list under the same ids
/// (windows/src/core/accent.ts, checked against this file by its tests), so
/// keep the `AccentColor("id", "Name", .family, 0xRRGGBB)` form when editing.
public struct AccentColor: Equatable, Hashable, Sendable, Identifiable {
    /// The palette a color comes from, in the order Settings shows them.
    public enum Family: String, CaseIterable, Sendable {
        case catppuccin = "catppuccin"
        case nord = "nord"
        case dracula = "dracula"
        case gruvbox = "gruvbox"
        case solarized = "solarized"
        case tokyoNight = "tokyo-night"
        case rosePine = "rose-pine"

        public var title: String {
            switch self {
            case .catppuccin: "Catppuccin"
            case .nord: "Nord"
            case .dracula: "Dracula"
            case .gruvbox: "Gruvbox"
            case .solarized: "Solarized"
            case .tokyoNight: "Tokyo Night"
            case .rosePine: "Rose Pine"
            }
        }
    }

    /// "family-name", stored in the defaults.
    public let id: String
    public let name: String
    public let family: Family
    /// 0xRRGGBB.
    public let rgb: UInt32

    init(_ id: String, _ name: String, _ family: Family, _ rgb: UInt32) {
        self.id = id
        self.name = name
        self.family = family
        self.rgb = rgb
    }

    /// Every accent, grouped by family. Each reaches at least 3:1 contrast
    /// (WCAG's minimum for UI parts) against a dark or a light terminal
    /// background, so outlines and labels stay visible.
    public static let all: [AccentColor] = [
        AccentColor("catppuccin-rosewater", "Rosewater", .catppuccin, 0xF5E0DC),
        AccentColor("catppuccin-flamingo", "Flamingo", .catppuccin, 0xF2CDCD),
        AccentColor("catppuccin-pink", "Pink", .catppuccin, 0xF5C2E7),
        AccentColor("catppuccin-mauve", "Mauve", .catppuccin, 0xCBA6F7),
        AccentColor("catppuccin-red", "Red", .catppuccin, 0xF38BA8),
        AccentColor("catppuccin-maroon", "Maroon", .catppuccin, 0xEBA0AC),
        AccentColor("catppuccin-peach", "Peach", .catppuccin, 0xFAB387),
        AccentColor("catppuccin-yellow", "Yellow", .catppuccin, 0xF9E2AF),
        AccentColor("catppuccin-green", "Green", .catppuccin, 0xA6E3A1),
        AccentColor("catppuccin-teal", "Teal", .catppuccin, 0x94E2D5),
        AccentColor("catppuccin-sky", "Sky", .catppuccin, 0x89DCEB),
        AccentColor("catppuccin-sapphire", "Sapphire", .catppuccin, 0x74C7EC),
        AccentColor("catppuccin-blue", "Blue", .catppuccin, 0x89B4FA),
        AccentColor("catppuccin-lavender", "Lavender", .catppuccin, 0xB4BEFE),
        AccentColor("nord-frost-green", "Frost Green", .nord, 0x8FBCBB),
        AccentColor("nord-frost-cyan", "Frost Cyan", .nord, 0x88C0D0),
        AccentColor("nord-frost-blue", "Frost Blue", .nord, 0x81A1C1),
        AccentColor("nord-frost-deep", "Frost Deep Blue", .nord, 0x5E81AC),
        AccentColor("nord-red", "Aurora Red", .nord, 0xBF616A),
        AccentColor("nord-orange", "Aurora Orange", .nord, 0xD08770),
        AccentColor("nord-yellow", "Aurora Yellow", .nord, 0xEBCB8B),
        AccentColor("nord-green", "Aurora Green", .nord, 0xA3BE8C),
        AccentColor("nord-purple", "Aurora Purple", .nord, 0xB48EAD),
        AccentColor("dracula-cyan", "Cyan", .dracula, 0x8BE9FD),
        AccentColor("dracula-green", "Green", .dracula, 0x50FA7B),
        AccentColor("dracula-orange", "Orange", .dracula, 0xFFB86C),
        AccentColor("dracula-pink", "Pink", .dracula, 0xFF79C6),
        AccentColor("dracula-purple", "Purple", .dracula, 0xBD93F9),
        AccentColor("dracula-red", "Red", .dracula, 0xFF5555),
        AccentColor("dracula-yellow", "Yellow", .dracula, 0xF1FA8C),
        AccentColor("gruvbox-red", "Red", .gruvbox, 0xFB4934),
        AccentColor("gruvbox-green", "Green", .gruvbox, 0xB8BB26),
        AccentColor("gruvbox-yellow", "Yellow", .gruvbox, 0xFABD2F),
        AccentColor("gruvbox-blue", "Blue", .gruvbox, 0x83A598),
        AccentColor("gruvbox-purple", "Purple", .gruvbox, 0xD3869B),
        AccentColor("gruvbox-aqua", "Aqua", .gruvbox, 0x8EC07C),
        AccentColor("gruvbox-orange", "Orange", .gruvbox, 0xFE8019),
        AccentColor("solarized-yellow", "Yellow", .solarized, 0xB58900),
        AccentColor("solarized-orange", "Orange", .solarized, 0xCB4B16),
        AccentColor("solarized-red", "Red", .solarized, 0xDC322F),
        AccentColor("solarized-magenta", "Magenta", .solarized, 0xD33682),
        AccentColor("solarized-violet", "Violet", .solarized, 0x6C71C4),
        AccentColor("solarized-blue", "Blue", .solarized, 0x268BD2),
        AccentColor("solarized-cyan", "Cyan", .solarized, 0x2AA198),
        AccentColor("solarized-green", "Green", .solarized, 0x859900),
        AccentColor("tokyo-night-blue", "Blue", .tokyoNight, 0x7AA2F7),
        AccentColor("tokyo-night-cyan", "Cyan", .tokyoNight, 0x7DCFFF),
        AccentColor("tokyo-night-purple", "Purple", .tokyoNight, 0xBB9AF7),
        AccentColor("tokyo-night-green", "Green", .tokyoNight, 0x9ECE6A),
        AccentColor("tokyo-night-orange", "Orange", .tokyoNight, 0xFF9E64),
        AccentColor("tokyo-night-red", "Red", .tokyoNight, 0xF7768E),
        AccentColor("rose-pine-love", "Love", .rosePine, 0xEB6F92),
        AccentColor("rose-pine-gold", "Gold", .rosePine, 0xF6C177),
        AccentColor("rose-pine-rose", "Rose", .rosePine, 0xEBBCBA),
        AccentColor("rose-pine-pine", "Pine", .rosePine, 0x31748F),
        AccentColor("rose-pine-foam", "Foam", .rosePine, 0x9CCFD8),
        AccentColor("rose-pine-iris", "Iris", .rosePine, 0xC4A7E7),
    ]

    /// Catppuccin Mocha blue.
    public static let standard = all.first { $0.id == "catppuccin-blue" }!

    /// The stored id's color, or the default for none or an unknown id (one
    /// saved by a newer version, say).
    public init(stored: String?) {
        self = stored.flatMap { id in Self.all.first { $0.id == id } } ?? Self.standard
    }

    /// "#RRGGBB".
    public var hex: String {
        let digits = String(rgb, radix: 16, uppercase: true)
        return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
    }

    /// sRGB components, 0...1.
    public var components: (red: Double, green: Double, blue: Double) {
        (Double((rgb >> 16) & 0xFF) / 255, Double((rgb >> 8) & 0xFF) / 255, Double(rgb & 0xFF) / 255)
    }

    /// WCAG contrast ratio between two 0xRRGGBB colors (1...21).
    public static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (high, low) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
        return (high + 0.05) / (low + 0.05)
    }

    static func luminance(_ rgb: UInt32) -> Double {
        func channel(_ value: UInt32) -> Double {
            let c = Double(value & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(rgb >> 16) + 0.7152 * channel(rgb >> 8) + 0.0722 * channel(rgb)
    }
}
