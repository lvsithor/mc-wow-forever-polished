# MC - WoW Forever Polished — handoff context

Documentation for **MC - WoW Forever Polished**, written so a new session can
resume the project without the previous chat history.

**Status:** stable, version **1.0.0**, all modules working with no known issues.

**Source of truth:** `MC.lua`. If this document and the code disagree, the code
wins. Update this document after any functional change (features, fixes, hashes,
validation state and code map).

**Language:** addon code, comments, user-facing UI **and this documentation** are
in English.

**This file is not loaded by the game** (it is not listed in `MC.toc`) and is not
part of the release. The release is `MC.lua`, `MC.toc` and `MC.png`.

---

## 0. Resuming in another session

1. Take `MC.md` and `MC.lua`. To validate or ship the release, also take
   `MC.toc` and `MC.png`.
2. Suggested opening prompt:

```text
Read MC.md completely. It is the handoff context for MC - WoW Forever Polished
(v1.0.0, WoW Forever 1.60.1, Interface 16001). MC.lua is the source of truth.
Do not change files yet. First confirm: (a) the MC.lua, MC.toc and MC.png hashes
in section 2, (b) the MC.lua structure and module line ranges in section 5.
Then summarise your understanding and wait for instructions.
```

3. Permanent assumptions:
   - One Lua file, no XML, no libraries, no dependencies.
   - Version **1.0.0** by explicit request; do not bump without permission.
   - Stability first: no regressions, no per-tick UI sweeps, no unsafe hooks,
     no debug/test code or diagnostic commands in the release.
   - Code, comments, UI and documentation in English.
   - Change only what was requested; do not touch closed/validated features.
4. Integrity and syntax:
   - `sha256sum MC.lua MC.toc MC.png` (values in section 2).
   - Any Lua 5.1 parser (for example `luaparse` or `luac -p`). There is no build
     step; the game loads the file directly.
5. Environment note: the development workspace may be named `Addon`; in game the
   installation folder must be named `MC` (`Interface/AddOns/MC/`).
6. Development harnesses lived outside the workspace in `/tmp`; they are
   ephemeral and are not part of the release. The final behaviour test is the
   game itself.

---

## 1. What the addon is

A personal polish addon for **World of Warcraft Forever 1.60.1** (retail-based
client, `Interface: 16001`).

The guiding rule is **do not replace Blizzard's UI**. The addon only changes what
the client already draws: alpha, colour, font, size, anchors and the quest-title
text. It never creates gameplay frames, never rewrites the native combat layout
and never changes quest data.

Permanent requirements:

- **No taint:** only `hooksecurefunc` on protected frames/APIs. No insecure
  scripts on protected frames, Settings, Keybindings or StaticPopup.
- **No FPS drops:** no per-tick UI sweeps. Expensive refreshes are request-driven
  and coalesced.
- **Clean release:** no debug/test code and no diagnostic commands.
- **Exact restore:** any changed value is recorded and restored when the option
  is turned off — the only intentional exception is Advanced Settings, which
  restores client defaults by design.

### Identification

| Field | Value |
|---|---|
| Name | MC - WoW Forever Polished |
| Install folder | `Interface/AddOns/MC/` |
| Version | **1.0.0** |
| Target game | WoW Forever **1.60.1** |
| `.toc` Interface | **16001** |
| SavedVariables | `MCWoWForeverPolishedDB` |
| Options category | `MC - WoW Forever Polished` |
| Slash commands | `/mc`, `/mcwfp`, `/mcforever` |
| Dependencies | none; no libraries, no XML |
| Language | code, comments, UI and docs in English |

---

## 2. Files and release

| File | Bytes | Lines | Notes |
|---|---:|---:|---|
| `MC.lua` | 420,558 | 10,896 | complete addon, 340 functions, single file |
| `MC.toc` | 320 | 11 | metadata, `IconTexture`, `X-Client`/`X-Game` |
| `MC.png` | 18,253 | — | 256x256 MC logo, transparent background |
| `MC.md` | this file | — | handoff documentation; **not** part of the release |

Stable hashes:

```text
c8b0d494e3f453d7c11199db349caceea22e16902856b16afe5b3b0e668d6496  MC.lua
80ec2d18d69a91d0c0256989ffcb76b936ba17b0f0f660dbcb17958370433f9f  MC.toc
ef4ff9ea67cbf95b66391dea541ae48039e55974d4db38ca02848d3ba066f9bf  MC.png
```

- Installation: copy the `MC` folder to `Interface/AddOns/` and `/reload`.
- There is no zip release and no release script; the release is the folder
  containing `MC.lua`, `MC.toc` and `MC.png` (not `MC.md`).
- `backups/1.0.0/` is the read-only snapshot of the current 1.0.0 state. It
  contains `MC.lua`, `MC.toc`, `MC.png`, `MC.md` and `MANIFEST.txt` (hashes and
  restore steps). The folder is `dr-xr-xr-x` and the files are `r--r--r--`.
  To create a new snapshot, temporarily restore write permission on the backup
  folder. The snapshot and the workspace root currently match.

---

## 3. Features

### 3.1 Darkness and Colors

Darkens native window and tooltip borders, tints action-bar buttons with the
player's class colour and colours bag-bar numbers and action-bar keybinds with
WoW yellow. The Looking For Group window (`LFGParentFrame` and its child panels)
and Bagnator bank windows are included and darken immediately when shown.

| Option | Variable | Range / default |
|---|---|---|
| Darkness Level | `darkness` | 0-100, step 1, **35** (0 = fully dark, 100 = original) |
| Window Borders | `enabled` | checkbox, **true** |
| Tooltip Border | `tooltipsEnabled` | checkbox, **true** |
| Class Color Button | `classColorButton` | checkbox, **true** |
| WoW Yellow Bag Bar Numbers | `yellowBagNumbers` | checkbox, **true** |
| WoW Yellow Action Bar Keybinds | `yellowActionBarNumbers` | checkbox, **true** |
| Bar Number Size | `barNumberSize` | 6-30, step 0.5, **9.5** |

Behaviour:

- **Borders:** the original colour is multiplied by `darkness / 100` (35 means
  35% of the original brightness). Covers backdrop, NineSlice, named border
  textures and quest-log chrome. The base colour is captured **once** (no tint
  over tint) and restored when the module is disabled.
- **Window discovery:** known names (`WINDOW_NAMES`), `UIPanelWindows`, name
  patterns (`StaticPopupN`, `ContainerFrameN`, `StaticPopupSpecial_`) and a
  limited heuristic (TitleText/CloseButton plus NineSlice/backdrop/border, or a
  movable direct child of UIParent at least 120x80 with art).
- **Game Menu:** pre-tinted at login while hidden, so it opens dark. Reapplied on
  Show, `ToggleGameMenu`, `SetBackdropBorderColor` and
  `GameMenuFrameHeader:SetVertexColor`. The fallback covers GameMenu border and
  header textures; FontStrings are never tinted.
- **Popups:** `StaticPopup` is tracked by name/pattern, with no insecure scripts.
  The modern `GameDialog` border lives at `frame.BG.Top`
  (`UI-DiamondDialogBox-Border`) and is tinted there.
- **Addon windows** (Journalator, Spoken, Bagnator and others): discovered via
  `ADDON_LOADED`, a new-frame watcher and a safe Show hook. The chrome fallback
  tints only loose windows and GameMenu, ignoring button/close/icon/arrow
  textures and loose textures at most 56x56.
- **Bag numbers:** normalise `(12)` to `12`, tint yellow and reassert 0.1 s after
  `BAG_UPDATE_DELAYED`. Disabling restores the original text (including
  parentheses), colour and size.
