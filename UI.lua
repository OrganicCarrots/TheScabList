local _, ns = ...

local function newestFirst(out)
    table.sort(out, function(a, b) return a.when > b.when end)
    return out
end

local function yourRows()
    local out = {}
    for key, r in pairs(ns.db.players) do out[#out + 1] = { key = key, rec = r, when = r.when or 0 } end
    return newestFirst(out)
end

local function listRows()
    local out = {}
    for key, e in pairs(ns.ListPlayers() or {}) do
        if type(e) == "table" and (tonumber(e.ninja) or 0) > 0 then
            out[#out + 1] = { key = key, entry = e, when = (tonumber(e.day) or 0) * 86400 }
        end
    end
    return newestFirst(out)
end

local function nameOf(name, guild)
    return guild and (name .. " |cffaaaaaa<" .. guild .. ">|r") or name
end

ns.hub.tabs = {
    {
        id = "scabs", label = "Your scabs", group = "warn", collect = yourRows,
        text = function(it)
            local r = it.rec
            local what = "ninja looted " .. (r.itemName or "something")
            if r.check and ns.CHECKS[r.check] then what = what .. ", " .. ns.CHECKS[r.check] end
            if (r.times or 1) > 1 then what = what .. ", x" .. r.times end
            return nameOf(r.name or it.key, r.guild), what, ns.TimeText(r.when)
        end,
        removable = function() return true end,
        remove = function(it) ns.Unflag(it.key) end,
        hover = function(it) return it.rec.note and (it.rec.note:gsub("|", "||")) end,
    },
    {
        id = "scablist", label = "Scab list", group = "warn", collect = listRows,
        text = function(it)
            local e = it.entry
            local state = e.ninjaListed and "|cffff5050warning|r" or "|cff999999below threshold|r"
            return nameOf(tostring(e.name or it.key), e.guild),
                ("%s, %d confirmed, %s"):format(ns.Plural(tonumber(e.ninja) or 0, "report"), tonumber(e.ninjaConfirmed) or 0, state),
                ns.DayText(tonumber(e.day))
        end,
    },
}

ns.hub.options = function() ns.OpenOptions() end

ns.hub.summary = function()
    local listed = 0
    for _, e in pairs(ns.ListPlayers() or {}) do
        if type(e) == "table" and e.ninjaListed then listed = listed + 1 end
    end
    return ("Scabs you flagged: %d   Ninja looters on the list: %d"):format(ns.Count(ns.db.players), listed)
end

ns.hub.tooltip = function(tt)
    tt:AddLine(ns.hub.summary(), 1, 1, 1)
end

ns.hub.minimap = {
    shown = function() return ns.db and ns.db.settings.showMinimap end,
    angle = function() return ns.db.settings.minimapAngle end,
    setAngle = function(a) ns.db.settings.minimapAngle = a end,
}

ns.hub.unitLines = function(unit)
    if not ns.db then return end
    local key = ns.UnitKey(unit)
    if not key or key == ns.playerKey then return end
    local s = ns.Status(key)
    if s.flagged then return { { "Scab List: " .. ns.Describe(s), 1, 0.5, 0.2 } } end
    if s.list or s.shared then
        return { { "Scab List: " .. (s.list and ns.ListText(s.list) or ns.SharedText(s.shared, "flagged for ninja looting")), 0.7, 0.7, 0.7 } }
    end
end

local function who(context)
    local unit = context and context.unit
    if unit and not ns.IsSecret(unit) and UnitExists(unit) then
        if not UnitIsPlayer(unit) then return end
        return ns.UnitKey(unit)
    end
    local name = context and context.name
    if not name or ns.IsSecret(name) or ns.IsSecret(context.server) then return end
    return ns.PlayerKey(name, context.server)
end

ns.hub.menu = function(context)
    if not ns.db then return end
    local key, display = who(context)
    if not key or key == ns.playerKey then return end
    if ns.db.players[key] then
        return { { "Take " .. display .. " off your scab list", function()
            if ns.Unflag(key) then ns.Print("Took " .. display .. " off your scab list.") end
        end } }
    end
    local loot = ns.LastLoot(key)
    if loot then
        return { { "Report ninja looting (" .. loot.item.name .. ")", function() ns.FlagNinja(loot, "manual") end } }
    end
end

function ns.ToggleWindow() UnionHub:Toggle("scabs") end
function ns.ListWindow() return UnionHub:Window() end
ns.Listen("FLAGS_CHANGED", function() UnionHub:Refresh() end)

ns.OnReady(function() UnionHub:UpdateMinimap() end)
ns.Listen("SETTING_CHANGED", function(field)
    if field == "showMinimap" then UnionHub:UpdateMinimap() end
    UnionHub:Refresh()
end)

function TheScabList_OnAddonCompartmentClick(_, mouseButton)
    if type(mouseButton) == "table" then mouseButton = mouseButton.buttonName end
    if mouseButton == "RightButton" then ns.OpenOptions() else ns.ToggleWindow() end
end

function TheScabList_OnAddonCompartmentEnter(_, menuButton)
    local owner = (type(menuButton) == "table" and menuButton.GetObjectType) and menuButton or AddonCompartmentFrame or UIParent
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    UnionHub:FillTooltip(GameTooltip, false)
    GameTooltip:Show()
end

function TheScabList_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end
