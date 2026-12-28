-- Foundry.Commands test runner (plain Lua 5.1, no external dependencies).
--
-- Run from the Foundry repo root or anywhere:
--   lua5.1 Tests/run.lua
--
-- These tests are development-only: they are NOT listed in the shipped TOC.
-- They mock the handful of WoW globals the module uses, load the bootstrap +
-- module fresh per test, and assert behavior against the module's public
-- contract.

local realPrint = print  -- preserve the real print; tests mock _G.print

local scriptPath = (arg and arg[0]) or "Tests/run.lua"
local testsDir = scriptPath:match("^(.*)[/\\][^/\\]+$") or "."
local foundryRoot = testsDir .. "/.."

local T = {}

-- Captured chat output; the mocked print appends one entry per line.
T.output = {}

-- Install fresh WoW-global mocks. tocVersion drives IS_DEV_BUILD:
--   "@project-version@" or nil -> dev build (loud raise)
--   a real version string      -> release build (print + refuse)
function T.installMocks(tocVersion)
    T.output = {}
    -- Clear any SLASH_* globals left by a prior test.
    local stale = {}
    for k in pairs(_G) do
        if type(k) == "string" and k:find("^SLASH_") then
            stale[#stale + 1] = k
        end
    end
    for _, k in ipairs(stale) do _G[k] = nil end

    -- Clear Settings flavor globals so each test starts with no surface installed.
    -- Settings tests install exactly one surface (modern OR legacy OR neither) via
    -- their per-test helper after T.fresh(). Without this reset a surface set by
    -- a previous test would leak through to the next test's :New call.
    _G.Settings                     = nil
    _G.InterfaceOptions_AddCategory = nil
    _G.InterfaceOptionsFrame        = nil
    _G.CreateSettingsButtonInitializer = nil
    _G.TooltipDataProcessor = nil
    _G.C_EventUtils = nil
    _G.C_RestrictedActions = nil
    _G.Enum = nil
    -- The acedb_parity harness installs permissive C_GameRules/strlenutf8
    -- stubs for its own AceDB-side loads; clear them here so a later suite
    -- in the same process can't silently inherit them.
    _G.C_GameRules = nil
    _G.strlenutf8 = nil
    T.inCombat = false
    _G.InCombatLockdown = function() return T.inCombat end

    -- The localized "Unknown unit" placeholder global (Foundry.Lifecycle's
    -- identity check and Foundry.DB's identity gate both read it). Reset per
    -- test so a prior case's localized-placeholder identity cannot leak in.
    _G.UNKNOWNOBJECT = nil

    -- Sentinel identity Foundry.Window anchors caller frames to. A fresh table
    -- per test so a stray reference from a prior test cannot pass an equality
    -- check it shouldn't.
    _G.UIParent = { _isUIParent = true }

    _G.SlashCmdList = {}

    -- Player/realm identity for Foundry.DB (charKey = "Name - Realm").
    -- T-controllable per test via T.identity. The DEFAULT is a multi-word realm
    -- with internal spaces ("Test Realm") so a charKey separator/space bug cannot
    -- hide -- a wrong separator or a stripped space changes the key and orphans a
    -- bucket. A test sets T.identity = { name = ..., realm = ... } before :New to
    -- exercise the nil / "" / "Unknown" refuse-before-mutation paths, or to match a
    -- fixture's bucket key. UnitName("player") returns (name, serverName-or-nil) on
    -- the real client; the realm comes from GetRealmName(), so the mock returns
    -- (name, nil) from UnitName and the realm from GetRealmName -- the real shape
    -- AceDB and DB both consume.
    -- surname is the region-wide-unique-names field (Forever): nil by default,
    -- so the default identity takes the ordinary "Name - Realm" path.
    T.identity = { name = "Tester", realm = "Test Realm", surname = nil }
    -- unmodifiedOnly makes the UnitName mock return a value a test for the
    -- regional-without-UnitNameUnmodified path must never read ("Wrong"), so
    -- a wrong-path read fails loudly instead of silently matching by
    -- coincidence.
    _G.UnitName = function(unit)
        if T.identity.unmodifiedOnly then return "Wrong", nil end
        if unit == "player" then return T.identity.name, nil end
        return T.identity.name, nil
    end
    _G.GetRealmName = function()
        return T.identity.realm
    end
    _G.UnitNameUnmodified = function(u)
        return T.identity.name, T.identity.surname
    end

    -- Installs/clears _G.RegionalUniqueNamesEnabled (Forever's region-wide
    -- unique-name flag). true/false install a function returning that exact
    -- literal; nil clears the global entirely -- its ABSENCE, not merely a
    -- falsy return, is what a non-regional client reports.
    function T.SetRegional(v)
        if v == nil then
            _G.RegionalUniqueNamesEnabled = nil
        else
            _G.RegionalUniqueNamesEnabled = function() return v end
        end
    end
    T.SetRegional(nil)
    _G.UnitFullName = nil

    -- Test SavedVariables globals are cleared so no state leaks across cases. DB
    -- resolves/creates _G[sv]; a residual table from a prior test would mask a
    -- fresh-save path. The set covers every sv name the DB specs construct.
    for _, name in ipairs({
        "HomesteadDB", "BawrSpamDB", "TestDB", "TestDB2", "SyntheticDB",
        "DB_A", "DB_B", "FxHomestead", "FxBawrSpam",
    }) do
        _G[name] = nil
    end

    -- Lifecycle's addon-loaded catch-up probes C_AddOns.IsAddOnLoaded(addonName).
    -- T.loadedAddons is the per-test set of names the mock reports on; empty by
    -- default, so the normal (not-yet-loaded) path runs and a test opts a name in
    -- explicitly to exercise catch-up.
    T.loadedAddons = {}

    -- Lifecycle's dispatcher-creation login catch-up probes IsLoggedIn().
    -- T.loggedIn is the per-test session state; false by default, so the normal
    -- (dispatcher created before PLAYER_LOGIN) path runs and a test opts in
    -- explicitly to exercise the late-creation catch-up.
    T.loggedIn = false
    _G.IsLoggedIn = function() return T.loggedIn end

    -- Per-addon-name Version overrides: T.addonVersions[addonName] = "1.2.3"
    -- answers that name instead of tocVersion. Empty by default, so every name
    -- gets tocVersion. T.loadCopy fills it for the copy it loads.
    T.addonVersions = {}
    _G.C_AddOns = {
        GetAddOnMetadata = function(addonName, key)
            if key == "Version" then
                local override = T.addonVersions[addonName]
                if override ~= nil then return override end
                return tocVersion
            end
            return nil
        end,
        -- The REAL C_AddOns.IsAddOnLoaded returns TWO booleans: loadedOrLoading,
        -- loaded. The catch-up's "finished loading" gate keys on the SECOND value,
        -- so the mock must return both faithfully (a single-boolean mock would mask
        -- a catch-up that fires mid-load). T.loadedAddons[name] models three states:
        --   true       -> fully loaded   -> (true,  true)
        --   "loading"  -> still loading  -> (true,  false)
        --   nil/false  -> not loaded     -> (false, false)
        IsAddOnLoaded = function(name)
            local state = T.loadedAddons[name]
            if state == true then return true, true end
            if state == "loading" then return true, false end
            return false, false
        end,
    }

    -- CreateFrame stub (additive; Commands never calls CreateFrame).
    -- Returns a recorder frame whose event/script methods log calls so Events
    -- tests can assert what the controller drove on the native frame, and a
    -- T.Fire(frame, event, ...) helper synthesizes an OnEvent delivery by
    -- invoking the captured OnEvent script as onEvent(frame, event, ...).
    --
    -- The signature captures (kind, name, parent, template) so Foundry.List tests
    -- can find the WowScrollBoxList frame and the MinimalScrollBar EventFrame by
    -- (kind, template). Frames built from the WowScrollBoxList template gain the
    -- ScrollBox-list methods (SetDataProvider / ForEachFrame / RemoveDataProvider /
    -- GetDataProvider), wired to a view by ScrollUtil.InitScrollBoxListWithScrollBar.
    -- The existing event-frame buckets and OnEvent plumbing are unchanged, so the
    -- Commands/Events/Lifecycle/DB suites are unaffected.
    T.frames = {}
    -- Midnight-throw simulation: event names in this set make the
    -- stub's RegisterEvent/RegisterUnitEvent error, mirroring Retail 12.0+
    -- rejecting unknown/removed event names. Reset here so no case leaks it.
    T.throwOnRegister = nil
    _G.CreateFrame = function(kind, name, parent, template)
        local frame = {}
        frame._kind = kind
        frame._name = name
        frame._parent = parent
        frame._template = template
        frame._shown = true
        -- Call logs: each native method appends a record so a test can count
        -- and inspect the exact args (including unit2 presence/order).
        frame.calls = {
            RegisterEvent = {},
            RegisterUnitEvent = {},
            UnregisterEvent = {},
            UnregisterAllEvents = {},
            SetScript = {},
            Hide = {},
            Show = {},
            SetPoint = {},
            ClearAllPoints = {},
            SetMovable = {},
            SetClampedToScreen = {},
            RegisterForDrag = {},
            EnableMouse = {},
            StartMoving = {},
            StopMovingOrSizing = {},
            SetUserPlaced = {},
        }
        -- Ordered cross-method call log (Foundry.Window): the drag-movement and
        -- persistence methods below each append here in addition to their own
        -- frame.calls bucket, so a test can assert call ORDER across methods
        -- (e.g. SetUserPlaced(false) immediately after SetMovable(true)), which
        -- a per-method call count cannot distinguish. Entries are { name, args... }.
        frame._seq = {}
        function frame:RegisterEvent(event)
            if T.throwOnRegister and T.throwOnRegister[event] then
                error("Attempted to register unknown event \"" .. event .. "\"")
            end
            self.calls.RegisterEvent[#self.calls.RegisterEvent + 1] = { event }
        end
        function frame:RegisterUnitEvent(...)
            -- Capture the true passed-arg count via varargs: a fixed parameter
            -- list would make select("#") always report 3, hiding whether the
            -- controller forwarded unit2 or omitted it.
            local event, unit1, unit2 = ...
            if T.throwOnRegister and T.throwOnRegister[event] then
                error("Attempted to register unknown event \"" .. event .. "\"")
            end
            local n = select("#", ...)
            self.calls.RegisterUnitEvent[#self.calls.RegisterUnitEvent + 1] =
                { event = event, unit1 = unit1, unit2 = unit2, n = n }
        end
        function frame:UnregisterEvent(event)
            self.calls.UnregisterEvent[#self.calls.UnregisterEvent + 1] = { event }
        end
        function frame:UnregisterAllEvents()
            self.calls.UnregisterAllEvents[#self.calls.UnregisterAllEvents + 1] = {}
        end
        frame._scripts = {}
        function frame:SetScript(name, fn)
            self.calls.SetScript[#self.calls.SetScript + 1] = { name, fn }
            self._scripts[name] = fn
            if name == "OnEvent" then self._onEvent = fn end
        end
        -- Lifecycle:_TestFire fetches the live OnEvent via GetScript to drive the
        -- real dispatcher path without touching registration; mirror the real frame.
        function frame:GetScript(name)
            return self._scripts[name]
        end
        function frame:Hide()
            self._shown = false
            self.calls.Hide[#self.calls.Hide + 1] = {}
        end
        function frame:Show()
            self._shown = true
            self.calls.Show[#self.calls.Show + 1] = {}
        end
        function frame:IsShown()
            return self._shown
        end
        -- Layout recorders (List anchors its ScrollBox/ScrollBar; Window reads its
        -- own writes back via GetPoint). SetPoint/ClearAllPoints track a single
        -- _points record -- the precondition Window checks is that the frame has
        -- exactly one anchor point, so the stub never needs more than one.
        function frame:SetPoint(...)
            self.calls.SetPoint[#self.calls.SetPoint + 1] = { ... }
            local point, relativeTo, relPoint, x, y = ...
            self._points = { point = point, relativeTo = relativeTo, relPoint = relPoint, x = x, y = y }
        end
        function frame:ClearAllPoints()
            self.calls.ClearAllPoints[#self.calls.ClearAllPoints + 1] = {}
            self._points = nil
        end
        -- GetPoint(index) returns the five-value shape (point, relativeTo,
        -- relPoint, x, y) the real API returns; index is ignored since the
        -- stub only ever tracks the one point SetPoint last wrote.
        function frame:GetPoint()
            local p = self._points
            if not p then return nil end
            return p.point, p.relativeTo, p.relPoint, p.x, p.y
        end
        function frame:GetParent()
            return self._parent
        end
        -- Movement/persistence methods (Foundry.Window). Each is recorded in its
        -- own frame.calls bucket AND appended to the ordered frame._seq log, since
        -- Window's invariant (SetUserPlaced(false) immediately after SetMovable,
        -- and again immediately after every StopMovingOrSizing before any save)
        -- is a cross-method ORDERING property a per-method call count can't see.
        local function recordSeq(name)
            return function(self, ...)
                self.calls[name][#self.calls[name] + 1] = { ... }
                local entry = { name, ... }
                self._seq[#self._seq + 1] = entry
            end
        end
        frame.SetMovable          = recordSeq("SetMovable")
        frame.SetClampedToScreen  = recordSeq("SetClampedToScreen")
        frame.RegisterForDrag     = recordSeq("RegisterForDrag")
        frame.EnableMouse         = recordSeq("EnableMouse")
        frame.StartMoving         = recordSeq("StartMoving")
        frame.StopMovingOrSizing  = recordSeq("StopMovingOrSizing")
        frame.SetUserPlaced       = recordSeq("SetUserPlaced")

        -- WowScrollBoxList frames carry the ScrollBox-list surface List drives.
        -- SetDataProvider delegates to the view (so the factory-before-provider
        -- trap fires through the view) and records the box-level scroll-to-begin.
        if template == "WowScrollBoxList" then
            frame._realizedFrames = {}
            frame.calls.SetDataProvider = {}
            frame.calls.RemoveDataProvider = {}
            frame.calls.ForEachFrame = {}
            function frame:SetDataProvider(provider, retainScrollPosition)
                if not self._view then
                    error("ScrollBox:SetDataProvider: a view is required before assigning the data provider.")
                end
                self._view:SetDataProvider(provider)
                if not retainScrollPosition then self._scrolledToBegin = true end
                self.calls.SetDataProvider[#self.calls.SetDataProvider + 1] =
                    { provider = provider, retain = retainScrollPosition }
            end
            function frame:GetDataProvider()
                return self._view and self._view:GetDataProvider()
            end
            function frame:RemoveDataProvider()
                if self._view then self._view._dataProvider = nil end
                self.calls.RemoveDataProvider[#self.calls.RemoveDataProvider + 1] = {}
            end
            function frame:ForEachFrame(fn)
                self.calls.ForEachFrame[#self.calls.ForEachFrame + 1] = {}
                for _, rf in ipairs(self._realizedFrames) do
                    local stop = fn(rf, rf._elementData)
                    if stop then return stop end
                end
            end
        end
        T.frames[#T.frames + 1] = frame
        return frame
    end

    -- The modern ScrollBox view, data provider, and ScrollUtil wiring that
    -- Foundry.List composes. Recorder objects that replicate the real call
    -- REQUIREMENTS (not just accept calls): SetDataProvider errors if no element
    -- factory was set first (factory-before-provider trap), and
    -- InitScrollBoxListWithScrollBar errors if the scrollbar is not an EventFrame.
    T.views = {}
    _G.CreateScrollBoxListLinearView = function(top, bottom, left, right, spacing)
        local view = {
            _spacing = spacing,
            _elementFactory = false,
            calls = {
                SetElementExtent = {},
                SetElementExtentCalculator = {},
                SetElementInitializer = {},
                SetElementResetter = {},
                SetDataProvider = {},
            },
        }
        function view:SetElementExtent(n)
            self._extent = n
            self.calls.SetElementExtent[#self.calls.SetElementExtent + 1] = { n }
        end
        function view:SetElementExtentCalculator(fn)
            self._calc = fn
            self.calls.SetElementExtentCalculator[#self.calls.SetElementExtentCalculator + 1] = { fn }
        end
        function view:SetElementInitializer(typeOrTemplate, fn)
            self._elementFactory = true
            self._initType = typeOrTemplate
            self._initializer = fn
            self.calls.SetElementInitializer[#self.calls.SetElementInitializer + 1] = { typeOrTemplate }
        end
        function view:SetElementResetter(fn)
            self._resetter = fn
            self.calls.SetElementResetter[#self.calls.SetElementResetter + 1] = { fn }
        end
        function view:SetDataProvider(provider)
            if not self._elementFactory then
                error("SetDataProvider() elementFactory was nil. Call SetElementFactory() before setting the data provider.")
            end
            self._dataProvider = provider
            self.calls.SetDataProvider[#self.calls.SetDataProvider + 1] = { provider }
        end
        function view:GetDataProvider()
            return self._dataProvider
        end
        T.views[#T.views + 1] = view
        return view
    end

    _G.CreateDataProvider = function(tbl)
        local provider = { _rows = tbl or {} }
        function provider:GetSize()
            return #self._rows
        end
        return provider
    end

    _G.ScrollUtil = {
        _selectionCalls = 0,
        InitScrollBoxListWithScrollBar = function(scrollBox, scrollBar, view)
            if not (scrollBar and scrollBar._kind == "EventFrame") then
                error("InitScrollBoxListWithScrollBar: scrollBar must be an EventFrame (got "
                    .. tostring(scrollBar and scrollBar._kind) .. ")")
            end
            scrollBox._view = view
            scrollBox._bar = scrollBar
            scrollBox._inited = true
        end,
        AddManagedScrollBarVisibilityBehavior = function(scrollBox, scrollBar)
            return { _box = scrollBox, _bar = scrollBar, _managed = true }
        end,
        -- v1 List must NEVER wire native selection; the design cuts it. The stub
        -- counts calls so a test can assert List makes none.
        AddSelectionBehavior = function()
            _G.ScrollUtil._selectionCalls = _G.ScrollUtil._selectionCalls + 1
            return {}
        end,
    }
    -- C_Timer stub (additive; only Foundry.Events' RegisterBucket uses it, and
    -- no module touches C_Timer at load, so the other suites stay green). The
    -- bucket schedules its flush via C_Timer.NewTimer (a CANCELABLE handle) so
    -- Cancel()/Destroy() can kill a pending flush. The stub mirrors that handle:
    -- NewTimer(interval, cb) records the timer in T.timers and returns a handle
    -- with :Cancel() (sets _cancelled) and :IsCancelled(). Nothing fires on its
    -- own -- a test drives expiry deterministically via T.FireTimer(handle),
    -- which invokes cb exactly once and only if the handle was never cancelled
    -- (one-shot, like the real C_Timer.NewTimer firing).
    T.timers = {}
    -- Deterministic clock for the trailing-edge deadline logic:
    -- Events.lua reads GetTime(); tests advance T.now explicitly.
    T.now = 0
    _G.GetTime = function() return T.now end
    -- Foundry.Lifecycle's identity poll (the no-UNIT_NAME_UPDATE fallback) uses
    -- C_Timer.After, a fire-and-forget one-shot with no cancel handle -- distinct
    -- from NewTimer above. Nothing fires on its own; T.RunAfters() drives every
    -- pending tick deterministically, once, in registration order. A callback
    -- that reschedules (calls C_Timer.After again) lands in the NEXT list, so a
    -- test can assert whether a tick re-armed itself.
    T.afters = {}
    function T.RunAfters()
        local pending = T.afters
        T.afters = {}
        for i = 1, #pending do
            if not pending[i].fired then
                pending[i].fired = true
                pending[i].cb()
            end
        end
    end
    _G.C_Timer = {
        NewTimer = function(interval, callback)
            local handle = {
                _interval = interval,
                _callback = callback,
                _cancelled = false,
                _fired = false,
            }
            function handle:Cancel()
                self._cancelled = true
            end
            function handle:IsCancelled()
                return self._cancelled
            end
            T.timers[#T.timers + 1] = handle
            return handle
        end,
        After = function(delay, callback)
            T.afters[#T.afters + 1] = { delay = delay, cb = callback, fired = false }
        end,
    }

    _G.print = function(...)
        local n = select("#", ...)
        local parts = {}
        for i = 1, n do parts[i] = tostring((select(i, ...))) end
        T.output[#T.output + 1] = table.concat(parts, " ")
    end
    _G.Foundry_1_0 = nil
    _G.FOUNDRY_DEV_BUILD_OVERRIDE = nil
end

-- Synthesize a native OnEvent delivery: invoke the frame's captured OnEvent
-- script exactly as WoW would, onEvent(frame, event, ...). A no-op if the
-- frame has no OnEvent script (e.g. after Destroy detaches it).
function T.Fire(frame, event, ...)
    local onEvent = frame and frame._onEvent
    if onEvent then return onEvent(frame, event, ...) end
end

-- The settle recipe: drives Lifecycle's regional surname wait past its first
-- poll tick with a throwaway controller, so a case can start from an
-- already-settled session. T.identity must already carry the regional,
-- nil-surname identity the caller wants settled (T.SetRegional(true) and
-- T.identity.surname = nil) BEFORE calling this; it drives the clock through
-- a real login sequence, exactly the way a real cold Forever login with a
-- lagging surname would.
--
-- Side effects the caller inherits: loginFired stays true for the rest of the
-- test (PLAYER_LOGIN really fired), the throwaway probe controller stays
-- registered in Lifecycle's persistent ownedNames set (a different addonName,
-- so it never collides with the case's own controllers), and both the surname
-- trace and the release trace are left set by the probe's own release.
function T.Settle()
    local F = _G.Foundry_1_0
    local c = F.Lifecycle:New(nil, "FoundrySettleProbe")
    c:OnAddonLoaded(function() end)
    F.Lifecycle._identityResolvedBy = nil   -- so the check below can't pass on a stale trace
    local fr = T.frames[1]
    T.Fire(fr, "ADDON_LOADED", "FoundrySettleProbe")
    T.Fire(fr, "PLAYER_LOGIN")
    T.Fire(fr, "PLAYER_ENTERING_WORLD")
    T.RunAfters()
    if F.Lifecycle._identityResolvedBy ~= "POLL" then
        error("T.Settle: expected the poll tick to release the probe "
            .. "(_identityResolvedBy == 'POLL'), got " .. tostring(F.Lifecycle._identityResolvedBy))
    end
end

-- Synthesize a C_Timer expiry: invoke the handle's recorded callback exactly
-- once, and only if the handle was never cancelled (the real one-shot timer
-- never fires after Cancel()). A no-op for a cancelled or already-fired handle,
-- so a test can assert a rescheduled/torn-down timer never reaches its handler.
function T.FireTimer(handle)
    if not handle or handle._cancelled or handle._fired then return end
    handle._fired = true
    return handle._callback()
end

-- The Tests/ directory path, exposed so specs can build fixture paths
-- (e.g. T.loadFixture(T.testsDir .. "/DB/fixtures/empty.lua")).
T.testsDir = testsDir

-- The Foundry repo root, exposed so the injection specs can loadfile a
-- SINGLE module file (Foundry.lua or Modules/DB.lua) against a hand-injected
-- _G.Foundry_1_0 / hand-stubbed F.Lifecycle -- the graft scenarios the normal
-- T.loadFoundry() path cannot reproduce (it pre-registers DB and loads a real,
-- seam-bearing Lifecycle). Dev-test-only; the shipped TOC never loads run.lua.
T.foundryRoot = foundryRoot

-- Load one module file (relpath from the repo root, e.g. "Modules/DB.lua")
-- against the current _G.Foundry_1_0, exactly as the TOC would. Convenience for
-- the injection specs; pairs with installMocks (which resets _G.Foundry_1_0).
function T.loadModule(relpath)
    return assert(loadfile(foundryRoot .. "/" .. relpath))("Foundry-1.0")
end

-- Load a SavedVariables-format fixture, a bare `NAME = { ... }` global
-- assignment, exactly the on-disk WTF shape, into a fresh sandbox env and
-- return that env (so the caller reads env.NAME). Path-parameterized on
-- purpose: specs load the committed fixtures under Tests/DB/fixtures/, and
-- the real-save-file proofs pass an absolute path to a live WTF file
-- through this very same loader, so both modes exercise identical code.
-- The sandbox env is fresh and empty per call: fixtures are pure data and
-- never see (or pollute) the test mocks or real globals.
function T.loadFixture(path)
    local chunk = assert(loadfile(path))
    local env = {}
    setfenv(chunk, env)
    chunk()
    return env
end

-- The library's files, in load order.
T.FOUNDRY_FILES = {
    "Foundry.lua", "Modules/Commands.lua", "Modules/Events.lua",
    "Modules/Lifecycle.lua", "Modules/DB.lua", "Modules/List.lua",
    "Modules/Settings.lua", "Modules/Tooltip.lua", "Modules/Menu.lua",
    "Modules/Window.lua",
}

-- Text from an older release, with the library named the way current messages
-- name it: releases up to 1.0.119 wrote "Foundry-1.0" where the library now
-- writes "Foundry". Only the three places that changed are touched.
function T.currentWording(msg)
    msg = tostring(msg)
    msg = msg:gsub("Foundry%-1%.0: ", "Foundry: ")
    msg = msg:gsub("an enabled Foundry%-1%.0 DevBuild", "an enabled Foundry DevBuild")
    msg = msg:gsub("a redundant embedded Foundry%-1%.0 copy", "a redundant embedded Foundry copy")
    return msg
end

-- The one line every library file carries to state its build number. The
-- build spec reads it with this pattern.
T.BUILD_LINE = "^local BUILD = (%d+)$"

-- The build number Foundry.lua carries.
function T.libraryBuild()
    for line in io.lines(foundryRoot .. "/Foundry.lua") do
        local value = line:gsub("\r$", ""):match(T.BUILD_LINE)
        if value then return tonumber(value) end
    end
end

-- Rehearsal mode (--rehearse): every T.loadFoundry also installs a second
-- copy of the library over the first, so the whole suite runs against code
-- swapped in over a running copy.
T.REHEARSE = false
T.TAKEOVER = false
for i = 1, (arg and #arg or 0) do
    if arg[i] == "--rehearse" then T.REHEARSE = true end
    if arg[i] == "--takeover" then T.TAKEOVER = true end
end
if T.REHEARSE and T.TAKEOVER then
    realPrint("--takeover and --rehearse cannot be combined: each replaces the library the suite loads")
    os.exit(2)
end

-- Load a second copy of the library without disturbing the one serving: each
-- file runs in an environment that reads through to _G but hides
-- Foundry_1_0, and whose _G is the environment itself, so the copy builds
-- its own library table instead of standing down. files are relative to the
-- repo root. Returns the second library table and the environment.
function T.shadowLoad(files, addonName)
    local env = {}
    setmetatable(env, {
        __index = function(_, key)
            if key == "Foundry_1_0" then return nil end
            return _G[key]
        end,
    })
    env._G = env
    for _, rel in ipairs(files) do
        local chunk = assert(loadfile(foundryRoot .. "/" .. rel))
        setfenv(chunk, env)
        chunk(addonName)
    end
    return rawget(env, "Foundry_1_0"), env
end

local installer
function T.installer()
    installer = installer or assert(loadfile(testsDir .. "/Layout/installer.lua"))(T)
    return installer
end

-- Shadow-load the library's files and install them over the serving copy F.
-- Returns the second library table and its environment.
function T.installSecondCopy(F)
    local F2, env = T.shadowLoad(T.FOUNDRY_FILES, "Foundry-1.0")
    T.installer().install({ F = F, F2 = F2, env = env })
    T.lastSecondCopy = F2
    return F2, env
end

-- Takeover mode (--takeover): every T.loadFoundry that could be a real
-- takeover loads the pinned layout-1 copy first and the current files over
-- it, under the same addon name, so the whole suite runs against code that
-- upgraded an older copy in place. It cannot be combined with --rehearse
-- (parsed with it, above).

-- Loads of the library in the running suite, by kind; the runner resets and
-- prints them per suite.
T.loadCounts = { takeovers = 0, plain = 0 }

-- A takeover is possible only when no library is serving yet and the mocks
-- report the player neither logged in nor in combat; any other load is plain.
local function takeoverPossible()
    return _G.Foundry_1_0 == nil
        and type(_G.IsLoggedIn) == "function" and not _G.IsLoggedIn()
        and type(_G.InCombatLockdown) == "function" and not _G.InCombatLockdown()
end

-- Every unit of the serving library must carry the current build after a
-- takeover; a unit left on the older copy would let the suite pass against
-- code that never upgraded.
local function assertTookOver(F)
    local build = T.libraryBuild()
    local units = { { "the core", F } }
    for name, module in pairs(F._state.modules) do units[#units + 1] = { name, module } end
    for _, unit in ipairs(units) do
        if rawget(unit[2], "_build") ~= build then
            error("takeover mode: " .. unit[1] .. " did not upgrade the layout-1 copy", 3)
        end
    end
end

-- Load the bootstrap and every module fresh; returns the Foundry table. In
-- rehearsal mode a second copy is then installed over it; in takeover mode
-- the current files load over the layout-1 copy when a takeover is possible.
function T.loadFoundry()
    local takeover = T.TAKEOVER and takeoverPossible()
    if takeover then T.loadOldCopy("layout1") end
    for _, rel in ipairs(T.FOUNDRY_FILES) do
        assert(loadfile(foundryRoot .. "/" .. rel))("Foundry-1.0")
    end
    local F = _G.Foundry_1_0
    if takeover then
        assertTookOver(F)
        T.loadCounts.takeovers = T.loadCounts.takeovers + 1
    else
        T.loadCounts.plain = T.loadCounts.plain + 1
    end
    if T.REHEARSE then T.installSecondCopy(F) end
    return F
end

-- Load a set of Foundry files from any root, in order, under one addon name,
-- the way the TOC would. Returns the Foundry table now serving
-- (_G.Foundry_1_0).
--   root      directory holding the files
--   files     relative paths, in load order
--   addonName the name each file receives as its first argument; also the key
--             the GetAddOnMetadata mock answers for (default "Foundry-1.0")
--   version   optional: the Version answered for addonName; nil leaves the
--             mock's default (the tocVersion given to installMocks)
-- Call after installMocks; several copies may be loaded one after another.
function T.loadCopy(spec)
    local addonName = spec.addonName or "Foundry-1.0"
    if spec.version ~= nil then T.addonVersions[addonName] = spec.version end
    for _, rel in ipairs(spec.files) do
        local chunk = assert(loadfile(spec.root .. "/" .. rel))
        chunk(addonName)
    end
    return _G.Foundry_1_0
end

-- The pinned release copies under Tests/OldCopies, with their load order.
T.OLD_COPIES = {
    ["v1.0.4"] = {
        "Foundry.lua", "Modules/Commands.lua", "Modules/Events.lua",
        "Modules/Lifecycle.lua", "Modules/DB.lua",
    },
    ["v1.0.114"] = {
        "Foundry.lua", "Modules/Commands.lua", "Modules/Events.lua",
        "Modules/Lifecycle.lua", "Modules/DB.lua", "Modules/List.lua",
        "Modules/Settings.lua", "Modules/Tooltip.lua", "Modules/Menu.lua",
        "Modules/Window.lua",
    },
    -- The library at the commit before the build number existed: layout 1, no
    -- build number on any unit. A copy with a build number takes it over.
    layout1 = {
        "Foundry.lua", "Modules/Commands.lua", "Modules/Events.lua",
        "Modules/Lifecycle.lua", "Modules/DB.lua", "Modules/List.lua",
        "Modules/Settings.lua", "Modules/Tooltip.lua", "Modules/Menu.lua",
        "Modules/Window.lua",
    },
}

-- Load one pinned copy ("v1.0.4", "v1.0.114" or "layout1") under the current
-- mocks; returns the Foundry table.
function T.loadOldCopy(tag, addonName, version)
    return T.loadCopy({
        root = testsDir .. "/OldCopies/" .. tag,
        files = assert(T.OLD_COPIES[tag], "unknown pinned copy " .. tostring(tag)),
        addonName = addonName,
        version = version,
    })
end

-- Load the current library files as a copy with another build number, under
-- the current mocks, the way the TOC would; returns the Foundry table now
-- serving. The sources are read from the repo root and the build line is
-- rewritten, so the loaded code is the current code under another number.
--   build      the number written to each file's build line (default: the
--              current number)
--   addonName  the name each file receives as its first argument (default
--              "Foundry-1.0")
--   version    optional: the Version answered for addonName
--   files      relative paths to load, in order (default: all ten)
--   replace    optional map of exact line -> exact line; each key must match
--              exactly one line among the files loaded by this call
--   text       optional map of relative path -> source, used instead of the
--              file on disk (for the loader's own cases)
-- Every file must carry exactly one build line. The chunk name is
-- "@<root>/build-<n>/<path>", so the walker reads it as library code and a
-- test can tell builds apart by the build-<n> segment of a function's source.
function T.loadBuild(spec)
    local build = spec.build or T.libraryBuild()
    assert(type(build) == "number" and build == build and build > -math.huge and build < math.huge,
        "loadBuild: build must be a finite number")
    local addonName = spec.addonName or "Foundry-1.0"
    if spec.version ~= nil then T.addonVersions[addonName] = spec.version end
    local replace = spec.replace or {}
    local matched = {}
    local chunks = {}
    for _, rel in ipairs(spec.files or T.FOUNDRY_FILES) do
        local text = spec.text and spec.text[rel]
        if text == nil then
            local handle = assert(io.open(foundryRoot .. "/" .. rel, "rb"))
            text = handle:read("*a")
            handle:close()
        end
        local lines, buildLines = {}, 0
        for line in (text .. "\n"):gmatch("([^\n]*)\n") do
            local bare = line:gsub("\r$", "")
            if bare:match(T.BUILD_LINE) then
                buildLines = buildLines + 1
                line = "local BUILD = " .. string.format("%.14g", build)
            elseif replace[bare] ~= nil then
                matched[bare] = (matched[bare] or 0) + 1
                line = replace[bare]
            end
            lines[#lines + 1] = line
        end
        if buildLines ~= 1 then
            error("loadBuild: " .. rel .. " has " .. buildLines .. " build lines, expected exactly 1", 2)
        end
        chunks[#chunks + 1] = { rel = rel, source = table.concat(lines, "\n") }
    end
    for from in pairs(replace) do
        if matched[from] ~= 1 then
            error("loadBuild: the line to replace matched " .. (matched[from] or 0)
                .. " times, expected exactly 1: " .. from, 2)
        end
    end
    for _, chunk in ipairs(chunks) do
        local name = "@" .. foundryRoot .. "/build-" .. string.format("%.14g", build) .. "/" .. chunk.rel
        assert(loadstring(chunk.source, name))(addonName)
    end
    return _G.Foundry_1_0
end

-- A replace map for loadBuild that makes the file raise an error just before
-- the given line, which must begin a top-level statement. Used to prove that a
-- copy failing partway through leaves the serving copy as it was.
function T.plantError(line, message)
    return { [line] = string.format("error(%q) ", message or "planted") .. line }
end

-- Install dev-build mocks (default) and load; returns the Foundry table.
function T.fresh(tocVersion)
    T.installMocks(tocVersion == nil and "@project-version@" or tocVersion)
    return T.loadFoundry()
end

function T.eq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("%s: expected %q, got %q",
            msg or "eq", tostring(expected), tostring(actual)), 2)
    end
end
function T.truthy(v, msg)
    if not v then error((msg or "truthy") .. ": got " .. tostring(v), 2) end
end
function T.falsy(v, msg)
    if v then error((msg or "falsy") .. ": got " .. tostring(v), 2) end
end
function T.raises(fn, msg, expect)
    local ok, err = pcall(fn)
    if ok then error((msg or "raises") .. ": expected an error, none raised", 2) end
    if expect and not tostring(err):find(expect, 1, true) then
        error((msg or "raises") .. ": error did not contain '" .. expect
            .. "' (got: " .. tostring(err) .. ")", 2)
    end
    return err
end
function T.outputContains(substr, msg)
    for _, line in ipairs(T.output) do
        if line:find(substr, 1, true) then return true end
    end
    error((msg or "outputContains") .. ": no output line contained '" .. tostring(substr)
        .. "' (output: " .. table.concat(T.output, " | ") .. ")", 2)
end

-- Suites that make no takeover in takeover mode, each with the reason. The
-- takeover run mode takes over a layout-1 copy that holds no live objects yet,
-- so it shows the suites pass on tables the newer code bound to; adopting live
-- state is covered by the two takeover spec files.
T.TAKEOVER_EXEMPT = {
    ["Foundry.Bootstrap"] = "loads the bootstrap file alone against library tables it builds by hand",
    ["Foundry.Packaging"] = "reads the packaging files and loads no library",
    ["Foundry.AddonListTooltip"] = "loads the standalone-only tooltip file, which takes over nothing",
    ["Foundry.Layout.mixed"] = "loads each copy itself, in the order under test",
    ["Foundry.Layout.copies"] = "loads each copy itself, to check the record each one leaves",
    ["Foundry.Layout.takeover_chain"] = "loads the layout-1 copy and each newer copy itself, to check every takeover directly",
}

-- In takeover mode, why a suite fails on its load counts, or nil: a suite
-- with no takeover fails unless it is exempt, and an exempt suite that makes
-- a takeover fails too. A suite whose optional dependency is absent sets
-- `skipped` on its cases list; it passes only if it loaded no library at all,
-- so a suite that really ran cannot use the mark to hide a missing takeover.
function T.takeoverVerdict(label, counts, skipped)
    if skipped then
        local loads = counts.takeovers + counts.plain
        if loads > 0 then
            return "takeover mode: the suite is marked skipped but loaded the library " .. loads .. " times"
        end
        return nil
    end
    local exempt = T.TAKEOVER_EXEMPT[label] ~= nil
    if counts.takeovers == 0 and not exempt then
        return "takeover mode: the suite made no takeover and is not listed as exempt"
    elseif counts.takeovers > 0 and exempt then
        return "takeover mode: the suite is listed as exempt but made " .. counts.takeovers .. " takeovers"
    end
    return nil
end

-- Each suite: a label and the cases list its spec returns when called with T.
local suites = {
    { label = "Foundry.Commands",  cases = assert(loadfile(testsDir .. "/Commands/commands_spec.lua"))(T) },
    { label = "Foundry.Events",    cases = assert(loadfile(testsDir .. "/Events/events_spec.lua"))(T) },
    { label = "Foundry.Lifecycle", cases = assert(loadfile(testsDir .. "/Lifecycle/lifecycle_spec.lua"))(T) },
    { label = "Foundry.Bootstrap", cases = assert(loadfile(testsDir .. "/Bootstrap/bootstrap_spec.lua"))(T) },
    { label = "Foundry.DB",        cases = assert(loadfile(testsDir .. "/DB/db_spec.lua"))(T) },
    { label = "Foundry.DB.parity", cases = assert(loadfile(testsDir .. "/DB/acedb_parity.lua"))(T) },
    { label = "Foundry.List",      cases = assert(loadfile(testsDir .. "/List/list_spec.lua"))(T) },
    { label = "Foundry.Settings",  cases = assert(loadfile(testsDir .. "/Settings/settings_spec.lua"))(T) },
    { label = "Foundry.Tooltip",   cases = assert(loadfile(testsDir .. "/Tooltip/tooltip_spec.lua"))(T) },
    { label = "Foundry.AddonListTooltip", cases = assert(loadfile(testsDir .. "/Tooltip/addon_list_tooltip_spec.lua"))(T) },
    { label = "Foundry.Menu",      cases = assert(loadfile(testsDir .. "/Menu/menu_spec.lua"))(T) },
    { label = "Foundry.Window",    cases = assert(loadfile(testsDir .. "/Window/window_spec.lua"))(T) },
    { label = "Foundry.Packaging", cases = assert(loadfile(testsDir .. "/Packaging/packaging_spec.lua"))(T) },
    { label = "Foundry.OldCopies", cases = assert(loadfile(testsDir .. "/OldCopies/copies_spec.lua"))(T) },
    { label = "Foundry.DB.equivalence", cases = assert(loadfile(testsDir .. "/DB/equivalence_spec.lua"))(T) },
    { label = "Foundry.Layout.perf", cases = assert(loadfile(testsDir .. "/Layout/perf_spec.lua"))(T) },
    { label = "Foundry.Layout.errors", cases = assert(loadfile(testsDir .. "/Layout/error_levels_spec.lua"))(T) },
    { label = "Foundry.Layout.reachability", cases = assert(loadfile(testsDir .. "/Layout/reachability_spec.lua"))(T) },
    { label = "Foundry.Layout.layout", cases = assert(loadfile(testsDir .. "/Layout/layout_spec.lua"))(T) },
    { label = "Foundry.Layout.handover", cases = assert(loadfile(testsDir .. "/Layout/handover_spec.lua"))(T) },
    { label = "Foundry.Layout.mixed", cases = assert(loadfile(testsDir .. "/Layout/mixed_copies_spec.lua"))(T) },
    { label = "Foundry.Layout.copies", cases = assert(loadfile(testsDir .. "/Layout/copies_record_spec.lua"))(T) },
    { label = "Foundry.Layout.build", cases = assert(loadfile(testsDir .. "/Layout/build_spec.lua"))(T) },
    { label = "Foundry.Layout.takeover", cases = assert(loadfile(testsDir .. "/Layout/takeover_spec.lua"))(T) },
    { label = "Foundry.Layout.takeover_chain", cases = assert(loadfile(testsDir .. "/Layout/takeover_chain_spec.lua"))(T) },
}

if T.REHEARSE then
    realPrint("Rehearsal: a second copy is installed over every library the suite loads")
end
if T.TAKEOVER then
    realPrint("Takeover: the current files take over the layout-1 copy in every load that allows it")
    local labels = {}
    for label in pairs(T.TAKEOVER_EXEMPT) do labels[#labels + 1] = label end
    table.sort(labels)
    for _, label in ipairs(labels) do
        realPrint("  exempt: " .. label .. ": " .. T.TAKEOVER_EXEMPT[label])
    end
end

local anyFailed = false
for _, suite in ipairs(suites) do
    local passed, failed, failures = 0, 0, {}
    T.loadCounts = { takeovers = 0, plain = 0 }
    for _, case in ipairs(suite.cases) do
        local ok, err = pcall(case.fn)
        if ok then
            passed = passed + 1
        else
            failed = failed + 1
            failures[#failures + 1] = case.name .. "  ->  " .. tostring(err)
        end
    end
    local loads = ""
    if T.TAKEOVER then
        loads = string.format("; %d takeovers, %d plain loads", T.loadCounts.takeovers, T.loadCounts.plain)
        if suite.cases.skipped then loads = loads .. "; skipped" end
        local verdict = T.takeoverVerdict(suite.label, T.loadCounts, suite.cases.skipped)
        if verdict then
            failed = failed + 1
            failures[#failures + 1] = verdict
        end
    end
    realPrint(string.format("%s: %d passed, %d failed (%d total)%s",
        suite.label, passed, failed, passed + failed, loads))
    for _, f in ipairs(failures) do
        realPrint("  FAIL: " .. f)
    end
    if failed > 0 then anyFailed = true end
end

os.exit(anyFailed and 1 or 0)
