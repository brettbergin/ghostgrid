// Prints the Tauri config overlay for a release build: the updater's public
// key (GHOSTGRID_UPDATER_PUBKEY) under plugins > updater. The bundler needs
// it there to sign update artifacts (bundle > createUpdaterArtifacts); the
// app itself takes the key from the same variable at compile time
// (src-tauri/src/updates.rs), so the two always match.
//
//   npx tauri build --config "$(node scripts/updater-config.mjs)"
const pubkey = (process.env.GHOSTGRID_UPDATER_PUBKEY ?? "").trim();
if (!pubkey) {
  console.error("set GHOSTGRID_UPDATER_PUBKEY to the updater's public key");
  process.exit(1);
}
process.stdout.write(
  JSON.stringify({
    bundle: { createUpdaterArtifacts: true },
    plugins: { updater: { pubkey } },
  }),
);