- **Action-bar keybinds:** only key labels are yellow, using the shared
  `Bar Number Size`. Stack counts keep the client's text, colour and size. The
  client repaints `HotKey` through `SetVertexColor` (mouseover, in/out of range);
  the addon hooks that setter and reapplies yellow while preserving the native
  red out-of-range/unusable colour.
- **Class colour:** tints action-button art with the player's class colour
  (respecting class-colour addons) and restores the original art when disabled.
- **Coalesced slider:** at most one application per ~50 ms while dragging;
  `appliedBrightness` avoids periodic re-tinting.
- **Exclusions:** unit frames, nameplates, raid/compact/alert frames and
  keybindings are never tinted. Settings/GameMenu/StaticPopup may be tinted but
  never receive insecure script hooks.

### 3.2 Nameplates

| Option | Variable | Default |
|---|---|---|
| Enemy Plates: Combat Mode | `onlyInCombat` | checkbox, **true** |
| Friendly NPCs: Name Only | `npcOnlyName` | checkbox, **true** |
| Name Size | `npcNameSize` | 6-20, step 0.5, **11** |

The label **Enemy Plates: Combat Mode** is historical: in the code it is the
module master switch (`Nameplates:IsEnabled()` reads `onlyInCombat`). When it is
off, the Nameplates module stops. The per-unit rule below applies while it is on.

- **Per-unit rule, in and out of combat:** the full plate is visible only for the
  current target, units in combat (with the player or anyone else) and units
  related to active quests (kill/loot/interaction). Every other enemy plate keeps
  only the name (chrome at alpha 0), and that name is the one the client draws,
  subject to the game's **NPC Names** option. The old “all plates in combat”
  behaviour was removed.
- **Quest detection:** `C_QuestLog.UnitIsRelatedToActiveQuest` +
  `UnitIsQuestBoss` + the native tooltip's `QuestTitle`/`QuestObjective` lines and
  a `numRequired` value **greater than zero**. In Forever the fast API returns
  `false` for some kill/loot objectives, so the tooltip is the confirmation
  fallback. `numRequired` is `0` on normal tooltip lines and must not count.
- **The addon does not call `plate:Hide()` and does not create names.** It hides
  chrome with alpha 0 and leaves the client's name FontString untouched. Whether
  a name appears is decided by the game's **NPC Names** option, read from four
  CVars (`UnitNameNPC`, `UnitNameFriendlySpecialNPCName`, `UnitNameHostleNPC`,
  `UnitNameInteractiveNPC`) and refreshed on `CVAR_UPDATE`.
- **Friendly players** use the client's own rule (`UnitShouldDisplayName` / its
  CVars), including Friendly Player Nameplates.
- **Player pets/minions** (including the hunter pet) follow
  `nameplateShowOnlyNameForFriendlyPlayerUnits`: when **Only Show Names** is on
  they keep only the green name, in and out of combat; when it is off they are
  left to the client. This is independent of the friendly-NPC `npcOnlyName`
  option.
- **Name colour:** `UnitSelectionColor` (native reaction colour). A hook on
  `CompactUnitFrame_UpdateName` only reapplies `SetVertexColor` after the client
  to avoid a white flash. The original colour is saved and restored. **Player
  nameplates are excluded from this tint/cache:** the client applies class colour
  and may do so late; the addon never rewrites or caches a player's name colour.
- **Message font decoration:** outline **none** plus a black shadow at 1,-1,
  alpha 1; applied to name-only plates (friendly NPC, enemy and player) and to
  the name/title of friendly NPCs.
- **Friendly NPCs: Name Only:** non-player friendly NPC plates keep only the
  name, always green `(0, 1, 0)`, with the configurable `Name Size`. Below it is
  the NPC's **speciality** (second tooltip line, cached per GUID, maximum 256
  entries, no expiry because the text is static). It is drawn at 80% of Name
  Size, halfway between poor and white, centred 2 units below.
- In combat, a friendly NPC keeps the full plate only if **the NPC itself** is in
  combat; the player being in combat no longer promotes every friendly NPC.
  Dungeons/raids/arenas use protected plates and are skipped; the ticker
  reapplies outside those contexts. `Name Size` applies to all three name-only
  modes (friendly NPC, enemy and player), including the 80% speciality and
  player names. On friendly NPCs the game's **NPC Names** option still decides
  whether the name appears; on players the client rule decides.
- While enabled, the module keeps `nameplateShowEnemies` and `nameplateShowAll`
  on (the client only creates enemy plates out of combat with those CVars on),
  saves the original values on first activation and restores them exactly when
  disabled. **It never writes CVars in combat.**
- Alphas are saved **per Blizzard unit frame** (the pool is separate from plates)
  and restored when a plate becomes full again, when a frame is reused and when
  the module is disabled.
- **Dead NPCs:** the client removes the plate and draws its native grey name;
  there is no frame to style, so the addon stays neutral.
- **Nameplate distance is not adjustable:** Forever locks
  `nameplateMaxDistance` (45) and `nameplatePlayerMaxDistance` (40). Do not
  reintroduce a distance option.

### 3.3 Quests

Marks **PvP**, **Raid** and **Group/Elite** quests in the client quest window
with the game's own icons. Four independent checkboxes, all default **true**:

- **Show PvP Quest Icon**
- **Show Raid Quest Icon**
- **Show Group/Elite Quest Icon**
- **Show Breadcrumb Warning** (requires AllTheThings)

**PvP**

- Detection: `C_QuestLog.GetQuestTagInfo(questID)` with `tagID ==
  Enum.QuestTag.PvP` (41) or `tagName` “PvP”; fallback of **160 Forever DB IDs**
  (WSG/AB/AV, generated 2026-11-28); final fallback on English battleground words
  in the title (“Warsong Gulch”, “Arathi Basin”, “Vanquish the Invaders”, etc.).
- Icon: `questlog-questtypeicon-pvp` (crossed swords).

**Raid**

- Detection: `tagID == Enum.QuestTag.Raid` (62), `Raid10` (88) or `Raid25` (89);
  fallback of **304 Type Raid Forever DB IDs** (Molten Core, Blackwing Lair,
  Zul'Gurub, Ahn'Qiraj, Naxxramas, Onyxia; generated 2026-11-29).
- Icon: `questlog-questtypeicon-raid`, locked to green.

**Group/Elite**

- **Group:** `tagID == Enum.QuestTag.Group` (1).
- **Elite:** not a QuestTag; detected by `QuestTagInfo.isElite` /
  `C_QuestLog.IsEliteQuest(questID)`.
- Both use the **Heroic** atlas `questlog-questtypeicon-heroic` (white skull),
  reused because Forever 1.60.1 has no Heroic content. Fallback:
  `Interface\Icons\INV_Misc_Bone_01`.
- **Detection:** `QuestTagInfo.isElite`, `C_QuestLog.IsEliteQuest`,
  `C_QuestLog.GetSuggestedGroupSize(questID) > 0`,
  `GetQuestInfo.suggestedGroup`/`questTag`, and `GetQuestLogTitle` for accepted
  quests.
- **Complete Elite list:** **453 Type Elite IDs** from the Forever DB (all zone
  pages, generated 2026-12-05), the same complete-list pattern used by
  PvP/Raid. Quest **255 is included**. The native Group type icon is replaced by
  the skull when Group/Elite is enabled.
- Elite has priority over Group; PvP/Raid have priority over both.

**Breadcrumb warnings**

- Requires **AllTheThings**. Without ATT the option is **disabled** and there is
  no fallback.
- Runtime query: `AllTheThings.SearchForField("nextQuests", questID)`; only
  groups with `isBreadcrumb` and `questID` are kept.
