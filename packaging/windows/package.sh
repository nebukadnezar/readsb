#!/bin/bash
# Builds readsb in Cygwin and packs it with the Cygwin DLLs and the start scripts:
#   dist/readsb-realtraffic-<version>-windows-x64.zip
# Needs the Cygwin packages listed in README.md. Run it in a Cygwin shell.

set -euo pipefail

cd "$(dirname "$0")/../.."

here=packaging/windows
version=$(tr -d '[:space:]' < version)
name="readsb-realtraffic-$version-windows-x64"
out="dist/$name"

fail() {
    echo "package.sh: $*" >&2
    exit 1
}

case "$(uname -s)-$(uname -m)" in
    CYGWIN*-x86_64) ;;
    *) fail "this has to run in 64 bit Cygwin" ;;
esac

if [ ! -f librtlsdr/lib/librtlsdr.a ]; then
    "$here/build-librtlsdr.sh" librtlsdr
fi
make clean
make -j"$(nproc)" RTLSDR=yes RTLSDR_PREFIX="$PWD/librtlsdr"

# Cygwin takes the parent folder of the one with cygwin1.dll as its root, so
# with the DLL in bin the terminal descriptions are found in usr/share/terminfo
rm -rf "$out" "$out.zip"
mkdir -p "$out/bin" "$out/usr/share/terminfo" "$out/licenses"
cp readsb.exe viewadsb.exe "$out/bin/"
strip "$out/bin/readsb.exe" "$out/bin/viewadsb.exe"

# cygcheck complains about some Windows internal api-ms-*.dll, only Cygwin DLLs matter
echo "cygcheck readsb.exe:"
cygcheck ./readsb.exe > dist/cygcheck.txt 2>&1 || echo "cygcheck exit status $?"
sed -i 's/\r$//' dist/cygcheck.txt
cat dist/cygcheck.txt
if grep -i "could not find.*cyg" dist/cygcheck.txt; then
    fail "cygcheck reports a missing Cygwin DLL"
fi

packages=""
while read -r dll; do
    path=$(cygpath -u "$dll")
    case "$path" in
        /usr/bin/*.dll | /bin/*.dll) ;;
        *) continue ;; # part of Windows
    esac
    cp "$path" "$out/bin/"
    packages="$packages$(cygcheck -f "/usr/bin/$(basename "$path")" | tr -d '\r')"$'\n'
done < <(grep -i '\.dll$' dist/cygcheck.txt | sed 's/^ *//' | sort -u)
rm -f dist/cygcheck.txt
[ -f "$out/bin/cygwin1.dll" ] || fail "cygwin1.dll was not collected"

# terminal descriptions for viewadsb
for term in cygwin xterm xterm-256color; do
    found=0
    for path in /usr/share/terminfo/*/"$term"; do
        if [ -f "$path" ]; then
            dir="$out/usr/share/terminfo/$(basename "$(dirname "$path")")"
            mkdir -p "$dir"
            cp -L "$path" "$dir/"
            packages="$packages$(cygcheck -f "$path" | tr -d '\r')"$'\n'
            found=1
        fi
    done
    [ "$found" -eq 1 ] || fail "no terminal description for $term"
done

# licence texts
cp COPYING "$out/licenses/readsb-COPYING"
cp LICENSE "$out/licenses/readsb-LICENSE"
cp librtlsdr/src/COPYING "$out/licenses/librtlsdr-COPYING"
for doc in Cygwin libusb1.0 ncurses zlib zlib0 zstd libzstd1; do
    for path in "/usr/share/doc/$doc"/{COPYING,LICENSE,CYGWIN_LICENSE}*; do
        if [ -f "$path" ]; then
            cp "$path" "$out/licenses/$doc-$(basename "$path")"
        fi
    done
done
for doc in Cygwin libusb1.0 ncurses; do
    ls "$out/licenses/$doc"-* > /dev/null || fail "no licence text for $doc"
done

# scripts and text files need Windows line endings
for file in "Start feeding RealTraffic.bat" "View traffic (viewadsb).bat"; do
    sed -e 's/\r$//' -e 's/$/\r/' "$here/$file" > "$out/$file"
done
PACKAGES=$(printf '%s' "$packages" | sort -u | sed 's/^/  /') awk \
    -v version="$version" \
    -v commit="$(git rev-parse HEAD 2>/dev/null || echo unknown)" \
    -v rtlsdr_commit="$(cat librtlsdr/commit)" '
    { sub(/\r$/, "") }
    $0 == "@PACKAGES@" { print ENVIRON["PACKAGES"]; next }
    {
        gsub(/@VERSION@/, version); gsub(/@COMMIT@/, commit)
        gsub(/@RTLSDR_COMMIT@/, rtlsdr_commit)
        print
    }' "$here/README.txt" | sed 's/$/\r/' > "$out/README.txt"

chmod 755 "$out/bin"/*
(cd "$out" && find . -type f | sort)
(cd dist && zip -qr "$name.zip" "$name")
echo "created dist/$name.zip"
