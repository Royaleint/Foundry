# Changelog

All notable changes to Foundry are recorded here.

## [1.0.120] - 2026-12-28

### Changed
- Error and chat messages that began with `Foundry-1.0:` now begin with `Foundry:`. An older copy of Foundry can still be the active one, so if your addon or its tests match the prefix, match both. The addon folder and dependency name are still `Foundry-1.0`, so your TOC does not change.
- `/foundry copies` now shows `not newer` instead of `not used` for a copy that is not a newer build than the active one. Copies from 1.0.115 through 1.0.119 still show `not used`.

## [1.0.119] - 2026-12-17

### Fixed
- If an addon's migration replaces or clears its saved global table, or the saved table for its active profile or character, `db.global`, `db.profile` and `db.char` now point at the new table. Before, changes made afterwards looked saved but reverted at logout. A local variable your migration kept for the old table still points at the old one, so read `db.global`, `db.profile` or `db.char` again after replacing it.

## [1.0.118] - 2026-12-10

### Fixed
- Foundry now preserves an existing setting when it blocks the path to a database version number. An addon can convert the setting during migration and use the new defaults immediately.
- If database setup fails, the addon can retry in the same session.

### Changed
- When an addon registers the same event twice on one controller, the error message now includes the name the addon supplied for that controller. If no usable name is available, the message shows a question mark.

## [1.0.117] - 2026-12-01

### Fixed
- On WoW Forever, addons can now start when an embedded copy of Foundry 1.0.106 through 1.0.114 loads first. If Foundry 1.0.117 loads before login and out of combat, those addons can open their existing character settings even when the game supplies no realm name.

### Changed
- Foundry now appears under **Library** in the AddOns list. The description identifies Foundry as an alternative to Ace3 for addons built with Blizzard APIs. When standalone Foundry is enabled and loaded, hover over its entry in game to see the names of installed addons that list it as a required or optional dependency. Their names appear in cyan.

## [1.0.116] - 2026-11-20

### Fixed
- **WoW Forever: addons using Foundry start again.** Since the 2026-11-20
  Forever patch, `GetRealmName()` returns an empty string there. Foundry was
  waiting for a realm name before running `OnAddonLoaded` and `OnLogin` hooks
  and before building any `Foundry.DB` database, so those never ran. On
  clients where character names are unique across the region, Foundry no
  longer waits for a realm: the character key is still the first name and
  surname, so data already saved under that key is found as before. Clients
  that key characters by realm are unchanged.

### Changed
- A copy of 1.0.115 that loads first is upgraded by this release if it loads
  before login and out of combat. A 1.0.114 or earlier copy that loads first
  is not, and on WoW Forever it keeps every addon using Foundry from
  starting. Update the embedded copy in each addon you ship, and keep
  `## OptionalDeps: Foundry-1.0` so the standalone loads first.

## [1.0.115] - 2026-11-11

### Added
- **A newer copy of Foundry can now upgrade an older one while the game is
  loading.** Before, the first copy to load always kept running. Now, when a
  later copy is a newer build, its API_VERSION is not lower, and it loads
  before login and out of combat, addons that use Foundry run that copy's core
  and the modules it carries. This only works when the copy that loaded first
  is 1.0.115 or newer, so it first matters with the release after 1.0.115. A
  1.0.114 or earlier copy that loads first is never upgraded. The upgrade is a
  safety net, so keep `## OptionalDeps: Foundry-1.0` to make the standalone
  load first.
- **`/foundry copies`** lists the active copy, each module that comes from a
  different copy, and each other copy with what happened to it (for example
  `upgraded to` or `combat`). See "Which copy runs" in the README.

## [1.0.114] - 2026-10-31

### Added
- **Foundry.Settings: launcher entries.**
  `F.Settings:New({ title = ..., buttonText = ..., launch = fn })` registers an
  entry under AddOns in the Settings panel that holds one button. Clicking it
  calls your function with no arguments, which should show your own options
  window. Use it when your options live in your own window instead of
  building a placeholder panel. The entry's title and button text are found by
  the Settings search. Settings moves to API_VERSION 2 and the library to
  API_VERSION 7. Only one Foundry copy runs, the first one loaded, so it may be
  older than the copy you shipped (see "Which copy runs, and why" on the
  Packaging Foundry wiki page). To raise an error on an
  older copy, call `F:RequireModule("Settings", 2)`. To fall back instead,
  check `F.Settings and (F.Settings.API_VERSION or 0) >= 2` before using it.

