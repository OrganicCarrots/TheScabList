local _, ns = ...

local MIN_QUALITY = 3
local LEAVE_SECONDS = 180
local LEAVE_CHECK = 60
local KEEP_SECONDS = 7200
local NEED_SECONDS = 600
local MAX_LOG = 200

local log, recent, prompted = {}, {}, {}
local patterns

local function set(...)
    local t = {}
    for _, v in ipairs({ ... }) do t[v] = true end
    return t
end

local ARMOR_MAX = { MAGE = 1, PRIEST = 1, WARLOCK = 1, ROGUE = 2, DRUID = 2, HUNTER = 3, SHAMAN = 3, WARRIOR = 4, PALADIN = 4 }
local CLOTH = set("MAGE", "PRIEST", "WARLOCK")
local SHIELD = set("WARRIOR", "PALADIN", "SHAMAN")
local RELIC = { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN" }
local ARMOR_NAMES = { [1] = "cloth", [2] = "leather", [3] = "mail", [4] = "plate" }
local WEAPONS = {
    WARRIOR = set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18),
    PALADIN = set(0, 1, 4, 5, 6, 7, 8),
    HUNTER = set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18),
    ROGUE = set(2, 3, 4, 7, 13, 15, 16, 18),
    PRIEST = set(4, 10, 15, 19),
    SHAMAN = set(0, 1, 4, 5, 10, 13, 15),
    MAGE = set(7, 10, 15, 19),
    WARLOCK = set(7, 10, 15, 19),
    DRUID = set(4, 5, 10, 13, 15),
}
local LINK_QUALITY = { a335ee = 4, ["0070dd"] = 3, ["1eff00"] = 2, ff8000 = 5 }

local function toPattern(fmt)
    local p = fmt:gsub("%%%d%$", "%%")
    p = p:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0")
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. p .. "$"
end

