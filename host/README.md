# Viewport host helper

`forge-vnc-control.sh` is the typed control channel between the Viewport app
and the machine that owns the desktop (archpc). The app sends one verb and
validated arguments; the helper talks to Hyprland (`hyprctl`) and wayvnc
(`wayvncctl`). It reads and prints no credential.

## Verbs

| Verb | Arguments | Output | Host-changing |
|---|---|---|---|
| `info` | — | discovered instance, display, socket, catalogue | no |
| `monitors` | — | `hyprctl -j monitors` | no |
| `windows` | — | `hyprctl -j clients` | no |
| `vnc-outputs` | — | `wayvncctl -j output-list` | no |
| `vnc-select` | `<output>` | `{ok, output}` after `wayvncctl output-set` | yes |
| `focus` | `<window-selector>` | `{ok, window}` | yes |
| `move` | `<window-selector> <monitor>` | `{ok, window, monitor}` | yes |
| `launch` | `<program-id>` | `{ok, id, command}` | yes |

Read verbs print the host's JSON unchanged. Mutating verbs print a small typed
result. Errors go to stderr as `forge-vnc-control: <verb>: <message>` with exit
2 for usage/validation and 1 for host failures.

A window selector is an address (`0x55...`) or a prefixed selector:
`address:`, `title:`, `class:`, `initialClass:`, `initialTitle:`, `pid:`,
`workspace:`, `monitor:`, `floating:`, `fullscreen:`, `pinned:`, `tag:`.

## Environment

All optional; the defaults are discovered at run time.

- `HYPRLAND_INSTANCE_SIGNATURE` - compositor instance. Unset, every signature
  directory under `/run/user/<uid>/hypr/` is probed and the one that answers
  wins (stale directories from old sessions do not).
- `WAYLAND_DISPLAY` - needed by `wayvncctl`. Unset, it is read from the running
  `wayvnc` process environment.
- `WAYVNC_CTL_SOCKET` - wayvnc control socket. Unset, the first `*vnc-ctl`
  socket in the runtime dir is used.
- `FORGE_VNC_PROGRAMS` - program catalogue, default
  `~/.config/forge-vnc/programs.json` (copy `programs.example.json` there).

Requires `hyprctl`, `wayvncctl` and `jq`.

## Program catalogue

```json
{ "programs": [ { "id": "terminal", "label": "Terminal", "command": "kitty" } ] }
```

`launch <id>` refuses an id that is not in the catalogue, so content can only
launch what the user configured. The command runs through the compositor
(`hl.dsp.exec_cmd`), so window rules apply.

## Measured on archpc (2026-12-23)

Hyprland 0.57.2, two outputs (`DP-1` 1920x1080+0+0, `HDMI-A-2` 1920x1080+1920+0),
12 clients, wayvnc 0.10.2 with control socket `end4pc-vnc-ctl`.

- `info`, `monitors`, `windows`, `vnc-outputs` - exit 0, valid JSON.
- `move 0x... HDMI-A-2` then `move title:<scratch> DP-1` - exit 0 and
  `hyprctl -j clients` showed the scratch window's `monitor` 0 → 1 → 0.
- `focus 0x...` - exit 0. The active-window change is not observable in this
  session context (`hyprctl activewindow` reports no focused window), so only
  the accepted dispatch is measured.
- `launch noop` (`true`) - exit 0; `launch scratch` (a kitty window) - exit 0
  and the window appeared in `hyprctl -j clients`.
- Injection-shaped selectors, an unknown monitor, output and program id, an
  unknown verb and a missing verb - all exit 2, nothing dispatched.

`vnc-select` was not run against a real output: switching the captured output
changes the owner's live desktop. Only its refusal path (unknown output) was
tested; it validates against `vnc-outputs` before calling `output-set`.
