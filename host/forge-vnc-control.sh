#!/usr/bin/env bash
# forge-vnc-control.sh - the typed JSON control helper of the Viewport app.
#
# One verb per line, JSON on stdout, errors on stderr with a non-zero exit.
# It runs on the machine that owns the compositor and the VNC server (archpc):
# the app never interpolates shell strings from content, it only sends a verb
# and its validated arguments.
#
# Verbs:
#   info                       discovered host facts (no secrets)
#   monitors                   hyprctl -j monitors
#   windows                    hyprctl -j clients
#   vnc-outputs                wayvncctl -j output-list
#   vnc-select <output>        switch the captured output (host-changing)
#   focus <window-selector>    focus a window (host-changing)
#   move <window-selector> <monitor>
#                              move a window to a monitor (host-changing)
#   launch <program-id>        run a catalogue program (host-changing)
#
# A window selector is an address (`0x55...`) or a prefixed selector
# (`title:...`, `class:...`, `initialClass:...`, `initialTitle:...`,
# `pid:...`, `workspace:...`, `monitor:...`).
#
# Environment (all optional):
#   HYPRLAND_INSTANCE_SIGNATURE  compositor instance; probed when unset
#   WAYLAND_DISPLAY             needed by wayvncctl; probed from wayvnc when unset
#   WAYVNC_CTL_SOCKET           wayvnc control socket; discovered when unset
#   FORGE_VNC_PROGRAMS          program catalogue
#                               (default: ~/.config/forge-vnc/programs.json)
#
# Requires: hyprctl, wayvncctl, jq. No credential is read or printed.
set -euo pipefail

PROG=forge-vnc-control
VERSION=0.1.0
uid=$(id -u)
runtime_dir=${XDG_RUNTIME_DIR:-/run/user/$uid}
programs_file=${FORGE_VNC_PROGRAMS:-$HOME/.config/forge-vnc/programs.json}

die() { # <exit code> <verb> <message>
  local code=$1 verb=$2
  shift 2
  printf '%s: %s: %s\n' "$PROG" "$verb" "$*" >&2
  exit "$code"
}

need() { # <verb> <tool>
  command -v "$2" >/dev/null 2>&1 || die 1 "$1" "missing tool '$2' on this host"
}

# ---------------------------------------------------------------------------
# Discovery
# ---------------------------------------------------------------------------

