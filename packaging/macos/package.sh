#!/bin/bash
# Builds readsb and packs it with its libraries and the start scripts:
#   dist/readsb-realtraffic-<version>-macos-<arch>.zip
# Needs: brew install librtlsdr libusb zstd pkg-config

set -euo pipefail

cd "$(dirname "$0")/../.."

here=packaging/macos
version=$(tr -d '[:space:]' < version)
arch=$(uname -m)
name="readsb-realtraffic-$version-macos-$arch"
out="dist/$name"
prefix=$(brew --prefix)

fail() {
    echo "package.sh: $*" >&2
    exit 1
}

# the bundled libraries are built for this version of macOS or a little older
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-$(sw_vers -productVersion | cut -d. -f1).0}"

make clean
# leave room for the changed library names
LDFLAGS="-Wl,-headerpad_max_install_names" \
    make -j"$(sysctl -n hw.ncpu)" RTLSDR=yes RTLSDR_PREFIX="$prefix"

rm -rf "$out" "$out.zip"
mkdir -p "$out/lib" "$out/licenses"
cp readsb viewadsb "$out/"

# paths of the libraries a file links to, without those that are part of macOS
nonsystem_libs() {
    otool -L "$1" | tail -n +2 | awk '{print $1}' | grep -v -e '^/usr/lib/' -e '^/System/' || true
}

library_list=""

# copy one library, its licence and everything it links to
bundle_lib() {
    local path=$1 base real root formula found dep licence
    base=$(basename "$path")
    if [ -e "$out/lib/$base" ]; then
        return 0
    fi
    case "$path" in
        /*) ;;
        *) fail "don't know how to resolve $path" ;;
    esac
    [ -f "$path" ] || fail "$path not found"
    cp -L "$path" "$out/lib/$base"
    chmod u+w "$out/lib/$base"

    # .../Cellar/<formula>/<version>/lib/<file>
    real=$(cd "$(dirname "$path")" && cd "$(dirname "$(readlink "$base" || echo "$base")")" && pwd -P)
    root=$(dirname "$real")
    formula=$(basename "$(dirname "$root")")
    found=0
    for licence in "$root"/COPYING* "$root"/LICENSE*; do
        if [ -f "$licence" ]; then
            cp "$licence" "$out/licenses/$formula-$(basename "$licence")"
            found=1
        fi
    done
    [ "$found" -eq 1 ] || fail "no licence text for $formula in $root"
    library_list="$library_list  $formula $(basename "$root")"$'\n'

    for dep in $(nonsystem_libs "$path"); do
        if [ "$(basename "$dep")" != "$base" ]; then
            bundle_lib "$dep"
        fi
    done
}

for lib in $(nonsystem_libs "$out/readsb"); do
    bundle_lib "$lib"
done

# point everything at the bundled libraries, then sign again (ad hoc): changing
# a file invalidates its signature and arm64 refuses to run it without one
for file in "$out"/lib/*.dylib "$out/readsb" "$out/viewadsb"; do
    case "$file" in
        *.dylib) install_name_tool -id "@executable_path/lib/$(basename "$file")" "$file" ;;
    esac
    for lib in $(nonsystem_libs "$file"); do
        case "$lib" in
            @executable_path/*) ;;
            *) install_name_tool -change "$lib" "@executable_path/lib/$(basename "$lib")" "$file" ;;
        esac
    done
    codesign --force -s - "$file"
done

# oldest macOS version all of the files run on
minos=$(for file in "$out"/lib/*.dylib "$out/readsb"; do
    otool -l "$file" | awk '$1 == "minos" {print $2} $1 == "cmd" {old = ($2 == "LC_VERSION_MIN_MACOSX")} old && $1 == "version" {print $2}'
done | sort -t. -k1,1n -k2,2n | tail -n 1)
[ -n "$minos" ] || fail "minimum macOS version not found"

case "$arch" in
    arm64) cpu="a Mac with Apple silicon" ;;
    *) cpu="a Mac with an Intel processor" ;;
esac

cp COPYING "$out/licenses/readsb-COPYING"
cp LICENSE "$out/licenses/readsb-LICENSE"
cp "$here/Start feeding RealTraffic.command" "$here/View traffic (viewadsb).command" "$out/"
chmod 755 "$out"/*.command "$out/readsb" "$out/viewadsb"

LIBRARIES=$(printf '%s' "$library_list" | sort) awk \
    -v version="$version" -v arch="$arch" -v minos="$minos" -v cpu="$cpu" \
    -v commit="$(git rev-parse HEAD 2>/dev/null || echo unknown)" '
    $0 == "@LIBRARIES@" { print ENVIRON["LIBRARIES"]; next }
    {
        gsub(/@VERSION@/, version); gsub(/@ARCH@/, arch); gsub(/@MINOS@/, minos)
        gsub(/@CPU@/, cpu); gsub(/@COMMIT@/, commit)
        print
    }' "$here/README.txt" > "$out/README.txt"

# checks
for file in "$out"/lib/*.dylib "$out/readsb" "$out/viewadsb"; do
    codesign -v "$file"
    if nonsystem_libs "$file" | grep -v '^@executable_path/lib/'; then
        fail "$file still links to a library outside of the package"
    fi
done
env -u DYLD_LIBRARY_PATH "$out/readsb" --version

(cd dist && zip -qry "$name.zip" "$name")
echo "created dist/$name.zip"
