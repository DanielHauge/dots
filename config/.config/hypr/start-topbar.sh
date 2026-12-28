#!/bin/sh
# Use one launch slot per compositor, including when falling back to Waybar.
set -eu

config_home=${XDG_CONFIG_HOME:-"$HOME/.config"}
config=$config_home/quickshell/topbar/shell.qml
mode=${1:-auto}

case "$mode" in
    auto|quickshell|waybar) ;;
    *) printf 'Usage: %s [auto|quickshell|waybar]\n' "$0" >&2; exit 2 ;;
esac

if [ "$mode" != waybar ]; then
    qs=$(command -v quickshell || command -v qs || :)
    if [ -n "$qs" ] && [ -r "$config" ] && command -v python3 >/dev/null 2>&1; then
        # A software scene graph avoids loading a GPU renderer for a small, mostly static bar.
        set -- env QT_QUICK_BACKEND="${QT_QUICK_BACKEND:-software}" "$qs" --no-duplicate --path "$config"
    elif [ "$mode" = quickshell ]; then
        printf 'Topbar needs Quickshell, Python 3 and %s\n' "$config" >&2
        exit 1
    else
        set -- waybar
    fi
else
    set -- waybar
fi

exec flock --nonblock --close --conflict-exit-code 0 \
    "${XDG_RUNTIME_DIR:?}/dots-topbar-${HYPRLAND_INSTANCE_SIGNATURE:-${WAYLAND_DISPLAY:?}}.lock" "$@"
