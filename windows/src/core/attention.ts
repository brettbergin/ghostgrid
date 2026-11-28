// The attention grid: a pane that wants you grows, by way of the same
// divider weights a drag sets, until you focus it. Output, silence and focus
// move nothing, so the grid never shifts while you just look at it. A port
// of GhostGridCore's Attention.swift.
import { structure, type LayoutMode, type LayoutWeights } from "./gridLayout";

/// How much a pane wants your eyes. The attention grid itself only gives
/// panes "quiet" (everything) and "wanted" (waiting for you: a bell, a
/// notification, a command that finished while you looked elsewhere, an
/// agent asking for input); attentionWeights accepts every level.
export type AttentionLevel = "idle" | "quiet" | "active" | "wanted";

/// The levels from least to most wanted.
export const attentionLevels: readonly AttentionLevel[] = ["idle", "quiet", "active", "wanted"];

/// Relative size. Kept close to 1 so the grid moves gently.
export const ATTENTION_WEIGHT: Readonly<Record<AttentionLevel, number>> = {
  idle: 0.7,
  quiet: 1,
  active: 1.35,
  wanted: 1.7,
};

/// Negative when `a` wants less attention than `b`, 0 when equal.
export function compareAttention(a: AttentionLevel, b: AttentionLevel): number {
  return attentionLevels.indexOf(a) - attentionLevels.indexOf(b);
}

/// A pane's level: "wanted" while it waits for you and you are elsewhere,
/// "quiet" otherwise. The pane you are in does not grow (you are already
/// there), and what panes print does not move them.
export function attentionLevel(pane: { waiting: boolean; focused: boolean }): AttentionLevel {
  return pane.waiting && !pane.focused ? "wanted" : "quiet";
}

/// Weights for panes at `levels` (grid order), or null when none stands
/// out: the balanced layout. A track (row, or main/stack) is as large as
/// its most wanted pane; within a track each pane gets its own.
export function attentionWeights(
  levels: readonly AttentionLevel[],
  mode: LayoutMode,
  rows?: readonly number[] | null,
): LayoutWeights | null {
  const first = levels[0];
  if (first === undefined || levels.every((l) => l === first)) return null;
  const s = structure(levels.length, mode, rows);
  const cells: number[][] = [];
  let index = 0;
  for (const count of s.cellCounts) {
    cells.push(levels.slice(index, index + count).map((l) => ATTENTION_WEIGHT[l]));
    index += count;
  }
  const tracks = s.defaultTracks.map((d, i) => {
    const c = cells[i]!;
    return d * (c.length > 0 ? Math.max(...c) : 1);
  });
  return { tracks, cells };
}
