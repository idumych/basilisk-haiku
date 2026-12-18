#!/bin/sh
# make-sysroot.sh: what Basilisk needs to be cross-compiled on Linux for Renku OS:
# the cross toolchain, the host tools (package, rc, xres, addattr, bfs_shell) and a sysroot
# made from Renku's packages. From make-sysroot.sh in the beos-app-platforms tools, with
# x86_64 added (ARCH=x86_64) for the CI build (.github/workflows/build-basilisk-renku.yml).
#
#   ARCH=arm64|x86_64 sh tools/haiku-arm64/make-sysroot.sh [WORK_DIR]  (default ./.haiku-$ARCH)
#   . WORK_DIR/env.sh
#
# Runs on an x86_64 Linux host with a C/C++ toolchain, git, curl, flex, bison, texinfo,
# python3, setfattr (attr), zlib and zstd headers.
#
# The cross compiler: if WORK_DIR/generated/cross-tools-$ARCH is already there (CI copies it
# from Renku's ghcr.io/renkuos/cross-compiler image), it is used; otherwise it is built from
# RenkuOS/Source with Haiku's buildtools at the commit Renku pins (.github/toolchain.pin),
# which takes about 20 minutes.
#
# Where the packages come from (all for Renku OS):
#  - haiku and haiku_devel: Renku's system repository for $ARCH.
#  - gcc_syslibs, icu74, zlib: arm64 from Renku's arm64 ports repository (RenkuOSPorts);
#    x86_64 from HaikuPorts, which is the ports repository Renku x86_64 is set up with
#    (RenkuOS/Source src/data/repository_infos/haikuports).
set -eu

ARCH=${ARCH:-arm64}
case $ARCH in
arm64) TRIPLET=aarch64-unknown-haiku ;;
x86_64) TRIPLET=x86_64-unknown-haiku ;;
*) echo "make-sysroot: ARCH must be arm64 or x86_64" >&2; exit 1 ;;
esac
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mkdir -p "${1:-.haiku-$ARCH}" && cd "${1:-.haiku-$ARCH}" && pwd)
JOBS=$(nproc 2>/dev/null || echo 4)
REPO=https://renkuos.freemyip.com/repo/$ARCH
say() { printf '\n== %s\n' "$*"; }

# 1. Which Renku build the system repository is at (its page lists the packages)
say "Renku $ARCH repository"
VERSION=$(curl -fsSL "$REPO/" | grep -oE "haiku-r1~[a-z0-9]+_hrev[0-9]+_[0-9]+-1-$ARCH\.hpkg" | head -1 \
	| sed -E "s/^haiku-(.*)-1-$ARCH\.hpkg\$/\1/")
[ -n "$VERSION" ] || { echo "make-sysroot: can't read the package list at $REPO/" >&2; exit 1; }
echo "$VERSION"
if [ -f "$WORK/sysroot/.version" ] && [ "$(cat "$WORK/sysroot/.version")" = "$VERSION" ]; then
	echo "sysroot for $VERSION is already there"; exit 0
fi

# 2. Sources: RenkuOS/Source (the system the packages come from) and Haiku's buildtools
#    at Renku's pin
say "Sources"
[ -d "$WORK/haiku/.git" ] || git clone -q --depth 1 https://github.com/RenkuOS/Source "$WORK/haiku"
BT_REV=$(sed -n 's/^BUILDTOOLS_REV=//p' "$WORK/haiku/.github/toolchain.pin" 2>/dev/null || :)
if [ ! -d "$WORK/buildtools/.git" ]; then
	git init -q "$WORK/buildtools"
	git -C "$WORK/buildtools" fetch -q --depth 1 https://github.com/haiku/buildtools "${BT_REV:-master}"
	git -C "$WORK/buildtools" checkout -q --detach FETCH_HEAD
fi

# 3. Cross toolchain. On arm64, configure insists on an ELF-capable nasm it never uses; a
#    stand-in answers its format query.
mkdir -p "$WORK/bin" "$WORK/generated"
cat > "$WORK/bin/nasm-stub" <<'EOF'
#!/bin/sh
# configure only asks nasm for its ELF formats; arm64 builds never run it
printf '  elf32 \n  elf64 \n'
EOF
chmod +x "$WORK/bin/nasm-stub"
if [ "$ARCH" = arm64 ]; then NASM=$WORK/bin/nasm-stub; else NASM=${HAIKU_NASM:-$(command -v nasm || :)}; fi
[ -n "$NASM" ] || { echo "make-sysroot: x86_64 needs nasm" >&2; exit 1; }
CROSS="$WORK/generated/cross-tools-$ARCH/bin/$TRIPLET-g++"
if [ ! -x "$CROSS" ]; then
	say "Cross toolchain (about 20 minutes)"
	( cd "$WORK/generated" && HAIKU_NASM="$NASM" ../haiku/configure \
		--cross-tools-source ../buildtools --build-cross-tools "$ARCH" -j"$JOBS" )
