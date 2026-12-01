local _, ns = ...

local X = 16
local panel, category
local controls = {}

local function tooltipFor(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title, 1, 1, 1)
        GameTooltip:AddLine(text, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function header(y, text)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("TOPLEFT", X, y)
    fs:SetText(text)
end

local function checkbox(y, field, label, tip)
    local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", X, y)
    cb.label = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    cb.label:SetText(label)
    cb:SetScript("OnClick", function(self) ns.SetSetting(field, self:GetChecked() and true or false) end)
    tooltipFor(cb, label, tip)
    cb.Refresh = function(self) self:SetChecked(ns.db.settings[field] and true or false) end
    controls[field] = cb
end

local function refresh()
    if not ns.db then return end
    for _, c in pairs(controls) do c:Refresh() end
end

local function build()
    panel = CreateFrame("Frame", "TheScabListOptions")
    panel.name = ns.TITLE

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", X, -16)
    title:SetText(ns.TITLE)
    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetWidth(580)
    sub:SetJustifyH("LEFT")
    sub:SetText(("Version %s. Changes apply right away. /scab help lists the commands."):format(ns.VERSION))

    header(-70, "In dungeons and raids")
    checkbox(-90, "promptOnNinja", "Ask to flag ninja looters",
        "Ask when someone wins a blue or epic they rolled Need on but can't use, leaves within 10 minutes of getting one, or gets one while they are master looter. Nothing is flagged unless you click.")

    header(-130, "Warnings")
    checkbox(-150, "warnOnInvite", "Warn on invites from scabs",
        "Show a raid warning when someone on your scab list, or a confirmed ninja looter on the union list, invites you.")
    checkbox(-176, "warnInGroup", "Warn when one is in your group",
        "Show a raid warning when someone on your scab list, or a confirmed ninja looter on the union list, is in your group.")

    header(-216, "Sharing")
    checkbox(-236, "shareGuild", "Share with my guild",
        "Your scab list goes to guildmates who have The Scab List, and theirs comes to you. A scab your guild flagged warns you like your own.")
    checkbox(-262, "shareGroup", "Share with my group",
        "The same with the people in your group. Flags from people outside your guild only show as a gray line in the tooltip and never warn you.")
    checkbox(-288, "useList", "Use the union list",
        "Union Hall brings in a shared list where every ninja looting report is checked against Blizzard's data. Only reports Blizzard backs up warn you.")

    header(-328, "Display")
    checkbox(-348, "showMinimap", "Show the minimap button",
        "If The Summoners Union or Solidarity is also installed, they share one button.")

    local list = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    list:SetSize(110, 22)
    list:SetText("Open the list")
    list:SetScript("OnClick", function() ns.ToggleWindow() end)
    list:SetPoint("TOPLEFT", X, -388)

    panel:SetScript("OnShow", refresh)
    panel.OnCommit = function() end
    panel.OnDefault = function() ns.ResetSettings() end
    panel.OnRefresh = refresh
    panel.okay, panel.cancel, panel.default, panel.refresh = panel.OnCommit, panel.OnCommit, panel.OnDefault, refresh

    if Settings and Settings.RegisterCanvasLayoutCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, ns.TITLE)
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
    ns.Listen("SETTING_CHANGED", function() if panel:IsShown() then refresh() end end)
end

function ns.OpenOptions()
    if not panel then build() end
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("The options can't open during combat. Try again after the fight.")
        return
    end
    if category and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(category.GetID and category:GetID() or category.ID)
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end

ns.OnReady(function() if not panel then build() end end)

function ns.OptionControls() return controls, panel, category end
