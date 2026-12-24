#!/bin/bash
# Cygwin has no librtlsdr package. Builds the RTL-SDR Blog version (it supports
# the RTL-SDR Blog V4) as a static library:
#   packaging/windows/build-librtlsdr.sh [folder]
# Then: make RTLSDR=yes RTLSDR_PREFIX=<folder>, the default folder is ./librtlsdr
# Needs the Cygwin packages gcc-core, git and libusb1.0-devel.

set -euo pipefail

url=https://github.com/rtlsdrblog/rtl-sdr-blog.git
commit=81c394da3c97542734d16899d8b34c2fb62d76ba

mkdir -p "${1:-librtlsdr}"
cd "${1:-librtlsdr}"

if [ ! -d src ]; then
    git init -q src
fi
git -C src fetch -q --depth 1 "$url" "$commit"
git -C src checkout -q --detach FETCH_HEAD

mkdir -p include lib obj
cp src/include/rtl-sdr.h src/include/rtl-sdr_export.h include/
rm -f lib/librtlsdr.a obj/*.o

read -r -a usb_cflags <<< "$(pkg-config --cflags libusb-1.0)"
for name in librtlsdr tuner_e4k tuner_fc0012 tuner_fc0013 tuner_fc2580 tuner_r82xx; do
    gcc -O2 -Wall -Wno-unused -Drtlsdr_STATIC -Isrc/include "${usb_cflags[@]}" \
        -c "src/src/$name.c" -o "obj/$name.o"
done
ar rcs lib/librtlsdr.a obj/*.o
echo "$commit" > commit
echo "built $PWD/lib/librtlsdr.a from commit $commit"
