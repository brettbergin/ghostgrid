/// <reference types="node" />
// The accent color (Settings > Accent color): one of about fifty colors from
// terminal palettes, the same list as the macOS app's AccentColor.swift.
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { ACCENT_COLORS, ACCENT_FAMILIES, DEFAULT_ACCENT, accentFromStored, contrastRatio } from "../src/core/accent";

describe("accent colors", () => {
  it("offers about fifty colors", () => {
    expect(ACCENT_COLORS.length).toBeGreaterThanOrEqual(50);
    expect(ACCENT_COLORS.length).toBeLessThanOrEqual(60);
  });

  it("defaults to Catppuccin blue, the accent ghostgrid always had", () => {
    expect(DEFAULT_ACCENT.id).toBe("catppuccin-blue");
    expect(DEFAULT_ACCENT.hex).toBe("#89B4FA");
    expect(ACCENT_COLORS).toContain(DEFAULT_ACCENT);
  });

  it("has unique ids and colors, each id starting with its family", () => {
    expect(new Set(ACCENT_COLORS.map((c) => c.id)).size).toBe(ACCENT_COLORS.length);
    expect(new Set(ACCENT_COLORS.map((c) => c.hex)).size).toBe(ACCENT_COLORS.length);
    for (const color of ACCENT_COLORS) {
      expect(color.id.startsWith(color.family + "-")).toBe(true);
      expect(color.hex).toMatch(/^#[0-9A-F]{6}$/);
      expect(color.name.length).toBeGreaterThan(0);
    }
  });

  it("lists families in menu order, none empty", () => {
    const seen: string[] = [];
    for (const color of ACCENT_COLORS) if (seen[seen.length - 1] !== color.family) seen.push(color.family);
    expect(seen).toEqual(ACCENT_FAMILIES.map((f) => f.id));
  });

  it("resolves stored values, with the default for anything unknown", () => {
    expect(accentFromStored(null)).toBe(DEFAULT_ACCENT);
    expect(accentFromStored(undefined)).toBe(DEFAULT_ACCENT);
    expect(accentFromStored("")).toBe(DEFAULT_ACCENT);
    expect(accentFromStored("no-such-color")).toBe(DEFAULT_ACCENT);
    expect(accentFromStored("dracula-purple").hex).toBe("#BD93F9");
  });

  it("keeps every color legible on a dark or a light terminal (3:1)", () => {
    for (const color of ACCENT_COLORS) {
      const best = Math.max(contrastRatio(color.hex, "#1E1E2E"), contrastRatio(color.hex, "#EFF1F5"));
      expect(best, color.id).toBeGreaterThanOrEqual(3);
    }
  });

  it("computes WCAG contrast", () => {
    expect(contrastRatio("#000000", "#FFFFFF")).toBeCloseTo(21, 2);
    expect(contrastRatio("#FFFFFF", "#FFFFFF")).toBeCloseTo(1, 4);
    expect(contrastRatio("#89B4FA", "#1E1E2E")).toBeGreaterThan(7);
  });

  it("matches the macOS app's list exactly, in order", () => {
    // Both apps offer the same accents: a color picked on one is there on
    // the other, under the same id.
    const swift = readFileSync(join(dirname(fileURLToPath(import.meta.url)), "..", "..", "Sources", "GhostGridCore", "AccentColor.swift"), "utf8");
    const entries = [...swift.matchAll(/AccentColor\("([a-z-]+)", "([^"]+)", \.([A-Za-z]+), 0x([0-9A-F]{6})\)/g)].map(
      (m) => ({ id: m[1], name: m[2], hex: "#" + m[4] }),
    );
    expect(entries).toEqual(ACCENT_COLORS.map((c) => ({ id: c.id, name: c.name, hex: c.hex })));
  });
});
