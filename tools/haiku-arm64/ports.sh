#!/bin/sh
# ports.sh: file names and downloads of the ports a Renku OS cross build uses.
#
#   ARCH=arm64|x86_64 sh ports.sh NAME...          the newest NAME-<version>-<rev>-<arch>.hpkg
#   ARCH=arm64|x86_64 sh ports.sh --fetch FILE OUT download FILE to OUT
#
# arm64: Renku's arm64 ports repository (RenkuOSPorts). x86_64: HaikuPorts, the ports
# repository Renku x86_64 is set up with; its package list is read from HaikuDepot's export
# (the repository itself has no browsable index).
set -eu
ARCH=${ARCH:-arm64}
case $ARCH in
arm64) URL=https://renkuos.freemyip.com/repo/renkuosports/arm64 ;;
x86_64) URL=https://eu.hpkg.haiku-os.org/haikuports/master/x86_64/current ;;
*) echo "ports.sh: ARCH must be arm64 or x86_64" >&2; exit 1 ;;
esac
if [ "${1:-}" = --fetch ]; then
	curl -fsSL --retry 3 -o "$3.part" "$URL/packages/$2" && mv "$3.part" "$3"
	exit 0
fi
CACHE=${PORTS_CACHE:-${TMPDIR:-/tmp}/renku-ports-$ARCH.list}
if [ ! -s "$CACHE" ]; then
	if [ "$ARCH" = arm64 ]; then
		curl -fsSL "$URL/" | grep -oE 'packages/[^"]+\.hpkg' | sed 's|packages/||' | sort -u > "$CACHE.part"
	else
		curl -fsSL https://depot.haiku-os.org/__pkg/all-haikuports_x86_64-en.json.gz | gzip -dc \
		| python3 -I -c '
import json, sys
for item in json.load(sys.stdin)["items"]:
    for v in item.get("pkgVersions", []):
        if v.get("architectureCode") not in ("x86_64", "any"):
            continue
        ver = ".".join(str(v[k]) for k in ("major", "minor", "micro") if v.get(k) not in (None, ""))
        if v.get("preRelease"):
            ver += "~" + str(v["preRelease"])
        print("%s-%s-%s-%s.hpkg" % (item["name"], ver, v["revision"], v["architectureCode"]))
' | sort -u > "$CACHE.part"
	fi
	mv "$CACHE.part" "$CACHE"
fi
for name in "$@"; do
	f=$(grep -E "^$name-[0-9][^-]*-[0-9]+-($ARCH|any)\.hpkg\$" "$CACHE" | sort -V | tail -1)
	[ -n "$f" ] || { echo "ports.sh: no $name package for $ARCH at $URL" >&2; exit 1; }
	echo "$f"
done
