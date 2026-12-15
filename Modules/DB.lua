-- Foundry.DB
--
-- An AceDB-3.0 replacement: loads SavedVariables, applies defaults, runs
-- migrations, and exposes the live section tables (profile / char / global /
-- sv), stripping default-equal values back out at logout.
--
-- Clean-room: behavior-compatible with AceDB-3.0, no AceDB code reproduced.

local F = _G.Foundry_1_0
if not F then
    error("Foundry-1.0: DB.lua requires the Foundry-1.0 bootstrap (Foundry.lua) "
        .. "to have loaded first; _G.Foundry_1_0 is missing.", 0)
end
local BUILD = 5
local API_VERSION = 2

-- An older DB already serving is upgraded in place when this copy is newer
-- and the moment is safe; otherwise it keeps serving and this file loads
-- nothing. The checks only read, in a fixed order, and the first to fail names
-- the outcome; nil means this copy upgrades. BUILD, API_VERSION, served and
-- takingOver are read at file scope only: no function below may capture them.
local served = F:HasModule("DB") and F.DB or nil
if served == nil and F:HasModule("DB") then return end
if served ~= nil then
    -- rawget: a current copy reads none of the newer layout fields on an older
    -- library table through a normal lookup.
    if rawget(F, "_layoutVersion") ~= 1 then return end
    local outcome
    local build = rawget(served, "_build")
    local api = rawget(served, "API_VERSION")
    if rawget(served, "_layoutVersion") ~= 1 then
        outcome = "layout"
    elseif build ~= nil and (type(build) ~= "number" or build ~= math.floor(build)
        or build < 1 or build == math.huge or BUILD <= build) then
        outcome = "not used"
    elseif type(api) ~= "number" or api > API_VERSION then
        outcome = "refused: api version"
    elseif type(IsLoggedIn) ~= "function" or IsLoggedIn() then
        outcome = "after login"
    elseif type(InCombatLockdown) ~= "function" or InCombatLockdown() then
        outcome = "combat"
    else
        -- What a fresh load requires of Lifecycle and Events, then every key of
        -- the fresh state below by type; the logout entry and the size-warning
        -- controller are set later, so they may still be absent.
        local lifecycle, events = F.Lifecycle, F.Events
        local state, impl = rawget(served, "_state"), rawget(served, "_impl")
        local lifecycleState = type(lifecycle) == "table" and rawget(lifecycle, "_state") or nil
        if type(lifecycle) ~= "table" or type(lifecycle._RegisterPostLogout) ~= "function"
            or type(lifecycle._PlayerIdentity) ~= "function" then
            outcome = "refused: lifecycle seams"
        elseif type(events) ~= "table" or type(events.New) ~= "function" then
            outcome = "refused: events"
        elseif rawget(lifecycle, "_layoutVersion") ~= 1 or type(lifecycleState) ~= "table"
            or type(lifecycleState.postLogout) ~= "table" then
            outcome = "refused: lifecycle layout"
        elseif type(state) ~= "table" or type(impl) ~= "table" or type(impl.Controller) ~= "table"
            or type(impl.controllerMeta) ~= "table" then
            outcome = "refused: shape"
        else
            for _, key in ipairs({ "liveControllers", "liveControllersByAddon", "controllerStore", "stores" }) do
                if type(state[key]) ~= "table" then outcome = "refused: shape" end
            end
            if type(state.postLogoutRegistered) ~= "boolean"
                or (state.postLogoutEntry ~= nil and type(state.postLogoutEntry) ~= "function")
                or (state.sizeWarningEvents ~= nil and type(state.sizeWarningEvents) ~= "table") then
                outcome = "refused: shape"
            end
        end
        -- The logout strip rides one entry in Lifecycle's list, kept as it is:
        -- a second entry would strip twice, a missing one never.
        if not outcome then
            local entry, list, count = state.postLogoutEntry, lifecycleState.postLogout, 0
            for i = 1, #list do
                if entry ~= nil and rawequal(list[i], entry) then count = count + 1 end
            end
            if count ~= (state.postLogoutRegistered and 1 or 0) then outcome = "refused: logout entry" end
        end
        if not outcome then
            local listed = {}
            for i = 1, #state.stores do listed[state.stores[i]] = true end
            for _, record in pairs(state.controllerStore) do
                if not listed[record] then outcome = "refused: stores" end
            end
        end
        if not outcome then
            -- The fields a store is built with; defaults is the one that may be
            -- absent.
            local RECORD = {
                addonName = "string", svName = "string", sv = "table", defaults = "table",
                charKey = "string", profileKey = "string", sections = "table", materialized = "table",
                sizeWarningHandlers = "table", destroyed = "boolean", onMismatch = "function",
            }
            for i = 1, #state.stores do
                local record = state.stores[i]
                if type(record) ~= "table" then
                    outcome = "refused: store record"
                else
                    for key in pairs(record) do
                        if RECORD[key] == nil then outcome = "refused: store record" end
                    end
                    for key, kind in pairs(RECORD) do
                        local got = type(record[key])
                        if got ~= kind and not (key == "defaults" and got == "nil") then
                            outcome = "refused: store record"
                        end
                    end
                end
            end
        end
        if not outcome then
            -- The handler slot is rewritten below, so the controller must be
            -- one whose layout this copy knows, holding the serving handler.
            local warn = state.sizeWarningEvents
            local handlers = warn ~= nil and rawget(warn, "_handlers") or nil
            if warn ~= nil and (type(handlers) ~= "table"
                or not rawequal(handlers.SAVED_VARIABLES_TOO_LARGE, impl.onSavedVariablesTooLarge)
                or rawget(events, "_layoutVersion") ~= 1) then
                outcome = "refused: size warning"
            end
        end
    end
    if outcome then
        if outcome:sub(1, 9) == "refused: " and F.IS_DEV_BUILD then
            F:RaiseDevError("DB: a newer copy from " .. tostring((...))
                .. " did not upgrade the active copy (" .. outcome .. ")")
        end
        return
    end
