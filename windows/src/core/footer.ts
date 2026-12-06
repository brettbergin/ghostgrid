// How the footer writes each value: short, binary units (a 16 GB PC has
// 16 GiB). The same rules as the macOS app's FooterFormat (SystemStats.swift).

const KILO = 1024;

/** "23%". */
export function formatPercent(value: number): string {
  return `${Math.round(value)}%`;
}

/** "11.2/16 GB": used with one decimal, the total whole. */
export function formatMemory(used: number, total: number): string {
  const gib = KILO ** 3;
  return `${oneDecimal(used / gib)}/${Math.round(total / gib)} GB`;
}

/** "0 KB/s", "340 KB/s", "1.2 MB/s", "12 MB/s", "1.1 GB/s". */
export function formatRate(bytesPerSecond: number): string {
  if (bytesPerSecond < KILO ** 2) return `${Math.round(bytesPerSecond / KILO)} KB/s`;
  if (bytesPerSecond < KILO ** 3) return `${scaled(bytesPerSecond / KILO ** 2)} MB/s`;
  return `${scaled(bytesPerSecond / KILO ** 3)} GB/s`;
}

/** "14:32" (24-hour) or "2:32 PM", as the system writes short times. */
export function formatTime(date: Date, locale?: string): string {
  return date.toLocaleTimeString(locale, { hour: "numeric", minute: "2-digit" });
}

/** One decimal under 10, whole numbers from 10 on. */
function scaled(value: number): string {
  return value < 9.95 ? oneDecimal(value) : String(Math.round(value));
}

function oneDecimal(value: number): string {
  const tenths = Math.round(value * 10);
  return `${Math.floor(tenths / 10)}.${tenths % 10}`;
}
