// The accent color: ghostgrid's highlight for the focused pane (outline,
// header, menu keys), drop targets and landing flashes. Settings > Accent
// color picks one of these, from the palettes terminals are themed with;
// the default is the Catppuccin Mocha blue ghostgrid always had.
//
// The same list, under the same ids, as the macOS app's
// Sources/GhostGridCore/AccentColor.swift (test/accent.test.ts checks).

export type AccentFamily = "catppuccin" | "nord" | "dracula" | "gruvbox" | "solarized" | "tokyo-night" | "rose-pine";

export interface AccentColor {
  /** "family-name", stored in the settings. */
  id: string;
  name: string;
  family: AccentFamily;
  /** "#RRGGBB". */
  hex: string;
}

/** The palettes, in the order Settings shows them. */
export const ACCENT_FAMILIES: readonly { id: AccentFamily; title: string }[] = [
  { id: "catppuccin", title: "Catppuccin" },
  { id: "nord", title: "Nord" },
  { id: "dracula", title: "Dracula" },
  { id: "gruvbox", title: "Gruvbox" },
  { id: "solarized", title: "Solarized" },
  { id: "tokyo-night", title: "Tokyo Night" },
  { id: "rose-pine", title: "Rose Pine" },
];

/** Every accent, grouped by family. Each reaches at least 3:1 contrast
 * (WCAG's minimum for UI parts) against a dark or a light terminal
 * background, so outlines and labels stay visible. */