end
local takingOver = served ~= nil

if not takingOver then
    if type(F.Lifecycle) ~= "table"
        or type(F.Lifecycle._RegisterPostLogout) ~= "function"
        or type(F.Lifecycle._PlayerIdentity) ~= "function" then
        F:RaiseDevError("DB requires Lifecycle's post-logout seam "
            .. "(F.Lifecycle._RegisterPostLogout) and its player-identity check "
            .. "(F.Lifecycle._PlayerIdentity), which the Foundry core serving this "
            .. "session does not provide. The Foundry core serving this session reports "
            .. "version " .. tostring(F.VERSION) .. " (API_VERSION " .. tostring(F.API_VERSION)
            .. "), from " .. tostring(F.SOURCE) .. ". This has two possible causes: either "
            .. "an older standalone Foundry addon won the runtime and is serving everyone "
            .. "(update that addon to a newer version), or Foundry's files loaded in the "
            .. "wrong order and Lifecycle has not run yet (load through Foundry-1.0.xml, "
            .. "or list Lifecycle ahead of DB by hand). DB is unavailable this session.")
        return
    end
    if type(F.Events) ~= "table" or type(F.Events.New) ~= "function" then
        F:RaiseDevError("DB requires Foundry.Events, which the Foundry core serving this "
            .. "session does not provide. The Foundry core serving this session reports "
            .. "version " .. tostring(F.VERSION) .. ", from " .. tostring(F.SOURCE)
            .. ". This has two possible causes: either an older standalone Foundry addon "
            .. "won the runtime and is serving everyone (update that addon to a newer "
            .. "version), or Foundry's files loaded in the wrong order and Events has "
            .. "not run yet (load through Foundry-1.0.xml, or list Events ahead of DB "
            .. "by hand). DB is unavailable this session.")
        return
    end
end

-- On an upgrade every definition below lands in the serving tables, so the
-- older copy's controllers, stores and logout entry reach the newer code.
local DB = served or {}

--------------------------------------------------------------------------------
-- Shared private state
--------------------------------------------------------------------------------

-- All module state lives on the module table. sizeWarningEvents is set once,
-- when it is first needed, so it and the flag are always read through the
-- state table.
if not takingOver then
    DB._layoutVersion = 1
    DB._state = {
        liveControllers = {},
        liveControllersByAddon = {},
        -- Held OFF the controller: a present `_store` field would bypass
        -- __newindex's write-guard (Lua 5.1 only traps ABSENT keys).
        controllerStore = {},
        stores = {},
        postLogoutRegistered = false,
    }
    DB._impl = {}
end
local S, I = DB._state, DB._impl
local liveControllers, liveControllersByAddon = S.liveControllers, S.liveControllersByAddon
local controllerStore, stores = S.controllerStore, S.stores

local SECTION_GLOBAL = "global"
local SECTION_PROFILE = "profile"
local SECTION_CHAR = "char"

-- Unsupported AceDB surface; accessing any of these names raises loudly
-- instead of returning nil or writing silently.
local DENY_LIST = {
    realm = true, class = true, race = true, faction = true,
    factionrealm = true, factionrealmregion = true, locale = true,
    profiles = true, keys = true, defaults = true, parent = true, children = true,
    callbacks = true,
    SetProfile = true, GetProfiles = true, GetCurrentProfile = true,
    CopyProfile = true, DeleteProfile = true, ResetProfile = true, ResetDB = true,
    RegisterDefaults = true, RegisterNamespace = true, GetNamespace = true,
    RegisterCallback = true, UnregisterCallback = true, UnregisterAllCallbacks = true,
}

-- Reserved field names (sections, methods, underscore-prefixed); writing to
-- any of these raises.
local RESERVED = {
    profile = true, char = true, global = true, sv = true,
    OnReady = true, OnSavedVariablesTooLarge = true, GetNativeHandles = true, Destroy = true,
}

local REFERENCE_TAIL = "; see the DB Reference page"

-- Raises in both dev and release builds -- do not swap for RaiseDevError.
local function refuse(msg)
    error("Foundry-1.0: " .. tostring(msg), 3)
end