## [1.0.113] - 2026-10-28

### Changed
- Foundry.Settings now always uses Blizzard's Settings API. Every client
  Foundry supports has it, so addons on those clients see no change, and
  `GetNativeHandles().mode` is always `"settings"`. On a client without the
  Settings API, `Settings:New` registers nothing. Dev builds raise an error.
  Release builds print a message and return without registering, instead of
  falling back to the old InterfaceOptions panel.

## [1.0.112] - 2026-10-26

### Fixed
- Foundry.Tooltip no longer skips a handler during a render when another
  handler of the same tooltip type destroys a controller and then creates a
  new one. The new controller now runs in that same render too, including
  when the handler that created it destroyed itself and was the last handler
  in the list.

### Changed
- If your addon still holds a destroyed tooltip controller, it keeps later
  controllers of the same tooltip type from being freed until you release it.
  Set your reference to nil after calling `Destroy`.

## [1.0.111] - 2026-10-21

### Fixed
- Foundry.List now refuses a NaN or infinite `config.extent`, and handles a NaN
  or infinite value from `extentCalculator` the same way, matching how it already
  treated zero and negative values. Dev builds raise an error. Release builds print
  a message and then refuse the list (`config.extent`) or fall back to an extent of
  1 (`extentCalculator`).

### Changed
- The TOC notes and README now describe Foundry as a modern addon library and
  Ace3 alternative.

## [1.0.110] - 2026-10-13

### Changed
- Updated for patch 12.1.5 and includes minor internal cleanup.

## [1.0.109] - 2026-10-09

### Changed
- **Documentation: the Commands, Events, Lifecycle and List module comments
  are trimmed to short notes for addon authors.** The Events notes now say what
  leading and trailing buckets do and when an invalid event name can throw.
  The Lifecycle header now says that a hook held for the character's full
  name also waits for combat to end. No change to behavior.

## [1.0.108] - 2026-10-01

### Changed
- Maintenance release in preparation for future modules.

## [1.0.107] - 2026-09-29

### Fixed
- Three Foundry.DB error messages no longer mention an internal document.

## [1.0.106] - 2026-09-26

### Added
- **Foundry.Window**, a new module that makes a window draggable and
  remembers where you left it. You create the frame and its title bar (or
  any drag handle); `F.Window:Attach(win, config)` wires the drag, keeps the
  window on screen, and saves its position into a table you own, falling
  back to your default position if the saved record is empty or damaged
  (the saved table itself must exist). Attach refuses a window that isn't
  parented directly to UIParent, since the save and restore math is only
  correct for that case. `F.Window:Reset(win)` puts a window back at its
  default position without a reload. Window depends on nothing but the
  Foundry bootstrap. Assert a minimum version with
  `F:RequireModule("Window", 1)`.

### Changed
- **Documentation: DB's load-time dependencies are now stated.** Foundry.DB
  has always required Foundry.Lifecycle to load, and since 1.0.105 it also
  requires Foundry.Events, refusing to load without either. If you load
  Foundry's files by hand instead of through `Foundry-1.0.xml`, keep Events
  and Lifecycle ahead of DB.
- **Documentation: Menu now names the supported path for extending
  Blizzard-owned tagged menus.** Foundry.Menu wraps menus a consumer owns;
  extending one Blizzard owns (a world map filter dropdown, for example)
  goes through the raw `Menu.ModifyMenu(tag, callback)` global instead,
  which `GetNativeHandles()` already exposes. The module doc now states the
  two disciplines that path requires: register once per tag, and read live
  state from inside the callback. No API changed.

### Fixed
- **Building your database in the addon-loaded hook, as the docs direct, no
  longer fails on a cold login.** On some clients the player's name and
  realm aren't resolved yet when `ADDON_LOADED` fires on a fresh client
  session. Foundry.DB rightly refuses to build a save key from a blank or
  placeholder name, so a consumer constructing there ran the whole session
  with no database. Lifecycle now holds a consumer's addon-loaded hook (and
  its login hook, if login would otherwise fire first) until the name and
  realm are known, waiting out combat if the player is in one. Addons
  loading while another is held wait alongside it. Nothing changes where
  identity is already known at `ADDON_LOADED`, which is every case but a
  cold login and, on clients with region-wide unique names, a character the
  client reports without a surname.