export const ACCENT_COLORS: readonly AccentColor[] = [
  { id: "catppuccin-rosewater", name: "Rosewater", family: "catppuccin", hex: "#F5E0DC" },
  { id: "catppuccin-flamingo", name: "Flamingo", family: "catppuccin", hex: "#F2CDCD" },
  { id: "catppuccin-pink", name: "Pink", family: "catppuccin", hex: "#F5C2E7" },
  { id: "catppuccin-mauve", name: "Mauve", family: "catppuccin", hex: "#CBA6F7" },
  { id: "catppuccin-red", name: "Red", family: "catppuccin", hex: "#F38BA8" },
  { id: "catppuccin-maroon", name: "Maroon", family: "catppuccin", hex: "#EBA0AC" },
  { id: "catppuccin-peach", name: "Peach", family: "catppuccin", hex: "#FAB387" },
  { id: "catppuccin-yellow", name: "Yellow", family: "catppuccin", hex: "#F9E2AF" },
  { id: "catppuccin-green", name: "Green", family: "catppuccin", hex: "#A6E3A1" },
  { id: "catppuccin-teal", name: "Teal", family: "catppuccin", hex: "#94E2D5" },
  { id: "catppuccin-sky", name: "Sky", family: "catppuccin", hex: "#89DCEB" },
  { id: "catppuccin-sapphire", name: "Sapphire", family: "catppuccin", hex: "#74C7EC" },
  { id: "catppuccin-blue", name: "Blue", family: "catppuccin", hex: "#89B4FA" },
  { id: "catppuccin-lavender", name: "Lavender", family: "catppuccin", hex: "#B4BEFE" },
  { id: "nord-frost-green", name: "Frost Green", family: "nord", hex: "#8FBCBB" },
  { id: "nord-frost-cyan", name: "Frost Cyan", family: "nord", hex: "#88C0D0" },
  { id: "nord-frost-blue", name: "Frost Blue", family: "nord", hex: "#81A1C1" },
  { id: "nord-frost-deep", name: "Frost Deep Blue", family: "nord", hex: "#5E81AC" },
  { id: "nord-red", name: "Aurora Red", family: "nord", hex: "#BF616A" },
  { id: "nord-orange", name: "Aurora Orange", family: "nord", hex: "#D08770" },
  { id: "nord-yellow", name: "Aurora Yellow", family: "nord", hex: "#EBCB8B" },
  { id: "nord-green", name: "Aurora Green", family: "nord", hex: "#A3BE8C" },
  { id: "nord-purple", name: "Aurora Purple", family: "nord", hex: "#B48EAD" },
  { id: "dracula-cyan", name: "Cyan", family: "dracula", hex: "#8BE9FD" },
  { id: "dracula-green", name: "Green", family: "dracula", hex: "#50FA7B" },
  { id: "dracula-orange", name: "Orange", family: "dracula", hex: "#FFB86C" },
  { id: "dracula-pink", name: "Pink", family: "dracula", hex: "#FF79C6" },
  { id: "dracula-purple", name: "Purple", family: "dracula", hex: "#BD93F9" },
  { id: "dracula-red", name: "Red", family: "dracula", hex: "#FF5555" },
  { id: "dracula-yellow", name: "Yellow", family: "dracula", hex: "#F1FA8C" },
  { id: "gruvbox-red", name: "Red", family: "gruvbox", hex: "#FB4934" },
  { id: "gruvbox-green", name: "Green", family: "gruvbox", hex: "#B8BB26" },
  { id: "gruvbox-yellow", name: "Yellow", family: "gruvbox", hex: "#FABD2F" },
  { id: "gruvbox-blue", name: "Blue", family: "gruvbox", hex: "#83A598" },
  { id: "gruvbox-purple", name: "Purple", family: "gruvbox", hex: "#D3869B" },
  { id: "gruvbox-aqua", name: "Aqua", family: "gruvbox", hex: "#8EC07C" },
  { id: "gruvbox-orange", name: "Orange", family: "gruvbox", hex: "#FE8019" },
  { id: "solarized-yellow", name: "Yellow", family: "solarized", hex: "#B58900" },
  { id: "solarized-orange", name: "Orange", family: "solarized", hex: "#CB4B16" },
  { id: "solarized-red", name: "Red", family: "solarized", hex: "#DC322F" },
  { id: "solarized-magenta", name: "Magenta", family: "solarized", hex: "#D33682" },
  { id: "solarized-violet", name: "Violet", family: "solarized", hex: "#6C71C4" },
  { id: "solarized-blue", name: "Blue", family: "solarized", hex: "#268BD2" },
  { id: "solarized-cyan", name: "Cyan", family: "solarized", hex: "#2AA198" },
  { id: "solarized-green", name: "Green", family: "solarized", hex: "#859900" },
  { id: "tokyo-night-blue", name: "Blue", family: "tokyo-night", hex: "#7AA2F7" },
  { id: "tokyo-night-cyan", name: "Cyan", family: "tokyo-night", hex: "#7DCFFF" },
  { id: "tokyo-night-purple", name: "Purple", family: "tokyo-night", hex: "#BB9AF7" },
  { id: "tokyo-night-green", name: "Green", family: "tokyo-night", hex: "#9ECE6A" },
  { id: "tokyo-night-orange", name: "Orange", family: "tokyo-night", hex: "#FF9E64" },
  { id: "tokyo-night-red", name: "Red", family: "tokyo-night", hex: "#F7768E" },
  { id: "rose-pine-love", name: "Love", family: "rose-pine", hex: "#EB6F92" },
  { id: "rose-pine-gold", name: "Gold", family: "rose-pine", hex: "#F6C177" },
  { id: "rose-pine-rose", name: "Rose", family: "rose-pine", hex: "#EBBCBA" },
  { id: "rose-pine-pine", name: "Pine", family: "rose-pine", hex: "#31748F" },
  { id: "rose-pine-foam", name: "Foam", family: "rose-pine", hex: "#9CCFD8" },
  { id: "rose-pine-iris", name: "Iris", family: "rose-pine", hex: "#C4A7E7" },
];

/** Catppuccin Mocha blue. */
export const DEFAULT_ACCENT: AccentColor = ACCENT_COLORS.find((c) => c.id === "catppuccin-blue")!;

/** The stored id's color, or the default for none or an unknown id (one
 * saved by a newer version, say). */
export function accentFromStored(id: string | null | undefined): AccentColor {
  return ACCENT_COLORS.find((c) => c.id === id) ?? DEFAULT_ACCENT;
}

function luminance(hex: string): number {
  const value = parseInt(hex.replace("#", ""), 16);
  const channel = (shift: number) => {
    const c = ((value >> shift) & 0xff) / 255;
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  };
  return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0);
}

/** WCAG contrast ratio between two "#RRGGBB" colors (1 to 21). */
export function contrastRatio(a: string, b: string): number {
  const [high, low] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (high + 0.05) / (low + 0.05);
}
