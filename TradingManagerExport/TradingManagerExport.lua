local function report(message)
    print("Trading Manager Export: " .. message)
end

local function available(value)
    return not issecretvalue or not issecretvalue(value)
end

local function copper(value)
    if available(value) and type(value) == "number"
        and value >= 0 and value < math.huge and value == math.floor(value) then
        return value
    end
end

local mailboxOpen, batchExported = false, false
local pendingCount = 0
local capturedSlots = {}
local lastOpenIndex
local openCaptured = false

local function database()
    local saved = TradingManagerExportDB
    if saved == nil then
        saved = { schema_version = 3, sales = {} }
    elseif type(saved) == "table" and (saved.schema_version == 1 or saved.schema_version == 2) then
        saved = { schema_version = 3, sales = {}, legacy_capture = saved.last_capture }
    elseif type(saved) ~= "table" or saved.schema_version ~= 3 or type(saved.sales) ~= "table" then
        report("Unknown SavedVariables version. Existing data was preserved.")
        return
    end
    if saved.export_id == nil then
        saved.export_id = ("%d-%09d-%09d"):format(time(), math.random(1, 999999999),
            math.random(1, 999999999))
    end
    TradingManagerExportDB = saved
    return saved
end

local function readSale(index)
    if not GetInboxInvoiceInfo or not GetInboxHeaderInfo then
        return nil, "unavailable"
    end
    local ok, kind, itemName, _, bid, rawBuyout, deposit, fee,
        _, _, _, count = pcall(GetInboxInvoiceInfo, index)
    if not ok or not available(kind) then
        return nil, "unavailable"
    end
    if kind ~= "seller" then
        return nil, kind == nil and "unclassified" or "ignored"
    end
    local quantity = copper(count)
    local gross = copper(bid)
    local missing = {}
    if not available(itemName) or type(itemName) ~= "string" or itemName == "" then
        missing[#missing + 1] = "item name"
    end
    if not quantity or quantity == 0 then
        missing[#missing + 1] = "quantity"
    end
    if not gross then
        missing[#missing + 1] = "gross amount"
    end
    if #missing > 0 then
        return nil, "incomplete", missing
    end
    local headerOK, _, _, _, _, incoming = pcall(GetInboxHeaderInfo, index)
    local _, build, _, interface = GetBuildInfo()
    return {
        captured_at_epoch = time(),
        client_build = build,
        client_interface = interface,
        invoice_type = kind,
        item_name = itemName,
        quantity = quantity,
        gross_copper = gross,
        invoice_buyout_raw = copper(rawBuyout),
        deposit_copper = copper(deposit),
        fee_copper = copper(fee),
        incoming_copper = headerOK and copper(incoming) or nil,
    }
end

local function saleKey(record)
    return table.concat({
        record.item_name, record.quantity, record.gross_copper,
        record.fee_copper or "", record.deposit_copper or "", record.incoming_copper or "",
    }, "\031")
end

local function append(sales, record, index)
    sales[#sales + 1] = record
    capturedSlots[index] = saleKey(record)
    pendingCount = pendingCount + 1
end

local function exportOpen()
    if not OpenMailFrame or not OpenMailFrame:IsShown() then
        report("Open an auction sale letter first.")
        return
    end
    local index = copper(InboxFrame and InboxFrame.openMailID)
    if not index or index == 0 then return end
    if lastOpenIndex ~= index then
        lastOpenIndex, openCaptured = index, false
    end
    if openCaptured then
        report("This open letter was already captured.")
        return
    end
    local record, reason, missing = readSale(index)
    if not record then
        if reason == "incomplete" then
            report("Cannot capture this sale. Missing or unreadable: " .. table.concat(missing, ", ") .. ".")
        else
            report("The opened letter has no complete sale data.")
        end
        return
    end
    if capturedSlots[index] == saleKey(record) then
        report("A matching letter at this inbox position was already included. No second capture was made.")
        return
    end
    local saved = database()
    if not saved then return end
    append(saved.sales, record, index)
    openCaptured = true
    report("Captured " .. record.item_name .. ".")
end

local function exportInbox()
    if not mailboxOpen then
        report("Open the mailbox before exporting the inbox.")
        return
    end
    if batchExported then
        report("Inbox already exported during this mailbox visit.")
        return
    end
    if not GetInboxNumItems then
        report("Inbox listing unavailable. Open each sale and use Export open sale.")
        return
    end
    local loaded, total = GetInboxNumItems()
    if not copper(loaded) or loaded == 0 then
        report("No loaded letters. Wait for the mailbox to finish loading.")
        return
    end
    local saved = database()
    if not saved then return end
    batchExported = true
    local count, other, review, unknown, already = 0, 0, 0, 0, 0
    local missingCounts = { ["item name"] = 0, quantity = 0, ["gross amount"] = 0 }
    for index = 1, loaded do
        local record, reason, missing = readSale(index)
        if record then
            if capturedSlots[index] == saleKey(record) then
                already = already + 1
            else
                append(saved.sales, record, index)
                count = count + 1
            end
        elseif reason == "ignored" then
            other = other + 1
        elseif reason == "incomplete" then
            review = review + 1
            for _, field in ipairs(missing) do
                missingCounts[field] = missingCounts[field] + 1
            end
        else
            unknown = unknown + 1
        end
    end
    report(("%d captured, %d already captured, %d other, %d incomplete, %d unclassified.")
        :format(count, already, other, review, unknown))
    if review > 0 then
        report(("Missing or unreadable fields: item name %d, quantity %d, gross amount %d. A letter can count in several fields.")
            :format(missingCounts["item name"], missingCounts.quantity, missingCounts["gross amount"]))
    end
    if review + unknown > 0 then
        report("Review uncaptured sale letters before collecting money. Use Export open sale if needed.")
    end
    if copper(total) and total > loaded then
        report(("%d mailbox letters were not loaded and were not scanned."):format(total - loaded))
    end
end

SLASH_TRADINGMANAGEREXPORT1 = "/tmexport"
SlashCmdList.TRADINGMANAGEREXPORT = exportOpen
SLASH_TRADINGMANAGERINBOX1 = "/tminbox"
SlashCmdList.TRADINGMANAGERINBOX = exportInbox

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("MAIL_SHOW")
events:RegisterEvent("MAIL_CLOSED")
events:RegisterEvent("MAIL_INBOX_UPDATE")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        database()
    elseif event == "MAIL_INBOX_UPDATE" then
        -- Mail indices can shift after collection. Do not retain slot matches
        -- as persistent identities across updates to the inbox.
        capturedSlots = {}
    else
        mailboxOpen = event == "MAIL_SHOW"
        batchExported = false
        capturedSlots = {}
        lastOpenIndex, openCaptured = nil, false
        if mailboxOpen and OpenMailFrame and not OpenMailFrame.TradingManagerExportHook then
            OpenMailFrame:HookScript("OnHide", function()
                lastOpenIndex, openCaptured = nil, false
            end)
            OpenMailFrame.TradingManagerExportHook = true
        end
    end
end)

local button = CreateFrame("Button", "TradingManagerExportMinimapButton", Minimap)
button:SetSize(30, 30)
button:SetPoint("TOPLEFT", Minimap, "TOPLEFT", -3, 3)
button:SetFrameStrata("MEDIUM")
button:SetNormalTexture("Interface\\Icons\\INV_Misc_Coin_01")
button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Trading Manager Export")
    GameTooltip:Show()
end)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)

local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
menu:SetSize(235, 84)
menu:SetPoint("TOPRIGHT", button, "BOTTOMLEFT")
menu:SetFrameStrata("DIALOG")
menu:SetClampedToScreen(true)
menu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
menu:SetBackdropColor(0.08, 0.08, 0.08, 0.96)
menu:Hide()

local function option(label, row, action)
    local entry = CreateFrame("Button", nil, menu, "UIPanelButtonTemplate")
    entry:SetSize(221, 24)
    entry:SetPoint("TOPLEFT", 7, -5 - (row - 1) * 25)
    entry:SetText(label)
    entry:SetScript("OnClick", function()
        menu:Hide()
        action()
    end)
    return entry
end

option("Export inbox sales", 1, exportInbox)
option("Export open sale", 2, exportOpen)
local reload = option("Reload UI", 3, function()
    local reloadUI = C_UI and C_UI.Reload or ReloadUI
    if type(reloadUI) ~= "function" then
        report("Reload is unavailable from the addon. Type /reload to save your captures.")
        return
    end
    report("If the UI stays open, type /reload to save your captures.")
    if not pcall(reloadUI) then
        report("The client rejected the addon reload request.")
    end
end)
button:SetScript("OnClick", function()
    if menu:IsShown() then
        menu:Hide()
    else
        reload:SetText(("Reload UI (%d unsaved)"):format(pendingCount))
        menu:Show()
    end
end)
