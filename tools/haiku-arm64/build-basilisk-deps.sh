#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright 2026, Ian Dumych, idumych@gmail.com.
#
# build-basilisk-deps.sh: cross-builds, as shared libraries, the libraries Basilisk takes
# from the system on Renku OS arm64 (aarch64-unknown-haiku): NSPR 4.39, NSS 3.133 and
# libevent 2.1.13, the versions HaikuPorts ships for x86_64. Versions, checksums and Haiku
# patchsets come from HaikuPorts' recipes (pinned below); the patches next to this script
# add what the arm64 cross build needs on top.
#
#   . ~/.cache/haiku-arm64/env.sh
#   sh build-basilisk-deps.sh [nspr] [nss] [libevent]      (no arguments: all three)
#
# Installs into $DEPS (default $HAIKU_ARM64/deps: include/, lib/, lib/pkgconfig/, bin/).
# Scratch work goes into $WORK (default $HAIKU_ARM64/build/basilisk-deps). Re-runnable:
# each library is unpacked afresh and rebuilt; downloads are kept and re-verified.
set -eu
[ -n "${HAIKU_ARM64:-}" ] || { echo "build-basilisk-deps: source env.sh first" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$HAIKU_ARM64/build/basilisk-deps}
DEPS=${DEPS:-$HAIKU_ARM64/deps}
SR=$HAIKU_ARM64_SYSROOT
TARGET=aarch64-unknown-haiku
JOBS=$(nproc 2>/dev/null || echo 4)
SRC=$WORK/src; RCP=$WORK/recipes; B=$WORK/b; LOG=$WORK/logs
export TMPDIR=$WORK/tmp
mkdir -p "$TMPDIR" "$SRC" "$RCP" "$B" "$LOG" "$DEPS/include" "$DEPS/lib/pkgconfig" "$DEPS/bin"

# HaikuPorts tree the recipes and patchsets are read from (pinned, so newer versions
# landing there don't change this build)
HP_REV=a6e8b6b98d054f6ce52fabbfd10b0e366c617b01
HP=https://raw.githubusercontent.com/haikuports/haikuports/$HP_REV

say() { printf '\n== %s\n' "$*"; }
fail() { echo "build-basilisk-deps: $*" >&2; exit 1; }
logtail() { tail -40 "$1" >&2; fail "failed, see $1"; }

