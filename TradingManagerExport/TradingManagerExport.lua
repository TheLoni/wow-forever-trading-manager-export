local function report(message)
    print("Trading Manager Export: " .. message)
end

local function available(value)
    return not issecretvalue or not issecretvalue(value)
end

local function nonnegativeInteger(value)
    if available(value) and type(value) == "number"
        and value >= 0 and value < math.huge and value == math.floor(value) then
        return value
    end
end

SLASH_TRADINGMANAGEREXPORT1 = "/tmexport"
SlashCmdList.TRADINGMANAGEREXPORT = function()
    if not OpenMailFrame or not OpenMailFrame:IsShown() then
        report("Open an auction sale letter, then run /tmexport.")
        return
    end

    local index = nonnegativeInteger(InboxFrame and InboxFrame.openMailID)
    if not index or index == 0 or not GetInboxInvoiceInfo or not GetInboxHeaderInfo then
        report("The opened message or invoice API is unavailable.")
        return
    end

    local invoiceOK, kind, itemName, _, bid, buyout, deposit, fee,
        _, _, _, count = pcall(GetInboxInvoiceInfo, index)
    if not invoiceOK or not available(kind) or not available(itemName)
        or (kind ~= "seller" and kind ~= "seller_temp_invoice")
        or type(itemName) ~= "string" or itemName == "" then
        report("No readable auction-sale invoice was exposed by the client.")
        return
    end

    local headerOK, _, _, _, _, incoming = pcall(GetInboxHeaderInfo, index)
    local quantity = nonnegativeInteger(count)
    local _, build, _, interface = GetBuildInfo()
    TradingManagerExportDB = {
        schema_version = 1,
        last_capture = {
            captured_at_epoch = time(),
            client_build = build,
            client_interface = interface,
            invoice_type = kind,
            item_name = itemName,
            quantity = quantity and quantity > 0 and quantity or nil,
            bid_copper = nonnegativeInteger(bid),
            buyout_copper = nonnegativeInteger(buyout),
            deposit_copper = nonnegativeInteger(deposit),
            fee_copper = nonnegativeInteger(fee),
            incoming_copper = headerOK and nonnegativeInteger(incoming) or nil,
        },
    }

    report("Captured " .. itemName .. ". Log out or /reload to save it locally.")
end
