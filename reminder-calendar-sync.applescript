use scripting additions

property calendarName : "Target Calendar"
property reminderListName : "Target Reminder List"
property pollSeconds : 5
property durationMinutes : 30
property watchedOpenIds : {}
property missingListLogged : false

on run argv
	loadConfig()
	
	if (count of argv) is greater than 0 then
		if item 1 of argv is "diagnose" then
			diagnose()
			return
		end if
		
		if item 1 of argv is "test-calendar" then
			testCalendarCreate()
			return
		end if
	end if
	
	initializeWatchedOpenIds()
	log "Reminder Calendar Sync started. Watching Reminders list: " & (my reminderListName)
	log "Watching " & ((count of my watchedOpenIds) as text) & " open reminders. Completed reminders before startup are ignored."
	
	repeat
		try
			syncNewlyCompletedReminders()
		on error errorMessage number errorNumber
			log "Sync error " & errorNumber & ": " & errorMessage
		end try
		
		delay pollSeconds
	end repeat
end run

on loadConfig()
	set configPath to (my scriptDirectory()) & "config.txt"
	
	try
		set catCommand to "/bin/cat " & quoted form of configPath
		set configText to run script ("do shell script " & quote & my escapeAppleScriptString(catCommand) & quote)
	on error
		log "No config.txt found. Using script defaults."
		return
	end try
	
	repeat with configLine in paragraphs of configText
		set lineText to configLine as text
		if lineText is not "" and lineText does not start with "#" then
			set oldDelimiters to AppleScript's text item delimiters
			set AppleScript's text item delimiters to "="
			set lineParts to text items of lineText
			set AppleScript's text item delimiters to oldDelimiters
			
			if (count of lineParts) is greater than or equal to 2 then
				set configKey to item 1 of lineParts
				set configValue to my joinList(items 2 thru -1 of lineParts, "=")
				
				if configKey is "calendarName" then
					set my calendarName to configValue
				else if configKey is "reminderListName" then
					set my reminderListName to configValue
				else if configKey is "pollSeconds" then
					set my pollSeconds to configValue as integer
				else if configKey is "durationMinutes" then
					set my durationMinutes to configValue as integer
				end if
			end if
		end if
	end repeat
end loadConfig

on scriptDirectory()
	set scriptPath to POSIX path of (path to me)
	set oldDelimiters to AppleScript's text item delimiters
	set AppleScript's text item delimiters to "/"
	set pathParts to text items of scriptPath
	set AppleScript's text item delimiters to oldDelimiters
	
	if (count of pathParts) is less than 2 then return "./"
	
	set dirParts to items 1 thru -2 of pathParts
	return "/" & my joinList(items 2 thru -1 of dirParts, "/") & "/"
end scriptDirectory

