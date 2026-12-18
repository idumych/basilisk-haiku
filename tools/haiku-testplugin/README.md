# NPAPI plugins on Haiku / Renku OS

The Renku OS packages (built with `mozconfig-renku-x86_64` and
`mozconfig-haiku-arm64`) run NPAPI plugins. `mozconfig-haiku`, the Haiku R1/beta6
build, has `--disable-npapi`.

## How it works

- **Process:** a plugin always runs in `plugin-container`, which Basilisk starts
  through the IPC layer, one process per plugin.
- **Windowless only.** Haiku has no native child windows for Gecko, so every plugin
  is windowless: `NPNVSupportsWindowless` is true, `NPPVpluginWindowBool` is
  accepted but ignored, and `NPWindow.window` is NULL. `NPNVToolkit` returns
  `NPNVHaiku`.
- **Drawing:** the plugin draws into the shared-memory image that
  `plugin-container` hands to the browser's image layer. It gets an
  `NPHaikuDrawEvent` in `NPP_HandleEvent` whose `NPHaikuDrawable` points at the
  pixels (`B_RGB32`, or premultiplied `B_RGBA32` for transparent plugins), with the
  rectangle to draw. Call `NPN_InvalidateRect` to be drawn again.
- **Events:** `NPEvent` (in `platform/dom/plugins/base/npapi.h`) carries mouse down,
  up, moved, entered and exited, wheel, key down and up, and focus in and out, with
  Interface Kit buttons, modifiers, raw key codes and UTF-8 `bytes` as in
  `B_KEY_DOWN`. Coordinates are relative to the plugin's top-left corner.
- **Folders,** searched in this order: `MOZ_PLUGIN_PATH`,
  `~/config/settings/Mozilla/plugins`, the browser's own `plugins` folder, then
  `add-ons/mozilla/plugins` in `~/config/non-packaged`, `~/config`,
  `/boot/system/non-packaged` and `/boot/system` (a plugin's package installs into
  the last one). A plugin is a `.so` exporting `NP_Initialize`,
  `NP_GetMIMEDescription` and friends, as on Linux.
- **Defaults** are upstream Basilisk's: plugins are click to play
  (`plugin.default.state` 1), and the Add-ons manager lists them under Plugins.

## The test plugin

`build-nptest.sh` builds UXP's test plugin (`Test Plug-in`, `application/x-test`)
with its Haiku part, `nptest_haiku.cpp`, outside the browser build. It isn't
shipped in the package.

```sh
. <toolchain>/env.sh                          # cross from Linux (tools/haiku-arm64)
sh tools/haiku-testplugin/build-nptest.sh     # writes obj-nptest/libnptest.so
```

On Haiku itself, run the script with gcc and `haiku_devel` installed. Copy
`libnptest.so` into `~/config/non-packaged/add-ons/mozilla/plugins` and open a page
with `<embed type="application/x-test" width="300" height="160">`. It draws a grey
box with a black frame; a blue frame shows it has the keyboard focus, a red square
marks the last click and a green bar appears per key typed. `drawmode="solid"
color="FF00C000"` draws a solid colour. Scripts can call its methods
(`getPaintCount()`, `getLastMouseX()`, `getLastKeyText()`, `getFocusState()`,
`echoString("…")`, `crash()`, …); see `nptest.cpp`.
