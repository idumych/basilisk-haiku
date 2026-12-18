#!/bin/sh
# build-nptest.sh [OUTDIR] - build UXP's NPAPI test plugin ("Test Plug-in",
# application/x-test) for Haiku / Renku OS, outside the browser build.
#
# It's for testing plugin support (see README.md here); it isn't part of the
# Basilisk package. Run it from the Basilisk checkout:
#   - natively on Haiku/Renku (needs gcc and haiku_devel), or
#   - cross from Linux after sourcing the cross toolchain's env.sh
#     (tools/haiku-arm64/README.md), which sets CXX and HAIKU_CROSS_CFLAGS /
#     HAIKU_CROSS_LDFLAGS.
# Writes OUTDIR/libnptest.so (default: obj-nptest). Install it into one of the
# plugin folders, e.g. ~/config/non-packaged/add-ons/mozilla/plugins.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/../.." && pwd)
src=$top/platform/dom/plugins/test/testplugin
out=${1:-$top/obj-nptest}
mkdir -p "$out/inc"

# nptest.h includes mozilla-config.h; the plugin only needs the platform.
cat > "$out/inc/mozilla-config.h" <<'CFG'
#ifndef MOZILLA_CONFIG_H
#define MOZILLA_CONFIG_H
#define XP_UNIX 1
#define XP_HAIKU 1
#define MOZ_ENABLE_NPAPI 1
#endif
CFG
# mfbt's headers (and IntentionalCrash.h) are included as "mozilla/...".
rm -rf "$out/inc/mozilla"; mkdir -p "$out/inc/mozilla"
for h in "$top"/platform/mfbt/*.h "$top/platform/xpcom/glue/IntentionalCrash.h"; do
	ln -s "$h" "$out/inc/mozilla/"
done

if [ "$(uname -s)" = Haiku ]; then
	: "${CXX:=g++}"
	cflags=""; ldflags=""
else
	: "${CXX:?source the cross toolchain env.sh first}"
	cflags=${HAIKU_CROSS_CFLAGS:-}; ldflags=${HAIKU_CROSS_LDFLAGS:-}
fi

# shellcheck disable=SC2086
$CXX -std=gnu++17 -O2 -fPIC -shared -fvisibility=default -Wno-write-strings \
	$cflags -I"$out/inc" -I"$top/platform/dom/plugins/base" -I"$src" \
	"$src/nptest.cpp" "$src/nptest_utils.cpp" "$src/nptest_name.cpp" \
	"$src/nptest_haiku.cpp" \
	$ldflags -o "$out/libnptest.so"
echo "built $out/libnptest.so"
