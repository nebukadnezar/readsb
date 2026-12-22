#!/bin/bash
# For building the Apple silicon download on an Intel Mac: puts the arm64 Homebrew
# bottles of the libraries readsb links to into /opt/homebrew (must not exist yet).
# Usage: fetch-arm64-libs.sh <bottle tag, for example arm64_sequoia>

set -euo pipefail

tag=${1:?bottle tag}
prefix=/opt/homebrew
formulae="librtlsdr libusb zstd"

if [ -e "$prefix" ]; then
    echo "$prefix exists already, not touching it" >&2
    exit 1
fi
sudo mkdir -p "$prefix"
sudo chown "$(id -un)" "$prefix"
mkdir -p "$prefix/Cellar" "$prefix/opt" "$prefix/lib" "$prefix/include"

for formula in $formulae; do
    brew fetch --force --bottle-tag="$tag" "$formula"
    bottle=$(brew --cache --bottle-tag="$tag" "$formula")
    tar -xzf "$bottle" -C "$prefix/Cellar"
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