- The warning appears on the **destination quest offer** when an incomplete,
  inactive and unlocked breadcrumb exists (`locked`, `collected`,
  `collectible == false` are filtered out); `offeredDuring` equal to the
  destination is ignored.
- Icons: `questlog-questtypeicon-important` on the offer and
  `questlog-questtypeicon-importantturnin` on turn-in. The warning takes priority
  over the type icon (PvP/Raid/Group/Elite).
- The ATT Camelot database currently has **218 breadcrumbs / 239 relationships /
  173 destinations**; examples: 466<-467, 413<-415, 6062<-6068/6069/6070,
  6064<-6074/6075/6076.
- If ATT is unavailable, `IsBreadcrumbAvailable` is false and
  `GetBreadcrumbWarningType` returns `nil`; the option control is disabled.

**Presentation**

- Prefixes `QuestInfoTitleHeader` with the selected 16x16 atlas through
  `CreateAtlasMarkup`, with a texture fallback.
- For **PvP/Raid**, the addon skips decoration when the native
  `QuestInfoQuestType` line already contains an icon, avoiding a duplicate.
  **Group/Elite intentionally overrides the native Group icon** with the skull.
  Breadcrumb warnings are independent and have priority.
- Hooks: `QuestInfo_ShowTitle`, `QuestInfo_Display`, `QuestInfo_ShowType`,
  `QuestInfoTitleHeader:SetText` and `QuestFrame:OnShow` (at 0 and 0.1 s).
  Toggling any option calls `QuestInfo_ShowTitle` again to add/remove the prefix.
- Only the visible title text is changed; no quest data, CVars or quest state is
  modified.
- Gossip quest lists are not marked — only the detail/reward/progress frame.

### 3.4 Advanced Settings

Client graphics settings that the normal options page does not expose. The
section appears **before Unit Frames** in both the native page and the canvas
fallback. The module is **enabled by default**; turning off its master checkbox
resets every CVar it owns to the client default, like `/console cvar_default`.

| Option | CVar | Control / values |
|---|---|---|
| Enable Advanced Settings | — | checkbox, **true** |
| Improve Image Sharpness | `ResampleAlwaysSharpen` | checkbox; on = `1`, off = client default |
| Grass and Ground Clutter Density | `groundEffectDensity` | slider 16-256, step 16, **256** |
| Extend the Draw Distance | `graphicsViewDistance` | slider 0-9, step 1, **9** |
| Adjust Small Object Visibility | `lodObjectCullSize` | checkbox; on = `8`, off = client default |
| Delay Distant Object Fading | `lodObjectFadeScale` | slider 0-200, step 10, **200** |
| Shadow Texture | `shadowTextureSize` | slider 1024-4096, step 1024, **2048** |

Behaviour:

- **Sharpness:** enables the sharpening pass even when the game is not using an
  upscaling method (`ResampleAlwaysSharpen 1`). Turning it off restores the
  client default.
- **Grass density:** `groundEffectDensity` is the engine value for grass,
  flowers, ferns and small rocks. The native Ground Clutter slider can override
  it; the addon reapplies its saved value on the next login.
- **Draw distance:** Forever exposes the modern `graphicsViewDistance` (0-9),
  which is what the graphics menu uses. `farclip` is the legacy value behind that
  slider and is rewritten by the client when quality changes, so it is **not**
  the exposed option. 9 is the documented maximum and the module default.
- **Small objects:** checkbox; on sets `lodObjectCullSize 8` (client default is
  15/16) so small distant objects stay visible. Turning it off restores the
  client default. The old 0-50 slider was removed.
- **Distant fading:** slider 0-200 (was 0-500); **200 is the maximum and the
  default**. Higher values keep distant object detail for longer before fading.
- **Shadow texture:** slider 1024-4096 (step 1024, default 2048). Disabling the
  module returns `shadowTextureSize` to the client default (normally 1024).
- **Reset:** disabling the module does **not** store original values; it performs
  the equivalent of `/console cvar_default` for every CVar in the table and also
  for `farclip` (the legacy draw-distance value). This restores the client
  defaults, not the value that existed before the addon was enabled.
- **CVars:** never write in combat; application/reset is deferred to
  `PLAYER_REGEN_ENABLED`.
- **Do not touch `graphicsGroundClutter` or quality presets.** The module writes
  only the six CVars above (plus `farclip` during reset).

### 3.5 Unit Frames

Units, in order: `Player`, `Pet`, `Target`, `Focus`, `Party`, `Target of Target`,
`Target of Focus`, `Boss`, `Arena`.

For each text type (**Name**, **Health**, **Resource**; ToT/ToF are name-only):

| Option | Field | Range |
|---|---|---|
| Size | `size` | 6-40, step 0.5; default = captured Blizzard size (fallback 12) |
| Horizontal / Left | `leftInset` | -20 to 20, step 0.5, default 0 (the Name group calls it **Horizontal** and has no Right) |
| Right | `rightInset` | -20 to 20, step 0.5, default 0 (not present in the Name group) |
| Vertical | `verticalInset` | -20 to 20, step 0.5, default 0 |
| No Text Decoration | `noShadow` | checkbox, default **false** (on = remove shadow/outline) |

Per-unit buttons: **Reset to Blizzard** (captured original size, insets 0,
decoration restored; works on ToT/ToF) and **Reset to Preset** (applies the saved
preset). **Happiness Name** (Pet only, default **true**): hides the happiness
icon and colours the pet name by state (green/yellow/red). In combat the icon is
hidden with **alpha 0** (safe on protected frames); the `Hide()` retry is deferred
to `PLAYER_REGEN_ENABLED`.

Presets (`Size · Horizontal/Left · Right · Vertical · no decoration`):

| Unit | Name | Health | Resource |
|---|---|---|---|
| Player | 10 · 0 · 0 · -3 · no | 10 · 3.5 · 4.5 · 0.5 · yes | 8 · 3.5 · 3.5 · 1 · yes |
| Target | 10 · 0 · 0 · 2 · no | 10 · 4.5 · 5.5 · 0.5 · yes | 8 · 8 · 8.5 · 0 · yes |
| Target of Target | 6.5 · 0 · 0 · 0 · no | — | — |
| Target of Focus | 6.5 · 0 · 0 · 0 · no | — | — |
| Focus | 10 · 0 · 0 · 2.5 · no | 9 · 5 · 5 · 0 · yes | 8 · 9 · 9 · 0 · yes |
| Pet | 8 · 0 · 0 · 1.5 · no | 7.5 · 2.5 · 2.5 · 0 · yes | 7 · 0 · 6 · 0.5 · yes |
| Party | 6 · 0 · 0 · -0.5 · no | 7 · 0.5 · 2 · 0 · yes | 6 · 4 · 3 · -0.5 · yes |
| Boss / Arena | = Target | = Target | = Target |

- The **6.5** belongs only to the ToT/ToF preset; Reset to Blizzard restores the
  client's original size.
- Boss/Arena exist only during the relevant content; their preset is stored and
  applied when the frame is discovered.
- **Player reset is delicate:** mana/resource text can lose anchors/alpha.
  `ResetUnit` preserves anchors and alpha, applies values and calls
  `RestoreUnitBarTexts` + `EnsureBarTexts` + `ForceBarTextRefresh` (immediate and
  next frame). **Do not replace this with a full `Refresh()`** — that was the
  regression that hid mana text.

### 3.6 Options UI

Two layers; the native page is primary and the canvas page is a fallback.

