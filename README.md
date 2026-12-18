# Basilisk for Haiku

A community port of the [Basilisk](https://www.basilisk-browser.org/) web browser to
[Haiku](https://www.haiku-os.org/), with a native Haiku user interface (BWindow/BView).
Basilisk's lead developer has
[given the Haiku community permission](https://discuss.haiku-os.org/t/port-basilisk-browser-to-haiku/16046)
to use the official Basilisk branding for this port and to ignore the static-library
requirements. This is not an official Basilisk build.

Basilisk keeps its engine, UXP, in the `platform` submodule. The Haiku changes to it live in
[idumych/uxp-haiku](https://github.com/idumych/uxp-haiku).

## Progress

Basilisk 52.9.0 runs on Renku OS x86_64 and arm64 (and on Haiku R1/beta6 x86_64, which
earlier releases targeted) with the official Basilisk branding; see
[Screenshots](#screenshots) and the [releases](https://github.com/idumych/basilisk-haiku/releases).
Earlier builds: a [local test page](docs/screenshots/test-page-2026-11-22.png) and
[haiku-os.org](docs/screenshots/haiku-os-org-2026-11-22.png) under the old unofficial "Snake" name.

<!-- haiku-progress:begin -->
![Basilisk on Haiku: 10 of 11 milestones](docs/progress-10-11-20261122020511.svg)

Milestones towards a working browser, ticked only with verified evidence ([`tools/milestones.txt`](tools/milestones.txt)):

- [x] configure passes on Haiku R1/beta6 (config.status in the VM: OS_ARCH=Haiku, MOZ_WIDGET_TOOLKIT=haiku)
- [x] every area compiles on its own (per-area objdirs in the VM: js, xpcom, ipc, widget, media/netwerk/toolkit, layout/dom)
- [x] the JavaScript engine runs and passes its tests (js shell: 6,684 of 6,735 jit-test runs pass, 0 unexpected)
- [x] the merged full build compiles without errors (haiku-all build in the VM: every file compiles, 0 compile errors (link errors only))
- [x] libxul links (full haiku-all build in the VM succeeds: libxul.so (89 MB) and the basilisk binary)
- [x] Basilisk starts and stays running (smoke test: the app stays up until killed (smoke test))
- [x] a browser window appears and draws (smoke test screenshot: menu bar, tab strip, address bar and toolbar drawn natively)
- [x] a local web page renders correctly (smoke test page: Unicode text, form controls, scrollbar, PNG, JavaScript (docs/screenshots/test-page-2026-11-22.png))
- [x] an HTTPS site loads (https://www.haiku-os.org loads with a valid certificate (docs/screenshots/haiku-os-org-2026-11-22.png))
- [x] an .hpkg of the real build installs and passes the package checks (basilisk-52.9.0-1-x86_64.hpkg: check-artifact 19/19; installed in the VM, launches from apps/Basilisk and loads https://www.haiku-os.org)
- [ ] the release test plan passes on Haiku R1/beta6

Source coverage, for reference: of the 114 files UXP's Solaris port had to change, 42 now handle Haiku and 71 were reviewed and need nothing ([SOLARIS-AUDIT.md](https://github.com/idumych/basilisk-haiku/blob/haiku-config/SOLARIS-AUDIT.md)). That says the source is adapted, not that the browser works.
<!-- haiku-progress:end -->

## Screenshots

![Basilisk on Haiku showing haiku-os.org over HTTPS](docs/screenshots/haiku-https-haiku-os-org.png)

Basilisk 52.9.0 on Haiku R1/beta6, loading https://www.haiku-os.org over HTTPS.

![The About Basilisk window on Haiku](docs/screenshots/haiku-about-basilisk.png)

The About window with the official Basilisk branding, over the first-run page.

![Basilisk on Renku OS x86_64 showing a local test page](docs/screenshots/renku-x86_64-test-page.png)

Basilisk 52.9.0-3 on Renku OS x86_64 (nightly build00123 in QEMU/KVM), showing the smoke test
page: text, form controls, a scrolling box, a PNG and JavaScript.

![The tab strip on Renku OS x86_64 with two tabs](docs/screenshots/renku-x86_64-two-tabs.png)

Two tabs in 52.9.0-3: the selected tab's curved ends now match its middle (they were lighter
in 52.9.0-2).

![Basilisk on Renku OS arm64 showing example.com over HTTPS](docs/screenshots/renku-arm64-https-example-com.png)

Basilisk 52.9.0-2 on Renku OS arm64 (nightly build00107 in QEMU), loading https://example.com over HTTPS.

## Install

Download the package for your system from the
[releases](https://github.com/idumych/basilisk-haiku/releases) and install it with pkgman:

- Renku OS x86_64: `pkgman install ./basilisk-52.9.0-4-renku-x86_64.hpkg`
- Renku OS arm64: `pkgman install ./basilisk-52.9.0-4-renku-arm64.hpkg` (tested in emulated
  QEMU, not on hardware; no WebGL or spell checking there yet)

For H.264 in WebRTC calls, also install the matching `basilisk_openh264` package (Cisco's
OpenH264 codec, built from source; see [tools/openh264/README.md](tools/openh264/README.md)).
Without it, calls use VP8/VP9.

WebRTC (camera, microphone, peer connections, data channels), input methods with
clause highlighting, and NPAPI plugins (click to play, out of process) work on Renku OS.
Close Basilisk before installing a new version over a running one.

Both packages ship NSPR, NSS, libevent and SQLite (x86_64 also libffi) inside
`apps/Basilisk/lib`, so they need only what a Renku install already has. Haiku R1/beta6
users: 52.9.0-3 and later weren't tested on Haiku; use
[52.9.0-2](https://github.com/idumych/basilisk-haiku/releases/tag/v52.9.0-2).

It is an unofficial community port, not supported by the Basilisk developers.

## Status (November 2026)

| Part | State |
|---|---|
| Build system (`configure`, `cairo-haiku` toolkit, system NSPR/NSS) | **builds** on Haiku R1/beta6: the full browser and its `.hpkg` |
| SpiderMonkey (JS engine) | **builds and runs** on Haiku R1/beta6 x86_64: 6,684 of 6,735 jit-test runs pass (the 15 failures are 5 stale tests, same in every mode); JIT, asm.js, Intl, js-ctypes; time zone and language from Haiku's locale settings |
| XPCOM, mozglue, memory, mfbt | **compiles** on Haiku (not linked yet): xptcall, file and directory services, memory reporters, Tracker/BRoster for reveal and launch |
| IPC (Chromium layer) | **compiles** on Haiku (not linked yet): fork/exec child processes, system libevent, Haiku thread names |
| Native UI (`widget/haiku`, gfx platform) | **compiles** on Haiku (not linked yet): app shell, windows, painting, clipboard, file picker, keyboard; native control look (BControlLook), drag and drop, image clipboard, file filters, multiple screens, basic IME |
| Media, networking, toolkit | **compile** on Haiku (not linked yet): all media decoders, audio through the Media Kit (BSoundPlayer; plays a test tone in the VM), network status from BNetworkRoster, app startup, toolkit components |
| Layout, DOM, parser, image, storage, docshell, editor, intl | **compile** on Haiku (not linked yet) |
| Haiku integration | written, compiles: Command-key shortcuts, Haiku notifications, downloads typed with BEOS:TYPE and META:url, default-browser setting, Tracker icons, single launch, printing via BPrintJob, Noto fonts |
| Media | VP8/VP9/AV1/Opus bundled; H.264/AAC through Haiku's system FFmpeg (libraries load in the VM); WebGL through OSMesa (software) |
| The browser as a whole | **runs**: the `haiku-all` build is released as an `.hpkg` (52.9.0); the rows above describe how each area was first brought up |

## Branches

Work happens on one branch per area, in both repositories:
`haiku-config`, `haiku-js`, `haiku-xpcom`, `haiku-ipc`, `haiku-widget`, `haiku-misc`,
and `haiku-all` merges them all for the full build.
`haiku` is the common base; `master` tracks upstream.

## Building

See [BUILDING-HAIKU.md](https://github.com/idumych/basilisk-haiku/blob/haiku-all/BUILDING-HAIKU.md) on the `haiku-all` branch:
the HaikuPorts packages to install, the mozconfig, the build commands, and the gotchas we hit
(Haiku R1/beta6 x86_64; about 16 GB RAM and 10 GB disk). The release packages are built from the `haiku-all` branch.
The Renku OS packages (x86_64 and arm64) are cross-built on Linux in GitHub Actions
(`.github/workflows/build-basilisk-renku.yml`): see [tools/haiku-arm64/README.md](tools/haiku-arm64/README.md).

Licence: MPL 2.0, as upstream.

---

## Upstream Basilisk README

This is the source code for the Basilisk web browser, an independent browser
derived from Firefox/Mozilla community code. The source tree is laid out in a
"comm-central" style configuration where only the code specific to Basilisk is
kept in this repository.

The shared Unified XUL Platform source code is referenced here as a git
submodule contained in the `platform` directory and is required to build the
application.

## Getting the platform sub-module
`git submodule init && git submodule update`

## Documentation
Start with the [Basilisk codebase guide](docs/codebase.md) for a readable introduction
to the application, its main source files, and how its features fit together.

Also available is the [Basilisk Wiki](https://repo.palemoon.org/Basilisk-Dev/Basilisk/wiki) for information regarding building Basilisk.

## Resources

 * [Basilisk home page](http://www.basilisk-browser.org/)
 * [Basilisk Development Team Code of Conduct](https://repo.palemoon.org/Basilisk-Dev/Basilisk/src/branch/master/CODE_OF_CONDUCT.md)
 * [UXP Code of Conduct, Contributing, and UXP Coding style](https://repo.palemoon.org/MoonchildProductions/UXP/src/branch/master/docs)
