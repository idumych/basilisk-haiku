#!/bin/sh
# Build the OpenH264 Gecko media plugin (GMP) for Basilisk on Renku OS / Haiku from
# source, for H.264 in WebRTC calls (tools/openh264/README.md). Built from source, so
# Cisco's patent licence for its own OpenH264 binaries doesn't cover it.
#
#   sh tools/openh264/build-openh264-gmp.sh [--package] OUTDIR
#
# Writes OUTDIR/gmp-gmpopenh264/<version>/{libgmpopenh264.so,gmpopenh264.info,LICENSE}.
# Copy that gmp-gmpopenh264 folder into one of the folders Basilisk looks in, e.g.
#   ~/config/non-packaged/add-ons/GeckoMediaPlugins/
# With --package it also writes OUTDIR/basilisk_openh264-<version>-<rev>-<arch>.hpkg
# (rev: $PKG_REVISION, default 1), which installs it to
# /boot/system/add-ons/GeckoMediaPlugins/gmp-gmpopenh264/<version>/.
#
# On Renku/Haiku itself: pkgman install gcc make nasm curl (x86_64) and git (to apply the
#   patches); haiku_devel for the headers.
# Cross build on Linux: source env.sh from tools/haiku-arm64/make-sysroot.sh first
#   (it sets HAIKU_CROSS, HAIKU_CROSS_ARCH, CC, CXX and the sysroot flags); x86_64 needs
#   nasm on the host. ARCH defaults to $HAIKU_CROSS_ARCH, or the machine's own.
#
# GMP_API: UXP's GMP headers, default <repo>/platform/dom/media/gmp/gmp-api. The plugin
# is built against exactly the headers of the Basilisk it is loaded into.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)

VERSION=2.7.0
SHA256=5178775c8b440073e70920e97d195efff721c0e56d0a78cc82c919e95d54924d
URL=https://github.com/cisco/openh264/archive/refs/tags/v$VERSION.tar.gz

package=no
if [ "${1:-}" = --package ]; then package=yes; shift; fi
[ $# -eq 1 ] || { sed -n '2,22p' "$0"; exit 2; }
mkdir -p "$1"
out=$(cd "$1" && pwd)

GMP_API=${GMP_API:-$repo/platform/dom/media/gmp/gmp-api}
[ -f "$GMP_API/gmp-video-encode.h" ] || {
	echo "build-openh264-gmp.sh: no GMP headers in $GMP_API" \
		"(git submodule update --init platform, or set GMP_API)" >&2
	exit 1
}

if [ "$(uname -s)" = Haiku ]; then
	cross=no
	ARCH=${ARCH:-$(uname -m)}
	CC=${CC:-gcc} CXX=${CXX:-g++} AR=${AR:-ar} STRIP=${STRIP:-strip}
	XCFLAGS="" XLDFLAGS=""
else
	cross=yes
	: "${HAIKU_CROSS:?source env.sh from tools/haiku-arm64/make-sysroot.sh first}"
	ARCH=${ARCH:-$HAIKU_CROSS_ARCH}
	t=$HAIKU_CROSS_TRIPLET
	CC=$t-gcc CXX=$t-g++ AR=$t-ar STRIP=$t-strip
	# Not env.sh's HAIKU_CROSS_CFLAGS: those put every kit folder first, and
	# os/drivers/pcmcia/version.h would hide OpenH264's own version.h.
	s=$HAIKU_ARM64_SYSROOT/develop/headers
	XCFLAGS="--sysroot=$HAIKU_ARM64_SYSROOT -idirafter $s/os -idirafter $s/os/support"
	XCFLAGS="$XCFLAGS -idirafter $s/os/kernel -idirafter $s/bsd"
	XCFLAGS="$XCFLAGS -idirafter $s/gnu -idirafter $s/posix -idirafter $s"
	XLDFLAGS=$HAIKU_CROSS_LDFLAGS
fi
case $ARCH in
	x86_64) mkarch=x86_64 ;;
	arm64|aarch64) ARCH=arm64; mkarch=arm64 ;;
	*) echo "build-openh264-gmp.sh: unsupported ARCH $ARCH" >&2; exit 1 ;;
