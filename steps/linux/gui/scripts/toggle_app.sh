#!/bin/sh

# Starts an app if it's not running, kills it otherwise. Usage: toggle_app.sh <app>

app="$1"
[ -z "$app" ] && echo "Usage: $0 <app>" >&2 && exit 1

if pgrep -x "$app" >/dev/null; then
    pkill -9 -x "$app"
else
    setsid -f "$app" >/dev/null 2>&1
fi
