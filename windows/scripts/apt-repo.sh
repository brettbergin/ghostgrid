#!/usr/bin/env bash
# Adds a release's .deb packages to ghostgrid's apt repository and signs it.
#
#   scripts/apt-repo.sh <debs-dir> <site-dir>
#
# <debs-dir> is searched recursively for ghostgrid_*_{amd64,arm64}.deb.
# <site-dir> is the GitHub Pages site (the gh-pages branch): the repository
# lives in <site-dir>/apt, and packages already there are kept, so users can
# still install the last few versions. The newest $KEEP versions (default 3)
# stay; older ones are removed.
#
# Signs with the armored private key in $APT_SIGNING_KEY (passphrase, if it
# has one, in $APT_SIGNING_KEY_PASSPHRASE), and publishes its public half as
# apt/ghostgrid.gpg (binary, for /etc/apt/keyrings) and apt/ghostgrid.asc.
#
# Layout (what users put in /etc/apt/sources.list.d/ghostgrid.sources):
#   URIs: https://brettbergin.github.io/ghostgrid/apt
#   Suites: stable
#   Components: main
set -euo pipefail

debs=${1:?usage: apt-repo.sh <debs-dir> <site-dir>}
site=${2:?usage: apt-repo.sh <debs-dir> <site-dir>}
keep=${KEEP:-3}
: "${APT_SIGNING_KEY:?set APT_SIGNING_KEY to the armored private signing key}"

repo="$site/apt"
pool="$repo/pool/main/g/ghostgrid"
suite=stable
archs=(amd64 arm64)
mkdir -p "$pool"

# 1. Add the new packages.
found=0
while IFS= read -r -d '' deb; do
  cp -f "$deb" "$pool/"
  found=$((found + 1))
done < <(find "$debs" -type f -name 'ghostgrid_*.deb' -print0)
[ "$found" -gt 0 ] || { echo "no ghostgrid_*.deb in $debs" >&2; exit 1; }

# 2. Keep the newest $keep versions.
mapfile -t versions < <(find "$pool" -name 'ghostgrid_*.deb' -printf '%f\n' | sed -E 's/^ghostgrid_([^_]+)_.*/\1/' | sort -uV)
if [ "${#versions[@]}" -gt "$keep" ]; then
  for old in "${versions[@]:0:${#versions[@]}-keep}"; do
    echo "removing $old"
    rm -f "$pool"/ghostgrid_"$old"_*.deb
  done
fi

# 3. Package indexes, one per architecture.
for arch in "${archs[@]}"; do
  dir="$repo/dists/$suite/main/binary-$arch"
  mkdir -p "$dir"
  (cd "$repo" && dpkg-scanpackages --multiversion --arch "$arch" pool/ /dev/null 2>/dev/null) > "$dir/Packages"
  gzip -9nkf "$dir/Packages"
  printf 'Archive: %s\nComponent: main\nOrigin: ghostgrid\nLabel: ghostgrid\nArchitecture: %s\n' "$suite" "$arch" > "$dir/Release"
done

# 4. The suite's Release file, with every index's size and checksums.
dist="$repo/dists/$suite"
{
  echo "Origin: ghostgrid"
  echo "Label: ghostgrid"
  echo "Suite: $suite"
  echo "Codename: $suite"
  echo "Date: $(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S UTC')"
  echo "Architectures: ${archs[*]}"
  echo "Components: main"
  echo "Description: ghostgrid, a terminal multiplexer app (https://github.com/brettbergin/ghostgrid)"
  files=$(cd "$dist" && find main -type f | LC_ALL=C sort)
  for sum in MD5Sum:md5sum SHA1:sha1sum SHA256:sha256sum SHA512:sha512sum; do
    echo "${sum%%:*}:"
    for f in $files; do
      printf ' %s %16d %s\n' "$(cd "$dist" && ${sum#*:} "$f" | cut -d' ' -f1)" "$(stat -c %s "$dist/$f")" "$f"
    done
  done
} > "$dist/Release"

# 5. Sign it (InRelease for current apt, Release.gpg for older apt).
export GNUPGHOME
GNUPGHOME=$(mktemp -d)
trap 'gpgconf --kill all >/dev/null 2>&1 || true; rm -rf "$GNUPGHOME"' EXIT
printf '%s\n' "$APT_SIGNING_KEY" | gpg --batch --quiet --import
fpr=$(gpg --batch --with-colons --list-secret-keys | awk -F: '/^fpr:/ { print $10; exit }')
[ -n "$fpr" ] || { echo "APT_SIGNING_KEY has no secret key" >&2; exit 1; }
sign=(gpg --batch --yes --pinentry-mode loopback --local-user "$fpr" --digest-algo SHA512)
if [ -n "${APT_SIGNING_KEY_PASSPHRASE:-}" ]; then
  sign+=(--passphrase-fd 3)
  exec 3< <(printf '%s' "$APT_SIGNING_KEY_PASSPHRASE")
  "${sign[@]}" --clearsign -o "$dist/InRelease" "$dist/Release"
  exec 3< <(printf '%s' "$APT_SIGNING_KEY_PASSPHRASE")
  "${sign[@]}" --armor --detach-sign -o "$dist/Release.gpg" "$dist/Release"
else
  "${sign[@]}" --clearsign -o "$dist/InRelease" "$dist/Release"
  "${sign[@]}" --armor --detach-sign -o "$dist/Release.gpg" "$dist/Release"
fi
gpg --batch --export "$fpr" > "$repo/ghostgrid.gpg"
gpg --batch --armor --export "$fpr" > "$repo/ghostgrid.asc"

# 6. A ready-made sources file, and a page for people who open the URL.
cat > "$repo/ghostgrid.sources" <<EOF
Types: deb
URIs: https://brettbergin.github.io/ghostgrid/apt
Suites: $suite
Components: main
Architectures: ${archs[*]}
Signed-By: /etc/apt/keyrings/ghostgrid.gpg
EOF
cat > "$repo/index.html" <<'EOF'
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>ghostgrid apt repository</title></head>
<body style="font-family: system-ui, sans-serif; max-width: 46rem; margin: 3rem auto; padding: 0 1rem">
<h1>ghostgrid apt repository</h1>
<p>For Debian, Ubuntu and their derivatives (amd64 and arm64):</p>
<pre>sudo install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://brettbergin.github.io/ghostgrid/apt/ghostgrid.gpg | sudo tee /etc/apt/keyrings/ghostgrid.gpg >/dev/null
curl -fsSL https://brettbergin.github.io/ghostgrid/apt/ghostgrid.sources | sudo tee /etc/apt/sources.list.d/ghostgrid.sources >/dev/null
sudo apt update && sudo apt install ghostgrid</pre>
<p>Updates then arrive with <code>sudo apt upgrade</code>. More at
<a href="https://github.com/brettbergin/ghostgrid">github.com/brettbergin/ghostgrid</a>.</p>
</body></html>
EOF
touch "$site/.nojekyll"
[ -f "$site/index.html" ] || cat > "$site/index.html" <<'EOF'
<!DOCTYPE html>
<meta charset="utf-8"><title>ghostgrid</title>
<meta http-equiv="refresh" content="0; url=https://github.com/brettbergin/ghostgrid">
<a href="https://github.com/brettbergin/ghostgrid">ghostgrid</a>
EOF

echo "apt repository in $repo: versions $(find "$pool" -name '*.deb' -printf '%f\n' | sed -E 's/^ghostgrid_([^_]+)_.*/\1/' | sort -uV | tr '\n' ' ')"
