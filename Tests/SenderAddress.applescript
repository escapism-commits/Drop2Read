
on run
    set selectedAddress to "reader@example.test"
    set cases to {¬
        {selectedAddress, true}, ¬
        {"  READER@EXAMPLE.TEST  ", true}, ¬
        {"Display Name <reader@example.test>", true}, ¬
        {"\"Last, First <Label>\" <READER@example.test>", true}, ¬
        {"reader@example.test <unrelated@example.test>", false}, ¬
        {"Other <other-reader@example.test>", false}, ¬
        {"reader@example.test.other", false}, ¬
        {"reader@example.test, unrelated@example.test", false}, ¬
        {"<unrelated@example.test> <reader@example.test>", false}, ¬
        {"Display <reader@example.test> trailing", false}, ¬
        {"Display" & linefeed & "<reader@example.test>", false}, ¬
        {"", false}, ¬
        {"   ", false}, ¬
        {missing value, false}}
    repeat with index from 1 to count of cases
        set {fromValue, shouldMatch} to item index of cases
        if my senderMatches(fromValue, selectedAddress) is not shouldMatch then error "From case failed: " & index
    end repeat
    if my senderMatches(selectedAddress, "") or my senderMatches(selectedAddress, missing value) then error "Accepted empty configured sender"
    return "PASS Точное совпадение адреса From (16 сценариев)"
end run