- **Native page (primary):** registered at load time with
  `SettingsRegistrar:AddRegistrant`, category
  `Settings.RegisterVerticalLayoutCategory("MC - WoW Forever Polished")` and
  `Settings.RegisterAddOnCategory`. Native vertical layout, headers
  **Darkness and Colors / Nameplates / Quests / Advanced Settings / Unit Frames**,
  expandable per-unit sections with native arrows, reset buttons with `hideText`,
  and Name/Health/Resource sub-headers. Settings receive real defaults so the
  client's “Defaults” button works; `RefreshNativeOptionsValues` synchronises the
  widgets after reset/preset.
- **Canvas fallback:** used only if the native page cannot be built (`pcall`).
  Tries `Settings.RegisterCanvasLayoutCategory`, otherwise
  `InterfaceOptions_AddCategory`. It has the same controls. The fallback must
  **never be removed**; a check about 3 s after load activates it if the native
  page registered nothing.
- **Controlled Settings internals:** the only accepted use is
  `pcall(SettingsInbound.RepairDisplay)` inside an expandable section's
  `OnExpandedChanged` (Uber UI pattern, needed for the list to re-layout).
  **Never** call `SettingsPanel:DisplayCategory` or use
  `RepairDisplay`/`DisplayCategory` in reset/sync paths; that tainted search and
  the Keybindings menu in this client.
- `/mc` opens the native category; in the fallback it opens the legacy category.
- Advanced Settings uses the same native helpers (`AddNativeCheckbox`,
  `AddNativeSlider`); in canvas it uses checkboxes and `◀ value ▶` steppers like
  the other numeric options.

### 3.7 Slash commands

| Command | Effect |
|---|---|
| `/mc` (`options`/`config`) | open the options |
| `/mc borders <0-100>` | border darkness |
| `/mc on` / `off` / `toggle` | enable/disable window borders |
| `/mc tooltips on/off` | tooltip borders |
| `/mc classcolor on/off` | class colour on action buttons |
| `/mc yellowbags on/off` | yellow bag numbers |
| `/mc uf on/off` (`unitframes`) | Unit Frames module |
| `/mc reset` (`defaults`) | global reset (Unit Frames + Nameplates + Darkness + Advanced Settings) |

Aliases `/mcwfp` and `/mcforever`. **There are no debug/test commands** — do not
reintroduce them.

### 3.8 SavedVariables and migrations

`MCWoWForeverPolishedDB` (the name must not change without losing settings):

```lua
{
  modules = {
    windowsBorders = {
      enabled = true, tooltipsEnabled = true, classColorButton = true,
      yellowBagNumbers = true, yellowActionBarNumbers = true,
      barNumberSize = 9.5, darkness = 35,
    },
    unitFrames = {
      enabled = true,
      units = {
        -- per unit and text type (name/health/resource):
        -- size, leftInset, rightInset, verticalInset, noShadow
        pet = { happinessName = true, ... },
        -- player, target, focus, party, targetoftarget, targetoffocus,
        -- boss, arena
      },
    },
    nameplates = {
      onlyInCombat = true, npcOnlyName = true, npcNameSize = 11,
      -- original CVar values stored on first activation
    },
    questMarks = {
      enabled = true,             -- PvP
      raidEnabled = true,         -- Raid
      groupEliteEnabled = true,   -- Group/Elite
      breadcrumb = true,          -- ATT breadcrumb warnings
    },
    advanced = {
      enabled = true, sharpen = true, groundDensity = 256,
      viewDistance = 9, smallObjects = true, lodFadeScale = 200,
      shadowTextureSize = 2048,
      -- no originals: disabling uses cvar_default (GetCVarDefault + SetCVar)
    },
  },
  options = { expanded = { ... } },   -- expandable section state
  migrations = { ... },               -- one-time migrations
}
```

- `MergeDefaults` fills missing fields without deleting existing values;
  `GetDb()` re-reads the client table if it is replaced (for example a slash
  command before the first event).
- **One-time migrations** (flags under `migrations`): `bagBarNumbers`,
  `barNumberSize95`, `npcNameSize9`, `npcNameSize10`, `npcNameSize11`,
  `totPresetOnly`. They convert **only the exact old value** (for example 13 to
  9.5; 9/10 to 11; 6.5 on ToT/ToF to the client size), preserving user choices.
  Legacy fields are also cleaned (`db.version`,
  `modules.windowsBorders.bagNumberSize`).
- Any default change requires a new one-time migration with the same rule: only
  the exact old value is converted.
- `modules.advanced` is a new module added without a version bump: there is no
  migration because no old value existed. `MergeDefaults` fills it in older 1.0.0
  installs and the module applies its defaults on the next login.
- Advanced does **not** store original values: disabling restores client defaults
  (`GetCVarDefault` + `SetCVar`, equivalent to `/console cvar_default`) for the
  six CVars and `farclip`. This is intentional; do not reintroduce `originals`.

---

## 4. Why the code looks like this

The code is shaped by concrete regressions, not aesthetics.

1. **Action-bar CPU spikes** — keybind discovery scanned the entire UIParent tree
   at depth 3 on every `ACTIONBAR_UPDATE_STATE` (a campfire fires it every second)
   and every 30 s. Replaced with `ACTION_BUTTON_PREFIXES` +
   `ForEachStandardActionButton`; action-bar events only reapply deferred records.
   Class-colour discovery uses the same helper. CPU dropped from 4-6% peaks to
   ~0.2-0.3 ms and memory from 80-90 MB to ~8 MB.
2. **White keybind on mouseover** — the client repaints `HotKey` through
   `SetVertexColor`; the old hook only covered `SetTextColor`. Both setters are
   hooked; native red out-of-range/LOS is detected and preserved.
3. **FPS drop when opening windows** — a full `WindowsBorders:Refresh()` was
   triggered from generic Show hooks and the watcher. Now only window-like frames
   (`HasWindowChrome`) refresh; the watcher tints only the new frame and scans its
   direct children locally. Periodic refresh is 30 s.
4. **Journalator appeared white/late** — discovery relied on known names and
   `ADDON_LOADED`. A 0.1 s watcher compares only the number of UIParent children;
   only an increase triggers a throttled local scan; the Show hook applies
   immediately.
5. **Docked Spoken panel stayed light** — it is not a top-level window. The Show
   of `WorldMapFrame`/`QuestMapFrame` scans direct children to find docked panels.
6. **NPC title jumped between plates** — the title cache was keyed by the recycled
   `nameplateN` token. It is now keyed by `UnitGUID` (fallback `UnitName`), with a
   256-entry cache cleared on `NAME_PLATE_UNIT_ADDED` and when a plate is
   released.
7. **Quest mobs lost their full plate** — `UnitIsRelatedToActiveQuest` returns
   `false` early in Forever for some kill/loot objectives. `IsQuestRelatedUnit`
   combines the fast API, `UnitIsQuestBoss`, and the `QuestTitle`/`QuestObjective`
   tooltip lines (plus `numRequired`), with a 512-entry per-GUID cache invalidated
   by quest events.
8. **Player name turned white** — the addon tinted/cached player name colours,
   but the client applies class colour later. Players are excluded from the tint
   and cache; the `CompactUnitFrame_UpdateName` hook ignores them.
9. **Player mana text disappeared after reset** — a full `Refresh()` lost anchors
   and alpha. `ResetUnit` preserves them and uses
   `RestoreUnitBarTexts` -> `EnsureBarTexts` -> `ForceBarTextRefresh` (immediate
   plus `C_Timer.After(0)`).
10. **Memory grew while panning over friendly NPCs** — the speciality tooltip was
    rebuilt for every plate reappearance. Title/quest caches are per GUID with no
    expiry, plus a limit of 8 speciality tooltips per second; the rest are
    deferred to the next ticker.
