-- Names the installed addons that can use Foundry on its own AddOns list entry.
--
-- Listed only in the standalone TOC. It does not depend on the library
-- bootstrap, so each standalone copy serves its own row even when another copy
-- won _G.Foundry_1_0.

local ADDON_NAME = ...

if ADDON_NAME ~= "Foundry-1.0" and ADDON_NAME ~= "Foundry-1.0_DevBuild" then return end

local FOUNDRY_FOLDERS = { ["foundry-1.0"] = true, ["foundry-1.0_devbuild"] = true }
local LINE_FORMAT = "Your installed addons that use it are: |cff66ddff%s|r"

-- nil until the first eligible hover; false when no installed addon qualifies.
local cachedLine

local function namesFoundry(...)
    for i = 1, select("#", ...) do
        if FOUNDRY_FOLDERS[select(i, ...):lower()] then return true end
    end
    return false
end

local function displayTitle(title, folder)
    if title then
        title = C_StringUtil.StripHyperlinks(title, false, true, true):match("^%s*(.-)%s*$")
    end
    if title and title ~= "" then return title end
    return folder
end

local function byTitle(a, b)
    if a.key ~= b.key then return a.key < b.key end
    if a.title ~= b.title then return a.title < b.title end
    return a.index < b.index
end

local function buildLine()
    local consumers = {}
    for index = 1, C_AddOns.GetNumAddOns() do
        local folder, title = C_AddOns.GetAddOnInfo(index)
        if not FOUNDRY_FOLDERS[folder:lower()]
            and (namesFoundry(C_AddOns.GetAddOnDependencies(index))
                or namesFoundry(C_AddOns.GetAddOnOptionalDependencies(index))) then
            title = displayTitle(title, folder)
            consumers[#consumers + 1] = { index = index, title = title, key = title:lower() }
        end
    end
    if #consumers == 0 then return false end

    table.sort(consumers, byTitle)
    local titles = {}
    for i = 1, #consumers do titles[i] = consumers[i].title end
    return LINE_FORMAT:format(table.concat(titles, ", "))
end

-- Runs after Blizzard has cleared and redrawn the tooltip, on entry and on every
-- frame of the hover.
local function appendLine(owner)
    local tooltip = AddonTooltip
    if not tooltip or tooltip:GetOwner() ~= owner then return end

    local index = owner:GetID()
    if C_AddOns.GetAddOnName(index) ~= ADDON_NAME then return end
    local _, loaded = C_AddOns.IsAddOnLoaded(index)
    if not loaded then return end

    -- The GUID is what Blizzard's own list passes as the current character.
    local guid = UnitGUID("player")
    if (issecretvalue and issecretvalue(guid)) or not guid then return end
    if C_AddOns.GetAddOnEnableState(index, guid) ~= Enum.AddOnEnableState.All then return end

    if cachedLine == nil then cachedLine = buildLine() end
    if not cachedLine then return end

    local color = NORMAL_FONT_COLOR
    tooltip:AddLine(cachedLine, color.r, color.g, color.b, true)
    tooltip:Show()
end

local function attach()
    hooksecurefunc("AddonTooltip_Update", appendLine)
end

if AddonTooltip_Update then
    attach()
else
    local listener = CreateFrame("Frame")
    listener:RegisterEvent("ADDON_LOADED")
    listener:SetScript("OnEvent", function(self, _, loadedName)
        if loadedName ~= "Blizzard_AddOnList" then return end
        self:UnregisterEvent("ADDON_LOADED")
        self:SetScript("OnEvent", nil)
        attach()
    end)
end