elif [ ! -f "$WORK/generated/build/BuildConfig" ]; then
	# A compiler copied in (CI: Renku's cross-compiler image): configure around it
	say "Configuring with the existing cross toolchain"
	( cd "$WORK/generated" && HAIKU_NASM="$NASM" HAIKU_REVISION=hrev60072 ../haiku/configure \
		--cross-tools-prefix "$WORK/generated/cross-tools-$ARCH/bin/$TRIPLET-" )
fi

# 4. jam, then Haiku's host tools
say "Host tools"
JAM=$(ls "$WORK"/buildtools/jam/bin.*/jam 2>/dev/null | head -1)
if [ -z "$JAM" ]; then
	make -C "$WORK/buildtools/jam" -j"$JOBS" > /dev/null
	JAM=$(ls "$WORK"/buildtools/jam/bin.*/jam | head -1)
fi
( cd "$WORK/generated" && HAIKU_REVISION=hrev60072 "$JAM" -q -j"$JOBS" '<build>package' '<build>rc' \
	'<build>xres' '<build>addattr' '<build>bfs_shell' > "$WORK/host-tools.log" 2>&1 ) \
	|| { tail -40 "$WORK/host-tools.log"; exit 1; }
T=$(find "$WORK/generated/objects" -type d -path '*/release/tools' | head -1)
# Only these go on PATH: Haiku's host mimeset doesn't recognise cross binaries (it would set
# BEOS:TYPE to application/octet-stream), so it is left out
for t in package/package rc/rc xres addattr/addattr bfs_shell/bfs_shell; do
	ln -sf "$T/$t" "$WORK/bin/$(basename "$t")"
done

# 5. Packages: haiku and haiku_devel from Renku's system repository, the runtime libraries
#    libbe links against (and zlib's headers) from the ports repository
say "Packages"
P="$WORK/packages"
mkdir -p "$P"
for pkg in haiku haiku_devel; do
	f="$pkg-$VERSION-1-$ARCH.hpkg"
	[ -s "$P/$f" ] || curl -fsSL -o "$P/$f" "$REPO/packages/$f"
done
LIST=$(sh "$HERE/ports.sh" gcc_syslibs icu74 zlib zlib_devel)
for f in $LIST; do
	[ -s "$P/$f" ] || sh "$HERE/ports.sh" --fetch "$f" "$P/$f"
done
echo "$LIST"

# 6. Sysroot: the packages extracted as they'd be under /boot/system
say "Sysroot"
rm -rf "$WORK/sysroot"
mkdir -p "$WORK/sysroot"
for f in "$P"/haiku-"$VERSION"-1-$ARCH.hpkg "$P"/haiku_devel-"$VERSION"-1-$ARCH.hpkg; do
	"$WORK/bin/package" extract -C "$WORK/sysroot" "$f"
done
for f in $LIST; do "$WORK/bin/package" extract -C "$WORK/sysroot" "$P/$f"; done
echo "$VERSION" > "$WORK/sysroot/.version"

# 7. env.sh. HAIKU_ARM64 names the toolchain folder on both architectures (the arm64 build
#    came first; the Basilisk scripts read it).
cat > "$WORK/env.sh" <<EOF
# source me: . $WORK/env.sh   — Renku OS $ARCH cross build ($VERSION)
export HAIKU_ARM64="$WORK" HAIKU_CROSS="$WORK" HAIKU_CROSS_ARCH=$ARCH HAIKU_CROSS_TRIPLET=$TRIPLET
export PATH="\$HAIKU_CROSS/generated/cross-tools-$ARCH/bin:\$HAIKU_CROSS/bin:\$PATH"
export HAIKU_ARM64_SYSROOT="\$HAIKU_CROSS/sysroot"
export HAIKU_ARM64_VERSION="$VERSION"
# Kit headers first (-I); the C library's after the compiler's own C++ headers (-idirafter),
# bsd and gnu before posix (posix/features.h is an empty stand-in)
_s=\$HAIKU_ARM64_SYSROOT/develop/headers
_inc=""
for _d in \$(find \$_s/os -mindepth 1 -type d) \$_s/os \$_s/be_apps/Tracker; do _inc="\$_inc -I\$_d"; done
for _d in \$_s/bsd \$_s/gnu \$_s/posix \$_s; do _inc="\$_inc -idirafter \$_d"; done
export CC=$TRIPLET-gcc CXX=$TRIPLET-g++
export HAIKU_CROSS_CFLAGS="--sysroot=\$HAIKU_ARM64_SYSROOT\$_inc"
export HAIKU_CROSS_LDFLAGS="--sysroot=\$HAIKU_ARM64_SYSROOT -B\$HAIKU_ARM64_SYSROOT/develop/lib -L\$HAIKU_ARM64_SYSROOT/develop/lib -L\$HAIKU_ARM64_SYSROOT/lib -Wl,-rpath-link=\$HAIKU_ARM64_SYSROOT/lib"
unset _s _inc _d
EOF
say "done: $ARCH $VERSION"
