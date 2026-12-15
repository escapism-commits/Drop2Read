use framework "Foundation"
use scripting additions

on mailAccounts()
    with timeout of 3 seconds
        tell application id "com.apple.mail"
            set activeAddresses to {}
            repeat with mailAccount in (every account whose enabled is true)
                set activeAddresses to activeAddresses & email addresses of mailAccount
            end repeat
            return activeAddresses
        end tell
    end timeout
end mailAccounts

on deliveryStatus(trackedSubjects, trackedRecipients)
    with timeout of 3 seconds
        tell application id "com.apple.mail"
            set snapshots to {}
            repeat with i from 1 to count of trackedSubjects
                set token to item i of trackedSubjects
                set expectedAddress to item i of trackedRecipients
                set sentMatches to (messages of sent mailbox whose subject is token)
                set queuedItems to (messages of outbox whose subject is token)
                set draftCount to count of (messages of drafts mailbox whose subject is token)
                set matched to true
                set originalID to ""
                repeat with candidate in (sentMatches & queuedItems)
                    set recipientsFound to address of every to recipient of candidate
                    if (count of recipientsFound) is not 1 then
                        set matched to false
                    else if (item 1 of recipientsFound) is not expectedAddress then
                        set matched to false
                    end if
                    considering case
                        if (subject of candidate) is not token then set matched to false
                    end considering
                end repeat
                if matched and (count of sentMatches) is 1 then
                    set messageIdentifier to message id of item 1 of sentMatches
                    if messageIdentifier is not missing value then set originalID to messageIdentifier
                end if
                set end of snapshots to {token, count of sentMatches, count of queuedItems, draftCount, matched, originalID}
            end repeat
            return snapshots
        end tell
    end timeout
end deliveryStatus

-- A bounded, read-only pass. Only return structured reports that reference
-- one of our original message IDs. Never open a message or change its flags.
on deliveryReports(identifiers)
    set foundReports to {}
    set sinceDate to (current date) - (7 * days)
    with timeout of 3 seconds
        tell application id "com.apple.mail"
            set candidates to (messages of inbox whose date received > sinceDate and (sender contains "mailer-daemon" or sender contains "postmaster"))
            set inspected to 0
            repeat with candidate in candidates
                if inspected ≥ 20 then exit repeat
                set inspected to inspected + 1
                if (message size of candidate) ≤ 262144 and (all headers of candidate) contains "multipart/report" then
                    set rawReport to source of candidate
                    repeat with originalID in identifiers
                        if rawReport contains (contents of originalID) then
                            set end of foundReports to rawReport
                            exit repeat
                        end if
                    end repeat
                end if
            end repeat
        end tell
    end timeout
    return foundReports
end deliveryReports


on senderMatches(actualSender, expectedSender)
    if actualSender is missing value or expectedSender is missing value then return false
    set whitespace to current application's NSCharacterSet's whitespaceAndNewlineCharacterSet()
    set actual to (current application's NSString's stringWithString:actualSender)'s stringByTrimmingCharactersInSet:whitespace
    set expected to (current application's NSString's stringWithString:expectedSender)'s stringByTrimmingCharactersInSet:whitespace
    set mailbox to "[^\\s<>@,;\"]+@[^\\s<>@,;\"]+"
    set barePattern to "\\A" & mailbox & "\\z"
    -- Compare only a bare address or the address inside a single From mailbox.
    set namedPattern to "\\A(?:[^<>\"\\r\\n]|\"(?:[^\"\\\\\\r\\n]|\\\\[^\\r\\n])*\")*<(" & mailbox & ")>\\z"
    set regexOption to current application's NSRegularExpressionSearch
    if |length| of (expected's rangeOfString:barePattern options:regexOption) is 0 then return false
    if |length| of (actual's rangeOfString:barePattern options:regexOption) is 0 then
        if |length| of (actual's rangeOfString:namedPattern options:regexOption) is 0 then return false
        set actual to actual's stringByReplacingOccurrencesOfString:namedPattern withString:"$1" options:regexOption range:{0, actual's |length|()}
    end if
    return (actual's caseInsensitiveCompare:expected) as integer is 0
end senderMatches

on sendBooks(recipientAddress, senderAddress, filePaths, messageSubject)
    set bookFiles to {}
    repeat with filePath in filePaths
        set end of bookFiles to (POSIX file (contents of filePath) as alias)
    end repeat

    -- Do not retry a timed-out send. Mail may already have accepted the message.
    with timeout of 30 seconds
        tell application id "com.apple.mail"
            set kindleMessage to make new outgoing message with properties {subject:messageSubject, content:linefeed, visible:false}
            try
                set sender of kindleMessage to senderAddress
                if not my senderMatches(sender of kindleMessage, senderAddress) then error "Mail did not select the configured sender."
                make new to recipient at end of to recipients of kindleMessage with properties {address:recipientAddress}
                repeat with bookFile in bookFiles
                    tell content of kindleMessage to make new attachment with properties {file name:(contents of bookFile)} at after last paragraph
                end repeat
                if (count of attachments of content of kindleMessage) is not (count of bookFiles) then
                    error "Mail did not attach all the selected files."
                end if
            on error
                try
                    delete kindleMessage
                end try
                return "rejected"
            end try

            set submitted to send kindleMessage
            if submitted is true then return "queued"
            if submitted is false then return "rejected"
            return "unknown"
        end tell
    end timeout
end sendBooks
