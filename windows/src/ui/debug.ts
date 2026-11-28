// Opt-in diagnostics: with GHOSTGRID_DEBUG set in the environment the app
// was started from, grid relayouts and what caused them go to
// %LOCALAPPDATA%\ghostgrid\logs\ui.log. Off, this does nothing.
import { api } from "../ipc";

let enabled = false;

export function enableDebug(on: boolean): void {
  enabled = on;
}

export function debugEnabled(): boolean {
  return enabled;
}

export function debug(message: string): void {
  if (enabled) void api.debugLog(message).catch(() => undefined);
}

/** Bytes as text with control characters escaped, for the log. */
export function printable(bytes: Uint8Array, limit = 80): string {
  let out = "";
  for (const b of bytes.slice(0, limit)) {
    if (b === 0x1b) out += "\\e";
    else if (b < 0x20 || b === 0x7f) out += "\\x" + b.toString(16).padStart(2, "0");
    else out += String.fromCharCode(b);
  }
  return bytes.length > limit ? out + `...(${bytes.length} bytes)` : out;
}
