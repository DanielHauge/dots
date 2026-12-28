# Hyprland topbar

One top-edge panel per output, with a shared one-second telemetry collector.
The monitor's active workspace and focused app are followed via Hyprland IPC.
Telemetry stays centered when there is room; smaller outputs drop decoration
and reduce graph widths before compacting the data cells. Hover for details.

## Deploy and switch

- **Required for the new bar:** Arch `quickshell` (tested with 0.3.2 and matching
  Qt 6.12.0), `python`, and standard Arch `util-linux` (`flock`). Quickshell
  must be built against the same Qt version you run; if its launcher warns
  about a mismatch, use a matching package/build rather than downgrading Qt.
- **Integrations:** PipeWire/WirePlumber for audio, UPower for battery reporting,
  D-Bus StatusNotifier for tray apps, and a working NVIDIA driver with
  `libnvidia-ml.so.1` for GPU load. Audio/battery/GPU do not require shell commands
  or third-party Python packages. Non-NVIDIA GPU utilization is unavailable.
- **Fonts:** `adwaita-fonts` and `ttf-jetbrains-mono` are preferred (system sans
  and monospace fallbacks). `ttf-nerd-fonts-symbols-mono` supplies the small
  control icons. All three are already installed on this workstation.

The Arch dotfile installer links directories from `config/.config/` into
`~/.config`. For an already deployed setup, link just the new package if it
doesn't exist yet; don't overwrite an existing Quickshell configuration:

```sh
ln -sT "$HOME/dots/config/.config/quickshell" "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell"
```

Hyprland's startup callback calls `hypr/start-topbar.sh auto`. It chooses
Quickshell if available and linked; otherwise it starts existing Waybar. The
launcher admits only one bar started through it per Hyprland instance. A
configuration reload alone does not run the startup callback.

The launcher defaults to Qt Quick's software renderer to avoid GPU renderer
overhead for this mostly static panel. Set `QT_QUICK_BACKEND=rhi` before launch
to use hardware rendering instead. This does not affect NVML GPU monitoring.

To switch in a running session, first close the **current** bar. If Waybar was
started before this integration, find its PID in `hyprctl -j layers` (look for
the `waybar` namespace), then run `kill -TERM <pid>`. Start the new bar with:

```sh
sh "${XDG_CONFIG_HOME:-$HOME/.config}/hypr/start-topbar.sh" quickshell
```

The command runs in the foreground. To restart Quickshell, stop it from another
terminal with the command below, wait for the foreground launcher to exit, then
rerun the start command. To try Waybar without changing startup, pass `waybar`
instead of `quickshell` after the current bar has exited.

```sh
quickshell kill --path "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/topbar/shell.qml"
```

To make the Waybar fallback permanent, change the last argument on the
`start-topbar.sh` line in `hyprland.lua` from `auto` to `waybar`. All existing
Waybar configuration and scripts remain in place.

## Telemetry settings

Pass optional environment variables to the launcher. For persistent settings,
set them before startup with `hl.env` in `hyprland.lua`.

| Variable | Effect |
| --- | --- |
| `DOTS_TOPBAR_INTERFACE` | One explicit interface instead of an active default-route interface (no VPN/physical double counting). |
| `DOTS_TOPBAR_LINK_MBPS` | Positive reference link capacity in megabits/sec; useful when sysfs does not know the link speed or when WAN capacity is much lower. |
| `DOTS_TOPBAR_DISKS` | Space-separated exact device names, otherwise aggregate physical leaf disks. Don't list overlapping layers such as both a disk and its partition. |
| `DOTS_TOPBAR_OUTPUT` | Optional exact output name; by default the bar appears on all outputs. |

The network indicator is relative to the larger recent directional rate, with
a 30-second decay half-life and a floor of 1% of the reported/configured link
capacity (when known). Link speed is a reference, not a bandwidth limit. Displayed
network and disk rates are raw bytes per second converted to decimal units. RAM
usage is `MemTotal − MemAvailable` so reclaimable memory isn't treated as used.
An em dash means unavailable or warming up after a counter discontinuity, not
zero activity. Disk counters include filesystem writeback and other work on the
selected devices; disk writes aren't equivalent to bytes written by an app.

Run the collector tests from the repository root:

```sh
python3 -B -m unittest discover -s config/.config/quickshell/topbar -p test_collector.py -v
```