fetch() {   # url file sha256
	if [ ! -s "$SRC/$2" ]; then
		curl -fsSL -o "$SRC/$2.part" "$1" && mv "$SRC/$2.part" "$SRC/$2"
	fi
	echo "$3  $SRC/$2" | sha256sum -c --quiet || fail "checksum mismatch: $SRC/$2"
}
hpfile() {   # path-in-haikuports sha256
	f=$RCP/${1##*/}
	[ -s "$f" ] || curl -fsSL -o "$f" "$HP/$1"
	echo "$2  $f" | sha256sum -c --quiet || fail "checksum mismatch: $f"
}
unpack() {   # archive dir
	rm -rf "${B:?}/$2"; mkdir -p "$B/$2"
	tar xf "$SRC/$1" -C "$B/$2" --strip-components=1
}

# Compiler flags. env.sh's HAIKU_CROSS_CFLAGS adds every directory under headers/os with -I,
# which puts headers/os/drivers/pcmcia/memory.h in front of <memory.h> (NSS's freebl breaks
# on it). Use the directories Haiku's native gcc searches instead, and the C library's
# headers with -idirafter in the order bsd, gnu, posix (see haiku-arm64.md).
H=$SR/develop/headers
XCFLAGS="--sysroot=$SR"
for d in "" app device drivers game interface kernel locale media mail midi midi2 net \
		storage support translation add-ons/graphics add-ons/input_server \
		add-ons/screen_saver add-ons/tracker be_apps/NetPositive be_apps/Tracker; do
	[ -d "$H/os/$d" ] && XCFLAGS="$XCFLAGS -I$H/os${d:+/$d}"
done
for d in bsd gnu posix ""; do XCFLAGS="$XCFLAGS -idirafter $H${d:+/$d}"; done
XLDFLAGS=$HAIKU_CROSS_LDFLAGS

# ── NSPR 4.39 ──
build_nspr() {
	say "NSPR 4.39"
	hpfile dev-libs/nspr/nspr-4.39.recipe 468e46f8c813addb44892f91dff2d49b3ad1d77e4bbb6604ab762070eea1a94e
	hpfile dev-libs/nspr/patches/nspr-4.39.patchset 86869e0c60a90f6d0ce25d92c5cd2a794767ae971745ec72c4b7369512444fd8
	fetch https://ftp.mozilla.org/pub/mozilla.org/nspr/releases/v4.39/src/nspr-4.39.tar.gz \
		nspr-4.39.tar.gz bbd02ee87a55676063a63e5bc819e0227de2666b47307b2a0134414cdf42368e
	unpack nspr-4.39.tar.gz nspr
	s=$B/nspr/nspr
	( cd "$s" && patch -p1 -s < "$RCP/nspr-4.39.patchset" \
		&& patch -p1 -s < "$HERE/nspr-4.39-haiku-aarch64.patch" \
		&& autoreconf -fi ) > "$LOG/nspr-autoreconf.log" 2>&1 || logtail "$LOG/nspr-autoreconf.log"
	mkdir -p "$B/nspr/build"
	# Host tools (nsinstall, now) are built with HOST_CC and must not get the cross flags.
	# As in the recipe: --enable-cplus --with-pthreads, optimized; --enable-64bit is the
	# recipe's x86_64-only switch and means nothing for aarch64.
	( cd "$B/nspr/build" && "$s/configure" --build=x86_64-pc-linux-gnu --host=$TARGET \
		--target=$TARGET --prefix="$DEPS" --includedir="$DEPS/include/nspr" \
		--disable-debug --enable-optimize --enable-cplus --with-pthreads \
		HOST_CC=gcc HOST_CFLAGS=-O2 HOST_LDFLAGS= CC=$CC CXX=$CXX \
		CFLAGS="$XCFLAGS" CXXFLAGS="$XCFLAGS" LDFLAGS="$XLDFLAGS" ) \
		> "$LOG/nspr-configure.log" 2>&1 || logtail "$LOG/nspr-configure.log"
	grep -q '^OS_ARCH[[:space:]]*= Haiku$' "$B/nspr/build/config/autoconf.mk" \
		|| fail "NSPR configure did not select OS_ARCH=Haiku"
	( cd "$B/nspr/build" && make -j"$JOBS" && make install ) > "$LOG/nspr-build.log" 2>&1 \
		|| logtail "$LOG/nspr-build.log"
	# As the recipe's INSTALL(): no static libraries, compile-et.pl, prerr.properties, md/
	rm -f "$DEPS"/lib/libnspr4.a "$DEPS"/lib/libplc4.a "$DEPS"/lib/libplds4.a \
		"$DEPS/bin/compile-et.pl" "$DEPS/bin/prerr.properties"
	rm -rf "$DEPS/include/nspr/md"
}

# ── NSS 3.133 ──
build_nss() {
	say "NSS 3.133"
	[ -f "$DEPS/lib/libnspr4.so" ] && [ -f "$DEPS/include/nspr/nspr.h" ] \
		|| fail "NSS needs NSPR in $DEPS first (run with: nspr nss)"
	hpfile dev-libs/nss/nss-3.133.recipe 64eb9b249ad7d5480773ad28184d201401b781c99db5cf898a3c272f45a17c39
	hpfile dev-libs/nss/patches/nss-3.133.patchset ac0c086d928597420d603c00e71a8cf51e496a354f603d948440ea05c9ac7b51
	fetch https://ftp.mozilla.org/pub/mozilla.org/security/nss/releases/NSS_3_133_RTM/src/nss-3.133.tar.gz \
		nss-3.133.tar.gz 4d752526b9846a1d962588cfbd09b7cc2a4f6a4effbd9157d58a30e8a2573065
	unpack nss-3.133.tar.gz nss
	s=$B/nss/nss
	( cd "$s" && patch -p1 -s < "$RCP/nss-3.133.patchset" ) > "$LOG/nss-patch.log" 2>&1 \
		|| logtail "$LOG/nss-patch.log"

	# zlib: the system's (libbe already needs libz.so.1, so every Renku has it), headers
	# from Renku's zlib_devel package that make-sysroot.sh downloaded
	zdev=$(ls "$HAIKU_ARM64"/packages/zlib_devel-*-arm64.hpkg 2>/dev/null | sort -V | tail -1)
	[ -n "$zdev" ] && [ -e "$SR/lib/libz.so.1" ] || fail "no zlib_devel package or libz.so.1 in the sysroot"
	rm -rf "$B/zlib"; mkdir -p "$B/zlib/pkg" "$B/zlib/lib"
	( cd "$B/zlib/pkg" && "$HAIKU_ARM64/bin/package" extract "$zdev" )
	ln -s "$SR/lib/libz.so.1" "$B/zlib/lib/libz.so"

	# coreconf, cross: OS_ARCH etc. on the command line override what arch.mk reads from
	# uname. CC/CCC go through the environment so that coreconf/nsinstall can replace them
	# with NATIVE_CC (it's run on this host); the recipe's settings otherwise, except:
	#  - BUILD_OPT=1 (the recipe leaves it commented out, giving a debug build),
	#  - bundled SQLite instead of NSS_USE_SYSTEM_SQLITE=1 (Renku has no sqlite in the
	#    base system; it would become a dependency on a port),
	#  - NSS_DISABLE_DBM=1 (no legacy DBM database, libnssdbm3; Basilisk uses sql:),
	#  - only lib/ is built: no command-line tools, no tests, no lib/dbm.
	# Cross-compiling, cmd/shlibsign can't run, so there are no .chk files (FIPS mode only).
	# nsinstall runs on this host: OS_LIBS= drops Haiku's -lbe -lbsd from its link (they only
	# resolved on a host with Cosmoe/Hokku's libbe installed).
	xf="$XCFLAGS $XLDFLAGS"
	set -- OS_ARCH=Haiku OS_TARGET=Haiku OS_TEST=aarch64 OS_RELEASE= CPU_ARCH=aarch64 \
		USE_64=1 CROSS_COMPILE=1 NATIVE_CC=gcc \
		AR="aarch64-unknown-haiku-ar cr \$@" RANLIB=aarch64-unknown-haiku-ranlib \
		NSPR_INCLUDE_DIR="$DEPS/include/nspr" NSPR_LIB_DIR="$DEPS/lib" \
		BUILD_OPT=1 NSDISTMODE=copy FREEBL_NO_DEPEND=1 NSS_ALLOW_SSLKEYLOGFILE=1 \
		NSS_ENABLE_WERROR=0 ASFLAGS= NSS_USE_SYSTEM_SQLITE= NSS_DISABLE_DBM=1 \
		NSS_DISABLE_GTESTS=1 USE_SYSTEM_ZLIB=1 ZLIB_LIBS="-L$B/zlib/lib -lz" \
		ZLIB_INCLUDE_DIR="$B/zlib/pkg/develop/headers"
	( cd "$s" && export CC="$CC $xf" CCC="$CXX $xf" \
		&& make -C coreconf/nsinstall program "$@" OS_LIBS= \
		&& make export "$@" \
		&& make -C lib libs "$@" ) > "$LOG/nss-build.log" 2>&1 || logtail "$LOG/nss-build.log"

	# As the recipe's INSTALL(), without the tools and static libraries
	d=$B/nss/dist
	o=$(ls -d "$d"/Haiku*.OBJ | head -1)
	for f in "$o"/lib/*.so; do
		case ${f##*/} in *-testlib.so) continue ;; esac   # libnssckbi-testlib: tests only
		install -m 755 "$f" "$DEPS/lib/"
	done
	rm -rf "$DEPS/include/nss"
	cp -r "$d/public/nss" "$DEPS/include/nss"
	cat > "$DEPS/lib/pkgconfig/nss.pc" <<EOF
