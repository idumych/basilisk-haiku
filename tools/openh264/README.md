# OpenH264 for Basilisk on Renku OS / Haiku

Basilisk's WebRTC has VP8, VP9 and Opus built in. **H.264** in calls comes from Cisco's
OpenH264 codec, loaded as a Gecko media plugin (GMP) in `plugin-container`. Firefox
downloads Cisco's own build of it; Cisco builds none for Haiku, so this port builds it
from source and ships it as a separate package, `basilisk_openh264`, next to Basilisk's
(CI builds both for x86_64 and arm64). Basilisk works without it: calls then use VP8 or
VP9, and services that insist on H.264 won't send or receive video.

    pkgman install ./basilisk_openh264-2.7.0-1-x86_64.hpkg

## Licensing

- OpenH264's source code is BSD-2-Clause; the package includes the licence
  (`documentation/packages/basilisk_openh264/LICENSE`, and next to the plugin).
- H.264 is covered by patents (the Via LA, formerly MPEG LA, AVC pool). Cisco pays the
  royalties only for the binaries Cisco itself builds and distributes. This package is
  built from source, so **Cisco's patent licence doesn't cover it**, the same as the
  H.264 decoders that Haiku (FFmpeg) and Linux distributions ship.

## Build

On Renku OS / Haiku (x86_64), with Basilisk's source and its `platform` submodule:

    pkgman install gcc make nasm curl git
    sh tools/openh264/build-openh264-gmp.sh ~/openh264-gmp

Or cross-built on Linux with the Renku cross toolchain, as CI does (x86_64 needs `nasm` on the host;
arm64 doesn't):

    . ~/.cache/haiku-arm64/env.sh          # from tools/haiku-arm64/make-sysroot.sh
    sh tools/openh264/build-openh264-gmp.sh out

It fetches OpenH264 2.7.0 from GitHub (checked against its SHA-256), applies two patches
and builds the plugin against the GMP headers of the Basilisk source tree
(`platform/dom/media/gmp/gmp-api`; set `GMP_API` to use others):

- `openh264-2.7.0-haiku.patch`: CPU count through `sysconf()`, no `sys/sysctl.h`, no
  `pthread_attr_setscope()`.
- `openh264-2.7.0-gmp-api-v33.patch`: OpenH264 2.7.0's plugin code is written for
  Firefox 135's GMP API, but UXP has the older one (API version 33, as Firefox 39-52).
  The plugin already checks the version Firefox reports and only uses the newer fields
  from version 34 on; UXP always reports 33 (its IPC code rejects anything else), so
  the patch compiles those branches out. Nothing changes for UXP.
- `platform-haiku.mk`: OpenH264's Makefile platform file for Haiku.

The result is `gmp-gmpopenh264/2.7.0/` with `libgmpopenh264.so`, `gmpopenh264.info` and
`LICENSE`.

## Install

Copy the `gmp-gmpopenh264` folder into a `GeckoMediaPlugins` folder in one of these, and
restart Basilisk:

| Folder | For |
|---|---|
| `~/config/non-packaged/add-ons/GeckoMediaPlugins/` | you (recommended) |
| `~/config/add-ons/GeckoMediaPlugins/` | you (packages) |
| `/boot/system/non-packaged/add-ons/GeckoMediaPlugins/` | all users |
| `/boot/system/add-ons/GeckoMediaPlugins/` | all users (packages) |

    mkdir -p ~/config/non-packaged/add-ons/GeckoMediaPlugins
    cp -R ~/openh264-gmp/gmp-gmpopenh264 ~/config/non-packaged/add-ons/GeckoMediaPlugins/

Basilisk takes the first of these folders that has a version, and in it the highest
version. One installed in the profile (`<profile>/gmp-gmpopenh264/<version>`, with the
pref `media.gmp-gmpopenh264.version`), as on other systems, comes before all of them.

`--package` also makes `basilisk_openh264-2.7.0-<rev>-<arch>.hpkg` (`PKG_REVISION`,
default 1), the package CI builds: it installs the plugin into
`/boot/system/add-ons/GeckoMediaPlugins/`.

## Check

- **Add-ons → Plugins** lists "OpenH264 Video Codec (built from source)" with
  the version, and so does `about:plugins` with its folder. The Plugins category is
  hidden when there is no plugin. "Never activate" there turns it off.
- In a call, `about:webrtc` shows `H264` for the video stream (when the other side
  offers or accepts it), and `plugin-container` runs while the call does.
- Logging: set `media.gmp.log.dump` to true and `media.gmp.log.level` to 0, and run
  Basilisk from Terminal.

Mozilla's update check for media plugins stays off on Haiku
(`media.gmp-manager.updateEnabled` is false): it would only offer Cisco's Linux,
Windows and macOS binaries.