on diagnose()
	set targetListName to my reminderListName
	set targetCalendarName to my calendarName
	set foundTargetList to false
	
	log "Diagnose: target Reminders list = " & targetListName
	log "Diagnose: target Calendar = " & targetCalendarName
	
	try
		tell application "Reminders"
			set listNames to {}
			repeat with reminderList in lists
				set currentListName to name of reminderList as text
				set listNames to listNames & {currentListName}
				
				if currentListName is equal to targetListName then
					set foundTargetList to true
					set completedCount to 0
					set openCount to 0
					set rawCount to count of reminders of reminderList
					set sampleCount to 0
					
					repeat with reminderItem in reminders of reminderList
						try
							set sampleCount to sampleCount + 1
							if sampleCount is less than or equal to 5 then
								try
									log "Diagnose: sample reminder title = " & (name of reminderItem as text)
								on error sampleTitleError number sampleTitleNumber
									log "Diagnose: sample title failed (" & sampleTitleNumber & "): " & sampleTitleError
								end try
							end if
							
							if completed of reminderItem is true then
								set completedCount to completedCount + 1
							else
								set openCount to openCount + 1
							end if
						on error itemErrorMessage number itemErrorNumber
							log "Diagnose: reminder property read failed (" & itemErrorNumber & "): " & itemErrorMessage
						end try
					end repeat
					
					log "Diagnose: found target list. raw=" & (rawCount as text) & ", open=" & (openCount as text) & ", completed=" & (completedCount as text)
				end if
			end repeat
			
			log "Diagnose: Reminders lists = " & my joinList(listNames, ", ")
		end tell
		
		if foundTargetList is false then
			log "Diagnose: target Reminders list NOT found"
		end if
	on error errorMessage number errorNumber
		log "Diagnose: Reminders access failed (" & errorNumber & "): " & errorMessage
	end try
	
	try
		tell application "Calendar"
			set foundTargetCalendar to false
			set calendarNames to {}
			
			repeat with calendarItem in calendars
				set currentCalendarName to name of calendarItem as text
				set calendarNames to calendarNames & {currentCalendarName}
				
				if currentCalendarName is equal to targetCalendarName then
					set foundTargetCalendar to true
				end if
			end repeat
			
			log "Diagnose: Calendars = " & my joinList(calendarNames, ", ")
			
			if foundTargetCalendar then
				log "Diagnose: found target Calendar"
			else
				log "Diagnose: target Calendar not found yet. It will be created on first sync."
			end if
		end tell
	on error errorMessage number errorNumber
		log "Diagnose: Calendar access failed (" & errorNumber & "): " & errorMessage
	end try
end diagnose

on testCalendarCreate()
	set targetCalendarName to my calendarName
	set startAt to date "Monday, May 11, 2026 at 12:00:00"
	set endAt to startAt + (30 * minutes)
	set titleText to "Reminder Calendar Sync Test"
	set notesText to ""
	
	log "Test Calendar: creating event in " & targetCalendarName
	
	my createCalendarEvent(titleText, startAt, endAt, notesText)
	
	log "Test Calendar: created event '" & titleText & "' at " & (startAt as text)
end testCalendarCreate

on initializeWatchedOpenIds()
	set targetListName to my reminderListName
	set foundTargetList to false
	
	tell application "Reminders"
		repeat with reminderList in lists
			if (name of reminderList as text) is equal to targetListName then
				set foundTargetList to true
				repeat with reminderItem in reminders of reminderList
					try
						if completed of reminderItem is false then
							set my watchedOpenIds to (my watchedOpenIds) & {id of reminderItem}
						end if
					end try
				end repeat
			end if
		end repeat
	end tell
	
	if foundTargetList is false then
		log "Reminders list not found: " & targetListName
		set my missingListLogged to true
	end if
end initializeWatchedOpenIds

on syncNewlyCompletedReminders()
	set targetListName to my reminderListName
	set foundTargetList to false
	
	tell application "Reminders"
		repeat with reminderList in lists
			if (name of reminderList as text) is equal to targetListName then
				set foundTargetList to true
				repeat with reminderItem in reminders of reminderList
					try
						set reminderId to id of reminderItem
						
						if completed of reminderItem is false then
							if my listContains(my watchedOpenIds, reminderId) is false then
								set my watchedOpenIds to (my watchedOpenIds) & {reminderId}
							end if
						else if my listContains(my watchedOpenIds, reminderId) then
							set completedAt to my reminderCompletionDate(reminderId)
							if completedAt is not missing value then
								set reminderTitle to name of reminderItem as text
								set listName to name of reminderList as text
								set reminderBody to ""
								
								try
									set reminderBody to my cleanReminderBody(body of reminderItem)
								end try
								
								try
									log "Detected completed reminder: " & reminderTitle & " at " & (completedAt as text)
									my syncReminder(reminderId, reminderTitle, listName, reminderBody, completedAt)
									set my watchedOpenIds to my removeFromList(my watchedOpenIds, reminderId)
								on error errorMessage number errorNumber
									log "Calendar create failed for reminder '" & reminderTitle & "' (" & errorNumber & "): " & errorMessage
								end try
							end if
						end if
					on error errorMessage number errorNumber
						log "Reminder read failed (" & errorNumber & "): " & errorMessage
					end try
				end repeat
			end if
		end repeat
	end tell
	
	if foundTargetList is false and my missingListLogged is false then
		log "Reminders list not found: " & targetListName
		set my missingListLogged to true
	end if
