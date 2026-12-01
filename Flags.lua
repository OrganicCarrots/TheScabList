local _, ns = ...

local CHECKS = {
    unusable = "rolled Need on gear they can't use",
    boe = "rolled Need on bind on equip gear they can't use",
    leave = "took it and left the group",
    ml = "got it while they were master looter",
    manual = "flagged by hand",
}
ns.CHECKS = CHECKS

local FIELDS = { "name", "guild", "zone", "note", "item", "itemName", "quality", "roll", "lootAt", "check", "class", "by", "region" }

function ns.Flag(key, rec, quiet)
    if not key then return end
    rec.kind, rec.source = "ninja", rec.source or "you"
    rec.by = rec.by or ns.playerKey
    rec.class = rec.class or ns.playerClass
    rec.region = rec.region or ns.Region()
    local old = ns.db.players[key]
    if old then
        old.times = (old.times or 1) + 1
        old.when = time()
        for _, f in ipairs(FIELDS) do
            if rec[f] ~= nil and rec[f] ~= "" then old[f] = rec[f] end
        end
    else
        rec.times, rec.when = 1, time()
        ns.db.players[key] = rec
        old = rec
    end
    ns.Fire("FLAGS_CHANGED")
    ns.Fire("FLAGS_CHANGED_OWN", key, old)
    if not quiet then ns.Print(("Added %s to your scab list (%s)."):format(old.name or key, old.itemName or "ninja looting")) end
    return old
end

function ns.Unflag(key)
    local rec = key and ns.db.players[key]
    if not rec then return false end
    ns.db.players[key] = nil
    ns.Fire("FLAGS_CHANGED")
    ns.Fire("FLAGS_CHANGED_OWN", key, rec, true)
    return true
end

function ns.ListPlayers()
    local list = ns.db.settings.useList and SummonersUnionList
    if type(list) ~= "table" then return nil end
    if type(list.regions) == "table" then
        local here = ns.Region()
        local r = here and list.regions[here]
        return type(r) == "table" and type(r.players) == "table" and r.players or nil
    end
    return type(list.players) == "table" and list.players or nil
end

function ns.ListEntry(key)
    local players = key and ns.ListPlayers()
    local e = players and players[key]
    if type(e) ~= "table" or (tonumber(e.ninja) or 0) < 1 then return nil end
    return e
end

function ns.ListText(e)
    local sure = tonumber(e.ninjaConfirmed) or 0
    return ("reported for ninja looting by %s on the union list%s"):format(ns.Plural(tonumber(e.ninja) or 0, "player"),
        sure > 0 and (", " .. sure .. " confirmed by Blizzard") or "")
end

function ns.Status(key)
    local s = { flag = key and ns.db.players[key] }
    s.list = ns.ListEntry(key)
    s.listShown = s.list and s.list.ninjaListed and true or nil
    s.shared = ns.SharedFor(key)
    s.flagged = (s.flag or s.listShown or (s.shared and s.shared.guild > 0)) and true or false
    return s
end

function ns.Describe(s)
    local parts = {}
    local f = s.flag
    if f then
        parts[#parts + 1] = ("you flagged them for ninja looting%s on %s (%s)"):format(f.itemName and (" " .. f.itemName) or "",
            ns.TimeText(f.when), CHECKS[f.check] or CHECKS.manual)
    end
    if s.shared then parts[#parts + 1] = ns.SharedText(s.shared, "flagged for ninja looting") end
    if s.listShown then parts[#parts + 1] = ns.ListText(s.list) end
    return table.concat(parts, "; ")
end

function ns.Alert(msg)
    ns.Print("|cffff5050" .. msg .. "|r")
    if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo and ChatTypeInfo.RAID_WARNING then
        RaidNotice_AddMessage(RaidWarningFrame, "Scab List: " .. msg, ChatTypeInfo.RAID_WARNING)
    end
    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
end

ns.On("PARTY_INVITE_REQUEST", function(inviter)
    if not ns.db.settings.warnOnInvite or not inviter or ns.IsSecret(inviter) then return end
    local key, display = ns.PlayerKey(inviter)
    local s = ns.Status(key)
    if s.flagged then ns.Alert(("%s invited you to a group: %s."):format(display, ns.Describe(s))) end
end)

local warned = {}
local function scanGroup()
    if not IsInGroup() then
        warned = {}
        return
    end
    if not ns.db.settings.warnInGroup then return end
    for _, unit in ipairs(ns.GroupUnits()) do
        local key, display = ns.UnitKey(unit)
        if key and key ~= ns.playerKey and not warned[key] then
            local s = ns.Status(key)
            if s.flagged then
                warned[key] = true
                ns.Alert(("%s is in your group: %s."):format(display, ns.Describe(s)))
            end
        end
    end
end
ns.On("GROUP_ROSTER_UPDATE", scanGroup)
ns.OnReady(scanGroup)

function ns.SlashCheck(rest)
    local key, display = ns.ResolvePlayer(rest)
    if not key then
        ns.Print("Usage: /scab check <name>, or target the player first.")
        return
    end
    local s = ns.Status(key)
    if s.flagged then
        ns.Print(display .. ": " .. ns.Describe(s) .. ".")
        if s.flag and s.flag.note then ns.Print("  Your note: " .. s.flag.note) end
    elseif s.list or s.shared then
        ns.Print(("%s: %s, not enough to warn yet."):format(display, s.list and ns.ListText(s.list) or ns.SharedText(s.shared, "flagged for ninja looting")))
    else
        ns.Print(display .. " isn't on the scab list.")
    end
end

function ns.ApplyRemovals()
    local list = SummonersUnionList
    local removals = type(list) == "table" and type(list.unflag) == "table" and type(list.unflag.scabs) == "table" and list.unflag.scabs
    if not removals then return end
    local n = 0
    for key, at in pairs(removals) do
        local rec = ns.db.players[key]
        if rec and (rec.when or 0) <= (tonumber(at) or 0) and ns.Unflag(key) then n = n + 1 end
    end
    if n > 0 then ns.Print(("Took %s off your scab list that you removed in Union Hall."):format(ns.Plural(n, "player"))) end
end
ns.OnReady(function() ns.ApplyRemovals() end)
