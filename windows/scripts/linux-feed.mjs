// Writes latest-linux.json, the Linux update feed, from the packages a
// release build made: every AppImage, .deb and .rpm in <dir> (searched
// recursively) that has its updater signature (<file>.sig) beside it.
// Each installed ghostgrid reads the feed from the latest GitHub release
// and takes the package of its own kind and architecture.
//
//   node scripts/linux-feed.mjs <dir> <version> [notes] > latest-linux.json
import { readdirSync, readFileSync, statSync } from "node:fs";
import { basename, join } from "node:path";

const [dir, version, notes] = process.argv.slice(2);
if (!dir || !version) {
  console.error("usage: node scripts/linux-feed.mjs <dir> <version> [notes]");
  process.exit(64);
}

function* walk(folder) {
  for (const name of readdirSync(folder)) {
    const path = join(folder, name);
    if (statSync(path).isDirectory()) yield* walk(path);
    else yield path;
  }
}

/** linux-<arch>-<kind> for a package file name, or null. */
export function platformKey(file) {
  const kind = file.endsWith(".AppImage") ? "appimage" : file.endsWith(".deb") ? "deb" : file.endsWith(".rpm") ? "rpm" : null;
  if (!kind) return null;
  const arch = /(amd64|x86_64)/.test(file) ? "x86_64" : /(arm64|aarch64)/.test(file) ? "aarch64" : null;
  return arch ? `linux-${arch}-${kind}` : null;
}

const platforms = {};
for (const path of walk(dir)) {
  const file = basename(path);
  const key = platformKey(file);
  if (!key) continue;
  let signature;
  try {
    signature = readFileSync(`${path}.sig`, "utf8").trim();
  } catch {
    console.error(`skipping ${file}: no ${file}.sig`);
    continue;
  }
  if (platforms[key]) throw new Error(`two packages for ${key}: ${platforms[key].url} and ${file}`);
  platforms[key] = {
    signature,
    url: `https://github.com/brettbergin/ghostgrid/releases/download/v${version}/${encodeURIComponent(file)}`,
  };
}
if (Object.keys(platforms).length === 0) throw new Error(`no signed packages in ${dir}`);

const feed = { version, notes: notes || `ghostgrid ${version}`, pub_date: new Date().toISOString(), platforms };
process.stdout.write(JSON.stringify(feed, null, 2) + "\n");
