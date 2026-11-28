// A pane's "last output" for the attention grid (the macOS PaneView's
// lastOutputAt/resizedAt): a shell, and ConPTY itself, repaint after every
// resize, and that is not news. Counting it would let the attention grid's
// own moves keep a pane "active", so panes would keep resizing themselves.
import { describe, expect, it } from "vitest";
import { attentionLevel } from "../src/core/attention";
import { OutputClock, RESIZE_REPAINT_SECONDS } from "../src/core/attention";

describe("OutputClock", () => {
  it("records output when nothing was resized", () => {
    const clock = new OutputClock();
    expect(clock.lastOutput).toBeNull();
    clock.output(10_000);
    expect(clock.lastOutput).toBe(10_000);
  });

  it("ignores the repaint that follows a resize", () => {
    const clock = new OutputClock();
    clock.output(1_000);
    clock.resized(50_000);
    clock.output(50_000 + 200);
    clock.output(50_000 + RESIZE_REPAINT_SECONDS * 1000);
    expect(clock.lastOutput).toBe(1_000);
  });

  it("counts output again once the repaint window has passed", () => {
    const clock = new OutputClock();
    clock.resized(50_000);
    clock.output(50_000 + RESIZE_REPAINT_SECONDS * 1000 + 1);
    expect(clock.lastOutput).toBe(50_000 + RESIZE_REPAINT_SECONDS * 1000 + 1);
  });

  it("matches the macOS app's one-second window", () => {
    expect(RESIZE_REPAINT_SECONDS).toBe(1);
  });

  it("breaks the feedback loop: an idle pane the grid resizes stays idle", () => {
    // Idle for two minutes, then the attention grid shrinks it and ConPTY
    // repaints: it must not become "active" and grow back.
    const clock = new OutputClock();
    clock.output(0);
    const now = 120_000;
    clock.resized(now);
    clock.output(now + 150);
    expect(attentionLevel({ lastOutput: clock.lastOutput, waiting: false, focused: false, now: now + 500 })).toBe("idle");
  });
});
