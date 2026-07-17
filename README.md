# Reminder Calendar Sync

Lightweight EventKit hook that syncs newly completed Apple Reminders into Apple Calendar.

When you complete a reminder after the watcher starts, it creates a Calendar event:

- End time: the reminder completion time.
- Start time: 30 minutes before completion.
- Calendar: configured in `config.txt`.
- Notes: includes the reminder body only. Empty body creates empty notes.

Only reminders in the configured Reminders list trigger automation. The watcher ignores reminders completed before it starts.

The app runs as an invisible background agent with no Dock or menu bar icon. It waits for EventKit change notifications and does not poll while idle. Changes are debounced for one second before syncing.

## Requirements

- macOS with Apple Reminders and Apple Calendar.
- Reminders and Calendar permissions for the process running the watcher.

The first run may prompt for permission to access Reminders and Calendar.

## Configure

Copy the example config and edit it for your local setup:

```sh
cp config.example.txt config.txt
```

`config.txt` is ignored by git.

```text
calendarName=Target Calendar
reminderListName=Target Reminder List
durationMinutes=30
```

## Build

Compile the watcher:

```sh
scripts/build-app.sh
```

Run the automated tests:

```sh
swift test
```

## Run Manually

First diagnose access and exact list/calendar names:

```sh
open -W build/ReminderCalendarSync.app --args diagnose
```

Then verify Calendar writing independently:

```sh
build/ReminderCalendarSync.app/Contents/MacOS/reminder-calendar-sync test-calendar
```

Then start the watcher:

```sh
build/ReminderCalendarSync.app/Contents/MacOS/reminder-calendar-sync
```

Keep that terminal session open. Create or leave an open reminder in the configured Reminders list, then complete it after the watcher has started. Historical completed reminders are ignored. The terminal should log `Detected completed reminder`, then `Created calendar event`.

Completions synced from another Apple device are handled after they reach this Mac. If EventKit reports a completed reminder without a completion date, the watcher uses the time it first detects the completion.

If permission prompts do not appear, open **System Settings > Privacy & Security > Calendars** and **Reminders**, then allow Reminder Calendar Sync to access both.

## Install launchd Job

Build, install, and start the user LaunchAgent:

```sh
scripts/install-launch-agent.sh
```

The watcher starts automatically after you log in. A user LaunchAgent is required because EventKit permissions belong to the logged-in user.

Uninstall:

```sh
launchctl bootout gui/$(id -u)/com.local.reminder-calendar-sync
rm ~/Library/LaunchAgents/com.local.reminder-calendar-sync.plist
```

Logs:

```sh
tail -f /tmp/reminder-calendar-sync.out.log
tail -f /tmp/reminder-calendar-sync.err.log
```

After changing the watcher or config, rebuild and restart the launchd job:

```sh
scripts/install-launch-agent.sh
```

## Behavior

- Uses EventKit change notifications instead of polling.
- Coalesces bursts of notifications with a one-second debounce.
- Only watches the configured Reminders list.
- Only syncs reminders that become completed after the watcher starts.
- Creates Calendar events using the configured duration and the reminder completion time.
- Keeps in-memory baseline, retry, and deduplication state for the current run.
- Runs without a Dock or menu bar icon.
- Does not edit or delete Calendar events after creation.

## Validate

```sh
swift test
scripts/build-app.sh
sh -n scripts/install-launch-agent.sh
plutil -lint launchd/com.local.reminder-calendar-sync.plist
codesign --verify --deep --strict build/ReminderCalendarSync.app
```
