-- The AddOns list line (AddonListTooltip.lua). Loaded by Tests/run.lua, which
-- passes the harness table T. Returns a list of { name, fn } cases.
--
-- The native updater is modelled as clear, populate, show; the file under test
-- post-hooks it.

local T = ...

local RELEASE, DEV = "Foundry-1.0", "Foundry-1.0_DevBuild"
local GUID = "Player-1-0000ABCD"
local PREFIX = "AddOns that can use it: "

local MOCKED = {
    "hooksecurefunc", "AddonTooltip", "AddonTooltip_Update", "UnitGUID",
    "issecretvalue", "C_StringUtil", "NORMAL_FONT_COLOR",
}

local tests = {}
local function test(name, fn)
    tests[#tests + 1] = { name = name, fn = function()
        local saved = {}
        for _, key in ipairs(MOCKED) do saved[key] = _G[key] end
        local ok, err = pcall(fn)
        for _, key in ipairs(MOCKED) do _G[key] = saved[key] end
        if not ok then error(err, 0) end
    end }
end

local function foundry(folder, extra)
    local entry = { folder = folder, title = folder }
    for k, v in pairs(extra or {}) do entry[k] = v end
    return entry
end

local function stripMarkup(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]+:", ""):gsub("|r", "")
        :gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|n", ""))
end

