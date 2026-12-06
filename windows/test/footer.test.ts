// The footer's figures, written the same way as on macOS
// (SystemStatsTests.swift).
import { describe, expect, it } from "vitest";
import { formatMemory, formatPercent, formatRate, formatTime } from "../src/core/footer";

describe("footer format", () => {
  it("writes percent", () => {
    expect(formatPercent(23.4)).toBe("23%");
    expect(formatPercent(99.6)).toBe("100%");
  });

  it("writes memory used of total", () => {
    const gib = 1024 ** 3;
    expect(formatMemory(gib * 11.2, gib * 16)).toBe("11.2/16 GB");
    expect(formatMemory(gib / 2, gib * 8)).toBe("0.5/8 GB");
  });

  it("writes rates", () => {
    expect(formatRate(0)).toBe("0 KB/s");
    expect(formatRate(340 * 1024)).toBe("340 KB/s");
    expect(formatRate(1_258_291)).toBe("1.2 MB/s");
    expect(formatRate(12 * 1024 * 1024)).toBe("12 MB/s");
    expect(formatRate(1_181_116_006)).toBe("1.1 GB/s");
  });

  it("writes the time without seconds", () => {
    const time = formatTime(new Date(2026, 0, 1, 14, 5, 30), "en-GB");
    expect(time).toBe("14:05");
  });
});