prefix=$DEPS
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: NSS
Description: Network Security Services
Version: 3.133
Requires: nspr
Libs: -L\${libdir} -lssl3 -lsmime3 -lnss3 -lnssutil3
Cflags: -I\${includedir}/nss
EOF
}

# ── libevent 2.1.13 ──
build_libevent() {
	say "libevent 2.1.13"
	hpfile dev-libs/libevent/libevent-2.1.13.recipe 853644916f5ba29f824580b7c7776f5f15061d25842a88c71c7d57d52b7dc943
	hpfile dev-libs/libevent/patches/libevent-2.1.13.patchset ac09c687c1ab76d251e649dbddeda7f5e4e77dcfd570c4d01294cf4a884192c5
	fetch https://github.com/libevent/libevent/releases/download/release-2.1.13-stable/libevent-2.1.13-stable.tar.gz \
		libevent-2.1.13-stable.tar.gz f7e9383b8c0baa81b687e5b5eecc01beefaf1b19b64151d95ed61647fe7a315c
	unpack libevent-2.1.13-stable.tar.gz libevent
	s=$B/libevent
	( cd "$s" && patch -p1 -s < "$RCP/libevent-2.1.13.patchset" \
		&& sed -i "s|#!/usr/bin/env python|#!python3|" event_rpcgen.py \
		&& autoreconf -fi ) > "$LOG/libevent-autoreconf.log" 2>&1 || logtail "$LOG/libevent-autoreconf.log"
	# As the recipe, but without OpenSSL (libevent_openssl isn't built) and without the
	# regression tests. -B goes into CC: libtool drops it from LDFLAGS when it links the
	# shared libraries, and then ld can't find crti.o.
	( cd "$s" && ./configure --build=x86_64-pc-linux-gnu --host=$TARGET --prefix="$DEPS" \
		--disable-static --disable-samples --disable-openssl --disable-libevent-regress \
		CC="$CC -B$SR/develop/lib" CFLAGS="$XCFLAGS -O2" CPPFLAGS="-D_BSD_SOURCE -DEV_ENABLE=0" \
		LDFLAGS="$XLDFLAGS -lbsd -lnetwork" ) > "$LOG/libevent-configure.log" 2>&1 \
		|| logtail "$LOG/libevent-configure.log"
	( cd "$s" && make -j"$JOBS" && make install ) > "$LOG/libevent-build.log" 2>&1 \
		|| logtail "$LOG/libevent-build.log"
	rm -f "$DEPS"/lib/libevent*.la
}

