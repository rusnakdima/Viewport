# Changelog

All notable changes to Viewport are documented here.

## [Unreleased]

First release: `v0.1.0`.

### Added
- Viewport Forge thin shell (`com.tcs.viewport`): remote-desktop screens are
  JSON content served by the Forge hub.
- Typed host control helper `host/forge-vnc-control.sh` (Hyprland `hyprctl`,
  wayvnc `wayvncctl`; JSON output, no credential read or printed).
- Packaging assets: desktop entry, icons, Linux/macOS launcher, Android
  resources.
- Release pipeline: `.github/workflows/release.yml` calls forge-ci
  `app-release.yml@v1.19`; engine refs pinned in `ci/pinned-refs.env`.
