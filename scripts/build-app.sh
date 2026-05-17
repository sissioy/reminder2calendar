#!/bin/sh
set -eu

app_path="build/ReminderCalendarSync.app"
contents_path="$app_path/Contents"
macos_path="$contents_path/MacOS"

mkdir -p "$macos_path"

swiftc reminder-calendar-sync.swift -o "$macos_path/reminder-calendar-sync"
cp Info.plist "$contents_path/Info.plist"

if [ -f config.txt ]; then
  cp config.txt "$macos_path/config.txt"
fi

codesign --force --deep --sign - "$app_path"

echo "$app_path"
