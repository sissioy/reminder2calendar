# Reminder Calendar Sync

Lightweight AppleScript watcher that syncs newly completed Apple Reminders into Apple Calendar.

When you complete a reminder after the watcher starts, it creates a Calendar event:

- End time: the reminder completion time.
- Start time: 30 minutes before completion.
- Calendar: configured in `config.txt`.
- Notes: includes the reminder body only. Empty body creates empty notes.

Only reminders in the configured Reminders list trigger automation. The watcher ignores reminders completed before it starts.

## Requirements

- macOS with Apple Reminders and Apple Calendar.
- Automation permissions for the process running `osascript`.

The first run may prompt for permission to control Reminders and Calendar.

## Configure

Copy the example config and edit it for your local setup:

```sh
cp config.example.txt config.txt
```

`config.txt` is ignored by git.

```text
calendarName=Target Calendar
reminderListName=Target Reminder List
pollSeconds=5
durationMinutes=30
```

## Run Manually

First diagnose access and exact list/calendar names:

```sh
osascript reminder-calendar-sync.applescript diagnose
```

Then verify Calendar writing independently:

```sh
osascript reminder-calendar-sync.applescript test-calendar
```

Then start the watcher:

```sh
osascript reminder-calendar-sync.applescript
```

Keep that terminal session open. Create or leave an open reminder in the configured Reminders list, then complete it after the watcher has started. Historical completed reminders are ignored. The terminal should log `Detected completed reminder`, then `Created calendar event`.

If it hangs or fails, open **System Settings > Privacy & Security > Automation** and allow Terminal or `osascript` to control Reminders and Calendar.

## Install launchd Job

Edit `launchd/com.local.reminder-calendar-sync.plist` and replace:

```text
/ABSOLUTE/PATH/TO/reminder-calendar-sync.applescript
```

with the absolute path to your local script.

Install:

```sh
mkdir -p ~/Library/LaunchAgents
cp launchd/com.local.reminder-calendar-sync.plist ~/Library/LaunchAgents/
launchctl load ~/Library/LaunchAgents/com.local.reminder-calendar-sync.plist
launchctl start com.local.reminder-calendar-sync
```

Uninstall:

```sh
launchctl unload ~/Library/LaunchAgents/com.local.reminder-calendar-sync.plist
rm ~/Library/LaunchAgents/com.local.reminder-calendar-sync.plist
```

Logs:

```sh
tail -f /tmp/reminder-calendar-sync.out.log
tail -f /tmp/reminder-calendar-sync.err.log
```

After changing the script or config, restart the launchd job:

```sh
launchctl unload ~/Library/LaunchAgents/com.local.reminder-calendar-sync.plist
launchctl load ~/Library/LaunchAgents/com.local.reminder-calendar-sync.plist
launchctl start com.local.reminder-calendar-sync
```

## Behavior

- Polls Reminders every 5 seconds by default.
- Only watches the configured Reminders list.
- Only syncs reminders that become completed after the watcher starts.
- Creates fixed 30-minute Calendar events ending at the completion time.
- Keeps an in-memory watch list of open reminder IDs for the current run.
- Does not edit or delete Calendar events after creation.

## Validate

```sh
osacompile -o /tmp/reminder-calendar-sync.scpt reminder-calendar-sync.applescript
plutil -lint launchd/com.local.reminder-calendar-sync.plist
```