11. **“Secret number tainted by MC”** — comparisons could touch secret values.
    `IsSecret` checks `issecretvalue`/`C_SecretUtil`/`C_Secrets` and fails closed.
12. **Taint in Settings/Keybindings** — insecure script hooks on protected frames
    and Settings internals in sync paths. Only `hooksecurefunc` is used; sync uses
    control `SetValue`; `DisplayCategory`/`RepairDisplay` are kept out of reset
    paths except `RepairDisplay` inside `OnExpandedChanged`.
13. **Popup/GameDialog border stayed light** — `StaticPopup` is dynamic and the
    modern dialog border is `frame.BG.Top` (`UI-DiamondDialogBox-Border`); it is
    tinted there, with popups tracked by name/pattern.
14. **Bag numbers reverted or kept parentheses** — the client rewrites the text.
    `NormalizeBagNumberText` converts `(12)` to `12`, reasserts 0.1 s after
    `BAG_UPDATE_DELAYED`, and restores the exact original text including
    parentheses.
15. **Old defaults stuck** — previous builds saved 6.5 on ToT, 13 as Bar Number
    Size and 9/10 as Name Size. One-time migrations convert only the exact old
    value.
16. **Native Settings page missing on some clients** — API differences. Register
    at load, wrap in `pcall`, provide the canvas fallback and activate it about 3 s
    after load if nothing registered.
17. **Party health/mana disappeared after `/reload`** — the normal apply did not
    repeat the `SetAlpha`/`Show` done by preset/reset, and modern
    `PartyFrame.MemberFrameN` frames were not registered. `ApplyDirectBarText`
    calls `EnsureBarTextVisible` for customised bars; `ScanRoots`/`Refresh` and
    `GROUP_ROSTER_UPDATE` cover the modern member frames.
18. **Nearby enemy plates looked like quest objectives** — `numRequired` exists as
    `0` on normal tooltip lines. Only `numRequired > 0` counts; the
    `QuestTitle`/`QuestObjective` lines still count.
19. **All nearby plates became active when attacking a quest mob** —
    `ShouldShowPlate` returned `true` for everything while the player was in
    combat. The rule is now per unit even in combat: target, `UnitInCombat` and
    quest units; `OnCombatStart` and target changes force the rule;
    `ShowPlateAsName` sets chrome alpha 0 and leaves the name to NPC Names.
20. **Bagnator bank took seconds to darken** — the frame existed hidden and was
    not window-like during priming. `BANKFRAME_OPENED` calls
    `TrackBagnatorWindows` and `RefreshShownWindows`; `Bagnator.CallbackRegistry`
    (`BankShow`/`BankToggle`) applies next-frame and at 50 ms for remote banks;
    retries at 0.1/0.4/0.9 s and full refresh at 0.35/1.1 s.
21. **LFG took seconds to darken** — the LFG frames were missing from
    `WINDOW_NAMES` and the Show hook was only installed by the 30 s refresh. LFG
    names were added; the `LFGParentFrame` Show path applies
    `TintFallbackChrome` at depth 2 plus `ScanChildren`.
22. **Happiness icon showed in combat** — the apply and OnShow returned early in
    combat. In combat the icon is alpha 0 (safe), applied on
    `PLAYER_REGEN_DISABLED`; `Hide()` waits for `PLAYER_REGEN_ENABLED`; retries
    after combat.
23. **Friendly NPCs got bars in combat and pets ignored Only Show Names** — the
    friendly branch was gated by the player's combat state and pets were treated
    as normal NPCs. Friendly NPCs keep the full plate only if the NPC itself is in
    combat; pets/minions follow
    `nameplateShowOnlyNameForFriendlyPlayerUnits`; players remain client-managed.
24. **Quest 255 (Mercenaries) had no Elite skull** — the client did not expose
    `isElite`/tag for this old quest and the native Group icon suppressed the
    skull. A complete 453-ID Type Elite list covers it, and the Group/Elite skull
    now overrides the native Group icon.
25. **Quest 255 still had no icon after the ID list** — `QuestInfo_GetQuestID` is
    a local function in Blizzard's `QuestInfo.lua`, not a global, and
    `QuestFrame.questID` was nil. `GetQuestID()` now uses the global `GetQuestID()`
    for offers and `C_QuestLog.GetSelectedQuest()` for the quest log.

### 4.1 Performance investigation

- Measurement **before** the action-bar fix, with `C_AddOnProfiler` (addon `MC`):
  `SessionAverage` = **0.091 ms**, `RecentAverage` = **0.332 ms**,
  `LastTime` = **0**, `PeakTime` = **648 ms** (loading).
- `C_AddOnProfiler` values are milliseconds (0 = SessionAverage,
  1 = RecentAverage, 3 = LastTime, 4 = PeakTime). The panel percentage is a
  fraction of frame time, not CPU-core usage: 0.332 ms / ~7.1 ms (~141 FPS) is
  about 4.7%.
- Compare versions with `SessionAverage`; the 648 ms peak is initial loading and
  not gameplay.
- Memory rising to 80-90 MB and dropping to ~14 MB was GC releasing tooltip and
  action-bar-scan garbage, not the caches themselves. Per-GUID caches, the 8/s
  cap and removal of the scan cut most allocations.
- Final in-game state: CPU Current/Recent **~0.2-0.3 ms**, memory **~8 MB**,
  Average **~0.5%**.

---

## 5. Code map

`MC.lua` is a single Lua 5.1 file with **10,896 lines and 340 functions**, no XML
and no dependencies. Order: constants/helpers (including CVar helpers) -> core
-> `Advanced` -> `WindowsBorders` -> `UnitFrames` -> widget helpers ->
`Nameplates` -> canvas panel -> native page -> boot.

### 5.1 Blocks

| Lines | Block | Contents |
|---:|---|---|
| 1-58 | Header docblock | English summary of modules and options architecture |
| 60-498 | Base constants/helpers | `ADDON_*`, limits/defaults, `GetAddonVersion`, `Print`, `AddEvent`, `SafeGetRegions`, `IsFrameVisible`, `IsRestrictedFrame`, `IsProtectedFrame`, `FrameNameMatches`, `MergeDefaults`, `GetPlayerClassColor`, `IsCombatLockdownActive`, `IsSecretValue`, `SetTextColorIfDifferent`, `SetFontIfDifferent`, `PruneFontStringList`, `ForEachStandardActionButton`, `GetCVarValue`, `SetCVarValue`, `ResetCVarToDefault`, `IsSecret`, `PlayerInCombat` |
| 500-572 | SavedVariables | `DEFAULTS`, `GetDb`, `GetModuleSettings` |
| 574-577 | Core | `MC = CreateFrame("Frame")` |
| 580-862 | `Advanced` | `ADVANCED_FIELDS`, `ApplyValue`/`Apply`/`ResetToDefaults`/`FlushPending`, setters, `ResetDefaults`, `ApplyOnLogin` |
| 864-3785 | `WindowsBorders` | Window names/patterns, `ACTION_BUTTON_PREFIXES`; texture/backdrop/NineSlice/named border/quest-log tint; hooks; `Apply`/`Restore`; GameMenu; tooltips; discovery/watcher; global hooks; bag numbers; keybinds; class colour; Bagnator bank |
| 3787-5680 | `UnitFrames` | `UNIT_FRAME_PRESETS`, unit classification/`DeriveUnitKey`, module table, text register/apply/restore, presets, resets, discovery, happiness |
| 5682-6051 | Canvas widget helpers | `AddTooltip`, `CreateCheckBox`, `CreateFrameSafe`, `CreateChevronButton`, `CreateValueStepper`, `CreateFallbackSlider`, `CreateDarknessControl` |
| 6053-7701 | `Nameplates` | Module table; CVars; name rules; quest detection; per-GUID caches; alphas; colours; per-plate apply; hooks; 1 s ticker |
| 7703-8488 | `Quests` | `QuestMarks`; PvP/Raid/Group/Elite detection; ID lists; ATT breadcrumbs; title prefix; four toggles |
| 8490-9669 | Canvas panel | `MC:CreateOptionsPanel` (660x600, native scroll, controls, Quests and Advanced Settings sections), `RegisterModernCategory`, `RegisterLegacyCategory`, `RegisterOptionsPanel`, `OpenOptions`, `ShowStandalonePanel` |
| 9671-9756 | Sync | `RefreshNativeOptionsValues`, `SyncOptionsPanel` |
| 9758-10154 | Lifecycle/events | `Initialize`, `OnLogin`, `HandleEvent` (29 events), `OnEvent` (`pcall`, maximum 5 errors) |
| 10156-10257 | Slash | `ShowHelp`, `HandleSlashCommand`, aliases |
| 10259-10810 | Native page | `NativeSearchActive`, `NativeTrack`, `NativeRepairDisplay`, `AddNativeExpandableSection`, `AddNativeCheckbox`, `AddNativeSlider`, `AddNativeResetButtons`, `AddNativeUnitTextRows`, `AddNativeUnitSection`, `MC:CreateNativeOptionsPage` (Quests and Advanced Settings before Unit Frames) |
| 10812-10857 | Fallback/registration | `BuildCanvasOptionsPanel`; `SettingsRegistrar:AddRegistrant` at load |
| 10859-10896 | Boot | `SetScript("OnEvent")` and `AddEvent` for the 29 events |

