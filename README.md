# Viewport

Remote desktop for your Linux machine: watch and drive the desktop that owns
the screen (archpc) from anywhere, through a typed control channel instead of
shell strings.

Bundle id: `com.tcs.viewport` · Platforms: desktop (Linux, macOS, Windows) and
an optional server-rendered web mode.

Viewport is a Forge thin shell: the `viewport` crate only boots the bundle
(`forge::start("com.tcs.viewport")`), and every screen, model and chain is
JSON content served by the Forge hub (`Schemas`), read through `nosql_orm`.

## The host helper

`host/forge-vnc-control.sh` is the typed control channel between the app and
the machine that owns the compositor and the VNC server. The app sends one
verb and validated arguments; the helper talks to Hyprland (`hyprctl`) and
wayvnc (`wayvncctl`) and prints JSON. It reads and prints no credential. See
[`host/README.md`](host/README.md) for the verb table.

## Packaging

`packaging/` carries the per-platform assets: the desktop entry, icons
(`.png`, `.svg`, `.ico`, `.icns`), the Linux/macOS launcher and the Android
resources. Launcher icons live with the app, never inside the engine.
