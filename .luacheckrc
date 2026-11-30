-- Foundry: luacheck configuration.
-- WoW addon library (Lua 5.1). Run `luacheck .` from the repo root.

std = "lua51"
max_line_length = false

-- Foundry writes into the SlashCmdList table (SlashCmdList[key] = ...), so it is
-- a writable global, not read-only (luacheck treats read_globals fields as read-only).
globals = {
    "SlashCmdList",
}

-- WoW API globals Foundry only reads. Lua 5.1 builtins (print, pairs, table,
-- string, error, setmetatable, _G, ...) come from std = "lua51".
read_globals = {
    "CreateFrame",
    "C_Timer",  -- Foundry.Events RegisterBucket schedules its flush via C_Timer.NewTimer.
    "GetTime",  -- Foundry.Events trailing-edge buckets track their deadline with it.
    "C_AddOns",
    "IsLoggedIn",  -- Foundry.Lifecycle seeds its login catch-up flag from this at dispatcher creation.
    "UnitName",
    "GetRealmName",
    "InCombatLockdown",  -- Foundry.Lifecycle defers the addon-loaded identity release in combat.
    -- Foundry.List bridges the modern ScrollBox system.
    "ScrollUtil",
    "CreateScrollBoxListLinearView",
    "CreateDataProvider",
    "TooltipDataProcessor",  -- Foundry.Tooltip drives this (ships on Retail, Classic Era, and Pandaria Classic).
    -- Foundry.Menu bridges the Blizzard_Menu system (present on all supported flavors).
    "MenuUtil",              -- Entry points: CreateContextMenu; SetupMenu on DropdownButton.
    "Menu",                  -- Raw escape hatch via GetNativeHandles().menu; may be nil on some clients.
    "UIParent",              -- Foundry.Window anchors a caller's frame to it at call time.
    -- AddonListTooltip.lua adds a line to Blizzard's AddOns list tooltip.
    "AddonTooltip",
    "AddonTooltip_Update",
    "hooksecurefunc",
    "UnitGUID",
    "issecretvalue",
    "Enum",
    "C_StringUtil",
    "NORMAL_FONT_COLOR",
}

-- The module factories (Commands:New / Events:New) take an unused `self` by the
-- method-call idiom. Benign and shared across modules.
ignore = {
    "212/self",
}

-- The dev-only test suite mocks WoW globals and never ships; don't lint it as
-- addon code. Worktree checkouts under .worktrees/ carry their own Tests/ copies
-- that the bare "Tests/" pattern does not match from the repo root, so a
-- root-level run would re-lint them as addon code; each worktree lints itself.
exclude_files = {
    "Tests/",
    ".worktrees/",
    "Foundry_Dev/",  -- private nested dev repo: probes, scratch, staged SV data
}
