#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright 2026, Ian Dumych, idumych@gmail.com.
#
# make-basilisk-sysroot.sh: $HAIKU_ARM64/sysroot-basilisk, the Renku arm64 sysroot
# (make-sysroot.sh from the beos-app-platforms tools) plus the Renku arm64 ports Basilisk
# builds against, with their pkg-config files pointed at the sysroot.
#
#   . ~/.cache/haiku-arm64/env.sh && sh tools/haiku-arm64/make-basilisk-sysroot.sh
set -eu
[ -n "${HAIKU_ARM64:-}" ] || { echo "make-basilisk-sysroot: source env.sh first" >&2; exit 1; }
PORTS=https://renkuos.freemyip.com/repo/renkuosports/arm64
S=$HAIKU_ARM64/sysroot-basilisk
P=$HAIKU_ARM64/packages/basilisk
mkdir -p "$P"
rm -rf "$S"
cp -a "$HAIKU_ARM64/sysroot" "$S"
list=$(curl -fsSL "$PORTS/" | grep -oE 'packages/[^"]+\.hpkg' | sed 's|packages/||' | sort -u)
for name in libffi libffi_devel bzip2 bzip2_devel libjpeg_turbo libjpeg_turbo_devel \
		fontconfig fontconfig_devel freetype freetype_devel libvpx libvpx_devel zlib_devel \
		icu74_devel expat expat_devel libpng16 libpng16_devel brotli brotli_devel \
		libiconv libiconv_devel gettext_libintl libxml2 libxml2_devel xz_utils xz_utils_devel; do
	f=$(echo "$list" | grep -E "^${name}-[0-9]" | head -1)
	[ -n "$f" ] || { echo "make-basilisk-sysroot: no $name in $PORTS" >&2; exit 1; }
	[ -s "$P/$f" ] || curl -fsSL -o "$P/$f" "$PORTS/packages/$f"
	"$HAIKU_ARM64/bin/package" extract -C "$S" "$P/$f"
done
# The .pc files name the installed package's path (/packages/<name>/.self)
sed -i -E "s#^prefix( ?= ?)/packages/[^/]+/\.self#prefix\1$S#" "$S"/develop/lib/pkgconfig/*.pc
echo "$S"