# The live compositor instance: the environment first, then each signature
# directory under the runtime dir, kept only if hyprctl answers on it. Stale
# signature directories from old sessions are common; asking is the test.
discover_hypr() {
  if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] \
    && HYPRLAND_INSTANCE_SIGNATURE=$HYPRLAND_INSTANCE_SIGNATURE hyprctl -j monitors >/dev/null 2>&1; then
    printf '%s' "$HYPRLAND_INSTANCE_SIGNATURE"
    return 0
  fi
  local dir sig
  for dir in "$runtime_dir"/hypr/*/; do
    [[ -d $dir ]] || continue
    sig=$(basename "$dir")
    if HYPRLAND_INSTANCE_SIGNATURE=$sig hyprctl -j monitors >/dev/null 2>&1; then
      printf '%s' "$sig"
      return 0
    fi
  done
  return 1
}

# The control socket of the running wayvnc: the environment first, then the
# first *vnc-ctl socket in the runtime dir.
discover_vnc_socket() {
  if [[ -n ${WAYVNC_CTL_SOCKET:-} ]]; then
    printf '%s' "$WAYVNC_CTL_SOCKET"
    return 0
  fi
  local path
  for path in "$runtime_dir"/*vnc-ctl; do
    [[ -S $path ]] || continue
    printf '%s' "$path"
    return 0
  done
  return 1
}

# wayvncctl needs the compositor's WAYLAND_DISPLAY. The running wayvnc's own
# environment names it; a terminal's WAYLAND_DISPLAY is the fallback.
discover_wayland() {
  if [[ -n ${WAYLAND_DISPLAY:-} ]]; then
    printf '%s' "$WAYLAND_DISPLAY"
    return 0
  fi
  local pid value
  for pid in $(pgrep -x wayvnc 2>/dev/null || true); do
    value=$(tr '\0' '\n' <"/proc/$pid/environ" 2>/dev/null | sed -n 's/^WAYLAND_DISPLAY=//p' | head -n 1)
    if [[ -n $value ]]; then
      printf '%s' "$value"
      return 0
    fi
  done
  printf 'wayland-1'
}

# The compositor half of every verb, with the discovered instance installed.
hypr() {
  local sig
  sig=$(discover_hypr) || die 1 "$verb" "no running Hyprland instance answered (set HYPRLAND_INSTANCE_SIGNATURE)"
  HYPRLAND_INSTANCE_SIGNATURE=$sig hyprctl "$@"
}

# The VNC half of every verb, with the discovered socket and display.
vnc() {
  local socket display
  socket=$(discover_vnc_socket) || die 1 "$verb" "no wayvnc control socket found (set WAYVNC_CTL_SOCKET)"
  display=$(discover_wayland)
  WAYLAND_DISPLAY=$display wayvncctl -S "$socket" "$@"
}

# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------

# A window selector: an address or a prefixed selector over a safe alphabet.
# The alphabet excludes quotes, backslashes, brackets and parentheses, so the
# selector cannot leave the Lua string literal it is placed in.
valid_selector() {
  [[ $1 =~ ^(address|title|class|initialClass|initialTitle|pid|workspace|monitor|floating|fullscreen|pinned|tag):[A-Za-z0-9\ ._:/#=-]+$ ]] \
    || [[ $1 =~ ^0x[0-9a-fA-F]+$ ]]
}

# A monitor name from the host's own list.
valid_monitor() {
  hypr -j monitors | jq -e --arg name "$1" 'any(.[]; .name == $name)' >/dev/null 2>&1
}

# A wayvnc output from the host's own list.
valid_output() {
  vnc -j output-list | jq -e --arg name "$1" 'any(.[]; .name == $name)' >/dev/null 2>&1
}

# One Lua double-quoted string literal for an arbitrary command. Control
# characters become decimal escapes; backslash and quote are escaped.
lua_string() {
  local text=$1 out='' ch code i
  for ((i = 0; i < ${#text}; i++)); do
    ch=${text:i:1}
    case $ch in
      '\') out+='\\' ;;
      '"') out+='\"' ;;
      $'\n') out+='\n' ;;
      $'\r') out+='\r' ;;
      $'\t') out+='\t' ;;
      *)
        printf -v code '%d' "'$ch"
        if ((code < 32 || code == 127)); then
          printf -v ch '\\%03d' "$code"
        fi
        out+=$ch
        ;;
    esac
  done
  printf '"%s"' "$out"
}

# ---------------------------------------------------------------------------
# Verbs
# ---------------------------------------------------------------------------

verb=${1:-}
[[ -n $verb ]] || die 2 usage "missing verb (info|monitors|windows|vnc-outputs|vnc-select|focus|move|launch)"
shift || true

case $verb in
  info)
    need "$verb" hyprctl
    need "$verb" wayvncctl
    sig=$(discover_hypr || true)
    socket=$(discover_vnc_socket || true)
    jq -n \
      --arg helper "$PROG" --arg version "$VERSION" \
      --arg host "$(hostname)" --arg kernel "$(uname -r)" \
      --arg hyprland "$sig" --arg wayland "$(discover_wayland)" \
      --arg vnc_socket "$socket" --arg programs "$programs_file" \
      '{ok: true, helper: $helper, version: $version, host: $host, kernel: $kernel,
        hyprland_instance: $hyprland, wayland_display: $wayland,
        wayvnc_socket: $vnc_socket, programs_catalogue: $programs}'
    ;;
  monitors)
    need "$verb" hyprctl
    hypr -j monitors
    ;;
  windows)
    need "$verb" hyprctl
    hypr -j clients
    ;;
  vnc-outputs)
    need "$verb" wayvncctl
    vnc -j output-list
    ;;
  vnc-select)
    need "$verb" wayvncctl
    output=${1:-}
    [[ -n $output ]] || die 2 "$verb" "usage: $PROG vnc-select <output>"
    valid_output "$output" || die 2 "$verb" "unknown output '$output' (see vnc-outputs)"
    # The server's own confirmation is not JSON; the typed answer below is.
    vnc output-set "$output" >/dev/null
    jq -n --arg output "$output" '{ok: true, verb: "vnc-select", output: $output}'
    ;;
  focus)
    need "$verb" hyprctl
    selector=${1:-}
    [[ -n $selector ]] || die 2 "$verb" "usage: $PROG focus <window-selector>"
    valid_selector "$selector" || die 2 "$verb" "invalid window selector '$selector'"
    [[ $selector == 0x* ]] && selector="address:$selector"
    hypr dispatch "hl.dsp.focus({window=$(lua_string "$selector")})" >/dev/null
    jq -n --arg window "$selector" '{ok: true, verb: "focus", window: $window}'
    ;;
  move)
    need "$verb" hyprctl
    selector=${1:-}
    monitor=${2:-}
    [[ -n $selector && -n $monitor ]] || die 2 "$verb" "usage: $PROG move <window-selector> <monitor>"
    valid_selector "$selector" || die 2 "$verb" "invalid window selector '$selector'"
    [[ $selector == 0x* ]] && selector="address:$selector"
    valid_monitor "$monitor" || die 2 "$verb" "unknown monitor '$monitor' (see monitors)"
    hypr dispatch "hl.dsp.window.move({window=$(lua_string "$selector"), monitor=$(lua_string "$monitor")})" >/dev/null
    jq -n --arg window "$selector" --arg monitor "$monitor" \
      '{ok: true, verb: "move", window: $window, monitor: $monitor}'
    ;;
  launch)
    need "$verb" hyprctl
    id=${1:-}
    [[ -n $id ]] || die 2 "$verb" "usage: $PROG launch <program-id>"
    [[ -f $programs_file ]] || die 1 "$verb" "no program catalogue at '$programs_file' (copy programs.example.json there)"
    command=$(jq -r --arg id "$id" '.programs[] | select(.id == $id) | .command' "$programs_file" | head -n 1)
    [[ -n $command ]] || die 2 "$verb" "unknown program id '$id' (not in $programs_file)"
    hypr dispatch "hl.dsp.exec_cmd($(lua_string "$command"))" >/dev/null
    jq -n --arg id "$id" --arg command "$command" \
      '{ok: true, verb: "launch", id: $id, command: $command}'
    ;;
  *)
    die 2 usage "unknown verb '$verb' (info|monitors|windows|vnc-outputs|vnc-select|focus|move|launch)"
    ;;
esac
