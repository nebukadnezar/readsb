#!/bin/bash
# For building the Apple silicon download on an Intel Mac: puts the arm64 Homebrew
# bottles of the libraries readsb links to into /opt/homebrew (must not exist yet).
# Usage: fetch-arm64-libs.sh <bottle tag, for example arm64_sequoia>

set -euo pipefail

tag=${1:?bottle tag}
prefix=${FETCH_PREFIX:-/opt/homebrew}
formulae="librtlsdr libusb zstd"

if [ -e "$prefix" ]; then
    echo "$prefix exists already, not touching it" >&2
    exit 1
fi
mkdir -p "$prefix" 2>/dev/null || { sudo mkdir -p "$prefix" && sudo chown "$(id -un)" "$prefix"; }
mkdir -p "$prefix/Cellar" "$prefix/opt" "$prefix/lib" "$prefix/include"

for formula in $formulae; do
    # brew fetch only knows the bottles of the machine it runs on, so ask the
    # formula API for the address and take the file from the registry directly
    bottle=$(mktemp)
    info=$(curl -fsSL "https://formulae.brew.sh/api/formula/$formula.json" | python3 -c '
import json, sys
f = json.load(sys.stdin)["bottle"]["stable"]["files"][sys.argv[1]]
print(f["url"], f["sha256"])' "$tag")
    url=${info% *}
    sum=${info#* }
    curl -fsSL -H "Authorization: Bearer QQ==" "$url" -o "$bottle"
    echo "$sum  $bottle" | shasum -a 256 -c -
    tar -xzf "$bottle" -C "$prefix/Cellar"
    rm -f "$bottle"
    keg=$(echo "$prefix/Cellar/$formula"/*)
    [ -d "$keg" ] || { echo "no keg for $formula" >&2; exit 1; }
    ln -s "$keg" "$prefix/opt/$formula"
    for path in "$keg"/lib/*.dylib; do
        ln -sf "$path" "$prefix/lib/$(basename "$path")"
    done
    for path in "$keg"/include/*; do
        ln -sf "$path" "$prefix/include/$(basename "$path")"
    done
done

# bottles carry placeholders in the library names, brew replaces them on install
for path in "$prefix"/Cellar/*/*/lib/*.dylib; do
    [ -L "$path" ] && continue
    chmod u+w "$path"
    fix() {
        echo "$1" | sed -e "s|@@HOMEBREW_PREFIX@@|$prefix|" -e "s|@@HOMEBREW_CELLAR@@|$prefix/Cellar|"
    }
    id=$(otool -D "$path" | tail -n 1)
    case "$id" in
        *@@HOMEBREW*) install_name_tool -id "$(fix "$id")" "$path" ;;
    esac
    for dep in $(otool -L "$path" | tail -n +2 | awk '{print $1}' | grep '@@HOMEBREW' || true); do
        install_name_tool -change "$dep" "$(fix "$dep")" "$path"
    done
    codesign --force -s - "$path"
    file "$path"
    otool -L "$path"
done
