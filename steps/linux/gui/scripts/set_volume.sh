#!/bin/sh

# Usage: set_volume.sh <action> [emit_volume_changed] [emit_volume_bar_show]
#   action               - 0 toggles mute, 1 decreases volume, 2 increases volume
#   emit_volume_changed  - 1 (default) emits volumeChanged, updating volume widgets. 0 skips it
#   emit_volume_bar_show - 1 (default) emits volumeBarShow, showing the volume popup. 0 skips it

case "$1" in
  "0")
    pamixer --toggle-mute
    ;;
  "1")
    pamixer --decrease 2 --unmute
    ;;
  "2")
    pamixer --increase 2 --unmute
    ;;
    *)
    exit 1
    ;;
esac

if [ "${2:-1}" != 0 ]; then
    $PAI_SETUP_ROOT/steps/linux/gui/scripts/refresh_statusbar.sh "" "volumeChanged"
fi
if [ "${3:-1}" != 0 ]; then
    $PAI_SETUP_ROOT/steps/linux/gui/scripts/refresh_statusbar.sh "" "volumeBarShow"
fi