- **DB: characters on clients with region-wide unique names get their own
  saved data.** On a client where a character is identified by first name plus
  surname, unique across the region, two characters sharing a first name on
  one realm used to share one per-character bucket and one profile choice. The
  character key there is now the full name, first name and surname, with no
  realm, matching the key AceDB-3.0 minor 39 uses on those clients. Data saved
  under the old key moves to the new key the first time that character's
  database is built after the update, but only when nothing is saved under the
  new key yet and no other character with the same first name has saved data
  under a full-name or first-name-only key; otherwise it stays where it is.
  Because the old key was shared, the first of two same-first-name characters
  on a realm to log in with a surname after the update takes whatever was
  saved there. A character the client reports without a surname has its
  addon-loaded hook held until about a second after entering the world or
  after the addon loads, whichever is later; if no surname has arrived by
  then, that session keys the character by first name alone, and data under
  its old key is not moved.
  Nothing changes on any other client.
- **DB: a non-English client's placeholder name is refused like the English
  one.** DB already refused the literal "Unknown" a not-yet-resolved player
  name reports; on a non-English client the placeholder is localized and
  slipped through, writing into a junk per-character bucket. It is now
  refused too.
- **DB's load-time error now names the load-order cause, not just an older
  standalone.** If Foundry.Lifecycle or Foundry.Events is missing when DB
  loads, the developer-facing error used to blame an older standalone
  Foundry addon every time. That's only one of two real causes; the other
  is Foundry's files loading in the wrong order (Lifecycle and Events both
  need to load before DB). The message now names both, reports which
  Foundry core is actually serving the session, and points at the fix for
  each case.

Lifecycle moves to API_VERSION 4 with this release, reflecting the
addon-loaded identity hold and the full-name character identity above;
assert it with `F:RequireModule("Lifecycle", 4)` if your code depends on
either.

## [1.0.105] - 2026-09-01

### Added
- **Lifecycle: a new `OnUnloading` hook runs before SavedVariables are
  written.** It fires on the client's pre-unload signal, so a consumer can act
  before its data is saved, and the handler is told whether the client is
  closing or the session is only unloading. Handlers run in the order they
  were registered. This hook is available only where the client's pre-unload
  event exists; it makes no promise about firing before or after the existing
  logout hook.
- **Commands: a built-in guard can refuse commands during an addon
  restriction.** `Commands.Guards.NotRestricted` checks the client's own
  addon-restriction state and blocks the command while a restriction is
  active, with a clear message to the player. On older clients without that
  check, it falls back to a plain combat-lockdown check. A consumer opts into
  an additional chat notice, printed just before a restriction activates, by
  passing `restrictionNotice` when creating the controller; without it, the
  guard adds no extra frame and no unsolicited chat output. The notice is
  independent of the guard: a controller that opts in without using
  `NotRestricted` still prints it.
- **DB: a new callback reports when SavedVariables could not be saved.** A
  store can register a handler with `OnSavedVariablesTooLarge` and be told
  when the client refuses to save its owning addon's SavedVariables for being
  too large. Previously this condition was silent to the addon. The report
  arrives at the end of the session, after the client has already declined
  that save, so a handler can record or warn but cannot rescue it. This
  callback is built on Events, so DB now refuses to load without Foundry.Events
  already present, where before it would have loaded regardless.
- **Bootstrap: `Foundry_1_0.SOURCE` reports which addon's copy of the library
  is serving.** It holds the addon folder name that supplied the currently
  active copy, useful for diagnosing which of several embedded copies won.

### Changed
- **Events: event names are checked before registration.** `Register`,
  `RegisterUnit`, `RegisterOnce`, and `RegisterBucket` now validate an event
  name against the client's own event list before attempting to register it,
  on clients that expose that check. An invalid name is refused immediately
  with a clear message, and the registration does not happen, instead of
  surfacing only through the client's own registration throw.
- **Bootstrap: a suppressed development copy is now reported, not silent.**
  When a released copy of the library loads first and an enabled development
  copy would otherwise have served, the library now prints a clear message
  through the serving copy, naming which copy is serving and stating that the
  development copy loaded nothing. This only matters to a developer running a
  development build alongside a release install; a normal player install is
  unaffected.
