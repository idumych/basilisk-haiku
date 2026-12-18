#!/bin/sh
# Build basilisk-<version>-<revision>-<arch>.hpkg from a packaged objdir.
#
#   ./mach package          # stages $OBJDIR/dist/basilisk
#   packaging/haiku/build-hpkg.sh [OBJDIR] [OUTDIR] [REVISION]
#
# Installs to apps/Basilisk with a Deskbar menu link and bin/basilisk.
# x86_64: run on Haiku (needs package, mimeset).
# Cross builds (arm64, and x86_64 for Renku in CI): run on the Linux build host with
# HAIKU_ARCH set and env.sh from tools/haiku-arm64/make-sysroot.sh sourced (HAIKU_CROSS,
# see tools/haiku-arm64/README.md); it uses the host's package and addattr. arm64 also
# ships NSPR, NSS and libevent from $HAIKU_ARM64/deps in apps/Basilisk/lib, since Renku
# arm64 has no packages for them. Unofficial community port.
set -e

here=$(cd "$(dirname "$0")" && pwd)
objdir=${1:-${MOZ_OBJDIR:-obj}}
outdir=${2:-.}
revision=${3:-1}
arch=${HAIKU_ARCH:-x86_64}
appdir="$objdir/dist/basilisk"

if [ ! -x "$appdir/basilisk" ]; then
	echo "build-hpkg.sh: $appdir/basilisk not found; run ./mach package first" >&2
	exit 1
fi

# Version from application.ini; hpkg versions may not contain '-'.
version=$(sed -n 's/^Version=//p' "$appdir/application.ini" | head -n 1 | tr '-' '_')
[ -n "$version" ] || { echo "build-hpkg.sh: no Version in application.ini" >&2; exit 1; }

stage=$(mktemp -d "${TMPDIR:-/tmp}/basilisk-hpkg.XXXXXX")
trap 'rm -rf "$stage"' EXIT

mkdir -p "$stage/apps/Basilisk" "$stage/bin" \
	"$stage/data/deskbar/menu/Applications"
cp -a "$appdir/." "$stage/apps/Basilisk/"
ln -s ../../../../apps/Basilisk/basilisk \
	"$stage/data/deskbar/menu/Applications/Basilisk"
ln -s ../apps/Basilisk/basilisk "$stage/bin/basilisk"

bundled_requires='	nspr\
	nss\
	libevent\
	libffi\
'
if [ "$arch" = x86_64 ] && [ -z "${HAIKU_CROSS:-}" ]; then
	# Make sure Tracker sees the app signature/icon attached at link time.
	mimeset -f "$stage/apps/Basilisk/basilisk" "$stage/apps/Basilisk/basilisk-bin" \
		2>/dev/null || true
else
	: "${HAIKU_ARM64:?set HAIKU_ARM64 to the cross toolchain folder}"
	PATH=$HAIKU_ARM64/bin:$PATH
fi
if [ "$arch" = arm64 ] || [ -n "${HAIKU_CROSS:-}" ]; then
	# Cross-built x86_64 (Renku) ships them too, with libffi, from HaikuPorts' packages in
	# its sysroot: Renku x86_64 doesn't have them installed, and its pkgman couldn't fetch
	# HaikuPorts' repository (build00123: "Operation would block").
	if [ "$arch" = arm64 ]; then deps=$HAIKU_ARM64/deps/lib; extra=
	else deps=$HAIKU_ARM64/sysroot-basilisk/lib; extra=libffi; fi
	mkdir -p "$stage/apps/Basilisk/lib"
	for lib in libnspr4 libplc4 libplds4 libnss3 libnssutil3 libsmime3 libssl3 \
			libsoftokn3 libfreebl3 libnssckbi libsqlite3 \
			libevent-2.1 libevent_core-2.1 libevent_extra-2.1 libevent_pthreads-2.1 $extra; do
		for f in "$deps/$lib".so*; do
			[ -e "$f" ] && cp -a "$f" "$stage/apps/Basilisk/lib/"
		done
	done
	for f in libnspr4 libnss3 libsoftokn3 libsqlite3 libevent-2.1 $extra; do
		ls "$stage/apps/Basilisk/lib/$f".so* >/dev/null 2>&1 \
			|| { echo "build-hpkg.sh: $f not in $deps" >&2; exit 1; }
	done
	if [ "$arch" = arm64 ]; then bundled_requires='	libffi\
'
	else bundled_requires=; fi
fi
if [ "$arch" != x86_64 ] || [ -n "${HAIKU_CROSS:-}" ]; then
	# The host's mimeset doesn't recognise cross-built binaries; write the type and
	# signature it would have written.
	for f in basilisk basilisk-bin; do
		[ -f "$stage/apps/Basilisk/$f" ] || continue
		addattr -t mime BEOS:TYPE application/x-vnd.Be-elfexecutable \
			"$stage/apps/Basilisk/$f"
		addattr -t mime BEOS:APP_SIG application/x-vnd.Basilisk \
			"$stage/apps/Basilisk/$f"
	done
fi

# Description from description.txt (one paragraph; quotes and sed specials escaped).
description=$(tr '\n' ' ' < "$here/description.txt" | sed -e 's/ *$//' \
	-e 's/["\\]/\\&/g' -e 's/[&|]/\\&/g')
sed -e "s/@VERSION@/$version/g" -e "s/@REVISION@/$revision/g" \
	-e "s/@ARCH@/$arch/g" -e "s|@BUNDLED_REQUIRES@|$bundled_requires|" \
	-e "s|@DESCRIPTION@|$description|" \
	"$here/PackageInfo.in" > "$stage/.PackageInfo"

mkdir -p "$outdir"
outdir=$(cd "$outdir" && pwd)
out="$outdir/basilisk-$version-$revision-$arch.hpkg"
rm -f "$out"
package create -C "$stage" -i "$stage/.PackageInfo" "$out"
echo "$out"

# Static release checks (beos-app-platforms check-artifact.sh). It runs on the
# build host and reads the package in a Haiku guest over SSH, so it is skipped
# when the skill isn't installed (e.g. when this script runs inside Haiku).
check=${CHECK_ARTIFACT:-$HOME/.claude/skills/beos-app-platforms/scripts/check-artifact.sh}
if [ -f "$check" ]; then
	top=$(cd "$here/../.." && pwd)
	(cd "$top" && sh "$check" hpkg "$out" "${CHECK_HOST:-basilisk-haiku}")
else
	echo "build-hpkg.sh: $check not found; run check-artifact.sh hpkg on the host" >&2
fi