end syncNewlyCompletedReminders

on reminderCompletionDate(reminderId)
	set targetListName to my reminderListName
	set lookupScript to ""
	set lookupScript to lookupScript & "tell application " & quote & "Reminders" & quote & linefeed
	set lookupScript to lookupScript & "tell (first list whose name is " & quote & my escapeAppleScriptString(targetListName) & quote & ")" & linefeed
	set lookupScript to lookupScript & "return completion date of (first reminder whose id is " & quote & my escapeAppleScriptString(reminderId) & quote & ")" & linefeed
	set lookupScript to lookupScript & "end tell" & linefeed
	set lookupScript to lookupScript & "end tell"
	
	return run script lookupScript
end reminderCompletionDate

on syncReminder(reminderId, reminderTitle, listName, reminderBody, completedAt)
	set eventStart to completedAt - ((my durationMinutes) * minutes)
	set eventNotes to reminderBody
	
	my createCalendarEvent(reminderTitle, eventStart, completedAt, eventNotes)
	log "Created calendar event for completed reminder: " & reminderTitle
end syncReminder

on createCalendarEvent(titleText, startAt, endAt, notesText)
	set targetCalendarName to my calendarName
	set eventScript to ""
	set eventScript to eventScript & "set theStartDate to date " & quote & (startAt as text) & quote & linefeed
	set eventScript to eventScript & "set theEndDate to date " & quote & (endAt as text) & quote & linefeed
	set eventScript to eventScript & "tell application " & quote & "Calendar" & quote & linefeed
	set eventScript to eventScript & "tell (first calendar whose name is " & quote & my escapeAppleScriptString(targetCalendarName) & quote & ")" & linefeed
	set eventScript to eventScript & "make new event with properties {summary:" & quote & my escapeAppleScriptString(titleText) & quote & ", start date:theStartDate, end date:theEndDate, description:" & quote & my escapeAppleScriptString(notesText) & quote & "}" & linefeed
	set eventScript to eventScript & "end tell" & linefeed
	set eventScript to eventScript & "end tell"
	
	run script eventScript
end createCalendarEvent

on getOrCreateCalendar()
	set targetCalendarName to my calendarName
	
	tell application "Calendar"
		repeat with calendarItem in calendars
			if (name of calendarItem as text) is equal to targetCalendarName then return calendarItem
		end repeat
		
		return make new calendar with properties {name:targetCalendarName}
	end tell
end getOrCreateCalendar

on listContains(theList, theValue)
	repeat with itemValue in theList
		if (contents of itemValue) is theValue then return true
	end repeat
	
	return false
end listContains

on removeFromList(theList, theValue)
	set newList to {}
	repeat with itemValue in theList
		if (contents of itemValue) is not theValue then
			set newList to newList & {(contents of itemValue)}
		end if
	end repeat
	return newList
end removeFromList

on joinList(theList, delimiter)
	set oldDelimiters to AppleScript's text item delimiters
	set AppleScript's text item delimiters to delimiter
	set joinedText to theList as text
	set AppleScript's text item delimiters to oldDelimiters
	return joinedText
end joinList

on cleanReminderBody(reminderBody)
	if reminderBody is missing value then return ""
	if reminderBody is "" then return ""
	return reminderBody as text
end cleanReminderBody

on escapeAppleScriptString(sourceText)
	set sourceText to sourceText as text
	set sourceText to my replaceText(sourceText, "\\", "\\\\")
	set sourceText to my replaceText(sourceText, quote, "\\" & quote)
	return sourceText
end escapeAppleScriptString

on replaceText(sourceText, searchText, replacementText)
	set oldDelimiters to AppleScript's text item delimiters
	set AppleScript's text item delimiters to searchText
	set textItems to text items of sourceText
	set AppleScript's text item delimiters to replacementText
	set replacedText to textItems as text
	set AppleScript's text item delimiters to oldDelimiters
	return replacedText
end replaceText