- A couple of internal code comments were reworded and the packaging ignore
  list was tidied. No behavior change.

Lifecycle, Commands, and DB each move to API_VERSION 2 with this release,
reflecting the additions above. Events was already at 2. The library-level
API_VERSION is unchanged; gate on the module numbers.

## [1.0.104] - 2026-08-14

### Changed
- **Updated for patch 12.1.** Foundry is now flagged compatible with the 12.1
  retail client, so it no longer shows as out of date. Everything in the game's
  toolkit Foundry builds on was re-checked after the patch went live and is
  unchanged, so no code changes were needed.

## [1.0.103] - 2026-08-01

This release fixes a run of quiet problems. One of them could delete settings your
addon had already saved. Another slowly made every tooltip in the game a little
more expensive to draw, for everyone, not just for the addon that caused it.
Neither announces itself, so it is worth updating even if nothing here sounds
familiar.

### Fixed
- **DB: a re-created store can no longer delete saved data at logout.** Calling
  `:New` again on the same SavedVariables table with a changed defaults table
  left the old store registered alongside the new one. At logout the stale store
  still ran its own default-stripping pass and deleted any stored value that
  matched one of its *old* defaults, quietly destroying real user data. Only the
  newest store for a given table strips now.
- **Tooltip: create and destroy cycles no longer slow down every tooltip render.**
  Every `:New` used to install a fresh tooltip post-call that the game never
  removes, so ordinary create and destroy cycles permanently added work to every
  tooltip render for the entire client, not just for the addon that did it. This
  came from documented, correct use of the module, not from misuse. Foundry now
  registers exactly one post-call per tooltip type and routes internally.
- **Commands: destroying a controller twice no longer kills a replacement's
  slash command.** A stale controller's second `:Destroy()` cleared the slash
  handler for a name a fresh `:New` had legitimately reclaimed. The replacement's
  globals survived, so the game still accepted the command and simply did nothing
  for the rest of the session. `:Destroy()` is properly idempotent now, and
  teardown can no longer reach a successor's registration.
- **Events: a rejected event registration no longer leaves a dead subscription.**
  The handler was recorded before the game's own registration call. When that
  call refuses an event name, which Midnight does for events that were removed or
  renamed, the error escaped with the handler already stored: `IsRegistered`
  reported true for a subscription that would never fire, and a corrected retry
  was refused as a duplicate. Registration is now all-or-nothing.
- **Events: `RegisterBucket` rolls back cleanly when one member event fails.**
  A refusal partway through the list used to leave the earlier events live and
  pointed at a handler the caller never received a handle for, so nothing could
  cancel it and a pending flush could still fire. A failed bucket now unwinds
  completely.
- **Settings: re-creating a panel after `:Destroy()` no longer duplicates the
  options category.** The player saw the addon listed twice in Interface Options
  for the rest of the session. The existing category is cached and re-bound
  instead of registered a second time. Note the new refusal that comes with this:
  for a name that already registered a category this session, a re-creation
  supplying a different frame, title, or parent is refused and returns nil,
  because a registered category can neither be reused for different inputs nor
  removed once the game has it.
- **Commands: a bad `help` value is caught at `Register` instead of in chat.**
  A table printed a raw pointer to the player, and a `help` function that threw
  escaped when someone typed the bare slash command. `help` is now validated as a
  string or function up front, and the function form is called defensively at
  render with a fallback line.
- **A development-build path no longer freezes defaults onto disk.** A type
  mismatch raised partway through preparing a section could leave freshly written
  defaults behind as though they were user data. This path exists only in
  development builds and never affected a packaged release.

### Changed
- **Tooltip works on more clients than it claimed, and now says so.** The module
  header and its refusal message both described it as Retail-only, but the
  underlying game system also ships on Classic Era 1.15.x and Pandaria Classic
  5.5.x. The incorrect refusal was steering those consumers back toward the
  hand-rolled global tooltip hooks this library exists to replace. To be precise
  about the boundary, since it moved: the module works on Retail 10.0.2+, Classic
  Era 1.15.x, and Pandaria Classic 5.5.x, and it is genuinely unavailable on TBC
  Classic 2.5.x, where it still refuses.
