package.path = "./tests/?.lua;" .. package.path
local M = require("wowmock")
local ADDON = "TheScabList"

local ns = {}
for line in io.lines(ADDON .. ".toc") do
    local file = line:match("^([%w_]+%.lua)%s*$")
    if file then assert(loadfile(file))(ADDON, ns) end
end
M.Fire("ADDON_LOADED", ADDON)
M.Fire("PLAYER_LOGIN")

local passed, failed = 0, 0
local function test(name, fn)
    M.Advance(120)
    M.Reset()
    ns.ResetLoot()
    ns.ResetShare()
    TheScabListDB = ns.ApplyDefaults({}, ns.DEFAULTS)
    ns.db = TheScabListDB
    SummonersUnionList = nil
    M.Fire("GROUP_ROSTER_UPDATE")
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS  " .. name)
    else failed = failed + 1; print("FAIL  " .. name .. "\n      " .. tostring(err)) end
end
local function eq(a, b, what)
    if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end
end
local function ok(v, what) if not v then error((what or "condition") .. " was false", 2) end end

local function lootGroup()
    M.SetGroup({ { name = "Tanky", class = "WARRIOR", leader = true }, { name = "Sneaky", class = "ROGUE", guild = "Loot Goblins" },
        { name = "Healy", class = "PRIEST" } })
    M.Fire("GROUP_JOINED")
    M.Fire("GROUP_ROSTER_UPDATE")
    M.instanceName, M.instanceType = "Shadowfang Keep", "party"
