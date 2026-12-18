# Basilisk for Renku OS arm64

Cross-built on an x86_64 Linux host (Renku arm64 has no native toolchain fast enough for
this). Renku arm64 only: the sysroot and the libraries come from Renku's arm64 repositories.

1. Cross toolchain, host tools (`package`, `rc`, `xres`, `addattr`, `bfs_shell`) and a
   Renku arm64 sysroot: `sh tools/haiku-arm64/make-sysroot.sh ~/.cache/haiku-arm64` (from
   the beos-app-platforms tools). Then `. ~/.cache/haiku-arm64/env.sh`.
2. `sh tools/haiku-arm64/make-basilisk-sysroot.sh`: adds the Renku arm64 ports Basilisk
   builds against (`sysroot-basilisk`).
3. `sh tools/haiku-arm64/build-basilisk-deps.sh`: NSPR 4.39, NSS 3.133 and libevent 2.1.13
   (Renku arm64 has no packages for them) into `$HAIKU_ARM64/deps`, from HaikuPorts'
   recipes plus `nspr-4.39-haiku-aarch64.patch`. The package ships them in
   `apps/Basilisk/lib`.
4. Build and package, with Python 3.12 and Info-ZIP `zip` on the host:

       export HAIKU_ARM64=~/.cache/haiku-arm64 MOZCONFIG=$PWD/mozconfig-haiku-arm64
       export BASILISK_ARM64_OBJ=$HAIKU_ARM64/build/basilisk-obj
       python3.12 platform/mach configure && python3.12 platform/mach build
       make -C $BASILISK_ARM64_OBJ package MOZ_DISABLE_PRECOMPILED_STARTUPCACHE=1
       HAIKU_ARCH=arm64 sh packaging/haiku/build-hpkg.sh $BASILISK_ARM64_OBJ dist <revision>

CI: `.github/workflows/build-basilisk-renku.yml` (manual) builds both Renku packages this
way, **arm64 and x86_64**, on GitHub's Ubuntu runners. It takes the cross compiler from
Renku's `ghcr.io/renkuos/cross-compiler` image, then runs the steps above with `ARCH` set.
x86_64 uses `mozconfig-renku-x86_64` and a sysroot from Renku's x86_64 system packages plus
HaikuPorts (the ports repository Renku x86_64 is set up with), including NSPR, NSS and
libevent, which the x86_64 package requires instead of shipping them (`ports.sh` lists and
fetches the ports for either architecture).

Things that bit us:
- Haiku's kit headers must be system directories (`-isystem`), searched after the build's
  own `-I`: `os/media/MediaDecoder.h` hides Mozilla's `MediaDecoder.h` otherwise. Only the
  directories Haiku's gcc searches: `os/drivers/pcmcia/memory.h` hides `<memory.h>`.
- The include flags go in `CC`/`CXX`: configure's header checks don't pass `CFLAGS`, and
  without them `HAVE_STDINT_H` and friends come out unset.
- `--disable-gold` (configure otherwise links with the host's x86 `ld.gold`), and the target
  `ar`, `ranlib`, `strip`, `objcopy` set explicitly.
- The host `xres` needs absolute paths, or it replaces the executable with the resources
  alone. Cosmoe/Hokku installs another `xres` in `/usr/bin`; keep `$HAIKU_ARM64/bin` first.
