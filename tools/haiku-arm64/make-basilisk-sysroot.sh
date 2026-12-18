#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright 2026, Ian Dumych, idumych@gmail.com.
#
# make-basilisk-sysroot.sh: $HAIKU_ARM64/sysroot-basilisk, the Renku sysroot (make-sysroot.sh)
# plus the ports Basilisk builds against, with their pkg-config files pointed at the sysroot.
# arm64: Renku's arm64 ports. x86_64: HaikuPorts (Renku x86_64's ports repository), with
# NSPR, NSS and libevent, which the package then requires (arm64 ships its own, see
# build-basilisk-deps.sh).
#
#   . <toolchain folder>/env.sh && sh tools/haiku-arm64/make-basilisk-sysroot.sh
set -eu
[ -n "${HAIKU_ARM64:-}" ] || { echo "make-basilisk-sysroot: source env.sh first" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd)
export ARCH=${HAIKU_CROSS_ARCH:-arm64}
S=$HAIKU_ARM64/sysroot-basilisk
P=$HAIKU_ARM64/packages/basilisk
mkdir -p "$P"
rm -rf "$S"
cp -a "$HAIKU_ARM64/sysroot" "$S"
extra=""
[ "$ARCH" = x86_64 ] && extra="nspr nspr_devel nss nss_devel libevent libevent_devel sqlite"
for name in libffi libffi_devel bzip2 bzip2_devel libjpeg_turbo libjpeg_turbo_devel \
		fontconfig fontconfig_devel freetype freetype_devel libvpx libvpx_devel zlib_devel \
		icu74_devel expat expat_devel libpng16 libpng16_devel brotli brotli_devel \
		libiconv libiconv_devel gettext_libintl libxml2 libxml2_devel xz_utils xz_utils_devel \
		$extra; do
	f=$(sh "$HERE/ports.sh" "$name")
	[ -s "$P/$f" ] || sh "$HERE/ports.sh" --fetch "$f" "$P/$f"
	"$HAIKU_ARM64/bin/package" extract -C "$S" "$P/$f"
done
# Symlinks to /packages/<name>/.self/... (HaikuPorts' libevent_devel) dangle outside Haiku:
# point them into the sysroot
find "$S/develop/lib" -type l | while read -r l; do
	t=$(readlink "$l")
	case $t in /packages/*/.self/*) ln -sfn "$S/${t#/packages/*/.self/}" "$l" ;; esac
done
# The .pc files name the installed package's path (/packages/<name>/.self), in prefix= and,
# in some (HaikuPorts' nspr.pc and nss.pc), in Libs and Cflags too
sed -i -E "s#^prefix( ?= ?)/packages/[^/]+/\.self#prefix\1$S#; s#/packages/[^/ ]+/\.self#$S#g" \
	"$S"/develop/lib/pkgconfig/*.pc
echo "$S"