end
local function loot(fmt, ...) M.Fire("CHAT_MSG_LOOT", fmt:format(...)) end
local function popups()
    local out = {}
    for _, p in ipairs(M.popups) do if p.which == "THESCABLIST_NINJA" then out[#out + 1] = p end end
    return out
end

test("winning gear you needed but can't use asks about ninja looting", function()
    lootGroup()
    loot(LOOT_ROLL_NEED, "Tanky", M.Link(7720))
    loot(LOOT_ROLL_WON, "Tanky", M.Link(7720))
    local p = popups()
    eq(#p, 1, "asked")
    ok(p[1].text:find("Tanky-Whitemane rolled Need on Robe of the Magi and won it, but it's cloth and they're a warrior.", 1, true), "wording")
    StaticPopupDialogs.THESCABLIST_NINJA.OnAccept(nil, p[1].data)
    local r = ns.db.players["tanky-whitemane"]
    ok(r, "on the scab list")
    eq(r.kind, "ninja", "kind")
    eq(r.item, 7720, "item")
    eq(r.itemName, "Robe of the Magi", "item name")
    eq(r.check, "unusable", "check")
    eq(r.zone, "Shadowfang Keep", "zone")
    eq(r.quality, 3, "quality")
    eq(r.source, "you", "source")
    eq(r.by, ns.playerKey, "which of your characters")
    ok(r.lootAt and r.when, "times")
    loot(LOOT_ROLL_WON, "Tanky", M.Link(7720))
    eq(#popups(), 1, "asked once per item")
end)

test("item info comes from C_Item when the old global is gone", function()
    local old = GetItemInfo
    C_Item = { GetItemInfo = old }
    GetItemInfo = nil
    local fine, err = pcall(function()
        lootGroup()
        loot(LOOT_ROLL_NEED, "Tanky", M.Link(7720))
        loot(LOOT_ROLL_WON, "Tanky", M.Link(7720))
    end)
    GetItemInfo = old
    C_Item = nil
    ok(fine, tostring(err))
    eq(#popups(), 1, "asked")
end)

test("no item info at all still reads the link", function()
    local old = GetItemInfo
    GetItemInfo = nil
    local fine, err = pcall(function()
        lootGroup()
        loot(LOOT_ROLL_NEED, "Tanky", M.Link(7720))
        loot(LOOT_ROLL_WON, "Tanky", M.Link(7720))
    end)
    GetItemInfo = old
    ok(fine, tostring(err))
    eq(#popups(), 0, "no class check without item info")
end)

test("greed, gear they can use and greens don't ask", function()
    lootGroup()
    loot(LOOT_ROLL_NEED, "Sneaky", M.Link(1482))
    loot(LOOT_ROLL_WON, "Sneaky", M.Link(1482))
    loot(LOOT_ROLL_GREED, "Healy", M.Link(7720))
    loot(LOOT_ROLL_WON, "Healy", M.Link(7720))
    loot(LOOT_ROLL_NEED, "Tanky", M.Link(2033))
    loot(LOOT_ROLL_WON, "Tanky", M.Link(2033))
    loot(LOOT_ROLL_NEED, "Tanky", M.Link(6340))
    loot(LOOT_ROLL_WON, "Tanky", M.Link(6340))
    eq(#popups(), 0, "nothing to ask about")
end)

test("needing a bind on equip item they can't use mentions selling it", function()
    lootGroup()
    loot(LOOT_ROLL_NEED, "Healy", M.Link(1482))
    loot(LOOT_ROLL_WON, "Healy", M.Link(1482))
    local p = popups()
    eq(#p, 1, "asked")
    ok(p[1].text:find("it's one-handed swords and they're a priest. It's bind on equip, so it can be sold.", 1, true), "wording")
    eq(p[1].data.check, "boe", "check")
end)

local TANK = { name = "Tanky", class = "WARRIOR", leader = true }
local ROGUE = { name = "Sneaky", class = "ROGUE", guild = "Loot Goblins" }
local PRIEST = { name = "Healy", class = "PRIEST" }
local MAGE = { name = "Blasty", class = "MAGE" }
local function fullGroup()
    lootGroup()
    M.SetGroup({ TANK, ROGUE, PRIEST, MAGE })
    M.Fire("GROUP_ROSTER_UPDATE")
end
local function regroup(...)
    M.SetGroup({ ... })
    M.Fire("GROUP_ROSTER_UPDATE")
end

test("winning on Need and leaving soon after while the group carries on asks", function()
    fullGroup()
    loot(LOOT_ROLL_NEED, "Sneaky", M.Link(6340))
    loot(LOOT_ROLL_WON, "Sneaky", M.Link(6340))
    loot(LOOT_ITEM, "Sneaky", M.Link(6340))
    M.Advance(60)
    regroup(TANK, PRIEST, MAGE)
    eq(#popups(), 0, "waits to see if the group breaks up")
    M.Advance(60)
    local p = popups()
    eq(#p, 1, "asked about the one who left")
    ok(p[1].text:find("Sneaky-Whitemane got Fenrus' Hide and left the group 1 minute later.", 1, true), "wording")
    StaticPopupDialogs.THESCABLIST_NINJA.OnAccept(nil, p[1].data)
    eq(ns.db.players["sneaky-whitemane"].guild, "Loot Goblins", "guild kept")
end)

test("everyone leaving after the last boss doesn't ask", function()
    fullGroup()
    loot(LOOT_ROLL_NEED, "Sneaky", M.Link(6340))
    loot(LOOT_ROLL_WON, "Sneaky", M.Link(6340))
    M.Advance(30)
    regroup(TANK, PRIEST, MAGE)
    M.Advance(20)
    regroup(TANK)
    M.Advance(20)
    M.SetGroup(nil)
    M.Fire("GROUP_ROSTER_UPDATE")
    M.Advance(120)
    eq(#popups(), 0, "the run just ended")
    fullGroup()
    loot(LOOT_ROLL_NEED, "Healy", M.Link(7720))
    loot(LOOT_ROLL_WON, "Healy", M.Link(7720))
    M.popups = {}
    regroup(TANK, ROGUE, MAGE)
    M.Advance(10)
    regroup(MAGE)
    M.Advance(120)
    eq(#popups(), 0, "most of the group left too")
end)

test("greed, free pickups and leaving later don't ask", function()
    fullGroup()
    loot(LOOT_ROLL_GREED, "Sneaky", M.Link(6340))
    loot(LOOT_ROLL_WON, "Sneaky", M.Link(6340))
    loot(LOOT_ITEM, "Healy", M.Link(1156))
    M.Advance(30)
    regroup(TANK, MAGE)
    M.Advance(120)
    eq(#popups(), 0, "greed and pickups")
    regroup(TANK, ROGUE, PRIEST, MAGE)
    loot(LOOT_ROLL_NEED, "Sneaky", M.Link(1482))
    loot(LOOT_ROLL_WON, "Sneaky", M.Link(1482))
    M.Advance(300)
    regroup(TANK, PRIEST, MAGE)
    M.Advance(120)
    eq(#popups(), 0, "left five minutes later")
end)

test("a master looter getting a blue or epic asks", function()
    lootGroup()
    M.lootMethod, M.mlParty = "master", 1
    loot(LOOT_ITEM, "Sneaky", M.Link(1156))
    eq(#popups(), 0, "someone else getting it is fine")
    loot(LOOT_ITEM, "Tanky", M.Link(1156))
    local p = popups()
    eq(#p, 1, "asked")
    ok(p[1].text:find("Tanky-Whitemane was master looter and got Lavishly Jeweled Ring.", 1, true), "wording")
end)

test("loot outside dungeons and raids, and your own loot, is ignored", function()
    lootGroup()
    M.instanceType = "none"
    loot(LOOT_ROLL_NEED, "Tanky", M.Link(7720))
    loot(LOOT_ROLL_WON, "Tanky", M.Link(7720))
    eq(ns.LastLoot("tanky-whitemane"), nil, "not tracked in the open world")
    M.instanceType = "party"
    loot(LOOT_ROLL_YOU_WON, M.Link(7720))
    loot(LOOT_ITEM_SELF, M.Link(1156))
    eq(#popups(), 0, "no prompts")
end)

test("/scab ninja and the menu only work for someone you saw get loot", function()
    lootGroup()
    ns.Slash("ninja Healy")
    ok(table.concat(M.chat, "\n"):find("haven't seen Healy-Whitemane get a blue or epic", 1, true), "refused")
    eq(ns.db.players["healy-whitemane"], nil, "not flagged")
    loot(LOOT_ROLL_WON, "Sneaky", M.Link(1482))
    local menu = M.OpenMenu("MENU_UNIT_PARTY", { unit = "party2" })
    local found
    for _, sub in ipairs(menu.items) do
        for _, item in ipairs(sub.items) do if item.text == "Report ninja looting (Shadowfang)" then found = item end end
    end
    ok(found, "menu entry")
    ns.Slash("ninja Sneaky")
    local r = ns.db.players["sneaky-whitemane"]
    ok(r, "flagged")
    eq(r.check, "manual", "by hand")
    ok(ns.Describe(ns.Status("sneaky-whitemane")):find("ninja looting Shadowfang", 1, true), "description")
    menu = M.OpenMenu("MENU_UNIT_PARTY", { unit = "party2" })
    found = nil
    for _, sub in ipairs(menu.items) do
        for _, item in ipairs(sub.items) do if item.text == "Take Sneaky-Whitemane off your scab list" then found = item end end
    end
    ok(found, "remove entry once they're on it")
    found.fn()
    eq(ns.db.players["sneaky-whitemane"], nil, "removed from the menu")
end)

test("prompts can be turned off", function()
    lootGroup()
    ns.Slash("set prompt off")
    loot(LOOT_ROLL_NEED, "Tanky", M.Link(7720))
    loot(LOOT_ROLL_WON, "Tanky", M.Link(7720))
    eq(#popups(), 0, "not asked")
    ok(ns.LastLoot("tanky-whitemane"), "still remembered for /scab ninja")
end)

test("scabs warn you when they invite you or are in your group", function()
    ns.Flag("badlead-whitemane", { name = "Badlead-Whitemane", itemName = "Robe of the Magi", check = "unusable" }, true)
    M.Fire("PARTY_INVITE_REQUEST", "Badlead")
    eq(#M.alerts, 1, "invite warning")
    ok(M.alerts[1]:find("Badlead-Whitemane invited you to a group: you flagged them for ninja looting Robe of the Magi", 1, true), "wording")
    M.SetGroup({ { name = "Badlead" } })
    M.Fire("GROUP_ROSTER_UPDATE")
    eq(#M.alerts, 2, "group warning")
    M.Fire("GROUP_ROSTER_UPDATE")
    eq(#M.alerts, 2, "once per group")
    ns.Slash("set warninvite off")
    M.Fire("PARTY_INVITE_REQUEST", "Badlead")
    eq(#M.alerts, 2, "invite warning off")
end)

test("only confirmed ninja looters on the union list warn you", function()
    SummonersUnionList = { players = {
        ["badlead-whitemane"] = { name = "Badlead", accounts = 2, kicks = 1, ninja = 3, ninjaConfirmed = 2, ninjaListed = true, day = ns.Today() },
        ["maybe-whitemane"] = { name = "Maybe", accounts = 0, ninja = 1, ninjaConfirmed = 0, ninjaListed = false, day = ns.Today() },
        ["kicker-whitemane"] = { name = "Kicker", accounts = 4, kicks = 3, ninja = 0, listed = true, day = ns.Today() },
    } }
    M.Fire("PARTY_INVITE_REQUEST", "Badlead")
    ok(M.alerts[1]:find("reported for ninja looting by 3 players on the union list, 2 confirmed by Blizzard", 1, true), "listed one warns")
    M.Fire("PARTY_INVITE_REQUEST", "Maybe")
    M.Fire("PARTY_INVITE_REQUEST", "Kicker")
    eq(#M.alerts, 1, "below threshold and summon-kick-only entries don't")
    eq(ns.Status("kicker-whitemane").list, nil, "summon-kicks are The Summoners Union's")
    ns.Slash("check Maybe")
    ok(table.concat(M.chat, "\n"):find("reported for ninja looting by 1 player on the union list, not enough to warn yet", 1, true), "check")
    ns.Slash("set list off")
    eq(ns.Status("badlead-whitemane").list, nil, "list can be turned off")
end)

test("the shared window shows your scabs and the scab list", function()
    ns.Flag("tanky-whitemane", { name = "Tanky-Whitemane", itemName = "Robe of the Magi", check = "unusable", note = "needed it as a warrior" }, true)
    SummonersUnionList = { players = {
        ["badlead-whitemane"] = { name = "Badlead", ninja = 3, ninjaConfirmed = 2, ninjaListed = true, day = ns.Today() },
        ["kicker-whitemane"] = { name = "Kicker", accounts = 4, kicks = 3, ninja = 0, day = ns.Today() },
    } }
    ns.ToggleWindow()
    local frame, rows, tabs = ns.ListWindow()
    eq(frame.title.text, "The Scab List", "title")
    ok(tabs.scabs and tabs.scablist, "tabs")
    eq(rows[1].name.text, "Tanky-Whitemane", "your scab")
    ok(rows[1].what.text:find("ninja looted Robe of the Magi, rolled Need on gear they can't use", 1, true), "what")
    ok(rows[1].remove.shown, "can remove your own")
    ok(frame.summary.text:find("Scabs you flagged: 1   Ninja looters on the list: 1", 1, true), "summary")
    tabs.scablist.scripts.OnClick(tabs.scablist)
    eq(rows[1].name.text, "Badlead", "list entry")
    ok(rows[1].what.text:find("3 reports, 2 confirmed", 1, true), "counts")
    ok(not rows[2].shown, "summon-kick entries left out")
    tabs.scabs.scripts.OnClick(tabs.scabs)
    rows[1].remove.scripts.OnClick(rows[1].remove)
    eq(ns.db.players["tanky-whitemane"], nil, "removed from the window")
end)

test("player tooltips and the minimap button", function()
    ns.Flag("tanky-whitemane", { name = "Tanky-Whitemane", itemName = "Robe of the Magi", check = "unusable" }, true)
    M.SetGroup({ { name = "Tanky", class = "WARRIOR" } })
    GameTooltip.GetUnit = function() return "Tanky", "party1" end
    GameTooltip.scripts.OnTooltipSetUnit(GameTooltip)
    ok(table.concat(M.tooltip, "\n"):find("Scab List: you flagged them for ninja looting Robe of the Magi", 1, true), "tooltip line")
    local b = ns.MinimapButton and ns.MinimapButton() or UnionHub.button
    ok(b and b.shown, "minimap button")
    M.tooltip = {}
    b.scripts.OnEnter(b)
    ok(table.concat(M.tooltip, "\n"):find("Scabs you flagged: 1", 1, true), "minimap tooltip")
    b.scripts.OnClick(b, "RightButton")
    eq(M.openedCategory, 4242, "right-click opens the options")
end)

test("removals made in Union Hall happen at login", function()
    ns.Flag("tanky-whitemane", { name = "Tanky" }, true)
    ns.Flag("newer-whitemane", { name = "Newer" }, true)
    local t = time()
    ns.db.players["newer-whitemane"].when = t + 100
    SummonersUnionList = { players = {}, unflag = { players = { ["tanky-whitemane"] = t }, scabs = { ["tanky-whitemane"] = t, ["newer-whitemane"] = t } } }
    ns.ApplyRemovals()
    eq(ns.db.players["tanky-whitemane"], nil, "removed")
    ok(ns.db.players["newer-whitemane"], "flagged again after, kept")
    ok(table.concat(M.chat, "\n"):find("Took 1 player off your scab list that you removed in Union Hall.", 1, true), "says so")
end)

test("the options panel registers and changes settings", function()
    ns.OpenOptions()
    eq(M.openedCategory, 4242, "opened")
    local controls = ns.OptionControls()
    controls.warnInGroup:SetChecked(false)
    controls.warnInGroup.scripts.OnClick(controls.warnInGroup)
    eq(ns.db.settings.warnInGroup, false, "checkbox changes the setting")
end)

test("each region only sees its own scab list", function()
    SummonersUnionList = { regions = {
        us = { players = {} },
        eu = { players = { ["badlead-whitemane"] = { name = "Badlead", ninja = 3, ninjaConfirmed = 2, ninjaListed = true, day = ns.Today() } } },
    } }
    M.region = "US"
    M.Fire("PARTY_INVITE_REQUEST", "Badlead")
    eq(#M.alerts, 0, "an EU report doesn't warn you in the US")
    M.region = "EU"
    M.Fire("PARTY_INVITE_REQUEST", "Badlead")
    eq(#M.alerts, 1, "it does in the EU")
    M.region = nil
    ns.Flag("tank-whitemane", { name = "Tank" }, true)
    eq(ns.db.players["tank-whitemane"].region, "us", "your flags remember the region")
end)


test("flags go to your guild and group, and come back when removed", function()
    lootGroup()
    ns.Flag("sneaky-whitemane", { name = "Sneaky", itemName = "Shadowfang", check = "unusable" }, true)
    M.Advance(5)
    local guild, party = 0, 0
    for _, m in ipairs(M.sent) do
        if m.prefix == "SCABLIST" and m.text:lower():find("~f~sneaky-whitemane", 1, true) then
            if m.chatType == "GUILD" then guild = guild + 1 elseif m.chatType == "PARTY" then party = party + 1 end
        end
    end
    eq(guild, 1, "guild")
    eq(party, 1, "party")
    M.sent = {}
    ns.Unflag("sneaky-whitemane")
    M.Advance(5)
    local x = 0
    for _, m in ipairs(M.sent) do if m.text:lower():find("~x~sneaky-whitemane", 1, true) then x = x + 1 end end
    eq(x, 2, "retracted")
end)

test("a guild share warns, a group share is only a gray line", function()
    local text = "1~F~Sneaky-Whitemane~" .. ns.Today() .. "~Shadowfang"
    M.Fire("CHAT_MSG_ADDON", "SCABLIST", text, "PARTY", "Stranger")
    ok(not ns.Status("sneaky-whitemane").flagged, "group share doesn't warn")
    M.units.target = { name = "Sneaky" }
    local lines = ns.hub.unitLines("target")
    ok(lines and lines[1][1]:find("you grouped with", 1, true), "gray line")
    M.Fire("CHAT_MSG_ADDON", "SCABLIST", text, "GUILD", "Pal")
    local s = ns.Status("sneaky-whitemane")
    ok(s.flagged, "guild share warns")
    ok(ns.Describe(s):find("in your guild", 1, true), "described")
end)

test("shared flags never go into your own list", function()
    M.Fire("CHAT_MSG_ADDON", "SCABLIST", "1~F~Sneaky-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Pal")
    eq(ns.db.players["sneaky-whitemane"], nil, "own list untouched")
    M.sent = {}
    M.Fire("CHAT_MSG_ADDON", "SCABLIST", "1~Q~0", "GUILD", "Other")
    M.Advance(5)
    eq(#M.sent, 0, "others' flags aren't passed on")
end)


local function ownRecords(n)
    for i = 1, n do
        ns.db.players["player" .. i .. "-whitemane"] = { name = "Player" .. i .. "-Whitemane", source = "you", when = time() - i, killAt = time() - i, itemName = "Shadowfang" }
    end
end
local function sentData()
    local n = 0
    for _, m in ipairs(M.sent) do if m.text:find("~F~", 1, true) then n = n + 1 end end
    return n
end

local function query(chatType, from, roll)
    local old = math.random
    math.random = function() return roll or 0 end
    M.Fire("CHAT_MSG_ADDON", "SCABLIST", "1~Q~0", chatType, from)
    math.random = old
end

test("catch-up replies go out one at a time", function()
    ownRecords(40)
    M.sent = {}
    query("GUILD", "Newbie", 0)
    M.Advance(2)
    eq(sentData(), 0, "waits a few seconds first")
    M.Advance(1)
    eq(sentData(), 1, "then the first one")
    M.Advance(1.2)
    eq(sentData(), 2, "then one per tick")
    M.Advance(12.1)
    eq(sentData(), 12, "steady pace")
    M.Advance(60)
    eq(sentData(), 40, "all of them get there")
    local seen = {}
    for _, m in ipairs(M.sent) do seen[m.text:match("~F~([^~]+)")] = true end
    eq(ns.Count(seen), 40, "each record once")
end)

test("guildmates wait a bit and only one of them answers a catch-up", function()
    ownRecords(3)
    M.sent = {}
    query("GUILD", "Newbie", 1)
    M.Advance(5)
    eq(sentData(), 0, "nobody answers right away")
    M.Fire("CHAT_MSG_ADDON", "SCABLIST", "1~F~Sneaky-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Pal")
    M.Advance(30)
    eq(sentData(), 0, "someone else answered first, so we don't")
    ok(ns.SharedFor("sneaky-whitemane"), "their answer still counts")
    query("GUILD", "Another", 1)
    M.Advance(20)
    eq(sentData(), 3, "nobody beat us this time")
    M.sent = {}
    query("GUILD", "Third", 0)
    M.Advance(30)
    eq(#M.sent, 0, "one answer per channel every ten minutes")
    M.Advance(600)
    query("GUILD", "Fourth", 0)
    M.Advance(30)
    eq(sentData(), 3, "after the cooldown we answer again")
end)

test("a lot of guildmates hearing one query send one answer between them", function()
    ownRecords(2)
    local answered = 0
    for i = 1, 25 do
        ns.ResetShare()
        M.sent = {}
        query("GUILD", "Newbie", (i - 1) / 25)
        M.Advance(3 + 12 * (i - 1) / 25 - 0.5)
        if answered > 0 then M.Fire("CHAT_MSG_ADDON", "SCABLIST", "1~F~Sneaky-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Pal") end
        M.Advance(60)
        if sentData() > 0 then answered = answered + 1 end
    end
    eq(answered, 1, "only the first one answers")
end)

test("someone flooding messages gets ignored for the session", function()
    for i = 1, 60 do
        M.Fire("CHAT_MSG_ADDON", "SCABLIST", "1~F~Player" .. i .. "-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Spammer")
    end
    ok(ns.SharedFor("player60-whitemane"), "sixty in a minute is fine")
    eq(#M.chat, 0, "nothing said yet")
    M.Fire("CHAT_MSG_ADDON", "SCABLIST", "1~F~Player61-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Spammer")
    eq(ns.SharedFor("player61-whitemane"), nil, "over the limit is dropped")
    eq(#M.chat, 1, "one line")
    ok(M.chat[1]:find("Ignoring Spammer-Whitemane: they sent more than 60 messages in a minute.", 1, true), "wording")
    M.Advance(120)
    M.Fire("CHAT_MSG_ADDON", "SCABLIST", "1~F~Player62-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Spammer")
    eq(ns.SharedFor("player62-whitemane"), nil, "still ignored later")
    eq(#M.chat, 1, "said only once")
    eq(#M.sent, 0, "nobody gets messaged")
    for i = 1, 50 do
        M.Fire("CHAT_MSG_ADDON", "SCABLIST", "1~F~Busy" .. i .. "-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Pal")
    end
    M.Advance(60)
    for i = 51, 100 do
        M.Fire("CHAT_MSG_ADDON", "SCABLIST", "1~F~Busy" .. i .. "-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Pal")
    end
    ok(ns.SharedFor("busy100-whitemane"), "a busy but normal sender is fine")
    eq(#M.chat, 1, "and not called out")
end)

test("protected units from the game are left alone instead of erroring", function()
    local secret = setmetatable({}, { __tostring = function() return "<secret>" end })
    local oldSecret, oldIsPlayer, oldExists = issecretvalue, UnitIsPlayer, UnitExists
    issecretvalue = function(v) return v == secret end
    UnitIsPlayer = function(u) if u == secret then error("Secret values are only allowed during untainted execution") end return oldIsPlayer(u) end
    UnitExists = function(u) if u == secret then error("Secret values are only allowed during untainted execution") end return oldExists(u) end
    local okKey, key = pcall(ns.UnitKey, secret)
    issecretvalue, UnitIsPlayer, UnitExists = oldSecret, oldIsPlayer, oldExists
    ok(okKey, "UnitKey didn't error")
    eq(key, nil, "no key for a protected unit")
end)

test("other addons get side tabs, an All view and a search box", function()
    local function fake(id, title, short, order, specs, summary)
        local list = {}
        for i, spec in ipairs(specs) do
            local t = { id = id .. i, label = spec[1], group = spec[2], items = { { name = spec[1] .. " Guy" } } }
            t.collect = function() return t.items end
            t.text = function(r) return r.name, "did a thing", "today" end
            t.remove = function(r)
                t.removed = r.name
                t.items = {}
            end
            list[i] = t
        end
        return { id = id, title = title, short = short, order = order, tabs = list, summary = function() return summary end }
    end
    local a, b = fake("sutest", "The Summoners Union", "SU", 10, { { "All" }, { "Players", "warn" }, { "Guilds", "warn" }, { "Community", "warn" }, { "Union list", "warn" } }, "Your flags: 1"), fake("soltest", "Solidarity", "Ally", 30, { { "Your allies", "ally" }, { "Last run" }, { "Ally list", "ally" } }, "Allies: 2")
    UnionHub:Register(a)
    UnionHub:Register(b)
    if not UnionHub.frame then UnionHub:Toggle() end
    local frame, rows, tabs = UnionHub:Window()
    if not frame:IsShown() then frame:Show() end
    frame.search:SetText("")
    local sides = UnionHub.sideTabs
    local function click(btn) btn.scripts.OnClick(btn) end
    local function shown(set, axis)
        local out = {}
        for _, btn in pairs(set) do if btn.shown then out[#out + 1] = btn end end
        table.sort(out, function(x, y) return x.point[axis] < y.point[axis] end)
        return out
    end
    local function labels()
        local out = {}
        for i, btn in ipairs(shown(tabs, 2)) do out[i] = btn.text end
        return table.concat(out, ",")
    end
    local function names(m)
        local out = {}
        for i, t in ipairs(m.tabs) do out[i] = t.label end
        return table.concat(out, ",")
    end
    local function visible()
        local out = {}
        for _, row in ipairs(rows) do if row.shown then out[#out + 1] = row end end
        return out
    end
    local function find(name)
        for _, row in ipairs(visible()) do if row.name.text == name then return row end end
    end
    local function fits()
        for _, btn in ipairs(shown(tabs, 2)) do
            ok(btn.w >= btn:GetStringWidth() + 20, btn.text .. " fits its text")
            ok(btn.point[2] >= 0 and btn.point[2] + btn.w <= frame:GetWidth() - 18 - frame.search.w, btn.text .. " stays left of the search box")
            eq(btn.point[3], -30, btn.text .. " on the top row")
        end
        local left = frame:GetWidth()
        for _, btn in ipairs({ frame.options, unpack(frame.extra) }) do
            if btn.shown ~= false then left = math.min(left, frame:GetWidth() + btn.point[2] - btn.w) end
        end
        ok(16 + frame.summary.w <= left, "summary stops before the buttons")
        eq(frame:GetHeight(), 440, "same height as before")
        eq(rows[1].point[3], -60, "list where it was")
    end
    local warn
    for _, m in ipairs({ a, b }) do
        for _, t in ipairs(m.tabs) do if t.group == "warn" and not warn then warn = t end end
    end

    local side = shown(sides, 5)
    eq(#side, 4, "All plus one per addon")
    local tips = {}
    for i, btn in ipairs(side) do
        tips[5 - i] = btn.tip
        eq(btn.point[2], frame, "anchored to the window")
        eq(btn.point[3], "TOPRIGHT", "on the right side")
        eq(btn.point[4], 0, "flush with the window")
        eq(btn.point[5], -36 - (#side - i) * 46, "evenly spaced")
        ok(btn.w == 40 and btn.h == 40, "big icons")
        ok(btn.h - btn.point[5] <= frame:GetHeight(), "fits beside the window")
    end
    local want = { "All" }
    for _, m in ipairs(UnionHub.modules) do want[#want + 1] = m.title end
    eq(table.concat(tips, ","), table.concat(want, ","), "side tabs in order")

    for _, m in ipairs({ ns.hub, a, b }) do
        click(sides[m.id])
        eq(labels(), names(m), m.title .. " filters")
        eq(frame.summary.text, m.summary(), m.title .. " summary only")
        ok(sides[m.id].checked and not sides["@all"].checked, m.title .. " side tab checked")
        ok(tabs[UnionHub.tab].highlit and UnionHub:CurrentTab().module == m, m.title .. " filter highlighted")
        fits()
    end
    eq(find(b.tabs[1].label .. " Guy").what.text, "did a thing", "no tag outside All")

    click(sides["@all"])
    eq(labels(), "Everything,Warnings,Allies", "All filters")
    ok(sides["@all"].checked, "All checked")
    fits()
    local row = find(warn.label .. " Guy")
    ok(row, "own warnings in Everything")
    eq(row.what.text, "[" .. warn.module.short .. "] did a thing", "tagged with its addon")
    local function inAll(name)
        for _, e in ipairs(UnionHub:Entries(UnionHub:CurrentTab())) do
            if (e.def.text(e.item)) == name then return e end
        end
    end
    for _, m in ipairs({ a, b }) do
        for _, t in ipairs(m.tabs) do
            if t.group then
                ok(inAll(t.label .. " Guy"), t.label .. " shows in All")
            else
                ok(not inAll(t.label .. " Guy"), t.label .. " stays out of All")
            end
        end
    end
    click(tabs["@allies"])
    for _, r in ipairs(visible()) do ok(r.tabDef.group == "ally", "only allies") end
    click(tabs["@warnings"])
    for _, r in ipairs(visible()) do ok(r.tabDef.group == "warn", "only warnings") end
    row = find(warn.label .. " Guy")
    click(row.remove)
    eq(warn.removed, warn.label .. " Guy", "remove goes to the addon that owns the row")
    ok(not find(warn.label .. " Guy"), "gone from All")
    warn.items = { { name = "Sneaky Pete" }, { name = "Honest Abe" } }

    frame.search:SetText("PETE")
    frame.search.scripts.OnTextChanged(frame.search)
    eq(#visible(), 1, "search narrows All")
    eq(visible()[1].name.text, "Sneaky Pete", "case doesn't matter")
    click(sides[warn.module.id])
    click(tabs[warn.id])
    eq(#visible(), 1, "search applies to addon tabs too")
    frame.search:SetText("")
    frame.search.scripts.OnTextChanged(frame.search)
    eq(#visible(), 2, "clearing the search shows everything")

    click(tabs[b.tabs[2].id])
    click(sides["@all"])
    ok(tabs["@warnings"].highlit, "All remembers its filter")
    click(sides[b.id])
    ok(tabs[b.tabs[2].id].highlit and sides[b.id].checked, "addon remembers its filter")
    eq(visible()[1].name.text, b.tabs[2].label .. " Guy", "and shows it")

    UnionHub:Unregister(a.id)
    UnionHub:Unregister(b.id)
    eq(#shown(sides, 5), 0, "no side tabs alone")
    eq(labels(), names(ns.hub), "own filters again")
    fits()
end)

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