### 5.2 Key functions by module

- **`Advanced`:** `Get`, `ApplyValue`, `Apply`, `ResetToDefaults`, `FlushPending`,
  `SetEnabled`, `SetSharpen`, `SetGroundDensity`, `SetViewDistance`,
  `SetSmallObjects`, `SetLodFadeScale`, `SetShadowTexture`, `ResetDefaults`,
  `ApplyOnLogin`.
- **`WindowsBorders`:** `TintTexture`, `TintBackdropBorder`,
  `TintNineSliceBorder`, `TintNamedBorderRegions`, `TintQuestLogChrome`,
  `InstallHooks`, `ApplyToFrame`, `TintFallbackChrome`, `Apply`, `RequestRefresh`,
  `RestoreObjectChrome`, `RestoreFrames`, `RestoreWindows`, `RestoreTooltips`,
  `ApplyGameMenu`, `TrackFrame`, `Refresh`, `RefreshShownWindows`,
  `TrackBagnatorWindows`, `TintBorderTree`, `TintBankWindow`,
  `InstallBaganatorHooks`, `StartNewFrameWatcher`, `StartPeriodicRefresh`,
  `InstallGlobalHooks`, `NormalizeBagNumberText`, `ApplyBagNumbers`,
  `RefreshBagNumbers`, `AddKeybindRecord`, `ApplyActionBarNumbersDeferred`,
  `RefreshActionBarNumbers`, `ApplyActionButton`, `RefreshActionButtons`,
  `ResetDefaults`.
- **`UnitFrames`:** `DeriveUnitKey`, `ClassifyUnitFrameText`, `AddTextRecord`,
  `ApplyRecord`, `RestoreRecord`, `EnsureBarTexts`, `RestoreUnitBarTexts`,
  `ForceBarTextRefresh`, `ApplyUnitPreset`, `ResetUnit`, `ResetAll`, `ScanRoots`,
  `DiscoverTexts`, `ProbeTexts`, `ApplyFallbackTexts`, `RegisterBarTexts`,
  `Refresh`, `RefreshDynamic`, `ApplyPetHappinessName`,
  `ResolvePetNameFontString`.
- **`Nameplates`:** `StoreOriginalCVar`, `RestoreOriginalCVar`,
  `EnsureShowAllCVar`, `ShouldShowPlate`, `ApplyPlate`, `ShowPlateAsName`,
  `ShowPlateAsFriendlyNpcName`, `ApplyPlateAlphas`, `SavePlateAlphas`,
  `ApplyPlateNameColor`, `UnitUsesPlayerNameColor`, `GetUnitTitleText`,
  `GetUnitIdentity`, `TakeTitleBuildBudget`, `GetCachedUnitTitleText`,
  `ApplyNameOnlyFont`, `ApplyFriendlyNameFont`, `ShowFriendlyTitle`,
  `UnitIsQuestRelatedFast`, `UnitHasQuestTooltipLine`, `IsQuestRelatedUnit`,
  `ShouldShowNpcNameByOption`, `ClientShouldDisplayName`, `RequestRefresh`,
  `OnPlateAdded`, `OnPlateRemoved`, `OnCombatStart`, `OnCombatEnd`,
  `RunNameplatesTicker`.
- **`QuestMarks`:** `IsPvPQuest`, `GetQuestType`, `IsEliteQuest`, `GetQuestID`,
  `GetAtlasMarkup`, `GetIconMarkup`, `NativeTypeIconShown`, `DecorateTitle`,
  `Update`, `Install`, `IsRaidEnabled`, `IsGroupEliteEnabled`,
  `IsBreadcrumbAvailable`, `IsBreadcrumbEnabled`, `SetBreadcrumbEnabled`,
  `GetBreadcrumbGroups`, `IsBreadcrumbStillAvailable`,
  `GetBreadcrumbWarningType`, `RefreshBreadcrumbAvailability`, `SetEnabled`,
  `SetRaidEnabled`, `SetGroupEliteEnabled`, `ResetDefaults`.
- **Core:** `Initialize`, `OnLogin`, `HandleEvent`, `OnEvent`, slash,
  `CreateOptionsPanel`, `CreateNativeOptionsPage`, `RegisterOptionsPanel`,
  `OpenOptions`, `RefreshNativeOptionsValues`, `SyncOptionsPanel`,
  `BuildCanvasOptionsPanel`.

### 5.3 Registered events (29)

```text
ADDON_LOADED, VARIABLES_LOADED, PLAYER_LOGIN, PLAYER_ENTERING_WORLD,
UI_SCALE_CHANGED, DISPLAY_SIZE_CHANGED, BAG_UPDATE_DELAYED,
UNIT_HAPPINESS, PET_BAR_UPDATE, UNIT_PET,
PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, BANKFRAME_OPENED,
NAME_PLATE_UNIT_ADDED, NAME_PLATE_UNIT_REMOVED,
CVAR_UPDATE, UNIT_FLAGS, UNIT_FACTION,
QUEST_LOG_UPDATE, QUEST_ACCEPTED, QUEST_COMPLETE, QUEST_TURNED_IN, QUEST_REMOVED,
PLAYER_TARGET_CHANGED, PLAYER_FOCUS_CHANGED, GROUP_ROSTER_UPDATE,
ACTIONBAR_UPDATE_STATE, ACTIONBAR_PAGE_CHANGED, UPDATE_BINDINGS
```

All pass through `MC:OnEvent`, which wraps `HandleEvent` in `pcall` and prints at
most 5 errors.

### 5.4 Hooks (all `hooksecurefunc`)

- Windows/tooltips: `Show` method (no insecure `OnShow`) for immediate tint.
- Border regions: `SetVertexColor`, `SetBorderColor`, `SetBorder`.
- Frames: `SetBackdropBorderColor`; GameMenu header: `SetVertexColor`.
- Globals: `ShowUIPanel`, `ToggleGameMenu`, `Settings.OpenToCategory`;
  bag toggles (`ToggleBag`, `ToggleBackpack`, `ToggleAllBags`, `OpenBackpack`,
  `OpenBag`, `ToggleBank`, `ToggleGuildBank`);
  `QuestInfo_ShowTitle` and `QuestInfoTitleHeader:SetText`.
