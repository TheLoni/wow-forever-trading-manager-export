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
    if saved.purchases ~= nil and type(saved.purchases) ~= "table" then
        report("Unknown purchase data. Existing data was preserved.")
        return
    end
    if saved.export_id == nil then
        saved.export_id = ("%d-%09d-%09d"):format(time(), math.random(1, 999999999),
            math.random(1, 999999999))
    end
    if saved.purchases == nil then saved.purchases = {} end
    TradingManagerExportDB = saved
    return saved
end

local auctionHouses = { ["Horde Auction House"] = true, ["Alliance Auction House"] = true,
    ["Auction House"] = true }
local function cleanName(value)
    if not available(value) or type(value) ~= "string" or value:find("[%c|]") then return end
    local name = value:match("^%s*(.-)%s*$")
    if name ~= "" then return name end
end

local function subjectName(subject)
    local name = cleanName(subject:match("^Auction successful: (.+)$"))
    if not name then return end
    -- Only a plain, unambiguous product name is safe for the seller fallback.
    if name:find("[()]") then return end
    return name
end

local function purchaseAttachment(index, expected, headerCount)
    if type(GetInboxItem) ~= "function" or headerCount == 0 then return end
    local name, itemID, total, found = nil, nil, 0, 0
    for slot = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
        local ok, rawName, rawID, _, rawCount = pcall(GetInboxItem, index, slot)
        if not ok or not available(rawName) or not available(rawID) or not available(rawCount) then return end
        if rawName ~= nil or rawID ~= nil or rawCount ~= nil then
            local item, id, count = cleanName(rawName), copper(rawID), copper(rawCount)
            if not item or not id or id == 0 or not count or count == 0 then return end
            if name and (name ~= item or itemID ~= id) then return end
            name, itemID, total, found = item, id, total + count, found + 1
        end
    end
    if total ~= expected or (headerCount and found ~= headerCount) then return end
    return name, itemID
end

local function readLetter(index)
    local headerOK, _, _, sender, rawSubject, incoming, _, _, attachmentCount = pcall(GetInboxHeaderInfo, index)
    local subject = cleanName(rawSubject)
    local sale = subject and subject:match("^Auction successful: ")
    local purchase = subject and subject:match("^Auction won: ")
    if not headerOK or not available(sender) or not auctionHouses[sender] or not (sale or purchase) then return end
    local ok, kind, rawName, _, bid, rawBuyout, deposit, fee,
        _, _, _, count = pcall(GetInboxInvoiceInfo, index)
    if not ok or not available(kind) or kind ~= (sale and "seller" or "buyer") then
        return nil, "missing or unexpected invoice type", subject
    end
    local amount, quantity = copper(bid), copper(count)
    if not quantity or quantity == 0 then return nil, "missing or unreadable quantity", subject end
    if not amount then return nil, sale and "missing gross amount" or "missing amount paid", subject end
    local itemName, itemID = cleanName(rawName), nil
    if sale then
        if not itemName and available(rawName) and (rawName == nil or rawName == "") then
            itemName = subjectName(subject)
        end
        if not itemName then return nil, "missing or ambiguous item name", subject end
    else
        local attached, id = purchaseAttachment(index, quantity, copper(attachmentCount))
        if not attached or (itemName and itemName ~= attached) then
            return nil, "missing, conflicting or mismatched attachments", subject
        end
        itemName, itemID = attached, id
    end
    local _, build, _, interface = GetBuildInfo()
    local record = { captured_at_epoch = time(), client_build = build, client_interface = interface,
        invoice_type = kind, item_name = itemName, quantity = quantity }
    if sale then
        record.gross_copper, record.invoice_buyout_raw = amount, copper(rawBuyout)
        record.deposit_copper, record.fee_copper, record.incoming_copper = copper(deposit), copper(fee), copper(incoming)
    else
        record.item_id, record.amount_paid_copper = itemID, amount
    end
    return record
end

local function capture(saved, record, index)
    local key = table.concat({record.invoice_type, record.item_name, record.quantity,
        record.gross_copper or record.amount_paid_copper, record.item_id or "",
        record.fee_copper or "", record.deposit_copper or "", record.incoming_copper or ""}, "\031")
    if capturedSlots[index] == key then return false end
    local records = record.invoice_type == "seller" and saved.sales or saved.purchases
    records[#records + 1] = record
    capturedSlots[index] = key
    pendingCount = pendingCount + 1
    return true
end

local review, reviewText, reviewContent, reviewScroll
local function showReview(lines)
    if not review then
        review = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        review:SetSize(520, 315)
        review:SetPoint("CENTER")
        review:SetFrameStrata("DIALOG")
        review:SetClampedToScreen(true)
        review:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize=24,
            insets={left=5,right=5,top=5,bottom=5}})
        local title = review:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOP", 0, -18)
        title:SetText("Auction mail to review")
        reviewScroll = CreateFrame("ScrollFrame", nil, review, "UIPanelScrollFrameTemplate")
        reviewScroll:SetPoint("TOPLEFT", 20, -48)
        reviewScroll:SetPoint("BOTTOMRIGHT", -36, 48)
        reviewContent = CreateFrame("Frame", nil, reviewScroll)
        reviewContent:SetWidth(452)
        reviewScroll:SetScrollChild(reviewContent)
        reviewText = reviewContent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        reviewText:SetPoint("TOPLEFT")
        reviewText:SetWidth(452)
        reviewText:SetJustifyH("LEFT")
        local close = CreateFrame("Button", nil, review, "UIPanelButtonTemplate")
        close:SetSize(98, 25)
        close:SetPoint("BOTTOM", 0, 15)
        close:SetText("Close")
        close:SetScript("OnClick", function() review:Hide() end)
    end
    reviewText:SetText(table.concat(lines, "\n\n"))
    reviewContent:SetHeight(math.max(1, reviewText:GetStringHeight() or 0))
    reviewScroll:SetVerticalScroll(0)
    review:Show()
