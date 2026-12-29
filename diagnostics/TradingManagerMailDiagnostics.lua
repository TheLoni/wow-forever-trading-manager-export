local function display(value)
    if issecretvalue and issecretvalue(value) then return "unreadable" end
    if value == nil then return "nil" end
    if type(value) == "string" then return string.format("%q", value) end
    return tostring(value)
end

local function report(message)
    print("WTM Mail Diagnostics: " .. message)
end

local function inspect(label, api, index, fields)
    if type(api) ~= "function" then
        report(label .. ": API unavailable")
        return
    end
    local values = { pcall(api, index) }
    if not values[1] then
        report(label .. ": API error: " .. display(values[2]))
        return
    end
    local parts = {}
    for position, field in ipairs(fields) do
        if field ~= "" then
            parts[#parts + 1] = field .. "=" .. display(values[position + 1])
        end
    end
    report(label .. ": " .. table.concat(parts, " | "))
end

SLASH_WTMMAILEVIDENCE1 = "/tmmaildiag"
SlashCmdList.WTMMAILEVIDENCE = function(input)
    local index = tonumber(input:match("^%s*(%d+)%s*$"))
    if not index or index < 1 then
        report("Usage: /tmmaildiag <inbox index>, for example /tmmaildiag 1")
        return
    end
    if type(GetInboxNumItems) ~= "function" then
        report("Inbox listing unavailable.")
        return
    end
    local ok, loaded = pcall(GetInboxNumItems)
    if not ok or (issecretvalue and issecretvalue(loaded))
        or type(loaded) ~= "number" or index > loaded then
        report("Inbox index is not loaded. Open the mailbox and check the row number.")
        return
    end
    local openIndex = OpenMailFrame and OpenMailFrame:IsShown()
        and InboxFrame and InboxFrame.openMailID
    local openHere = not (issecretvalue and issecretvalue(openIndex)) and openIndex == index
    report(("Inbox index %d | open=%s"):format(index, tostring(openHere)))
    inspect("Header", GetInboxHeaderInfo, index,
        { "", "", "sender", "subject", "money", "COD", "", "attachments", "read", "returned" })
    inspect("Invoice", GetInboxInvoiceInfo, index,
        { "type", "item", "", "bid", "buyout", "deposit", "fee", "", "", "", "quantity" })
    for slot = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
        if type(GetInboxItem) ~= "function" then
            report("Attachment API unavailable.")
            break
        end
        local itemOK, name, itemID, _, count = pcall(GetInboxItem, index, slot)
        if not itemOK then
            report(("Attachment %d: API error: %s"):format(slot, display(name)))
        elseif display(name) ~= "nil" or display(itemID) ~= "nil" or display(count) ~= "nil" then
            report(("Attachment %d: item=%s | itemID=%s | quantity=%s")
                :format(slot, display(name), display(itemID), display(count)))
        end
    end
end
