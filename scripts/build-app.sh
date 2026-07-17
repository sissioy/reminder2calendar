#!/bin/sh
set -eu

app_path="build/ReminderCalendarSync.app"
contents_path="$app_path/Contents"
macos_path="$contents_path/MacOS"

swift build --configuration release --product reminder-calendar-sync
binary_path="$(swift build --configuration release --show-bin-path)/reminder-calendar-sync"

mkdir -p "$macos_path"

cp "$binary_path" "$macos_path/reminder-calendar-sync"
cp Info.plist "$contents_path/Info.plist"

if [ -f config.txt ]; then
  cp config.txt "$macos_path/config.txt"
fi

codesign --force --deep --sign - "$app_path"

echo "$app_path"