- **Events: trailing-edge buckets are cheaper under events that fire in bursts.**
  Each member event fired used to allocate, schedule, and cancel a timer. Under
  something like unit auras in a raid that meant hundreds of cycles a second to
  protect a handler running about five times a second. Buckets now track a
  deadline and re-arm a single timer per window.

## [1.0.102] - 2026-07-26

### Changed
- **Updated supported game versions.** The library now declares Classic Era
  1.15.9 and TBC Anniversary 2.5.6, so it no longer shows as out of date on
  those clients. No code changes; every module behaves exactly as in 1.0.101.

## [1.0.101] - 2026-07-08

### Fixed
- **Lifecycle: `OnLogin` now fires for controllers created after login.** If the
  session's first Lifecycle controller was created after the player had already
  logged in (a load-on-demand addon, for example), its `OnLogin` handler was
  silently never called. The dispatcher now checks login state when it is
  created, so late controllers catch up correctly.
- **DB: a schema key of just `"global"` is refused up front.** That key would
  have overwritten the whole global section with the version stamp, losing the
  session's writes and locking the save out of every future load. `DB:New` now
  refuses it loudly before anything touches disk.
- **Commands: a wrong-typed `args` value is caught at `Register`.** A table or
  boolean passed as `args` used to be accepted silently and then produce an
  error in the player's chat when help rendered. It is now validated alongside
  the other fields.
- **Menu: the supported-client list now includes TBC Classic 2.5.x everywhere.**
  The module's own notes disagreed with the documentation. Behavior is
  unchanged; Menu already worked there.

### Changed
- The full test suite now runs automatically on every change to the repository,
  including the AceDB compatibility checks.
- The lint configuration file no longer ships in packaged copies, standalone or
  embedded.

## [1.0.100] - 2026-06-30

### Fixed
- **Load errors right after login.** The packaged addon's manifest referenced developer-only test files that the release build correctly excludes, so the game reported them as missing on every login. Those files no longer ship in the manifest at all — they live in a separate, internal-only tool instead.
- **Embedded copies of Foundry were missing the Menu module.** Addons that bundle Foundry directly (rather than requiring the standalone install) now get `Foundry.Menu` along with everything else.

## [1.0.7] - 2026-06-29

### Added
- **Foundry.Tooltip** — a Retail-only bridge over `TooltipDataProcessor` for appending lines to item tooltips. One `F.Tooltip:Register(config)` sets up your handler to run after Blizzard's own tooltip population, so your lines land below the native ones rather than racing them. Registration is consumer-owned: you hold the handle and call `:Destroy()` to disable in place without a reload. An item whitelist filter lets you narrow which item tooltips receive your additions. Two line emitters — `AddLine` for a plain text line and `AddSeparator` for a visual divider — cover the common cases directly. `:GetNativeHandles()` is the escape hatch when you need to reach the raw processor objects.
- **Foundry.Menu** — a bridge over the modern `Blizzard_Menu` / `MenuUtil` system for context menus and persistent dropdown menus. One `F.Menu:New(config)` creates a named, lifecycle-tracked controller: `:CreateContextMenu(owner)` opens a context menu anchored near any frame, and `:SetupDropdown(button)` installs a persistent generator on a `DropdownButton` so the menu rebuilds fresh each time the button is clicked. Your builder function receives the raw Blizzard `rootDescription` and constructs menu content using Blizzard's own `Create*` API directly — buttons, checkboxes, radios, submenus, dividers, titles. Call `:Destroy()` when you're done; any generator already installed on a `DropdownButton` silently becomes a no-op rather than erroring. `:GetNativeHandles()` reaches `MenuUtil` and the `Menu` module directly. Works on Retail 11.0+, Classic Era 1.15.x, Pandaria Classic 5.5.x, and TBC Classic 2.5.x.

### Changed
- **Pandaria Classic (5.5.x) added to supported clients.** The TOC now declares interface version `50504`, bringing Pandaria Classic into the officially supported set alongside Retail, Classic Era, and TBC Classic.

## [1.0.6] - 2026-06-20

