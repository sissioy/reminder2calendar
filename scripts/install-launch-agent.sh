#!/bin/sh
set -eu

project_path="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
label="com.local.reminder-calendar-sync"
domain="gui/$(id -u)"
agent_directory="$HOME/Library/LaunchAgents"
agent_path="$agent_directory/$label.plist"
binary_path="$project_path/build/ReminderCalendarSync.app/Contents/MacOS/reminder-calendar-sync"

(
  cd "$project_path"
  scripts/build-app.sh
)

mkdir -p "$agent_directory"
cp "$project_path/launchd/$label.plist" "$agent_path"
plutil -replace ProgramArguments.0 -string "$binary_path" "$agent_path"
plutil -lint "$agent_path"

launchctl bootout "$domain/$label" 2>/dev/null || true
launchctl bootstrap "$domain" "$agent_path"
launchctl enable "$domain/$label"
launchctl kickstart -k "$domain/$label"

echo "$agent_path"
