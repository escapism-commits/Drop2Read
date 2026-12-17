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