- FontStrings: `SetText`, `SetFormattedText`, `SetTextColor`, `SetFont`,
  `SetVertexColor` (bags/keybinds), `SetPoint` (unit frames).
- Action bar: `ActionButton_Update`, `ActionButton_UpdateCount`,
  `ActionButton_UpdateUsable`, `ActionButton_UpdateCooldown`,
  `ActionButton_UpdateHotkeys`.
- Nameplates: `CompactUnitFrame_UpdateName` (only `SetVertexColor`).

### 5.5 Caches and state

| State | Owner | Key/limit | Purpose |
|---|---|---|---|
| `textureBase`, `backdropBase` | `WindowsBorders` | frame, weak (`__mode="k"`) | exact original colour |
| `appliedBrightness` | `WindowsBorders` | frame, weak | avoid periodic re-tint |
| `borderRegions`, `questLogChrome`, `looseWindowCache`, `backdropCapable` | `WindowsBorders` | weak | discovered regions |
| `bagNumberRecords`/`bagNumberList` | `WindowsBorders` | fontstring weak + pruned list | bag number records |
| `actionBarKeybindRecords`/`actionBarKeybindList` | `WindowsBorders` | same | keybind records |
| `actionButtonBase` | `WindowsBorders` | button, weak | original art for class colour restore |
| `plateRecords`, `savedAlphas`, `savedNameColors`, `nameOnlyColors`, `savedNameFonts`, `titleLabels` | `Nameplates` | unit frame, weak | per-plate state and restore |
| `titleTextCache` | `Nameplates` | **GUID**, max **256**, no expiry | NPC speciality |
| `questCache` | `Nameplates` | **GUID**, max **512**, no expiry; cleared on quest events | active quest relation |
| `nameRuleCache`, `npcCvarCache` | `Nameplates` | invalidated on `CVAR_UPDATE` (`UnitName*`) | NPC name rule and CVar snapshot |
| `frameTokenCache`, `defaultSizes` | `UnitFrames` | frame name; unit/type | name tokens and captured Blizzard size |
| `nativeControls` | Core | frame, weak | sync native controls after reset |

### 5.6 Safety patterns

- **`pcall` + feature detection** for every sensitive API (Settings, C_CVar,
  hooks, FontStrings, addon version, legacy APIs). The event handler is protected
  and capped at 5 error messages.
- **Secret values:** `IsSecret` checks `issecretvalue`/`C_SecretUtil`/`C_Secrets`
  before any potentially secret comparison; when in doubt, fail closed. This
  avoids “secret number tainted by MC”.
- **Weak tables** (`__mode="k"`) for per-frame state and explicit pruning of
  strong-reference lists (`PruneFontStringList`; `Refresh` removes dead records).
- **No scripts on protected frames:** `SetScript` only on owned frames (event
  frame, tickers, options panel and its controls); client frames only get
  `hooksecurefunc`.
- **CVars (Nameplates and Advanced):** read/write through `C_CVar` with
  `GetCVar`/`SetCVar` fallback; Nameplates saves and restores original values;
  Advanced restores client defaults. **Never write in combat** (Advanced defers
  to `PLAYER_REGEN_ENABLED`).
- **No per-tick sweeps:** the only `OnUpdate` work is the startup sweeper (one-off
  1 s and 5 s), the 0.1 s watcher (counts UIParent children), the 30 s refresher
  and the 1 s nameplate ticker (immediate return when features are off).

---

## 6. How the project is documented

- **`MC.lua` header docblock (lines 1-49):** English summary of the addon, its
  modules and options architecture. Update it when behaviour changes.
- **Section banners:** `-- ...` and sub-banners (`-- Submodule: Darkness`,
  `-- Darkness: frame discovery`, `-- Synchronisation with the options panel`,
  `-- Boot`, ...) dividing the file into the blocks in section 5.1. Keep the style
  when inserting code.
- **“Why” comments:** explain non-obvious client traps (why nameplate internals
  are not written, why Player reset does not use `Refresh`, why the action bar is
  not scanned). This prevents regressions.
- **Naming:** modules PascalCase (`WindowsBorders`, `UnitFrames`, `Nameplates`),
  internal functions `local function`, constants UPPER_SNAKE, settings keys
  camelCase, UI/comments in English.
- **`MC.md`:** durable handoff; not loaded by the game and not part of the
  release. Update after every functional change (features, fixes, hashes,
  validation state).
- **No generated docs and no debug comments:** no `-- TODO`, diagnostic prints,
  test commands or log files.

---

## 7. Rules that prevent regressions

1. **Taint:** never install insecure scripts/hooks on protected frames, Settings,
   Keybindings or StaticPopup. Only `hooksecurefunc`.
2. **Never write Blizzard internal nameplate fields** (`showOnlyName`,
   `UpdateAnchors`, `UpdateHitTestArea`, `SetShowOnlyName`); they taint the frame
   and break the next restricted-region layout.
3. **Never call `Refresh()` from Show of a non-window frame** and never add
   per-tick UI sweeps. The FPS regression came from this. `HasWindowChrome` exists
   deliberately for the watcher; do not remove it.
4. **Never tint FontStrings**; ignore button/close/icon/arrow textures and loose
   textures at most 56x56. Do not remove known Blizzard windows from loose
   discovery; that tinted quest content.
5. **Player reset:** keep `RestoreUnitBarTexts` -> `EnsureBarTexts` ->
   `ForceBarTextRefresh` (immediate + `C_Timer.After(0)`). Do not replace it with
   a full `Refresh()`; do not restore anchors without `pcall`/backup.
6. **Action bar:** action-bar events only **reapply** records
   (`ApplyActionBarNumbersDeferred`); never scan UIParent again. The
   `SetVertexColor` hook is mandatory for mouseover, and native red must be
   preserved.
7. **Closed features:** Game Menu, Unit Frames, Player reset, FPS and nameplates
   are validated. Do not change them without an explicit request.
8. **Nameplate names belong to the client:** do not create names and do not
   change “Names” settings/CVars; the four NPC Names CVars are read-only.
9. **Defaults:** any default change needs a one-time migration converting **only
   the exact old value**, preserving user choices. Version stays 1.0.0 unless
   explicitly requested.
10. **Exact restore:** save original text/colour/size/font/anchors before
    changing and restore on disable. Colour bases are captured once to avoid
    tint composition.
11. **Nameplate CVars:** save the original per activation and restore exactly;
    never write in combat. **Advanced Settings** is the requested exception:
    disabling applies `cvar_default` (`GetCVarDefault` + `SetCVar`), not a saved
    original.
12. **SavedVariables and `.toc`:** keep `MCWoWForeverPolishedDB` and Interface
    16001; changing the SV name loses settings.
13. **Native page is primary;** canvas is only fallback. Do not call Settings
    internals in reset/sync paths (only accepted exception:
    `pcall(SettingsInbound.RepairDisplay)` in an expandable section's
    `OnExpandedChanged`).
14. **Clean release:** only `MC.lua`, `MC.toc` and `MC.png`; `MC.md` stays out.
    No debug/test code or diagnostic commands.
15. **Always feature-detect + `pcall`; test `IsSecret` before comparing; keep the
    event handler protected.**
16. **Plate caches:** never key by `nameplateN`; use unit identity (GUID). Clear
    the title cache on `NAME_PLATE_UNIT_ADDED` and when a plate record is
    released, or the next NPC inherits the title.
