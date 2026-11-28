import Testing
@testable import GhostGridCore

/// The accent color (Settings > Accent color): one of about fifty colors
/// from terminal palettes, the default being the blue ghostgrid always had.
struct AccentColorTests {
    @Test func offersAboutFiftyColors() {
        #expect((50...60).contains(AccentColor.all.count))
    }

    @Test func theDefaultIsCatppuccinBlue() {
        #expect(AccentColor.standard.id == "catppuccin-blue")
        #expect(AccentColor.standard.rgb == 0x89B4FA)
        #expect(AccentColor.all.contains(AccentColor.standard))
    }

    @Test func idsAndColorsAreUnique() {
        let ids = AccentColor.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        let colors = AccentColor.all.map(\.rgb)
        #expect(Set(colors).count == colors.count)
    }

    @Test func idsStartWithTheirFamily() {
        for color in AccentColor.all {
            #expect(color.id.hasPrefix(color.family.rawValue + "-"), "\(color.id)")
            #expect(!color.name.isEmpty)
        }
    }

    @Test func familiesComeInMenuOrderWithNoneEmpty() {
        let seen = AccentColor.all.map(\.family).reduce(into: [AccentColor.Family]()) { list, family in
            if list.last != family { list.append(family) }
        }
        #expect(seen == AccentColor.Family.allCases)
    }

    @Test func storedValuesResolveWithTheDefaultForAnythingUnknown() {
        #expect(AccentColor(stored: nil) == .standard)
        #expect(AccentColor(stored: "") == .standard)
        #expect(AccentColor(stored: "no-such-color") == .standard)
        #expect(AccentColor(stored: "dracula-purple").rgb == 0xBD93F9)
        #expect(AccentColor(stored: "solarized-blue").name == "Blue")
    }

    /// Every accent stays legible as an outline or label: at least 3:1
    /// (WCAG's minimum for UI parts) against a typical dark terminal
    /// background or a typical light one.
    @Test func everyColorIsLegibleOnADarkOrALightTerminal() {
        for color in AccentColor.all {
            let best = max(AccentColor.contrast(color.rgb, 0x1E1E2E), AccentColor.contrast(color.rgb, 0xEFF1F5))
            #expect(best >= 3, "\(color.id) only reaches \(best):1")
        }
    }

    @Test func contrastMatchesWCAG() {
        #expect(abs(AccentColor.contrast(0x000000, 0xFFFFFF) - 21) < 0.01)
        #expect(abs(AccentColor.contrast(0xFFFFFF, 0xFFFFFF) - 1) < 0.0001)
        #expect(AccentColor.contrast(0x89B4FA, 0x1E1E2E) > 7)
    }

    @Test func hexIsUppercaseWithAHash() {
        #expect(AccentColor.standard.hex == "#89B4FA")
    }
}