esac

work=${WORK:-$out/build-$ARCH}
mkdir -p "$work"
tarball=$work/openh264-$VERSION.tar.gz
if [ ! -f "$tarball" ]; then
	curl -fsSL -o "$tarball.part" "$URL"
	mv "$tarball.part" "$tarball"
fi
sum=$(sha256sum "$tarball" 2>/dev/null | cut -d' ' -f1 || true)
[ -n "$sum" ] || sum=$(shasum -a 256 "$tarball" | cut -d' ' -f1)
[ "$sum" = "$SHA256" ] || { echo "build-openh264-gmp.sh: checksum mismatch: $sum" >&2; exit 1; }

src=$work/openh264-$VERSION
rm -rf "$src"
tar -xzf "$tarball" -C "$work"
for p in "$here/openh264-$VERSION-haiku.patch" "$here/openh264-$VERSION-gmp-api-v33.patch"; do
	if command -v git > /dev/null 2>&1; then
		git -C "$src" apply "$p"
	else
		patch -d "$src" -p1 < "$p"
	fi
done
cp "$here/platform-haiku.mk" "$src/build/"
rm -rf "$src/gmp-api"
cp -R "$GMP_API" "$src/gmp-api"

jobs=$(nproc 2>/dev/null || sysinfo -cpu 2>/dev/null | grep -c '^CPU #' || echo 4)
# CFLAGS/LDFLAGS on the command line would replace the Makefile's own; pass ours
# through CC/CXX instead (the sysroot and include flags, as configure needs too).
make -C "$src" -j"$jobs" OS=haiku ARCH="$mkarch" \
	CC="$CC $XCFLAGS" CXX="$CXX $XCFLAGS" AR="$AR" \
	MODULE_CFLAGS=-DGMP_API_VERSION33_ONLY \
	MODULE_LDFLAGS="$XLDFLAGS" \
	plugin > "$work/build.log" 2>&1 || { tail -40 "$work/build.log"; exit 1; }

dest=$out/gmp-gmpopenh264/$VERSION
rm -rf "$out/gmp-gmpopenh264"
mkdir -p "$dest"
cp "$src/libgmpopenh264.so.$VERSION" "$dest/libgmpopenh264.so"
"$STRIP" "$dest/libgmpopenh264.so"
cp "$src/LICENSE" "$dest/LICENSE"
cat > "$dest/gmpopenh264.info" <<EOF
Name: gmpopenh264
Description: OpenH264 $VERSION video codec for H.264 in WebRTC calls, built from source for Renku OS / Haiku.
Version: $VERSION
APIs: encode-video[h264], decode-video[h264]
EOF
echo "built $dest"
ls -l "$dest"

[ $package = yes ] || exit 0

stage=$work/hpkg
rm -rf "$stage"
rev=${PKG_REVISION:-1}
doc=$stage/documentation/packages/basilisk_openh264
mkdir -p "$stage/add-ons/GeckoMediaPlugins" "$doc"
cp -R "$out/gmp-gmpopenh264" "$stage/add-ons/GeckoMediaPlugins/"
cp "$src/LICENSE" "$doc/LICENSE"
cp "$here/README.md" "$doc/README.md"
sed -e "s/@VERSION@/$VERSION/" -e "s/@REVISION@/$rev/" -e "s/@ARCH@/$ARCH/" \
	"$here/PackageInfo.in" > "$stage/.PackageInfo"
hpkg=$out/basilisk_openh264-$VERSION-$rev-$ARCH.hpkg
rm -f "$hpkg"
(cd "$stage" && package create -q "$hpkg")
echo "packaged $hpkg"