[ $# -gt 0 ] || set -- nspr nss libevent
for lib in "$@"; do
	case $lib in
	nspr|nss|libevent) "build_$lib" ;;
	*) fail "unknown library: $lib (nspr, nss, libevent)" ;;
	esac
done

# Check what was installed: aarch64, and nothing but Haiku's libraries and each other
say check
bad=0
for f in "$DEPS"/lib/libnspr4.so "$DEPS"/lib/libplc4.so "$DEPS"/lib/libplds4.so \
		"$DEPS"/lib/libnss3.so "$DEPS"/lib/libnssutil3.so "$DEPS"/lib/libsmime3.so \
		"$DEPS"/lib/libssl3.so "$DEPS"/lib/libsoftokn3.so "$DEPS"/lib/libfreebl*3.so \
		"$DEPS"/lib/libnssckbi.so "$DEPS"/lib/libsqlite3.so "$DEPS"/lib/libevent*-2.1.so.7; do
	[ -e "$f" ] || continue
	m=$(readelf -h "$f" | sed -n 's/^ *Machine: *//p')
	n=$(readelf -d "$f" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | tr '\n' ' ')
	so=$(readelf -d "$f" | sed -n 's/.*(SONAME).*\[\(.*\)\]/\1/p')
	printf '%-28s %-8s soname=%-24s needs: %s\n' "${f##*/}" "$m" "$so" "$n"
	[ "$m" = AArch64 ] || bad=1
	for l in $n; do
		case $l in
		libroot.so|libnetwork.so|libbsd.so|libbe.so|libgcc_s.so.1|libstdc++.so.6|libz.so.1) ;;
		libnspr4.so|libplc4.so|libplds4.so|libnssutil3.so|libnss3.so|libsmime3.so|libssl3.so) ;;
		libsoftokn3.so|libsqlite3.so|libevent_core-2.1.so.7) ;;
		*) echo "  unexpected dependency: $l"; bad=1 ;;
		esac
	done
done
pc() { PKG_CONFIG_LIBDIR=$DEPS/lib/pkgconfig pkg-config "$@" "$p"; }
for p in nspr nss libevent; do
	[ -f "$DEPS/lib/pkgconfig/$p.pc" ] || continue
	printf "%-9s %s %s %s\n" "$p" "$(pc --modversion)" "$(pc --cflags)" "$(pc --libs)"
done
[ $bad = 0 ] || fail "check failed"
say "done: $DEPS"