local function onSavedVariablesTooLarge(_, addonName)
    local controllers = liveControllersByAddon[addonName]
    if not controllers then return end
    local svNames, callbackFailed, callbackErr = {}, false, nil
    local snapshot = {}
    for i = 1, #controllers do
        local controller = controllers[i]
        local store = controllerStore[controller]
        local handlers = {}
        if store and not store.destroyed then
            for j = 1, #store.sizeWarningHandlers do
                handlers[j] = store.sizeWarningHandlers[j]
            end
            svNames[#svNames + 1] = store.svName
        end
        snapshot[i] = { controller = controller, store = store, handlers = handlers }
    end
    for i = 1, #snapshot do
        local recipient = snapshot[i]
        local controller, store = recipient.controller, recipient.store
        if store then
            for j = 1, #recipient.handlers do
                local handler = recipient.handlers[j]
                local ok, err = pcall(handler, controller, addonName, store.svName)
                if not ok then
                    if not callbackFailed then callbackErr = err end
                    callbackFailed = true
                end
            end
        end
    end
    if #svNames > 0 then
        local message = "DB: addon '" .. addonName .. "' SavedVariables globals '"
            .. table.concat(svNames, "', '") .. "' were too large for the client to save"
        if callbackFailed then
            message = message .. "; a size-warning callback errored: " .. tostring(callbackErr)
        end
        F:RaiseDevError(message)
    end
end
I.onSavedVariablesTooLarge = onSavedVariablesTooLarge

local function registerSizeWarning()
    if S.sizeWarningEvents then return end
    local warningController = F.Events:New("Foundry.DB")
    local ok, err = pcall(warningController.Register, warningController,
        "SAVED_VARIABLES_TOO_LARGE", I.onSavedVariablesTooLarge)
    if not ok then
        warningController:Destroy()
        error(err, 0)
    end
    S.sizeWarningEvents = warningController
end

--------------------------------------------------------------------------------
-- Defaults application, stripping, and helpers
--------------------------------------------------------------------------------

-- Defaults tables may not use wildcard ('*' / '**') keys; DB:New rejects them.
local function findWildcard(tbl, pathPrefix)
    for k, v in pairs(tbl) do
        if k == "*" or k == "**" then
            return pathPrefix .. tostring(k)
        end
        if type(v) == "table" then
            local found = findWildcard(v, pathPrefix .. tostring(k) .. ".")
            if found then return found end
        end
    end
    return nil
end

-- Fills only nil slots when applying defaults: a stored `false` is never
-- overwritten by a default `true`.
local function applyDefaults(stored, defaults, onMismatch, path)
    for k, dv in pairs(defaults) do
        local sv = stored[k]
        if type(dv) == "table" then
            if sv == nil then
                local fresh = {}
                stored[k] = fresh
                applyDefaults(fresh, dv, onMismatch, path .. tostring(k) .. ".")
            elseif type(sv) == "table" then
                applyDefaults(sv, dv, onMismatch, path .. tostring(k) .. ".")
            else
                if onMismatch then onMismatch(path .. tostring(k)) end
            end
        else
            if sv == nil then
                stored[k] = dv
            end
        end
    end
end

-- Strips values equal to their default back out at logout, keeping the
-- saved file small; type-mismatched values are left untouched.
local function stripDefaults(stored, defaults)
    for k, dv in pairs(defaults) do
        local sv = stored[k]
        if type(dv) == "table" then
            if type(sv) == "table" then
                stripDefaults(sv, dv)
                if next(sv) == nil then
                    stored[k] = nil
                end
            end
        elseif sv == dv then
            stored[k] = nil
        end
    end
end

-- The active store never read this section. Strip only shared defaults and
-- only prune empty branches when this strip removed their last value.
local function stripCompatibleDefaults(stored, defaults, prior)
    local removed = false
    for k, previous in pairs(prior) do
        local sv, dv = stored[k], defaults[k]
        if type(previous) == "table" then
            if type(sv) == "table" and type(dv) == "table" and stripCompatibleDefaults(sv, dv, previous)
                and next(sv) == nil then
                stored[k] = nil
                removed = true
            end
        elseif sv == dv and dv == previous then
            stored[k] = nil
            removed = true
        end
    end
    return removed
end

local function splitPath(path)
    local parts = {}
    for piece in tostring(path):gmatch("[^.]+") do
        parts[#parts + 1] = piece
    end
    return parts
end

--------------------------------------------------------------------------------
-- The logout strip (rides Lifecycle's post-logout seam)
--------------------------------------------------------------------------------

local function stripPriorSection(store, section, stored, failed)
    if store.materialized[section] then return end
    local defaults = store.defaults[section]
    if type(stored) ~= "table" or type(defaults) ~= "table" then return end
    for i = 1, #failed do
        local attempt = failed[i]
        local prior = attempt.defaults[section]
        if type(prior) == "table" and rawequal(attempt.sections[section], stored) then
            stripCompatibleDefaults(stored, defaults, prior)
        end
    end
end

local function stripStore(store, failed)
    local sv = store.sv
    if type(sv) ~= "table" then return end
    local defaults = store.defaults

    if defaults then
        if store.materialized[SECTION_GLOBAL] and type(sv.global) == "table"
            and type(defaults.global) == "table" then
            stripDefaults(sv.global, defaults.global)
        end
        if store.materialized[SECTION_PROFILE] and defaults.profile
            and type(defaults.profile) == "table"
            and type(sv.profiles) == "table"
            and type(sv.profiles[store.profileKey]) == "table" then
            stripDefaults(sv.profiles[store.profileKey], defaults.profile)
        end
        if store.materialized[SECTION_CHAR] and defaults.char
            and type(defaults.char) == "table"
            and type(sv.char) == "table"
            and type(sv.char[store.charKey]) == "table" then
            stripDefaults(sv.char[store.charKey], defaults.char)
        end
        if failed then
            stripPriorSection(store, SECTION_GLOBAL, sv.global, failed)
            if type(sv.profiles) == "table" then
                stripPriorSection(store, SECTION_PROFILE, sv.profiles[store.profileKey], failed)
            end
            if type(sv.char) == "table" then
                stripPriorSection(store, SECTION_CHAR, sv.char[store.charKey], failed)
            end
        end
    end

    -- Only char buckets are pruned; empty named profiles deliberately
    -- survive (AceDB parity).
    if type(sv.char) == "table" then
        for key, bucket in pairs(sv.char) do
            if type(bucket) == "table" and next(bucket) == nil then
                sv.char[key] = nil
            end
        end
    end

    if type(sv.global) == "table" and next(sv.global) == nil then
        sv.global = nil
    end
    if type(sv.char) == "table" and next(sv.char) == nil then
        sv.char = nil
    end
    if type(sv.profiles) == "table" and next(sv.profiles) == nil then
        sv.profiles = nil
    end
end

-- The newest defaults govern each save. A failed constructor may already
-- have materialized a section that the newest store leaves unread.
local function onLogout()
    local newest, failedBySave = {}, {}
    for i = 1, #stores do
        local store = stores[i]
        local sv = store.sv
        newest[sv] = store
        if store.materialized.failedConstruction then
            local failed = failedBySave[sv]
            if not failed then
                failed = {}
                failedBySave[sv] = failed
            end
            failed[#failed + 1] = store
        end
    end
    local snapshot, n = {}, 0
    for i = 1, #stores do
        local s = stores[i]
        if newest[s.sv] == s then n = n + 1; snapshot[n] = s end
    end
    local raised, firstErr = false, nil
    for i = 1, n do
        local store = snapshot[i]
        local ok, err = pcall(stripStore, store, failedBySave[store.sv])
        if not ok and not raised then raised, firstErr = true, err end
    end
    if raised then
        F:RaiseDevError("DB: a store's logout strip errored: " .. tostring(firstErr))
    end
end
I.onLogout = onLogout

--------------------------------------------------------------------------------
-- Controller
--------------------------------------------------------------------------------

local function materialize(store, section)
    local cache = store.sections
    local existing = cache[section]
    if existing ~= nil then return existing end

    local sv = store.sv
    local defaults = store.defaults
    local tbl, sectionDefaults

    if section == SECTION_GLOBAL then
        if type(sv.global) ~= "table" then sv.global = {} end
        tbl = sv.global
        sectionDefaults = defaults and defaults.global
    elseif section == SECTION_PROFILE then
        if type(sv.profiles) ~= "table" then sv.profiles = {} end
        if type(sv.profiles[store.profileKey]) ~= "table" then
            sv.profiles[store.profileKey] = {}
        end
        tbl = sv.profiles[store.profileKey]
        sectionDefaults = defaults and defaults.profile
    elseif section == SECTION_CHAR then
        if type(sv.char) ~= "table" then sv.char = {} end
        if type(sv.char[store.charKey]) ~= "table" then
            sv.char[store.charKey] = {}
        end
        tbl = sv.char[store.charKey]
        sectionDefaults = defaults and defaults.char
    end

    -- Must flag materialized BEFORE applying defaults, or a raised
    -- onMismatch would leave partial defaults unstripped at logout.
    cache[section] = tbl
    store.materialized[section] = true

    if type(sectionDefaults) == "table" then
        applyDefaults(tbl, sectionDefaults, store.onMismatch, section .. ".")
    end

    return tbl
end
I.materialize = materialize

local Controller = I.Controller or {}
I.Controller = Controller

function Controller.OnReady(self, handler)
    local store = controllerStore[self]
    if store == nil then
        refuse("DB:OnReady called on a non-controller value")
    end
    if store.destroyed then
        F:RaiseDevError("DB:OnReady called on a destroyed controller")
        return
    end
    if type(handler) ~= "function" then
        F:RaiseDevError("DB:OnReady: handler must be a function")
        return
    end
    -- The ready moment completed inside :New, so every registration is a
    -- synchronous catch-up. Multiple handlers are allowed; each runs once, now.
    handler(self)
end

-- Register a handler for the client's end-of-session SavedVariables size
-- warning; fires only if this DB's addon could not be saved. Safe to
-- Destroy() the DB or register another handler from within the handler.
function Controller.OnSavedVariablesTooLarge(self, handler)
    local store = controllerStore[self]
    if store == nil then
        refuse("DB:OnSavedVariablesTooLarge called on a non-controller value")
    end
    if store.destroyed then
        F:RaiseDevError("DB:OnSavedVariablesTooLarge called on a destroyed controller")
        return
    end
    if type(handler) ~= "function" then
        F:RaiseDevError("DB:OnSavedVariablesTooLarge: handler must be a function")
        return
    end
    store.sizeWarningHandlers[#store.sizeWarningHandlers + 1] = handler
end

function Controller.GetNativeHandles(self)
    local store = controllerStore[self]
    if store == nil then
        refuse("DB:GetNativeHandles called on a non-controller value")
    end
    if store.destroyed then
        F:RaiseDevError("DB:GetNativeHandles called on a destroyed controller")
        return
    end
    -- charKey, profileKey, and materialized are SNAPSHOT copies; mutating
    -- the returned table never affects live behavior.
    local matSnapshot = {}
    for k, v in pairs(store.materialized) do matSnapshot[k] = v end
    return {
        sv = store.sv,
        charKey = store.charKey,
        profileKey = store.profileKey,
        materialized = matSnapshot,
    }
end

function Controller.Destroy(self)
    local store = controllerStore[self]
    if store == nil then
        refuse("DB:Destroy called on a non-controller value")
    end
    if store.destroyed then
        F:RaiseDevError("DB:Destroy called on a destroyed controller")
        return
    end
    -- Frees the sv slot for a later :New. Never deletes or mutates saved
    -- data; the strip still runs at logout unless a later :New covers the
    -- same sv. Existing section table references stay valid: sections are
    -- the SV's own tables, safe to cache.
    store.destroyed = true
    local byAddon = liveControllersByAddon[store.addonName]
    if byAddon then
        for i = #byAddon, 1, -1 do
            if byAddon[i] == self then
                -- New owns the reservation until it publishes the controller.
                if liveControllers[store.svName] == self then
                    liveControllers[store.svName] = nil
                end
                table.remove(byAddon, i)
                break
            end
        end
        if #byAddon == 0 then
            liveControllersByAddon[store.addonName] = nil
        end
    end
    store.sizeWarningHandlers = {}
end

-- __index: sections/methods resolve normally; deny-listed names raise.
-- __newindex: reserved/deny-listed names raise; anything else is a plain
-- raw write (like a normal AceDB db object). Sections are served from the
-- store cache, never rawset on the controller, or __index/__newindex stop
-- firing for that key.
local controllerMeta = I.controllerMeta or {}
I.controllerMeta = controllerMeta

function controllerMeta.__index(self, key)
    local store = controllerStore[self]

    if key == SECTION_GLOBAL or key == SECTION_PROFILE or key == SECTION_CHAR then
        if store.destroyed then
            refuse("DB: section '" .. key
                .. "' read on a destroyed controller")
        end
        return materialize(store, key)
    end

    -- db.sv: the live SavedVariables root (the unmerged store).
    if key == "sv" then
        if store.destroyed then
            refuse("DB: section 'sv' read on a destroyed controller")
        end
        return store.sv
    end

    local method = Controller[key]
    if method then return method end

    if DENY_LIST[key] then
        refuse("DB: AceDB feature '" .. key
            .. "' is not supported by Foundry.DB" .. REFERENCE_TAIL)
    end

    return nil
end

function controllerMeta.__newindex(self, key, value)
    -- Load-bearing: without this guard, `db.realm = {}` would rawset onto
    -- the controller and permanently shadow the deny-list for that key.
    if RESERVED[key] or DENY_LIST[key]
        or (type(key) == "string" and key:sub(1, 1) == "_") then
        refuse("DB: '" .. tostring(key)
            .. "' is reserved or unsupported and cannot be assigned on the controller"
            .. REFERENCE_TAIL)
    end
    rawset(self, key, value)
end

-- Captures nothing but F, so a store's handler can be rebuilt at any time.
local function makeOnMismatch()
    return function(slotPath)
        F:RaiseDevError("DB: stored value at '" .. slotPath
            .. "' has a type that conflicts with its table-typed default; the "
            .. "stored value is preserved and the default subtree is not applied")
    end
end
I.makeOnMismatch = makeOnMismatch

--------------------------------------------------------------------------------
-- Factory
--------------------------------------------------------------------------------

local function validateDefaults(defaults)
    for k, v in pairs(defaults) do
        if k ~= SECTION_PROFILE and k ~= SECTION_CHAR and k ~= SECTION_GLOBAL then
            return "DB:New: defaults section '" .. tostring(k)
                .. "' is not supported; only 'profile', 'char', and 'global' are"
        end
        if type(v) ~= "table" then
            return "DB:New: defaults.'" .. tostring(k) .. "' must be a table"
        end
    end
    local wildcard = findWildcard(defaults, "")
    if wildcard then
        return "DB:New: wildcard default key '" .. wildcard
            .. "' is not supported by Foundry.DB"
    end
    return nil
end

-- charKey is the full unique name on realms with region-wide unique names,
-- else "Name - Realm"; legacyKey holds the pre-upgrade key when it differs.
local function resolveCharKey()
    local name, realmOrMsg, keyOrReason, legacyKey = F.Lifecycle._PlayerIdentity()
    if not name then
        return nil, "DB:New: " .. realmOrMsg .. "; construction refused"
    end
    if type(keyOrReason) ~= "string" then
        return nil, "DB:New: the Foundry core serving this session predates the "
            .. "full-name character key; construction refused"
    end
    return keyOrReason, legacyKey, name
end

-- Read-only: decides whether to migrate data from a legacy character key
-- onto the new key. Never writes or raises.
local function planLegacyMove(existing, charKey, legacyKey, first)
    if legacyKey == nil then return false end          -- no legacy key to move
    if type(existing) ~= "table" then return false end  -- fresh SV: nothing to move

    local pk = type(existing.profileKeys) == "table" and existing.profileKeys or nil
    local ch = type(existing.char) == "table" and existing.char or nil

    local legacyProfileKey = pk and pk[legacyKey] or nil
    if legacyProfileKey == nil and not (ch and type(ch[legacyKey]) == "table") then
        return false   -- neither section holds the legacy key
    end
    if legacyProfileKey ~= nil and type(legacyProfileKey) ~= "string" then
        return false   -- malformed profileKeys[legacyKey]: skip the move, never refuse
    end

    if (pk and pk[charKey] ~= nil) or (ch and ch[charKey] ~= nil) then
        return false   -- charKey must be absent from both sections
    end

    -- A claimant is any other string key equal to `first` or prefixed "first ".
    local prefix = first .. " "
    local function hasClaimant(section)
        if not section then return false end
        for k in pairs(section) do
            if type(k) == "string" and k ~= charKey and not k:find(" - ", 1, true)
                and (k == first or k:sub(1, #prefix) == prefix) then
                return true
            end
        end
        return false
    end
    if hasClaimant(pk) or hasClaimant(ch) then return false end

    return true
end

local function readStampPath(node, pathParts, depth)
    for i = 1, depth do
        if node == nil then return nil end
        if type(node) ~= "table" then return nil, i - 1 end
        node = node[pathParts[i]]
    end
    return node
end

-- Omit a scalar default that would occupy a stamp parent. Copy only its
-- branch so other defaults still apply during migration. A refused store
-- also needs this copy to preserve a saved default-equal parent at logout.
local function withoutStampParentDefault(defaults, pathParts, index, parentIndex)
    local key = pathParts[index]
    local copy = {}
    for k, v in pairs(defaults) do
        if k ~= key then copy[k] = v end
    end
    if index < parentIndex then
        copy[key] = withoutStampParentDefault(defaults[key], pathParts, index + 1, parentIndex)
    end
    return copy
end

local function checkStampParents(store, pathParts)
    local node = store.sv
    for i = 1, #pathParts - 1 do
        node = node[pathParts[i]]
        if node == nil then return end
        if type(node) ~= "table" then
            return ("DB:New: cannot write schema stamp at '%s' because '%s' contains a %s value."
                .. " The version stamp was not written."):format(table.concat(pathParts, "."),
                    table.concat(pathParts, ".", 1, i), type(node))
        end
    end
end

local function ensureStampParents(node, pathParts, depth)
    for i = 1, depth do
        local key = pathParts[i]
        if node[key] == nil then
            node[key] = {}
        end
        node = node[key]
    end
    return node
end

-- Reading db.global during a migration must leave the legacy scalar in place
-- so the callback can convert it. Apply that parent's table default afterward.
local function deferStampParentDefault(store, pathParts)
    local _, blockedAt = readStampPath(store.sv, pathParts, #pathParts)
    local branch = blockedAt and readStampPath(store.defaults, pathParts, blockedAt)
    if type(branch) ~= "table" then return end

    local defaults = store.defaults
    store.defaults = withoutStampParentDefault(defaults, pathParts, 1, blockedAt)
    return { defaults = defaults, branch = branch, depth = blockedAt }
end

local function restoreStampParentDefault(store, pathParts, deferred)
    store.defaults = deferred.defaults
    if store.materialized[SECTION_GLOBAL] then
        local parent = ensureStampParents(store.sv, pathParts, deferred.depth)
        local path = table.concat(pathParts, ".", 1, deferred.depth) .. "."
        applyDefaults(parent, deferred.branch, store.onMismatch, path)
    end
end

-- A migration may replace or clear a saved entry after reading it. Only
-- refresh sections it already opened, and never reapply defaults in place.
local function refreshKeyedSection(store, section, bucket, key)
    local cached = store.sections[section]
    if store.destroyed or not cached or (type(bucket) == "table" and rawequal(cached, bucket[key])) then return end
    store.sections[section] = nil
    store.materialized[section] = nil
    I.materialize(store, section)
end

local function initializeStore(c, store, schema, schemaPath, freshSV, storedVersion, stampDiagnostic)
    if stampDiagnostic then
        F:RaiseDevError(stampDiagnostic)
    end
    registerSizeWarning()
    if freshSV then
        _G[store.svName] = store.sv
    end

    local stamp = schema and (freshSV or storedVersion ~= schema.version)
    if stamp then
        local deferred
        if not freshSV then
            deferred = deferStampParentDefault(store, schemaPath)
            local version = type(storedVersion) == "number" and storedVersion or nil
            -- A write through c.profile or c.char can follow a raw replacement
            -- inside migrate. Keep the checks off ordinary reads, and forward
            -- through the serving methods if another copy takes over mid-call.
            setmetatable(c, {
                __index = function(self, key)
                    if key == SECTION_PROFILE then
                        refreshKeyedSection(store, key, store.sv.profiles, store.profileKey)
                    elseif key == SECTION_CHAR then
                        refreshKeyedSection(store, key, store.sv.char, store.charKey)
                    end
                    return controllerMeta.__index(self, key)
                end,
                __newindex = function(self, key, value)
                    controllerMeta.__newindex(self, key, value)
                end,
            })
            local ok, err = pcall(schema.migrate, c, version)
            setmetatable(c, controllerMeta)
            if not ok then
                return "DB:New: schema.migrate raised; construction refused (a half-migrated store is never handed out): "
                    .. tostring(err)
            end
            if store.destroyed then
                return "DB:New: schema.migrate destroyed the controller during construction"
            end
        end

        -- Validate the saved table before materialize could replace a scalar.
        local conflict = checkStampParents(store, schemaPath)
        if conflict then return conflict end

        -- A replacement needs fresh defaults even if the old table was read.
        local cachedGlobal = store.sections[SECTION_GLOBAL]
        if cachedGlobal and not rawequal(cachedGlobal, store.sv.global) then
            store.sections[SECTION_GLOBAL] = nil
            store.materialized[SECTION_GLOBAL] = nil
        end
        if deferred then
            restoreStampParentDefault(store, schemaPath, deferred)
        end
        materialize(store, SECTION_GLOBAL)
        -- Catch replacements the migration never read back before stamping.
        refreshKeyedSection(store, SECTION_PROFILE, store.sv.profiles, store.profileKey)
        refreshKeyedSection(store, SECTION_CHAR, store.sv.char, store.charKey)
        conflict = checkStampParents(store, schemaPath)
        if conflict then return conflict end
        local parent = ensureStampParents(store.sv, schemaPath, #schemaPath - 1)
        parent[schemaPath[#schemaPath]] = schema.version
    end
end

function DB:New(config)
    if type(config) ~= "table" then
        refuse("DB:New: config must be a table")
    end
    if type(config.name) ~= "string" or config.name == "" then
        refuse("DB:New: name must be a non-empty string")
    end
    if type(config.sv) ~= "string" or config.sv == "" then
        refuse("DB:New: sv must be a non-empty string")
    end
    if config.defaults ~= nil and type(config.defaults) ~= "table" then
        refuse("DB:New: defaults, when supplied, must be a table")
    end

    if config.defaultProfile ~= true then
        refuse("DB:New: defaultProfile must be the literal true; "
            .. "named-shared-profile and per-character-profile modes are not "
            .. "supported by Foundry.DB")
    end

    if config.defaults then
        local err = validateDefaults(config.defaults)
        if err then
            refuse(err)
        end
    end

    local defaults = config.defaults
    local schema = config.schema
    local schemaPath, scalarDefaultParent
    if schema ~= nil then
        if type(schema) ~= "table" then
            refuse("DB:New: schema, when supplied, must be a table")
        end
        if type(schema.version) ~= "number" or schema.version <= 0
            or schema.version % 1 ~= 0 then
            refuse("DB:New: schema.version must be a positive integer")
        end
        if type(schema.key) ~= "string" or schema.key == "" then
            refuse("DB:New: schema.key must be a non-empty dot-path string")
        end
        if type(schema.migrate) ~= "function" then
            refuse("DB:New: schema.migrate must be a function")
        end
        schemaPath = splitPath(schema.key)
        local rootSection = schemaPath[1]
        -- Rooted at 'global' only: char/profile are keyed-map sections and
        -- can't take a flat stamp path.
        if rootSection ~= SECTION_GLOBAL then
            refuse("DB:New: schema.key must be rooted at 'global' (got '"
                .. schema.key .. "'); char/profile are keyed sections")
        end
        -- Needs a key below the root; a bare "global" would overwrite the
        -- whole section with the version number.
        if #schemaPath < 2 then
            refuse("DB:New: schema.key must name a key inside 'global' (got '"
                .. schema.key .. "'); a bare section root would overwrite the "
                .. "whole section with the version stamp")
        end
        -- Must not be covered by declared defaults, or the strip would
        -- delete the stamp and migrate() would rerun forever.
        if defaults then
            local node = defaults
            for i = 1, #schemaPath do
                node = node[schemaPath[i]]
                if node == nil then break end
                if i < #schemaPath and type(node) ~= "table" then
                    scalarDefaultParent = i
                    break
                end
            end
            if node ~= nil and not scalarDefaultParent then
                refuse("DB:New: schema.key '" .. schema.key
                    .. "' is covered by declared defaults; the logout strip would "
                    .. "delete the stamp whenever it equals its default. Remove the "
                    .. "stamp key from the defaults table before adopting the schema seam")
            end
        end
    end

    if liveControllers[config.sv] then
        refuse("DB:New: sv '" .. config.sv
            .. "' already has a live controller; Destroy it first to re-register")
    end

    -- Second return (finished) only: the first is true while still loading,
    -- and a :New then would be clobbered by SavedVariables restore.
    local loaded = false
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local _, finished = C_AddOns.IsAddOnLoaded(config.name)
        loaded = (finished == true)
    end
    if not loaded then
        refuse("DB:New: addon '" .. config.name
            .. "' has not finished loading; its SavedVariables are not yet "
            .. "available. Construct DB inside the addon-loaded window")
    end

    local charKey, legacyKeyOrErr, first = resolveCharKey()
    if not charKey then
        refuse(legacyKeyOrErr)
    end
    local legacyKey = legacyKeyOrErr

    local existing = _G[config.sv]
    local freshSV = (existing == nil)
    if not freshSV then
        if type(existing) ~= "table" then
            refuse("DB:New: SavedVariables global '" .. config.sv
                .. "' is malformed (expected a table, got " .. type(existing)
                .. "); construction refused")
        end
        local malformed = nil
        if existing.profileKeys ~= nil and type(existing.profileKeys) ~= "table" then
            malformed = "profileKeys"
        elseif existing.profiles ~= nil and type(existing.profiles) ~= "table" then
            malformed = "profiles"
        elseif existing.char ~= nil and type(existing.char) ~= "table" then
            malformed = "char"
        elseif existing.global ~= nil and type(existing.global) ~= "table" then
            malformed = "global"
        end
        if not malformed and type(existing.profileKeys) == "table" then
            local pkv = existing.profileKeys[charKey]
            if pkv ~= nil and type(pkv) ~= "string" then
                malformed = "profileKeys['" .. charKey .. "']"
            end
        end
        if not malformed and type(existing.profiles) == "table" then
            for pk, pv in pairs(existing.profiles) do
                if type(pv) ~= "table" then
                    malformed = "profiles['" .. tostring(pk) .. "']"
                    break
                end
            end
        end
        if not malformed and type(existing.char) == "table" then
            for ck, cv in pairs(existing.char) do
                if type(cv) ~= "table" then
                    malformed = "char['" .. tostring(ck) .. "']"
                    break
                end
            end
        end
        if malformed then
            refuse("DB:New: SavedVariables '" .. config.sv
                .. "' is malformed at '" .. malformed
                .. "'; construction refused (the corrupt value is never overwritten)")
        end
    end

    local movePlanned = planLegacyMove(existing, charKey, legacyKey, first)

    local profileKey = "Default"
    if not freshSV and type(existing.profileKeys) == "table" then
        local lookupKey = movePlanned and legacyKey or charKey
        local saved = existing.profileKeys[lookupKey]
        if type(saved) == "string" and saved ~= "" then
            profileKey = saved
        end
    end

    local storedVersion, stampDiagnostic
    local initialDefaults = defaults
    if schema then
        storedVersion = readStampPath(existing, schemaPath, #schemaPath)
        if type(storedVersion) == "number" and storedVersion > schema.version then
            refuse("DB:New: stored schema version " .. storedVersion
                .. " is newer than this build's declared version " .. schema.version
                .. " (downgrade); construction refused, SavedVariables untouched")
        end
        -- A dev error belongs in preflight. A release print hook can call
        -- New again, so the warning waits until this construction owns the slot.
        if storedVersion ~= nil and type(storedVersion) ~= "number" then
            stampDiagnostic = "DB:New: schema stamp at '" .. schema.key
                .. "' is present but not a number (got a " .. type(storedVersion)
                .. "); it bypasses the downgrade check by type and is treated as "
                .. "unversioned -- migrate(db, nil) runs and the stamp is overwritten"
            if F.IS_DEV_BUILD then
                F:RaiseDevError(stampDiagnostic)
            end
        end
        if scalarDefaultParent and storedVersion ~= schema.version then
            initialDefaults = withoutStampParentDefault(defaults, schemaPath, 1, scalarDefaultParent)
        end
    end

    -- Preflight is read-only. The migration can change the stamp's parent
    -- tables, so their final shape is checked after it runs.

    -- Keep a fresh root private until native registration succeeds. A retry
    -- after registration fails still needs to skip the migration.
    local sv = existing or {}

    -- One-time move of legacy-key data onto charKey.
    if movePlanned then
        if type(sv.char) == "table" and sv.char[legacyKey] ~= nil then
            sv.char[charKey] = sv.char[legacyKey]
            sv.char[legacyKey] = nil
        end
        if type(sv.profileKeys) == "table" then
            sv.profileKeys[legacyKey] = nil
        end
    end

    if type(sv.profileKeys) ~= "table" then sv.profileKeys = {} end
    sv.profileKeys[charKey] = profileKey

    local store = {
        addonName = config.name,
        svName = config.sv,
        sv = sv,
        defaults = initialDefaults,
        charKey = charKey,
        profileKey = profileKey,
        sections = {},        -- section name -> live table (the cache)
        materialized = {},    -- section name -> true once a read begins
        sizeWarningHandlers = {},
        destroyed = false,
    }
    store.onMismatch = makeOnMismatch()

    stores[#stores + 1] = store

    -- One entry per session, however many stores: it looks up the strip on
    -- the module table each time it runs.
    if not S.postLogoutRegistered then
        S.postLogoutEntry = function()
            return DB._impl.onLogout()
        end
        F.Lifecycle._RegisterPostLogout(S.postLogoutEntry)
        S.postLogoutRegistered = true
    end

    -- Metatable-backed; not Mixin()-able.
    local c = setmetatable({}, controllerMeta)
    controllerStore[c] = store
    liveControllers[config.sv] = c

    -- The failed attempt may have materialized defaults for the logout
    -- strip, but its controller never becomes a size-warning recipient.
    local initialized, failure = pcall(initializeStore, c, store, schema, schemaPath,
        freshSV, storedVersion, stampDiagnostic)
    if not initialized or failure then
        store.destroyed = true
        if store.defaults and next(store.materialized) then
            store.materialized.failedConstruction = true
        end
        store.sizeWarningHandlers = {}
        if liveControllers[store.svName] == c then
            liveControllers[store.svName] = nil
        end
        if not initialized then error(failure, 0) end
        refuse(failure)
    end

    store.defaults = defaults
    local byAddon = liveControllersByAddon[store.addonName]
    if not byAddon then
        byAddon = {}
        liveControllersByAddon[store.addonName] = byAddon
    end
    byAddon[#byAddon + 1] = c

    return c
end

-- The older copy's size-warning controller and stores keep their tables; only
-- the handlers they hold are swapped for this copy's, by table writes. The
-- logout entry stays as it is: it looks the strip up on the module table.
if takingOver then
    if S.sizeWarningEvents then
        S.sizeWarningEvents._handlers.SAVED_VARIABLES_TOO_LARGE = I.onSavedVariablesTooLarge
    end
    for i = 1, #stores do
        stores[i].onMismatch = makeOnMismatch()
    end
end

-- Written last, so a copy that fails before this point leaves the serving DB
-- reporting what it did before.
DB.API_VERSION = API_VERSION
DB._source = ...
DB._build = BUILD

if not takingOver then
    F:RegisterModule("DB", DB)
end