17. **Quest mobs:** `ShouldShowPlate` decides the full plate through
    `IsQuestRelatedUnit` (API + tooltip quest lines). Do not trust only
    `C_QuestLog.UnitIsRelatedToActiveQuest`.
18. **Player name colour:** never tint or cache a player plate's name colour;
    ignore players in the hook and tint. NPCs keep the reaction-colour logic.
19. **Per-tick work budgets:** any new periodic work must be limited
    (throttle/per-second cap) and justified. The default is no work per tick when
    the feature is off.
20. **Advanced Settings:** only the six CVars in the table
    (`ResampleAlwaysSharpen`, `groundEffectDensity`, `graphicsViewDistance`,
    `lodObjectCullSize`, `lodObjectFadeScale`, `shadowTextureSize`) and `farclip`
    on reset. Disabling restores client defaults (`GetCVarDefault` + `SetCVar`,
    equivalent to `cvar_default`), never saved originals. Never write in combat.
21. **Quests:** only decorate `QuestInfoTitleHeader`; detect PvP/Raid/Group/Elite
    by tags, the 160 PvP IDs, the 304 Raid IDs, the 453 Elite IDs,
    `isElite`/`IsEliteQuest`, `GetSuggestedGroupSize`, `GetQuestInfo` and the PvP
    title fallback. Do not change quest data, CVars or quest state. Independent
    toggles: `questMarks.enabled`, `questMarks.raidEnabled`,
    `questMarks.groupEliteEnabled`. PvP uses crossed swords; Group/Elite use the
    Heroic skull. PvP/Raid skip decoration when the native type line already has
    an icon; Group/Elite override the native Group icon.
22. **Breadcrumb warnings:** AllTheThings only; no local fallback. Query
    `AllTheThings.SearchForField("nextQuests", questID)`, filter `isBreadcrumb`,
    check completed/active/locked and show Important/Important turn-in. Without
    ATT the toggle is disabled and `GetBreadcrumbWarningType` returns `nil`.

---

## 8. Known limitations

- The native Settings page is not covered by automated mock validation; use the
  game when changing it.
- Boss/Arena are only configurable when their frames exist.
- `nameplateMaxDistance`/`nameplatePlayerMaxDistance` are locked by the client;
  there is no distance option.
- Dead NPCs: the client removes the plate and draws its native grey name; it
  cannot be styled.
- Friendly plates are protected in combat and in dungeons/raids/arenas; the
  friendly style is not applied there.
- Hiding enemy plate chrome in combat depends on alpha changes on protected
  frames. The addon applies the rule at combat start, target change and plate
  Show; if the client blocks the write, chrome may reappear until combat ends.
  The name still follows NPC Names; the ticker stays idle in combat.
- Third-party windows without detectable chrome may not be caught by the
  heuristic. This is expected and preferable to tinting the wrong content.
- **Advanced Settings:** `groundEffectDensity` can be overridden by the native
  Ground Clutter slider; the addon reapplies its value on the next login.
  `graphicsViewDistance` is the only draw-distance option exposed; `farclip` is
  legacy and client-derived.
- **Quests:** the title fallback uses English battleground names; the PvP (160),
  Raid (304) and Elite (453) lists cover the current Forever DB. Group depends on
  tag 1. If the native `QuestInfoQuestType` line has an icon, PvP/Raid do not
  duplicate it; Group/Elite intentionally replace it. Breadcrumb warnings depend
  on ATT; without it the option is disabled. Only the detail title is decorated,
  not the gossip quest list.
- The addon does not make risky structural refactors for aesthetics; stability
  and absence of regressions come first.

---

## 9. Validation and performance

Current version: **1.0.0**, `MC.lua` =
`c8b0d494…668d6496` (1.0.0 base `be38955b…55154e` + **Quests** module (PvP/Raid/
Group-Elite icons + ATT breadcrumb warnings) + **Advanced Settings** (six graphics
CVars) + immediate Bagnator bank path).

**Current state:** all modules are working; no known issues. The earlier
“pending in-game validation” notes for Advanced Settings and Quest icons are
closed.

### 9.1 Validated in game

- Darkness on native windows, Game Menu and addon windows (Journalator), with no
  flash on open.
- No FPS drop; CPU and memory stable (values below).
- Unit Frames (Name/Health/Resource) and Player reset with mana text visible.
- Yellow bag numbers and exact restore on disable.
- Yellow keybinds: mouseover works; out-of-range/LOS keeps native red.
- Nameplates: combat mode, NPC names, friendly NPC name/title, player names (the
  addon no longer touches player name colour/cache).
- Quest icons for PvP/Raid/Group-Elite, including quest 255, and toggle on/off.
- Advanced Settings values and reset; Bagnator bank and LFG darken immediately.

### 9.2 Mock-covered paths

- StaticPopup/GameDialog darkness through `frame.BG.Top`.
- Speciality title jumping between NPCs (GUID cache).
- Quest mob plate fallback.
- Pet Happiness states, restore and combat alpha 0.
- Friendly nameplate rule (friendly NPC out/inside combat; pet CVar on/off;
  player).
- LFG names and fallback tint path.
- Quest detection by tags, IDs, `IsEliteQuest`, PvP title fallback, breadcrumb
  locked/completed/active/turn-in/no-ATT cases, and toggle behaviour.
- Advanced `ApplyOnLogin`, `cvar_default` reset including `farclip`, clamps/steps,
  small-object checkbox, shadow slider, combat deferral and `FlushPending`;
  native section construction and canvas refresh.

The mocks cover logic/control creation, not the final visual appearance or the
renderer effect of CVars; the game is the final test.

### 9.3 Performance

| Metric | Before the action-bar fix | Stable |
|---|---:|---:|
| CPU Current/Recent | 4-6% peaks in the panel | **~0.2-0.3 ms** |
| Average (fraction of frame time) | ~4.7% | **~0.5%** |
| Memory | rose to 80-90 MB, dropped to ~14 MB | **~8 MB** |
| SessionAverage | 0.091 ms | not recorded after; use it to compare versions |

- `C_AddOnProfiler` reports milliseconds (0 = SessionAverage, 1 = RecentAverage,
  3 = LastTime, 4 = PeakTime); the panel percentage is frame-time fraction, not
  CPU-core usage. The 648 ms `PeakTime` is initial loading.
- With both Nameplates options off, the 1 s ticker returns immediately (it does
  not try to restore CVars every second).
- Advanced Settings adds no periodic work: it writes CVars at login and when a
  control changes; no `OnUpdate` or ticker.

---

## 10. State and environment notes

- **Version:** **1.0.0** by explicit request. Quests and Advanced Settings were
  added without a bump. Do not bump without permission; if asked, update
  `ADDON_VERSION` + `MC.toc`, add a one-time migration for any new default, and
  update this document (features, hashes, validation state).
- **Release:** copy `MC.lua`, `MC.toc` and `MC.png` to `Interface/AddOns/MC/` and
  `/reload`; do not include `MC.md`.
- **Backup:** `backups/1.0.0/` currently matches the workspace root and is
  read-only. The manifest lists the current sizes and hashes.
- **Workspace:** the development workspace may be named `Addon`; the in-game
  folder must be `MC`. The rename is done locally in the copy under
  `Interface/AddOns/`.
- **`.dsh-uploads`:** platform staging for chat attachments; it is not part of the
  addon and does not enter the release. It may reappear empty after a future
  attachment and is harmless.
- **Ephemeral tools:** `/tmp` harnesses are not durable or versioned. Use a Lua
  5.1 parser for syntax; use the game for behaviour.