local function buildPatterns()
    local out = {}
    local function add(what, fmt, mine)
        if type(fmt) == "string" and fmt ~= "" then out[#out + 1] = { what = what, pat = toPattern(fmt), mine = mine } end
    end
    add("won", LOOT_ROLL_YOU_WON, true)
    add("need", LOOT_ROLL_NEED_SELF, true)
    add("greed", LOOT_ROLL_GREED_SELF, true)
    add("got", LOOT_ITEM_SELF_MULTIPLE, true)
    add("got", LOOT_ITEM_SELF, true)
    add("need", LOOT_ROLL_NEED)
    add("greed", LOOT_ROLL_GREED)
    add("won", LOOT_ROLL_WON)
    add("got", LOOT_ITEM_MULTIPLE)
    add("got", LOOT_ITEM)
    return out
end

local function parse(msg)
    patterns = patterns or buildPatterns()
    for _, p in ipairs(patterns) do
        local a, b = msg:match(p.pat)
        if a then
            if p.mine then return nil end
            return p.what, a, b
        end
    end
end

local function itemInfo(link)
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return nil end
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, _, quality, _, _, _, subType, _, equipLoc, _, _, classID, subclassID, bindType
    if get then name, _, quality, _, _, _, subType, _, equipLoc, _, _, classID, subclassID, bindType = get(link) end
    local color = link:match("|c%x%x(%x%x%x%x%x%x)")
    return {
        id = id, name = name or link:match("%[(.-)%]") or ("item " .. id), link = link,
        quality = quality or (color and LINK_QUALITY[color:lower()]) or 0,
        subType = subType, equipLoc = equipLoc, classID = classID, subclassID = subclassID, bindType = bindType,
    }
end

function ns.UnusableReason(class, it)
    if not class or not it or not it.classID then return nil end
    if it.classID == 4 then
        local sub = it.subclassID
        if sub == 6 then return not SHIELD[class] and "a shield" or nil end
        if RELIC[sub] then return RELIC[sub] ~= class and "a relic for another class" or nil end
        if ARMOR_NAMES[sub] and it.equipLoc ~= "INVTYPE_CLOAK" then
            if sub > (ARMOR_MAX[class] or 4) or (sub == 1 and not CLOTH[class]) then return ARMOR_NAMES[sub] end
        end
    elseif it.classID == 2 then
        local ok = WEAPONS[class]
        if ok and it.subclassID and not ok[it.subclassID] then return (it.subType or "a weapon they can't use"):lower() end
    end
end

local function where()
    if not GetInstanceInfo then return nil end
    local name, kind = GetInstanceInfo()
    if kind == "party" or kind == "raid" then return name end
end

local function unitFor(key)
    for _, unit in ipairs(ns.GroupUnits()) do
        if ns.UnitKey(unit) == key then return unit end
    end
end

local function masterLooter()
    local method, partyMaster, raidMaster
    if GetLootMethod then
        method, partyMaster, raidMaster = GetLootMethod()
    elseif C_PartyInfo and C_PartyInfo.GetLootMethod then
        method, partyMaster, raidMaster = C_PartyInfo.GetLootMethod()
    end
    if method ~= "master" then return nil end
    local unit = (raidMaster and ("raid" .. raidMaster)) or (partyMaster == 0 and "player") or (partyMaster and ("party" .. partyMaster))
    return unit and ns.UnitKey(unit)
end

local function neededBy(key, itemID, now)
    for i = #log, 1, -1 do
        local e = log[i]
        if now - e.at > NEED_SECONDS then return false end
        if e.what == "need" and e.who == key and e.item.id == itemID then return true end
    end
    return false
end

local WHAT = {
    unusable = "%s rolled Need on %s and won it, but it's %s and they're a %s.",
    boe = "%s rolled Need on %s and won it, but it's %s and they're a %s. It's bind on equip, so it can be sold.",
    leave = "%s got %s and left the group %s later.",
    ml = "%s was master looter and got %s.",
}

local function ago(seconds)
    local m = math.floor(seconds / 60)
    if m < 1 then return "less than a minute" end
    return m .. " minute" .. (m == 1 and "" or "s")
end

local function prompt(e, check, reason)
    if not ns.db.settings.promptOnNinja then return end
    local id = e.who .. ":" .. e.item.id .. ":" .. check
    if prompted[id] then return end
    prompted[id] = true
    local text
    if check == "leave" then
        text = WHAT.leave:format(e.name, e.item.name, ago((e.leftAt or time()) - e.at))
    elseif check == "ml" then
        text = WHAT.ml:format(e.name, e.item.name)
    else
        text = WHAT[check]:format(e.name, e.item.name, reason, ns.ClassName(e.class))
    end
    StaticPopup_Show("THESCABLIST_NINJA", text .. "\n\nFlag them for ninja looting?", nil, { entry = e, check = check, reason = reason })
end

local NOTES = {
    unusable = "needed %s, can't use it (%s)",
    boe = "needed %s to sell, can't use it (%s)",
    leave = "took %s and left",
    ml = "got %s while master looter",
    manual = "ninja looted %s",
}

function ns.FlagNinja(e, check, reason, quiet)
    local it = e.item
    return ns.Flag(e.who, {
        name = e.name, guild = e.guild, zone = e.zone, note = (NOTES[check] or NOTES.manual):format(it.name, reason or ""),
        item = it.id, itemName = it.name, quality = it.quality, roll = e.what, lootAt = e.at, check = check,
    }, quiet)
end

StaticPopupDialogs["THESCABLIST_NINJA"] = {
    text = "%s",
    button1 = "Flag player",
    button2 = "Not now",
    OnAccept = function(_, d) ns.FlagNinja(d.entry, d.check, d.reason) end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    showAlert = true,
    preferredIndex = 3,
}

ns.On("CHAT_MSG_LOOT", function(msg)
    if not msg or ns.IsSecret(msg) or not IsInGroup() then return end
    local zone = where()
    if not zone then return end
    local what, name, link = parse(msg)
    if not what or not link then return end
    local it = itemInfo(link)
    if not it or it.quality < MIN_QUALITY then return end
    local key, display = ns.PlayerKey(name)
    if not key or key == ns.playerKey then return end
    local unit = unitFor(key)
    local now = time()
    local e = { who = key, name = display, what = what, at = now, zone = zone, item = it }
    if unit then
        e.class = select(2, UnitClass(unit))
        e.guild = ns.UnitGuild(unit)
    end
    log[#log + 1] = e
    if #log > MAX_LOG then table.remove(log, 1) end
    if what ~= "won" and what ~= "got" then return end
    if what == "won" and neededBy(key, it.id, now) then
        e.size = GetNumGroupMembers()
        recent[key] = e
        local reason = ns.UnusableReason(e.class, it)
        if reason then prompt(e, it.bindType == 2 and "boe" or "unusable", reason) end
    elseif what == "got" and masterLooter() == key then
        prompt(e, "ml")
    end
end)

local function checkLeave(e)
    if not IsInGroup() or unitFor(e.who) then return end
    local others = GetNumGroupMembers() - 1
    if others < 2 or others * 2 < (e.size or 0) - 2 then return end
    prompt(e, "leave")
end

ns.On("GROUP_ROSTER_UPDATE", function()
    if not IsInGroup() then
        recent = {}
        return
    end
    local here = {}
    for _, unit in ipairs(ns.GroupUnits()) do
        local key = ns.UnitKey(unit)
        if key then here[key] = true end
    end
    local now = time()
    for key, e in pairs(recent) do
        if now - e.at > LEAVE_SECONDS then
            recent[key] = nil
        elseif not here[key] then
            recent[key] = nil
            e.leftAt = now
            C_Timer.After(LEAVE_CHECK, function() checkLeave(e) end)
        end
    end
end)

function ns.LastLoot(key)
    local now = time()
    for i = #log, 1, -1 do
        local e = log[i]
        if now - e.at > KEEP_SECONDS then return nil end
        if e.who == key and (e.what == "won" or e.what == "got") then return e end
    end
end

function ns.SlashNinja(rest)
    local key, display = ns.ResolvePlayer(rest)
    if not key then
        ns.Print("Usage: /scab ninja <name>, or target them first. It works for someone you saw get a blue or epic in your dungeon or raid.")
        return
    end
    local e = ns.LastLoot(key)
    if not e then
        ns.Print(("You haven't seen %s get a blue or epic in a dungeon or raid in the last 2 hours, so there's nothing to report."):format(display))
        return
    end
    ns.FlagNinja(e, "manual")
end

function ns.ResetLoot()
    log, recent, prompted = {}, {}, {}
end