### Added
- **Foundry.Settings** — options panel registration for Blizzard's modern Settings API. One `F.Settings:New({title, frame})` registers your panel as a top-level category in Interface Options and returns a controller: `:Open()` to open directly to your panel, `:GetCategoryID()` for programmatic navigation, `:GetNativeHandles()` to reach the raw Blizzard category and layout objects, and `:Destroy()` to clean up and free the registration slot. Subcategories are supported via the optional `parent` config key. Duplicate registrations are refused loudly rather than silently clobbering an existing panel. Works on all current supported clients; the legacy `InterfaceOptions_AddCategory` path is retained as a forward-compatibility stub. Assert a minimum version with `F:RequireModule("Settings", 1)`.
- **`Events:RegisterBucket`** — coalesces bursts of the same event (or a set of events) into a single handler call, firing after a quiet period rather than once per event. Useful for events that arrive in rapid bursts where only the final state matters — inventory changes, bag updates, auction results. Returns a handle with `:Cancel()` to suppress a pending fire, `:IsPending()` to check queue state, and `:Destroy()` to remove the registration entirely. Leading and trailing coalescing modes are both supported.

## [1.0.5] - 2026-06-14

### Added
- **Foundry.List** — a thin bridge over Blizzard's built-in ScrollBox system, and the replacement for hand-rolled scrolling lists. One `F.List:New(config)` builds the whole composition a scrolling list needs — the list frame, its scrollbar, the view, and the data provider — wired together in the right order with the ScrollBox ordering traps handled for you. It returns a small controller: `SetData` to swap in new rows, `ForEachFrame` to update the visible rows in place (say, to repaint a selection highlight) without a rebuild, `GetNativeHandles` to reach the raw Blizzard objects when you need them, and `Destroy` to tear it down. Linear lists only, in the insecure domain (not for protected combat frames). Assert a minimum version with `F:RequireModule("List", 1)`.

### Changed
- **Embedded DB stands down instead of crashing against an outdated standalone.** If a newer DB-bearing Foundry loads while an older standalone — one predating the DB module's logout hook — has already claimed the runtime, the embedded DB no longer attaches and then fails cryptically later; it refuses up front with a clear "update the standalone Foundry" message, and leaves saved data untouched.
- **Fewer false developer warnings.** The "redundant embedded copy suppressed" developer message now appears only when the two copies are genuinely different API versions, so a normal setup where several addons ship the same Foundry version stays quiet. (Developer-only — players never saw it.)

## [1.0.4] - 2026-06-13

### Added
- **Foundry.DB** — a saved-data module, and the replacement for AceDB-3.0's `:New`. It loads your addon's SavedVariables, fills in your defaults, runs your version migrations, and hands you live `profile` / `char` / `global` tables to read and write — then strips default-equal values back out at logout so the save file stays small. Where it can't act safely it refuses loudly and changes nothing on disk, rather than starting with half-built data. Assert a minimum version with `F:RequireModule("DB", 1)`.
- **Embedded-copy guard** — Foundry can now be bundled directly inside a consumer addon (for Wago, where dependencies aren't installed automatically) instead of requiring a separate install. When a standalone copy and embedded copies are both present the standalone wins; with only embedded copies, the first one loaded wins and the rest stand down quietly — no duplicate event handlers and no risk to saved data. Addons embedding Foundry should pin v1.0.4 or newer.

## [1.0.3] - 2026-06-09

Packaging only — Foundry now uploads to Wago automatically via CI (the v1.0.2 Wago build didn't land because the repo had no uploader workflow).

## [1.0.2] - 2026-06-09

Distribution only — no library code changes.

### Changed
- Now published on Wago alongside CurseForge.
- Lists under the **Libraries** category in the in-game AddOns list.

## [1.0.0] - 2026-06-04

First public release. Foundry-1.0 ships three modules, each a thin bridge over a
native Blizzard system and usable on its own by declaring
`## Dependencies: Foundry-1.0`.

### Added
- **Foundry.Commands** — slash command registration over `SlashCmdList` / `SLASH_*`, with optional dev-only subcommands hidden from players.
- **Foundry.Events** — a per-addon controller over WoW's frame event system (`RegisterEvent`/`OnEvent`, `RegisterUnitEvent`): one handler per event, dispatch in one place, and one-call teardown.
- **Foundry.Lifecycle** — addon startup: adopts your own addon table (it never writes into it) and runs correctly-timed hooks over `ADDON_LOADED`, `PLAYER_LOGIN`, and `PLAYER_LOGOUT`.
- Multi-flavor support — Retail (12.x), Classic Era (1.15.x), and Burning Crusade Classic (2.5.x).