end

local function exportOpen()
    if not OpenMailFrame or not OpenMailFrame:IsShown() then
        report("Open an auction letter first.")
        return
    end
    local index = copper(InboxFrame and InboxFrame.openMailID)
    if not index or index == 0 then return end
    if lastOpenIndex ~= index then lastOpenIndex, openCaptured = index, false end
    if openCaptured then report("This open letter was already captured."); return end
    local record, reason = readLetter(index)
    if not record then report(reason or "The opened letter is not an eligible auction invoice."); return end
    local saved = database()
    if not saved then return end
    if not capture(saved, record, index) then report("This letter was already captured."); return end
    openCaptured = true
    report("Captured " .. record.item_name .. ".")
end

local function exportInbox()
    if not mailboxOpen then report("Open the mailbox before exporting the inbox."); return end
    if batchExported then report("Inbox already exported during this mailbox visit."); return end
    if not GetInboxNumItems then report("Inbox listing unavailable."); return end
    local loaded, total = GetInboxNumItems()
    if not copper(loaded) or loaded == 0 then report("No loaded letters. Wait for the mailbox to finish loading."); return end
    local saved = database()
    if not saved then return end
    batchExported = true
    local sales, purchases, already, skipped = 0, 0, 0, {}
    for index = 1, loaded do
        local record, reason, subject = readLetter(index)
        if record then
            if not capture(saved, record, index) then already = already + 1
            elseif record.invoice_type == "seller" then sales = sales + 1
            else purchases = purchases + 1 end
        elseif reason then
            skipped[#skipped + 1] = ("%d. %s — %s"):format(index, subject or "(no subject)", reason)
        end
    end
    report(("%d sales, %d purchases, %d already captured, %d to review."):format(sales, purchases, already, #skipped))
    if #skipped > 0 then showReview(skipped) end
    if copper(total) and total > loaded then
        report(("%d mailbox letters were not loaded and were not scanned."):format(total - loaded))
    end
end

SLASH_TRADINGMANAGEREXPORT1 = "/tmexport"
SlashCmdList.TRADINGMANAGEREXPORT = exportOpen
SLASH_TRADINGMANAGERINBOX1 = "/tminbox"
SlashCmdList.TRADINGMANAGERINBOX = exportInbox

local restoreMinimapPosition
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("MAIL_SHOW")
events:RegisterEvent("MAIL_CLOSED")
events:RegisterEvent("MAIL_INBOX_UPDATE")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        local saved = database()
        if saved then restoreMinimapPosition(saved.minimap_angle) end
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
button:SetFrameStrata("MEDIUM")
local icon = button:CreateTexture(nil, "ARTWORK")
icon:SetSize(20, 20)
icon:SetPoint("CENTER")
icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
icon:SetTexCoord(.08, .92, .08, .92)
if button.CreateMaskTexture and icon.AddMaskTexture then
    local mask = button:CreateMaskTexture()
    mask:SetAllPoints(icon)
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    icon:AddMaskTexture(mask)
end
local ring = button:CreateTexture(nil, "OVERLAY")
ring:SetSize(52, 52)
ring:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
local angle, moved = 135, false
restoreMinimapPosition = function(savedAngle)
    if available(savedAngle) and type(savedAngle)=="number"
        and savedAngle >= 0 and savedAngle < 360 then angle = savedAngle end
    local radians = math.rad(angle)
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(radians)*(Minimap:GetWidth()/2+4),
        math.sin(radians)*(Minimap:GetHeight()/2+4))
end
button:RegisterForDrag("LeftButton")
button:SetScript("OnMouseDown", function() moved = false end)
button:SetScript("OnDragStart", function(self)
    moved = true
    if self.menu then self.menu:Hide() end
    self:SetScript("OnUpdate", function()
        local x, y = GetCursorPosition()
        local centerX, centerY = Minimap:GetCenter()
        local scale = Minimap:GetEffectiveScale()
        if centerX and centerY and scale and scale > 0 then
            angle = math.deg(math.atan2(y/scale-centerY, x/scale-centerX)) % 360
            restoreMinimapPosition(angle)
        end
    end)
end)
button:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    local saved = database()
    if saved then saved.minimap_angle = angle end
end)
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
button.menu = menu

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

option("Export inbox", 1, exportInbox)
option("Export open letter", 2, exportOpen)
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
    if moved then return end
    if menu:IsShown() then
        menu:Hide()
    else
        reload:SetText(("Reload UI (%d unsaved)"):format(pendingCount))
        menu:Show()
    end
end)