-- addons: array of { folder, title, deps, optional, disabled, loaded }.
-- disabled is the state for the current character; loaded defaults to true.
local function world(addons, options)
    options = options or {}
    T.installMocks("1.0.0")
    local w = { addons = addons, calls = { required = 0, optional = 0, count = 0 }, stripArgs = {} }

    local function entry(key)
        if type(key) == "number" then return addons[key] end
        for _, addon in ipairs(addons) do
            if addon.folder == key then return addon end
        end
    end

    _G.Enum = { AddOnEnableState = { None = 0, Some = 1, All = 2 } }
    _G.NORMAL_FONT_COLOR = { r = 1, g = 0.82, b = 0 }
    _G.issecretvalue = function(value) return value ~= nil and value == w.secret end
    w.guid = GUID
    _G.UnitGUID = function() return w.guid end
    _G.C_AddOns = {
        GetNumAddOns = function()
            w.calls.count = w.calls.count + 1
            return #addons
        end,
        GetAddOnInfo = function(key)
            local addon = entry(key)
            return addon.folder, addon.title
        end,
        GetAddOnName = function(key) return entry(key).folder end,
        GetAddOnDependencies = function(key)
            w.calls.required = w.calls.required + 1
            return unpack(entry(key).deps or {})
        end,
        GetAddOnOptionalDependencies = function(key)
            w.calls.optional = w.calls.optional + 1
            return unpack(entry(key).optional or {})
        end,
        IsAddOnLoaded = function(key)
            local loaded = entry(key).loaded
            if loaded == "loading" then return true, false end
            if loaded == false then return false, false end
            return true, true
        end,
        -- A bare name, or no character, reads as enabled: only the GUID
        -- reports a disabled addon.
        GetAddOnEnableState = function(key, character)
            if character == GUID and entry(key).disabled then return 0 end
            return 2
        end,
    }
    _G.C_StringUtil = {
        StripHyperlinks = function(text, ...)
            w.stripArgs = { n = select("#", ...), ... }
            return stripMarkup(text)
        end,
    }
    _G.hooksecurefunc = function(name, hook)
        local original = assert(_G[name], "nothing to hook: " .. name)
        _G[name] = function(...)
            original(...)
            hook(...)
        end
    end

    local tooltip = { lines = {}, shows = 0 }
    function tooltip:SetOwner(owner) self.owner = owner end
    function tooltip:GetOwner() return self.owner end
    function tooltip:ClearLines() self.lines = {} end
    function tooltip:AddLine(text, r, g, b, wrap)
        self.lines[#self.lines + 1] = { text = text, wrap = wrap }
    end
    function tooltip:Show() self.shows = self.shows + 1 end
    _G.AddonTooltip = tooltip
    w.tooltip = tooltip

    function w.blizzardLoads()
        _G.AddonTooltip_Update = function(owner)
            tooltip:ClearLines()
            tooltip:AddLine(addons[owner:GetID()].title)
            tooltip:AddLine("native notes", 1, 1, 1, true)
            tooltip:AddLine("native memory")
            tooltip:Show()
        end
    end
    if options.blizzardLate then
        _G.AddonTooltip_Update = nil
    else
        w.blizzardLoads()
    end

    function w.load(folder)
        assert(loadfile(T.foundryRoot .. "/AddonListTooltip.lua"))(folder)
    end

    local row = {}
    function row:GetID() return self.id end
    function w.hover(folder, redraws)
        for index, addon in ipairs(addons) do
            if addon.folder == folder then row.id = index end
        end
        tooltip:SetOwner(row)
        for _ = 1, redraws or 1 do _G.AddonTooltip_Update(row) end
    end

    -- The lines after Blizzard's three, which must be intact and in order.
    function w.added()
        T.eq(tooltip.lines[1].text, addons[row.id].title, "native title")
        T.eq(tooltip.lines[2].text, "native notes", "native notes")
        T.eq(tooltip.lines[3].text, "native memory", "native memory")
        local extra = {}
        for i = 4, #tooltip.lines do extra[#extra + 1] = tooltip.lines[i] end
        return extra
    end

    function w.expectLine(expected)
        local extra = w.added()
        T.eq(#extra, 1, "added lines")
        T.eq(extra[1].text, expected, "line text")
        T.eq(extra[1].wrap, true, "line wraps")
    end
    function w.expectNone(why)
        T.eq(#w.added(), 0, why or "no added line")
    end

    return w
end

local function standard(options)
    return world({
        foundry(RELEASE),
        { folder = "Homestead", title = "Homestead", deps = { RELEASE } },
        { folder = "Other", title = "Other" },
    }, options)
end

test("the line is appended once per redraw and never carried to another row", function()
    local w = standard()
    w.load(RELEASE)
    w.hover(RELEASE, 25)
    w.expectLine(PREFIX .. "Homestead")
    w.hover("Other", 3)
    w.expectNone("unrelated row")
    w.hover(RELEASE)
    w.expectLine(PREFIX .. "Homestead")
end)

test("the tooltip is resized after the line is added", function()
    local w = standard()
    w.load(RELEASE)
    w.hover(RELEASE)
    T.eq(w.tooltip.shows, 2, "native Show plus one")
end)

test("a tooltip owned by something else is left alone", function()
    local w = standard()
    w.load(RELEASE)
    w.hover(RELEASE)
    w.tooltip:SetOwner({})
    local row = { GetID = function() return 1 end }
    _G.AddonTooltip_Update(row)
    T.eq(#w.tooltip.lines, 3, "only native lines")
end)

test("Blizzard's list loading later attaches the hook once", function()
    local w = standard({ blizzardLate = true })
    local before = #T.frames
    w.load(RELEASE)
    T.eq(#T.frames, before + 1, "one listener")
    local listener = T.frames[#T.frames]
    T.Fire(listener, "ADDON_LOADED", "SomethingElse")
    T.eq(_G.AddonTooltip_Update, nil, "not attached early")
    w.blizzardLoads()
    T.Fire(listener, "ADDON_LOADED", "Blizzard_AddOnList")
    T.eq(#listener.calls.UnregisterEvent, 1, "listener released")
    T.Fire(listener, "ADDON_LOADED", "Blizzard_AddOnList")
    w.hover(RELEASE)
    w.expectLine(PREFIX .. "Homestead")
end)

test("an embedded folder installs nothing", function()
    local w = standard()
    local native = _G.AddonTooltip_Update
    local before = #T.frames
    w.load("Homestead")
    T.eq(_G.AddonTooltip_Update, native, "no hook")
    T.eq(#T.frames, before, "no listener")
end)

test("both standalone copies serve only their own row, in either load order", function()
    for _, order in ipairs({ { RELEASE, DEV }, { DEV, RELEASE } }) do
        local w = world({
            foundry(RELEASE),
            foundry(DEV, { optional = { RELEASE } }),
            { folder = "Homestead", title = "Homestead", deps = { RELEASE } },
        })
        w.load(order[1])
        w.load(order[2])
        for _, folder in ipairs(order) do
            w.hover(folder, 5)
            w.expectLine(PREFIX .. "Homestead")
        end
        w.hover("Homestead")
        w.expectNone("consumer row")
    end
end)

test("a copy serves its row when an embedded copy won the bootstrap", function()
    local w = standard()
    local winner = { SOURCE = "Homestead" }
    _G.Foundry_1_0 = winner
    w.load(RELEASE)
    w.hover(RELEASE)
    w.expectLine(PREFIX .. "Homestead")
    T.eq(_G.Foundry_1_0, winner, "library untouched")
    T.eq(next(winner, next(winner)), nil, "nothing added to the library")
end)

test("an older standalone copy without the file gets no line", function()
    local w = world({
        foundry(RELEASE),
        foundry(DEV),
        { folder = "Homestead", title = "Homestead", deps = { RELEASE } },
    })
    w.load(DEV)
    w.hover(RELEASE)
    w.expectNone("older release row")
end)

test("a disabled-but-loaded, unloaded or loading Foundry gets no line", function()
    local w = standard()
    w.load(RELEASE)
    w.hover(RELEASE)
    w.expectLine(PREFIX .. "Homestead")

    w.addons[1].disabled = true
    w.hover(RELEASE)
    w.expectNone("disabled for this character")

    w.addons[1].disabled = nil
    for _, state in ipairs({ false, "loading" }) do
        w.addons[1].loaded = state
        w.hover(RELEASE)
        w.expectNone("loaded = " .. tostring(state))
    end
end)

test("a missing or secret player GUID gets no line", function()
    local w = standard()
    w.load(RELEASE)
    w.guid = nil
    w.hover(RELEASE)
    w.expectNone("missing GUID")
    w.secret = {}
    w.guid = w.secret
    w.hover(RELEASE)
    w.expectNone("secret GUID")
end)

test("direct required and optional consumers are listed once each, by cleaned title", function()
    local w = world({
        foundry(RELEASE),
        foundry(DEV, { optional = { RELEASE } }),
        { folder = "Zed", title = "|cff00ff00zed|r", deps = { "Ace3", "foundry-1.0" } },
        { folder = "Sentry", title = "Sentry", optional = { "LibStub", DEV } },
        { folder = "Both", title = "|cnGREEN_FONT_COLOR:Both|r|n", deps = { RELEASE }, optional = { DEV } },
        { folder = "Off", title = "[Off] |TInterface\\Icon:0|t|A:atlas:0:0|aAddon",
            deps = { RELEASE }, disabled = true, loaded = false },
        { folder = "Sift", title = "Sift", deps = { RELEASE } },
        { folder = "Sift_DevBuild", title = "Sift", deps = { DEV } },
        { folder = "NoTitle", deps = { RELEASE } },
        { folder = "IconOnly", title = "|TInterface\\Icon:0|t ", deps = { RELEASE } },
        { folder = "Sift_Helper", title = "Helper", deps = { "Sift" } },
    })
    w.load(RELEASE)
    w.hover(RELEASE)
    w.expectLine(PREFIX .. "[Off] Addon, Both, IconOnly, NoTitle, Sentry, Sift, Sift, zed")
    T.eq(w.stripArgs.n, 3, "atlases and textures are not maintained")
    T.eq(w.stripArgs[1], false, "color stripped")
    T.eq(w.stripArgs[2], true, "brackets kept")
    T.eq(w.stripArgs[3], true, "newlines stripped")
end)

test("a long list keeps every name through the last", function()
    local addons = { foundry(RELEASE) }
    local names = {}
    for i = 1, 150 do
        names[i] = string.format("Consumer %03d", i)
        addons[i + 1] = { folder = "C" .. i, title = names[i], deps = { RELEASE } }
    end
    local w = world(addons)
    w.load(RELEASE)
    w.hover(RELEASE)
    w.expectLine(PREFIX .. table.concat(names, ", "))
end)

test("the installation is scanned once, however long the hover", function()
    local w = standard()
    w.load(RELEASE)
    T.eq(w.calls.count, 0, "nothing scanned at load")
    w.hover(RELEASE, 50)
    w.hover("Other", 5)
    w.hover(RELEASE, 50)
    T.eq(w.calls.count, 1, "scans")
    T.eq(w.calls.required, 2, "required dependency calls")
    -- Homestead matches on its required list, so only Other is asked.
    T.eq(w.calls.optional, 1, "optional dependency calls")
end)

test("an empty result adds nothing and is not scanned again", function()
    local w = world({ foundry(RELEASE), { folder = "Other", title = "Other" } })
    w.load(RELEASE)
    w.hover(RELEASE, 50)
    w.expectNone("no consumers")
    T.eq(w.tooltip.shows, 50, "native Show only")
    T.eq(w.calls.count, 1, "scans")
    T.eq(w.calls.required, 1, "required dependency calls")
    T.eq(w.calls.optional, 1, "optional dependency calls")
end)

return tests
