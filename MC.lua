--[[--------------------------------------------------------------------------
    MC - WoW Forever Polished 1.0.0
    ---------------------------------------------------------------------------
    A lightweight polish addon for World of Warcraft Forever (client 1.60.1).

    Modules
    -------
    * Darkness and Colors
        Darkens the native Blizzard window and tooltip borders (0-100 slider,
        default 35; 0 = completely dark, 100 = the original brightness),
        tints action bar buttons with the player's class color, and colours the
        bag bar numbers and action bar keybinds with WoW's yellow.  A shared
        "Bar Number Size" slider (6-30, step 0.5) controls both groups.

    * Nameplates
        Per-unit visibility in and out of combat: only the current target,
        units in combat (with the player or anyone else) and active quest
        objectives keep their whole plate.  Every other enemy plate keeps only
        the name the client draws for the unit (NPC Names rules).  Friendly
        NPC plates can be shown name-only in green with their speciality line.
        Only alpha/colour is changed on Blizzard's frames.

    * Quests
        Marks PvP, Raid and Group/Elite quests in Blizzard's quest window
        with the game's own icons.  Detection uses the quest tag, Forever
        quest-ID whitelists (PvP and Raid), the Elite flag and a PvP title
        fallback; no quest data or client setting is changed.  Group and Elite
        reuse the Heroic white skull (no Heroic content in Forever).
        Breadcrumb warnings are read from AllTheThings at runtime; without
        ATT the option is disabled and no warning is shown.

    * Advanced Settings
        Extra client graphics settings that the default options page does not
        expose: image sharpening (ResampleAlwaysSharpen), grass and ground
        clutter density (groundEffectDensity), draw distance
        (graphicsViewDistance), small object visibility (lodObjectCullSize),
        distant object fading (lodObjectFadeScale) and shadow texture size
        (shadowTextureSize).  Disabling the section resets every owned CVar to
        the client default; CVars are never written in combat.

    * Unit Frames
        Per-unit Name/Health/Resource font size, left/right/vertical insets
        (0.5 steps) and an optional no-decoration mode, with a Blizzard reset
        and a saved preset per unit.  Target of Target and Target of Focus are
        name-only.  The Pet frame also offers "Happiness Name": the default
        happiness icon is hidden and the pet name takes the happiness colour
        (unhappy / content / happy).

    Options
    -------
    The page is registered at file-load inside Blizzard's own Settings UI, as a
    vertical layout (native scrollbar and expandable per-unit sections).  If
    that API is not available, a canvas panel registered through the classic
    options APIs is used instead, so the settings are always reachable.

    Every client API is feature-detected and guarded, and all code and
    user-facing strings are in English.
----------------------------------------------------------------------------]]

local CHUNK_ADDON_NAME = ...
local ADDON_NAME = CHUNK_ADDON_NAME
if type(ADDON_NAME) ~= "string" or ADDON_NAME == "" then
    -- Very old clients do not pass the addon name to addon file chunks.
    ADDON_NAME = "MC - WoW Forever Polished"
end

local ADDON_TITLE       = "MC - WoW Forever Polished"
local ADDON_VERSION     = "1.0.0"
local PANEL_NAME        = ADDON_TITLE
local PANEL_GLOBAL_NAME = "MCWoWForeverPolishedOptionsPanel"
local SAVED_VARIABLES   = "MCWoWForeverPolishedDB"

local DARKNESS_MIN     = 0
local DARKNESS_MAX     = 100
local DARKNESS_DEFAULT = 35
local BAR_NUMBER_SIZE_MIN = 6
local BAR_NUMBER_SIZE_MAX = 30
local BAR_NUMBER_SIZE_STEP = 0.5
local BAR_NUMBER_SIZE_DEFAULT = 9.5
local NPC_NAME_SIZE_MIN = 6
local NPC_NAME_SIZE_MAX = 20
local NPC_NAME_SIZE_STEP = 0.5
local NPC_NAME_SIZE_DEFAULT = 11

-- Advanced Settings: client graphics CVars that the default options page does
-- not expose.  The ranges follow the values the Modern (Forever) client
-- documents and accepts; the sliders clamp to them so a hand-edited saved
-- variable can never push an out-of-range value into SetCVar.
local ADVANCED_GROUND_DENSITY_MIN = 16
local ADVANCED_GROUND_DENSITY_MAX = 256
local ADVANCED_GROUND_DENSITY_STEP = 16
local ADVANCED_GROUND_DENSITY_DEFAULT = 256
local ADVANCED_VIEW_DISTANCE_MIN = 0
local ADVANCED_VIEW_DISTANCE_MAX = 9
local ADVANCED_VIEW_DISTANCE_STEP = 1
local ADVANCED_VIEW_DISTANCE_DEFAULT = 9
local ADVANCED_LOD_CULL_VALUE = 8
local ADVANCED_LOD_FADE_MIN = 0
local ADVANCED_LOD_FADE_MAX = 200
local ADVANCED_LOD_FADE_STEP = 10
local ADVANCED_LOD_FADE_DEFAULT = 200
local ADVANCED_SHADOW_TEXTURE_MIN = 1024
local ADVANCED_SHADOW_TEXTURE_MAX = 4096
local ADVANCED_SHADOW_TEXTURE_STEP = 1024
local ADVANCED_SHADOW_TEXTURE_DEFAULT = 2048

---------------------------------------------------------------------------
-- Version metadata (C_AddOns is the modern API, GetAddOnMetadata the classic
-- one; both are feature-detected so old and new clients agree on a version).
---------------------------------------------------------------------------
local function GetAddonVersion()
    if type(C_AddOns) == "table" and type(C_AddOns.GetAddOnMetadata) == "function" then
        local ok, version = pcall(C_AddOns.GetAddOnMetadata, ADDON_NAME, "Version")
        if ok and type(version) == "string" and version ~= "" then
            return version
        end
    end
    if type(GetAddOnMetadata) == "function" then
        local ok, version = pcall(GetAddOnMetadata, ADDON_NAME, "Version")
        if ok and type(version) == "string" and version ~= "" then
            return version
        end
    end
    return "1.0.0"
end
ADDON_VERSION = GetAddonVersion()

----------------------------------------------------------------------------
-- Small shared helpers
----------------------------------------------------------------------------

local function Print(message, ...)
    if select("#", ...) > 0 then
        local ok, formatted = pcall(string.format, message, ...)
        if ok then
            message = formatted
        end
    end
    local chatFrame = DEFAULT_CHAT_FRAME
    if chatFrame and type(chatFrame.AddMessage) == "function" then
        chatFrame:AddMessage("|cff33ff99MC|r " .. tostring(message))
    end
end

-- Registers an event but never lets an unknown event name break the addon
-- (very old clients ignore or reject some of the newer event names).
local function AddEvent(frame, event)
    if not frame or type(frame.RegisterEvent) ~= "function" then
        return false
    end
    local ok = pcall(frame.RegisterEvent, frame, event)
    return ok and true or false
end

-- The client forbids addons from reading regions of "forbidden" frames
-- (secure-environment Blizzard UI). Every region scan must be guarded, or the
-- whole event handler errors out.
local function SafeGetRegions(object)
    if not object or type(object.GetRegions) ~= "function" then
        return nil, false
    end
    local ok, regions = pcall(function()
        return { object:GetRegions() }
    end)
    if not ok then
        return nil, true
    end
    return regions, false
end

local function IsFrameVisible(object)
    if not object then
        return false
    end
    local ok, visible = pcall(function()
        if type(object.IsVisible) == "function" then
            return object:IsVisible()
        end
        if type(object.IsShown) == "function" then
            return object:IsShown()
        end
        return true
    end)
    if not ok then
        return false
    end
    return visible and true or false
end

local function IsRestrictedFrame(object)
    if not object then
        return true
    end
    local ok, forbidden = pcall(function()
        return object:IsForbidden()
    end)
    return ok and forbidden and true or false
end

-- Frames that must never be tinted at all (secure launchers/unit frames).
local NO_TINT_FRAME_NAME_PATTERNS = {
    "^KeyBinding", "^Binding",
    "^AlertFrame", "^Raid",
    "^Compact", "^Party", "^PlayerFrame", "^TargetFrame",
    "^FocusFrame", "^PetFrame", "^Boss", "^Arena", "^NamePlate",
}

-- Frames that may be tinted but must never receive insecure hooks/scripts.
local NO_HOOK_FRAME_NAME_PATTERNS = {
    "^Settings", "^InterfaceOptions", "^KeyBinding", "^Binding",
    "^GameMenu", "^StaticPopup", "^AlertFrame", "^Raid",
    "^Compact", "^Party", "^PlayerFrame", "^TargetFrame",
    "^FocusFrame", "^PetFrame", "^Boss", "^Arena", "^NamePlate",
}

local function IsProtectedFrame(frame)
    if not frame or type(frame.IsProtected) ~= "function" then
        return false
    end
    local ok, protected = pcall(frame.IsProtected, frame)
    return ok and protected == true
end

local function FrameNameMatches(frame, patterns)
    if not frame or type(frame.GetName) ~= "function" then
        return false
    end
    local ok, name = pcall(frame.GetName, frame)
    if not ok or type(name) ~= "string" then
        return false
    end
    for patternIndex = 1, #patterns do
        if string.find(name, patterns[patternIndex]) then
            return true
        end
    end
    return false
end

local function IsTrackedWindowExcluded(frame)
    if not frame or IsRestrictedFrame(frame) then
        return true
    end
    return FrameNameMatches(frame, NO_TINT_FRAME_NAME_PATTERNS)
end

local function IsNoHookFrame(frame)
    if not frame or IsProtectedFrame(frame) then
        return true
    end
    return FrameNameMatches(frame, NO_HOOK_FRAME_NAME_PATTERNS)
end

-- Merges missing defaults into a (possibly partial) saved variables table.
local function MergeDefaults(source, target)
    for key, value in pairs(source) do
        if type(value) == "table" then
            if type(target[key]) ~= "table" then
                target[key] = {}
            end
            MergeDefaults(value, target[key])
        elseif target[key] == nil then
            target[key] = value
        end
    end
    return target
end

-- Returns the player's class color (custom class color addons are respected).
local function GetPlayerClassColor()
    local classToken = select(2, UnitClass("player"))
    if type(CUSTOM_CLASS_COLORS) == "table" and CUSTOM_CLASS_COLORS[classToken] then
        local color = CUSTOM_CLASS_COLORS[classToken]
        if type(color) == "table" and type(color.r) == "number"
            and type(color.g) == "number" and type(color.b) == "number" then
            return color.r, color.g, color.b
        end
    end
    if type(C_ClassColor) == "table" and type(C_ClassColor.GetClassColor) == "function" then
        local ok, color = pcall(C_ClassColor.GetClassColor, classToken)
        if ok and color then
            if type(color.GetRGB) == "function" then
                local r, g, b = color:GetRGB()
                return r, g, b
            end
            if type(color.r) == "number" then
                return color.r, color.g, color.b
            end
        end
    end
    if type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[classToken] then
        local color = RAID_CLASS_COLORS[classToken]
        return color.r, color.g, color.b
    end
    return 1, 1, 1
end

local YELLOW_COLOR = { 1.0, 0.82, 0.0 }

-- FontString:GetText can return a "secret value" on protected unit info;
-- string operations would then raise.  Probed: older clients lack the API.
local function IsCombatLockdownActive()
    return type(InCombatLockdown) == "function" and InCombatLockdown()
end

local function IsSecretValue(value)
    if type(value) ~= "string" then
        return false
    end
    local probe = type(issecretvalue) == "function" and issecretvalue
        or (type(C_SecretUtil) == "table" and C_SecretUtil.IsSecretValue)
        or (type(C_Secrets) == "table" and C_Secrets.IsSecretValue)
    if type(probe) ~= "function" then
        return false
    end
    local ok, secret = pcall(probe, value)
    if not ok then
        -- The client refused the probe: treat the value as secret (fail-closed).
        return true
    end
    return secret == true
end

local function ColorValueDiffers(value, wanted)
    return math.abs((tonumber(value) or 0) - (wanted or 0)) > 0.001
end

local function SetTextColorIfDifferent(fontString, red, green, blue, alpha)
    if type(fontString.GetTextColor) == "function" then
        local ok, currentRed, currentGreen, currentBlue =
            pcall(fontString.GetTextColor, fontString)
        if ok and not ColorValueDiffers(currentRed, red)
            and not ColorValueDiffers(currentGreen, green)
            and not ColorValueDiffers(currentBlue, blue) then
            return
        end
    end
    pcall(fontString.SetTextColor, fontString, red, green, blue, alpha)
end

local function SetFontIfDifferent(fontString, font, size, flags)
    if type(fontString.GetFont) == "function" then
        local ok, currentFont, currentSize, currentFlags =
            pcall(fontString.GetFont, fontString)
        if ok and currentFont == font and currentSize == size
            and (currentFlags or "") == (flags or "") then
            return
        end
    end
    pcall(fontString.SetFont, fontString, font, size, flags)
end

-- FontString lists keep strong references (the record maps are weak-keyed),
-- so destroyed texts must be dropped explicitly or they are retained forever.
local function PruneFontStringList(list, records)
    local writeIndex = 1
    for readIndex = 1, #list do
        local fontString = list[readIndex]
        local alive = false
        if fontString and type(fontString.GetParent) == "function" then
            local ok, parent = pcall(fontString.GetParent, fontString)
            alive = ok and parent ~= nil
        end
        if alive then
            list[writeIndex] = fontString
            writeIndex = writeIndex + 1
        elseif fontString then
            records[fontString] = nil
        end
    end
    for index = #list, writeIndex, -1 do
        list[index] = nil
    end
end

----------------------------------------------------------------------------
-- CVar helpers
--
-- Shared by the modules that own client settings (Nameplates and Advanced).
-- Every call is feature-detected: C_CVar is the modern namespace, the global
-- GetCVar/SetCVar pair is the classic one, and clients that expose neither
-- fail closed.  Values are written only outside combat; callers guard that.
----------------------------------------------------------------------------

local function GetCVarValue(name)
    if type(C_CVar) == "table" and type(C_CVar.GetCVar) == "function" then
        local ok, value = pcall(C_CVar.GetCVar, name)
        if ok and value ~= nil then
            return value
        end
    end
    if type(GetCVar) == "function" then
        local ok, value = pcall(GetCVar, name)
        if ok and value ~= nil then
            return value
        end
    end
    return nil
end

local function SetCVarValue(name, value)
    local target = tostring(value)

    local function Try(Setter)
        local ok = pcall(Setter, name, target)
        if not ok then
            return false
        end
        local current = GetCVarValue(name)
        if current == nil then
            return true
        end
        current = tostring(current)
        if current == target then
            return true
        end
        -- Float CVars may read back as "200.000000" after being set to "200";
        -- compare numerically before declaring the write a failure.
        local currentNumber = tonumber(current)
        local targetNumber = tonumber(target)
        if currentNumber ~= nil and targetNumber ~= nil then
            return math.abs(currentNumber - targetNumber) < 0.0001
        end
        return false
    end

    if type(C_CVar) == "table" and type(C_CVar.SetCVar) == "function" then
        if Try(C_CVar.SetCVar) then
            return true
        end
    end
    if type(SetCVar) == "function" then
        return Try(SetCVar)
    end
    return false
end

-- Equivalent to "/console cvar_default <name>" from Lua.  The console command
-- itself is not used (an addon must not depend on slash commands), but the
-- effect is the same: SetCVar(name, GetCVarDefault(name)).
local function ResetCVarToDefault(name)
    local default
    if type(C_CVar) == "table" and type(C_CVar.GetCVarDefault) == "function" then
        local ok, value = pcall(C_CVar.GetCVarDefault, name)
        if ok then
            default = value
        end
    end
    if default == nil and type(GetCVarDefault) == "function" then
        local ok, value = pcall(GetCVarDefault, name)
        if ok then
            default = value
        end
    end
    if default == nil then
        return false
    end
    return SetCVarValue(name, default)
end

local function IsSecret(value)
    local probe
    if type(issecretvalue) == "function" then
        probe = issecretvalue
    elseif type(C_SecretUtil) == "table"
        and type(C_SecretUtil.IsSecretValue) == "function" then
        probe = C_SecretUtil.IsSecretValue
    elseif type(C_Secrets) == "table"
        and type(C_Secrets.IsSecretValue) == "function" then
        probe = C_Secrets.IsSecretValue
    end
    if not probe then
        return false
    end
    local ok, secret = pcall(probe, value)
    if not ok then
        -- The client refused the probe: treat the value as secret (fail-closed).
        return true
    end
    return secret == true
end

local function PlayerInCombat()
    if type(InCombatLockdown) == "function" then
        local ok, locked = pcall(InCombatLockdown)
        if ok and locked then
            return true
        end
    end
    if type(UnitAffectingCombat) == "function" then
        local ok, inCombat = pcall(UnitAffectingCombat, "player")
        if ok and type(inCombat) == "boolean" and not IsSecret(inCombat) then
            return inCombat
        end
    end
    return false
end

----------------------------------------------------------------------------
-- Saved variables
----------------------------------------------------------------------------

local DEFAULTS = {
    modules = {
        windowsBorders = {
            enabled  = true,
            tooltipsEnabled = true,
            classColorButton = true,
            yellowBagNumbers = true,
            barNumberSize = BAR_NUMBER_SIZE_DEFAULT,
            yellowActionBarNumbers = true,
            darkness = DARKNESS_DEFAULT,
        },
        unitFrames = {
            enabled = true,
            units = {
                pet = { happinessName = true },
            },
        },
        nameplates = {
            onlyInCombat = true,
            npcOnlyName = true,
            npcNameSize = NPC_NAME_SIZE_DEFAULT,
        },
        questMarks = {
            enabled = true,
            raidEnabled = true,
            groupEliteEnabled = true,
            breadcrumb = true,
        },
        advanced = {
            enabled = true,
            sharpen = true,
            groundDensity = ADVANCED_GROUND_DENSITY_DEFAULT,
            viewDistance = ADVANCED_VIEW_DISTANCE_DEFAULT,
            smallObjects = true,
            lodFadeScale = ADVANCED_LOD_FADE_DEFAULT,
            shadowTextureSize = ADVANCED_SHADOW_TEXTURE_DEFAULT,
        },
    },
}

local db

local function GetDb()
    local savedVariables = _G[SAVED_VARIABLES]
    -- The client fills the saved variables table right before ADDON_LOADED;
    -- re-read it when it changes (for example if a slash command is used
    -- before the first game event fires).
    if type(db) ~= "table" or (type(savedVariables) == "table" and savedVariables ~= db) then
        if type(savedVariables) ~= "table" then
            savedVariables = {}
            _G[SAVED_VARIABLES] = savedVariables
        end
        db = MergeDefaults(DEFAULTS, savedVariables)
    end
    return db
end

local function GetModuleSettings(moduleKey)
    local database = GetDb()
    if type(database.modules) ~= "table" then
        database.modules = {}
    end
    local settings = database.modules[moduleKey]
    if type(settings) ~= "table" then
        settings = {}
        database.modules[moduleKey] = settings
    end
    return settings
end

----------------------------------------------------------------------------
-- Addon core
----------------------------------------------------------------------------

local MC = CreateFrame("Frame")

----------------------------------------------------------------------------
-- Submodule: Advanced Settings
----------------------------------------------------------------------------
-- Extra client graphics CVars that the default options page does not expose.
-- While the section is enabled the module writes the configured values; when it
-- is disabled every CVar it owns is reset to the client default, which is the
-- same effect as "/console cvar_default <name>".  SetCVar is never called in
-- combat; the work is deferred to PLAYER_REGEN_ENABLED instead.
--
-- The draw-distance control drives "graphicsViewDistance" (0-9), the slider the
-- Forever client itself uses.  The legacy "farclip" value is not exposed: the
-- client derives it from the view-distance setting and overwrites it when the
-- graphics options change.  It is still reset to its default when the section
-- is disabled, so the pair returns to the client's own state.
----------------------------------------------------------------------------

local ADVANCED_FIELDS = {
    sharpen = {
        cvar = "ResampleAlwaysSharpen",
        kind = "boolean",
        default = true,
        onValue = "1",
    },
    groundDensity = {
        cvar = "groundEffectDensity",
        kind = "number",
        min = ADVANCED_GROUND_DENSITY_MIN,
        max = ADVANCED_GROUND_DENSITY_MAX,
        step = ADVANCED_GROUND_DENSITY_STEP,
        default = ADVANCED_GROUND_DENSITY_DEFAULT,
    },
    viewDistance = {
        cvar = "graphicsViewDistance",
        kind = "number",
        min = ADVANCED_VIEW_DISTANCE_MIN,
        max = ADVANCED_VIEW_DISTANCE_MAX,
        step = ADVANCED_VIEW_DISTANCE_STEP,
        default = ADVANCED_VIEW_DISTANCE_DEFAULT,
    },
    smallObjects = {
        cvar = "lodObjectCullSize",
        kind = "boolean",
        default = true,
        onValue = tostring(ADVANCED_LOD_CULL_VALUE),
    },
    lodFadeScale = {
        cvar = "lodObjectFadeScale",
        kind = "number",
        min = ADVANCED_LOD_FADE_MIN,
        max = ADVANCED_LOD_FADE_MAX,
        step = ADVANCED_LOD_FADE_STEP,
        default = ADVANCED_LOD_FADE_DEFAULT,
    },
    shadowTextureSize = {
        cvar = "shadowTextureSize",
        kind = "number",
        min = ADVANCED_SHADOW_TEXTURE_MIN,
        max = ADVANCED_SHADOW_TEXTURE_MAX,
        step = ADVANCED_SHADOW_TEXTURE_STEP,
        default = ADVANCED_SHADOW_TEXTURE_DEFAULT,
    },
}

local ADVANCED_FIELD_ORDER = {
    "sharpen",
    "groundDensity",
    "viewDistance",
    "smallObjects",
    "lodFadeScale",
    "shadowTextureSize",
}

local Advanced = {
    key = "advanced",
    name = "Advanced Settings",
    description = "Extra graphics settings that the default options page does " ..
                  "not expose. Disabling this section resets its CVars to the " ..
                  "client defaults (cvar_default).",
}

function Advanced:GetSettings()
    return GetModuleSettings(self.key)
end

function Advanced:IsEnabled()
    local enabled = self:GetSettings().enabled
    if type(enabled) == "boolean" then
        return enabled
    end
    return true
end

local function ClampAdvancedNumber(field, value)
    value = tonumber(value) or field.default
    if value < field.min then
        value = field.min
    elseif value > field.max then
        value = field.max
    end
    -- Snap to the same step the slider uses, so a hand-edited saved variable
    -- and the displayed label can never disagree.
    local steps = math.floor((value - field.min) / field.step + 0.5)
    value = field.min + steps * field.step
    if value > field.max then
        value = field.max
    end
    return value
end

function Advanced:Get(key)
    local field = ADVANCED_FIELDS[key]
    if not field then
        return nil
    end
    local value = self:GetSettings()[key]
    if field.kind == "boolean" then
        if type(value) == "boolean" then
            return value
        end
        return field.default
    end
    return ClampAdvancedNumber(field, value)
end

function Advanced:GetSharpen() return self:Get("sharpen") end
function Advanced:GetGroundDensity() return self:Get("groundDensity") end
function Advanced:GetViewDistance() return self:Get("viewDistance") end
function Advanced:GetSmallObjects() return self:Get("smallObjects") end
function Advanced:GetLodFadeScale() return self:Get("lodFadeScale") end
function Advanced:GetShadowTexture() return self:Get("shadowTextureSize") end

function Advanced:ApplyValue(key, value)
    local field = ADVANCED_FIELDS[key]
    if not field then
        return false
    end
    if field.kind == "boolean" then
        if not value then
            return ResetCVarToDefault(field.cvar)
        end
        return SetCVarValue(field.cvar, field.onValue)
    end
    return SetCVarValue(field.cvar, tostring(ClampAdvancedNumber(field, value)))
end

-- Writes every owned CVar from the saved settings.  Never called in combat.
function Advanced:Apply()
    if not self:IsEnabled() then
        return false
    end
    if PlayerInCombat() then
        self.pendingApply = true
        return false
    end
    self.pendingApply = nil
    local ok = true
    for index = 1, #ADVANCED_FIELD_ORDER do
        local key = ADVANCED_FIELD_ORDER[index]
        if not self:ApplyValue(key, self:Get(key)) then
            ok = false
        end
    end
    return ok
end

-- Equivalent to running "/console cvar_default" on every CVar the module
-- touches, plus farclip (the legacy backing value of the view-distance pair).
function Advanced:ResetToDefaults()
    if PlayerInCombat() then
        self.pendingReset = true
        return false
    end
    self.pendingReset = nil
    local ok = true
    if not ResetCVarToDefault("farclip") then
        ok = false
    end
    for index = 1, #ADVANCED_FIELD_ORDER do
        local field = ADVANCED_FIELDS[ADVANCED_FIELD_ORDER[index]]
        if not ResetCVarToDefault(field.cvar) then
            ok = false
        end
    end
    return ok
end

-- Called from PLAYER_REGEN_ENABLED when a write had to wait for combat.
function Advanced:FlushPending()
    if self.pendingReset then
        self:ResetToDefaults()
    elseif self.pendingApply then
        self:Apply()
    end
end

function Advanced:SetEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().enabled = enabled
    if enabled then
        self.pendingReset = nil
        self:Apply()
    else
        self.pendingApply = nil
        self:ResetToDefaults()
    end
    if not fromUI and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function Advanced:Set(key, value, fromUI)
    local field = ADVANCED_FIELDS[key]
    if not field then
        return
    end
    local settings = self:GetSettings()
    if field.kind == "boolean" then
        settings[key] = value and true or false
    else
        settings[key] = ClampAdvancedNumber(field, value)
    end

    if self:IsEnabled() then
        if PlayerInCombat() then
            self.pendingApply = true
        else
            self:ApplyValue(key, settings[key])
        end
    end
    if not fromUI and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function Advanced:SetSharpen(value, fromUI)
    self:Set("sharpen", value, fromUI)
end

function Advanced:SetGroundDensity(value, fromUI)
    self:Set("groundDensity", value, fromUI)
end

function Advanced:SetViewDistance(value, fromUI)
    self:Set("viewDistance", value, fromUI)
end

function Advanced:SetSmallObjects(value, fromUI)
    self:Set("smallObjects", value, fromUI)
end

function Advanced:SetLodFadeScale(value, fromUI)
    self:Set("lodFadeScale", value, fromUI)
end

function Advanced:SetShadowTexture(value, fromUI)
    self:Set("shadowTextureSize", value, fromUI)
end

function Advanced:ResetDefaults()
    local defaults = DEFAULTS.modules.advanced
    local settings = self:GetSettings()
    settings.enabled = defaults.enabled
    settings.sharpen = defaults.sharpen
    settings.groundDensity = defaults.groundDensity
    settings.viewDistance = defaults.viewDistance
    settings.smallObjects = defaults.smallObjects
    settings.lodFadeScale = defaults.lodFadeScale
    settings.shadowTextureSize = defaults.shadowTextureSize
    if settings.enabled then
        self:Apply()
    else
        self:ResetToDefaults()
    end
end

-- Login path: apply when enabled, reset to the client defaults when not.
function Advanced:ApplyOnLogin()
    if self:IsEnabled() then
        self:Apply()
    else
        self:ResetToDefaults()
    end
end

----------------------------------------------------------------------------
-- Submodule: Darkness
----------------------------------------------------------------------------
-- Darkens the border layer of every native Blizzard window so the default
-- frames blend into a darker, polished interface.
----------------------------------------------------------------------------

local WindowsBorders = {
    key         = "windowsBorders",
    name        = "Darkness and Colors",
    description = "Darkens the native Blizzard window and tooltip borders, tints " ..
                  "action bar buttons with the player's class color, and colours " ..
                  "the bag bar numbers and action bar keybinds with WoW's yellow.",

    trackedFrames   = {},   -- [frame] = true
    trackedTooltips = {},   -- [frame] = true
    trackedActionButtons = {}, -- [button] = true
    actionButtonBase = setmetatable({}, { __mode = "k" }),
    bagNumberRecords = setmetatable({}, { __mode = "k" }),
    bagNumberList = {},
    actionBarKeybindRecords = setmetatable({}, { __mode = "k" }),
    actionBarKeybindList = {},
    actionBarGlobalHooks = false,
    actionBarApplyPending = false,
    applyingKeybindColor = false,
    applyingBagColor = false,
    excludedFrames  = {},   -- [frame] = true

    textureBase  = setmetatable({}, { __mode = "k" }),
    backdropBase = setmetatable({}, { __mode = "k" }),

    hookedObjects = setmetatable({}, { __mode = "k" }),
    hookedFrames  = setmetatable({}, { __mode = "k" }),
    questLogChrome = setmetatable({}, { __mode = "k" }),
    borderRegions  = setmetatable({}, { __mode = "k" }),
    backdropCapable = setmetatable({}, { __mode = "k" }),
    applying      = false,
    applyPending  = false,
    globalHooksInstalled = false,

    appliedBrightness = setmetatable({}, { __mode = "k" }),
    sweepIndex   = 1,
    sweepElapsed = 0,
}

-- Native Blizzard windows worth darkening. Unknown names are simply ignored,
-- which makes the list safe across client versions.
local WINDOW_NAMES = {
    -- Menus, dialogs and popups
    "GameMenuFrame", "SettingsFrame", "SettingsPanel",
    "StaticPopup1", "StaticPopup2", "StaticPopup3", "StaticPopup4",
    "ColorPickerFrame", "OpacityFrame", "StackSplitFrame", "ReadyCheckFrame",
    "ItemTextFrame",
    -- Character, spells and professions
    "CharacterFrame", "SpellBookFrame", "PlayerSpellsFrame",
    "TalentFrame", "PlayerTalentFrame", "ClassTalentFrame", "TraitFrame",
    "ProfessionsFrame", "CraftFrame",
    "TradeSkillFrame", "ItemSocketingFrame", "InspectFrame", "DressUpFrame",
    "BarberShopFrame", "WardrobeFrame", "TransmogrifyFrame",
    -- Inventory and commerce
    "BankFrame", "BankPanel", "MerchantFrame", "AuctionFrame",
    "AuctionHouseFrame", "TradeFrame", "MailFrame",
    "OpenMailFrame", "SendMailFrame", "ContainerFrameCombinedBags",
    "TabardFrame", "GuildRegistrarFrame",
    -- Quests and world
    "QuestFrame", "QuestMapFrame", "GossipFrame", "TaxiFrame", "WorldMapFrame",
    "LootFrame", "PetStableFrame", "StableFrame", "PetitionFrame", "TrainFrame",
    -- Social and system
    "FriendsFrame", "GuildFrame", "CommunitiesFrame", "CalendarFrame",
    "PVPFrame", "PVEFrame", "LFGParentFrame", "LFGListingFrame",
    "LFGBrowseFrame", "LFGWhoListFrame", "AchievementFrame", "EncounterJournal",
    "CollectionsJournal", "AddonList", "KeyBindingFrame", "MacroFrame",
    "HelpFrame", "InterfaceOptionsFrame", "VideoOptionsFrame",
    "AudioOptionsFrame", "ChatMenu", "StoreFrame", "CatalogShopFrame",
    "TokenFrame",
    "AdventureMapFrame", "MajorFactionRenownFrame", "GreatVaultFrame",
    "ChallengesFrame", "PlayerChoiceFrame", "PopupFrame",
}

-- Frame name patterns for windows that are created on demand.
local BAGNATOR_WINDOW_PATTERNS = { "^Baganator", "^Bagnator" }

local WINDOW_NAME_PATTERNS = {
    "^StaticPopup%d+$",
    "^ContainerFrame%d+$",
    "^StaticPopupSpecial_",
    -- Bagnator/Baganator create the bank window on demand (or keep it hidden
    -- until the bank opens), so the generic loose-window scan can miss it.
    "^Baganator",
    "^Bagnator",
}

-- Standard action bar buttons, by their global names.  Looking them up
-- directly avoids walking the whole UIParent tree (the old scan ran on every
-- action-bar state change and every periodic refresh, which caused the CPU and
-- memory spikes blamed on "WoW Yellow Action Bar Keybinds").
local ACTION_BUTTON_PREFIXES = {
    { prefix = "ActionButton", count = 12 },
    { prefix = "ActionBarButton", count = 12 },
    { prefix = "MultiBarBottomLeftButton", count = 12 },
    { prefix = "MultiBarBottomRightButton", count = 12 },
    { prefix = "MultiBarRightButton", count = 12 },
    { prefix = "MultiBarLeftButton", count = 12 },
    { prefix = "OverrideActionBarButton", count = 12 },
    { prefix = "PetActionButton", count = 10 },
    { prefix = "StanceButton", count = 10 },
    { prefix = "PossessButton", count = 2 },
}
local function ForEachStandardActionButton(fn)
    if type(fn) ~= "function" then
        return
    end
    for prefixIndex = 1, #ACTION_BUTTON_PREFIXES do
        local entry = ACTION_BUTTON_PREFIXES[prefixIndex]
        for buttonIndex = 1, entry.count do
            local button = _G[entry.prefix .. buttonIndex]
            if button then
                fn(button)
            end
        end
    end
    -- Some layouts name their buttons MultiBarNButtonM.
    for barIndex = 1, 6 do
        for buttonIndex = 1, 12 do
            local button = _G["MultiBar" .. barIndex .. "Button" .. buttonIndex]
            if button then
                fn(button)
            end
        end
    end
end

-- Action bar buttons (main bar + all multi action bars) are looked up by their
-- standard global names in RefreshActionBarNumbers; no UI walk is needed.

-- Blizzard tooltip frames (addon tooltips are discovered by their frame name
-- during the scan).
local TOOLTIP_FRAME_NAMES = {
    "GameTooltip", "ItemRefTooltip",
    "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2",
    "ShoppingTooltip1", "ShoppingTooltip2",
    "WorldMapTooltip", "FriendsTooltip",
}

-- Late refreshes: catches Blizzard windows that are created lazily after
-- login (bags, dialogs, popups, ...). Seconds after PLAYER_LOGIN.
local SWEEP_TIMES = { 1, 5 }

local MAX_SCAN_DEPTH = 2

function WindowsBorders:GetSettings()
    return GetModuleSettings(self.key)
end

function WindowsBorders:IsEnabled()
    local enabled = self:GetSettings().enabled
    if type(enabled) == "boolean" then
        return enabled
    end
    -- Corrupt or hand-edited saved variables fall back to the default.
    return true
end

-- True when any part of the module still needs its events/timers to run.
function WindowsBorders:IsAnyFeatureEnabled()
    return self:IsEnabled() or self:IsTooltipsEnabled()
        or self:IsClassColorEnabled() or self:IsYellowBagNumbersEnabled()
        or self:IsYellowActionBarNumbersEnabled()
end

function WindowsBorders:GetDarkness()
    local value = tonumber(self:GetSettings().darkness)
    if not value then
        value = DARKNESS_DEFAULT
    end
    if value < DARKNESS_MIN then
        value = DARKNESS_MIN
    elseif value > DARKNESS_MAX then
        value = DARKNESS_MAX
    end
    return math.floor(value + 0.5)
end

-- 1.0 = untouched borders (slider at 100), 0.0 = completely dark (slider at 0).
function WindowsBorders:GetBrightness()
    return self:GetDarkness() / DARKNESS_MAX
end

----------------------------------------------------------------------------
-- Darkness: color helpers
----------------------------------------------------------------------------

function WindowsBorders:ReadVertexColor(texture)
    if type(texture.GetVertexColor) ~= "function" then
        return nil
    end
    local ok, red, green, blue = pcall(texture.GetVertexColor, texture)
    if ok and type(red) == "number" and type(green) == "number" and type(blue) == "number" then
        return red, green, blue
    end
    return nil
end

function WindowsBorders:TintTexture(texture, brightness)
    if not texture or type(texture.SetVertexColor) ~= "function" then
        return
    end

    -- The original colour is captured once, before the first tint. Keeping it
    -- stable means 100 always restores exactly the original borders, and
    -- repeated applies can never compound into black.
    local base = self.textureBase[texture]
    if not base then
        base = { 1, 1, 1 }
        local red, green, blue = self:ReadVertexColor(texture)
        if red then
            base[1], base[2], base[3] = red, green, blue
        end
        self.textureBase[texture] = base
    end

    texture:SetVertexColor(base[1] * brightness, base[2] * brightness, base[3] * brightness)
end

function WindowsBorders:FrameHasBackdrop(frame)
    if not frame then
        return false
    end
    local cached = self.backdropCapable[frame]
    if cached ~= nil then
        return cached
    end
    local capable = false
    local getBackdrop = frame.GetBackdrop
    if type(getBackdrop) == "function" then
        local ok, backdrop = pcall(getBackdrop, frame)
        capable = ok and backdrop ~= nil
    end
    self.backdropCapable[frame] = capable
    return capable
end

function WindowsBorders:ReadBackdropBorderColor(frame)
    if type(frame.GetBackdropBorderColor) ~= "function" then
        return nil
    end
    local ok, red, green, blue, alpha = pcall(frame.GetBackdropBorderColor, frame)
    if ok and type(red) == "number" then
        return red, green, blue, alpha
    end
    return nil
end

function WindowsBorders:TintBackdropBorder(frame, brightness)
    if not frame or type(frame.SetBackdropBorderColor) ~= "function" then
        return
    end
    if not self:FrameHasBackdrop(frame)
        and not (type(frame.GetBackdropBorderColor) == "function"
            and type(frame.SetBackdropBorderColor) == "function") then
        return
    end

    -- Same rule as TintTexture: capture the original once and never compound.
    local base = self.backdropBase[frame]
    if not base then
        base = { 1, 1, 1, 1 }
        local red, green, blue, alpha = self:ReadBackdropBorderColor(frame)
        if red then
            base[1], base[2], base[3] = red, green, blue
            if type(alpha) == "number" then
                base[4] = alpha
            end
        end
        self.backdropBase[frame] = base
    end

    frame:SetBackdropBorderColor(
        base[1] * brightness,
        base[2] * brightness,
        base[3] * brightness,
        base[4]
    )
end

-- Blizzard's NineSlice panel template is a child frame (frame.NineSlice) whose
-- border pieces are individual textures; the center piece is not a border and
-- must stay untouched.
local NINESLICE_BORDER_PARTS = {
    "Border", -- some client skins expose a single border texture instead
    "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge",
}

function WindowsBorders:TintNineSlicePieces(nineSlice, brightness)
    if not nineSlice then
        return
    end
    for partIndex = 1, #NINESLICE_BORDER_PARTS do
        local piece = nineSlice[NINESLICE_BORDER_PARTS[partIndex]]
        if piece and type(piece.SetVertexColor) == "function" then
            self:TintTexture(piece, brightness)
        end
    end
end

local function IsNineSlicePanel(object)
    if not object then
        return false
    end
    return object.TopLeftCorner ~= nil or object.TopEdge ~= nil
        or object.LeftEdge ~= nil or object.TopRightCorner ~= nil
end

function WindowsBorders:TintNineSliceBorder(frame, brightness)
    if not frame then
        return
    end
    self:TintNineSlicePieces(frame.NineSlice, brightness)

    -- Some windows keep their border in a dedicated child frame:
    --   * GameMenuFrame.Border      -> DialogBorderTemplate (a NineSlice panel)
    --   * WorldMapFrame.BorderFrame -> PortraitFrameTemplate (has .NineSlice)
    -- The child may paint its border through NineSlice, a backdrop border or
    -- named border textures; cover all three so e.g. the Game Menu gold frame
    -- is actually darkened.
    -- StaticPopup/GameDialog keeps its border in frame.BG.Top
    -- (UI-DiamondDialogBox-Border), not in NineSlice/BorderFrame.
    if frame.BG and frame.BG.Top
        and type(frame.BG.Top.SetVertexColor) == "function" then
        self:TintTexture(frame.BG.Top, brightness)
    end

    local candidates = { frame.Border, frame.BorderFrame }
    for candidateIndex = 1, #candidates do
        local candidate = candidates[candidateIndex]
        if candidate then
            if IsNineSlicePanel(candidate) then
                self:TintNineSlicePieces(candidate, brightness)
            elseif candidate.NineSlice and IsNineSlicePanel(candidate.NineSlice) then
                self:TintNineSlicePieces(candidate.NineSlice, brightness)
            end
            pcall(self.TintBackdropBorder, self, candidate, brightness)
            pcall(self.TintNamedBorderRegions, self, candidate, brightness)
        end
    end
end

local function IsBorderRegionName(regionName)
    if type(regionName) ~= "string" then
        return false
    end
    local name = string.lower(regionName)
    if string.find(name, "button", 1, true)
        or string.find(name, "close", 1, true) then
        return false
    end
    if name == "gamemenuframeheader" then
        return true
    end
    if string.find(name, "border", 1, true) then
        return true
    end
    if string.find(name, "slice", 1, true) and string.find(name, "nine", 1, true) then
        return true
    end
    return false
end

-- The modern quest log lives inside the world map (QuestMapFrame). Its border
-- is painted by atlas textures ("questlog-frame", "questlog-frame-filigree",
-- ...) that live on nested child frames, so it needs its own lookup.
local QUESTLOG_ATLAS_PATTERNS = {
    "^questlog%-frame",
}

local function MatchesQuestLogAtlas(atlasName)
    if type(atlasName) ~= "string" or atlasName == "" then
        return false
    end
    local atlas = string.lower(atlasName)
    for patternIndex = 1, #QUESTLOG_ATLAS_PATTERNS do
        if string.find(atlas, QUESTLOG_ATLAS_PATTERNS[patternIndex]) then
            return true
        end
    end
    return false
end

-- Legacy windows often draw their border as a separately named texture
-- (for example "CharacterFrameBorder" or "SomeFrameInsetBorder").
function WindowsBorders:TintNamedBorderRegions(frame, brightness)
    if not frame then
        return
    end

    -- The matching border textures are collected once per window (and rebuilt
    -- on every refresh), instead of scanning GetRegions on every apply.
    local borderRegions = self.borderRegions[frame]
    if not borderRegions then
        borderRegions = {}
        local regions = SafeGetRegions(frame)
        if regions then
            for regionIndex = 1, #regions do
                local region = regions[regionIndex]
                if region
                    and type(region.SetVertexColor) == "function"
                    and type(region.GetName) == "function"
                    and IsBorderRegionName(region:GetName()) then
                    borderRegions[#borderRegions + 1] = region
                end
            end
        end
        self.borderRegions[frame] = borderRegions
    end

    for regionIndex = 1, #borderRegions do
        self:TintTexture(borderRegions[regionIndex], brightness)
    end
end

function WindowsBorders:CollectQuestLogChrome(frame)
    local name = type(frame.GetName) == "function" and frame:GetName() or nil
    if name ~= "QuestMapFrame" and _G.QuestMapFrame ~= frame then
        return nil
    end

    local textures = {}
    local function scan(object, depth)
        if not object or depth > 4 then
            return
        end
        local regions = SafeGetRegions(object)
        if regions then
            for regionIndex = 1, #regions do
                local region = regions[regionIndex]
                if region and type(region.SetVertexColor) == "function"
                    and type(region.GetAtlas) == "function" then
                    local ok, atlasName = pcall(region.GetAtlas, region)
                    if ok and MatchesQuestLogAtlas(atlasName) then
                        textures[#textures + 1] = region
                    end
                end
            end
        end
        if depth < 4 and not IsRestrictedFrame(object) and type(object.GetChildren) == "function" then
            local ok, children = pcall(function()
                return { object:GetChildren() }
            end)
            if ok then
                for childIndex = 1, #children do
                    scan(children[childIndex], depth + 1)
                end
            end
        end
    end
    scan(frame, 1)
    return textures
end

function WindowsBorders:TintQuestLogChrome(frame, brightness)
    local textures = self.questLogChrome[frame]
    if textures == nil then
        textures = self:CollectQuestLogChrome(frame)
        if not textures then
            textures = false
        end
        self.questLogChrome[frame] = textures
    end
    if not textures then
        return
    end
    for textureIndex = 1, #textures do
        self:TintTexture(textures[textureIndex], brightness)
    end
end

----------------------------------------------------------------------------
-- Darkness: apply / restore
----------------------------------------------------------------------------

-- Keeps our tint alive when Blizzard (or a UI skin) re-colors a border after
-- we applied it: any later Set*Color call on the same border triggers a quick
-- re-apply, so slider changes are visible immediately without a /reload.
function WindowsBorders:InstallHooks(frame)
    if not frame or self.hookedFrames[frame] then
        return
    end
    if IsTrackedWindowExcluded(frame) or IsNoHookFrame(frame) then
        return
    end
    self.hookedFrames[frame] = true

    local function Reapply()
        if WindowsBorders.applying then
            return
        end
        if WindowsBorders.trackedTooltips[frame] then
            WindowsBorders:ApplyTooltipFrame(frame)
        elseif WindowsBorders.trackedFrames[frame] then
            WindowsBorders:ApplyToFrame(frame)
        end
    end

    local function HookObject(object)
        if not object or self.hookedObjects[object] then
            return
        end
        self.hookedObjects[object] = true
        if type(hooksecurefunc) ~= "function" then
            return
        end
        if type(object.SetVertexColor) == "function" then
            pcall(hooksecurefunc, object, "SetVertexColor", Reapply)
        end
        if type(object.SetBorderColor) == "function" then
            pcall(hooksecurefunc, object, "SetBorderColor", Reapply)
        end
        if type(object.SetBorder) == "function" then
            pcall(hooksecurefunc, object, "SetBorder", Reapply)
        end
        for partIndex = 1, #NINESLICE_BORDER_PARTS do
            local piece = object[NINESLICE_BORDER_PARTS[partIndex]]
            if piece and type(piece.SetVertexColor) == "function" and not self.hookedObjects[piece] then
                self.hookedObjects[piece] = true
                pcall(hooksecurefunc, piece, "SetVertexColor", Reapply)
            end
        end
    end

    local frameRegions = SafeGetRegions(frame)
    if frameRegions then
        local regions = frameRegions
        for regionIndex = 1, #regions do
            local region = regions[regionIndex]
            if region
                and type(region.GetName) == "function"
                and type(region.SetVertexColor) == "function"
                and IsBorderRegionName(region:GetName()) then
                HookObject(region)
            end
        end
    end

    HookObject(frame.NineSlice)
    local borderCandidates = { frame.Border, frame.BorderFrame }
    for candidateIndex = 1, #borderCandidates do
        local candidate = borderCandidates[candidateIndex]
        if candidate then
            if IsNineSlicePanel(candidate) then
                HookObject(candidate)
            elseif candidate.NineSlice and IsNineSlicePanel(candidate.NineSlice) then
                HookObject(candidate)
                HookObject(candidate.NineSlice)
            end
        end
    end
    if type(frame.SetBackdropBorderColor) == "function" and not self.hookedObjects[frame] then
        self.hookedObjects[frame] = true
        if type(hooksecurefunc) == "function" then
            pcall(hooksecurefunc, frame, "SetBackdropBorderColor", Reapply)
        end
    end
end

-- Core tint application, shared by window frames and tooltip frames.
function WindowsBorders:ApplyToObject(object, brightness)
    if not object or self.applying then
        return
    end
    brightness = brightness or self:GetBrightness()
    self.applying = true
    pcall(self.TintNineSliceBorder, self, object, brightness)
    pcall(self.TintBackdropBorder, self, object, brightness)
    pcall(self.TintNamedBorderRegions, self, object, brightness)
    if object == _G.GameMenuFrame or object == _G.LFGParentFrame
        or (self.looseWindows and self.looseWindows[object]) then
        pcall(self.TintFallbackChrome, self, object, brightness)
    end
    self.applying = false
end

-- Fallback chrome tint: some windows (Game Menu and loose addon windows such as
-- Spoken/Bagnator) draw their border with unnamed/dynamic textures. Tint every
-- texture in the frame and non-button children; never FontStrings.
function WindowsBorders:TintFallbackChrome(frame, brightness)
    if not frame then
        return
    end
    local selfTable = self
    local isGameMenu = frame == _G.GameMenuFrame
    local isLFG = frame == _G.LFGParentFrame
    -- Bagnator/Baganator keep the border textures on child regions, so the
    -- fallback has to descend one/two levels; other loose windows stay at
    -- depth 0 and keep their existing behaviour. LFG's panels also live in
    -- children, so it needs the same depth.
    local isBagnator = FrameNameMatches(frame, BAGNATOR_WINDOW_PATTERNS)
    local isBankFrame = frame == _G.BankFrame or frame == _G.BankPanel
    local maxDepth = (isGameMenu or isBagnator or isBankFrame or isLFG) and 2 or 0

    local skipSmall = isLFG
        or (self.looseWindows and self.looseWindows[frame])
    local function IsButtonTexture(region)
        if not region then
            return true
        end
        local regionNameLower = ""
        if type(region.GetName) == "function" then
            local nameOK, name = pcall(region.GetName, region)
            if nameOK and type(name) == "string" then
                regionNameLower = string.lower(name)
                if string.find(regionNameLower, "button", 1, true)
                    or string.find(regionNameLower, "close", 1, true)
                    or string.find(regionNameLower, "icon", 1, true)
                    or string.find(regionNameLower, "arrow", 1, true) then
                    return true
                end
            end
        end
        if type(region.GetParent) == "function" then
            local parentOK, parent = pcall(region.GetParent, region)
            if parentOK and parent and type(parent.GetObjectType) == "function"
                and parent:GetObjectType() == "Button" then
                return true
            end
        end
        if skipSmall and type(region.GetWidth) == "function"
            and type(region.GetHeight) == "function" then
            local wOK, width = pcall(region.GetWidth, region)
            local hOK, height = pcall(region.GetHeight, region)
            -- Small border pieces (named *Border*) must still be tinted; only
            -- unnamed/small item art is skipped.
            if wOK and hOK and type(width) == "number" and type(height) == "number"
                and width <= 56 and height <= 56
                and not string.find(regionNameLower, "border", 1, true) then
                return true
            end
        end
        return false
    end
    local function TintObject(object, depth)
        if not object or depth > 2 then
            return
        end
        local regions = SafeGetRegions(object)
        if regions then
            for regionIndex = 1, #regions do
                local region = regions[regionIndex]
                local isTexture = region
                    and type(region.GetObjectType) == "function"
                    and region:GetObjectType() == "Texture"
                if isTexture and type(region.SetVertexColor) == "function"
                    and not IsButtonTexture(region) then
                    pcall(selfTable.TintTexture, selfTable, region, brightness)
                end
            end
        end
        if depth >= maxDepth or type(object.GetChildren) ~= "function" then
            return
        end
        local ok, children = pcall(function()
            return { object:GetChildren() }
        end)
        if not ok then
            return
        end
        for childIndex = 1, #children do
            local child = children[childIndex]
            local childType = type(child.GetObjectType) == "function"
                and child:GetObjectType() or nil
            local childName = type(child.GetName) == "function" and child:GetName() or nil
            local lowerName = type(childName) == "string" and string.lower(childName) or ""
            local isButton = childType == "Button"
                or string.find(lowerName, "button", 1, true) ~= nil
                or string.find(lowerName, "close", 1, true) ~= nil
            if not isButton then
                TintObject(child, depth + 1)
            end
        end
    end
    TintObject(frame, 0)
end

-- Tints border-only elements on a shallow child tree: backdrops, NineSlice
-- panels and named border regions.  Used for Bagnator and bank windows that
-- put the visible border on a child frame.
function WindowsBorders:TintBorderTree(object, depth, brightness)
    if not object or depth > 2 or IsRestrictedFrame(object) then
        return
    end
    brightness = brightness or self:GetBrightness()
    pcall(self.TintBackdropBorder, self, object, brightness)
    pcall(self.TintNineSliceBorder, self, object, brightness)
    pcall(self.TintNamedBorderRegions, self, object, brightness)
    if depth >= 2 or type(object.GetChildren) ~= "function" then
        return
    end
    local ok, children = pcall(function()
        return { object:GetChildren() }
    end)
    if not ok then
        return
    end
    for childIndex = 1, #children do
        local child = children[childIndex]
        if child and type(child.GetObjectType) == "function"
            and child:GetObjectType() ~= "Button" then
            self:TintBorderTree(child, depth + 1, brightness)
        end
    end
end

function WindowsBorders:ApplyToFrame(frame, brightness, force)
    if not frame or not self:IsEnabled() then
        return
    end
    if frame == UIParent or frame == WorldFrame then
        return
    end
    if self.excludedFrames[frame] or self.applying then
        return
    end
    if IsTrackedWindowExcluded(frame) then
        self.excludedFrames[frame] = true
        self.trackedFrames[frame] = nil
        return
    end
    -- Hidden windows are skipped; a just-shown frame can still report hidden
    -- inside the Show hook, so callers pass force=true for that moment.
    if not force and not IsFrameVisible(frame) then
        return
    end
    brightness = brightness or self:GetBrightness()
    pcall(self.InstallHooks, self, frame)
    self:ApplyToObject(frame, brightness)
    pcall(self.TintQuestLogChrome, self, frame, brightness)
    self.appliedBrightness[frame] = brightness
end

function WindowsBorders:ApplyTooltipFrame(frame)
    if not frame or not self:IsTooltipsEnabled() then
        return
    end
    if IsRestrictedFrame(frame) or IsProtectedFrame(frame) or self.applying then
        return
    end
    -- Tooltips may be hidden right now; the tint stays for the next show.
    pcall(self.InstallHooks, self, frame)
    self:ApplyToObject(frame, self:GetBrightness())
end

function WindowsBorders:ApplyTooltips()
    for frame in pairs(self.trackedTooltips) do
        pcall(self.ApplyTooltipFrame, self, frame)
    end
end

function WindowsBorders:Apply()
    local windowsEnabled = self:IsEnabled()
    local tooltipsEnabled = self:IsTooltipsEnabled()
    if not windowsEnabled and not tooltipsEnabled then
        return
    end
    local brightness = self:GetBrightness()
    if windowsEnabled then
        for frame in pairs(self.trackedFrames) do
            if self.appliedBrightness[frame] ~= brightness then
                if IsFrameVisible(frame) then
                    pcall(self.ApplyToFrame, self, frame, brightness)
                    self.appliedBrightness[frame] = brightness
                end
            end
        end
    end
    if tooltipsEnabled then
        self:ApplyTooltips()
    end
end

-- Re-applies after the current UI event has finished, so any re-coloring done
-- by the client or by a UI skin while handling the event is overridden.
function WindowsBorders:ApplySoon(delay)
    if self.applyPending then
        return
    end
    self.applyPending = true
    local function finish()
        self.applyPending = false
        if WindowsBorders:IsEnabled() or WindowsBorders:IsTooltipsEnabled()
            or WindowsBorders:IsClassColorEnabled() then
            WindowsBorders:Apply()
        end
    end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        local ok = pcall(C_Timer.After, delay or 0, finish)
        if not ok then
            finish()
        end
    else
        finish()
    end
end

-- Rescans the native windows after a short delay (used after a setting
-- change, so windows opened in the meantime are covered too).
function WindowsBorders:RequestRefresh()
    if self.refreshPending then
        return
    end
    self.refreshPending = true
    local function finish()
        self.refreshPending = false
        if WindowsBorders:IsEnabled() or WindowsBorders:IsTooltipsEnabled()
            or WindowsBorders:IsClassColorEnabled() then
            WindowsBorders:Refresh()
        end
    end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        local ok = pcall(C_Timer.After, 0.1, finish)
        if not ok then
            finish()
        end
    else
        finish()
    end
end

-- Puts the chrome of a single frame back to its original colours.
function WindowsBorders:RestoreObjectChrome(object)
    if not object then
        return
    end
    local function RestoreTexture(texture)
        if not texture then
            return
        end
        local base = self.textureBase[texture]
        if base and type(texture.SetVertexColor) == "function" then
            texture:SetVertexColor(base[1], base[2], base[3])
        end
    end

    -- NineSlice pieces: either on the frame itself or on its NineSlice child,
    -- including the dedicated BorderFrame used by the world map.
    local panels = { object, object.NineSlice, object.BorderFrame,
        object.BorderFrame and object.BorderFrame.NineSlice }
    for panelIndex = 1, #panels do
        local panel = panels[panelIndex]
        if panel then
            for partIndex = 1, #NINESLICE_BORDER_PARTS do
                RestoreTexture(panel[NINESLICE_BORDER_PARTS[partIndex]])
            end
        end
    end
    local border = object.Border
    if border then
        for partIndex = 1, #NINESLICE_BORDER_PARTS do
            RestoreTexture(border[NINESLICE_BORDER_PARTS[partIndex]])
        end
    end

    -- Backdrop border.
    local backdrop = self.backdropBase[object]
    if backdrop and type(object.SetBackdropBorderColor) == "function" then
        object:SetBackdropBorderColor(backdrop[1], backdrop[2], backdrop[3], backdrop[4])
    end

    -- Named border textures.
    local regions = self.borderRegions[object]
    if regions then
        for regionIndex = 1, #regions do
            RestoreTexture(regions[regionIndex])
        end
    end

    -- Quest log atlas chrome (tinted by TintQuestLogChrome).
    local questTextures = self.questLogChrome[object]
    if questTextures then
        for textureIndex = 1, #questTextures do
            RestoreTexture(questTextures[textureIndex])
        end
    end
end

function WindowsBorders:RestoreFrames(frames)
    self.applying = true
    for frame in pairs(frames) do
        pcall(self.RestoreObjectChrome, self, frame)
    end
    self.applying = false
end

function WindowsBorders:RestoreWindows()
    self:RestoreFrames(self.trackedFrames)
end

function WindowsBorders:RestoreTooltips()
    self:RestoreFrames(self.trackedTooltips)
end

function WindowsBorders:Restore()
    self:RestoreWindows()
    self:RestoreTooltips()
    self.appliedBrightness = setmetatable({}, { __mode = "k" })
end

----------------------------------------------------------------------------
-- Darkness: frame discovery
----------------------------------------------------------------------------

function WindowsBorders:ExcludeFrame(frame)
    if frame then
        self.excludedFrames[frame] = true
    end
end

-- The Game Menu is re-skinned by other addons after its OnShow handlers; apply
-- immediately, again on the next frame, and re-assert if the border/header
-- vertex colours change afterwards.
function WindowsBorders:ApplyGameMenu()
    local menu = _G.GameMenuFrame
    if not menu then
        return
    end
    if not self.trackedFrames[menu] then
        self:TrackFrame(menu)
    end
    local now = type(GetTime) == "function" and GetTime() or nil
    if now and self.lastGameMenuApply and (now - self.lastGameMenuApply) < 0.1 then
        return
    end
    if now then
        self.lastGameMenuApply = now
    end
    self:ApplyToFrame(menu, nil, true)

    if not self.gameMenuHooksInstalled then
        self.gameMenuHooksInstalled = true
        local function Reassert()
            if WindowsBorders.applying then
                return
            end
            WindowsBorders:ApplyToFrame(menu, nil, true)
        end
        if type(hooksecurefunc) == "function" then
            pcall(hooksecurefunc, menu, "SetBackdropBorderColor", Reassert)
            local header = _G.GameMenuFrameHeader
            if header and type(header.SetVertexColor) == "function" then
                pcall(hooksecurefunc, header, "SetVertexColor", Reassert)
            end
        end
    end

    if not self.gameMenuTimerPending
        and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        self.gameMenuTimerPending = true
        pcall(C_Timer.After, 0, function()
            self.gameMenuTimerPending = false
            WindowsBorders:ApplyToFrame(menu, nil, true)
        end)
    end
end

-- Secure variant of an OnShow hook: hooksecurefunc on the frame's Show
-- method runs immediately after the frame is shown, without installing an
-- insecure script on a protected/Settings frame (no taint, no flash).
local function HookFrameShown(frame)
    if not frame or type(hooksecurefunc) ~= "function" then
        return
    end
    pcall(hooksecurefunc, frame, "Show", function()
        if frame == _G.GameMenuFrame then
            WindowsBorders:ApplyGameMenu()
            return
        end
        local function ApplyWindow()
            local isBagnator = FrameNameMatches(frame, BAGNATOR_WINDOW_PATTERNS)
            if isBagnator then
                -- Bagnator can show its bank view from memory without firing
                -- BANKFRAME_OPENED; the frame's own Show is the reliable
                -- trigger.  Mark it loose and tint child border art too.
                WindowsBorders.looseWindows = WindowsBorders.looseWindows
                    or setmetatable({}, { __mode = "k" })
                WindowsBorders.looseWindows[frame] = true
                WindowsBorders:TrackFrame(frame)
                WindowsBorders:ApplyToFrame(frame, nil, true)
                WindowsBorders:TintBorderTree(frame, 0)
                pcall(WindowsBorders.ScanChildren, WindowsBorders, frame, MAX_SCAN_DEPTH)
                return
            end
            WindowsBorders:ApplyToFrame(frame, nil, true)
            if frame == _G.LFGParentFrame then
                -- The vanilla LFG window builds its panels in children; apply
                -- the fallback chrome now instead of waiting for the 30 s scan.
                pcall(WindowsBorders.TintFallbackChrome, WindowsBorders,
                    frame, WindowsBorders:GetBrightness())
                pcall(WindowsBorders.ScanChildren, WindowsBorders, frame,
                    MAX_SCAN_DEPTH)
                return
            end
            -- Some addon panels are docked inside a native window (Spoken's
            -- Place Story beside the map): they are created as hidden children
            -- after login, so discover them when the container is shown
            -- instead of waiting for the 30 s rescan.
            if frame == _G.WorldMapFrame or frame == _G.QuestMapFrame then
                pcall(WindowsBorders.ScanChildren, WindowsBorders, frame, MAX_SCAN_DEPTH)
            end
        end
        ApplyWindow()
        if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
            pcall(C_Timer.After, 0, ApplyWindow)
        end
    end)
end

function WindowsBorders:TrackFrame(frame)
    if not frame or frame == UIParent or frame == WorldFrame then
        return
    end
    if IsTrackedWindowExcluded(frame) then
        self.excludedFrames[frame] = true
        return
    end
    if self.excludedFrames[frame] then
        return
    end
    if self.trackedFrames[frame] then
        local brightness = self:GetBrightness()
        if self.appliedBrightness[frame] ~= brightness then
            self:ApplyToFrame(frame)
        end
        return
    end

    self.trackedFrames[frame] = true
    if self:IsLooseWindow(frame) then
        self.looseWindows = self.looseWindows
            or setmetatable({}, { __mode = "k" })
        self.looseWindows[frame] = true
    end
    self:InstallHooks(frame)
    HookFrameShown(frame)

    self:ApplyToFrame(frame)
end

-- Third-party addon windows often draw a custom border texture (with
-- "Border" in the region name) or use a backdrop instead of Blizzard's
-- NineSlice, so that also marks a frame as a window.
function WindowsBorders:HasNamedBorderRegion(frame)
    if not frame or IsRestrictedFrame(frame) then
        return false
    end
    if type(frame.GetName) == "function" then
        local nameOK, frameName = pcall(frame.GetName, frame)
        if not nameOK or not frameName then
            return false
        end
    end
    local regions = SafeGetRegions(frame)
    if not regions then
        return false
    end
    for regionIndex = 1, #regions do
        local region = regions[regionIndex]
        if region
            and type(region.GetName) == "function"
            and IsBorderRegionName(region:GetName()) then
            return true
        end
    end
    return false
end

function WindowsBorders:TrackTooltipFrame(frame)
    if not frame or frame == UIParent or frame == WorldFrame then
        return
    end
    if IsRestrictedFrame(frame) or IsProtectedFrame(frame) then
        return
    end
    if self.trackedTooltips[frame] then
        if self:IsTooltipsEnabled() then
            self:ApplyTooltipFrame(frame)
        end
        return
    end

    self.trackedTooltips[frame] = true
    self:InstallHooks(frame)
    if type(hooksecurefunc) == "function" then
        pcall(hooksecurefunc, frame, "Show", function()
            WindowsBorders:ApplyTooltipFrame(frame)
        end)
    end
    if self:IsTooltipsEnabled() then
        self:ApplyTooltipFrame(frame)
    end
end

function WindowsBorders:RefreshTooltips()
    for nameIndex = 1, #TOOLTIP_FRAME_NAMES do
        local frame = _G[TOOLTIP_FRAME_NAMES[nameIndex]]
        if frame then
            self:TrackTooltipFrame(frame)
        end
    end

    if not UIParent or type(UIParent.GetChildren) ~= "function" then
        return
    end
    local ok, children = pcall(function()
        return { UIParent:GetChildren() }
    end)
    if not ok then
        return
    end
    for childIndex = 1, #children do
        local child = children[childIndex]
        if not IsRestrictedFrame(child) and type(child.GetName) == "function" then
            local nameOK, name = pcall(child.GetName, child)
            if nameOK and type(name) == "string"
                and string.find(string.lower(name), "tooltip", 1, true) then
                self:TrackTooltipFrame(child)
            end
        end
    end
end

local function HasAnyTexture(frame, depth)
    depth = depth or 0
    if not frame or depth > 2 then
        return false
    end
    local regions = SafeGetRegions(frame)
    if regions then
        for regionIndex = 1, #regions do
            local region = regions[regionIndex]
            if region and type(region.GetObjectType) == "function"
                and region:GetObjectType() == "Texture" then
                return true
            end
        end
    end
    if type(frame.GetChildren) == "function" then
        local ok, children = pcall(function()
            return { frame:GetChildren() }
        end)
        if ok then
            for childIndex = 1, #children do
                local child = children[childIndex]
                if child and HasAnyTexture(child, depth + 1) then
                    return true
                end
            end
        end
    end
    return false
end

local KNOWN_WINDOW_NAME_SET = nil
local function IsKnownBlizzardWindow(frame)
    if not KNOWN_WINDOW_NAME_SET then
        KNOWN_WINDOW_NAME_SET = {}
        for nameIndex = 1, #WINDOW_NAMES do
            KNOWN_WINDOW_NAME_SET[WINDOW_NAMES[nameIndex]] = true
        end
    end
    if type(frame.GetName) ~= "function" then
        return false
    end
    local ok, name = pcall(frame.GetName, frame)
    return ok and type(name) == "string" and KNOWN_WINDOW_NAME_SET[name] == true
end

function WindowsBorders:IsLooseWindow(frame)
    if not frame or frame == UIParent or frame == WorldFrame then
        return false
    end
    self.looseWindowCache = self.looseWindowCache
        or setmetatable({}, { __mode = "k" })
    local cached = self.looseWindowCache[frame]
    if cached ~= nil then
        return cached
    end
    local result = false
    pcall(function()
        if type(frame.IsMovable) ~= "function" or not frame:IsMovable() then
            return
        end
        if type(frame.GetParent) ~= "function" then
            return
        end
        local parentOK, parent = pcall(frame.GetParent, frame)
        if not parentOK or parent ~= UIParent then
            return
        end
        local wOK, width = pcall(frame.GetWidth, frame)
        local hOK, height = pcall(frame.GetHeight, frame)
        if not wOK or not hOK or type(width) ~= "number"
            or type(height) ~= "number" or width < 120 or height < 80 then
            return
        end
        if type(frame.GetObjectType) == "function"
            and frame:GetObjectType() == "Button" then
            return
        end
        if IsKnownBlizzardWindow(frame) then
            return
        end
        result = HasAnyTexture(frame)
    end)
    self.looseWindowCache[frame] = result
    return result
end

local function FrameLooksLikeWindow(frame)
    if not frame or IsTrackedWindowExcluded(frame) then
        return false
    end
    local hasChrome = frame.TitleText or frame.TitleContainer
        or frame.titleContainer or frame.CloseButton
    local hasBorder = frame.NineSlice
        or WindowsBorders:FrameHasBackdrop(frame)
        or WindowsBorders:HasNamedBorderRegion(frame)
    if hasChrome then
        return hasBorder
    end
    if not hasBorder then
        -- Spoken/Bagnator-style windows expose neither chrome nor a backdrop;
        -- fall back to movable, window-sized direct UIParent frames with art.
        return WindowsBorders:IsLooseWindow(frame)
    end
    if type(frame.GetWidth) ~= "function"
        or type(frame.GetHeight) ~= "function" then
        return false
    end
    -- Some addon windows (Spoken, Bagnator, ...) draw a backdrop/NineSlice but
    -- expose no TitleText/CloseButton fields. Accept them when they are
    -- window-sized and not a tooltip.
    local widthOK, width = pcall(frame.GetWidth, frame)
    local heightOK, height = pcall(frame.GetHeight, frame)
    if not widthOK or not heightOK or type(width) ~= "number"
        or type(height) ~= "number" or width < 120 or height < 80 then
        return false
    end
    if type(frame.GetFrameStrata) == "function" then
        local strataOK, strata = pcall(frame.GetFrameStrata, frame)
        if strataOK and strata == "TOOLTIP" then
            return false
        end
    end
    -- Backdrop-only heuristic is only for direct UIParent windows; never let
    -- it pull arbitrary nested Blizzard sub-frames into the tint set.
    if type(frame.GetParent) ~= "function" then
        return false
    end
    local parentOK, parent = pcall(frame.GetParent, frame)
    if parentOK and parent == UIParent then
        return true
    end
    return WindowsBorders:IsLooseWindow(frame)
end

function WindowsBorders:ScanChildren(parent, depth)
    if not parent or depth > MAX_SCAN_DEPTH or IsTrackedWindowExcluded(parent) then
        return
    end
    if type(parent.GetChildren) ~= "function" then
        return
    end
    local ok, children = pcall(function()
        return { parent:GetChildren() }
    end)
    if not ok then
        return
    end
    for i = 1, #children do
        local child = children[i]
        if FrameLooksLikeWindow(child) then
            self:TrackFrame(child)
        end
        if depth < MAX_SCAN_DEPTH and not IsTrackedWindowExcluded(child)
            and not IsNoHookFrame(child) then
            self:ScanChildren(child, depth + 1)
        end
    end
end

-- Finds the native windows of the client and (re)applies the current darkness.
function WindowsBorders:Refresh()
    if not self:IsEnabled() and not self:IsTooltipsEnabled()
        and not self:IsClassColorEnabled() and not self:IsYellowBagNumbersEnabled()
        and not self:IsYellowActionBarNumbersEnabled() then
        return
    end

    -- Rebuild the texture caches in case a window created its art after our
    -- first pass (lazily built windows).
    self.questLogChrome = setmetatable({}, { __mode = "k" })
    self.borderRegions = setmetatable({}, { __mode = "k" })
    self.backdropCapable = setmetatable({}, { __mode = "k" })

    -- 1) Well known Blizzard window names.
    for i = 1, #WINDOW_NAMES do
        local frame = _G[WINDOW_NAMES[i]]
        if frame then
            self:TrackFrame(frame)
        end
    end

    -- 2) Frames the client itself considers UI panels (legacy clients).
    if type(UIPanelWindows) == "table" then
        for name in pairs(UIPanelWindows) do
            local frame = _G[name]
            if frame then
                self:TrackFrame(frame)
            end
        end
    end

    -- 3) Windows that are created on demand and follow a known name pattern.
    if UIParent and type(UIParent.GetChildren) == "function" then
        local childrenOK, children = pcall(function()
            return { UIParent:GetChildren() }
        end)
        if not childrenOK then
            children = {}
        end
        for i = 1, #children do
            local child = children[i]
            if type(child.GetName) == "function" then
                local nameOK, name = pcall(child.GetName, child)
                if not nameOK then
                    name = nil
                end
                if name then
                    for p = 1, #WINDOW_NAME_PATTERNS do
                        if string.find(name, WINDOW_NAME_PATTERNS[p]) then
                            self:TrackFrame(child)
                            break
                        end
                    end
                end
            end
        end
    end

    -- 4) Heuristic scan for window-like frames (NineSlice border + title or
    --    close button, or a legacy backdrop with a border).
    self:ScanChildren(UIParent, 1)

    -- 5) Discover Blizzard/addon tooltips and action bar buttons as well.
    self:RefreshTooltips()
    self:RefreshBagNumbers()
    self:RefreshActionBarNumbers()
    if self:IsClassColorEnabled() then
        self:RefreshActionButtons()
    end

    -- 6) Re-apply the current darkness to every tracked window/tooltip.
    if self:IsEnabled() or self:IsTooltipsEnabled() then
        self:Apply()
    end
end

-- Tints visible windows immediately.  Used when an addon shows a window that
-- already existed hidden (Bagnator's bank is the motivating case): no full UI
-- walk and no wait for the 30 s periodic rescan.
function WindowsBorders:RefreshShownWindows()
    if not self:IsEnabled() or not UIParent
        or type(UIParent.GetChildren) ~= "function" then
        return false
    end
    local ok, children = pcall(function()
        return { UIParent:GetChildren() }
    end)
    if not ok then
        return false
    end
    local foundBagnator = false
    for childIndex = 1, #children do
        local child = children[childIndex]
        if child and not self.excludedFrames[child] and IsFrameVisible(child) then
            local isBagnator = FrameNameMatches(child, BAGNATOR_WINDOW_PATTERNS)
            if isBagnator then
                -- Bagnator draws its border with unnamed textures; mark the
                -- frame loose so ApplyToObject runs TintFallbackChrome on this
                -- immediate pass, before the generic heuristic catches up.
                self.looseWindows = self.looseWindows
                    or setmetatable({}, { __mode = "k" })
                self.looseWindows[child] = true
            end
            -- Named windows (Bagnator/Baganator bank) are tracked even when the
            -- generic chrome/backdrop heuristic cannot recognise them yet.
            if isBagnator or FrameLooksLikeWindow(child)
                or FrameNameMatches(child, WINDOW_NAME_PATTERNS) then
                self:TrackFrame(child)
                self:ApplyToFrame(child, nil, true)
                if isBagnator then
                    foundBagnator = true
                end
            end
        end
    end
    -- A bank view may also be docked inside an already tracked addon window.
    -- Snapshot the keys first: ScanChildren/TrackFrame can add new frames and
    -- adding keys while traversing a table with pairs() is undefined in Lua.
    local tracked = {}
    for frame in pairs(self.trackedFrames) do
        tracked[#tracked + 1] = frame
    end
    for frameIndex = 1, #tracked do
        local frame = tracked[frameIndex]
        if frame and IsFrameVisible(frame) then
            pcall(self.ScanChildren, self, frame, MAX_SCAN_DEPTH)
            pcall(self.ApplyToFrame, self, frame, nil, true)
            if FrameNameMatches(frame, BAGNATOR_WINDOW_PATTERNS) then
                foundBagnator = true
            end
        end
    end
    return foundBagnator
end

-- Bagnator/Baganator bank views can be nested inside their main frame instead
-- of being direct UIParent children.  Walk their named, window-sized frames
-- (bounded) when the bank opens, mark them loose so the unnamed border textures
-- get the fallback chrome tint, and track/apply them immediately.
function WindowsBorders:TrackBagnatorWindows()
    if not self:IsEnabled() or not UIParent
        or type(UIParent.GetChildren) ~= "function" then
        return false
    end
    local found = false
    local visited = 0
    local function IsBagnatorWindow(frame)
        if not frame or type(frame.GetName) ~= "function" then
            return false
        end
        local ok, name = pcall(frame.GetName, frame)
        if not ok or type(name) ~= "string" then
            return false
        end
        local lower = string.lower(name)
        if not (string.find(lower, "baganator", 1, true)
            or string.find(lower, "bagnator", 1, true)) then
            return false
        end
        -- Item buttons/scroll children share the prefix but are not windows.
        if string.find(lower, "itembutton", 1, true)
            or string.find(lower, "itemb", 1, true) then
            return false
        end
        local widthOK, width = pcall(frame.GetWidth, frame)
        local heightOK, height = pcall(frame.GetHeight, frame)
        return widthOK and heightOK and type(width) == "number"
            and type(height) == "number" and width >= 120 and height >= 80
    end
    local function walk(parent, depth)
        if not parent or depth > 6 or visited > 4000 or IsRestrictedFrame(parent) then
            return
        end
        if depth > 0 and IsBagnatorWindow(parent) then
            found = true
            self.looseWindows = self.looseWindows
                or setmetatable({}, { __mode = "k" })
            self.looseWindows[parent] = true
            self:TrackFrame(parent)
            self:ApplyToFrame(parent, nil, true)
            -- Bagnator may keep the border on a child backdrop/NineSlice
            -- instead of on the window frame itself.
            self:TintBorderTree(parent, 0, self:GetBrightness())
            pcall(self.ScanChildren, self, parent, MAX_SCAN_DEPTH)
        end
        if type(parent.GetChildren) ~= "function" then
            return
        end
        local ok, children = pcall(function()
            return { parent:GetChildren() }
        end)
        if not ok then
            return
        end
        for childIndex = 1, #children do
            visited = visited + 1
            walk(children[childIndex], depth + 1)
        end
    end
    walk(UIParent, 0)
    return found
end

-- The bank window can also be Blizzard's BankFrame/BankPanel skinned by an
-- addon.  Mark it loose, apply it and tint border-only children immediately.
function WindowsBorders:TintBankWindow()
    if not self:IsEnabled() then
        return false
    end
    local frames = { _G.BankFrame, _G.BankPanel }
    local found = false
    for frameIndex = 1, #frames do
        local frame = frames[frameIndex]
        if frame and IsFrameVisible(frame) then
            found = true
            self.looseWindows = self.looseWindows
                or setmetatable({}, { __mode = "k" })
            self.looseWindows[frame] = true
            self:TrackFrame(frame)
            self:ApplyToFrame(frame, nil, true)
            self:TintBorderTree(frame, 0, self:GetBrightness())
        end
    end
    return found
end

-- Baganator exposes its own callback registry; "BankShow"/"BankToggle" fire
-- when the bank view is shown from memory, where BANKFRAME_OPENED does not
-- fire.  Registering here is the reliable remote-bank trigger.
function WindowsBorders:InstallBaganatorHooks()
    if self.baganatorHooksInstalled then
        return
    end
    local function install(addon)
        if type(addon) ~= "table" or type(addon.CallbackRegistry) ~= "table" then
            return false
        end
        local registry = addon.CallbackRegistry
        if type(registry.RegisterCallback) ~= "function" then
            return false
        end
        self.baganatorCallbackOwner = self.baganatorCallbackOwner or {}
        local function applyBankView(deep)
            if not WindowsBorders:IsEnabled() then
                return false
            end
            local found = WindowsBorders:TintBankWindow()
            if WindowsBorders:RefreshShownWindows() then
                found = true
            end
            if not found and deep then
                found = WindowsBorders:TrackBagnatorWindows()
            end
            return found
        end
        local function onBankViewChanged()
            if not WindowsBorders:IsEnabled() then
                return
            end
            applyBankView(false)
            if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
                -- Apply again next frame and 50 ms later: Baganator creates
                -- part of the bank border after showing the view, and this is
                -- what shaves the visible delay.
                pcall(C_Timer.After, 0, function()
                    applyBankView(false)
                end)
                pcall(C_Timer.After, 0.05, function()
                    applyBankView(false)
                end)
                pcall(C_Timer.After, 0.1, function()
                    if not applyBankView(true) then
                        WindowsBorders:RequestRefresh()
                    end
                end)
            end
        end
        pcall(registry.RegisterCallback, registry, "BankShow",
            onBankViewChanged, self.baganatorCallbackOwner)
        pcall(registry.RegisterCallback, registry, "BankToggle",
            onBankViewChanged, self.baganatorCallbackOwner)
        return true
    end
    if install(_G.Baganator) or install(_G.Bagnator) then
        self.baganatorHooksInstalled = true
    end
end

-- Runs a few late refreshes after login to catch frames that are built or
-- replaced after the addon has loaded.
function WindowsBorders:StartRefreshSweeps()
    if self.refreshSweeper or type(CreateFrame) ~= "function" then
        return
    end
    local sweeper = CreateFrame("Frame")
    self.refreshSweeper = sweeper
    self.sweepIndex = 1
    self.sweepElapsed = 0

    sweeper:SetScript("OnUpdate", function(_, elapsed)
        local state = WindowsBorders
        state.sweepElapsed = state.sweepElapsed + (elapsed or 0)
        while state.sweepIndex <= #SWEEP_TIMES
            and state.sweepElapsed >= SWEEP_TIMES[state.sweepIndex] do
            state.sweepIndex = state.sweepIndex + 1
            local ok = pcall(state.Refresh, state)
            if not ok then
                -- Keep going: one failed late pass must not cancel the others.
                state.sweepErrors = (state.sweepErrors or 0) + 1
                if state.sweepErrors == 1 then
                    Print("A late border refresh failed; the initial refresh is still applied.")
                end
            end
        end
        if state.sweepIndex > #SWEEP_TIMES then
            state.refreshSweeper = nil
            sweeper:SetScript("OnUpdate", nil)
        end
    end)
end

local PERIODIC_REFRESH_INTERVAL = 30
-- Lazily created addon windows (Journalator's JNRView, ...) are created and
-- shown in the same call, before any Show hook exists.  Poll the UIParent child
-- count cheaply and only walk the children when the count increases, so the
-- first frame is tinted within ~100 ms without paying a per-tick UI scan.
local NEW_FRAME_WATCH_INTERVAL = 0.1

-- High-churn frames that are created/shown continuously (nameplates, unit
-- frames, popups). Creating one of these must never trigger a full UI rescan.
local NEW_FRAME_IGNORED_PREFIXES = {
    "NamePlate", "Compact", "Boss", "Arena", "Party",
    "PlayerFrame", "TargetFrame", "FocusFrame", "PetFrame",
    "AlertFrame", "Raid", "Tooltip",
    "GameMenu", "Settings", "KeyBinding",
}

-- Very slow background rescan so windows created long after login (by a
-- Blizzard module or an addon that loads late) still get the treatment.
-- Detect NEW top-level frames only: addon windows get a secure Show hook (and
-- one coalesced rescan) the moment they are created, even if still hidden.
-- Existing frames, including recycled nameplates, never trigger a rescan.
function WindowsBorders:StartNewFrameWatcher()
    if self.newFrameWatcher or type(C_Timer) ~= "table"
        or type(C_Timer.NewTicker) ~= "function" then
        return
    end
    self.seenTopLevelFrames = setmetatable({}, { __mode = "k" })
    self.showRefreshHooked = setmetatable({}, { __mode = "k" })
    self.newFrameWatcherPrimed = false
    self.lastTopLevelChildCount = nil
    self.lastTopLevelScan = nil

    local function HasWindowChrome(frame)
        return frame and (frame.TitleText or frame.TitleContainer
            or frame.titleContainer or frame.CloseButton)
    end

    -- Hidden addon windows already exist at login. Hook their Show once so
    -- opening them triggers discovery immediately, no periodic wait.
    local function HookShowRefresh(frame)
        if not frame or self.showRefreshHooked[frame]
            or type(hooksecurefunc) ~= "function" then
            return
        end
        self.showRefreshHooked[frame] = true
        pcall(hooksecurefunc, frame, "Show", function()
            if not WindowsBorders:IsEnabled() then
                return
            end
            local function applyShown()
                if not WindowsBorders:IsEnabled() then
                    return
                end
                if FrameNameMatches(frame, BAGNATOR_WINDOW_PATTERNS) then
                    WindowsBorders.looseWindows = WindowsBorders.looseWindows
                        or setmetatable({}, { __mode = "k" })
                    WindowsBorders.looseWindows[frame] = true
                    WindowsBorders:TrackFrame(frame)
                    WindowsBorders:ApplyToFrame(frame, nil, true)
                    WindowsBorders:TintBorderTree(frame, 0)
                    pcall(WindowsBorders.ScanChildren, WindowsBorders, frame, MAX_SCAN_DEPTH)
                elseif FrameLooksLikeWindow(frame) then
                    WindowsBorders:TrackFrame(frame)
                    WindowsBorders:ApplyToFrame(frame, nil, true)
                end
            end
            applyShown()
            if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
                pcall(C_Timer.After, 0, applyShown)
            end
        end)
    end

    local function IsIgnored(frame)
        if type(frame.GetName) ~= "function" then
            return false
        end
        local ok, name = pcall(frame.GetName, frame)
        if not ok or type(name) ~= "string" then
            return false
        end
        for prefixIndex = 1, #NEW_FRAME_IGNORED_PREFIXES do
            if string.sub(name, 1, #NEW_FRAME_IGNORED_PREFIXES[prefixIndex])
                == NEW_FRAME_IGNORED_PREFIXES[prefixIndex] then
                return true
            end
        end
        return false
    end

    self.newFrameWatcher = C_Timer.NewTicker(NEW_FRAME_WATCH_INTERVAL, function()
        local state = WindowsBorders
        if not state:IsEnabled() or not UIParent
            or type(UIParent.GetChildren) ~= "function" then
            return
        end
        local primed = state.newFrameWatcherPrimed
        local now = type(GetTime) == "function" and GetTime() or nil
        -- Cheap gate: polling the child count is one API call.  Only an
        -- INCREASE in the number of UIParent children can mean a new window;
        -- removals just update the reference count.  Scans are throttled so a
        -- burst of temporary frames cannot turn into a burst of UI walks.
        local childCount
        if type(UIParent.GetNumChildren) == "function" then
            local countOK, count = pcall(UIParent.GetNumChildren, UIParent)
            if countOK and type(count) == "number" then
                childCount = count
            end
        end
        if primed then
            if childCount ~= nil then
                local previous = state.lastTopLevelChildCount
                if previous == nil then
                    previous = childCount
                    state.lastTopLevelChildCount = childCount
                end
                if childCount < previous then
                    -- Removals are common (tooltips, temporary frames) and can
                    -- never introduce a new window: do not scan for them.
                    state.lastTopLevelChildCount = childCount
                    return
                elseif childCount == previous then
                    return
                end
                if now and state.lastTopLevelScan
                    and (now - state.lastTopLevelScan) < 0.25 then
                    return
                end
            elseif now and state.lastTopLevelScan
                and (now - state.lastTopLevelScan) < 0.25 then
                -- No GetNumChildren on this client: keep the old cadence.
                return
            end
        end
        local ok, children = pcall(function()
            return { UIParent:GetChildren() }
        end)
        if not ok then
            return
        end
        for childIndex = 1, #children do
            local child = children[childIndex]
            if child and not state.seenTopLevelFrames[child] then
                state.seenTopLevelFrames[child] = true
                if not IsIgnored(child) then
                    local windowLike = FrameLooksLikeWindow(child)
                    local popupLike = FrameNameMatches(child, WINDOW_NAME_PATTERNS)
                    local isBagnator = FrameNameMatches(child, BAGNATOR_WINDOW_PATTERNS)
                    local windowish = windowLike or popupLike or isBagnator
                        or HasWindowChrome(child)
                    if not primed then
                        -- One-time pass over frames that already exist hidden.
                        if windowish then
                            HookShowRefresh(child)
                        end
                        if windowLike or popupLike or isBagnator then
                            pcall(state.TrackFrame, state, child)
                        end
                    elseif windowish then
                        if windowLike or popupLike or isBagnator then
                            pcall(state.TrackFrame, state, child)
                            -- Local child scan only: a new top-level window may
                            -- dock panels inside itself.  No full UI refresh
                            -- from here (that caused CPU spikes).
                            pcall(state.ScanChildren, state, child, MAX_SCAN_DEPTH)
                        end
                        HookShowRefresh(child)
                    end
                end
            end
        end
        state.newFrameWatcherPrimed = true
        state.lastTopLevelChildCount = childCount
        state.lastTopLevelScan = now
    end)
end

function WindowsBorders:StartPeriodicRefresh()
    if self.periodicRefresher then
        return
    end

    -- Use a client timer rather than an OnUpdate running every frame.
    if type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
        self.periodicRefresher = C_Timer.NewTicker(PERIODIC_REFRESH_INTERVAL, function()
            local state = WindowsBorders
            if not state:IsEnabled() then
                return
            end
            if type(InCombatLockdown) == "function" and InCombatLockdown() then
                return
            end
            pcall(state.RequestRefresh, state)
        end)
        return
    end

    if type(CreateFrame) ~= "function" then
        return
    end
    local refresher = CreateFrame("Frame")
    self.periodicRefresher = refresher
    self.periodicElapsed = 0

    refresher:SetScript("OnUpdate", function(_, elapsed)
        local state = WindowsBorders
        state.periodicElapsed = (state.periodicElapsed or 0) + (elapsed or 0)
        if state.periodicElapsed < PERIODIC_REFRESH_INTERVAL then
            return
        end
        state.periodicElapsed = 0
        if not state:IsEnabled() then
            return
        end
        if type(InCombatLockdown) == "function" and InCombatLockdown() then
            return
        end
        pcall(state.Refresh, state)
    end)
end

-- Blizzard opens native windows through a few global entry points; hooking
-- them lets us discover and darken a window the first time it is opened,
-- instead of waiting for the periodic rescan.
function WindowsBorders:InstallGlobalHooks()
    if self.globalHooksInstalled then
        return
    end
    self.globalHooksInstalled = true
    self:InstallBaganatorHooks()
    if type(hooksecurefunc) ~= "function" then
        return
    end

    local function RequestRefreshHook()
        -- A bag window is created/shown inside the hooked function; refresh
        -- now (not after the 0.1 s coalescing) so it opens already dark.
        if WindowsBorders:IsEnabled() then
            pcall(WindowsBorders.Refresh, WindowsBorders)
        end
    end

    -- Apply immediately after the panel is shown; avoids the visible flash
    -- where the window appears at full brightness and darkens a frame later.
    local function ApplyPanelImmediately(panel)
        if type(panel) == "table" then
            WindowsBorders:TrackFrame(panel)
            WindowsBorders:ApplyToFrame(panel, nil, true)
            if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
                pcall(C_Timer.After, 0, function()
                    WindowsBorders:ApplyToFrame(panel, nil, true)
                end)
            end
        end
    end

    if type(ShowUIPanel) == "function" then
        pcall(hooksecurefunc, "ShowUIPanel", ApplyPanelImmediately)
    end
    if type(ToggleGameMenu) == "function" then
        pcall(hooksecurefunc, "ToggleGameMenu", function()
            local menu = _G.GameMenuFrame
            if menu then
                WindowsBorders:ApplyGameMenu()
            end
        end)
    end
    if type(Settings) == "table" and type(Settings.OpenToCategory) == "function" then
        pcall(hooksecurefunc, Settings, "OpenToCategory", function()
            local panel = _G.SettingsPanel
            if panel then
                WindowsBorders:TrackFrame(panel)
                WindowsBorders:ApplyToFrame(panel, nil, true)
            end
        end)
    end

    -- Only bag windows need the full rescan: Blizzard panels are covered by
    -- ShowUIPanel's immediate panel tint; maps/quests/shop use ShowUIPanel too.
    local hookNames = {
        "ToggleBag", "ToggleBackpack", "ToggleAllBags",
        "OpenBackpack", "OpenBag", "ToggleBank", "ToggleGuildBank",
    }
    for nameIndex = 1, #hookNames do
        local name = hookNames[nameIndex]
        if type(_G[name]) == "function" then
            pcall(hooksecurefunc, name, RequestRefreshHook)
        end
    end
end

----------------------------------------------------------------------------

function WindowsBorders:IsYellowBagNumbersEnabled()
    local enabled = self:GetSettings().yellowBagNumbers
    if type(enabled) == "boolean" then
        return enabled
    end
    return true
end

function WindowsBorders:GetBarNumberSize()
    local settings = self:GetSettings()
    local value = tonumber(settings.barNumberSize)
    if not value then
        value = BAR_NUMBER_SIZE_DEFAULT
    end
    value = math.max(BAR_NUMBER_SIZE_MIN, math.min(BAR_NUMBER_SIZE_MAX, value))
    return value
end

function WindowsBorders:SetBarNumberSize(value, fromUI)
    value = tonumber(value) or BAR_NUMBER_SIZE_DEFAULT
    value = math.max(BAR_NUMBER_SIZE_MIN, math.min(BAR_NUMBER_SIZE_MAX, value))
    self:GetSettings().barNumberSize = value
    if self:IsYellowBagNumbersEnabled() then
        self:ApplyBagNumbers()
    end
    if self:IsYellowActionBarNumbersEnabled() then
        self:ApplyActionBarNumbers()
    end
    if not fromUI then
        MC:SyncOptionsPanel()
    end
end

function WindowsBorders:ApplyActionBarNumbers()
    -- Only the keybind labels are recoloured; the item stack counts keep the
    -- client's own text, colour and size.
    self:ApplyActionBarKeybinds()
end

function WindowsBorders:RestoreActionBarNumbers()
    self:RestoreActionBarKeybinds()
end

local function FindBagNumberButton(fontString)
    local node = fontString
    for _ = 1, 4 do
        if not node or type(node.GetParent) ~= "function" then
            break
        end
        local ok, parent = pcall(node.GetParent, node)
        if not ok or not parent then
            break
        end
        if type(parent.GetObjectType) == "function" then
            local typeOK, objectType = pcall(parent.GetObjectType, parent)
            if typeOK and (objectType == "Button" or objectType == "CheckButton") then
                return parent
            end
        end
        node = parent
    end
    return nil
end

-- "(%s)" is the client's own backpack free-slot format: strip the
-- parentheses and keep only the number.
local function StripBagNumberDecorations(text)
    if type(text) ~= "string" then
        return nil
    end
    -- plain digits, optionally wrapped in (), [] or with spaces
    local digits = text:match("^%s*[%(%[]?%s*(%d+)%s*[%)%]]?%s*$")
    if digits then
        return digits
    end
    -- ">1k" / "1.2k" style values are left untouched
    return nil
end

function WindowsBorders:NormalizeBagNumberText(fontString)
    if self.normalizingBagText or not fontString
        or not self:IsYellowBagNumbersEnabled() then
        return
    end
    local ok, text = pcall(fontString.GetText, fontString)
    if not ok or type(text) ~= "string" or IsSecretValue(text) then
        return
    end
    local digits = StripBagNumberDecorations(text)
    if digits and digits ~= text then
        local base = self.bagNumberRecords[fontString]
        if base then
            -- Remember the client's own text (e.g. "(12)") so it can be
            -- restored verbatim if the feature is turned off.
            base.text = text
            base.textChanged = true
        end
        self.normalizingBagText = true
        pcall(fontString.SetText, fontString, digits)
        self.normalizingBagText = false
    end
end

function WindowsBorders:AddBagNumberRecord(fontString)
    if not fontString or self.bagNumberRecords[fontString] then
        return
    end
    if IsRestrictedFrame(fontString) then
        return
    end

    local red, green, blue, alpha = 1, 1, 1, 1
    if type(fontString.GetTextColor) == "function" then
        local ok, currentRed, currentGreen, currentBlue, currentAlpha =
            pcall(fontString.GetTextColor, fontString)
        if ok and type(currentRed) == "number" then
            red, green, blue, alpha = currentRed, currentGreen, currentBlue, currentAlpha
        end
    end

    local font, size, flags = nil, nil, nil
    if type(fontString.GetFont) == "function" then
        pcall(function()
            font, size, flags = fontString:GetFont()
        end)
    end

    local points = {}
    if type(fontString.GetPoint) == "function" then
        pcall(function()
            for pointIndex = 1, 8 do
                local point, relativeTo, relativePoint, x, y = fontString:GetPoint(pointIndex)
                if not point then
                    break
                end
                points[#points + 1] = {
                    point = point,
                    relativeTo = relativeTo,
                    relativePoint = relativePoint,
                    x = x or 0,
                    y = y or 0,
                }
            end
        end)
    end

    -- The client shows the bag bar count wrapped in parentheses ("(12)").
    -- Keep the exact original string so disabling the feature can restore it.
    local originalText = nil
    if type(fontString.GetText) == "function" then
        local textOK, currentText = pcall(fontString.GetText, fontString)
        if textOK and type(currentText) == "string"
            and not IsSecretValue(currentText) and currentText ~= "" then
            originalText = currentText
        end
    end

    local record = {
        red, green, blue, type(alpha) == "number" and alpha or 1,
        font = font,
        size = size,
        flags = flags,
        button = FindBagNumberButton(fontString),
        points = points,
        text = originalText,
    }
    self.bagNumberRecords[fontString] = record
    self.bagNumberList[#self.bagNumberList + 1] = fontString

    -- Normalise the existing text and install the one-per-fontstring hooks.
    self:NormalizeBagNumberText(fontString)

    if type(hooksecurefunc) == "function" then
        pcall(hooksecurefunc, fontString, "SetText", function()
            WindowsBorders:NormalizeBagNumberText(fontString)
        end)
        pcall(hooksecurefunc, fontString, "SetFormattedText", function()
            WindowsBorders:NormalizeBagNumberText(fontString)
        end)
        pcall(hooksecurefunc, fontString, "SetTextColor", function()
            if WindowsBorders.applyingBagColor
                or not WindowsBorders:IsYellowBagNumbersEnabled() then
                return
            end
            local base = WindowsBorders.bagNumberRecords[fontString]
            if not base or type(fontString.SetTextColor) ~= "function" then
                return
            end
            WindowsBorders.applyingBagColor = true
            pcall(fontString.SetTextColor, fontString, YELLOW_COLOR[1],
                YELLOW_COLOR[2], YELLOW_COLOR[3], base[4])
            WindowsBorders.applyingBagColor = false
        end)
        pcall(hooksecurefunc, fontString, "SetFont", function()
            if WindowsBorders.applyingBagColor
                or not WindowsBorders:IsYellowBagNumbersEnabled() then
                return
            end
            local base = WindowsBorders.bagNumberRecords[fontString]
            if not base or not base.font then
                return
            end
            WindowsBorders.applyingBagColor = true
            pcall(fontString.SetFont, fontString, base.font,
                WindowsBorders:GetBarNumberSize(), base.flags)
            WindowsBorders.applyingBagColor = false
        end)
    end
end

function WindowsBorders:ApplyBagNumberRecord(fontString)
    local base = self.bagNumberRecords[fontString]
    if not base then
        return
    end
    self.applyingBagColor = true

    SetTextColorIfDifferent(fontString, YELLOW_COLOR[1], YELLOW_COLOR[2], YELLOW_COLOR[3], base[4])
    if base.font then
        SetFontIfDifferent(fontString, base.font, self:GetBarNumberSize(), base.flags)
    end
    if base.button and type(fontString.ClearAllPoints) == "function"
        and type(fontString.SetPoint) == "function" then
        if IsCombatLockdownActive() then
            self.bagRefreshPending = true
        else
            pcall(fontString.ClearAllPoints, fontString)
            pcall(fontString.SetPoint, fontString, "BOTTOMRIGHT", base.button,
                "BOTTOMRIGHT", -4, 4)
        end
    end
    self:NormalizeBagNumberText(fontString)

    self.applyingBagColor = false
end

function WindowsBorders:RestoreBagNumberRecord(fontString)
    local base = self.bagNumberRecords[fontString]
    if not base then
        return
    end
    self.applyingBagColor = true
    if type(fontString.SetTextColor) == "function" then
        pcall(fontString.SetTextColor, fontString, base[1], base[2], base[3], base[4])
    end
    if base.font and base.size and type(fontString.SetFont) == "function" then
        pcall(fontString.SetFont, fontString, base.font, base.size, base.flags)
    end
    -- Putting back the client's own text is what restores the parentheses
    -- around the bag count ("(6)" instead of our stripped "6").
    if base.textChanged and type(base.text) == "string"
        and type(fontString.SetText) == "function" then
        self.normalizingBagText = true
        pcall(fontString.SetText, fontString, base.text)
        self.normalizingBagText = false
    end
    if #base.points > 0 and type(fontString.ClearAllPoints) == "function" then
        if IsCombatLockdownActive() then
            self.bagRefreshPending = true
            self.applyingBagColor = false
            return
        end
        pcall(fontString.ClearAllPoints, fontString)
        for pointIndex = 1, #base.points do
            local pointInfo = base.points[pointIndex]
            if pointInfo.relativeTo then
                pcall(fontString.SetPoint, fontString, pointInfo.point, pointInfo.relativeTo,
                    pointInfo.relativePoint or pointInfo.point, pointInfo.x, pointInfo.y)
            else
                pcall(fontString.SetPoint, fontString, pointInfo.point, pointInfo.x, pointInfo.y)
            end
        end
    end
    self.applyingBagColor = false
end

function WindowsBorders:ApplyBagNumbers()
    for recordIndex = 1, #self.bagNumberList do
        pcall(self.ApplyBagNumberRecord, self, self.bagNumberList[recordIndex])
    end
end

function WindowsBorders:RestoreBagNumbers()
    for recordIndex = 1, #self.bagNumberList do
        pcall(self.RestoreBagNumberRecord, self, self.bagNumberList[recordIndex])
    end
end

function WindowsBorders:AddBagNumberRegion(region)
    if not region or type(region.GetFont) ~= "function" or type(region.GetText) ~= "function" then
        return
    end
    local ok, text = pcall(region.GetText, region)
    if not ok or type(text) ~= "string" or IsSecretValue(text) or text == "" then
        return
    end
    -- Numeric stack counts only ("12", "1.2k", ...).
    if not string.find(text, "^%d[%d%.]*[kKmM]?$") then
        return
    end
    local visible = true
    if type(region.IsVisible) == "function" then
        local visibleOK, value = pcall(region.IsVisible, region)
        if visibleOK then
            visible = value
        end
    end
    if visible then
        self:AddBagNumberRecord(region)
    end
end

function WindowsBorders:ScanBagContent(frame, depth, nearButton)
    if not frame or depth > 8 or IsRestrictedFrame(frame) then
        return
    end

    local objectType
    if type(frame.GetObjectType) == "function" then
        local typeOK, value = pcall(frame.GetObjectType, frame)
        if typeOK then
            objectType = value
        end
    end
    local isButton = objectType == "Button"
    if not isButton and type(frame.GetName) == "function" then
        local nameOK, frameName = pcall(frame.GetName, frame)
        if nameOK and type(frameName) == "string" then
            local lowerName = string.lower(frameName)
            if string.find(lowerName, "itembutton", 1, true)
                or string.find(lowerName, "slotbutton", 1, true)
                or string.find(lowerName, "itembtn", 1, true) then
                isButton = true
            end
        end
    end

    local countCandidates = { frame.Count, frame.CountText }
    for candidateIndex = 1, #countCandidates do
        local candidate = countCandidates[candidateIndex]
        if candidate and type(candidate.SetTextColor) == "function" then
            self:AddBagNumberRecord(candidate)
        end
    end

    local regions = SafeGetRegions(frame)
    if regions then
        for regionIndex = 1, #regions do
            local region = regions[regionIndex]
            if region and type(region.GetText) == "function" and type(region.GetName) == "function" then
                local nameOK, regionName = pcall(region.GetName, region)
                local lowerName = nameOK and type(regionName) == "string"
                    and string.lower(regionName) or ""
                if string.find(lowerName, "count", 1, true)
                    or string.find(lowerName, "quantity", 1, true) then
                    self:AddBagNumberRecord(region)
                elseif nearButton or isButton then
                    self:AddBagNumberRegion(region)
                end
            end
        end
    end

    if depth < 8 and type(frame.GetChildren) == "function" then
        local ok, children = pcall(function()
            return { frame:GetChildren() }
        end)
        if ok then
            local childNearButton = nearButton or isButton
            for childIndex = 1, #children do
                self:ScanBagContent(children[childIndex], depth + 1, childNearButton)
            end
        end
    end
end

function WindowsBorders:ScanBagBarSubtree(frame, depth)
    if not frame or depth > 6 or IsRestrictedFrame(frame) then
        return
    end

    local regions = SafeGetRegions(frame)
    if regions then
        for regionIndex = 1, #regions do
            local region = regions[regionIndex]
            if region and type(region.GetText) == "function" then
                local nameOK, regionName = pcall(region.GetName, region)
                local textOK, text = pcall(region.GetText, region)
                local lowerName = (nameOK and type(regionName) == "string")
                    and string.lower(regionName) or ""
                local numericText = textOK and type(text) == "string"
                    and not IsSecretValue(text)
                    and text:match("^%s*[%(%[]?%s*%d+%s*[%)%]]?%s*$") ~= nil
                if string.find(lowerName, "count", 1, true)
                    or numericText then
                    self:AddBagNumberRecord(region)
                end
            end
        end
    end

    if depth < 6 and type(frame.GetChildren) == "function" then
        local ok, children = pcall(function()
            return { frame:GetChildren() }
        end)
        if ok then
            for childIndex = 1, #children do
                self:ScanBagBarSubtree(children[childIndex], depth + 1)
            end
        end
    end
end

function WindowsBorders:RefreshBagNumbers()
    -- The bag bar numbers are opt-in: do not prune/restore on every bag event
    -- while they are disabled.
    if not self:IsYellowBagNumbersEnabled() then
        if self.bagNumberList and #self.bagNumberList > 0 then
            self:RestoreBagNumbers()
        end
        return
    end
    PruneFontStringList(self.bagNumberList, self.bagNumberRecords)

    -- This feature is only for the BAG BAR (the slots with the bag icons), not
    -- for the item buttons inside the bags.
    local function AddCountsFromBagBarButton(button)
        if not button or IsRestrictedFrame(button) then
            return
        end
        local candidates = { button.Count, button.CountText }
        for candidateIndex = 1, #candidates do
            local candidate = candidates[candidateIndex]
            if candidate and type(candidate.SetTextColor) == "function" then
                self:AddBagNumberRecord(candidate)
            end
        end
        local regions = SafeGetRegions(button)
        if regions then
            for regionIndex = 1, #regions do
                local region = regions[regionIndex]
                if region and type(region.GetText) == "function" and type(region.GetName) == "function" then
                    local nameOK, regionName = pcall(region.GetName, region)
                    if nameOK and type(regionName) == "string"
                        and string.find(string.lower(regionName), "count", 1, true) then
                        self:AddBagNumberRecord(region)
                    end
                end
            end
        end
        -- The backpack (general bag) counter may live on a nested child frame
        -- (CountContainer); walk the slot's subtree for it.
        self:ScanBagContent(button, 2, true)
        self:ScanBagBarSubtree(button, 1)
    end

    local bagsBar = _G.BagsBar
    if bagsBar and type(bagsBar.GetChildren) == "function" then
        local ok, children = pcall(function()
            return { bagsBar:GetChildren() }
        end)
        if ok then
            for childIndex = 1, #children do
                AddCountsFromBagBarButton(children[childIndex])
            end
        end
    end

    AddCountsFromBagBarButton(_G.MainMenuBarBackpackButton)
    for bagIndex = 0, 3 do
        AddCountsFromBagBarButton(_G["CharacterBag" .. bagIndex .. "Slot"])
    end

    if _G.MainMenuBar and type(_G.MainMenuBar.GetChildren) == "function" then
        local ok, children = pcall(function()
            return { _G.MainMenuBar:GetChildren() }
        end)
        if ok then
            for childIndex = 1, #children do
                local child = children[childIndex]
                if child and type(child.GetName) == "function" then
                    local nameOK, childName = pcall(child.GetName, child)
                    if nameOK and type(childName) == "string"
                        and (string.find(string.lower(childName), "bag", 1, true)
                            or string.find(string.lower(childName), "backpack", 1, true)) then
                        AddCountsFromBagBarButton(child)
                    end
                end
            end
        end
    end

    if self:IsYellowBagNumbersEnabled() then
        self:ApplyBagNumbers()
    else
        self:RestoreBagNumbers()
    end
end

function WindowsBorders:SetYellowBagNumbersEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().yellowBagNumbers = enabled
    self:RefreshBagNumbers()
    if enabled then
        self:ApplyBagNumbers()
    else
        self:RestoreBagNumbers()
    end
    if not fromUI then
        MC:SyncOptionsPanel()
    end
end

function WindowsBorders:IsYellowActionBarNumbersEnabled()
    local enabled = self:GetSettings().yellowActionBarNumbers
    if type(enabled) == "boolean" then
        return enabled
    end
    return true
end

-- The client paints the keybind label red when the action is out of range or
-- unusable.  That red is useful feedback and must win over our yellow; any
-- other client repaint (white on mouseover/in range) is re-tinted yellow.
local function IsRedKeybindColor(red, green, blue)
    return type(red) == "number" and type(green) == "number"
        and type(blue) == "number"
        and red >= 0.5 and green <= 0.25 and blue <= 0.25
end

local function FontStringIsRed(fontString)
    if not fontString then
        return false
    end
    if type(fontString.GetVertexColor) == "function" then
        local ok, red, green, blue = pcall(fontString.GetVertexColor, fontString)
        if ok and IsRedKeybindColor(red, green, blue) then
            return true
        end
    end
    if type(fontString.GetTextColor) == "function" then
        local ok, red, green, blue = pcall(fontString.GetTextColor, fontString)
        if ok and IsRedKeybindColor(red, green, blue) then
            return true
        end
    end
    return false
end

function WindowsBorders:AddKeybindRecord(fontString)
    if not fontString or self.actionBarKeybindRecords[fontString] then
        return
    end
    if IsRestrictedFrame(fontString) then
        return
    end

    local red, green, blue, alpha = 1, 1, 1, 1
    if type(fontString.GetTextColor) == "function" then
        local ok, currentRed, currentGreen, currentBlue, currentAlpha =
            pcall(fontString.GetTextColor, fontString)
        if ok and type(currentRed) == "number" then
            red, green, blue, alpha = currentRed, currentGreen, currentBlue, currentAlpha
        end
    end
    local vertexRed, vertexGreen, vertexBlue, vertexAlpha = 1, 1, 1, 1
    if type(fontString.GetVertexColor) == "function" then
        local ok, currentRed, currentGreen, currentBlue, currentAlpha =
            pcall(fontString.GetVertexColor, fontString)
        if ok and type(currentRed) == "number" then
            vertexRed, vertexGreen, vertexBlue = currentRed, currentGreen, currentBlue
            vertexAlpha = currentAlpha
        end
    end
    local font, size, flags = nil, nil, nil
    if type(fontString.GetFont) == "function" then
        pcall(function()
            font, size, flags = fontString:GetFont()
        end)
    end

    self.actionBarKeybindRecords[fontString] = {
        red, green, blue, type(alpha) == "number" and alpha or 1,
        font = font,
        size = size,
        flags = flags,
        vertexRed = vertexRed,
        vertexGreen = vertexGreen,
        vertexBlue = vertexBlue,
        vertexAlpha = type(vertexAlpha) == "number" and vertexAlpha or 1,
    }
    self.actionBarKeybindList[#self.actionBarKeybindList + 1] = fontString

    if type(hooksecurefunc) == "function" then
        pcall(hooksecurefunc, fontString, "SetFont", function()
            if WindowsBorders.applyingKeybindColor
                or not WindowsBorders:IsYellowActionBarNumbersEnabled() then
                return
            end
            local base = WindowsBorders.actionBarKeybindRecords[fontString]
            if not base or not base.font then
                return
            end
            WindowsBorders.applyingKeybindColor = true
            pcall(fontString.SetFont, fontString, base.font,
                WindowsBorders:GetBarNumberSize(), base.flags)
            WindowsBorders.applyingKeybindColor = false
        end)
    end

    -- Blizzard recolours keybind labels from several paths (out of range,
    -- unusable, ...); re-assert the yellow right after such a change, but keep
    -- the red used for out-of-range/unusable actions.
    if type(hooksecurefunc) == "function" then
        pcall(hooksecurefunc, fontString, "SetTextColor", function()
            if WindowsBorders.applyingKeybindColor
                or not WindowsBorders:IsYellowActionBarNumbersEnabled()
                or FontStringIsRed(fontString) then
                return
            end
            local base = WindowsBorders.actionBarKeybindRecords[fontString]
            if not base or type(fontString.SetTextColor) ~= "function" then
                return
            end
            WindowsBorders.applyingKeybindColor = true
            pcall(fontString.SetTextColor, fontString, YELLOW_COLOR[1],
                YELLOW_COLOR[2], YELLOW_COLOR[3], base[4])
            if type(fontString.SetVertexColor) == "function" then
                pcall(fontString.SetVertexColor, fontString, YELLOW_COLOR[1],
                    YELLOW_COLOR[2], YELLOW_COLOR[3])
            end
            WindowsBorders.applyingKeybindColor = false
        end)
        pcall(hooksecurefunc, fontString, "SetVertexColor", function(...)
            if WindowsBorders.applyingKeybindColor
                or not WindowsBorders:IsYellowActionBarNumbersEnabled() then
                return
            end
            -- The callback can receive (red, green, blue) or
            -- (fontString, red, green, blue) depending on the hook path.
            local offset = 0
            if type(select(1, ...)) ~= "number" then
                offset = 1
            end
            local redArg = select(1 + offset, ...)
            local greenArg = select(2 + offset, ...)
            local blueArg = select(3 + offset, ...)
            if IsRedKeybindColor(redArg, greenArg, blueArg) then
                return
            end
            local base = WindowsBorders.actionBarKeybindRecords[fontString]
            if not base or type(fontString.SetTextColor) ~= "function" then
                return
            end
            WindowsBorders.applyingKeybindColor = true
            pcall(fontString.SetTextColor, fontString, YELLOW_COLOR[1],
                YELLOW_COLOR[2], YELLOW_COLOR[3], base[4])
            if type(fontString.SetVertexColor) == "function" then
                pcall(fontString.SetVertexColor, fontString, YELLOW_COLOR[1],
                    YELLOW_COLOR[2], YELLOW_COLOR[3])
            end
            WindowsBorders.applyingKeybindColor = false
        end)
    end
end

function WindowsBorders:ApplyKeybindRecord(fontString)
    local base = self.actionBarKeybindRecords[fontString]
    if not base or type(fontString.SetTextColor) ~= "function" then
        return
    end
    -- Do not repaint over the client's out-of-range/unusable red.
    if FontStringIsRed(fontString) then
        return
    end
    self.applyingKeybindColor = true
    SetTextColorIfDifferent(fontString, YELLOW_COLOR[1], YELLOW_COLOR[2], YELLOW_COLOR[3], base[4])
    if type(fontString.SetVertexColor) == "function" then
        pcall(fontString.SetVertexColor, fontString, YELLOW_COLOR[1], YELLOW_COLOR[2], YELLOW_COLOR[3])
    end
    if base.font then
        SetFontIfDifferent(fontString, base.font, self:GetBarNumberSize(), base.flags)
    end
    self.applyingKeybindColor = false
end

function WindowsBorders:RestoreKeybindRecord(fontString)
    local base = self.actionBarKeybindRecords[fontString]
    if not base or type(fontString.SetTextColor) ~= "function" then
        return
    end
    self.applyingKeybindColor = true
    fontString:SetTextColor(base[1], base[2], base[3], base[4])
    if type(fontString.SetVertexColor) == "function" then
        pcall(fontString.SetVertexColor, fontString,
            base.vertexRed or 1, base.vertexGreen or 1, base.vertexBlue or 1)
    end
    if base.font and base.size and type(fontString.SetFont) == "function" then
        pcall(fontString.SetFont, fontString, base.font, base.size, base.flags)
    end
    self.applyingKeybindColor = false
end

function WindowsBorders:ApplyActionBarKeybinds()
    for recordIndex = 1, #self.actionBarKeybindList do
        pcall(self.ApplyKeybindRecord, self, self.actionBarKeybindList[recordIndex])
    end
end

function WindowsBorders:RestoreActionBarKeybinds()
    for recordIndex = 1, #self.actionBarKeybindList do
        pcall(self.RestoreKeybindRecord, self, self.actionBarKeybindList[recordIndex])
    end
end

function WindowsBorders:ApplyActionBarNumbersDeferred()
    if self.actionBarApplyPending then
        return
    end
    self.actionBarApplyPending = true

    local function finish()
        WindowsBorders.actionBarApplyPending = false
        if WindowsBorders:IsYellowActionBarNumbersEnabled() then
            WindowsBorders:ApplyActionBarNumbers()
        end
    end

    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        pcall(C_Timer.After, 0, finish)
    else
        finish()
    end
end

function WindowsBorders:InstallActionBarGlobalHooks()
    if self.actionBarGlobalHooks or type(hooksecurefunc) ~= "function" then
        return
    end
    self.actionBarGlobalHooks = true
    local globals = {
        "ActionButton_UpdateCount",
        "ActionButton_Update",
        "ActionButton_UpdateUsable",
        "ActionButton_UpdateCooldown",
        "ActionButton_UpdateHotkeys",
    }
    for nameIndex = 1, #globals do
        local name = globals[nameIndex]
        if type(_G[name]) == "function" then
            pcall(hooksecurefunc, name, function()
                if WindowsBorders:IsYellowActionBarNumbersEnabled() then
                    WindowsBorders:ApplyActionBarNumbersDeferred()
                end
            end)
        end
    end
end

function WindowsBorders:RefreshActionBarNumbers()
    -- Called on every action-bar state event: with the keybind yellow off it
    -- must not scan the whole UIParent tree (that was a periodic CPU spike and
    -- a lot of garbage).
    if not self:IsYellowActionBarNumbersEnabled() then
        if self.actionBarKeybindList and #self.actionBarKeybindList > 0 then
            self:RestoreActionBarNumbers()
        end
        return
    end
    PruneFontStringList(self.actionBarKeybindList, self.actionBarKeybindRecords)
    self:InstallActionBarGlobalHooks()

    local function TrackKeybindButton(button)
        if not button or IsRestrictedFrame(button) then
            return
        end

        local candidates = { button.HotKey, button.HotKeyText }
        for candidateIndex = 1, #candidates do
            local candidate = candidates[candidateIndex]
            if candidate and type(candidate.SetTextColor) == "function" then
                self:AddKeybindRecord(candidate)
            end
        end

        -- Never HookScript the secure action-bar buttons: installing insecure
        -- scripts on them taints the button and the client can block
        -- UseAction() on click.  The global ActionButton_* hooks are enough.

        local regions = SafeGetRegions(button)
        if regions then
            for regionIndex = 1, #regions do
                local region = regions[regionIndex]
                if region
                    and type(region.GetFont) == "function"
                    and type(region.GetName) == "function" then
                    local nameOK, regionName = pcall(region.GetName, region)
                    if nameOK and type(regionName) == "string" then
                        local lowerName = string.lower(regionName)
                        if string.find(lowerName, "hotkey", 1, true)
                            or string.find(lowerName, "keybind", 1, true) then
                            self:AddKeybindRecord(region)
                        end
                    end
                end
            end
        end
    end

    if not UIParent or type(UIParent.GetChildren) ~= "function" then
        return
    end

    -- Standard action bar buttons by their global names: no UI walk here.
    ForEachStandardActionButton(TrackKeybindButton)

    if self:IsYellowActionBarNumbersEnabled() then
        self:ApplyActionBarNumbers()
    else
        self:RestoreActionBarNumbers()
    end
end

function WindowsBorders:SetYellowActionBarNumbersEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().yellowActionBarNumbers = enabled
    self:RefreshActionBarNumbers()
    if enabled then
        self:ApplyActionBarNumbers()
    else
        self:RestoreActionBarNumbers()
    end
    if not fromUI then
        MC:SyncOptionsPanel()
    end
end

function WindowsBorders:IsClassColorEnabled()
    local enabled = self:GetSettings().classColorButton
    if type(enabled) == "boolean" then
        return enabled
    end
    return true
end

function WindowsBorders:ApplyActionButton(button)
    if not button or not self:IsClassColorEnabled() or IsRestrictedFrame(button) then
        return
    end
    local red, green, blue = GetPlayerClassColor()
    local getters = { "GetHighlightTexture", "GetPushedTexture", "GetCheckedTexture" }
    for getterIndex = 1, #getters do
        local getter = button[getters[getterIndex]]
        if type(getter) == "function" then
            local ok, texture = pcall(getter, button)
            if ok and texture and type(texture.SetVertexColor) == "function" then
                local base = self.actionButtonBase[texture]
                if not base then
                    local baseRed, baseGreen, baseBlue = 1, 1, 1
                    if type(texture.GetVertexColor) == "function" then
                        local colorOK, currentRed, currentGreen, currentBlue =
                            pcall(texture.GetVertexColor, texture)
                        if colorOK and type(currentRed) == "number" then
                            baseRed, baseGreen, baseBlue = currentRed, currentGreen, currentBlue
                        end
                    end
                    base = { baseRed, baseGreen, baseBlue }
                    self.actionButtonBase[texture] = base
                end
                texture:SetVertexColor(red, green, blue)
            end
        end
    end
end

function WindowsBorders:RestoreActionButton(button)
    if not button then
        return
    end
    local getters = { "GetHighlightTexture", "GetPushedTexture", "GetCheckedTexture" }
    for getterIndex = 1, #getters do
        local getter = button[getters[getterIndex]]
        if type(getter) == "function" then
            local ok, texture = pcall(getter, button)
            if ok and texture and type(texture.SetVertexColor) == "function" then
                local base = self.actionButtonBase[texture]
                if base then
                    texture:SetVertexColor(base[1], base[2], base[3])
                end
            end
        end
    end
end

function WindowsBorders:ApplyActionButtons()
    for button in pairs(self.trackedActionButtons) do
        pcall(self.ApplyActionButton, self, button)
    end
end

function WindowsBorders:RestoreActionButtons()
    for button in pairs(self.trackedActionButtons) do
        pcall(self.RestoreActionButton, self, button)
    end
end

function WindowsBorders:TrackActionButton(button)
    if not button or IsRestrictedFrame(button) then
        return
    end
    if self.trackedActionButtons[button] then
        if self:IsClassColorEnabled() then
            self:ApplyActionButton(button)
        end
        return
    end
    self.trackedActionButtons[button] = true
    if self:IsClassColorEnabled() then
        self:ApplyActionButton(button)
    end
end

function WindowsBorders:RefreshActionButtons()
    local selfTable = self
    ForEachStandardActionButton(function(button)
        selfTable:TrackActionButton(button)
    end)
end

function WindowsBorders:SetClassColorEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().classColorButton = enabled
    if enabled then
        self:RefreshActionButtons()
        self:ApplyActionButtons()
    else
        self:RestoreActionButtons()
    end
    if not fromUI then
        MC:SyncOptionsPanel()
    end
end

function WindowsBorders:IsTooltipsEnabled()
    local enabled = self:GetSettings().tooltipsEnabled
    if type(enabled) == "boolean" then
        return enabled
    end
    return true
end

function WindowsBorders:SetTooltipsEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().tooltipsEnabled = enabled
    self:RefreshTooltips()
    if enabled then
        self:ApplyTooltips()
    else
        self:RestoreTooltips()
    end
    if not fromUI then
        MC:SyncOptionsPanel()
    end
end

function WindowsBorders:SetEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().enabled = enabled
    self.appliedBrightness = setmetatable({}, { __mode = "k" })
    if enabled then
        self:Refresh()
        self:ApplySoon()
    else
        self:RestoreWindows()
    end
    if not fromUI then
        MC:SyncOptionsPanel()
    end
end

function WindowsBorders:SetDarkness(value, fromUI)
    value = tonumber(value) or DARKNESS_DEFAULT
    if value < DARKNESS_MIN then
        value = DARKNESS_MIN
    elseif value > DARKNESS_MAX then
        value = DARKNESS_MAX
    end
    self:GetSettings().darkness = math.floor(value + 0.5)
    self.appliedBrightness = setmetatable({}, { __mode = "k" })
    if self:IsEnabled() or self:IsTooltipsEnabled() then
        -- One coalesced apply per ~50 ms while dragging: instant to the eye,
        -- without tinting the same borders dozens of times per second.
        self:ApplySoon(0.05)
    end
    if not fromUI then
        MC:SyncOptionsPanel()
    end
end

function WindowsBorders:Toggle()
    local enabled = not self:IsEnabled()
    self:SetEnabled(enabled)
    Print("Window borders: %s.", enabled and "enabled" or "disabled")
end

function WindowsBorders:ResetDefaults()
    local settings = self:GetSettings()
    settings.enabled = DEFAULTS.modules.windowsBorders.enabled
    settings.tooltipsEnabled = DEFAULTS.modules.windowsBorders.tooltipsEnabled
    settings.classColorButton = DEFAULTS.modules.windowsBorders.classColorButton
    settings.yellowBagNumbers = DEFAULTS.modules.windowsBorders.yellowBagNumbers
    settings.yellowActionBarNumbers = DEFAULTS.modules.windowsBorders.yellowActionBarNumbers
    settings.barNumberSize = DEFAULTS.modules.windowsBorders.barNumberSize
    settings.darkness = DEFAULTS.modules.windowsBorders.darkness
    self:Refresh()
    self:ApplySoon()
    MC:SyncOptionsPanel()
end

----------------------------------------------------------------------------
-- Submodule: Unit Frames
----------------------------------------------------------------------------

-- "Preset" button values: the configuration currently in use.  They are
-- applied on demand; the "Blizzard" button restores the client's own values.
local UNIT_FRAME_PRESETS = {
    player = {
        name     = { size = 10, left = 0, right = 0, vertical = -3, noShadow = false },
        health   = { size = 10, left = 3.5, right = 4.5, vertical = 0.5, noShadow = true },
        resource = { size = 8, left = 3.5, right = 3.5, vertical = 1, noShadow = true },
    },
    target = {
        name     = { size = 10, left = 0, right = 0, vertical = 2, noShadow = false },
        health   = { size = 10, left = 4.5, right = 5.5, vertical = 0.5, noShadow = true },
        resource = { size = 8, left = 8, right = 8.5, vertical = 0, noShadow = true },
    },
    targetoftarget = {
        name     = { size = 6.5, left = 0, right = 0, vertical = 0, noShadow = false },
    },
    targetoffocus = {
        name     = { size = 6.5, left = 0, right = 0, vertical = 0, noShadow = false },
    },
    focus = {
        name     = { size = 10, left = 0, right = 0, vertical = 2.5, noShadow = false },
        health   = { size = 9, left = 5, right = 5, vertical = 0, noShadow = true },
        resource = { size = 8, left = 9, right = 9, vertical = 0, noShadow = true },
    },
    pet = {
        name     = { size = 8, left = 0, right = 0, vertical = 1.5, noShadow = false },
        health   = { size = 7.5, left = 2.5, right = 2.5, vertical = 0, noShadow = true },
        resource = { size = 7, left = 0, right = 6, vertical = 0.5, noShadow = true },
    },
    party = {
        name     = { size = 6, left = 0, right = 0, vertical = -0.5, noShadow = false },
        health   = { size = 7, left = 0.5, right = 2, vertical = 0, noShadow = true },
        resource = { size = 6, left = 4, right = 3, vertical = -0.5, noShadow = true },
    },
    -- Boss and arena frames are target-style frames: same preset as Target
    -- so the "Reset to Preset" button has a real value to apply.
    boss = {
        name     = { size = 10, left = 0, right = 0, vertical = 2, noShadow = false },
        health   = { size = 10, left = 4.5, right = 5.5, vertical = 0.5, noShadow = true },
        resource = { size = 8, left = 8, right = 8.5, vertical = 0, noShadow = true },
    },
    arena = {
        name     = { size = 10, left = 0, right = 0, vertical = 2, noShadow = false },
        health   = { size = 10, left = 4.5, right = 5.5, vertical = 0.5, noShadow = true },
        resource = { size = 8, left = 8, right = 8.5, vertical = 0, noShadow = true },
    },
}

local UNIT_TEXT_KINDS = { "name", "health", "resource" }

-- Units that only show a name (their frames have no health/resource texts).
local UNIT_FRAME_UNIT_TEXT_KINDS = {
    targetoftarget = { "name" },
    targetoffocus = { "name" },
}

local function GetUnitTextKinds(unitKey)
    return UNIT_FRAME_UNIT_TEXT_KINDS[unitKey] or UNIT_TEXT_KINDS
end
local UNIT_TEXT_LABELS = {
    name = "Name",
    health = "Health",
    resource = "Resource",
}

-- Standard unit frame groups, in the order shown in the options panel.
local UNIT_FRAME_UNIT_ORDER = {
    "player", "pet", "target", "focus", "party", "targetoftarget", "targetoffocus",
    "boss", "arena",
}
local UNIT_FRAME_UNIT_LABELS = {
    player = "Player",
    target = "Target",
    targetoftarget = "Target of Target",
    targetoffocus = "Target of Focus",
    focus = "Focus",
    pet = "Pet",
    party = "Party",
    boss = "Boss",
    arena = "Arena",
}

-- Names that identify the root frames of the unit frames we support.
local UNIT_FRAME_ROOT_PATTERNS = {
    "playerframe", "targetframe", "focusframe", "petframe",
    "partymemberframe%d+", "compactpartyframe", "partyframe",
    "boss%d+targetframe", "arenaenemyframe%d+", "arenaprepframe",
    "unitframe",
}

local UNIT_FRAME_RESOURCE_WORDS = {
    "mana", "power", "resource", "energy", "rage", "runic",
    "soul", "insanity", "fury", "pain",
}

-- Splits a frame name into lowercase words ("PlayerFrameHealthBar" ->
-- player, frame, health, bar) so custom unit frames can be recognised without
-- relying on exact Blizzard names.
local frameTokenCache = {}

local function FrameNameTokens(frameName)
    local cached = frameTokenCache[frameName]
    if cached then
        return cached
    end
    local tokens = {}
    local current = ""
    for index = 1, #frameName do
        local character = string.sub(frameName, index, index)
        if character:match("%u") and current ~= "" then
            tokens[#tokens + 1] = string.lower(current)
            current = character
        elseif character:match("%a") or character:match("%d") then
            current = current .. character
        else
            if current ~= "" then
                tokens[#tokens + 1] = string.lower(current)
                current = ""
            end
        end
    end
    if current ~= "" then
        tokens[#tokens + 1] = string.lower(current)
    end
    frameTokenCache[frameName] = tokens
    return tokens
end

local UNIT_FRAME_WORDS = {
    player = true, target = true, focus = true, pet = true,
    party = true, boss = true, arena = true,
}

local lookLikeUnitFrameRootCache = {}

local function LooksLikeUnitFrameRoot(frameName)
    local cached = lookLikeUnitFrameRootCache[frameName]
    if cached ~= nil then
        return cached
    end
    local lower = string.lower(frameName)
    for patternIndex = 1, #UNIT_FRAME_ROOT_PATTERNS do
        if string.find(lower, UNIT_FRAME_ROOT_PATTERNS[patternIndex]) then
            return true
        end
    end
    if string.find(lower, "unitframe", 1, true) then
        return true
    end
    local tokens = FrameNameTokens(frameName)
    for tokenIndex = 1, #tokens do
        if UNIT_FRAME_WORDS[tokens[tokenIndex]] then
            lookLikeUnitFrameRootCache[frameName] = true
            return true
        end
    end
    lookLikeUnitFrameRootCache[frameName] = false
    return false
end

local function UnitFrameHaystack(region)
    local name = ""
    if type(region.GetName) == "function" then
        local ok, regionName = pcall(region.GetName, region)
        if ok and type(regionName) == "string" then
            name = regionName
        end
    end
    local parentName = ""
    if type(region.GetParent) == "function" then
        local ok, parent = pcall(region.GetParent, region)
        if ok and parent and type(parent.GetName) == "function" then
            local parentOK, parentRegionName = pcall(parent.GetName, parent)
            if parentOK and type(parentRegionName) == "string" then
                parentName = parentRegionName
            end
        end
    end
    return string.lower(name) .. "|" .. string.lower(parentName)
end

local function UnitFrameNameMatches(haystack)
    if string.find(haystack, "health", 1, true) or string.find(haystack, "hp", 1, true) then
        return "health"
    end
    for wordIndex = 1, #UNIT_FRAME_RESOURCE_WORDS do
        if string.find(haystack, UNIT_FRAME_RESOURCE_WORDS[wordIndex], 1, true) then
            return "resource"
        end
    end
    if string.find(haystack, "name", 1, true) then
        return "name"
    end
    return nil
end

local function AnchorUnitKind(fontString)
    if type(fontString.GetPoint) ~= "function" then
        return nil
    end
    for pointIndex = 1, 6 do
        local point, relativeTo = fontString:GetPoint(pointIndex)
        if not point then
            break
        end
        if relativeTo and type(relativeTo.GetName) == "function" then
            local nameOK, relativeName = pcall(relativeTo.GetName, relativeTo)
            if nameOK and type(relativeName) == "string" then
                local kind = UnitFrameNameMatches(string.lower(relativeName))
                if kind == "health" or kind == "resource" then
                    return kind
                end
            end
        end
    end
    return nil
end

local function ClassifyUnitFrameText(region, contextKind)
    if not region or type(region.GetFont) ~= "function" then
        return nil
    end
    local haystack = UnitFrameHaystack(region)
    local kind = UnitFrameNameMatches(haystack)
    if kind then
        return kind
    end
    kind = AnchorUnitKind(region)
    if kind then
        return kind
    end
    return contextKind
end

local function ComputeDeriveUnitKey(frameName)
    local lower = string.lower(frameName or "")
    if lower == "" then
        return nil
    end
    if string.find(lower, "targetoftarget", 1, true)
        or string.find(lower, "targetframetot", 1, true)
        or string.find(lower, "targetframe_tot", 1, true)
        or string.find(lower, "totframe", 1, true) then
        return "targetoftarget"
    end

    -- Target of Focus (FocusFrameToT / FocusFrame.ToTTargetFrame).
    if (string.find(lower, "focusframetot", 1, true)
            or string.find(lower, "targetoffocus", 1, true)
            or string.find(lower, "focusframe_tot", 1, true))
        or (string.find(lower, "focus", 1, true)
            and (string.find(lower, "tot", 1, true)
                or string.find(lower, "targetof", 1, true))) then
        return "targetoffocus"
    end

    -- Boss/Arena frames are named *Target*Frame; check them before the
    -- generic "target" token or they all land in the Target group.
    if string.find(lower, "boss", 1, true) then
        return "boss"
    end
    if string.find(lower, "arena", 1, true) then
        return "arena"
    end

    local tokens = FrameNameTokens(frameName)
    local function hasWord(word)
        for tokenIndex = 1, #tokens do
            if tokens[tokenIndex] == word then
                return true
            end
        end
        return false
    end
    if hasWord("player") then
        return "player"
    end
    if hasWord("target") then
        return "target"
    end
    if hasWord("focus") then
        return "focus"
    end
    if hasWord("pet") then
        return "pet"
    end
    if hasWord("party") or hasWord("raid") then
        return "party"
    end
    if hasWord("boss") then
        return "boss"
    end
    if hasWord("arena") then
        return "arena"
    end
    return nil
end

local deriveUnitKeyCache = {}

local function DeriveUnitKey(frameName)
    local cached = deriveUnitKeyCache[frameName]
    if cached ~= nil then
        return cached or nil
    end
    local value = ComputeDeriveUnitKey(frameName)
    deriveUnitKeyCache[frameName] = value or false
    return value
end

local UNIT_TEXT_SIZE_MIN = 6
local UNIT_TEXT_SIZE_MAX = 40
local UNIT_TEXT_INSET_MIN = -20
local UNIT_TEXT_INSET_MAX = 20

local UnitFrames = {
    key         = "unitFrames",
    name        = "Unit Frames",
    description = "Adjust the Name, Health and Resource texts of each unit frame, " ..
                  "with a Blizzard reset, a saved preset and the Pet happiness name.",
    textRecords = setmetatable({}, { __mode = "k" }),
    recordsList = {},
    discoveredUnits = {},
    defaultSizes = {},
    defaultSizesVisible = {},
    applying = false,
    applyingPetHappiness = false,
    petHappinessState = setmetatable({}, { __mode = "k" }),
    petHappinessHooks = setmetatable({}, { __mode = "k" }),
}

function UnitFrames:GetSettings()
    return GetModuleSettings(self.key)
end

function UnitFrames:GetUnitSettings(unitKey)
    local settings = self:GetSettings()
    if type(settings.units) ~= "table" then
        settings.units = {}
    end
    local unitSettings = settings.units[unitKey]
    if type(unitSettings) ~= "table" then
        unitSettings = {}
        settings.units[unitKey] = unitSettings
    end
    return unitSettings
end

local PET_HAPPINESS_COLORS = {
    [1] = { r = 0.77, g = 0.12, b = 0.23 }, -- Unhappy
    [2] = { r = 1.00, g = 0.96, b = 0.41 }, -- Content
    [3] = { r = 0.67, g = 0.83, b = 0.45 }, -- Happy
}

function UnitFrames:GetPetHappinessColor()
    local happiness
    if type(C_PetInfo) == "table" and type(C_PetInfo.GetPetHappiness) == "function" then
        local ok, value = pcall(C_PetInfo.GetPetHappiness)
        if ok then
            happiness = value
        end
    end
    if not happiness and type(_G.GetPetHappiness) == "function" then
        local ok, value = pcall(_G.GetPetHappiness)
        if ok then
            happiness = value
        end
    end
    return PET_HAPPINESS_COLORS[happiness] or { r = 1, g = 1, b = 1 }
end

function UnitFrames:IsHappinessNameEnabled()
    local settings = self:GetUnitSettings("pet")
    if type(settings.happinessName) == "boolean" then
        return settings.happinessName
    end
    return true
end

function UnitFrames:ResolvePetNameFontString()
    local petFrame = _G.PetFrame
    local candidates = { _G.PetName, petFrame and petFrame.name, petFrame and petFrame.Name }
    local main = petFrame and (petFrame.PetFrameContent and petFrame.PetFrameContent.PetFrameContentMain)
    if main then
        candidates[#candidates + 1] = main.Name
        candidates[#candidates + 1] = main.name
    end
    for candidateIndex = 1, #candidates do
        local candidate = candidates[candidateIndex]
        if candidate and type(candidate.SetTextColor) == "function" then
            return candidate
        end
    end
    if petFrame then
        local regions = SafeGetRegions(petFrame)
        if regions then
            for regionIndex = 1, #regions do
                local region = regions[regionIndex]
                if region and type(region.GetFont) == "function"
                    and type(region.GetName) == "function" then
                    local nameOK, regionName = pcall(region.GetName, region)
                    if nameOK and type(regionName) == "string"
                        and string.find(string.lower(regionName), "name", 1, true) then
                        return region
                    end
                end
            end
        end
    end
    return nil
end

function UnitFrames:ApplyPetHappinessName()
    local inCombat = type(InCombatLockdown) == "function" and InCombatLockdown()
    local enabled = self:IsEnabled() and self:IsHappinessNameEnabled()
    local fontString = self:ResolvePetNameFontString()

    if fontString then
        local state = self.petHappinessState[fontString]
        if not state then
            state = { original = nil }
            local ok, red, green, blue, alpha = pcall(fontString.GetTextColor, fontString)
            if ok and type(red) == "number" then
                state.original = { red, green, blue, alpha or 1 }
            end
            self.petHappinessState[fontString] = state
        end

        if enabled then
            local color = self:GetPetHappinessColor()
            self.applyingPetHappiness = true
            pcall(fontString.SetTextColor, fontString, color.r, color.g, color.b, 1)
            self.applyingPetHappiness = false
            state.applied = true

            if not self.petHappinessHooks[fontString] and type(hooksecurefunc) == "function" then
                self.petHappinessHooks[fontString] = true
                pcall(hooksecurefunc, fontString, "SetTextColor", function()
                    if UnitFrames.applyingPetHappiness
                        or not UnitFrames:IsEnabled()
                        or not UnitFrames:IsHappinessNameEnabled() then
                        return
                    end
                    local color = UnitFrames:GetPetHappinessColor()
                    UnitFrames.applyingPetHappiness = true
                    pcall(fontString.SetTextColor, fontString, color.r, color.g, color.b, 1)
                    UnitFrames.applyingPetHappiness = false
                end)
            end
        elseif state.applied and state.original then
            self.applyingPetHappiness = true
            pcall(fontString.SetTextColor, fontString, state.original[1], state.original[2],
                state.original[3], state.original[4])
            self.applyingPetHappiness = false
            state.applied = false
        end
    end

    local icon = _G.PetFrameHappiness
    if icon then
        if not self.petHappinessHooks[icon] and type(icon.HookScript) == "function" then
            self.petHappinessHooks[icon] = true
            pcall(icon.HookScript, icon, "OnShow", function(frame)
                if UnitFrames:IsEnabled() and UnitFrames:IsHappinessNameEnabled() then
                    if type(InCombatLockdown) == "function" and InCombatLockdown() then
                        -- The client can re-show the indicator during combat.
                        -- Alpha is safe on protected frames; Hide() is not.
                        pcall(frame.SetAlpha, frame, 0)
                        UnitFrames.petHappinessPending = true
                    else
                        pcall(frame.Hide, frame)
                        pcall(frame.SetAlpha, frame, 1)
                    end
                else
                    pcall(frame.SetAlpha, frame, 1)
                end
            end)
        end
        if enabled then
            if inCombat then
                pcall(icon.SetAlpha, icon, 0)
                self.petHappinessPending = true
            else
                pcall(icon.Hide, icon)
                pcall(icon.SetAlpha, icon, 1)
            end
        else
            pcall(icon.SetAlpha, icon, 1)
            pcall(icon.Show, icon)
            if inCombat then
                self.petHappinessPending = true
            end
        end
    end
end

function UnitFrames:SetHappinessNameEnabled(enabled, fromUI)
    self:GetUnitSettings("pet").happinessName = enabled and true or false
    self:ApplyPetHappinessName()
    if not fromUI and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function UnitFrames:GetUnitTextSettings(unitKey, kind)
    local unitSettings = self:GetUnitSettings(unitKey)
    local textSettings = unitSettings[kind]
    if type(textSettings) ~= "table" then
        textSettings = {}
        unitSettings[kind] = textSettings
    end
    -- size == nil means "use each text's original Blizzard size" (also what
    -- the per-unit Reset restores).
    if textSettings.size ~= nil and type(textSettings.size) ~= "number" then
        textSettings.size = nil
    end
    if textSettings.size ~= nil then
        textSettings.size = math.max(UNIT_TEXT_SIZE_MIN,
            math.min(UNIT_TEXT_SIZE_MAX, textSettings.size))
    end
    if type(textSettings.leftInset) ~= "number" then
        textSettings.leftInset = 0
    end
    if type(textSettings.rightInset) ~= "number" then
        textSettings.rightInset = 0
    end
    if type(textSettings.verticalInset) ~= "number" then
        textSettings.verticalInset = 0
    end
    if type(textSettings.noShadow) ~= "boolean" then
        textSettings.noShadow = false
    end
    textSettings.leftInset = math.max(UNIT_TEXT_INSET_MIN,
        math.min(UNIT_TEXT_INSET_MAX, textSettings.leftInset))
    textSettings.rightInset = math.max(UNIT_TEXT_INSET_MIN,
        math.min(UNIT_TEXT_INSET_MAX, textSettings.rightInset))
    textSettings.verticalInset = math.max(UNIT_TEXT_INSET_MIN,
        math.min(UNIT_TEXT_INSET_MAX, textSettings.verticalInset))
    return textSettings
end

function UnitFrames:GetDefaultSize(unitKey, kind)
    local defaults = self.defaultSizes[unitKey]
    local size = defaults and defaults[kind]
    if type(size) == "number" then
        return size
    end
    return 12
end

function UnitFrames:IsEnabled()
    local enabled = self:GetSettings().enabled
    if type(enabled) == "boolean" then
        return enabled
    end
    return true
end

function UnitFrames:SetEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().enabled = enabled

    local function applyState()
        if enabled then
            -- Records are already discovered; a full Refresh() inside a
            -- native Settings callback taints the remaining rows.
            self:Apply()
        else
            self:RestoreAll()
            self:ApplyPetHappinessName()
        end
    end

    if fromUI and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        pcall(C_Timer.After, 0, applyState)
    else
        applyState()
    end

    if not fromUI and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function UnitFrames:RegisterUnit(unitKey)
    if not unitKey then
        return
    end
    for unitIndex = 1, #self.discoveredUnits do
        if self.discoveredUnits[unitIndex] == unitKey then
            return
        end
    end
    self.discoveredUnits[#self.discoveredUnits + 1] = unitKey
end

function UnitFrames:GetUnitLabel(unitKey)
    return UNIT_FRAME_UNIT_LABELS[unitKey] or tostring(unitKey)
end

function UnitFrames:AddTextRecord(fontString, unitKey, kind, role, bar)
    if not fontString or not unitKey then
        return
    end
    local existing = self.textRecords[fontString]
    if existing then
        if role and not existing.role then
            existing.role = role
        end
        if bar and not existing.bar then
            existing.bar = bar
        end
        return
    end
    if IsRestrictedFrame(fontString) then
        return
    end

    local font, size, flags = nil, nil, nil
    local fontOK = pcall(function()
        font, size, flags = fontString:GetFont()
    end)
    if not fontOK or not font or type(size) ~= "number" then
        return
    end

    local function IsNumericUnitText(text)
        if type(text) ~= "string" or IsSecretValue(text) or text == "" then
            return false
        end
        if not string.find(text, "%d") then
            return false
        end
        return string.find(text, "^[%d%%,%.%s%-%+kKmM]+$") ~= nil
    end

    if kind == "name" then
        local textOK, currentText = pcall(fontString.GetText, fontString)
        if textOK and IsNumericUnitText(currentText) then
            return
        end
        local ancestor = fontString
        for depth = 1, 5 do
            if type(ancestor.GetParent) ~= "function" then
                break
            end
            local parentOK, parent = pcall(ancestor.GetParent, ancestor)
            if not parentOK or not parent then
                break
            end
            if type(parent.GetObjectType) == "function" then
                local typeOK, objectType = pcall(parent.GetObjectType, parent)
                if typeOK and objectType == "StatusBar" then
                    return
                end
            end
            ancestor = parent
        end
    end

    local visible = true
    pcall(function()
        if type(fontString.IsVisible) == "function" then
            visible = fontString:IsVisible()
        elseif type(fontString.IsShown) == "function" then
            visible = fontString:IsShown()
        end
    end)

    local record = {
        fontString = fontString,
        unitKey = unitKey,
        kind = kind,
        role = role,
        bar = bar,
        visible = visible and true or false,
        font = font,
        size = size,
        flags = flags,
        points = {},
        shadowX = 0,
        shadowY = 0,
        shadowR = 0,
        shadowG = 0,
        shadowB = 0,
        shadowA = 0,
        textR = 1,
        textG = 1,
        textB = 1,
        textA = 1,
    }

    pcall(function()
        record.textR, record.textG, record.textB, record.textA = fontString:GetTextColor()
    end)

    pcall(function()
        record.shadowX, record.shadowY = fontString:GetShadowOffset()
        record.shadowR, record.shadowG, record.shadowB, record.shadowA =
            fontString:GetShadowColor()
    end)

    pcall(function()
        for pointIndex = 1, 8 do
            local point, relativeTo, relativePoint, x, y = fontString:GetPoint(pointIndex)
            if not point then
                break
            end
            record.points[#record.points + 1] = {
                point = point,
                relativeTo = relativeTo,
                relativePoint = relativePoint,
                x = x or 0,
                y = y or 0,
            }
        end
    end)

    if #record.points == 0 then
        return
    end

    self:RegisterUnit(unitKey)
    if type(self.defaultSizes[unitKey]) ~= "table" then
        self.defaultSizes[unitKey] = {}
    end
    if type(self.defaultSizesVisible[unitKey]) ~= "table" then
        self.defaultSizesVisible[unitKey] = {}
    end
    if not self.defaultSizes[unitKey][kind]
        or (record.visible and not self.defaultSizesVisible[unitKey][kind]) then
        self.defaultSizes[unitKey][kind] = size
        self.defaultSizesVisible[unitKey][kind] = record.visible
    end

    self.textRecords[fontString] = record
    self.recordsList[#self.recordsList + 1] = record

end

local function EnsureBarTextVisible(record, force)
    if not record or (record.kind ~= "health" and record.kind ~= "resource") then
        return
    end
    local fontString = record.fontString
    if not fontString then
        return
    end
    -- Showing/alpha changes on party/unit frames are not safe in combat.
    -- Leave the work for the next apply after PLAYER_REGEN_ENABLED.
    if IsCombatLockdownActive() then
        UnitFrames.combatRefreshPending = true
        return
    end
    pcall(fontString.SetAlpha, fontString, 1)
    if type(fontString.IsShown) ~= "function" then
        return
    end
    local shownOK, shown = pcall(fontString.IsShown, fontString)
    if shownOK and not shown and (record.visible or force) then
        local parentOK, parent = pcall(fontString.GetParent, fontString)
        if parentOK and parent and type(parent.IsShown) == "function"
            and parent:IsShown() then
            pcall(fontString.Show, fontString)
        end
    end
end

local function ApplyAnchorPoints(fontString, points, offsetXFor, offsetYFor)
    if not fontString or #points == 0 then
        return false
    end
    for pointIndex = 1, #points do
        local relativeTo = points[pointIndex].relativeTo
        if relativeTo and IsRestrictedFrame(relativeTo) then
            return false
        end
    end

    -- Backup the current anchors so a failure can never leave the text
    -- without anchors (which made the Player resource text disappear).
    local backup = {}
    pcall(function()
        for pointIndex = 1, 8 do
            local point, relativeTo, relativePoint, x, y = fontString:GetPoint(pointIndex)
            if not point then
                break
            end
            backup[#backup + 1] = {
                point = point,
                relativeTo = relativeTo,
                relativePoint = relativePoint,
                x = x or 0,
                y = y or 0,
            }
        end
    end)

    local cleared = pcall(function()
        fontString:ClearAllPoints()
    end)
    if not cleared then
        return false
    end

    local applied = 0
    for pointIndex = 1, #points do
        local pointInfo = points[pointIndex]
        local offsetX = offsetXFor and offsetXFor(pointInfo) or 0
        local offsetY = offsetYFor and offsetYFor(pointInfo) or 0
        local ok
        if pointInfo.relativeTo then
            ok = pcall(fontString.SetPoint, fontString, pointInfo.point, pointInfo.relativeTo,
                pointInfo.relativePoint or pointInfo.point,
                pointInfo.x + offsetX, pointInfo.y + offsetY)
        else
            ok = pcall(fontString.SetPoint, fontString, pointInfo.point,
                pointInfo.x + offsetX, pointInfo.y + offsetY)
        end
        if ok then
            applied = applied + 1
        end
    end

    if applied == 0 then
        pcall(function()
            fontString:ClearAllPoints()
            for backupIndex = 1, #backup do
                local pointInfo = backup[backupIndex]
                if pointInfo.relativeTo then
                    fontString:SetPoint(pointInfo.point, pointInfo.relativeTo,
                        pointInfo.relativePoint or pointInfo.point, pointInfo.x, pointInfo.y)
                else
                    fontString:SetPoint(pointInfo.point, pointInfo.x, pointInfo.y)
                end
            end
            if not fontString:GetPoint(1) then
                local parent = fontString:GetParent()
                fontString:SetPoint("CENTER", parent or UIParent, "CENTER", 0, 0)
            end
        end)
        return false
    end
    return true
end

-- Direct bar texts: font size/decoration like the legacy bar implementation, and the
-- side padding enforced on the fontstring's own SetPoint (Blizzard re-anchors
-- the bar texts from several paths).
function UnitFrames:InstallDirectTextHooks(record)
    if record.directHooks or type(hooksecurefunc) ~= "function" then
        return
    end
    record.directHooks = true
    local fontString = record.fontString

    local function ReapplyFont()
        if record.applying or not UnitFrames:IsEnabled() then
            return
        end
        -- Only typography here: re-anchoring inside the client's own SetText
        -- call was making the Player resource text vanish.
        UnitFrames:ApplyDirectBarFont(record)
    end
    -- The legacy implementation re-styles on SetText (the client calls it from its
    -- own bar updates) and on SetFontObject; it does not hook SetFont.
    pcall(hooksecurefunc, fontString, "SetText", ReapplyFont)
    pcall(hooksecurefunc, fontString, "SetFontObject", ReapplyFont)

    pcall(hooksecurefunc, fontString, "SetPoint", function(self)
        if record.enforcing or record.applying or not record.insetsActive
            or not UnitFrames:IsEnabled() then
            return
        end
        if IsCombatLockdownActive() then
            UnitFrames.combatRefreshPending = true
            return
        end
        record.enforcing = true
        pcall(function()
            self:ClearAllPoints()
            self:SetPoint(record.insetPoint, record.bar, record.insetPoint,
                record.insetX, record.insetY)
        end)
        record.enforcing = false
    end)
end

function UnitFrames:ApplyDirectBarFont(record)
    local fontString = record.fontString
    if not fontString then
        return
    end
    local settings = self:GetUnitTextSettings(record.unitKey, record.kind)
    local size = tonumber(settings.size) or record.size
    local noDecoration = settings.noShadow
    local fontFlags = noDecoration and "" or record.flags

    record.applying = true
    pcall(function()
        local _, currentSize, currentFlags = fontString:GetFont()
        if currentSize ~= size or (currentFlags or "") ~= (fontFlags or "") then
            fontString:SetFont(record.font, size, fontFlags)
        end
    end)
    if noDecoration then
        pcall(function()
            fontString:SetShadowOffset(0, 0)
            fontString:SetShadowColor(0, 0, 0, 0)
        end)
    else
        pcall(function()
            fontString:SetShadowOffset(record.shadowX, record.shadowY)
            fontString:SetShadowColor(record.shadowR, record.shadowG, record.shadowB, record.shadowA)
        end)
    end
    record.applying = false
end

function UnitFrames:ApplyDirectBarAnchors(record)
    local fontString = record.fontString
    local settings = self:GetUnitTextSettings(record.unitKey, record.kind)
    local leftInset = tonumber(settings.leftInset) or 0
    local rightInset = tonumber(settings.rightInset) or 0
    local verticalInset = tonumber(settings.verticalInset) or 0

    if not record.bar or (record.role ~= "left" and record.role ~= "right") then
        record.insetsActive = false
        return
    end


    local insetsActive = leftInset ~= 0 or rightInset ~= 0 or verticalInset ~= 0
    if IsCombatLockdownActive() and (insetsActive or record.insetsActive) then
        self.combatRefreshPending = true
        return
    end
    if insetsActive or record.insetsActive then
        record.insetPoint = record.role == "left" and "LEFT" or "RIGHT"
        record.insetX = record.role == "left" and leftInset or -rightInset
        record.insetY = -verticalInset
        record.enforcing = true
        pcall(function()
            fontString:ClearAllPoints()
            fontString:SetPoint(record.insetPoint, record.bar, record.insetPoint,
                record.insetX, record.insetY)
        end)
        record.enforcing = false
    end
    record.insetsActive = insetsActive

    -- Never leave a bar text without anchors: that is exactly what made it
    -- disappear until the next reload.
    local pointOK, point = pcall(function() return fontString:GetPoint(1) end)
    if not pointOK or not point then
        pcall(function()
            fontString:ClearAllPoints()
            if record.role == "left" then
                fontString:SetPoint("LEFT", record.bar, "LEFT", leftInset, -verticalInset)
            else
                fontString:SetPoint("RIGHT", record.bar, "RIGHT", -rightInset, -verticalInset)
            end
        end)
    end
end

function UnitFrames:ApplyDirectBarText(record)
    self:ApplyDirectBarFont(record)
    self:ApplyDirectBarAnchors(record)
    self:InstallDirectTextHooks(record)

    local settings = self:GetUnitTextSettings(record.unitKey, record.kind)
    local customized = type(settings.size) == "number" or settings.noShadow
        or (tonumber(settings.leftInset) or 0) ~= 0
        or (tonumber(settings.rightInset) or 0) ~= 0
        or (tonumber(settings.verticalInset) or 0) ~= 0
    -- Blizzard can leave the party/player bar texts at alpha 0 (or hidden)
    -- after a /reload.  The preset/reset path forced them visible through
    -- ForceBarTextRefresh, but the normal login apply did not, so the text
    -- disappeared on the next reload.  Only do this for texts the user has
    -- actually customised, never for untouched Blizzard defaults.
    if customized then
        EnsureBarTextVisible(record, true)
    end
    record.modifiedByUs = customized
end

function UnitFrames:ApplyRecord(record)
    local fontString = record.fontString
    if not fontString or not self:IsEnabled() then
        return
    end
    local previousApplying = self.applying
    self.applying = true

    if record.bar and (record.kind == "health" or record.kind == "resource") then
        self:ApplyDirectBarText(record)
        self.applying = previousApplying
        return
    end

    local settings = self:GetUnitTextSettings(record.unitKey, record.kind)
    local size = tonumber(settings.size) or record.size
    local leftInset = tonumber(settings.leftInset) or 0
    local rightInset = 0
    if record.kind ~= "name" then
        rightInset = tonumber(settings.rightInset) or 0
    end
    local verticalInset = tonumber(settings.verticalInset) or 0

    local isCustomized = type(settings.size) == "number"
        or leftInset ~= 0 or rightInset ~= 0 or verticalInset ~= 0
        or settings.noShadow
    if not isCustomized then
        -- Blizzard defaults: never touch the text unless we changed it before
        -- (Reset then puts it back exactly as it was).
        if record.modifiedByUs then
            self:RestoreRecord(record)
        end
        self.applying = previousApplying
        return
    end

    -- "No shadow" means clean white text: no shadow, no outline decoration.
    local fontFlags = record.flags
    if settings.noShadow then
        fontFlags = ""
    end
    pcall(function()
        fontString:SetFont(record.font, size, fontFlags)
    end)

    if settings.noShadow then
        pcall(function()
            fontString:SetShadowOffset(0, 0)
            fontString:SetShadowColor(0, 0, 0, 0)
        end)
    else
        pcall(function()
            fontString:SetShadowOffset(record.shadowX, record.shadowY)
            fontString:SetShadowColor(record.shadowR, record.shadowG, record.shadowB, record.shadowA)
        end)
    end

    -- Per-side insets: only the text anchored to that side moves (e.g. the
    -- left "100%" text and the right value text are adjusted independently).
    local singlePointAnchor = #record.points == 1
    local anchorAllowed = true
    if record.unitKey == "player" and record.kind == "resource" then
        anchorAllowed = record.role == "left" or record.role == "right"
    end
    local needsAnchorChange = anchorAllowed and singlePointAnchor
        and (leftInset ~= 0 or rightInset ~= 0 or verticalInset ~= 0)
    if needsAnchorChange or record.anchorsModified then
        if IsCombatLockdownActive() then
            self.combatRefreshPending = true
        elseif needsAnchorChange then
            local applied = ApplyAnchorPoints(fontString, record.points,
                function(pointInfo)
                    if record.kind == "name" then
                        -- One control: Horizontal offset for the whole name.
                        return leftInset
                    end
                    local pointName = pointInfo.point or ""
                    if string.find(pointName, "LEFT", 1, true) then
                        return leftInset
                    elseif string.find(pointName, "RIGHT", 1, true) then
                        return -rightInset
                    end
                    return (leftInset - rightInset) / 2
                end,
                function() return verticalInset end)
            record.anchorsModified = applied
        elseif record.anchorsModified then
            if ApplyAnchorPoints(fontString, record.points, nil, nil) then
                record.anchorsModified = false
            end
        end
    end

    record.modifiedByUs = true
    self.applying = previousApplying
end

function UnitFrames:RestoreRecord(record)
    local fontString = record.fontString
    if not fontString then
        return
    end
    if IsCombatLockdownActive() then
        self.combatRefreshPending = true
        return
    end
    local previousApplying = self.applying
    self.applying = true
    if record.bar then
        record.insetsActive = false
        record.applying = true
        -- Each operation isolated: one failing shadow/colour/anchor call must
        -- never abort halfway and leave the font string without anchors.
        pcall(fontString.SetFont, fontString, record.font, record.size, record.flags)
        pcall(fontString.SetShadowOffset, fontString, record.shadowX, record.shadowY)
        pcall(fontString.SetShadowColor, fontString,
            record.shadowR, record.shadowG, record.shadowB, record.shadowA)
        -- Never restore a stale alpha=0 captured before the client first showed
        -- the text: that made the Player resource text invisible after Reset.
        local textAlpha = record.textA
        local alphaOK, _, _, _, currentAlpha = pcall(fontString.GetTextColor, fontString)
        if alphaOK and type(currentAlpha) == "number" and currentAlpha > 0 then
            textAlpha = currentAlpha
        end
        pcall(fontString.SetTextColor, fontString,
            record.textR, record.textG, record.textB, textAlpha)

        local anchored = ApplyAnchorPoints(fontString, record.points, nil, nil)
        if not anchored then
            -- ApplyAnchorPoints already restores the previous anchors when it
            -- fails; this is the final role/parent fallback for a font string
            -- that still has none.
            pcall(function()
                if fontString:GetPoint(1) then
                    return
                end
                fontString:ClearAllPoints()
                if record.role == "left" then
                    fontString:SetPoint("LEFT", record.bar, "LEFT", 0, 0)
                elseif record.role == "right" then
                    fontString:SetPoint("RIGHT", record.bar, "RIGHT", 0, 0)
                else
                    local parent = fontString:GetParent() or record.bar
                    fontString:SetPoint("CENTER", parent, "CENTER", 0, 0)
                end
            end)
        end
        -- Blizzard may leave a bar text at alpha 0 / hidden after a Reset.
        EnsureBarTextVisible(record)
        record.applying = false
        record.modifiedByUs = false
        self.applying = previousApplying
        return
    end
    record.modifiedByUs = false
    EnsureBarTextVisible(record)
    pcall(fontString.SetFont, fontString, record.font, record.size, record.flags)
    pcall(fontString.SetShadowOffset, fontString, record.shadowX, record.shadowY)
    pcall(fontString.SetShadowColor, fontString,
        record.shadowR, record.shadowG, record.shadowB, record.shadowA)
    local textAlpha = record.textA
    local alphaOK, _, _, _, currentAlpha = pcall(fontString.GetTextColor, fontString)
    if alphaOK and type(currentAlpha) == "number" and currentAlpha > 0 then
        textAlpha = currentAlpha
    end
    pcall(fontString.SetTextColor, fontString,
        record.textR, record.textG, record.textB, textAlpha)
    if record.anchorsModified then
        if ApplyAnchorPoints(fontString, record.points, nil, nil) then
            record.anchorsModified = false
        end
    end
    self.applying = previousApplying
end

function UnitFrames:RestoreAll()
    for recordIndex = 1, #self.recordsList do
        pcall(self.RestoreRecord, self, self.recordsList[recordIndex])
    end
end

function UnitFrames:Apply()
    if not self:IsEnabled() then
        return
    end
    local previousApplying = self.applying
    self.applying = true
    for recordIndex = 1, #self.recordsList do
        pcall(self.ApplyRecord, self, self.recordsList[recordIndex])
    end
    self.applying = previousApplying
end

local PRESET_UNIT_FRAMES = {
    player = { "PlayerFrame" },
    target = { "TargetFrame" },
    targetoftarget = { "TargetFrameToT", "TargetFrame.TargetFrameToT" },
    targetoffocus = { "FocusFrameToT", "FocusFrame.ToTTargetFrame", "FocusFrameToTTargetFrame" },
    focus = { "FocusFrame" },
    pet = { "PetFrame" },
    party = { "PartyFrame.MemberFrame1", "PartyFrame.MemberFrame2",
        "PartyFrame.MemberFrame3", "PartyFrame.MemberFrame4",
        "PartyMemberFrame1", "PartyMemberFrame2", "PartyMemberFrame3", "PartyMemberFrame4" },
    boss = { "Boss1TargetFrame", "Boss2TargetFrame", "Boss3TargetFrame", "Boss4TargetFrame", "Boss5TargetFrame" },
    arena = { "ArenaEnemyFrame1", "ArenaEnemyFrame2", "ArenaEnemyFrame3", "ArenaEnemyFrame4", "ArenaEnemyFrame5" },
}

local ResolveUnitBar

local function ResolveFrameByName(frameName)
    if type(frameName) ~= "string" then
        return nil
    end
    local node = _G
    for part in frameName:gmatch("[^%.]+") do
        if type(node) ~= "table" then
            return nil
        end
        node = node[part]
    end
    return type(node) == "table" and node or nil
end

function UnitFrames:EnsureBarTexts(unitKey)
    local frameNames = PRESET_UNIT_FRAMES[unitKey]
    if not frameNames then
        return
    end
    for frameIndex = 1, #frameNames do
        local frame = ResolveFrameByName(frameNames[frameIndex])
        if frame then
            local barKinds = { "health", "resource" }
            for kindIndex = 1, #barKinds do
                local kind = barKinds[kindIndex]
                local bar = ResolveUnitBar(frame, kind)
                if bar then
                    local entries = {
                        { role = "left", fontString = bar.LeftText },
                        { role = "right", fontString = bar.RightText },
                        { role = "center", fontString = bar.TextString or bar.ManaBarText or bar.HealthBarText },
                    }
                    for entryIndex = 1, #entries do
                        local entry = entries[entryIndex]
                        local fontString = entry.fontString
                        if fontString and type(fontString.GetFont) == "function" then
                            self:AddTextRecord(fontString, unitKey, kind, entry.role, bar)
                            local record = self.textRecords[fontString]
                            if record then
                                -- The visible bar text must take the settings of
                                -- THIS unit, whatever it was classified as.
                                record.unitKey = unitKey
                                record.kind = kind
                                record.role = entry.role
                                record.bar = bar
                                pcall(self.ApplyRecord, self, record)
                            end
                        end
                    end
                end
            end
        end
    end
end

function UnitFrames:RestoreUnitBarTexts(unitKey)
    local frameNames = PRESET_UNIT_FRAMES[unitKey]
    if not frameNames then
        return
    end
    for frameIndex = 1, #frameNames do
        local frame = ResolveFrameByName(frameNames[frameIndex])
        if frame then
            local barKinds = { "health", "resource" }
            for kindIndex = 1, #barKinds do
                local bar = ResolveUnitBar(frame, barKinds[kindIndex])
                if bar then
                    local texts = { bar.LeftText, bar.RightText,
                        bar.TextString or bar.ManaBarText or bar.HealthBarText }
                    for textIndex = 1, #texts do
                        local fontString = texts[textIndex]
                        local record = fontString and self.textRecords[fontString]
                        if record then
                            pcall(self.RestoreRecord, self, record)
                        end
                    end
                end
            end
        end
    end
end

-- Equivalent to a setting apply, but forced even when the unit has no custom
-- values: this is the missing refresh after Reset to Blizzard.
function UnitFrames:ForceBarTextRefresh(unitKey)
    for recordIndex = 1, #self.recordsList do
        local record = self.recordsList[recordIndex]
        if record and record.unitKey == unitKey
            and (record.kind == "health" or record.kind == "resource") then
            pcall(self.ApplyDirectBarFont, self, record)
            pcall(self.ApplyDirectBarAnchors, self, record)
            local fontString = record.fontString
            if fontString then
                local pointOK, point = pcall(function() return fontString:GetPoint(1) end)
                if not pointOK or not point then
                    local anchor = record.bar
                    pcall(function()
                        fontString:ClearAllPoints()
                        if anchor then
                            fontString:SetPoint("CENTER", anchor, "CENTER", 0, 0)
                        else
                            local parent = fontString:GetParent()
                            fontString:SetPoint("CENTER", parent or UIParent, "CENTER", 0, 0)
                        end
                    end)
                end
                EnsureBarTextVisible(record)
            end
        end
    end
end

function UnitFrames:ApplyUnitPreset(unitKey)
    local preset = UNIT_FRAME_PRESETS[unitKey]
    if not preset then
        self:ResetUnit(unitKey)
        return
    end

    local unitSettings = self:GetUnitSettings(unitKey)
    local unitKinds = GetUnitTextKinds(unitKey)
    for kindIndex = 1, #unitKinds do
        local kind = unitKinds[kindIndex]
        local presetText = preset[kind]
        local textSettings = unitSettings[kind]
        if type(textSettings) ~= "table" then
            textSettings = {}
            unitSettings[kind] = textSettings
        end
        if presetText then
            textSettings.size = presetText.size
            textSettings.leftInset = presetText.left
            textSettings.rightInset = presetText.right
            textSettings.verticalInset = presetText.vertical
            textSettings.noShadow = presetText.noShadow
        end
    end

    -- Re-discover and re-apply everything, exactly like the login path: a
    -- preset must have the same effect as a /reload (applying only the records
    -- already known at click time missed the Player mana bar text).
    self:Refresh()
    -- Then force the unit's live bar texts (Player mana bar included) to the
    -- preset values, even if their record was classified under another unit.
    -- Units with a name only (Target of Target/Focus) have no bar texts.
    if #unitKinds > 1 then
        self:EnsureBarTexts(unitKey)
    end
    if MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function UnitFrames:ResetUnit(unitKey, silent)
    for recordIndex = 1, #self.recordsList do
        local record = self.recordsList[recordIndex]
        if record.unitKey == unitKey then
            pcall(self.RestoreRecord, self, record)
        end
    end
    local unitSettings = self:GetUnitSettings(unitKey)
    -- Clear all three kinds (not only the visible ones): name-only units may
    -- still carry hidden health/resource settings from older builds.
    for kindIndex = 1, #UNIT_TEXT_KINDS do
        local kind = UNIT_TEXT_KINDS[kindIndex]
        local textSettings = unitSettings[kind]
        if type(textSettings) ~= "table" then
            textSettings = {}
            unitSettings[kind] = textSettings
        end
        textSettings.size = nil
        textSettings.leftInset = 0
        textSettings.rightInset = 0
        textSettings.verticalInset = 0
        textSettings.noShadow = false
    end
    if unitKey == "pet" then
        -- Happiness Name defaults to ON: a Pet reset must not silently
        -- disable it (only the global reset used to re-enable it).
        unitSettings.happinessName = true
    end
    -- Do not run a full Refresh() here: rediscovery could drop/rebuild the
    -- Player resource record and leave the mana text without anchors. Apply
    -- the cleared settings and force the same work a setting change does.
    self:Apply()
    local function restoreBars()
        self:RestoreUnitBarTexts(unitKey)
        self:EnsureBarTexts(unitKey)
        self:ForceBarTextRefresh(unitKey)
    end
    restoreBars()
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        pcall(C_Timer.After, 0, restoreBars)
    end
    self:ApplyPetHappinessName()
    if not silent and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function UnitFrames:ResetAll()
    for unitIndex = 1, #UNIT_FRAME_UNIT_ORDER do
        self:ResetUnit(UNIT_FRAME_UNIT_ORDER[unitIndex], true)
    end
    self:GetUnitSettings("pet").happinessName = true
    self:Refresh()
    self:ApplyPetHappinessName()
    if MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function UnitFrames:SetUnitTextSetting(unitKey, kind, field, value)
    if field == "size" then
        value = tonumber(value)
        if not value then
            return
        end
        value = math.max(UNIT_TEXT_SIZE_MIN, math.min(UNIT_TEXT_SIZE_MAX, value))
    elseif field == "leftInset" or field == "rightInset" or field == "verticalInset" then
        value = tonumber(value)
        if not value then
            return
        end
        value = math.max(UNIT_TEXT_INSET_MIN, math.min(UNIT_TEXT_INSET_MAX, value))
    elseif field == "noShadow" then
        value = value and true or false
    end
    self:GetUnitTextSettings(unitKey, kind)[field] = value
    -- Only re-apply the texts that were actually changed: changing the Name
    -- can never touch the Health/Resource texts (or make them disappear).
    for recordIndex = 1, #self.recordsList do
        local record = self.recordsList[recordIndex]
        if record.unitKey == unitKey and record.kind == kind then
            pcall(self.ApplyRecord, self, record)
        end
    end
end

function UnitFrames:ScanRoots()
    local roots = {}
    local seen = {}
    local function add(frame)
        if frame and not seen[frame] and not IsRestrictedFrame(frame) then
            seen[frame] = true
            roots[#roots + 1] = frame
        end
    end

    add(_G.PlayerFrame)
    add(_G.TargetFrame)
    add(_G.FocusFrame)
    add(_G.PetFrame)
    add(_G.TargetFrameToT)
    add(_G.FocusFrameToT)
    add(ResolveFrameByName("TargetFrame.TargetFrameToT"))
    add(ResolveFrameByName("FocusFrame.ToTTargetFrame"))
    add(ResolveFrameByName("FocusFrameToTTargetFrame"))
    add(_G.CompactPartyFrame)
    add(_G.PartyFrame)
    for index = 1, 4 do
        add(ResolveFrameByName("PartyFrame.MemberFrame" .. index))
        add(_G["PartyMemberFrame" .. index])
    end
    for index = 1, 5 do
        add(_G["Boss" .. index .. "TargetFrame"])
        add(_G["ArenaEnemyFrame" .. index])
    end

    -- Custom unit frame addons usually create their frames as direct children
    -- of UIParent; only those are considered to avoid matching castbars,
    -- nameplates and other unrelated frames.
    if UIParent and type(UIParent.GetChildren) == "function" then
        local ok, children = pcall(function()
            return { UIParent:GetChildren() }
        end)
        if ok then
            for childIndex = 1, #children do
                local child = children[childIndex]
                if not IsRestrictedFrame(child) and type(child.GetName) == "function" then
                    local nameOK, frameName = pcall(child.GetName, child)
                    if nameOK and type(frameName) == "string" and LooksLikeUnitFrameRoot(frameName) then
                        add(child)
                    end
                end
            end
        end
    end
    return roots
end

function UnitFrames:DiscoverTexts(root, rootUnitKey)
    local selfTable = self
    local visited = 0
    local candidates = {}
    local function collect(object, depth, unitKey, contextKind)
        if not object or depth > 7 or visited > 800 then
            return
        end
        visited = visited + 1

        -- A nested frame can belong to another unit group (e.g. Target of Target
        -- inside TargetFrame).
        if depth > 1 and type(object.GetName) == "function" then
            local nameOK, objectName = pcall(object.GetName, object)
            if nameOK and type(objectName) == "string" then
                local nestedUnit = DeriveUnitKey(objectName)
                if nestedUnit then
                    unitKey = nestedUnit
                end
            end
        end

        local haystack = ""
        if type(object.GetName) == "function" then
            local nameOK, objectName = pcall(object.GetName, object)
            if nameOK and type(objectName) == "string" then
                haystack = string.lower(objectName)
            end
        end
        local objectKind = UnitFrameNameMatches(haystack)
        if objectKind == "name" then
            objectKind = nil
        end
        if objectKind then
            contextKind = objectKind
        end

        local regions = SafeGetRegions(object)
        if regions then
            for regionIndex = 1, #regions do
                local region = regions[regionIndex]
                local kind = ClassifyUnitFrameText(region, contextKind)
                if kind and unitKey then
                    selfTable:AddTextRecord(region, unitKey, kind)
                elseif region and type(region.GetFont) == "function" and unitKey then
                    local textOK, text = pcall(region.GetText, region)
                    if textOK and type(text) == "string"
                        and not IsSecretValue(text) and text ~= "" then
                        candidates[#candidates + 1] = { fontString = region, text = text, unitKey = unitKey }
                    end
                end
            end
        end

        if depth < 7 and not IsRestrictedFrame(object) and type(object.GetChildren) == "function" then
            local ok, children = pcall(function()
                return { object:GetChildren() }
            end)
            if ok then
                for childIndex = 1, #children do
                    collect(children[childIndex], depth + 1, unitKey, contextKind)
                end
            end
        end
    end
    if rootUnitKey then
        self:ProbeTexts(root, rootUnitKey)
    else
        self:ProbeTexts(root, nil)
    end
    collect(root, 1, rootUnitKey, nil)
    self:ApplyFallbackTexts(candidates)
end

-- Modern Blizzard unit frames keep their texts on anonymous child frames
-- (HealthBarsContainer, ManaBarArea, ...). Walking the known field names is
-- far more reliable than guessing from region names.
local UNIT_FRAME_PROBE_FIELDS = {
    "PlayerFrameContainer", "PlayerFrameContent", "PlayerFrameContentMain",
    "HealthBarsContainer", "ManaBarArea", "FrameContent", "Content",
    "HealthBar", "ManaBar", "PowerBar", "healthbar", "manabar", "powerbar",
    "HealthBarText", "ManaBarText", "PowerBarText", "HealthText", "PowerText",
    "LeftText", "RightText", "Text", "Name", "name", "NameText",
}

local function ContextFromFieldName(fieldName)
    local lower = string.lower(fieldName)
    if string.find(lower, "health", 1, true) or string.find(lower, "hp", 1, true) then
        return "health"
    end
    for wordIndex = 1, #UNIT_FRAME_RESOURCE_WORDS do
        if string.find(lower, UNIT_FRAME_RESOURCE_WORDS[wordIndex], 1, true) then
            return "resource"
        end
    end
    if string.find(lower, "name", 1, true) then
        return "name"
    end
    return nil
end

function UnitFrames:ProbeTexts(root, rootUnitKey)
    if not root then
        return
    end
    local visited = {}
    local queue = { { object = root, unitKey = rootUnitKey, context = nil } }
    local queueIndex = 1
    local processed = 0

    while queueIndex <= #queue and processed < 500 do
        local entry = queue[queueIndex]
        queueIndex = queueIndex + 1
        local object = entry.object
        if object and not visited[object] and not IsRestrictedFrame(object) then
            visited[object] = true
            processed = processed + 1

            local unitKey = entry.unitKey
            if type(object.GetName) == "function" then
                local nameOK, objectName = pcall(object.GetName, object)
                if nameOK and type(objectName) == "string" then
                    local derived = DeriveUnitKey(objectName)
                    if derived then
                        unitKey = derived
                    end
                end
            end

            for fieldIndex = 1, #UNIT_FRAME_PROBE_FIELDS do
                local fieldName = UNIT_FRAME_PROBE_FIELDS[fieldIndex]
                local ok, value = pcall(function()
                    return object[fieldName]
                end)
                if ok and value then
                    local fieldContext = ContextFromFieldName(fieldName) or entry.context
                    if type(value.GetFont) == "function" and type(value.GetText) == "function" then
                        local kind = fieldContext
                        if not kind and unitKey then
                            kind = ClassifyUnitFrameText(value, entry.context)
                        end
                        if kind and unitKey then
                            self:AddTextRecord(value, unitKey, kind)
                        end
                    elseif type(value.GetChildren) == "function" or type(value.GetName) == "function" then
                        queue[#queue + 1] = {
                            object = value,
                            unitKey = unitKey,
                            context = fieldContext,
                        }
                    end
                end
            end

            if type(object.GetChildren) == "function" and not IsRestrictedFrame(object) then
                local childrenOK, children = pcall(function()
                    return { object:GetChildren() }
                end)
                if childrenOK then
                    for childIndex = 1, #children do
                        queue[#queue + 1] = {
                            object = children[childIndex],
                            unitKey = unitKey,
                            context = entry.context,
                        }
                    end
                end
            end
        end
    end
end

-- Last-resort classification for custom unit frames: numeric texts inside a
-- unit frame are almost always health/resource values; a non-numeric text is
-- the unit name. This only fills kinds that are still missing.
function UnitFrames:ApplyFallbackTexts(candidates)
    if #candidates == 0 then
        return
    end

    local function CountKind(unitKey, kind)
        local count = 0
        for recordIndex = 1, #self.recordsList do
            local record = self.recordsList[recordIndex]
            if record.unitKey == unitKey and record.kind == kind then
                count = count + 1
            end
        end
        return count
    end

    local blacklist = { "level", "pvp", "timer", "groupindicator", "combo", "hitindicator", "duration", "castbar" }

    local orderedCandidates = {}
    for candidateIndex = 1, #candidates do
        local candidate = candidates[candidateIndex]
        local visible = true
        if type(candidate.fontString.IsVisible) == "function" then
            local visibleOK, value = pcall(candidate.fontString.IsVisible, candidate.fontString)
            if visibleOK then
                visible = value
            end
        end
        if visible and not self.textRecords[candidate.fontString] then
            local nameOK, candidateName = pcall(candidate.fontString.GetName, candidate.fontString)
            local usable = true
            if nameOK and type(candidateName) == "string" then
                local lowerName = string.lower(candidateName)
                for blacklistIndex = 1, #blacklist do
                    if string.find(lowerName, blacklist[blacklistIndex], 1, true) then
                        usable = false
                        break
                    end
                end
            end
            if usable then
                local top = 0
                if type(candidate.fontString.GetTop) == "function" then
                    local topOK, topValue = pcall(candidate.fontString.GetTop, candidate.fontString)
                    if topOK and type(topValue) == "number" then
                        top = topValue
                    end
                end
                orderedCandidates[#orderedCandidates + 1] = { candidate = candidate, top = top }
            end
        end
    end

    table.sort(orderedCandidates, function(left, right)
        return left.top > right.top
    end)

    for candidateIndex = 1, #orderedCandidates do
        local candidate = orderedCandidates[candidateIndex].candidate
        local unitKey = candidate.unitKey
        local isNumeric = not IsSecretValue(candidate.text)
            and string.find(candidate.text, "%d") ~= nil
        if isNumeric then
            if CountKind(unitKey, "health") == 0 then
                self:AddTextRecord(candidate.fontString, unitKey, "health")
            elseif CountKind(unitKey, "resource") == 0 then
                self:AddTextRecord(candidate.fontString, unitKey, "resource")
            end
        elseif CountKind(unitKey, "name") == 0 then
            self:AddTextRecord(candidate.fontString, unitKey, "name")
        end
    end
end

-- The old (working) addon found the bar texts through the status bars
-- themselves. Do the same for the standard unit frames: the bar's
-- TextString/LeftText/RightText are exactly the texts Blizzard displays, and
-- their role (left/right/center) tells us which ones are safe to move.
ResolveUnitBar = function(frame, kind)
    if not frame then
        return nil
    end
    local direct
    if kind == "health" then
        direct = frame.healthbar or frame.HealthBar
    else
        direct = frame.manabar or frame.ManaBar or frame.PowerBar or frame.manaBar
    end
    if direct then
        return direct
    end

    if frame == _G.PlayerFrame then
        if kind == "health" and type(PlayerFrame_GetHealthBar) == "function" then
            local ok, bar = pcall(PlayerFrame_GetHealthBar)
            if ok and bar then
                return bar
            end
        elseif kind == "resource" and type(PlayerFrame_GetManaBar) == "function" then
            local ok, bar = pcall(PlayerFrame_GetManaBar)
            if ok and bar then
                return bar
            end
        end
    end

    local containers = kind == "health"
        and { frame.HealthBarContainer, frame.HealthBarsContainer }
        or { frame.PowerBarContainer, frame.ManaBarContainer, frame.ManaBarArea }
    local keys = kind == "health"
        and { "HealthBar", "Bar" }
        or { "ResourceBar", "PowerBar", "ManaBar", "Bar" }
    for containerIndex = 1, #containers do
        local container = containers[containerIndex]
        if container then
            for keyIndex = 1, #keys do
                local bar = container[keys[keyIndex]]
                if bar then
                    return bar
                end
            end
        end
    end
    return nil
end

function UnitFrames:RegisterBarTexts(frame, unitKey, kind)
    local bar = ResolveUnitBar(frame, kind)
    if not bar then
        return
    end
    local entries = {
        { role = "left", fontString = bar.LeftText },
        { role = "right", fontString = bar.RightText },
        { role = "center", fontString = bar.TextString or bar.ManaBarText or bar.HealthBarText },
    }
    for entryIndex = 1, #entries do
        local entry = entries[entryIndex]
        if entry.fontString and type(entry.fontString.GetFont) == "function" then
            self:AddTextRecord(entry.fontString, unitKey, kind, entry.role, bar)
        end
    end
end

-- Light pass for events that do not change the frame structure (target,
-- focus, roster): re-apply the records already discovered instead of walking
-- the whole UI again.
function UnitFrames:RefreshDynamic()
    if not self:IsEnabled() then
        return
    end
    self:Apply()
    self:ApplyPetHappinessName()
end

function UnitFrames:Refresh()
    if not self:IsEnabled() then
        return
    end
    -- Drop records whose fontstring was destroyed (unit frames can be
    -- recreated, e.g. Target/Focus), then discover the new ones below.
    local aliveRecords = {}
    for recordIndex = 1, #self.recordsList do
        local record = self.recordsList[recordIndex]
        local alive = false
        if record.fontString and type(record.fontString.GetParent) == "function" then
            local ok, parent = pcall(record.fontString.GetParent, record.fontString)
            alive = ok and parent ~= nil
        end
        if alive then
            aliveRecords[#aliveRecords + 1] = record
        else
            self.textRecords[record.fontString] = nil
        end
    end
    self.recordsList = aliveRecords

    local roots = self:ScanRoots()
    for rootIndex = 1, #roots do
        local root = roots[rootIndex]
        local rootUnitKey = nil
        if type(root.GetName) == "function" then
            local nameOK, rootName = pcall(root.GetName, root)
            if nameOK and type(rootName) == "string" then
                rootUnitKey = DeriveUnitKey(rootName)
            end
        end
        if rootUnitKey then
            self:RegisterUnit(rootUnitKey)
        end
        pcall(self.DiscoverTexts, self, root, rootUnitKey)
    end

    -- Direct bar texts (Health/Resource Left/Right/Centre) of the standard
    -- frames: these are exactly the texts Blizzard displays.
    local directFrames = {
        { key = "player", frame = _G.PlayerFrame },
        { key = "target", frame = _G.TargetFrame },
        { key = "focus", frame = _G.FocusFrame },
        { key = "pet", frame = _G.PetFrame },
        { key = "targetoftarget", frame = _G.TargetFrameToT },
    }
    for frameIndex = 1, #directFrames do
        local entry = directFrames[frameIndex]
        if entry.frame then
            pcall(self.RegisterBarTexts, self, entry.frame, entry.key, "health")
            pcall(self.RegisterBarTexts, self, entry.frame, entry.key, "resource")
        end
    end
    for partyIndex = 1, 4 do
        -- The Forever client uses PartyFrame.MemberFrameN; the legacy global
        -- is still checked for older/classic layouts.  Registering both is
        -- harmless because AddTextRecord deduplicates by fontstring.
        local modernFrame = ResolveFrameByName("PartyFrame.MemberFrame" .. partyIndex)
        if modernFrame then
            pcall(self.RegisterBarTexts, self, modernFrame, "party", "health")
            pcall(self.RegisterBarTexts, self, modernFrame, "party", "resource")
        end
        local legacyFrame = _G["PartyMemberFrame" .. partyIndex]
        if legacyFrame then
            pcall(self.RegisterBarTexts, self, legacyFrame, "party", "health")
            pcall(self.RegisterBarTexts, self, legacyFrame, "party", "resource")
        end
    end

    self:Apply()
    self:ApplyPetHappinessName()
end

----------------------------------------------------------------------------
-- Widget helpers (plain Blizzard textures, available since the classic UI)
----------------------------------------------------------------------------

local updatingControls = false

local function AddTooltip(widget, titleText, bodyText)
    if not widget or type(widget.HookScript) ~= "function" then
        return
    end
    widget:HookScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(titleText, 1, 1, 1)
        if bodyText then
            GameTooltip:AddLine(bodyText, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    widget:HookScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
end

local function CreateCheckBox(parent, name, labelText)
    local checkBox = CreateFrame("CheckButton", name, parent)
    checkBox:SetSize(26, 26)
    checkBox:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
    checkBox:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
    checkBox:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
    if type(checkBox.SetDisabledCheckedTexture) == "function" then
        checkBox:SetDisabledCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check-Disabled")
    end

    local label = checkBox:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", checkBox, "RIGHT", 4, 0)
    label:SetText(labelText)

    -- Make the text next to the box clickable as well.
    if type(checkBox.SetHitRectInsets) == "function" and type(label.GetStringWidth) == "function" then
        local labelWidth = label:GetStringWidth()
        if type(labelWidth) == "number" and labelWidth > 0 then
            checkBox:SetHitRectInsets(0, -(labelWidth + 8), 0, 0)
        end
    end

    return checkBox, label
end

-- Creates a frame with a template when the client knows that template, and a
-- plain frame otherwise (unknown template names are hard errors in WoW).
local function CreateFrameSafe(frameType, frameName, parent, template)
    if template then
        local ok, frame = pcall(CreateFrame, frameType, frameName, parent, template)
        if ok and frame then
            return frame
        end
    end
    return CreateFrame(frameType, frameName, parent)
end

local GOLD_COLOR = { 1.0, 0.82, 0.05 }

-- Transparent chevron button used on both sides of the darkness slider. The
-- chevron atlases ship with the modern client UI; the classic spellbook page
-- arrow is only a fallback for clients that do not know the atlas.
-- Arrow buttons styled exactly like the steppers of the Darkness Level
-- control (Minimal_SliderBar_Button_Left/Right atlases).
local function CreateChevronButton(parent, name, pointLeft)
    local button = CreateFrame("Button", name, parent)
    button:SetSize(pointLeft and 16 or 14, 22)
    if type(button.SetHitRectInsets) == "function" then
        button:SetHitRectInsets(-4, -4, -4, -4)
    end

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("CENTER", button, "CENTER", 0, 0)
    if pointLeft then
        icon:SetSize(11, 19)
    else
        icon:SetSize(9, 18)
    end

    local atlasName = pointLeft and "Minimal_SliderBar_Button_Left" or "Minimal_SliderBar_Button_Right"
    local fallbackTexture = pointLeft
        and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up"
        or "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"

    local atlasApplied = false
    if type(icon.SetAtlas) == "function" then
        pcall(icon.SetAtlas, icon, atlasName)
        if type(icon.GetAtlas) == "function" then
            atlasApplied = icon:GetAtlas() == atlasName
        end
    end
    if not atlasApplied then
        icon:SetTexture(fallbackTexture)
    end

    button.icon = icon
    return button
end

-- Compact "◀ value ▶" stepper used by the Unit Frames section.
local function FormatUnitValue(value)
    if type(value) ~= "number" then
        return tostring(value)
    end
    if math.abs(value - math.floor(value + 0.5)) < 0.001 then
        return tostring(math.floor(value + 0.5))
    end
    return string.format("%.1f", value)
end

local function CreateValueStepper(parent, name)
    local leftButton = CreateChevronButton(parent, name .. "Decrease", true)
    leftButton:SetSize(18, 18)

    local valueText = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    valueText:SetWidth(28)
    valueText:SetJustifyH("CENTER")
    valueText:SetTextColor(GOLD_COLOR[1], GOLD_COLOR[2], GOLD_COLOR[3])

    local rightButton = CreateChevronButton(parent, name .. "Increase", false)
    rightButton:SetSize(18, 18)

    return { leftButton = leftButton, rightButton = rightButton, valueText = valueText }
end

-- Fallback slider used only on clients that do not know the native
-- "slider with steppers" template.
local function CreateFallbackSlider(parent, name)
    local slider
    local isModern = false

    local templateNames = { "UISliderTemplate", "OptionsSliderTemplate" }
    for templateIndex = 1, #templateNames do
        local templateOK, templateSlider = pcall(CreateFrame, "Slider", name, parent, templateNames[templateIndex])
        if templateOK and templateSlider then
            slider = templateSlider
            isModern = true
            break
        end
    end
    if not slider then
        slider = CreateFrame("Slider", name, parent)
    end

    if isModern then
        -- Hide the caption and low/high labels added by OptionsSliderTemplate.
        local templateLabels = { slider.Text, slider.Low, slider.High }
        local templateSuffixes = { "Text", "Low", "High" }
        for labelIndex = 1, #templateSuffixes do
            local label = templateLabels[labelIndex] or _G[name .. templateSuffixes[labelIndex]]
            if label and label.Hide then
                label:Hide()
            end
        end
    end

    slider:SetOrientation("HORIZONTAL")
    slider:SetHeight(isModern and 20 or 16)
    slider:SetMinMaxValues(DARKNESS_MIN, DARKNESS_MAX)
    slider:SetValueStep(1)
    if type(slider.SetObeyStepOnDrag) == "function" then
        slider:SetObeyStepOnDrag(true)
    end

    if not isModern then
        if type(slider.SetThumbTexture) == "function" then
            slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
            if type(slider.GetThumbTexture) == "function" then
                local thumb = slider:GetThumbTexture()
                if thumb and thumb.SetSize then
                    thumb:SetSize(12, 22)
                end
            end
        end

        local track = slider:CreateTexture(nil, "BACKGROUND")
        track:SetTexture("Interface\\Buttons\\UI-SliderBar-Background")
        track:SetPoint("LEFT", slider, "LEFT", 0, 0)
        track:SetPoint("RIGHT", slider, "RIGHT", 0, 0)
        track:SetHeight(8)
    end

    return slider
end

-- The darkness control is the very same control the modern Blizzard Settings
-- UI uses (thin bar, gold pin and left/right steppers). Clients without that
-- template get a close approximation built from a slider, chevron buttons and
-- a value label.
--
-- Controller API:
--   control.frame          : anchorable container
--   control.slider         : the slider widget (for tooltips)
--   control:SetValue(v)    : update the widgets without firing onChanged
--   control:GetValue()     : current integer value
--   control:SetEnabled(b)  : enable/disable interaction and dim the widgets
--   control:SetOnChanged(fn)
local function CreateDarknessControl(parent, name)
    local control = {
        value = DARKNESS_DEFAULT,
        silent = false,
        enabled = true,
        onChanged = nil,
    }

    local templateOK, nativeFrame =
        pcall(CreateFrame, "Frame", name, parent, "MinimalSliderWithSteppersTemplate")
    if templateOK and nativeFrame and nativeFrame.Slider then
        control.frame = nativeFrame
        control.slider = nativeFrame.Slider
        nativeFrame:SetSize(300, 36)

        local rightLabel = 2
        if type(MinimalSliderWithSteppersMixin) == "table"
            and type(MinimalSliderWithSteppersMixin.Label) == "table" then
            rightLabel = MinimalSliderWithSteppersMixin.Label.Right or rightLabel
        end

        local formatters = {}
        formatters[rightLabel] = function(value)
            return tostring(math.floor((tonumber(value) or 0) + 0.5))
        end

        nativeFrame:Init(control.value, DARKNESS_MIN, DARKNESS_MAX,
            DARKNESS_MAX - DARKNESS_MIN, formatters)

        if nativeFrame.RightText and type(nativeFrame.RightText.SetTextColor) == "function" then
            nativeFrame.RightText:SetTextColor(GOLD_COLOR[1], GOLD_COLOR[2], GOLD_COLOR[3])
        end

        nativeFrame.Slider:HookScript("OnValueChanged", function(_, value)
            if control.silent then
                return
            end
            local rounded = math.floor((tonumber(value) or 0) + 0.5)
            if rounded < DARKNESS_MIN then
                rounded = DARKNESS_MIN
            elseif rounded > DARKNESS_MAX then
                rounded = DARKNESS_MAX
            end
            if control.onChanged then
                control.onChanged(rounded)
            end
        end)

        function control:SetValue(value)
            self.value = value
            self.silent = true
            nativeFrame:SetValue(value)
            nativeFrame:FormatValue(value)
            self.silent = false
        end

        function control:GetValue()
            return math.floor((nativeFrame.Slider:GetValue() or 0) + 0.5)
        end

        function control:SetEnabled(enabled)
            self.enabled = enabled
            nativeFrame:SetEnabled(enabled)
            if enabled
                and nativeFrame.RightText
                and type(nativeFrame.RightText.SetVertexColor) == "function" then
                nativeFrame.RightText:SetVertexColor(GOLD_COLOR[1], GOLD_COLOR[2], GOLD_COLOR[3])
            end
        end

        function control:SetOnChanged(fn)
            self.onChanged = fn
        end

        return control
    end

    -- Fallback layout.
    local frame = CreateFrame("Frame", name, parent)
    frame:SetSize(300, 36)
    control.frame = frame

    local back = CreateChevronButton(frame, name .. "Back", true)
    back:SetPoint("LEFT", frame, "LEFT", 0, 0)

    local slider = CreateFallbackSlider(frame, name .. "Slider")
    control.slider = slider
    slider:SetPoint("LEFT", back, "RIGHT", 10, 0)
    slider:SetWidth(200)

    local forward = CreateChevronButton(frame, name .. "Forward", false)
    forward:SetPoint("LEFT", slider, "RIGHT", 10, 0)

    local valueText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    valueText:SetPoint("LEFT", forward, "RIGHT", 10, 0)
    valueText:SetWidth(50)
    valueText:SetJustifyH("LEFT")
    if type(valueText.SetTextColor) == "function" then
        valueText:SetTextColor(GOLD_COLOR[1], GOLD_COLOR[2], GOLD_COLOR[3])
    end

    local function Format(value)
        valueText:SetText(tostring(math.floor((tonumber(value) or 0) + 0.5)))
    end

    slider:HookScript("OnValueChanged", function(_, value)
        Format(value)
        if control.silent then
            return
        end
        local rounded = math.floor((tonumber(value) or 0) + 0.5)
        if rounded < DARKNESS_MIN then
            rounded = DARKNESS_MIN
        elseif rounded > DARKNESS_MAX then
            rounded = DARKNESS_MAX
        end
        if control.onChanged then
            control.onChanged(rounded)
        end
    end)

    back:SetScript("OnClick", function()
        slider:SetValue(math.max(DARKNESS_MIN, slider:GetValue() - 1))
    end)
    forward:SetScript("OnClick", function()
        slider:SetValue(math.min(DARKNESS_MAX, slider:GetValue() + 1))
    end)

    function control:SetValue(value)
        self.value = value
        self.silent = true
        slider:SetValue(value)
        Format(value)
        self.silent = false
    end

    function control:GetValue()
        return math.floor((slider:GetValue() or 0) + 0.5)
    end

    function control:SetEnabled(enabled)
        self.enabled = enabled
        local alpha = enabled and 1 or 0.4
        slider:SetAlpha(alpha)
        valueText:SetAlpha(alpha)
        back:SetAlpha(alpha)
        forward:SetAlpha(alpha)
        if enabled then
            slider:EnableMouse(true)
            back:Enable()
            forward:Enable()
        else
            slider:EnableMouse(false)
            back:Disable()
            forward:Disable()
        end
    end

    function control:SetOnChanged(fn)
        self.onChanged = fn
    end

    control:SetValue(control.value)
    return control
end

----------------------------------------------------------------------------
-- Submodule: Nameplates
----------------------------------------------------------------------------
-- Enemy nameplates are only shown for the player's current target, for units
-- that are already in combat (whoever they are fighting) and for units related
-- to an active quest (kill/loot objectives); in combat every enemy nameplate
-- shows.
--
-- The client only creates nameplates for out-of-combat enemies when the
-- "Show Enemy Nameplates" CVar is on, so the module keeps that CVar enabled
-- while the feature is active and hides the visible pieces of the individual
-- plates that must not show.  This is only done outside combat: nameplates
-- are protected during combat, where every enemy nameplate should show anyway.
--
-- A plate must not simply be hidden, though: the client draws the name of a
-- unit through its plate, so hiding the plate takes the name with it.  The
-- plates that must not show are therefore kept on screen with the health bar
-- and the other pieces made invisible (alpha 0), while the plate's own name
-- fontstring is left untouched: the name the client draws for the unit (its
-- font, colour, position and "Names" rules) stays visible.  The addon never
-- creates name text and never changes the client's name settings.  Only alpha
-- is changed on Blizzard's frames: writing their own fields taints them and
-- the client's next layout pass then fails on restricted regions.
----------------------------------------------------------------------------

local Nameplates = {
    key  = "nameplates",
    name = "Nameplates",
    description = "Hides enemy nameplates outside combat, keeping the current " ..
                  "target, quest objectives and units already in combat " ..
                  "visible. Out of combat the other enemies keep only the " ..
                  "NPC name.",
    plateRecords = setmetatable({}, { __mode = "k" }),
    savedAlphas = setmetatable({}, { __mode = "k" }),
    savedNameColors = setmetatable({}, { __mode = "k" }),
    nameOnlyColors = setmetatable({}, { __mode = "k" }),
    savedNameFonts = setmetatable({}, { __mode = "k" }),
    titleLabels = setmetatable({}, { __mode = "k" }),
    -- Bounded by GUID: the title text is static, so it does not need a
    -- tooltip rebuild every time a different unit frame shows the same NPC.
    titleTextCache = {},
    -- Same idea for the quest/no-quest name rule: the relation of an NPC is
    -- static between quest events, so panning the camera over the same NPCs
    -- must not rebuild their tooltip each time.
    questCache = {},
    nameRuleCache = {},
    npcCvarCache = nil,
    hookedPlates = setmetatable({}, { __mode = "k" }),
}

-- Only used to undo the value an interim build saved when it briefly forced
-- the client's hostile-name switch; the module itself no longer touches it.
local LEGACY_HOSTILE_NAME_CVAR = "UnitNameHostleNPC"

-- Tooltip line types that identify a unit as part of an active quest.
local TOOLTIP_QUEST_LINE = {}
if type(Enum) == "table" and type(Enum.TooltipDataLineType) == "table" then
    TOOLTIP_QUEST_LINE[Enum.TooltipDataLineType.QuestTitle] = true
    TOOLTIP_QUEST_LINE[Enum.TooltipDataLineType.QuestObjective] = true
else
    TOOLTIP_QUEST_LINE[17] = true -- QuestTitle
    TOOLTIP_QUEST_LINE[8] = true  -- QuestObjective
end

function Nameplates:GetSettings()
    return GetModuleSettings(self.key)
end

function Nameplates:IsEnabled()
    local enabled = self:GetSettings().onlyInCombat
    if type(enabled) == "boolean" then
        return enabled
    end
    return true
end

-- The player's own CVar value is kept in the saved variables so disabling the
-- feature restores exactly what the client had before, even across /reload.
function Nameplates:StoreOriginalCVar()
    local settings = self:GetSettings()
    if settings.originalEnemyCVar == nil then
        local current = GetCVarValue("nameplateShowEnemies")
        if current ~= nil then
            settings.originalEnemyCVar = tostring(current)
        end
    end
    if settings.originalShowAllCVar == nil then
        local current = GetCVarValue("nameplateShowAll")
        if current ~= nil then
            settings.originalShowAllCVar = tostring(current)
        end
    end
end

function Nameplates:RestoreOriginalCVar()
    local settings = self:GetSettings()
    local restored = true
    local original = settings.originalEnemyCVar
    if type(original) == "string" then
        if SetCVarValue("nameplateShowEnemies", original) then
            settings.originalEnemyCVar = nil
        else
            restored = false
        end
    end
    original = settings.originalShowAllCVar
    if type(original) == "string" then
        if SetCVarValue("nameplateShowAll", original) then
            settings.originalShowAllCVar = nil
        else
            restored = false
        end
    end
    return restored
end

-- One-time cleanup: an interim build forced the client's hostile-name switch
-- while the feature was on and saved the player's value here.  Give it back
-- and forget it.  The module itself never touches name settings.
function Nameplates:RestoreLegacyHostileNameCVar()
    local settings = self:GetSettings()
    local original = settings.originalHostileNameCVar
    if type(original) ~= "string" then
        return false
    end
    if PlayerInCombat() then
        return false
    end
    if SetCVarValue(LEGACY_HOSTILE_NAME_CVAR, original) then
        settings.originalHostileNameCVar = nil
        return true
    end
    return false
end

-- While the module is active the client must create a nameplate for every
-- enemy so the exceptions (quest units / units already in combat) can be
-- evaluated; the plates that must not be visible are hidden individually.
function Nameplates:EnsureShowAllCVar()
    local ok = true
    local current = GetCVarValue("nameplateShowEnemies")
    if current == nil or tostring(current) ~= "1" then
        if not SetCVarValue("nameplateShowEnemies", "1") then
            ok = false
        end
    end
    current = GetCVarValue("nameplateShowAll")
    if current == nil or tostring(current) ~= "1" then
        if not SetCVarValue("nameplateShowAll", "1") then
            ok = false
        end
    end
    return ok
end

function Nameplates:GetPlateForUnit(unit)
    if type(C_NamePlate) == "table"
        and type(C_NamePlate.GetNamePlateForUnit) == "function" then
        local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
        if ok then
            return plate
        end
    end
    return nil
end

function Nameplates:GetNamePlates()
    if type(C_NamePlate) == "table"
        and type(C_NamePlate.GetNamePlates) == "function" then
        local ok, plates = pcall(C_NamePlate.GetNamePlates)
        if ok and type(plates) == "table" then
            return plates
        end
    end
    return nil
end

function Nameplates:IsPlateActive(plate)
    local unit = plate and (plate.namePlateUnitToken or plate.unitToken)
    if type(unit) ~= "string" or IsSecret(unit) then
        return false
    end
    return self:GetPlateForUnit(unit) == plate
end

-- Units the client gives an enemy-style nameplate: hostile and unfriendly
-- units and the neutral creatures that can be attacked.  Friendly units are
-- not managed at all.
function Nameplates:IsEnemyUnit(unit)
    if type(UnitCanAttack) == "function" then
        local ok, canAttack = pcall(UnitCanAttack, "player", unit)
        if ok and type(canAttack) == "boolean" and not IsSecret(canAttack) then
            return canAttack
        end
    end
    return false
end

-- Friendly NPC plates: friendly units that are not players.  These get the
-- "only name" treatment (tinted green) while that option is on.
function Nameplates:IsFriendlyNpcUnit(unit)
    if type(UnitIsFriend) ~= "function" then
        return false
    end
    local okFriend, isFriend = pcall(UnitIsFriend, "player", unit)
    if not okFriend or IsSecret(isFriend) or isFriend ~= true then
        return false
    end
    if type(UnitIsPlayer) == "function" then
        local okPlayer, isPlayer = pcall(UnitIsPlayer, unit)
        if okPlayer and not IsSecret(isPlayer) and isPlayer == true then
            return false
        end
    end
    return true
end

-- The client keeps friendly plates off limits to addons inside dungeons and
-- raids, so the friendly NPC styling is skipped there.
local function InProtectedNameplateInstance()
    if type(IsInInstance) ~= "function" then
        return false
    end
    local ok, inside, instanceType = pcall(IsInInstance)
    if not ok or not inside then
        return false
    end
    return instanceType == "party" or instanceType == "raid"
        or instanceType == "arena" or instanceType == "pvp"
end

function Nameplates:IsFriendlyNpcOnlyNameEnabled()
    return self:GetSettings().npcOnlyName ~= false
end

-- True when either nameplate feature is active.
function Nameplates:IsFriendlyPlayerOnlyNameEnabled()
    local value = GetCVarValue("nameplateShowOnlyNameForFriendlyPlayerUnits")
    if value == nil then
        return false
    end
    return tostring(value) == "1" or tostring(value) == "true"
end

function Nameplates:IsPlayerControlledMinion(unit)
    if type(unit) ~= "string" or IsSecret(unit) then
        return false
    end
    if unit == "pet" then
        return true
    end
    if type(UnitIsUnit) == "function" then
        local ok, same = pcall(UnitIsUnit, unit, "pet")
        if ok and same == true and not IsSecret(same) then
            return true
        end
    end
    if type(UnitIsOtherPlayersPet) == "function" then
        local ok, other = pcall(UnitIsOtherPlayersPet, unit)
        if ok and other == true and not IsSecret(other) then
            return true
        end
    end
    return false
end

function Nameplates:IsAnyFeatureEnabled()
    return self:IsEnabled() or self:IsFriendlyNpcOnlyNameEnabled()
end

-- True while a CVar saved when the module was active still has to be restored
-- (for example when it was disabled in combat and the restore had to wait).
function Nameplates:HasPendingCVarRestore()
    local settings = self:GetSettings()
    return settings.originalEnemyCVar ~= nil
        or settings.originalShowAllCVar ~= nil
end

function Nameplates:SetFriendlyNpcOnlyName(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().npcOnlyName = enabled
    self:Refresh()
    if not fromUI and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

-- Friendly NPC plates are tinted with this fixed friendly green.
local FRIENDLY_NAME_COLOR = { 0, 1, 0 }

-- Name-only decoration switch.  Main build: chat-style shadow ON.  A test
-- variant flips this to false (outline stays "none", shadow off).
local NAME_ONLY_SHADOW = true
local NAME_ONLY_SHADOW_ALPHA = 1
-- Name-only font outline: "" (none, main build) or "THINOUTLINE" in the
-- comparison variants.  Never OUTLINE/THICKOUTLINE: they scale badly.
local NAME_ONLY_OUTLINE = ""

-- "Message font" style requested for name-only plates: outline "none" and a
-- normal shadow, like the chat message font (not the thick client nameplate
-- outline).  Used for friendly NPC names/titles first, reusable for all
-- name-only plates later.
local function StripOutlineFlags(flags)
    if type(flags) ~= "string" then
        return ""
    end
    local cleaned = flags:gsub("THICKOUTLINE", ""):gsub("OUTLINE", "")
    cleaned = cleaned:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if NAME_ONLY_OUTLINE ~= "" then
        if cleaned == "" then
            cleaned = NAME_ONLY_OUTLINE
        else
            cleaned = cleaned .. " " .. NAME_ONLY_OUTLINE
        end
    end
    return cleaned
end

local function ApplyMessageTextStyle(fontString)
    if not fontString then
        return
    end
    local shadowX, shadowY = 0, 0
    local shadowA = 0
    if NAME_ONLY_SHADOW then
        shadowX, shadowY = 1, -1
        shadowA = NAME_ONLY_SHADOW_ALPHA
    end
    if type(fontString.SetShadowOffset) == "function" then
        pcall(fontString.SetShadowOffset, fontString, shadowX, shadowY)
    end
    if type(fontString.SetShadowColor) == "function" then
        pcall(fontString.SetShadowColor, fontString, 0, 0, 0, shadowA)
    end
end

-- Speciality line: halfway between poor and white item quality, so it is
-- readable but still visually below the white name/title hierarchy.
local function GetSpecialtyQualityColor()
    local poorR, poorG, poorB = 0.62, 0.62, 0.62
    local whiteR, whiteG, whiteB = 1, 1, 1
    local colors = _G.ITEM_QUALITY_COLORS
    if type(colors) == "table" then
        local poor = colors[0]
        if not poor and type(Enum) == "table" and type(Enum.ItemQuality) == "table" then
            poor = colors[Enum.ItemQuality.Poor]
        end
        if poor and type(poor.r) == "number" and type(poor.g) == "number"
            and type(poor.b) == "number" then
            poorR, poorG, poorB = poor.r, poor.g, poor.b
        end
        local white = colors[1]
        if not white and type(Enum) == "table" and type(Enum.ItemQuality) == "table" then
            white = colors[Enum.ItemQuality.Common]
        end
        if white and type(white.r) == "number" and type(white.g) == "number"
            and type(white.b) == "number" then
            whiteR, whiteG, whiteB = white.r, white.g, white.b
        end
    end
    return (poorR + whiteR) / 2, (poorG + whiteG) / 2, (poorB + whiteB) / 2
end

function Nameplates:GetNpcNameSize()
    local size = tonumber(self:GetSettings().npcNameSize)
    if not size then
        size = NPC_NAME_SIZE_DEFAULT
    end
    size = math.max(NPC_NAME_SIZE_MIN, math.min(NPC_NAME_SIZE_MAX, size))
    return size
end

function Nameplates:SetNpcNameSize(value, fromUI)
    value = tonumber(value) or NPC_NAME_SIZE_DEFAULT
    value = math.max(NPC_NAME_SIZE_MIN, math.min(NPC_NAME_SIZE_MAX, value))
    self:GetSettings().npcNameSize = value
    self:Refresh()
    if not fromUI and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

-- The second tooltip line is the unit's title (its level line has digits and
-- is skipped).  Only fetched when the plate's unit changes.
local function GetUnitTitleText(unit)
    if type(C_TooltipInfo) ~= "table" or type(C_TooltipInfo.GetUnit) ~= "function" then
        return nil
    end
    local ok, data = pcall(C_TooltipInfo.GetUnit, unit)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then
        return nil
    end
    if IsSecret(data) or IsSecret(data.lines) then
        return nil
    end
    local line = data.lines[2]
    if type(line) ~= "table" or IsSecret(line) then
        return nil
    end
    local text = line.leftText
    if type(text) ~= "string" or IsSecret(text) or text == "" then
        return nil
    end
    if text:find("%d") or text:find("%?%?") then
        return nil
    end
    return text
end

-- A nameplate unit token ("nameplate1") is only a slot: the client reuses it
-- for different units over time.  Caching a title (or a styling state) by the
-- token alone therefore leaks one NPC's title onto the next NPC shown in the
-- same slot.  The GUID identifies the actual unit; the name is the fallback
-- for clients without UnitGUID.
local function GetUnitIdentity(unit)
    if type(unit) ~= "string" or unit == "" then
        return nil
    end
    if type(UnitGUID) == "function" then
        local ok, guid = pcall(UnitGUID, unit)
        if ok and type(guid) == "string" and guid ~= ""
            and not IsSecret(guid) then
            return guid
        end
    end
    if type(UnitName) == "function" then
        local ok, name = pcall(UnitName, unit)
        if ok and type(name) == "string" and name ~= ""
            and not IsSecret(name) then
            return name
        end
    end
    return nil
end

-- The speciality line is static: keep it cached by GUID so panning the camera
-- over NPCs that leave and re-enter view does not rebuild a full tooltip for
-- every plate (tooltip data is what made memory/CPU spike while NPCs with a
-- title were around).  Small bounded table, one short string per NPC.  Entries
-- keyed by GUID do not expire: the text is static and the table is capped.
local TITLE_TEXT_CACHE_MAX = 256
-- A burst of new NPCs (looking around a city) would otherwise build one full
-- tooltip per NPC in the same frames.  Cap the tooltip constructions per second
-- and retry the plates that missed the budget on the next nameplate tick.
local TITLE_BUILDS_PER_SECOND = 8
local function TakeTitleBuildBudget()
    local budget = Nameplates.titleBudget
    if budget == nil then
        -- Before the first nameplate ticker runs, do not throttle.
        return true
    end
    if budget <= 0 then
        Nameplates.titleBuildDeferred = true
        return false
    end
    Nameplates.titleBudget = budget - 1
    return true
end
local function GetCachedUnitTitleText(unit)
    local identity = GetUnitIdentity(unit)
    local now = type(GetTime) == "function" and GetTime() or nil
    local key
    if identity ~= nil then
        key = identity
    else
        -- No GUID: cache briefly by token; a nameplate token is reused by the
        -- client for other units.
        key = "token:" .. tostring(unit)
    end
    local cached = Nameplates.titleTextCache[key]
    if cached then
        if identity ~= nil then
            -- GUID-keyed title text is static; do not let it expire.
            return cached.text or nil
        end
        -- Token fallback: keep it short, the token can be reused.
        if not now or not cached.time or (now - cached.time) < 15 then
            return cached.text or nil
        end
    end
    if not TakeTitleBuildBudget() then
        return nil
    end
    local text = GetUnitTitleText(unit)
    Nameplates.titleTextCache[key] = { text = text or false, time = now }
    -- Bound the cache: an NPC title is a small string, so a few hundred
    -- entries are cheap, but the table must not grow without a limit.
    local count, oldestKey, oldestTime = 0, nil, nil
    for cacheKey, entry in pairs(Nameplates.titleTextCache) do
        count = count + 1
        local entryTime = entry.time or 0
        if not oldestTime or entryTime < oldestTime then
            oldestTime, oldestKey = entryTime, cacheKey
        end
    end
    if count > TITLE_TEXT_CACHE_MAX and oldestKey then
        Nameplates.titleTextCache[oldestKey] = nil
    end
    return text
end

function Nameplates:ApplyNameOnlyFont(unitFrame, resize)
    local name = unitFrame and unitFrame.name
    if not name or type(name.GetFont) ~= "function"
        or type(name.SetFont) ~= "function" then
        return
    end
    local saved = self.savedNameFonts[unitFrame]
    if not saved then
        local ok, font, originalSize, flags = pcall(name.GetFont, name)
        if not ok or not font then
            return
        end
        local shadowX, shadowY = 1, -1
        if type(name.GetShadowOffset) == "function" then
            local shadowOK, x, y = pcall(name.GetShadowOffset, name)
            if shadowOK and type(x) == "number" and type(y) == "number" then
                shadowX, shadowY = x, y
            end
        end
        local shadowR, shadowG, shadowB, shadowA = 0, 0, 0, 1
        if type(name.GetShadowColor) == "function" then
            local colorOK, r, g, b, a = pcall(name.GetShadowColor, name)
            if colorOK and type(r) == "number" then
                shadowR, shadowG, shadowB, shadowA = r, g or 0, b or 0, a or 1
            end
        end
        saved = {
            font = font,
            size = originalSize,
            flags = flags,
            shadowX = shadowX,
            shadowY = shadowY,
            shadowR = shadowR,
            shadowG = shadowG,
            shadowB = shadowB,
            shadowA = shadowA,
        }
        self.savedNameFonts[unitFrame] = saved
    end
    if saved.font then
        local size = saved.size or 12
        if resize then
            size = self:GetNpcNameSize()
        end
        pcall(name.SetFont, name, saved.font, size, StripOutlineFlags(saved.flags))
    end
    ApplyMessageTextStyle(name)
end

function Nameplates:ApplyFriendlyNameFont(unitFrame)
    self:ApplyNameOnlyFont(unitFrame, true)
end

function Nameplates:RestoreFriendlyNameFont(unitFrame)
    local saved = unitFrame and self.savedNameFonts[unitFrame]
    if not saved then
        return
    end
    local name = unitFrame.name
    if name and type(name.SetFont) == "function" and saved.font then
        pcall(name.SetFont, name, saved.font, saved.size or 12, saved.flags or "")
    end
    if name and type(name.SetShadowOffset) == "function" then
        pcall(name.SetShadowOffset, name, saved.shadowX or 1, saved.shadowY or -1)
    end
    if name and type(name.SetShadowColor) == "function" then
        pcall(name.SetShadowColor, name, saved.shadowR or 0, saved.shadowG or 0,
            saved.shadowB or 0, saved.shadowA or 1)
    end
    self.savedNameFonts[unitFrame] = nil
end

function Nameplates:GetFriendlyTitleLabel(unitFrame)
    local label = self.titleLabels[unitFrame]
    if label then
        return label
    end
    if not unitFrame or type(unitFrame.CreateFontString) ~= "function" then
        return nil
    end
    local ok, label = pcall(unitFrame.CreateFontString, unitFrame, nil, "OVERLAY")
    if not ok or not label then
        return nil
    end
    pcall(label.SetJustifyH, label, "CENTER")
    pcall(label.SetWordWrap, label, false)
    pcall(label.SetIgnoreParentAlpha, label, true)
    self.titleLabels[unitFrame] = label
    return label
end

function Nameplates:ShowFriendlyTitle(unitFrame, unit)
    local label = self:GetFriendlyTitleLabel(unitFrame)
    if not label then
        return
    end
    local name = unitFrame.name
    if not name then
        pcall(label.Hide, label)
        return
    end
    local title = GetCachedUnitTitleText(unit)
    if not title then
        pcall(label.Hide, label)
        return
    end
    -- Same message-font decoration as the name (no outline, shadow on), 20 %
    -- smaller than the configured NPC name size.
    local font
    if type(name.GetFont) == "function" then
        local ok, nameFont = pcall(name.GetFont, name)
        if ok then
            font = nameFont
        end
    end
    local size = self:GetNpcNameSize() * 0.8
    if size < 5 then
        size = 5
    end
    if font and type(label.SetFont) == "function" then
        pcall(label.SetFont, label, font, size, NAME_ONLY_OUTLINE)
    end
    ApplyMessageTextStyle(label)
    local specR, specG, specB = GetSpecialtyQualityColor()
    pcall(label.SetTextColor, label, specR, specG, specB)

    -- Centred under the name and close to it.
    pcall(label.SetJustifyH, label, "CENTER")
    pcall(label.ClearAllPoints, label)
    pcall(label.SetPoint, label, "TOP", name, "BOTTOM", 0, -2)
    pcall(label.SetText, label, title)
    pcall(label.Show, label)
end

function Nameplates:HideFriendlyTitle(unitFrame)
    local label = unitFrame and self.titleLabels[unitFrame]
    if label and type(label.Hide) == "function" then
        pcall(label.Hide, label)
    end
end

-- The four CVars the Blizzard "NPC Names" dropdown writes.  Reading them
-- directly makes neutral NPCs follow the player's choice instead of being
-- treated as hostile by the unit-name API.
local NPC_NAME_CVARS = {
    all = "UnitNameNPC",
    quest = "UnitNameFriendlySpecialNPCName",
    hostile = "UnitNameHostleNPC",
    interactive = "UnitNameInteractiveNPC",
}
local function ReadNpcNameCvar(name)
    local value = GetCVarValue(name)
    if value == nil then
        return nil
    end
    return tostring(value) == "1"
end

local function UnitIsPlayerUnit(unit)
    if type(UnitIsPlayer) ~= "function" then
        return nil
    end
    local ok, isPlayer = pcall(UnitIsPlayer, unit)
    if not ok or type(isPlayer) ~= "boolean" or IsSecret(isPlayer) then
        return nil
    end
    return isPlayer
end

-- HOSTILE_REACTION_MAX: 3 = unfriendly; 4 = neutral.  A neutral NPC is not
-- "hostile" for the NPC Names dropdown, which is the whole point of the fix.
local HOSTILE_REACTION_MAX = 3

local function UnitIsHostileNpc(unit)
    if type(UnitReaction) ~= "function" then
        return nil
    end
    local ok, reaction = pcall(UnitReaction, unit, "player")
    if not ok or type(reaction) ~= "number" or IsSecret(reaction) then
        return nil
    end
    return reaction <= HOSTILE_REACTION_MAX
end

local function UnitHasOwnNameRule(unit)
    local check = type(UnitPlayerControlled) == "function" and UnitPlayerControlled or nil
    if not check then
        -- Unknown client: let the client decide.
        return nil
    end
    local ok, value = pcall(check, unit)
    if ok and type(value) == "boolean" and not IsSecret(value) then
        return value
    end
    return nil
end

local function UnitIsInteractiveNpc(unit)
    if type(UnitIsInteractable) ~= "function" then
        return nil
    end
    local ok, interactable = pcall(UnitIsInteractable, unit)
    if not ok or type(interactable) ~= "boolean" or IsSecret(interactable) then
        return nil
    end
    return interactable
end

-- Cheap quest check for the name rule (no tooltip construction).
local function UnitIsQuestRelatedFast(unit)
    local known = false
    if type(C_QuestLog) == "table"
        and type(C_QuestLog.UnitIsRelatedToActiveQuest) == "function" then
        local ok, related = pcall(C_QuestLog.UnitIsRelatedToActiveQuest, unit)
        if ok and type(related) == "boolean" and not IsSecret(related) then
            known = true
            if related then
                return true
            end
        else
            return nil
        end
    end
    if type(UnitIsQuestBoss) == "function" then
        local ok, isBoss = pcall(UnitIsQuestBoss, unit)
        if ok and not IsSecret(isBoss) then
            known = true
            if isBoss == true then
                return true
            end
        else
            return nil
        end
    end
    if known then
        return false
    end
    return nil
end

-- Tooltip scan for the shared quest rule: catches quest givers whose quest is
-- available but not accepted, and kill/loot objectives the fast API misses on
-- this client.
local function UnitHasQuestTooltipLine(unit)
    if type(C_TooltipInfo) ~= "table" or type(C_TooltipInfo.GetUnit) ~= "function" then
        return nil
    end
    local ok, data = pcall(C_TooltipInfo.GetUnit, unit)
    if not ok or type(data) ~= "table" or IsSecret(data)
        or type(data.lines) ~= "table" or IsSecret(data.lines) then
        return nil
    end
    for lineIndex = 1, #data.lines do
        local line = data.lines[lineIndex]
        if type(line) == "table" and not IsSecret(line) then
            local lineType = line.type
            if not IsSecret(lineType) and lineType ~= nil
                and TOOLTIP_QUEST_LINE[lineType] then
                return true
            end
            -- Numeric objective progress is unique to quest objective lines;
            -- use it when a client reports the line type differently.  The
            -- field can be present as 0 on ordinary tooltip lines in this
            -- client, so it only counts when it is greater than zero; treating
            -- 0 as quest evidence made every nearby enemy plate look like a
            -- quest objective.
            local required = line.numRequired
            if type(required) == "number" and not IsSecret(required)
                and required > 0 then
                return true
            end
        end
    end
    return false
end

-- Quest detection shared by the NPC name rule and by the plate visibility
-- rule (a quest mob must keep its whole plate, not only the name).  The fast
-- client API is not enough on this build: UnitIsRelatedToActiveQuest returns
-- false for some kill/loot objectives, so a false answer is followed by the
-- native tooltip lines.  When the unit identity is available the result is
-- cached by GUID (static between quest events; quest events clear it) so
-- re-entering nameplates do not rebuild the tooltip; tokens are the fallback.
local QUEST_CACHE_MAX = 512
local function IsQuestRelatedUnit(unit)
    local now = type(GetTime) == "function" and GetTime() or nil
    local identity = GetUnitIdentity(unit)
    if identity ~= nil then
        local cached = Nameplates.questCache[identity]
        if cached then
            -- The relation only changes on quest events, which clear the
            -- cache; a timer would just rebuild every plate's tooltip later.
            return cached.quest
        end
    else
        local cached = Nameplates.nameRuleCache[unit]
        if cached and (not now or not cached.time or (now - cached.time) < 30)
            and cached.identity == identity then
            return cached.quest
        end
    end
    local quest = UnitIsQuestRelatedFast(unit)
    if quest ~= true then
        -- The fast API answered "no" (or could not answer): scan the tooltip
        -- for the native quest title/objective lines before trusting it.  A
        -- nil tooltip answer keeps the fast answer instead of losing it.
        local tooltipQuest = UnitHasQuestTooltipLine(unit)
        if tooltipQuest ~= nil then
            quest = tooltipQuest
        end
    end
    if identity ~= nil then
        Nameplates.questCache[identity] = { quest = quest, time = now }
        local count, oldestKey, oldestTime = 0, nil, nil
        for cacheKey, entry in pairs(Nameplates.questCache) do
            count = count + 1
            local entryTime = entry.time or 0
            if not oldestTime or entryTime < oldestTime then
                oldestTime, oldestKey = entryTime, cacheKey
            end
        end
        if count > QUEST_CACHE_MAX and oldestKey then
            Nameplates.questCache[oldestKey] = nil
        end
    else
        Nameplates.nameRuleCache[unit] = {
            quest = quest,
            time = now,
            identity = identity,
        }
    end
    return quest
end

local function ShouldShowNpcNameByOption(unit)
    local flags = Nameplates.npcCvarCache
    if flags == nil then
        local all = ReadNpcNameCvar(NPC_NAME_CVARS.all)
        local quest = ReadNpcNameCvar(NPC_NAME_CVARS.quest)
        local hostile = ReadNpcNameCvar(NPC_NAME_CVARS.hostile)
        local interactive = ReadNpcNameCvar(NPC_NAME_CVARS.interactive)
        if all == nil and quest == nil and hostile == nil and interactive == nil then
            Nameplates.npcCvarCache = false
            return nil
        end
        flags = {
            all = all,
            quest = quest,
            hostile = hostile,
            interactive = interactive,
        }
        Nameplates.npcCvarCache = flags
    elseif flags == false then
        return nil
    end

    if flags.all == nil or flags.quest == nil
        or flags.hostile == nil or flags.interactive == nil then
        -- At least one dropdown CVar is unavailable: let the client decide.
        return nil
    end
    if flags.all == true then
        return true
    end
    local isHostile = UnitIsHostileNpc(unit)
    if isHostile == nil then
        return nil
    end
    if flags.hostile == true and isHostile then
        return true
    end
    if flags.quest == true then
        local isQuest = IsQuestRelatedUnit(unit)
        if isQuest == nil then
            return nil
        end
        if isQuest then
            return true
        end
    end
    if flags.interactive == true then
        local isInteractive = UnitIsInteractiveNpc(unit)
        if isInteractive == nil then
            return nil
        end
        if isInteractive then
            return true
        end
    end
    return false
end

-- The client's own decision (UnitShouldDisplayName).  Used for players and for
-- friendly plates (pets/guardians/totems/friendly NPCs), whose names are
-- governed by their own CVars (UnitNameFriendlyPetName, ...), not by the
-- four "NPC Names" dropdown CVars.
local function ClientShouldDisplayName(unit)
    if type(UnitShouldDisplayName) ~= "function" then
        return true
    end
    local ok, should = pcall(UnitShouldDisplayName, unit)
    if not ok or type(should) ~= "boolean" or IsSecret(should) then
        return true
    end
    return should
end

-- Enemy-side name-only plates: NPC Names dropdown CVars (so neutral NPCs obey
-- the player's choice).  Friendly plates never use this rule.
local function ShouldDisplayNativeName(unit)
    local isPlayer = UnitIsPlayerUnit(unit)
    if isPlayer == nil or isPlayer == true then
        return ClientShouldDisplayName(unit)
    end
    local ownRule = UnitHasOwnNameRule(unit)
    if ownRule ~= false then
        return ClientShouldDisplayName(unit)
    end
    local allowed = ShouldShowNpcNameByOption(unit)
    if allowed ~= nil then
        return allowed
    end
    return ClientShouldDisplayName(unit)
end

function Nameplates:UnitInCombat(unit)
    if type(UnitAffectingCombat) == "function" then
        local ok, inCombat = pcall(UnitAffectingCombat, unit)
        if ok and type(inCombat) == "boolean" and not IsSecret(inCombat) then
            return inCombat
        end
    end
    return false
end

function Nameplates:IsTargetUnit(unit)
    if type(UnitIsUnit) == "function" then
        local ok, isTarget = pcall(UnitIsUnit, unit, "target")
        if ok and not IsSecret(isTarget) and isTarget == true then
            return true
        end
    end
    return false
end

-- What the module should do with a plate: true keeps the whole plate, false
-- keeps only the name the client draws for the unit, nil leaves the plate
-- completely alone.  Friendly and neutral plates (and every plate while the
-- feature is off) are left to the client; enemy plates are shown whole for
-- the player's current target, for units already in combat (whoever they are
-- fighting) and for units related to an active quest (kill/loot/interaction).
function Nameplates:ShouldShowPlate(plate)
    if not plate then
        return nil
    end
    local unit = plate.namePlateUnitToken or plate.unitToken
    if type(unit) ~= "string" or IsSecret(unit) then
        return nil
    end
    if not self:IsEnemyUnit(unit) then
        if InProtectedNameplateInstance() then
            return nil
        end
        if not self:IsFriendlyNpcUnit(unit) then
            -- Friendly players are owned by the client's Friendly Player
            -- nameplate options.
            return nil
        end
        if self:IsPlayerControlledMinion(unit) then
            -- Hunter pets/other player pets obey "Only Show Names" from the
            -- client's Friendly Player nameplate options, in and out of combat.
            if self:IsFriendlyPlayerOnlyNameEnabled() then
                return "friendlyName"
            end
            return nil
        end
        if not self:IsFriendlyNpcOnlyNameEnabled() then
            return nil
        end
        -- Friendly NPCs keep the full bar only while the NPC itself is in
        -- combat; the player being in combat no longer promotes every NPC.
        if self:UnitInCombat(unit) then
            return nil
        end
        return "friendlyName"
    end
    if not self:IsEnabled() then
        return true
    end
    -- Per-unit rule, in and out of combat: only the current target, units in
    -- combat (with us or anyone else) and active quest objectives keep the
    -- whole plate.  Everything else keeps only the client-drawn name (NPC
    -- Names rules).  The old global PlayerInCombat() shortcut made every
    -- surrounding enemy plate appear while the player fought a quest mob.
    if self:UnitInCombat(unit) then
        return true
    end
    if self:IsTargetUnit(unit) then
        return true
    end
    if IsQuestRelatedUnit(unit) then
        return true
    end
    return false
end

function Nameplates:EnsurePlateHooks(plate)
    if PlayerInCombat() or self.hookedPlates[plate]
        or type(plate.HookScript) ~= "function" then
        return
    end
    -- The hook belongs to the pooled plate frame, not to the temporary record:
    -- keeping the flag on the record installed a new handler on every reuse.
    self.hookedPlates[plate] = true
    pcall(plate.HookScript, plate, "OnShow", function(shownPlate)
        -- The nameplate driver may show a plate again after we styled it;
        -- reapply the state it should have right now.
        if not Nameplates:IsEnabled() then
            return
        end
        local shownRecord = Nameplates.plateRecords[shownPlate]
        if shownRecord then
            shownRecord.forceReapply = true
        end
        Nameplates:ApplyPlate(shownPlate)
    end)
end

-- Non-qualifying enemy plates keep only the name the client draws: the chrome
-- parts go to alpha 0 and the name fontstring is left untouched (hidden only
-- when the game's NPC Names option gives the unit no name).  plate:Hide() is
-- never called, because nameplates are pooled/protected frames and the client
-- must keep ownership; only alpha is changed.  Writing the frame's own fields
-- would taint it and the client's next layout pass would fail on restricted
-- regions.

local PLATE_CHROME_PARTS = {
    "HealthBarsContainer", "CastBarsContainer", "AurasFrame",
    "ClassificationFrame", "RaidTargetFrame", "PlayerLevelDiffFrame",
    "LevelFrame", "SoftTargetFrame", "selectionHighlight", "behindCameraIcon",
    -- Direct bar/background fields on clients that do not wrap them in the
    -- containers above.  Missing fields are skipped by SavePlateAlphas.
    "HealthBar", "healthBar", "PowerBar", "powerBar",
    "Background", "BackgroundTexture", "border", "Border", "glow", "Glow",
}

-- The Blizzard unit frames are pooled separately from the plates: a frame
-- styled as a name for one unit can later be handed to another plate (a
-- friendly player, for example).  The saved alphas therefore belong to the
-- unit frame itself, not to the plate record, or the next unit would inherit
-- the invisible pieces.
function Nameplates:HidePlateName(unitFrame)
    local name = unitFrame and unitFrame.name
    if name and type(name.SetAlpha) == "function" then
        pcall(name.SetAlpha, name, 0)
    end
end

function Nameplates:SavePlateAlphas(unitFrame)
    if not unitFrame or self.savedAlphas[unitFrame] then
        return
    end
    local saved = {}
    for partIndex = 1, #PLATE_CHROME_PARTS do
        local key = PLATE_CHROME_PARTS[partIndex]
        local part = unitFrame[key]
        if part and type(part.GetAlpha) == "function" then
            local ok, alpha = pcall(part.GetAlpha, part)
            saved[key] = ok and alpha or 1
        end
    end
    if unitFrame.name and type(unitFrame.name.GetAlpha) == "function" then
        local ok, alpha = pcall(unitFrame.name.GetAlpha, unitFrame.name)
        saved.name = ok and alpha or 1
    end
    self.savedAlphas[unitFrame] = saved
end

-- mode: "restore" (put every piece back), "name" (hide the chrome, keep the
-- client's name) or "hidden" (hide everything, name included).
function Nameplates:ApplyPlateAlphas(unitFrame, mode)
    local saved = unitFrame and self.savedAlphas[unitFrame]
    if not saved then
        return
    end
    local hideName = mode == "hidden"
    for key, alpha in pairs(saved) do
        local part = unitFrame[key]
        if part and type(part.SetAlpha) == "function" then
            local value = 0
            if mode == "restore" or (key == "name" and not hideName) then
                value = alpha
            end
            pcall(part.SetAlpha, part, value)
        end
    end
end

function Nameplates:RestorePlateAlphas(unitFrame)
    if not unitFrame or not self.savedAlphas[unitFrame] then
        return
    end
    self:ApplyPlateAlphas(unitFrame, "restore")
    self.savedAlphas[unitFrame] = nil
end

-- Player nameplates are coloured by the client itself (class colour for the
-- player, including the late update when the class/name cache arrives).  The
-- addon must not cache or re-apply a colour there: a white placeholder cached
-- while the class was unknown would be re-applied after every client repaint
-- and pin the name white until the next forced reapply.
local function UnitUsesPlayerNameColor(unit)
    if type(unit) ~= "string" or IsSecret(unit) then
        return false
    end
    local isPlayer = UnitIsPlayerUnit(unit)
    if isPlayer == true then
        return true
    end
    if type(UnitTreatAsPlayerForDisplay) == "function" then
        local ok, treated = pcall(UnitTreatAsPlayerForDisplay, unit)
        if ok and treated == true and not IsSecret(treated) then
            return true
        end
    end
    return false
end

-- Drops the name-colour state without writing a colour (used for player
-- plates, whose colours belong to the client).
function Nameplates:ClearPlateNameColor(unitFrame)
    if unitFrame then
        self.nameOnlyColors[unitFrame] = nil
        self.savedNameColors[unitFrame] = nil
    end
end

-- The client's nameplate styles draw the unit name in white; the NPC name the
-- game shows outside nameplates is coloured by reaction.  While a plate is
-- kept as a name the client's own name text is tinted with the reaction
-- colour (hostile red, unfriendly orange), and the original colour is put
-- back when the whole plate comes back.  No name text is created.
function Nameplates:ApplyPlateNameColor(unitFrame, unit, fixedR, fixedG, fixedB)
    local name = unitFrame and unitFrame.name
    if not name or type(name.SetVertexColor) ~= "function" then
        return
    end
    if UnitUsesPlayerNameColor(unit) then
        -- The client owns player name colours; never fight its class colour.
        self:ClearPlateNameColor(unitFrame)
        return
    end
    if self.savedNameColors[unitFrame] == nil then
        local saved = { 1, 1, 1, 1 }
        if type(name.GetTextColor) == "function" then
            local ok, r, g, b, a = pcall(name.GetTextColor, name)
            if ok and type(r) == "number" and type(g) == "number"
                and type(b) == "number" then
                saved = { r, g, b, a or 1 }
            end
        end
        self.savedNameColors[unitFrame] = saved
    end
    local r, g, b = 1, 0, 0
    if fixedR then
        r, g, b = fixedR, fixedG, fixedB
    elseif type(UnitSelectionColor) == "function" then
        local ok, cr, cg, cb = pcall(UnitSelectionColor, unit)
        if ok and type(cr) == "number" and type(cg) == "number"
            and type(cb) == "number"
            and not IsSecret(cr) and not IsSecret(cg) and not IsSecret(cb) then
            r, g, b = cr, cg, cb
        end
    end
    self.nameOnlyColors[unitFrame] = { r, g, b }
    pcall(name.SetVertexColor, name, r, g, b)
end

function Nameplates:RestorePlateNameColor(unitFrame)
    if unitFrame then
        self.nameOnlyColors[unitFrame] = nil
    end
    local saved = unitFrame and self.savedNameColors[unitFrame]
    if not saved then
        return
    end
    local name = unitFrame.name
    if name and type(name.SetVertexColor) == "function" then
        pcall(name.SetVertexColor, name, saved[1], saved[2], saved[3])
    end
    self.savedNameColors[unitFrame] = nil
end

-- Restores the colour for NPC plates, but leaves player plates entirely to the
-- client (and drops our cached colour without writing anything).
function Nameplates:ResetPlateNameColor(unitFrame, unit)
    if UnitUsesPlayerNameColor(unit) then
        self:ClearPlateNameColor(unitFrame)
    else
        self:RestorePlateNameColor(unitFrame)
    end
end

-- The client repaints the name text (white for the current nameplate styles)
-- every time it updates it; re-apply the reaction colour right after, so the
-- name never flashes white before turning red/orange.  Player plates are
-- skipped: the client applies the class colour (which can arrive late) and the
-- hook must not override it with a cached placeholder.
if type(CompactUnitFrame_UpdateName) == "function"
    and type(hooksecurefunc) == "function" then
    pcall(hooksecurefunc, "CompactUnitFrame_UpdateName", function(frame)
        if not frame or not frame.name then
            return
        end
        -- Fast path: most plates have no cached name-only colour, so do not
        -- spend an UnitIsPlayer call on every name update of every plate.
        local color = Nameplates.nameOnlyColors[frame]
        if not color then
            return
        end
        local unit = frame.unit or frame.displayedUnit
        if not unit and type(frame.GetParent) == "function" then
            local ok, plate = pcall(frame.GetParent, frame)
            if ok and plate then
                unit = plate.namePlateUnitToken or plate.unitToken
            end
        end
        if UnitUsesPlayerNameColor(unit) then
            return
        end
        pcall(frame.name.SetVertexColor, frame.name, color[1], color[2], color[3])
    end)
end

-- Keeps a non-qualifying enemy plate as the name the client draws for the
-- unit: chrome goes to alpha 0, the name fontstring is left untouched (and
-- hidden only when the game's NPC Names option gives the unit no name).
function Nameplates:ShowPlateAsName(plate)
    local unitFrame = plate.UnitFrame
    if not unitFrame then
        return
    end
    self:RestoreFriendlyNameFont(unitFrame)
    self:HideFriendlyTitle(unitFrame)
    local unit = plate.namePlateUnitToken or plate.unitToken
    self:SavePlateAlphas(unitFrame)
    self:ApplyPlateAlphas(unitFrame, "name")
    if ShouldDisplayNativeName(unit) then
        self:ApplyPlateNameColor(unitFrame, unit)
        self:ApplyNameOnlyFont(unitFrame, true)
    else
        -- The game's "NPC Names" option gives this unit no name: hide it.
        self:HidePlateName(unitFrame)
        self:ResetPlateNameColor(unitFrame, unit)
    end
end

-- Friendly NPC plate: every piece but the client's own name text hidden, the
-- name tinted friendly-green (the player name-only look, in green).
function Nameplates:ShowPlateAsFriendlyNpcName(plate)
    local unitFrame = plate.UnitFrame
    if not unitFrame then
        return
    end
    local unit = plate.namePlateUnitToken or plate.unitToken
    self:SavePlateAlphas(unitFrame)
    if not ClientShouldDisplayName(unit) then
        -- The game's "NPC Names" option gives this unit no name: hide the whole
        -- plate, exactly like the non-qualifying enemy plates.
        self:RestoreFriendlyNameFont(unitFrame)
        self:HideFriendlyTitle(unitFrame)
        self:ResetPlateNameColor(unitFrame, unit)
        self:ApplyPlateAlphas(unitFrame, "hidden")
        return
    end
    self:ApplyPlateAlphas(unitFrame, "name")
    self:ApplyFriendlyNameFont(unitFrame)
    self:ApplyPlateNameColor(unitFrame, unit,
        FRIENDLY_NAME_COLOR[1], FRIENDLY_NAME_COLOR[2], FRIENDLY_NAME_COLOR[3])
    self:ShowFriendlyTitle(unitFrame, unit)
end

function Nameplates:ShowPlate(plate)
    local unit = plate.namePlateUnitToken or plate.unitToken
    self:RestorePlateAlphas(plate.UnitFrame)
    self:ResetPlateNameColor(plate.UnitFrame, unit)
    self:RestoreFriendlyNameFont(plate.UnitFrame)
    self:HideFriendlyTitle(plate.UnitFrame)
    if not PlayerInCombat() and type(plate.Show) == "function" then
        pcall(plate.Show, plate)
    end
end

function Nameplates:ApplyPlate(plate)
    if not plate then
        return
    end
    local record = self.plateRecords[plate]
    if not record then
        record = {}
        self.plateRecords[plate] = record
    end
    self:EnsurePlateHooks(plate)
    local rawUnit = plate.namePlateUnitToken or plate.unitToken
    local unit = (type(rawUnit) == "string" and not IsSecret(rawUnit)) and rawUnit or nil
    local unitIdentity = GetUnitIdentity(unit)
    local shouldShow = self:ShouldShowPlate(plate)
    local state
    local sizeKey
    if shouldShow == "friendlyName" then
        state = "friendlyName"
        sizeKey = self:GetNpcNameSize()
        state = state .. (ClientShouldDisplayName(unit) and ":names" or ":nonames")
    elseif shouldShow == nil then
        state = "unmanaged"
    elseif shouldShow then
        state = "full"
    else
        state = "nameOnly"
        state = state .. (ShouldDisplayNativeName(unit) and ":names" or ":nonames")
    end
    if record.appliedState == state and record.appliedUnit == unit
        and record.appliedIdentity == unitIdentity
        and record.appliedSize == sizeKey and not record.forceReapply then
        return
    end

    if shouldShow == "friendlyName" then
        self:ShowPlateAsFriendlyNpcName(plate)
    elseif shouldShow == nil then
        self:RestorePlateAlphas(plate.UnitFrame)
        self:ResetPlateNameColor(plate.UnitFrame, unit)
        -- Friendly player plates are managed by the client (bars/chrome); the
        -- name decoration still belongs to the same "message font" family the
        -- user asked for on name-only plates.
        if UnitIsPlayerUnit(unit) == true
            and (self:IsEnabled() or self:IsFriendlyNpcOnlyNameEnabled()) then
            self:ApplyNameOnlyFont(plate.UnitFrame, true)
        else
            self:RestoreFriendlyNameFont(plate.UnitFrame)
        end
        self:HideFriendlyTitle(plate.UnitFrame)
    elseif shouldShow then
        self:ShowPlate(plate)
    else
        self:ShowPlateAsName(plate)
    end

    record.appliedState = state
    record.appliedUnit = unit
    record.appliedIdentity = unitIdentity
    record.appliedSize = sizeKey
    record.forceReapply = false
end

-- Drops a record for a plate the client has taken away.
function Nameplates:DropPlateRecord(plate)
    if not plate then
        return
    end
    self.plateRecords[plate] = nil
end

function Nameplates:RefreshCurrent(force)
    if PlayerInCombat() and not force then
        return
    end
    if not self:IsEnabled() and not self:IsFriendlyNpcOnlyNameEnabled() then
        return
    end
    -- Never write the nameplate CVars in combat, even on the forced path used
    -- by PLAYER_REGEN_DISABLED.
    if self:IsEnabled() and not PlayerInCombat() then
        self:EnsureShowAllCVar()
    end

    local applied = {}
    local plates = self:GetNamePlates()
    if plates then
        for plateIndex = 1, #plates do
            local plate = plates[plateIndex]
            applied[plate] = true
            self:ApplyPlate(plate)
        end
    end

    -- The client may hide a plate (the engine itself only shows some of
    -- them), and a hidden plate is not returned by GetNamePlates(): revisit
    -- every plate already tracked so a unit that enters combat, becomes a
    -- quest objective or becomes the target still shows.  Records of plates
    -- the client has taken away are dropped so a recycled plate starts clean.
    local tracked = {}
    for plate in pairs(self.plateRecords) do
        tracked[#tracked + 1] = plate
    end
    for plateIndex = 1, #tracked do
        local plate = tracked[plateIndex]
        if self:IsPlateActive(plate) then
            if not applied[plate] then
                self:ApplyPlate(plate)
            end
        else
            self:DropPlateRecord(plate)
        end
    end
end

function Nameplates:ShowAllPlates()
    local applied = {}
    local plates = self:GetNamePlates()
    if plates then
        for plateIndex = 1, #plates do
            local plate = plates[plateIndex]
            applied[plate] = true
            self:ApplyPlate(plate)
        end
    end
    local tracked = {}
    for plate in pairs(self.plateRecords) do
        tracked[#tracked + 1] = plate
    end
    for plateIndex = 1, #tracked do
        local plate = tracked[plateIndex]
        if plate and self.plateRecords[plate] then
            if PlayerInCombat() or self:IsPlateActive(plate) then
                if not applied[plate] then
                    self:ApplyPlate(plate)
                end
            else
                self:DropPlateRecord(plate)
            end
        end
    end
end

function Nameplates:MarkPlateForReapply(unit)
    local plate = self:GetPlateForUnit(unit)
    local record = plate and self.plateRecords[plate]
    if record then
        record.forceReapply = true
    end
end

function Nameplates:ForceReapplyAll()
    for _, record in pairs(self.plateRecords) do
        record.forceReapply = true
    end
    self:RequestRefresh()
end

function Nameplates:InvalidateNameRuleCache(unit)
    if type(unit) == "string" and not IsSecret(unit) then
        self.nameRuleCache[unit] = nil
        return
    end
    self.nameRuleCache = {}
    self.questCache = {}
    self.npcCvarCache = nil
end

local nameplatesRefreshQueued = false
function Nameplates:RequestRefresh(unit)
    -- Only the named unit's cache can be stale.  Clearing the whole quest
    -- cache on every target change rebuilt a tooltip for every enemy plate and
    -- was a noticeable CPU spike; quest events invalidate the full cache.
    if unit ~= nil then
        self:InvalidateNameRuleCache(unit)
    end
    if nameplatesRefreshQueued then
        return
    end
    nameplatesRefreshQueued = true
    local function finish()
        nameplatesRefreshQueued = false
        Nameplates:RefreshCurrent()
    end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        local ok = pcall(C_Timer.After, 0, finish)
        if not ok then
            finish()
        end
    else
        finish()
    end
end

function Nameplates:Refresh()
    if PlayerInCombat() then
        return
    end
    -- Nothing to apply, restore or invalidate while both features are off and
    -- no CVar restore is waiting.
    if not self:IsAnyFeatureEnabled() and not self:HasPendingCVarRestore() then
        return
    end
    self:InvalidateNameRuleCache()
    self:RestoreLegacyHostileNameCVar()
    if not self:IsEnabled() then
        self:RestoreOriginalCVar()
        if not PlayerInCombat() and self:IsFriendlyNpcOnlyNameEnabled() then
            self:RefreshCurrent()
        else
            self:ShowAllPlates()
        end
        return
    end
    self:StoreOriginalCVar()
    self:EnsureShowAllCVar()
    self:RefreshCurrent()
end

function Nameplates:OnPlateAdded(unit)
    local plate = self:GetPlateForUnit(unit)
    if not plate then
        return
    end
    -- The quest cache validates the unit identity when it is read, so a reused
    -- token is already detected; only clear it when there is no GUID to check
    -- against.  Unconditional clears rebuilt a tooltip on every plate add.
    if type(unit) == "string" and not IsSecret(unit)
        and GetUnitIdentity(unit) == nil then
        self.nameRuleCache[unit] = nil
    end
    -- The client reuses nameplate frames and unit tokens for other units; the
    -- per-plate styling record must not survive the reuse.
    local record = self.plateRecords[plate]
    if record then
        record.forceReapply = true
    end
    -- A new plate may reuse a pooled frame left hidden (alpha 0) before
    -- combat.  Do not simply restore every piece: re-evaluate the per-unit
    -- rule so a non-qualifying mob stays hidden while the player is in combat.
    if PlayerInCombat() then
        self:ApplyPlate(plate)
        return
    end
    if not self:IsEnabled() and not self:IsFriendlyNpcOnlyNameEnabled() then
        -- Give a pooled unit frame its pieces and name colour back even with
        -- the module off.
        self:RestorePlateAlphas(plate.UnitFrame)
        self:ResetPlateNameColor(plate.UnitFrame, unit)
        self:RestoreFriendlyNameFont(plate.UnitFrame)
        self:HideFriendlyTitle(plate.UnitFrame)
        return
    end
    self:ApplyPlate(plate)
end

function Nameplates:OnPlateRemoved(unit)
    if type(unit) == "string" and not IsSecret(unit)
        and GetUnitIdentity(unit) == nil then
        self.nameRuleCache[unit] = nil
    end
    local plate = self:GetPlateForUnit(unit)
    if plate then
        self:DropPlateRecord(plate)
    end
end

function Nameplates:OnCombatStart()
    if self:IsEnabled() or self:IsFriendlyNpcOnlyNameEnabled() then
        -- Do not restore every plate: apply the per-unit rule once at the
        -- combat transition (alpha-only writes).  The normal ticker still
        -- stops during combat to avoid per-second plate sweeps.  Force the
        -- apply because the client may have reset the plate alphas when the
        -- combat state changed, while the record still says "hidden".
        for _, record in pairs(self.plateRecords) do
            record.forceReapply = true
        end
        self:RefreshCurrent(true)
    end
end

function Nameplates:OnCombatEnd()
    -- Keep the quest cache across fights: the quest relation did not change,
    -- and clearing it rebuilt a tooltip for every enemy plate after combat.
    self:RestoreLegacyHostileNameCVar()
    if not self:IsEnabled() and not self:IsFriendlyNpcOnlyNameEnabled() then
        self:RestoreOriginalCVar()
        self:ShowAllPlates()
        return
    end
    -- The client can reset plate alphas on the combat transition; force the
    -- per-unit rule again instead of trusting the cached record state.
    for _, record in pairs(self.plateRecords) do
        record.forceReapply = true
    end
    self:RefreshCurrent()
end

function Nameplates:SetEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().onlyInCombat = enabled
    self:Refresh()
    if not fromUI and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function Nameplates:ResetDefaults()
    self:GetSettings().onlyInCombat = DEFAULTS.modules.nameplates.onlyInCombat
    self:GetSettings().npcOnlyName = DEFAULTS.modules.nameplates.npcOnlyName
    self:GetSettings().npcNameSize = DEFAULTS.modules.nameplates.npcNameSize
    self:Refresh()
end

-- Low-frequency safety net: catches units that enter combat and quests that
-- are accepted/updated.  When both nameplate features are off it does nothing:
-- the CVar restore after disabling runs from SetEnabled/OnCombatEnd, not once
-- per second (a SetCVar retry every tick was a measurable spike).
local function RunNameplatesTicker()
    if not MC.initialized then
        return
    end
    if not Nameplates:IsEnabled() and not Nameplates:IsFriendlyNpcOnlyNameEnabled() then
        return
    end
    -- Refill the title tooltip budget, and retry the plates whose title had to
    -- wait, so a burst of new NPCs resolves over a few seconds instead of
    -- building every tooltip in the same frame.
    Nameplates.titleBudget = TITLE_BUILDS_PER_SECOND
    local retryTitles = Nameplates.titleBuildDeferred
    Nameplates.titleBuildDeferred = nil
    if PlayerInCombat() then
        return
    end
    if retryTitles then
        Nameplates:ForceReapplyAll()
    end
    Nameplates:RefreshCurrent()
end

if type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
    C_Timer.NewTicker(1, RunNameplatesTicker)
else
    local nameplatesTicker = CreateFrame("Frame")
    nameplatesTicker:Hide()
    local nameplatesTickerElapsed = 0
    nameplatesTicker:SetScript("OnUpdate", function(_, elapsed)
        nameplatesTickerElapsed = nameplatesTickerElapsed + (elapsed or 0)
        if nameplatesTickerElapsed < 1 then
            return
        end
        nameplatesTickerElapsed = 0
        RunNameplatesTicker()
    end)
    nameplatesTicker:Show()
end

----------------------------------------------------------------------------
-- Submodule: Quests
----------------------------------------------------------------------------
-- Marks PvP, Raid and Group/Elite quests in Blizzard's quest window with the
-- game's own icons.  Only the visible title text is decorated; no quest data
-- or client setting is changed.  Group/Elite reuse the Heroic white skull
-- because Forever has no Heroic content.  Breadcrumb warnings are read from
-- AllTheThings at runtime; without ATT the option is disabled (no fallback).
----------------------------------------------------------------------------

local QuestMarks = {
    key = "questMarks",
    name = "Quests",
    description = "Marks PvP, Raid and Group/Elite quests, plus AllTheThings breadcrumb warnings, with the game's own icons.",
}

function QuestMarks:GetSettings()
    return GetModuleSettings(self.key)
end

function QuestMarks:IsEnabled()
    local enabled = self:GetSettings().enabled
    if type(enabled) == "boolean" then
        return enabled
    end
    return true
end

-- Fallback for clients whose quest DB does not tag the old battleground quests
-- as PvP.  Localized titles still contain the battleground name.
local PVP_TITLE_WORDS = {
    "warsong gulch", "arathi basin", "alterac valley", "eye of the storm",
    "strand of the ancients", "isle of conquest", "battle for gilneas",
    "twin peaks", "silvershard mines", "temple of kotmogu", "deepwind gorge",
    "seething shore", "vanquish the invaders", "quell the silverwing",
    "battle of warsong gulch", "mark of honor", "talismans of merit",
}

-- Quest type atlas/fallback.  PvP is the crossed-swords icon, Raid the green
-- icon, and Group/Elite reuse the Heroic white skull because Forever has no
-- Heroic content.  The DF dragon experiment is closed.
local QUEST_ICON_ATLASES = {
    pvp = { "questlog-questtypeicon-pvp" },
    raid = { "questlog-questtypeicon-raid" },
    group = { "questlog-questtypeicon-heroic" },
    elite = { "questlog-questtypeicon-heroic" },
    important = { "questlog-questtypeicon-important" },
    importantturnin = { "questlog-questtypeicon-importantturnin" },
}

local QUEST_ICON_FALLBACKS = {
    pvp = "Interface\\Icons\\ability_dualwield",
    raid = "Interface\\Icons\\INV_Misc_Head_Dragon_01",
    group = "Interface\\Icons\\INV_Misc_Bone_01",
    elite = "Interface\\Icons\\INV_Misc_Bone_01",
    important = "Interface\\Icons\\INV_Misc_Note_02",
    importantturnin = "Interface\\Icons\\INV_Misc_Note_02",
}

-- Quest IDs reported as Type PvP in the Forever 1.60.1 database (WSG, AB and
-- AV pages; generated 2026-11-28).  C_QuestLog.GetQuestTagInfo is the primary
-- source; this set catches old quests the client does not tag, and the title
-- words below are the last-resort fallback.  Regenerate from the Forever DB
-- if new PvP quests are added.
local PVP_QUEST_IDS = {
    [5892] = true, [5893] = true, [6781] = true, [6801] = true, [6825] = true,
    [6826] = true, [6827] = true, [6847] = true, [6848] = true, [6861] = true,
    [6862] = true, [6881] = true, [6901] = true, [6941] = true, [6942] = true,
    [6943] = true, [6982] = true, [6985] = true, [7002] = true, [7026] = true,
    [7081] = true, [7082] = true, [7101] = true, [7102] = true, [7121] = true,
    [7122] = true, [7123] = true, [7124] = true, [7141] = true, [7142] = true,
    [7221] = true, [7222] = true, [7223] = true, [7224] = true, [7241] = true,
    [7261] = true, [7281] = true, [7282] = true, [7301] = true, [7302] = true,
    [7361] = true, [7362] = true, [7363] = true, [7364] = true, [7365] = true,
    [7366] = true, [7367] = true, [7368] = true, [7385] = true, [7386] = true,
    [7401] = true, [7402] = true, [7421] = true, [7422] = true, [7423] = true,
    [7424] = true, [7425] = true, [7426] = true, [7427] = true, [7428] = true,
    [7788] = true, [7789] = true, [7871] = true, [7872] = true, [7873] = true,
    [7874] = true, [7875] = true, [7876] = true, [7886] = true, [7887] = true,
    [7888] = true, [7921] = true, [7922] = true, [7923] = true, [7924] = true,
    [7925] = true, [8080] = true, [8081] = true, [8105] = true, [8114] = true,
    [8115] = true, [8120] = true, [8121] = true, [8122] = true, [8123] = true,
    [8124] = true, [8154] = true, [8155] = true, [8156] = true, [8157] = true,
    [8158] = true, [8159] = true, [8160] = true, [8161] = true, [8162] = true,
    [8163] = true, [8164] = true, [8165] = true, [8166] = true, [8167] = true,
    [8168] = true, [8169] = true, [8170] = true, [8171] = true, [8271] = true,
    [8272] = true, [8289] = true, [8290] = true, [8291] = true, [8292] = true,
    [8293] = true, [8294] = true, [8295] = true, [8296] = true, [8297] = true,
    [8298] = true, [8299] = true, [8300] = true, [8368] = true, [8369] = true,
    [8370] = true, [8372] = true, [8374] = true, [8375] = true, [8383] = true,
    [8386] = true, [8387] = true, [8389] = true, [8390] = true, [8391] = true,
    [8392] = true, [8393] = true, [8394] = true, [8395] = true, [8396] = true,
    [8397] = true, [8398] = true, [8399] = true, [8400] = true, [8401] = true,
    [8402] = true, [8403] = true, [8407] = true, [8426] = true, [8427] = true,
    [8428] = true, [8429] = true, [8430] = true, [8431] = true, [8432] = true,
    [8433] = true, [8434] = true, [8435] = true, [8436] = true, [8437] = true,
    [8439] = true, [8440] = true, [8441] = true, [8442] = true, [8443] = true,
}

-- Quest IDs reported as Type Raid in the Forever 1.60.1 database (Molten
-- Core, Blackwing Lair, Zul'Gurub, Ahn'Qiraj, Naxxramas and Onyxia pages;
-- generated 2026-11-29).  The client tag remains primary; this catches old
-- raid quests the client does not tag.
local RAID_QUEST_IDS = {
    [7509] = true, [8041] = true, [8042] = true, [8043] = true, [8044] = true,
    [8045] = true, [8046] = true, [8047] = true, [8048] = true, [8049] = true,
    [8050] = true, [8051] = true, [8052] = true, [8053] = true, [8054] = true,
    [8055] = true, [8056] = true, [8057] = true, [8058] = true, [8059] = true,
    [8060] = true, [8061] = true, [8062] = true, [8063] = true, [8064] = true,
    [8065] = true, [8066] = true, [8067] = true, [8068] = true, [8069] = true,
    [8070] = true, [8071] = true, [8072] = true, [8073] = true, [8074] = true,
    [8075] = true, [8076] = true, [8077] = true, [8078] = true, [8079] = true,
    [8101] = true, [8102] = true, [8103] = true, [8104] = true, [8106] = true,
    [8107] = true, [8108] = true, [8109] = true, [8110] = true, [8111] = true,
    [8112] = true, [8113] = true, [8116] = true, [8117] = true, [8118] = true,
    [8119] = true, [8141] = true, [8142] = true, [8143] = true, [8144] = true,
    [8145] = true, [8146] = true, [8147] = true, [8148] = true, [8181] = true,
    [8184] = true, [8185] = true, [8186] = true, [8187] = true, [8188] = true,
    [8189] = true, [8190] = true, [8191] = true, [8192] = true, [8201] = true,
    [8227] = true, [8288] = true, [8544] = true, [8556] = true, [8557] = true,
    [8558] = true, [8559] = true, [8560] = true, [8561] = true, [8562] = true,
    [8578] = true, [8579] = true, [8592] = true, [8593] = true, [8594] = true,
    [8595] = true, [8596] = true, [8602] = true, [8603] = true, [8621] = true,
    [8622] = true, [8623] = true, [8624] = true, [8625] = true, [8626] = true,
    [8627] = true, [8628] = true, [8629] = true, [8630] = true, [8631] = true,
    [8632] = true, [8633] = true, [8634] = true, [8637] = true, [8638] = true,
    [8639] = true, [8640] = true, [8641] = true, [8655] = true, [8656] = true,
    [8657] = true, [8658] = true, [8659] = true, [8660] = true, [8661] = true,
    [8662] = true, [8663] = true, [8664] = true, [8665] = true, [8666] = true,
    [8667] = true, [8668] = true, [8669] = true, [8689] = true, [8690] = true,
    [8691] = true, [8692] = true, [8693] = true, [8694] = true, [8695] = true,
    [8696] = true, [8697] = true, [8698] = true, [8699] = true, [8700] = true,
    [8701] = true, [8702] = true, [8703] = true, [8704] = true, [8705] = true,
    [8706] = true, [8707] = true, [8708] = true, [8709] = true, [8710] = true,
    [8711] = true, [8712] = true, [8730] = true, [8789] = true, [8790] = true,
    [8791] = true, [9033] = true, [9034] = true, [9036] = true, [9037] = true,
    [9038] = true, [9039] = true, [9040] = true, [9041] = true, [9042] = true,
    [9043] = true, [9044] = true, [9045] = true, [9046] = true, [9047] = true,
    [9048] = true, [9049] = true, [9050] = true, [9054] = true, [9055] = true,
    [9056] = true, [9057] = true, [9058] = true, [9059] = true, [9060] = true,
    [9061] = true, [9068] = true, [9069] = true, [9070] = true, [9071] = true,
    [9072] = true, [9073] = true, [9074] = true, [9075] = true, [9077] = true,
    [9078] = true, [9079] = true, [9080] = true, [9081] = true, [9082] = true,
    [9083] = true, [9084] = true, [9086] = true, [9087] = true, [9088] = true,
    [9089] = true, [9090] = true, [9091] = true, [9092] = true, [9093] = true,
    [9095] = true, [9096] = true, [9097] = true, [9098] = true, [9099] = true,
    [9100] = true, [9101] = true, [9102] = true, [9103] = true, [9104] = true,
    [9105] = true, [9106] = true, [9107] = true, [9108] = true, [9109] = true,
    [9110] = true, [9111] = true, [9112] = true, [9113] = true, [9114] = true,
    [9115] = true, [9116] = true, [9117] = true, [9118] = true, [9208] = true,
    [9209] = true, [9210] = true, [9229] = true, [9230] = true, [9232] = true,
    [9233] = true, [9234] = true, [9235] = true, [9236] = true, [9237] = true,
    [9238] = true, [9239] = true, [9240] = true, [9241] = true, [9242] = true,
    [9243] = true, [9244] = true, [9245] = true, [9246] = true, [84557] = true,
    [85595] = true, [85596] = true, [85597] = true, [85598] = true, [85599] = true,
    [85600] = true, [85601] = true, [85602] = true, [85603] = true, [85604] = true,
    [85605] = true, [85606] = true, [85607] = true, [85608] = true, [85609] = true,
    [85610] = true, [85611] = true, [85612] = true, [85613] = true, [85614] = true,
    [85615] = true, [85616] = true, [85617] = true, [85618] = true, [85619] = true,
    [85620] = true, [85622] = true, [85623] = true, [85624] = true, [85625] = true,
    [85626] = true, [85627] = true, [85628] = true, [85629] = true, [85630] = true,
    [85631] = true, [85632] = true, [85633] = true, [85634] = true, [85635] = true,
    [85636] = true, [85637] = true, [85638] = true, [85639] = true, [85640] = true,
    [86326] = true, [86433] = true, [86434] = true, [86442] = true, [86671] = true,
    [86672] = true, [86673] = true, [88729] = true, [88730] = true,
}

-- Quest IDs reported as Type Elite in the Forever 1.60.1 database (all quest
-- zone pages; generated 2026-12-05).  This is the same kind of complete
-- ID fallback used for PvP/Raid, not a hand-maintained per-quest exception;
-- the client tag/isElite/suggestedGroup paths remain primary.
local ELITE_QUEST_IDS = {
    [19] = true, [55] = true, [99] = true, [105] = true, [115] = true, [169] = true, [176] = true, [193] = true,
    [197] = true, [202] = true, [206] = true, [208] = true, [211] = true, [228] = true, [248] = true, [249] = true,
    [253] = true, [255] = true, [256] = true, [271] = true, [278] = true, [303] = true, [304] = true, [314] = true,
    [442] = true, [450] = true, [452] = true, [474] = true, [504] = true, [517] = true, [518] = true, [519] = true,
    [520] = true, [531] = true, [540] = true, [541] = true, [543] = true, [547] = true, [591] = true, [611] = true,
    [613] = true, [614] = true, [618] = true, [628] = true, [629] = true, [630] = true, [631] = true, [639] = true,
    [640] = true, [643] = true, [644] = true, [645] = true, [646] = true, [652] = true, [656] = true, [673] = true,
    [679] = true, [680] = true, [682] = true, [684] = true, [685] = true, [694] = true, [695] = true, [696] = true,
    [697] = true, [705] = true, [706] = true, [717] = true, [735] = true, [736] = true, [762] = true, [793] = true,
    [908] = true, [909] = true, [969] = true, [999] = true, [1005] = true, [1006] = true, [1051] = true, [1089] = true,
    [1090] = true, [1100] = true, [1107] = true, [1166] = true, [1172] = true, [1173] = true, [1383] = true, [1424] = true,
    [1448] = true, [1488] = true, [1500] = true, [1655] = true, [1701] = true, [1713] = true, [1955] = true, [2078] = true,
    [2203] = true, [2359] = true, [2478] = true, [2499] = true, [2501] = true, [2721] = true, [2935] = true, [2937] = true,
    [2944] = true, [2946] = true, [2954] = true, [2966] = true, [2967] = true, [2977] = true, [2993] = true, [2994] = true,
    [3062] = true, [3127] = true, [3181] = true, [3182] = true, [3201] = true, [3372] = true, [3385] = true, [3452] = true,
    [3463] = true, [3510] = true, [3514] = true, [3566] = true, [3602] = true, [3627] = true, [3628] = true, [3911] = true,
    [3962] = true, [4023] = true, [4182] = true, [4787] = true, [4961] = true, [5054] = true, [5055] = true, [5056] = true,
    [5063] = true, [5065] = true, [5067] = true, [5068] = true, [5088] = true, [5098] = true, [5121] = true, [5124] = true,
    [5151] = true, [5153] = true, [5156] = true, [5162] = true, [5164] = true, [5166] = true, [5167] = true, [5168] = true,
    [5247] = true, [5264] = true, [5265] = true, [5461] = true, [5462] = true, [5464] = true, [5465] = true, [5803] = true,
    [5804] = true, [5862] = true, [5944] = true, [5981] = true, [6025] = true, [6041] = true, [6135] = true, [6136] = true,
    [6145] = true, [6146] = true, [6147] = true, [6148] = true, [6182] = true, [6183] = true, [6184] = true, [6185] = true,
    [6186] = true, [6283] = true, [6284] = true, [6481] = true, [6570] = true, [6983] = true, [7043] = true, [7582] = true,
    [7583] = true, [7603] = true, [7636] = true, [7701] = true, [7704] = true, [7816] = true, [7845] = true, [7846] = true,
    [7847] = true, [7849] = true, [7850] = true, [7861] = true, [7862] = true, [8283] = true, [8301] = true, [8302] = true,
    [8304] = true, [8306] = true, [8308] = true, [8309] = true, [8310] = true, [8314] = true, [8331] = true, [8332] = true,
    [8341] = true, [8348] = true, [8349] = true, [8361] = true, [8362] = true, [8363] = true, [8481] = true, [8498] = true,
    [8501] = true, [8502] = true, [8507] = true, [8534] = true, [8535] = true, [8536] = true, [8537] = true, [8538] = true,
    [8539] = true, [8551] = true, [8554] = true, [8606] = true, [8687] = true, [8731] = true, [8737] = true, [8738] = true,
    [8739] = true, [8740] = true, [8770] = true, [8771] = true, [8772] = true, [8773] = true, [8774] = true, [8775] = true,
    [8776] = true, [8777] = true, [8829] = true, [8928] = true, [8962] = true, [8963] = true, [8964] = true, [8965] = true,
    [8970] = true, [8985] = true, [8986] = true, [8987] = true, [8988] = true, [9051] = true, [78680] = true, [78681] = true,
    [78994] = true, [79366] = true, [81730] = true, [81731] = true, [81732] = true, [81733] = true, [81734] = true, [81735] = true,
    [81736] = true, [81737] = true, [81738] = true, [81739] = true, [81740] = true, [81741] = true, [81742] = true, [81743] = true,
    [81744] = true, [81745] = true, [81746] = true, [81747] = true, [81768] = true, [81769] = true, [81770] = true, [81771] = true,
    [81772] = true, [81773] = true, [81774] = true, [81775] = true, [81776] = true, [81777] = true, [81778] = true, [81779] = true,
    [81780] = true, [81781] = true, [81782] = true, [81783] = true, [81784] = true, [81785] = true, [81786] = true, [81787] = true,
    [81788] = true, [81789] = true, [81817] = true, [81820] = true, [81826] = true, [81830] = true, [81832] = true, [81833] = true,
    [81834] = true, [81835] = true, [81837] = true, [81838] = true, [81839] = true, [81850] = true, [81851] = true, [81852] = true,
    [81855] = true, [81856] = true, [81857] = true, [81858] = true, [81859] = true, [81860] = true, [81861] = true, [81863] = true,
    [81864] = true, [81865] = true, [81866] = true, [81867] = true, [81868] = true, [81870] = true, [81871] = true, [81872] = true,
    [81873] = true, [81874] = true, [81919] = true, [82001] = true, [82009] = true, [82068] = true, [84011] = true, [84012] = true,
    [84013] = true, [84014] = true, [84015] = true, [84016] = true, [84213] = true, [84348] = true, [84349] = true, [84355] = true,
    [84495] = true, [84546] = true, [85063] = true, [86814] = true, [87318] = true, [87491] = true, [88756] = true, [88757] = true,
    [88758] = true, [89015] = true, [89224] = true, [89236] = true, [89245] = true, [89253] = true, [89340] = true, [89341] = true,
    [89342] = true, [89381] = true, [89421] = true, [90510] = true, [90518] = true, [90519] = true, [90520] = true, [91548] = true,
    [91611] = true, [91685] = true, [91752] = true, [91775] = true, [91777] = true, [91794] = true, [91923] = true, [92169] = true,
    [92329] = true, [92446] = true, [92706] = true, [92833] = true, [92858] = true, [92867] = true, [92878] = true, [92959] = true,
    [93126] = true, [93318] = true, [93422] = true, [93444] = true, [93604] = true, [94401] = true, [94533] = true, [94670] = true,
    [94679] = true, [94739] = true, [94768] = true, [94890] = true, [94926] = true, [94962] = true, [94964] = true, [94965] = true,
    [95042] = true, [95063] = true, [95120] = true, [95140] = true, [95273] = true, [95284] = true, [95427] = true, [95433] = true,
    [95557] = true, [95562] = true, [95588] = true, [95739] = true, [95882] = true, [95885] = true, [95912] = true, [95935] = true,
    [95936] = true, [95986] = true, [95991] = true, [95992] = true, [95999] = true, [96062] = true, [96065] = true, [96085] = true,
    [96105] = true, [96135] = true, [96222] = true, [96255] = true, [96261] = true, [96558] = true, [96603] = true, [96876] = true,
    [96983] = true, [97003] = true, [97005] = true, [97250] = true, [97386] = true, [97405] = true, [97490] = true, [97821] = true,
    [97985] = true, [98216] = true, [98283] = true, [98291] = true, [98293] = true, [98297] = true, [98310] = true, [98403] = true,
    [98427] = true, [98477] = true, [99052] = true, [99156] = true, [99258] = true,
}

local function GetQuestTagData(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return nil
    end
    if type(C_QuestLog) == "table"
        and type(C_QuestLog.GetQuestTagInfo) == "function" then
        local ok, info = pcall(C_QuestLog.GetQuestTagInfo, questID)
        if ok and type(info) == "table" then
            return info
        end
    end
    if type(GetQuestTagInfo) == "function" then
        local ok, info = pcall(GetQuestTagInfo, questID)
        if ok and type(info) == "table" then
            return info
        end
    end
    return nil
end

function QuestMarks:GetCurrentTitle(title)
    if type(title) == "string" then
        return title
    end
    if type(GetTitleText) == "function" then
        local ok, value = pcall(GetTitleText)
        if ok and type(value) == "string" then
            return value
        end
    end
    return nil
end

function QuestMarks:TitleLooksPvP(title)
    if type(title) ~= "string" then
        return false
    end
    local lower = string.lower(title)
    for wordIndex = 1, #PVP_TITLE_WORDS do
        if string.find(lower, PVP_TITLE_WORDS[wordIndex], 1, true) then
            return true
        end
    end
    return false
end

function QuestMarks:IsEliteQuest(questID, info)
    if info and (info.isElite == true or info.isEliteQuest == true) then
        return true
    end
    if type(questID) ~= "number" or questID <= 0 then
        return false
    end
    if type(C_QuestLog) == "table"
        and type(C_QuestLog.IsEliteQuest) == "function" then
        local ok, elite = pcall(C_QuestLog.IsEliteQuest, questID)
        if ok and elite == true then
            return true
        end
    end
    -- Elite and group quests carry a suggested group size even when the
    -- quest tag is not exposed for an old quest; this works for quest IDs
    -- that are only being offered (not yet in the quest log).
    if type(C_QuestLog) == "table"
        and type(C_QuestLog.GetSuggestedGroupSize) == "function" then
        local ok, size = pcall(C_QuestLog.GetSuggestedGroupSize, questID)
        if ok and type(size) == "number" and size > 0 then
            return true
        end
    end
    -- GetQuestInfo is the quest-log fallback (isEliteQuest/suggestedGroup).
    local questInfo
    if type(C_QuestLog) == "table"
        and type(C_QuestLog.GetQuestInfo) == "function" then
        local ok, value = pcall(C_QuestLog.GetQuestInfo, questID)
        if ok then
            questInfo = value
        end
    end
    if type(questInfo) ~= "table" and type(GetQuestInfo) == "function" then
        local ok, value = pcall(GetQuestInfo, questID)
        if ok then
            questInfo = value
        end
    end
    if type(questInfo) == "table" then
        if questInfo.isEliteQuest == true or questInfo.isElite == true then
            return true
        end
        local tag = questInfo.questTag
        if tag == "Elite" or tag == "Group" then
            return true
        end
        -- QuestInfo has no isElite field, but elite/group quests carry a
        -- suggestedGroup value in the same client structure.
        if type(questInfo.suggestedGroup) == "number"
            and questInfo.suggestedGroup > 0 then
            return true
        end
    end
    -- Accepted quests also expose the tag through GetQuestLogTitle.
    if type(GetQuestLogTitle) == "function"
        and type(C_QuestLog) == "table"
        and type(C_QuestLog.GetLogIndexForQuestID) == "function" then
        local indexOK, index = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
        if indexOK and type(index) == "number" and index > 0 then
            local titleOK, _, _, tag, suggestedGroup =
                pcall(GetQuestLogTitle, index)
            if titleOK and (tag == "Elite" or tag == "Group"
                or (type(suggestedGroup) == "number" and suggestedGroup > 0)) then
                return true
            end
        end
    end
    return false
end
function QuestMarks:IsRaidEnabled()
    local enabled = self:GetSettings().raidEnabled
    if type(enabled) == "boolean" then
        return enabled
    end
    return true
end

function QuestMarks:IsGroupEliteEnabled()
    local enabled = self:GetSettings().groupEliteEnabled
    if type(enabled) == "boolean" then
        return enabled
    end
    return true
end


function QuestMarks:GetATT()
    local att = _G.AllTheThings or _G.ATTC
    if type(att) == "table" and type(att.SearchForField) == "function" then
        return att
    end
    return nil
end

function QuestMarks:IsBreadcrumbAvailable()
    return self:GetATT() ~= nil
end

function QuestMarks:IsBreadcrumbEnabled()
    if not self:IsBreadcrumbAvailable() then
        return false
    end
    local enabled = self:GetSettings().breadcrumb
    if type(enabled) == "boolean" then
        return enabled
    end
    return true
end

function QuestMarks:SetBreadcrumbEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().breadcrumb = enabled
    self:Update()
    if not fromUI and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function QuestMarks:ResetBreadcrumbCache()
    self.breadcrumbCache = {}
end

function QuestMarks:GetBreadcrumbGroups(destinationID)
    if type(destinationID) ~= "number" or destinationID <= 0
        or not self:IsBreadcrumbAvailable() then
        return nil
    end
    self.breadcrumbCache = self.breadcrumbCache or {}
    local cached = self.breadcrumbCache[destinationID]
    if cached ~= nil then
        return cached or nil
    end
    local att = self:GetATT()
    local ok, groups = pcall(att.SearchForField, "nextQuests", destinationID)
    if not ok or type(groups) ~= "table" then
        return nil
    end
    local list, seen = {}, {}
    for groupIndex = 1, #groups do
        local group = groups[groupIndex]
        local id = group and group.questID
        if group and group.isBreadcrumb and type(id) == "number" and id > 0
            and not seen[id] then
            seen[id] = true
            list[#list + 1] = group
        end
    end
    self.breadcrumbCache[destinationID] = list
    return list
end

function QuestMarks:IsBreadcrumbStillAvailable(group, destinationID)
    if not group then
        return false
    end
    local id = group.questID
    if type(id) ~= "number" or id <= 0 then
        return false
    end
    if group.locked or group.collected or group.collectible == false then
        return false
    end
    if group.offeredDuring == destinationID then
        return false
    end
    if type(C_QuestLog) == "table" then
        if type(C_QuestLog.IsQuestFlaggedCompleted) == "function" then
            local ok, completed = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
            if ok and completed then
                return false
            end
        end
        if type(C_QuestLog.IsOnQuest) == "function" then
            local ok, active = pcall(C_QuestLog.IsOnQuest, id)
            if ok and active then
                return false
            end
        end
    end
    return true
end

function QuestMarks:GetBreadcrumbWarningType(destinationID)
    if not self:IsBreadcrumbEnabled() or type(destinationID) ~= "number" then
        return nil
    end
    if type(C_QuestLog) == "table"
        and type(C_QuestLog.IsQuestFlaggedCompleted) == "function" then
        local ok, completed = pcall(C_QuestLog.IsQuestFlaggedCompleted, destinationID)
        if ok and completed then
            return nil
        end
    end
    local turnIn = _G.QuestFrameRewardPanel
        and type(_G.QuestFrameRewardPanel.IsShown) == "function"
        and _G.QuestFrameRewardPanel:IsShown()
    if not turnIn and type(C_QuestLog) == "table"
        and type(C_QuestLog.IsOnQuest) == "function" then
        local ok, active = pcall(C_QuestLog.IsOnQuest, destinationID)
        if ok and active then
            return nil
        end
    end
    local groups = self:GetBreadcrumbGroups(destinationID)
    if not groups then
        return nil
    end
    for groupIndex = 1, #groups do
        if self:IsBreadcrumbStillAvailable(groups[groupIndex], destinationID) then
            return turnIn and "importantturnin" or "important"
        end
    end
    return nil
end

function QuestMarks:RefreshBreadcrumbAvailability()
    self:ResetBreadcrumbCache()
    if MC.UpdateBreadcrumbControlState then
        MC:UpdateBreadcrumbControlState()
    end
end

function QuestMarks:GetQuestType(questID, title)
    local info = GetQuestTagData(questID)
    local tagID = info and info.tagID
    local tagName = info and info.tagName

    if tagID == 41 or tagName == "PvP" or tagName == "PVP" then
        return "pvp"
    end
    if tagID == 62 or tagID == 88 or tagID == 89
        or tagName == "Raid" or tagName == "Raid10" or tagName == "Raid25" then
        return "raid"
    end
    if type(questID) == "number" and PVP_QUEST_IDS[questID] then
        return "pvp"
    end
    if type(questID) == "number" and RAID_QUEST_IDS[questID] then
        return "raid"
    end
    if type(questID) == "number" and ELITE_QUEST_IDS[questID] then
        return "elite"
    end
    title = self:GetCurrentTitle(title)
    if self:TitleLooksPvP(title) then
        return "pvp"
    end
    if self:IsEliteQuest(questID, info) then
        return "elite"
    end
    if tagID == 1 or tagName == "Group" then
        return "group"
    end
    return nil
end

function QuestMarks:IsPvPQuest(questID, title)
    return self:GetQuestType(questID, title) == "pvp"
end

function QuestMarks:GetQuestID()
    -- Quest log: C_QuestLog.GetSelectedQuest(); quest offer: GetQuestID().
    -- QuestInfo_GetQuestID is a local in Blizzard's QuestInfo.lua, not a
    -- global, so it cannot be called from here.
    local questInfoFrame = _G.QuestInfoFrame
    if questInfoFrame and questInfoFrame.questLog
        and type(C_QuestLog) == "table"
        and type(C_QuestLog.GetSelectedQuest) == "function" then
        local ok, questID = pcall(C_QuestLog.GetSelectedQuest)
        if ok and type(questID) == "number" and questID > 0 then
            return questID
        end
    end
    if type(GetQuestID) == "function" then
        local ok, questID = pcall(GetQuestID)
        if ok and type(questID) == "number" and questID > 0 then
            return questID
        end
    end
    if type(QuestInfo_GetQuestID) == "function" then
        local ok, questID = pcall(QuestInfo_GetQuestID)
        if ok and type(questID) == "number" and questID > 0 then
            return questID
        end
    end
    local frame = _G.QuestFrame
    if frame then
        if type(frame.GetQuestID) == "function" then
            local ok, questID = pcall(frame.GetQuestID, frame)
            if ok and type(questID) == "number" and questID > 0 then
                return questID
            end
        end
        if type(frame.questID) == "number" and frame.questID > 0 then
            return frame.questID
        end
    end
    return nil
end
function QuestMarks:GetAtlasMarkup(atlas)
    local hasAtlas = false
    if type(C_Texture) == "table" and type(C_Texture.GetAtlasInfo) == "function" then
        local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
        hasAtlas = ok and info ~= nil
    elseif type(GetAtlasInfo) == "function" then
        local ok, info = pcall(GetAtlasInfo, atlas)
        hasAtlas = ok and info ~= nil
    end
    if not hasAtlas or type(CreateAtlasMarkup) ~= "function" then
        return nil
    end
    local ok, markup = pcall(CreateAtlasMarkup, atlas, 16, 16)
    if ok and type(markup) == "string" and markup ~= "" then
        return markup
    end
    return nil
end

function QuestMarks:GetIconMarkup(questType)
    local atlases = QUEST_ICON_ATLASES[questType] or QUEST_ICON_ATLASES.pvp
    for atlasIndex = 1, #atlases do
        local markup = self:GetAtlasMarkup(atlases[atlasIndex])
        if markup then
            return markup
        end
    end
    local texture = QUEST_ICON_FALLBACKS[questType]
        or QUEST_ICON_FALLBACKS.pvp
    return "|T" .. texture .. ":16:16|t"
end

function QuestMarks:NativeTypeIconShown()
    local typeLine = _G.QuestInfoQuestType
    if not typeLine or type(typeLine.IsShown) ~= "function"
        or type(typeLine.GetText) ~= "function" then
        return false
    end
    local shownOK, shown = pcall(typeLine.IsShown, typeLine)
    if not shownOK or not shown then
        return false
    end
    local textOK, text = pcall(typeLine.GetText, typeLine)
    return textOK and type(text) == "string"
        and string.find(text, "|T", 1, true) ~= nil
end

function QuestMarks:ApplyTitleMarkup(markup, text)
    if type(markup) ~= "string" then
        return
    end
    local prefix = markup .. " "
    if string.sub(text, 1, #prefix) == prefix then
        return
    end
    self.decorating = true
    pcall(_G.QuestInfoTitleHeader.SetText, _G.QuestInfoTitleHeader, prefix .. text)
    self.decorating = false
end

function QuestMarks:DecorateTitle()
    if self.decorating then
        return
    end
    local title = _G.QuestInfoTitleHeader
    if not title or type(title.GetText) ~= "function" then
        return
    end
    local ok, text = pcall(title.GetText, title)
    if not ok or type(text) ~= "string" or text == "" then
        return
    end
    local destinationID = self:GetQuestID()
    local warningType = self:GetBreadcrumbWarningType(destinationID)
    if warningType then
        self:ApplyTitleMarkup(self:GetIconMarkup(warningType), text)
        return
    end
    local questType = self:GetQuestType(destinationID, text)
    if not questType then
        return
    end
    if questType == "pvp" then
        if not self:IsEnabled() then
            return
        end
    elseif questType == "raid" then
        if not self:IsRaidEnabled() then
            return
        end
    elseif not self:IsGroupEliteEnabled() then
        return
    end
    if questType ~= "group" and questType ~= "elite"
        and self:NativeTypeIconShown() then
        return
    end
    self:ApplyTitleMarkup(self:GetIconMarkup(questType), text)
end
function QuestMarks:Update()
    if not self.installed then
        return
    end
    local frame = _G.QuestFrame
    if frame and type(frame.IsShown) == "function" and not frame:IsShown() then
        return
    end
    if type(QuestInfo_ShowTitle) == "function" then
        pcall(QuestInfo_ShowTitle)
    else
        self:DecorateTitle()
    end
end

function QuestMarks:SetEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().enabled = enabled
    self:Update()
    if not fromUI and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function QuestMarks:SetRaidEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().raidEnabled = enabled
    self:Update()
    if not fromUI and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function QuestMarks:SetGroupEliteEnabled(enabled, fromUI)
    enabled = enabled and true or false
    self:GetSettings().groupEliteEnabled = enabled
    self:Update()
    if not fromUI and MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

function QuestMarks:Install()
    if self.installed then
        return
    end
    local title = _G.QuestInfoTitleHeader
    if not title or not _G.QuestFrame then
        if not self.installRetryScheduled
            and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
            self.installRetryScheduled = true
            pcall(C_Timer.After, 1, function()
                QuestMarks.installRetryScheduled = false
                QuestMarks:Install()
            end)
        end
        return
    end
    self.installed = true
    if type(hooksecurefunc) == "function" then
        if type(title.SetText) == "function" then
            -- Last-resort trigger: whenever Blizzard (or another addon) sets
            -- the title text, decorate it even if QuestInfo_ShowTitle is not a
            -- global on this client.
            pcall(hooksecurefunc, title, "SetText", function()
                if not QuestMarks.decorating then
                    QuestMarks:DecorateTitle()
                end
            end)
        end
        pcall(hooksecurefunc, "QuestInfo_ShowTitle", function()
            QuestMarks:DecorateTitle()
        end)
        pcall(hooksecurefunc, "QuestInfo_Display", function()
            QuestMarks:DecorateTitle()
        end)
        pcall(hooksecurefunc, "QuestInfo_ShowType", function()
            QuestMarks:DecorateTitle()
        end)
    end
    local frame = _G.QuestFrame
    if frame and type(frame.HookScript) == "function" then
        frame:HookScript("OnShow", function()
            if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
                pcall(C_Timer.After, 0, function()
                    QuestMarks:DecorateTitle()
                end)
                pcall(C_Timer.After, 0.1, function()
                    QuestMarks:DecorateTitle()
                end)
            else
                QuestMarks:DecorateTitle()
            end
        end)
    end
    self:Update()
    self:RefreshBreadcrumbAvailability()
end

function QuestMarks:ResetDefaults()
    local defaults = DEFAULTS.modules.questMarks
    self:GetSettings().enabled = defaults.enabled
    self:GetSettings().raidEnabled = defaults.raidEnabled
    self:GetSettings().groupEliteEnabled = defaults.groupEliteEnabled
    self:GetSettings().breadcrumb = defaults.breadcrumb
    self:Update()
    if MC.SyncOptionsPanel then
        MC:SyncOptionsPanel()
    end
end

----------------------------------------------------------------------------
-- Options panel
----------------------------------------------------------------------------

function MC:CreateOptionsPanel()
    if self.optionsPanel then
        return self.optionsPanel
    end

    -- BackdropTemplate is pcall-guarded: modern clients only give plain frames
    -- backdrop methods through that mixin, classic clients have them already.
    local panel = CreateFrameSafe("Frame", PANEL_GLOBAL_NAME, UIParent, "BackdropTemplate")
    panel.name = PANEL_NAME
    panel:SetSize(660, 600)
    panel:Hide()

    -- The whole options page lives inside one native Blizzard scroll frame
    -- (the same scrollbar used by the other addons in the options menu).
    local scrollFrame = CreateFrameSafe("ScrollFrame", "MCWFPScrollFrame", panel, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6)
    scrollFrame:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -26, 6)

    local content = CreateFrame("Frame", "MCWFPScrollContent", scrollFrame)
    panel.scrollContent = content
    content:SetWidth(600)
    content:SetHeight(1200)
    content:SetPoint("TOPLEFT", scrollFrame, "TOPLEFT", 0, 0)
    if type(scrollFrame.SetScrollChild) == "function" then
        pcall(scrollFrame.SetScrollChild, scrollFrame, content)
    else
        -- Fallback for clients without the scroll template.
        scrollFrame:Hide()
        content:SetParent(panel)
        content:ClearAllPoints()
        content:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6)
    end

    -- The native UIPanelScrollFrameTemplate scrollbar is used as-is.

    -- Header -----------------------------------------------------------------
    local title = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", content, "TOPLEFT", 16, -12)
    title:SetText(ADDON_TITLE)

    -- Section: Darkness and Colors ---------------------------------------
    local bordersHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    bordersHeader:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -18)
    bordersHeader:SetText(WindowsBorders.name)

    local bordersDescription = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    bordersDescription:SetPoint("TOPLEFT", bordersHeader, "BOTTOMLEFT", 0, -6)
    bordersDescription:SetWidth(500)
    bordersDescription:SetJustifyH("LEFT")
    bordersDescription:SetText(WindowsBorders.description)

    -- Enable checkboxes (two columns to keep the panel compact) ----------------
    local enableCheckBox = CreateCheckBox(content, "MCWFPBordersEnableCheckBox", "Window Borders")
    enableCheckBox:SetPoint("TOPLEFT", bordersDescription, "BOTTOMLEFT", 0, -14)

    local tooltipCheckBox = CreateCheckBox(content, "MCWFPBordersTooltipCheckBox", "Tooltip Border")
    tooltipCheckBox:SetPoint("TOPLEFT", enableCheckBox, "TOPLEFT", 290, 0)

    local classColorCheckBox = CreateCheckBox(content, "MCWFPClassColorCheckBox", "Class Color Button")
    classColorCheckBox:SetPoint("TOPLEFT", enableCheckBox, "BOTTOMLEFT", 0, -4)

    local yellowBagCheckBox = CreateCheckBox(content, "MCWFPYellowBagCheckBox", "WoW Yellow Bag Bar Numbers")
    yellowBagCheckBox:SetPoint("TOPLEFT", classColorCheckBox, "TOPLEFT", 290, 0)

    local actionBarNumbersCheckBox = CreateCheckBox(content, "MCWFPYellowActionBarCheckBox",
        "WoW Yellow Action Bar Keybinds")
    actionBarNumbersCheckBox:SetPoint("TOPLEFT", classColorCheckBox, "BOTTOMLEFT", 0, -4)

    local barSizeLabel = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    barSizeLabel:SetPoint("TOPLEFT", actionBarNumbersCheckBox, "BOTTOMLEFT", 4, -10)
    barSizeLabel:SetText("Bar Number Size")
    barSizeLabel:SetTextColor(GOLD_COLOR[1], GOLD_COLOR[2], GOLD_COLOR[3])

    local barSizeStepper = CreateValueStepper(content, "MCWFPBarNumberSize")
    barSizeStepper.leftButton:SetPoint("LEFT", barSizeLabel, "RIGHT", 12, 0)
    barSizeStepper.valueText:SetPoint("LEFT", barSizeStepper.leftButton, "RIGHT", 4, 0)
    barSizeStepper.rightButton:SetPoint("LEFT", barSizeStepper.valueText, "RIGHT", 4, 0)

    local function UpdateBarSize()
        barSizeStepper.valueText:SetText(FormatUnitValue(WindowsBorders:GetBarNumberSize()))
    end
    local function StepBarSize(delta)
        local value = WindowsBorders:GetBarNumberSize() + delta * BAR_NUMBER_SIZE_STEP
        value = math.max(BAR_NUMBER_SIZE_MIN, math.min(BAR_NUMBER_SIZE_MAX, value))
        WindowsBorders:SetBarNumberSize(value, true)
        UpdateBarSize()
    end
    barSizeStepper.leftButton:SetScript("OnClick", function() StepBarSize(-1) end)
    barSizeStepper.rightButton:SetScript("OnClick", function() StepBarSize(1) end)
    UpdateBarSize()

    -- Darkness slider row ------------------------------------------------------
    local sliderLabel = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    sliderLabel:SetPoint("TOPLEFT", barSizeStepper.leftButton, "BOTTOMLEFT", -2, -16)
    sliderLabel:SetText("Darkness Level")
    sliderLabel:SetTextColor(GOLD_COLOR[1], GOLD_COLOR[2], GOLD_COLOR[3])

    local darknessControl = CreateDarknessControl(content, "MCWFPBordersDarknessControl")
    darknessControl.frame:SetPoint("LEFT", sliderLabel, "RIGHT", 34, 0)

    local hint = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", sliderLabel, "BOTTOMLEFT", 0, -26)
    hint:SetWidth(520)
    hint:SetJustifyH("LEFT")
    hint:SetText("0 makes the borders completely dark. 100 keeps the original " ..
                 "Blizzard brightness. Applies to window and tooltip borders instantly " ..
                 "and is saved account-wide.")

    local versionText = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    versionText:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -10)
    versionText:SetText("v" .. ADDON_VERSION)

    -- Nameplates section ----------------------------------------------------
    local nameplatesHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    nameplatesHeader:SetPoint("TOPLEFT", versionText, "BOTTOMLEFT", 0, -22)
    nameplatesHeader:SetText(Nameplates.name)

    local nameplatesDescription = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    nameplatesDescription:SetPoint("TOPLEFT", nameplatesHeader, "BOTTOMLEFT", 0, -5)
    nameplatesDescription:SetWidth(560)
    nameplatesDescription:SetJustifyH("LEFT")
    nameplatesDescription:SetText(Nameplates.description)

    local nameplatesCheckBox = CreateCheckBox(content, "MCWFPNameplatesOnlyInCombatCheckBox",
        "Enemy Plates: Combat Mode")
    nameplatesCheckBox:SetPoint("TOPLEFT", nameplatesDescription, "BOTTOMLEFT", 0, -8)

    local nameplatesHint = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    nameplatesHint:SetPoint("TOPLEFT", nameplatesCheckBox, "BOTTOMLEFT", 4, -6)
    nameplatesHint:SetWidth(540)
    nameplatesHint:SetJustifyH("LEFT")
    nameplatesHint:SetText("Enemy nameplates are hidden outside combat and " ..
        "return as soon as combat starts. Out of combat, only the NPC " ..
        "name stays.")

    local friendlyNpcOnlyNameCheckBox = CreateCheckBox(content,
        "MCWFPNameplatesFriendlyNpcOnlyNameCheckBox", "Friendly NPCs: Name Only")
    friendlyNpcOnlyNameCheckBox:SetPoint("TOPLEFT", nameplatesHint, "BOTTOMLEFT", 0, -8)

    local npcNameSizeLabel = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    npcNameSizeLabel:SetPoint("TOPLEFT", friendlyNpcOnlyNameCheckBox, "BOTTOMLEFT", 4, -10)
    npcNameSizeLabel:SetText("Name Size")
    npcNameSizeLabel:SetTextColor(GOLD_COLOR[1], GOLD_COLOR[2], GOLD_COLOR[3])

    local npcNameSizeStepper = CreateValueStepper(content, "MCWFPNpcNameSize")
    npcNameSizeStepper.leftButton:SetPoint("LEFT", npcNameSizeLabel, "RIGHT", 12, 0)
    npcNameSizeStepper.valueText:SetPoint("LEFT", npcNameSizeStepper.leftButton, "RIGHT", 4, 0)
    npcNameSizeStepper.rightButton:SetPoint("LEFT", npcNameSizeStepper.valueText, "RIGHT", 4, 0)

    local function UpdateNpcNameSize()
        npcNameSizeStepper.valueText:SetText(FormatUnitValue(Nameplates:GetNpcNameSize()))
    end
    local function StepNpcNameSize(delta)
        local value = Nameplates:GetNpcNameSize() + delta * NPC_NAME_SIZE_STEP
        value = math.max(NPC_NAME_SIZE_MIN, math.min(NPC_NAME_SIZE_MAX, value))
        Nameplates:SetNpcNameSize(value, true)
        UpdateNpcNameSize()
    end
    npcNameSizeStepper.leftButton:SetScript("OnClick", function() StepNpcNameSize(-1) end)
    npcNameSizeStepper.rightButton:SetScript("OnClick", function() StepNpcNameSize(1) end)
    UpdateNpcNameSize()

    local function SetNpcNameSizeEnabled(enabled)
        local alpha = enabled and 1 or 0.4
        npcNameSizeLabel:SetAlpha(alpha)
        npcNameSizeStepper.valueText:SetAlpha(alpha)
        npcNameSizeStepper.leftButton:SetAlpha(alpha)
        npcNameSizeStepper.rightButton:SetAlpha(alpha)
        if enabled then
            npcNameSizeStepper.leftButton:Enable()
            npcNameSizeStepper.rightButton:Enable()
        else
            npcNameSizeStepper.leftButton:Disable()
            npcNameSizeStepper.rightButton:Disable()
        end
    end
    SetNpcNameSizeEnabled(true)

    -- Quests section ----------------------------------------------------------
    local questsHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    questsHeader:SetPoint("TOPLEFT", npcNameSizeStepper.leftButton, "BOTTOMLEFT", 0, -22)
    questsHeader:SetText(QuestMarks.name)

    local questsDescription = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    questsDescription:SetPoint("TOPLEFT", questsHeader, "BOTTOMLEFT", 0, -5)
    questsDescription:SetWidth(560)
    questsDescription:SetJustifyH("LEFT")
    questsDescription:SetText(QuestMarks.description)

    local questMarksCheckBox = CreateCheckBox(content,
        "MCWFPQuestMarksCheckBox", "Show PvP Quest Icon")
    questMarksCheckBox:SetPoint("TOPLEFT", questsDescription, "BOTTOMLEFT", 0, -8)
    questMarksCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        QuestMarks:SetEnabled(self:GetChecked() and true or false, true)
    end)

    local raidQuestMarksCheckBox = CreateCheckBox(content,
        "MCWFPRaidQuestMarksCheckBox", "Show Raid Quest Icon")
    raidQuestMarksCheckBox:SetPoint("TOPLEFT", questMarksCheckBox,
        "BOTTOMLEFT", 0, -6)
    raidQuestMarksCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        QuestMarks:SetRaidEnabled(self:GetChecked() and true or false, true)
    end)

    local groupEliteQuestMarksCheckBox = CreateCheckBox(content,
        "MCWFPGroupEliteQuestMarksCheckBox", "Show Group/Elite Quest Icon")
    groupEliteQuestMarksCheckBox:SetPoint("TOPLEFT", raidQuestMarksCheckBox,
        "BOTTOMLEFT", 0, -6)
    groupEliteQuestMarksCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        QuestMarks:SetGroupEliteEnabled(self:GetChecked() and true or false, true)
    end)

    local breadcrumbWarningCheckBox, breadcrumbWarningLabel = CreateCheckBox(content,
        "MCWFPBreadcrumbWarningsCheckBox", "Show Breadcrumb Warning")
    breadcrumbWarningCheckBox:SetPoint("TOPLEFT", groupEliteQuestMarksCheckBox,
        "BOTTOMLEFT", 0, -6)
    breadcrumbWarningCheckBox:SetScript("OnClick", function(self)
        if updatingControls or not QuestMarks:IsBreadcrumbAvailable() then
            return
        end
        QuestMarks:SetBreadcrumbEnabled(self:GetChecked() and true or false, true)
    end)

    -- Advanced Settings section ------------------------------------------------
    local advancedHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    advancedHeader:SetPoint("TOPLEFT", breadcrumbWarningCheckBox,
        "BOTTOMLEFT", 0, -22)
    advancedHeader:SetText(Advanced.name)

    local advancedDescription = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    advancedDescription:SetPoint("TOPLEFT", advancedHeader, "BOTTOMLEFT", 0, -5)
    advancedDescription:SetWidth(560)
    advancedDescription:SetJustifyH("LEFT")
    advancedDescription:SetText(Advanced.description)

    local advancedEnableCheckBox = CreateCheckBox(content,
        "MCWFPAdvancedEnableCheckBox", "Enable Advanced Settings")
    advancedEnableCheckBox:SetPoint("TOPLEFT", advancedDescription, "BOTTOMLEFT", 0, -8)

    local advancedSharpenCheckBox = CreateCheckBox(content,
        "MCWFPAdvancedSharpenCheckBox", "Improve Image Sharpness")
    advancedSharpenCheckBox:SetPoint("TOPLEFT", advancedEnableCheckBox, "BOTTOMLEFT", 0, -4)

    local advancedRows = {}
    local advancedAnchor = advancedSharpenCheckBox
    local function CreateAdvancedStepper(name, labelText, minValue, maxValue, step,
        getValue, setValue)
        local label = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetPoint("TOPLEFT", advancedAnchor, "BOTTOMLEFT", 4, -12)
        label:SetText(labelText)
        label:SetTextColor(GOLD_COLOR[1], GOLD_COLOR[2], GOLD_COLOR[3])

        local stepper = CreateValueStepper(content, "MCWFPAdvanced" .. name)
        stepper.leftButton:SetPoint("LEFT", label, "RIGHT", 12, 0)
        stepper.valueText:SetPoint("LEFT", stepper.leftButton, "RIGHT", 4, 0)
        stepper.rightButton:SetPoint("LEFT", stepper.valueText, "RIGHT", 4, 0)

        local function update()
            stepper.valueText:SetText(FormatUnitValue(getValue()))
        end
        local function stepValue(delta)
            local value = getValue() + delta * step
            if value < minValue then
                value = minValue
            elseif value > maxValue then
                value = maxValue
            end
            setValue(value)
            update()
        end
        stepper.leftButton:SetScript("OnClick", function() stepValue(-1) end)
        stepper.rightButton:SetScript("OnClick", function() stepValue(1) end)
        update()

        advancedRows[#advancedRows + 1] = { update = update }
        advancedAnchor = stepper.leftButton
    end

    CreateAdvancedStepper("GroundDensity", "Grass and Ground Clutter Density",
        ADVANCED_GROUND_DENSITY_MIN, ADVANCED_GROUND_DENSITY_MAX,
        ADVANCED_GROUND_DENSITY_STEP,
        function() return Advanced:GetGroundDensity() end,
        function(value) Advanced:SetGroundDensity(value, true) end)
    CreateAdvancedStepper("ViewDistance", "Extend the Draw Distance",
        ADVANCED_VIEW_DISTANCE_MIN, ADVANCED_VIEW_DISTANCE_MAX,
        ADVANCED_VIEW_DISTANCE_STEP,
        function() return Advanced:GetViewDistance() end,
        function(value) Advanced:SetViewDistance(value, true) end)
    local advancedSmallObjectsCheckBox = CreateCheckBox(content,
        "MCWFPAdvancedSmallObjectsCheckBox", "Adjust Small Object Visibility")
    advancedSmallObjectsCheckBox:SetPoint("TOPLEFT", advancedAnchor, "BOTTOMLEFT", 0, -8)
    advancedAnchor = advancedSmallObjectsCheckBox

    CreateAdvancedStepper("LodFadeScale", "Delay Distant Object Fading",
        ADVANCED_LOD_FADE_MIN, ADVANCED_LOD_FADE_MAX,
        ADVANCED_LOD_FADE_STEP,
        function() return Advanced:GetLodFadeScale() end,
        function(value) Advanced:SetLodFadeScale(value, true) end)

    CreateAdvancedStepper("ShadowTextureSize", "Shadow Texture",
        ADVANCED_SHADOW_TEXTURE_MIN, ADVANCED_SHADOW_TEXTURE_MAX,
        ADVANCED_SHADOW_TEXTURE_STEP,
        function() return Advanced:GetShadowTexture() end,
        function(value) Advanced:SetShadowTexture(value, true) end)

    advancedEnableCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        Advanced:SetEnabled(self:GetChecked() and true or false, true)
    end)
    advancedSharpenCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        Advanced:SetSharpen(self:GetChecked() and true or false, true)
    end)
    advancedSmallObjectsCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        Advanced:SetSmallObjects(self:GetChecked() and true or false, true)
    end)

    -- Unit Frames section (all unit frames visible; the whole page scrolls) ----
    local unitFramesHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    unitFramesHeader:SetPoint("TOPLEFT", advancedAnchor, "BOTTOMLEFT", 0, -22)
    unitFramesHeader:SetText(UnitFrames.name)

    local unitFramesDescription = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    unitFramesDescription:SetPoint("TOPLEFT", unitFramesHeader, "BOTTOMLEFT", 0, -5)
    unitFramesDescription:SetWidth(560)
    unitFramesDescription:SetJustifyH("LEFT")
    unitFramesDescription:SetText(UnitFrames.description)

    local unitFramesEnableCheckBox = CreateCheckBox(content, "MCWFPUnitFramesEnableCheckBox", "Unit Frames")
    unitFramesEnableCheckBox:SetPoint("TOPLEFT", unitFramesDescription, "BOTTOMLEFT", 0, -8)

    local unitFrameSectionWidgets = {}

    local function CreateUnitFrameCaption(text, x)
        local caption = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        caption:SetPoint("TOPLEFT", unitFramesEnableCheckBox, "BOTTOMLEFT", x, -10)
        caption:SetText(text)
        unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = caption
    end
    CreateUnitFrameCaption("Size", 100)
    CreateUnitFrameCaption("Left", 190)
    CreateUnitFrameCaption("Right", 280)
    CreateUnitFrameCaption("Vertical", 370)
    CreateUnitFrameCaption("No Text Decoration", 460)

    local unitBlockAnchor = CreateFrame("Frame", nil, content)
    unitBlockAnchor:SetPoint("TOPLEFT", unitFramesEnableCheckBox, "BOTTOMLEFT", 0, -34)
    unitBlockAnchor:SetSize(1, 1)

    local unitFrameBlocks = {}
    local unitFrameUpdaters = {}
    local unitFrameToggleWidgets = {}
    local unitBlockHeight = 100
    local SyncUnitFramesPanel

    local function CreateFlatButton(parent, name, text, width, height)
        local button = CreateFrame("Button", name, parent)
        button:SetSize(width or 50, height or 18)
        local normal = button:CreateTexture(nil, "BACKGROUND")
        normal:SetTexture("Interface\\Buttons\\UI-Panel-Button-Up")
        normal:SetAllPoints(button)
        local pushed = button:CreateTexture(nil, "BACKGROUND")
        pushed:SetTexture("Interface\\Buttons\\UI-Panel-Button-Down")
        pushed:SetAllPoints(button)
        pushed:Hide()
        local label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetPoint("CENTER", button, "CENTER", 0, 0)
        label:SetText(text)
        button:SetScript("OnMouseDown", function()
            normal:Hide()
            pushed:Show()
        end)
        button:SetScript("OnMouseUp", function()
            normal:Show()
            pushed:Hide()
        end)
        return button
    end

    for unitIndex = 1, #UNIT_FRAME_UNIT_ORDER do
        local unitKey = UNIT_FRAME_UNIT_ORDER[unitIndex]
        local blockY = -(unitIndex - 1) * unitBlockHeight

        local unitTitle = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        unitTitle:SetPoint("TOPLEFT", unitBlockAnchor, "TOPLEFT", 2, blockY)
        unitTitle:SetText(UnitFrames:GetUnitLabel(unitKey))
        unitTitle:SetTextColor(GOLD_COLOR[1], GOLD_COLOR[2], GOLD_COLOR[3])
        unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = unitTitle

        local function CreateUnitActionButton(actionKey, label, anchorX, onClick)
            local button
            local nativeOK, nativeButton = pcall(CreateFrame, "Button",
                "MCWFPUnit" .. actionKey .. unitKey, content, "UIPanelButtonTemplate")
            if nativeOK and nativeButton then
                button = nativeButton
                button:SetSize(64, 18)
                if type(button.SetText) == "function" then
                    button:SetText(label)
                end
            else
                button = CreateFlatButton(content, "MCWFPUnit" .. actionKey .. unitKey, label, 64, 18)
            end
            button:SetPoint("TOPLEFT", unitBlockAnchor, "TOPLEFT", anchorX, blockY + 2)
            button:SetScript("OnClick", onClick)
            unitFrameToggleWidgets[#unitFrameToggleWidgets + 1] = button
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = button
            return button
        end

        local hasPreset = UNIT_FRAME_PRESETS[unitKey] ~= nil
        local resetButton = CreateUnitActionButton("Blizzard", "Blizzard",
            hasPreset and 456 or 490, function()
                UnitFrames:ResetUnit(unitKey)
                SyncUnitFramesPanel()
            end)
        local presetButton
        if hasPreset then
            presetButton = CreateUnitActionButton("Preset", "Preset", 524, function()
                UnitFrames:ApplyUnitPreset(unitKey)
                SyncUnitFramesPanel()
            end)
        end

        local happinessCheckBox
        if unitKey == "pet" then
            happinessCheckBox = CreateCheckBox(content, "MCWFPUnitPetHappinessName",
                "Happiness Name")
            happinessCheckBox:SetPoint("TOPLEFT", unitBlockAnchor, "TOPLEFT", 300, blockY + 2)
            happinessCheckBox:SetScript("OnClick", function(checkbox)
                UnitFrames:SetHappinessNameEnabled(
                    checkbox:GetChecked() and true or false, true)
            end)
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = happinessCheckBox
            unitFrameToggleWidgets[#unitFrameToggleWidgets + 1] = happinessCheckBox
            unitFrameUpdaters[#unitFrameUpdaters + 1] = function()
                happinessCheckBox:SetChecked(UnitFrames:IsHappinessNameEnabled())
            end
            panel.petHappinessCheckBox = happinessCheckBox
        end

        local separator = content:CreateTexture(nil, "ARTWORK")
        separator:SetTexture("Interface\\Buttons\\WHITE8X8")
        separator:SetVertexColor(GOLD_COLOR[1], GOLD_COLOR[2], GOLD_COLOR[3], 0.20)
        separator:SetPoint("TOPLEFT", unitBlockAnchor, "TOPLEFT", 0, blockY - 18)
        separator:SetPoint("TOPRIGHT", content, "TOPRIGHT", -10, blockY - 18)
        separator:SetHeight(1)
        unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = separator

        local rowUpdaters = {}
        local unitKinds = GetUnitTextKinds(unitKey)
        for kindIndex = 1, #unitKinds do
            local kind = unitKinds[kindIndex]
            local rowY = blockY - 22 - (kindIndex - 1) * 22

            local rowLabel = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            rowLabel:SetPoint("TOPLEFT", unitBlockAnchor, "TOPLEFT", 8, rowY)
            rowLabel:SetText(UNIT_TEXT_LABELS[kind] or kind)
            rowLabel:SetTextColor(GOLD_COLOR[1], GOLD_COLOR[2], GOLD_COLOR[3])
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = rowLabel

            local sizeStepper = CreateValueStepper(content, "MCWFPUnitFrame" .. unitKey .. kind .. "Size")
            sizeStepper.leftButton:SetPoint("TOPLEFT", unitBlockAnchor, "TOPLEFT", 100, rowY + 2)
            sizeStepper.valueText:SetPoint("LEFT", sizeStepper.leftButton, "RIGHT", 4, 0)
            sizeStepper.rightButton:SetPoint("LEFT", sizeStepper.valueText, "RIGHT", 4, 0)

            local leftStepper = CreateValueStepper(content, "MCWFPUnitFrame" .. unitKey .. kind .. "Left")
            leftStepper.leftButton:SetPoint("TOPLEFT", unitBlockAnchor, "TOPLEFT", 190, rowY + 2)
            leftStepper.valueText:SetPoint("LEFT", leftStepper.leftButton, "RIGHT", 4, 0)
            leftStepper.rightButton:SetPoint("LEFT", leftStepper.valueText, "RIGHT", 4, 0)

            local rightStepper = CreateValueStepper(content, "MCWFPUnitFrame" .. unitKey .. kind .. "Right")
            rightStepper.leftButton:SetPoint("TOPLEFT", unitBlockAnchor, "TOPLEFT", 280, rowY + 2)
            rightStepper.valueText:SetPoint("LEFT", rightStepper.leftButton, "RIGHT", 4, 0)
            rightStepper.rightButton:SetPoint("LEFT", rightStepper.valueText, "RIGHT", 4, 0)

            local verticalStepper = CreateValueStepper(content, "MCWFPUnitFrame" .. unitKey .. kind .. "Vertical")
            verticalStepper.leftButton:SetPoint("TOPLEFT", unitBlockAnchor, "TOPLEFT", 370, rowY + 2)
            verticalStepper.valueText:SetPoint("LEFT", verticalStepper.leftButton, "RIGHT", 4, 0)
            verticalStepper.rightButton:SetPoint("LEFT", verticalStepper.valueText, "RIGHT", 4, 0)

            local whiteTextCheck = CreateCheckBox(content, "MCWFPUnitFrame" .. unitKey .. kind .. "WhiteText", "")
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = sizeStepper.leftButton
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = sizeStepper.valueText
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = sizeStepper.rightButton
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = leftStepper.leftButton
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = leftStepper.valueText
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = leftStepper.rightButton
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = rightStepper.leftButton
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = rightStepper.valueText
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = rightStepper.rightButton
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = verticalStepper.leftButton
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = verticalStepper.valueText
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = verticalStepper.rightButton
            unitFrameSectionWidgets[#unitFrameSectionWidgets + 1] = whiteTextCheck
            unitFrameToggleWidgets[#unitFrameToggleWidgets + 1] = sizeStepper.leftButton
            unitFrameToggleWidgets[#unitFrameToggleWidgets + 1] = sizeStepper.rightButton
            unitFrameToggleWidgets[#unitFrameToggleWidgets + 1] = leftStepper.leftButton
            unitFrameToggleWidgets[#unitFrameToggleWidgets + 1] = leftStepper.rightButton
            unitFrameToggleWidgets[#unitFrameToggleWidgets + 1] = rightStepper.leftButton
            unitFrameToggleWidgets[#unitFrameToggleWidgets + 1] = rightStepper.rightButton
            unitFrameToggleWidgets[#unitFrameToggleWidgets + 1] = verticalStepper.leftButton
            unitFrameToggleWidgets[#unitFrameToggleWidgets + 1] = verticalStepper.rightButton
            unitFrameToggleWidgets[#unitFrameToggleWidgets + 1] = whiteTextCheck
            whiteTextCheck:SetPoint("TOPLEFT", unitBlockAnchor, "TOPLEFT", 460, rowY + 2)

            local function UpdateRow()
                local settings = UnitFrames:GetUnitTextSettings(unitKey, kind)
                if type(settings.size) == "number" then
                    sizeStepper.valueText:SetText(FormatUnitValue(settings.size))
                else
                    sizeStepper.valueText:SetText(FormatUnitValue(UnitFrames:GetDefaultSize(unitKey, kind)))
                end
                leftStepper.valueText:SetText(FormatUnitValue(settings.leftInset or 0))
                rightStepper.valueText:SetText(FormatUnitValue(settings.rightInset or 0))
                verticalStepper.valueText:SetText(FormatUnitValue(settings.verticalInset or 0))
                whiteTextCheck:SetChecked(settings.noShadow and true or false)
            end
            rowUpdaters[#rowUpdaters + 1] = UpdateRow

            local function StepSize(delta)
                local settings = UnitFrames:GetUnitTextSettings(unitKey, kind)
                local value = (type(settings.size) == "number" and settings.size)
                    or UnitFrames:GetDefaultSize(unitKey, kind)
                value = value + delta * 0.5
                value = math.max(UNIT_TEXT_SIZE_MIN,
                    math.min(UNIT_TEXT_SIZE_MAX, value))
                UnitFrames:SetUnitTextSetting(unitKey, kind, "size", value)
                UpdateRow()
            end
            sizeStepper.leftButton:SetScript("OnClick", function() StepSize(-1) end)
            sizeStepper.rightButton:SetScript("OnClick", function() StepSize(1) end)

            local function StepInset(field, delta)
                local settings = UnitFrames:GetUnitTextSettings(unitKey, kind)
                local value = (tonumber(settings[field]) or 0) + delta * 0.5
                value = math.max(UNIT_TEXT_INSET_MIN,
                    math.min(UNIT_TEXT_INSET_MAX, value))
                UnitFrames:SetUnitTextSetting(unitKey, kind, field, value)
                UpdateRow()
            end
            leftStepper.leftButton:SetScript("OnClick", function() StepInset("leftInset", -1) end)
            leftStepper.rightButton:SetScript("OnClick", function() StepInset("leftInset", 1) end)
            rightStepper.leftButton:SetScript("OnClick", function() StepInset("rightInset", -1) end)
            rightStepper.rightButton:SetScript("OnClick", function() StepInset("rightInset", 1) end)
            verticalStepper.leftButton:SetScript("OnClick", function() StepInset("verticalInset", -1) end)
            verticalStepper.rightButton:SetScript("OnClick", function() StepInset("verticalInset", 1) end)

            if kind == "name" then
                rightStepper.leftButton:Hide()
                rightStepper.valueText:Hide()
                rightStepper.rightButton:Hide()
            end

            whiteTextCheck:SetScript("OnClick", function(checkbox)
                UnitFrames:SetUnitTextSetting(unitKey, kind, "noShadow",
                    checkbox:GetChecked() and true or false)
                UpdateRow()
            end)
        end

        unitFrameBlocks[unitKey] = {
            title = unitTitle,
            resetButton = resetButton,
            presetButton = presetButton,
        }
        unitFrameUpdaters[#unitFrameUpdaters + 1] = function()
            for rowIndex = 1, #rowUpdaters do
                rowUpdaters[rowIndex]()
            end
        end
    end

    -- Sentinel that marks the real bottom of the page content.
    local contentEnd = CreateFrame("Frame", nil, content)
    contentEnd:SetPoint("TOPLEFT", unitBlockAnchor, "BOTTOMLEFT", 0,
        -(#UNIT_FRAME_UNIT_ORDER * unitBlockHeight) - 14)
    contentEnd:SetSize(1, 1)

    -- The native UIPanelScrollFrameTemplate scrollbar (arrows + thumb) is used.
    if type(scrollFrame.EnableMouseWheel) == "function" then
        pcall(scrollFrame.EnableMouseWheel, scrollFrame, true)
    end

    local function UpdateContentHeight()
        if not UnitFrames:IsEnabled() then
            local topOK, top = pcall(function() return content:GetTop() end)
            local bottomOK, bottom = pcall(function() return unitFramesEnableCheckBox:GetBottom() end)
            if topOK and bottomOK and type(top) == "number" and type(bottom) == "number" then
                local height = top - bottom + 20
                if height > 20 then
                    content:SetHeight(height)
                end
            end
            if type(scrollFrame.UpdateScrollChildRect) == "function" then
                pcall(scrollFrame.UpdateScrollChildRect, scrollFrame)
            end
            return
        end
        if type(content.GetTop) == "function" and type(contentEnd.GetTop) == "function" then
            local topOK, top = pcall(content.GetTop, content)
            local bottomOK, bottom = pcall(contentEnd.GetTop, contentEnd)
            if topOK and bottomOK and type(top) == "number" and type(bottom) == "number" then
                local height = top - bottom + 18
                if height > 20 then
                    content:SetHeight(height)
                end
            end
        end
        if type(scrollFrame.UpdateScrollChildRect) == "function" then
            pcall(scrollFrame.UpdateScrollChildRect, scrollFrame)
        end
    end

    SyncUnitFramesPanel = function()
        for updaterIndex = 1, #unitFrameUpdaters do
            unitFrameUpdaters[updaterIndex]()
        end
    end

    local function SetUnitFrameControlsEnabled(enabled)
        for widgetIndex = 1, #unitFrameToggleWidgets do
            local widget = unitFrameToggleWidgets[widgetIndex]
            if widget then
                if enabled then
                    if type(widget.Enable) == "function" then
                        pcall(widget.Enable, widget)
                    end
                elseif type(widget.Disable) == "function" then
                    pcall(widget.Disable, widget)
                end
            end
        end
        for widgetIndex = 1, #unitFrameSectionWidgets do
            local widget = unitFrameSectionWidgets[widgetIndex]
            if widget then
                if enabled then
                    if type(widget.Show) == "function" then
                        pcall(widget.Show, widget)
                    end
                elseif type(widget.Hide) == "function" then
                    pcall(widget.Hide, widget)
                end
            end
        end
    end
    panel.SetUnitFrameControlsEnabled = SetUnitFrameControlsEnabled
    SetUnitFrameControlsEnabled(UnitFrames:IsEnabled())

    panel.UpdateContentHeight = UpdateContentHeight
    panel.unitFramesEnableCheckBox = unitFramesEnableCheckBox
    panel.nameplatesOnlyInCombatCheckBox = nameplatesCheckBox
    panel.friendlyNpcOnlyNameCheckBox = friendlyNpcOnlyNameCheckBox
    panel.npcNameSizeStepper = npcNameSizeStepper
    panel.questMarksCheckBox = questMarksCheckBox
    panel.raidQuestMarksCheckBox = raidQuestMarksCheckBox
    panel.groupEliteQuestMarksCheckBox = groupEliteQuestMarksCheckBox
    panel.breadcrumbWarningCheckBox = breadcrumbWarningCheckBox
    panel.breadcrumbWarningLabel = breadcrumbWarningLabel
    panel.UpdateNpcNameSize = UpdateNpcNameSize
    panel.SetNpcNameSizeEnabled = SetNpcNameSizeEnabled
    panel.advancedEnableCheckBox = advancedEnableCheckBox
    panel.advancedSharpenCheckBox = advancedSharpenCheckBox
    panel.advancedSmallObjectsCheckBox = advancedSmallObjectsCheckBox
    panel.advancedRows = advancedRows
    panel.unitFrameSyncers = { function()
        SyncUnitFramesPanel()
        if type(panel.SetUnitFrameControlsEnabled) == "function" then
            panel.SetUnitFrameControlsEnabled(UnitFrames:IsEnabled())
        end
        UpdateContentHeight()
    end }
    panel.unitFrameBlocks = unitFrameBlocks
    UpdateContentHeight()

    -- Widget logic -------------------------------------------------------------
    panel.enableCheckBox = enableCheckBox
    panel.tooltipCheckBox = tooltipCheckBox
    panel.classColorCheckBox = classColorCheckBox
    panel.yellowBagCheckBox = yellowBagCheckBox
    panel.actionBarNumbersCheckBox = actionBarNumbersCheckBox
    panel.barSizeStepper = barSizeStepper
    panel.UpdateBarSize = UpdateBarSize
    panel.darknessControl = darknessControl

    local function UpdateControlsEnabledState()
        panel.darknessControl:SetEnabled(WindowsBorders:IsEnabled() or WindowsBorders:IsTooltipsEnabled())
    end

    local function RefreshPanelWidgets()
        updatingControls = true
        panel.enableCheckBox:SetChecked(WindowsBorders:IsEnabled())
        panel.tooltipCheckBox:SetChecked(WindowsBorders:IsTooltipsEnabled())
        panel.classColorCheckBox:SetChecked(WindowsBorders:IsClassColorEnabled())
        if panel.unitFramesEnableCheckBox then
            panel.unitFramesEnableCheckBox:SetChecked(UnitFrames:IsEnabled())
        end
        if panel.nameplatesOnlyInCombatCheckBox then
            panel.nameplatesOnlyInCombatCheckBox:SetChecked(Nameplates:IsEnabled())
        end
        if panel.friendlyNpcOnlyNameCheckBox then
            panel.friendlyNpcOnlyNameCheckBox:SetChecked(
                Nameplates:IsFriendlyNpcOnlyNameEnabled())
        end
        if panel.questMarksCheckBox then
            panel.questMarksCheckBox:SetChecked(QuestMarks:IsEnabled())
        end
        if panel.raidQuestMarksCheckBox then
            panel.raidQuestMarksCheckBox:SetChecked(QuestMarks:IsRaidEnabled())
        end
        if panel.groupEliteQuestMarksCheckBox then
            panel.groupEliteQuestMarksCheckBox:SetChecked(
                QuestMarks:IsGroupEliteEnabled())
        end
        if panel.breadcrumbWarningCheckBox then
            panel.breadcrumbWarningCheckBox:SetChecked(
                QuestMarks:IsBreadcrumbEnabled())
        end
        if panel.UpdateNpcNameSize then
            panel.UpdateNpcNameSize()
        end
        if panel.SetNpcNameSizeEnabled then
            panel.SetNpcNameSizeEnabled(true)
        end
        if panel.advancedEnableCheckBox then
            panel.advancedEnableCheckBox:SetChecked(Advanced:IsEnabled())
        end
        if panel.advancedSharpenCheckBox then
            panel.advancedSharpenCheckBox:SetChecked(Advanced:GetSharpen())
        end
        if panel.advancedSmallObjectsCheckBox then
            panel.advancedSmallObjectsCheckBox:SetChecked(Advanced:GetSmallObjects())
        end
        if panel.advancedRows then
            for advancedIndex = 1, #panel.advancedRows do
                panel.advancedRows[advancedIndex].update()
            end
        end
        panel.yellowBagCheckBox:SetChecked(WindowsBorders:IsYellowBagNumbersEnabled())
        panel.actionBarNumbersCheckBox:SetChecked(WindowsBorders:IsYellowActionBarNumbersEnabled())
        if panel.UpdateBarSize then
            panel.UpdateBarSize()
        end
        panel.darknessControl:SetValue(WindowsBorders:GetDarkness())
        updatingControls = false
        UpdateControlsEnabledState()
        if MC.UpdateBreadcrumbControlState then
            MC:UpdateBreadcrumbControlState()
        end
        local unitFrameSyncers = panel.unitFrameSyncers
        if unitFrameSyncers then
            for syncIndex = 1, #unitFrameSyncers do
                unitFrameSyncers[syncIndex]()
            end
        end
    end

    panel.RefreshFromSettings = RefreshPanelWidgets

    -- Optional callbacks used by Blizzard's Settings frame (Apply, Defaults
    -- and Refresh buttons). Harmless on clients that do not call them.
    panel.OnCommit = function()
        UnitFrames:Apply()
        if WindowsBorders:IsEnabled() or WindowsBorders:IsTooltipsEnabled() then
            WindowsBorders:Apply()
            WindowsBorders:ApplySoon()
        elseif not WindowsBorders:IsClassColorEnabled() then
            WindowsBorders:Restore()
        end
    end

    panel.OnDefault = function()
        UnitFrames:ResetAll()
        WindowsBorders:ResetDefaults()
        Nameplates:ResetDefaults()
        QuestMarks:ResetDefaults()
        Advanced:ResetDefaults()
        RefreshPanelWidgets()
    end

    panel.OnRefresh = function()
        RefreshPanelWidgets()
    end

    -- Classic InterfaceOptions frames look for these fields instead of the
    -- modern On* callbacks (harmless on clients that do not use them).
    panel.default = function()
        UnitFrames:ResetAll()
        WindowsBorders:ResetDefaults()
        Nameplates:ResetDefaults()
        QuestMarks:ResetDefaults()
        Advanced:ResetDefaults()
        RefreshPanelWidgets()
    end

    panel.refresh = function()
        RefreshPanelWidgets()
    end

    panel.okay = function()
    end

    panel.enableCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        local enabled = self:GetChecked() and true or false
        WindowsBorders:SetEnabled(enabled, true)
        UpdateControlsEnabledState()
    end)

    panel.tooltipCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        local enabled = self:GetChecked() and true or false
        WindowsBorders:SetTooltipsEnabled(enabled, true)
        UpdateControlsEnabledState()
    end)

    panel.classColorCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        local enabled = self:GetChecked() and true or false
        WindowsBorders:SetClassColorEnabled(enabled, true)
    end)

    panel.yellowBagCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        local enabled = self:GetChecked() and true or false
        WindowsBorders:SetYellowBagNumbersEnabled(enabled, true)
    end)

    panel.actionBarNumbersCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        local enabled = self:GetChecked() and true or false
        WindowsBorders:SetYellowActionBarNumbersEnabled(enabled, true)
    end)

    panel.unitFramesEnableCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        local enabled = self:GetChecked() and true or false
        UnitFrames:SetEnabled(enabled, true)
        if type(panel.SetUnitFrameControlsEnabled) == "function" then
            panel.SetUnitFrameControlsEnabled(enabled)
        end
    end)

    panel.nameplatesOnlyInCombatCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        local enabled = self:GetChecked() and true or false
        Nameplates:SetEnabled(enabled, true)
    end)

    panel.friendlyNpcOnlyNameCheckBox:SetScript("OnClick", function(self)
        if updatingControls then
            return
        end
        local enabled = self:GetChecked() and true or false
        Nameplates:SetFriendlyNpcOnlyName(enabled, true)
        if panel.SetNpcNameSizeEnabled then
            panel.SetNpcNameSizeEnabled(true)
        end
    end)

    panel.darknessControl:SetOnChanged(function(value)
        if updatingControls then
            return
        end
        WindowsBorders:SetDarkness(value, true)
    end)

    if panel.darknessControl.slider
        and type(panel.darknessControl.slider.EnableMouseWheel) == "function" then
        panel.darknessControl.slider:EnableMouseWheel(true)
        panel.darknessControl.slider:SetScript("OnMouseWheel", function(_, delta)
            if not WindowsBorders:IsEnabled() and not WindowsBorders:IsTooltipsEnabled() then
                return
            end
            local step = (delta > 0) and 1 or -1
            if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
                step = step * 10
            end
            local value = panel.darknessControl:GetValue() + step
            if value < DARKNESS_MIN then
                value = DARKNESS_MIN
            elseif value > DARKNESS_MAX then
                value = DARKNESS_MAX
            end
            panel.darknessControl:SetValue(value)
            WindowsBorders:SetDarkness(value, true)
        end)
    end

    AddTooltip(panel.enableCheckBox, "Window Borders",
        "Darkens the native Blizzard window borders. When disabled, the original " ..
        "window border colors are restored.")
    AddTooltip(panel.tooltipCheckBox, "Tooltip Border",
        "Also darkens the borders of Blizzard (and addon) tooltips, using the " ..
        "same Darkness Level.")
    AddTooltip(panel.classColorCheckBox, "Class Color Button",
        "Tints the action bar buttons with your class color when they are " ..
        "pressed, mouseovered or activated.")
    AddTooltip(panel.yellowBagCheckBox, "WoW Yellow Bag Bar Numbers",
        "Colors the numbers of the BAG BAR slots with WoW's yellow.")
    AddTooltip(panel.actionBarNumbersCheckBox, "WoW Yellow Action Bar Keybinds",
        "Colors the keybind labels (1, 2, Shift+1, ...) of the action bar buttons " ..
        "with WoW's yellow. Item stack counts are left untouched.")
    AddTooltip(panel.nameplatesOnlyInCombatCheckBox, "Enemy Plates: Combat Mode",
        "Hides enemy nameplates outside combat, keeping your current target, " ..
        "units already in combat and active quest objectives visible. Uses the " ..
        "client's own 'Show Enemy Nameplates' setting; out of combat only the " ..
        "NPC name the client draws for the unit stays.")
    AddTooltip(panel.npcNameSizeStepper.leftButton, "Name Size",
        "Font size applied to all name-only plates (NPC, enemy and player " ..
        "names), including the friendly NPC title line (6 to 20).")
    AddTooltip(panel.friendlyNpcOnlyNameCheckBox, "Friendly NPCs: Name Only",
        "Shows friendly NPC nameplates as names only, always green, using the " ..
        "client's own name text. Player nameplates keep the client layout but " ..
        "receive the same name decoration. Skipped in combat and in " ..
        "dungeons/raids, where the client protects friendly nameplates.")
    AddTooltip(panel.darknessControl.slider or panel.darknessControl.frame, "Darkness Level",
        "0 makes the borders completely dark, 100 keeps the original " ..
        "Blizzard brightness. Applies to windows and tooltips instantly.")

    panel:SetScript("OnShow", function(self)
        if type(self.RefreshFromSettings) == "function" then
            self:RefreshFromSettings()
        end
        if type(self.UpdateContentHeight) == "function" then
            self.UpdateContentHeight()
        end
        WindowsBorders:ApplySoon()
    end)

    -- The options panel itself must never be darkened.
    WindowsBorders:ExcludeFrame(panel)

    -- Start from the saved settings instead of the widget defaults.
    RefreshPanelWidgets()

    self.optionsPanel = panel
    self:UpdateBreadcrumbControlState()
    return panel
end

----------------------------------------------------------------------------
-- Options registration (Blizzard default options interface)
----------------------------------------------------------------------------

-- Modern clients (retail-style, Blizzard Settings API).
function MC:RegisterModernCategory()
    if type(Settings) ~= "table"
        or type(Settings.RegisterCanvasLayoutCategory) ~= "function"
        or type(Settings.RegisterAddOnCategory) ~= "function" then
        return false
    end

    local category = self.settingsCategory
    if not category then
        local ok, result = pcall(Settings.RegisterCanvasLayoutCategory, self.optionsPanel, PANEL_NAME)
        if not ok or not result then
            return false
        end
        category = result
        self.settingsCategory = category
    end

    local ok = pcall(Settings.RegisterAddOnCategory, category)
    if not ok then
        return false
    end

    self.category = category
    self.panelRegistered = true
    return true
end

-- Legacy clients (classic InterfaceOptions API).
function MC:RegisterLegacyCategory()
    if type(InterfaceOptions_AddCategory) ~= "function" or not self.optionsPanel then
        return false
    end
    local ok = pcall(InterfaceOptions_AddCategory, self.optionsPanel)
    if not ok then
        return false
    end
    self.panelRegistered = true
    return true
end

----------------------------------------------------------------------------
----------------------------------------------------------------------------
function MC:RegisterOptionsPanel()
    if self.panelRegistered then
        return true
    end
    if not self.optionsPanel then
        return false
    end
    if self:RegisterModernCategory() then
        return true
    end
    return self:RegisterLegacyCategory()
end

function MC:OpenOptions()
    if not self.panelRegistered then
        self:RegisterOptionsPanel()
    end

    if self.panelRegistered then
        -- Modern clients: open the addon category inside the Settings window.
        if self.category and type(Settings) == "table"
            and type(Settings.OpenToCategory) == "function" then
            local categoryID
            if type(self.category.GetID) == "function" then
                local ok, value = pcall(self.category.GetID, self.category)
                if ok and type(value) == "number" then
                    categoryID = value
                end
            end
            if categoryID and pcall(Settings.OpenToCategory, categoryID) then
                return
            end
            if pcall(Settings.OpenToCategory, PANEL_NAME) then
                return
            end
        end

        -- Legacy clients: open the Interface Options frame on our panel.
        if type(InterfaceOptionsFrame_OpenToCategory) == "function" and self.optionsPanel then
            local target = self.optionsPanel
            if not pcall(InterfaceOptionsFrame_OpenToCategory, target) then
                if type(target.name) == "string" then
                    target = target.name
                    pcall(InterfaceOptionsFrame_OpenToCategory, target)
                end
            end
            -- Calling it twice is the classic workaround for the legacy frame.
            pcall(InterfaceOptionsFrame_OpenToCategory, target)
            return
        end

        Print("Open the game options and select the AddOns tab to configure this addon.")
        return
    end

    -- Last resort for clients without a usable options API: plain window.
    local ok, err = pcall(self.ShowStandalonePanel, self)
    if not ok then
        Print("The standalone options window could not be created: %s", tostring(err))
    end
end

----------------------------------------------------------------------------
-- Fallback standalone window (only used when no options API is available)
----------------------------------------------------------------------------

function MC:ShowStandalonePanel()
    local panel = self.optionsPanel
    if not panel then
        Print("The options panel is not available on this client.")
        return
    end

    if not panel.standalone then
        panel.standalone = true
        panel:SetParent(UIParent)
        panel:ClearAllPoints()
        panel:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        panel:SetSize(600, 440)
        panel:SetFrameStrata("DIALOG")
        panel:EnableMouse(true)

        local hasBackdrop = false
        if type(panel.SetBackdrop) == "function" then
            hasBackdrop = pcall(panel.SetBackdrop, panel, {
                bgFile   = "Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                tile     = true,
                tileSize = 32,
                edgeSize = 32,
                insets   = { left = 11, right = 12, top = 12, bottom = 11 },
            })
        end
        if not hasBackdrop then
            -- Modern plain frames have no backdrop support: draw a background
            -- texture so the fallback window stays readable.
            local background = panel:CreateTexture(nil, "BACKGROUND")
            background:SetTexture("Interface\\Tooltips\\UI-Tooltip-Background")
            background:SetAllPoints(panel)
            background:SetVertexColor(0, 0, 0)
            background:SetAlpha(0.85)
        end

        -- Let the player move the fallback window around.
        if type(panel.SetMovable) == "function" then
            panel:SetMovable(true)
        end
        if type(panel.SetClampedToScreen) == "function" then
            panel:SetClampedToScreen(true)
        end
        if type(panel.RegisterForDrag) == "function" then
            panel:RegisterForDrag("LeftButton")
            panel:SetScript("OnDragStart", function(self)
                self:StartMoving()
            end)
            panel:SetScript("OnDragStop", function(self)
                self:StopMovingOrSizing()
            end)
        end

        local heading = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        heading:SetPoint("TOP", panel, "TOP", 0, -18)
        heading:SetText(ADDON_TITLE)

        local closeButton
        local closeOK, templateButton = pcall(CreateFrame, "Button", nil, panel, "UIPanelCloseButton")
        if closeOK and templateButton then
            closeButton = templateButton
        else
            closeButton = CreateFrame("Button", nil, panel)
            closeButton:SetSize(24, 24)
            local closeLabel = closeButton:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
            closeLabel:SetPoint("CENTER", closeButton, "CENTER", 0, 0)
            closeLabel:SetText("X")
        end
        closeButton:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -4)
        closeButton:SetScript("OnClick", function()
            panel:Hide()
        end)

        if type(UISpecialFrames) == "table" then
            local alreadyRegistered = false
            for i = 1, #UISpecialFrames do
                if UISpecialFrames[i] == PANEL_GLOBAL_NAME then
                    alreadyRegistered = true
                    break
                end
            end
            if not alreadyRegistered then
                table.insert(UISpecialFrames, PANEL_GLOBAL_NAME)
            end
        end
    end

    panel:Show()
    if type(panel.RefreshFromSettings) == "function" then
        panel:RefreshFromSettings()
    end
end

----------------------------------------------------------------------------
-- Synchronisation with the options panel
----------------------------------------------------------------------------

-- Breadcrumb warnings depend on AllTheThings; without it the option stays
-- visible but disabled, and no warning icon is ever applied.
function MC:UpdateBreadcrumbControlState()
    local available = QuestMarks:IsBreadcrumbAvailable()
    local panel = self.optionsPanel
    if panel then
        local checkbox = panel.breadcrumbWarningCheckBox
        if checkbox then
            checkbox:SetChecked(QuestMarks:IsBreadcrumbEnabled())
            if available then
                pcall(checkbox.Enable, checkbox)
            else
                pcall(checkbox.Disable, checkbox)
            end
            checkbox:SetAlpha(available and 1 or 0.5)
        end
        local label = panel.breadcrumbWarningLabel
        if label then
            label:SetText(available and "Show Breadcrumb Warning"
                or "Show Breadcrumb Warning (needs AllTheThings)")
        end
    end
    local control = self.breadcrumbNativeControl
    if control then
        if type(control.SetEnabled) == "function" then
            pcall(control.SetEnabled, control, available)
        elseif available and type(control.Enable) == "function" then
            pcall(control.Enable, control)
        elseif not available and type(control.Disable) == "function" then
            pcall(control.Disable, control)
        end
        if type(control.SetAlpha) == "function" then
            pcall(control.SetAlpha, control, available and 1 or 0.5)
        end
    end
end

-- Native slider/checkbox rows keep their displayed value until the page is
-- rebuilt. Reset buttons change the settings outside the row controls, so
-- force a rebuild of the current category (keeping the scroll position).
function MC:RefreshNativeOptionsValues()
    if not self.nativeOptions or not self.category then
        return
    end

    if self.nativeControls then
        for control in pairs(self.nativeControls) do
            if control and type(control.GetSetting) == "function"
                and type(control.SetValue) == "function" then
                local settingOK, setting = pcall(control.GetSetting, control)
                if settingOK and setting and type(setting.GetValue) == "function" then
                    local valueOK, value = pcall(setting.GetValue, setting)
                    if valueOK then
                        pcall(control.SetValue, control, value)
                    end
                end
            end
        end
    end

end

function MC:SyncOptionsPanel()
    if self.nativeOptions then
        -- Update the visible sliders/checkboxes from their settings after a
        -- Reset/Preset.  No DisplayCategory/RepairDisplay: those Blizzard
        -- internals taint search/Keybindings on this client.
        if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
            pcall(C_Timer.After, 0, function()
                MC:RefreshNativeOptionsValues()
            end)
        else
            self:RefreshNativeOptionsValues()
        end
        return
    end

    local panel = self.optionsPanel
    if panel and type(panel.RefreshFromSettings) == "function" then
        panel:RefreshFromSettings()
    end
end

----------------------------------------------------------------------------
-- Lifecycle
----------------------------------------------------------------------------

function MC:Initialize()
    if self.initialized then
        return
    end
    self.initialized = true

    GetDb()
    -- One-time migration: bag numbers are opt-in now (they used to be on by
    -- default and colored numbers on buttons where it was never requested).
    do
        local db = GetDb()
        if type(db.migrations) ~= "table" then
            db.migrations = {}
        end
        if not db.migrations.bagBarNumbers then
            db.modules.windowsBorders.yellowBagNumbers = true
            db.migrations.bagBarNumbers = true
        end
        -- Target of Target/Focus: 6.5 is the *preset* value only.  An earlier
        -- build wrote it as the default; clear those to the client's own size.
        if db.version ~= nil then
            db.version = nil
        end
        if db.modules.windowsBorders.bagNumberSize ~= nil then
            db.modules.windowsBorders.bagNumberSize = nil
        end
        -- New defaults (2026-11-09 play-test): migrate only values that still
        -- hold the previous defaults, so custom choices are preserved.
        if not db.migrations.barNumberSize95 then
            local wb = db.modules and db.modules.windowsBorders
            if type(wb) == "table" and wb.barNumberSize == 13 then
                wb.barNumberSize = BAR_NUMBER_SIZE_DEFAULT
            end
            db.migrations.barNumberSize95 = true
        end
        if not db.migrations.npcNameSize9 then
            local np = db.modules and db.modules.nameplates
            if type(np) == "table" and np.npcNameSize == 10 then
                np.npcNameSize = NPC_NAME_SIZE_DEFAULT
            end
            db.migrations.npcNameSize9 = true
        end
        if not db.migrations.npcNameSize10 then
            local np = db.modules and db.modules.nameplates
            if type(np) == "table" and db.migrations.npcNameSize9
                and np.npcNameSize == 9 then
                np.npcNameSize = NPC_NAME_SIZE_DEFAULT
            end
            db.migrations.npcNameSize10 = true
        end
        if not db.migrations.npcNameSize11 then
            local np = db.modules and db.modules.nameplates
            if type(np) == "table" and np.npcNameSize == 10 then
                np.npcNameSize = NPC_NAME_SIZE_DEFAULT
            end
            db.migrations.npcNameSize11 = true
        end
        if not db.migrations.totPresetOnly then
            local unitFrames = db.modules.unitFrames
            if type(unitFrames) == "table" and type(unitFrames.units) == "table" then
                local keys = { "targetoftarget", "targetoffocus" }
                for keyIndex = 1, #keys do
                    local unit = unitFrames.units[keys[keyIndex]]
                    if type(unit) == "table" then
                        if type(unit.name) == "table" and unit.name.size == 6.5 then
                            unit.name.size = nil
                        end
                        -- Name-only units: purge settings that no longer have
                        -- any UI row (they would stay applied forever).
                        unit.health = nil
                        unit.resource = nil
                    end
                end
            end
            db.migrations.totPresetOnly = true
        end
    end

    -- Advanced Settings cleanup: the first build stored a numeric lodCullSize
    -- and an originals table.  The row is now a checkbox and disabling resets
    -- to cvar_default, so both fields are obsolete.
    do
        local advanced = db.modules and db.modules.advanced
        if type(advanced) == "table" then
            advanced.lodCullSize = nil
            advanced.originals = nil
            advanced.shadowTexture = nil
        end
    end

    if MC.nativeRegistrarAvailable then
        -- The native page is built by the file-load SettingsRegistrar entry.
        -- If it has not registered anything shortly after load, fall back to
        -- the canvas panel so the settings are always reachable.
        if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
            C_Timer.After(3, function()
                if not MC.panelRegistered then
                    MC:BuildCanvasOptionsPanel()
                end
            end)
        else
            MC:BuildCanvasOptionsPanel()
        end
    else
        MC:BuildCanvasOptionsPanel()
    end
end

function MC:OnLogin()
    if not self.initialized then
        self:Initialize()
    end
    if not self.loginComplete then
        self.loginComplete = true
        self:RegisterOptionsPanel()
        WindowsBorders:InstallGlobalHooks()
        WindowsBorders:Refresh()
        -- Pre-tint the Game Menu while hidden: it appears already dark, with
        -- no one-frame flash when the player presses Escape.
        if _G.GameMenuFrame then
            WindowsBorders:ApplyGameMenu()
        end
        WindowsBorders:ApplySoon()
        UnitFrames:Refresh()
        Nameplates:Refresh()
        QuestMarks:Install()
        QuestMarks:RefreshBreadcrumbAvailability()
        Advanced:ApplyOnLogin()
        WindowsBorders:StartRefreshSweeps()
        WindowsBorders:StartNewFrameWatcher()
        WindowsBorders:StartPeriodicRefresh()
        return
    end
    self:RegisterOptionsPanel()
end

function MC:HandleEvent(event, arg1)
    if not QuestMarks.installed then
        QuestMarks:Install()
    end
    if event == "ADDON_LOADED" then
        if not self.initialized then
            -- With the chunk vararg available the first ADDON_LOADED after our
            -- file has executed is always our own addon. Without varargs
            -- (very old clients) we fall back to the first ADDON_LOADED event.
            if not CHUNK_ADDON_NAME or arg1 == nil or arg1 == ADDON_NAME then
                self:Initialize()
            end
        else
            if type(arg1) == "string"
                and (arg1 == "Baganator" or arg1 == "Bagnator") then
                WindowsBorders:InstallBaganatorHooks()
            end
            if type(arg1) == "string"
                and (arg1 == "AllTheThings" or arg1 == "ATTC") then
                QuestMarks:RefreshBreadcrumbAvailability()
            end
            if type(arg1) == "string" and string.sub(arg1, 1, 9) == "Blizzard_" then
                -- Blizzard modules may load after this addon; once Settings is
                -- available our category can be registered, and the quest
                -- frame can be decorated.
                QuestMarks:Install()
                if not self.panelRegistered then
                    self:RegisterOptionsPanel()
                end
            end
            -- Any addon (Journalator, etc.) may have created its windows while
            -- loading; refresh once so Darkness finds them immediately.
            if self.initialized and self.loginComplete
                and WindowsBorders:IsAnyFeatureEnabled() then
                local now = type(GetTime) == "function" and GetTime() or nil
                if not now or not self.lastAddonRefresh
                    or (now - self.lastAddonRefresh) >= 10 then
                    self.lastAddonRefresh = now
                    WindowsBorders:RequestRefresh()
                end
            end
        end
    elseif event == "VARIABLES_LOADED" then
        self:OnLogin()
    elseif event == "PLAYER_LOGIN" then
        self:OnLogin()
    elseif event == "PLAYER_ENTERING_WORLD" then
        self:OnLogin()
        if WindowsBorders:IsAnyFeatureEnabled() then
            WindowsBorders:RequestRefresh()
        end
        UnitFrames:Refresh()
        if Nameplates:IsAnyFeatureEnabled() or Nameplates:HasPendingCVarRestore() then
            Nameplates:Refresh()
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if self.initialized and Nameplates:IsAnyFeatureEnabled() then
            Nameplates:OnPlateAdded(arg1)
        end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if self.initialized and Nameplates:IsAnyFeatureEnabled() then
            Nameplates:OnPlateRemoved(arg1)
        end
    elseif event == "CVAR_UPDATE" then
        if self.initialized and type(arg1) == "string"
            and Nameplates:IsAnyFeatureEnabled() then
            if string.sub(arg1, 1, 8) == "UnitName" then
                -- The game's "NPC Names" option changed: drop the cached name
                -- rules (including the NPC CVar snapshot) and re-evaluate now.
                Nameplates:InvalidateNameRuleCache()
                Nameplates:ForceReapplyAll()
            elseif arg1 == "nameplateStyle" or arg1 == "nameplateSize"
                or arg1 == "nameplateShowClassColor"
                or arg1 == "nameplateShowFriendlyClassColor"
                or arg1 == "nameplateShowOnlyNameForFriendlyPlayerUnits"
                or arg1 == "nameplateShowFriendlyPlayerMinions" then
                -- These client options reset the name font or the friendly
                -- minion display: re-assert ours.
                Nameplates:ForceReapplyAll()
            end
        end
    elseif event == "UNIT_FLAGS" or event == "UNIT_FACTION" then
        if self.initialized and Nameplates:IsAnyFeatureEnabled()
            and type(arg1) == "string"
            and string.sub(arg1, 1, 9) == "nameplate" then
            Nameplates:MarkPlateForReapply(arg1)
            if PlayerInCombat() then
                -- Apply just this plate: unit combat state changed and the
                -- normal refresh path is disabled in combat.
                local plate = Nameplates:GetPlateForUnit(arg1)
                if plate then
                    Nameplates:ApplyPlate(plate)
                end
            else
                Nameplates:RequestRefresh(arg1)
            end
        end
    elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED"
        or event == "QUEST_COMPLETE" or event == "QUEST_TURNED_IN"
        or event == "QUEST_REMOVED" then
        if self.initialized and Nameplates:IsAnyFeatureEnabled() then
            -- Quest state changed: the cached quest relation of every plate
            -- must be discarded (other refreshes only drop the named unit).
            Nameplates:InvalidateNameRuleCache()
            Nameplates:RequestRefresh()
        end
    elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
        if self.initialized then
            if WindowsBorders:IsAnyFeatureEnabled() then
                WindowsBorders:RequestRefresh()
            end
            UnitFrames:Refresh()
            if Nameplates:IsAnyFeatureEnabled() then
                Nameplates:ForceReapplyAll()
            end
        end
    elseif event == "ACTIONBAR_UPDATE_STATE" or event == "ACTIONBAR_PAGE_CHANGED"
        or event == "UPDATE_BINDINGS" then
        -- Recolour the existing keybind records only.  Refreshing here scanned
        -- the whole UIParent tree on every action-bar state change, a steady
        -- CPU/garbage source; the ActionButton_* hooks also re-apply.
        if self.initialized and WindowsBorders:IsYellowActionBarNumbersEnabled() then
            WindowsBorders:ApplyActionBarNumbersDeferred()
        end
    elseif event == "GROUP_ROSTER_UPDATE" then
        if self.initialized then
            -- Party members/frames are created or reshuffled here.  Register
            -- the modern PartyFrame.MemberFrameN bar texts before the light
            -- apply; missing records here left the health/resource text
            -- invisible after a /reload.
            if UnitFrames:IsEnabled() and not PlayerInCombat() then
                UnitFrames:EnsureBarTexts("party")
            end
            UnitFrames:RefreshDynamic()
            if Nameplates:IsAnyFeatureEnabled() then
                Nameplates:RequestRefresh()
            end
        end
    elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" then
        if self.initialized then
            UnitFrames:RefreshDynamic()
            if Nameplates:IsAnyFeatureEnabled() then
                if PlayerInCombat() then
                    -- The target may have changed in combat; re-evaluate the
                    -- per-unit plate rule now instead of showing all plates.
                    Nameplates:RefreshCurrent(true)
                else
                    Nameplates:RequestRefresh()
                end
            end
        end
    elseif event == "BANKFRAME_OPENED" then
        if self.initialized and WindowsBorders:IsEnabled() then
            -- Bagnator builds the bank panel a moment after the bank event.
            -- Retry a few times, bounded, instead of waiting for the 30 s
            -- periodic refresh; each pass only visits visible windows.
            local function scanShown()
                if not WindowsBorders:IsEnabled() then
                    return false
                end
                local namedFound = WindowsBorders:TrackBagnatorWindows()
                local bankFound = WindowsBorders:TintBankWindow()
                local shownFound = WindowsBorders:RefreshShownWindows()
                return namedFound or bankFound or shownFound
            end
            scanShown()
            if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
                pcall(C_Timer.After, 0.1, scanShown)
                pcall(C_Timer.After, 0.4, scanShown)
                pcall(C_Timer.After, 0.9, scanShown)
                -- Baganator's bank view can be nested behind an already
                -- tracked parent.  The periodic full Refresh is what
                -- eventually caught it, so run one bounded full refresh now
                -- (0.35 s) instead of waiting 30 s.  Event-driven only.
                local function fullRefresh()
                    if WindowsBorders:IsEnabled() then
                        WindowsBorders:RequestRefresh()
                    end
                end
                pcall(C_Timer.After, 0.35, fullRefresh)
                -- A second pass catches borders/art built just after the first
                -- scan on the very first bank open.
                pcall(C_Timer.After, 1.1, fullRefresh)
            end
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- Entering combat: apply the per-unit rule once; do not show all.
        if Nameplates:IsAnyFeatureEnabled() then
            Nameplates:OnCombatStart()
        end
        if UnitFrames:IsEnabled() and UnitFrames:IsHappinessNameEnabled() then
            UnitFrames:ApplyPetHappinessName()
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if UnitFrames.petHappinessIconPending then
            UnitFrames.petHappinessIconPending = nil
            UnitFrames:ApplyPetHappinessName()
        end
        if UnitFrames.petHappinessPending then
            UnitFrames.petHappinessPending = nil
            UnitFrames:ApplyPetHappinessName()
        end
        if UnitFrames.combatRefreshPending then
            UnitFrames.combatRefreshPending = nil
            if UnitFrames:IsEnabled() then
                UnitFrames:Apply()
            else
                UnitFrames:RestoreAll()
            end
        end
        if WindowsBorders.bagRefreshPending then
            WindowsBorders.bagRefreshPending = nil
            if WindowsBorders:IsYellowBagNumbersEnabled() then
                WindowsBorders:ApplyBagNumbers()
            else
                WindowsBorders:RestoreBagNumbers()
            end
        end
        -- Advanced Settings: finish a CVar apply/restore that had to wait for
        -- the combat lockdown.
        Advanced:FlushPending()
        -- Leaving combat: hide enemy nameplates again (if enabled), or finish
        -- a CVar restore that had to wait for the lockdown.
        if Nameplates:IsAnyFeatureEnabled() or Nameplates:HasPendingCVarRestore() then
            Nameplates:OnCombatEnd()
        end
    elseif event == "UNIT_HAPPINESS" or event == "PET_BAR_UPDATE"
        or (event == "UNIT_PET" and (arg1 == nil or arg1 == "player")) then
        if self.initialized then
            UnitFrames:ApplyPetHappinessName()
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        if self.initialized and WindowsBorders:IsYellowBagNumbersEnabled() then
            WindowsBorders:RefreshBagNumbers()
            -- Re-assert after the client's own container update has run.
            if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
                pcall(C_Timer.After, 0.1, function()
                    if MC.initialized and WindowsBorders:IsYellowBagNumbersEnabled() then
                        WindowsBorders:RefreshBagNumbers()
                    end
                end)
            else
                WindowsBorders:ApplyBagNumbers()
            end
        end
    end
end

function MC:OnEvent(event, arg1)
    local ok, err = pcall(self.HandleEvent, self, event, arg1)
    if not ok then
        self.eventErrorCount = (self.eventErrorCount or 0) + 1
        if self.eventErrorCount <= 5 then
            Print("Error while handling event '%s': %s", tostring(event), tostring(err))
        end
    end
end

----------------------------------------------------------------------------
-- Slash commands
----------------------------------------------------------------------------

local function ShowHelp()
    Print("MC - WoW Forever Polished v" .. ADDON_VERSION .. " commands:")
    Print("  |cffffff00/mc|r - open the settings panel")
    Print("  |cffffff00/mc borders <0-100>|r - set the border darkness (0 = dark, 100 = original)")
    Print("  |cffffff00/mc on|off|toggle|r - enable or disable window borders")
    Print("  |cffffff00/mc tooltips on|off|r - enable or disable tooltip borders")
    Print("  |cffffff00/mc classcolor on|off|r - enable or disable class-colored action buttons")
    Print("  |cffffff00/mc yellowbags on|off|r - enable or disable yellow bag bar numbers")
    Print("  |cffffff00/mc uf on|off|r - enable or disable the unit frame module")
    Print("  |cffffff00/mc reset|r - restore the default settings")
end

local function HandleSlashCommand(message)
    -- Slash commands are usable even before the first game event fired.
    if not MC.initialized then
        MC:Initialize()
    end
    message = tostring(message or "")
    local command, rest = string.match(message, "^%s*(%S*)%s*(.-)%s*$")
    command = string.lower(command or "")
    rest = rest or ""

    if command == "" or command == "options" or command == "config" then
        MC:OpenOptions()
    elseif command == "borders" or command == "border" or command == "darkness" then
        local value = tonumber(rest)
        if value then
            WindowsBorders:SetDarkness(value)
            Print("Window border darkness set to %d.", WindowsBorders:GetDarkness())
        else
            Print("Window border darkness is %d (0 = dark, 100 = original). " ..
                "Usage: /mc borders <0-100>", WindowsBorders:GetDarkness())
        end
    elseif command == "on" then
        WindowsBorders:SetEnabled(true)
        Print("Window border darkening enabled.")
    elseif command == "off" then
        WindowsBorders:SetEnabled(false)
        Print("Window border darkening disabled.")
    elseif command == "toggle" then
        WindowsBorders:Toggle()
    elseif command == "yellowbags" then
        local action = string.lower(rest or "")
        if action == "on" or action == "off" then
            local enabled = (action == "on")
            WindowsBorders:SetYellowBagNumbersEnabled(enabled)
            Print("WoW yellow bag numbers %s.", enabled and "enabled" or "disabled")
        else
            Print("WoW yellow bag numbers are %s. Usage: /mc yellowbags on|off",
                WindowsBorders:IsYellowBagNumbersEnabled() and "enabled" or "disabled")
        end
    elseif command == "uf" or command == "unitframes" then
        local action = string.lower(rest or "")
        if action == "on" or action == "off" then
            local enabled = (action == "on")
            UnitFrames:SetEnabled(enabled)
            Print("Unit Frames %s.", enabled and "enabled" or "disabled")
        else
            Print("Unit Frames are %s. Usage: /mc uf on|off",
                UnitFrames:IsEnabled() and "enabled" or "disabled")
        end
    elseif command == "classcolor" or command == "classcolors" then
        local action = string.lower(rest or "")
        if action == "on" or action == "off" then
            local enabled = (action == "on")
            WindowsBorders:SetClassColorEnabled(enabled)
            Print("Class color action buttons %s.", enabled and "enabled" or "disabled")
        else
            Print("Class color action buttons are %s. Usage: /mc classcolor on|off",
                WindowsBorders:IsClassColorEnabled() and "enabled" or "disabled")
        end
    elseif command == "tooltips" then
        local action = string.lower(rest or "")
        if action == "on" or action == "off" then
            local enabled = (action == "on")
            WindowsBorders:SetTooltipsEnabled(enabled)
            Print("Tooltip border darkening %s.", enabled and "enabled" or "disabled")
        else
            Print("Tooltip border darkening is %s. Usage: /mc tooltips on|off",
                WindowsBorders:IsTooltipsEnabled() and "enabled" or "disabled")
        end
    elseif command == "reset" or command == "defaults" then
        UnitFrames:ResetAll()
        WindowsBorders:ResetDefaults()
        Nameplates:ResetDefaults()
        QuestMarks:ResetDefaults()
        Advanced:ResetDefaults()
        MC:SyncOptionsPanel()
        Print("All settings restored to defaults.")
    else
        ShowHelp()
    end
end

SLASH_MCWOWFOREVERPOLISHED1 = "/mc"
SLASH_MCWOWFOREVERPOLISHED2 = "/mcwfp"
SLASH_MCWOWFOREVERPOLISHED3 = "/mcforever"
SlashCmdList["MCWOWFOREVERPOLISHED"] = HandleSlashCommand

----------------------------------------------------------------------------
-- Native Blizzard Settings page (Uber UI pattern)
--
-- Registered at file-load time through SettingsRegistrar, exactly like Uber
-- UI's options/register.lua.  The page uses the Settings vertical layout, so
-- the scrollbar is the native Settings one, and the unit frames use the
-- native expandable sections (CreateSettingsExpandableSectionInitializer).
----------------------------------------------------------------------------

local NATIVE_SECTION_HEIGHT = 30

local function NativeSearchActive()
    local box = SettingsPanel and SettingsPanel.SearchBox
    return box and box.HasText and box:HasText() or false
end

-- Rows added while an expandable section is current follow its state
-- (mirrors Uber UI options/helpers.lua Track).
local nativeCurrentSection

local function NativeTrack(initializer)
    -- Capture the section at creation time (like Uber UI's Track): the
    -- predicate must follow ITS section, not whatever section is current
    -- when the row is evaluated later.
    local baseInitFrame = initializer and initializer.InitFrame
    if initializer and type(baseInitFrame) == "function" then
        initializer.InitFrame = function(self, frame)
            baseInitFrame(self, frame)
            if frame then
                MC.nativeControls = MC.nativeControls
                    or setmetatable({}, { __mode = "k" })
                MC.nativeControls[frame] = true
            end
        end
    end
    local section = nativeCurrentSection
    if initializer and section and initializer.AddShownPredicate then
        initializer:AddShownPredicate(function()
            return section.expanded or NativeSearchActive()
        end)
    end
    return initializer
end

local function NativeRepairDisplay()
    if SettingsInbound and SettingsInbound.RepairDisplay then
        pcall(SettingsInbound.RepairDisplay)
    end
end

local function AddNativeExpandableSection(layout, title, stateKey, db)
    local states = db.options.expanded
    if type(states) ~= "table" then
        states = {}
        db.options.expanded = states
    end
    local initializer = CreateSettingsExpandableSectionInitializer(title)
    local data = initializer.data
    if states[stateKey] == nil then
        data.expanded = stateKey == "player" and true or false
    else
        data.expanded = states[stateKey] and true or false
    end

    initializer.GetExtent = function()
        return NATIVE_SECTION_HEIGHT
    end

    local function UpdateArrow(frame, isExpanded)
        local right = frame.Button and frame.Button.Right
        if right then
            right:SetAtlas(isExpanded and "Options_ListExpand_Right_Expanded"
                or "Options_ListExpand_Right", true)
        end
    end

    local baseInit = initializer.InitFrame
    initializer.InitFrame = function(self, frame)
        -- The template's mixin leaves these to its users; set per frame,
        -- since the list pools its rows.
        frame.CalculateHeight = function()
            return NATIVE_SECTION_HEIGHT
        end
        frame.OnExpandedChanged = function(_, isExpanded)
            states[stateKey] = isExpanded and true or false
            UpdateArrow(frame, isExpanded)
            NativeRepairDisplay()
        end
        if baseInit then
            baseInit(self, frame)
        end
        frame:SetHeight(NATIVE_SECTION_HEIGHT)
        UpdateArrow(frame, data.expanded)
    end

    layout:AddInitializer(initializer)
    nativeCurrentSection = data
    return data
end

local function ResolveNativeDefault(defaultValue)
    if type(defaultValue) == "function" then
        local ok, value = pcall(defaultValue)
        if ok then
            return value
        end
        return nil
    end
    return defaultValue
end

local function AddNativeCheckbox(category, variable, label, tooltip, defaultValue,
    getValue, setValue)
    local proxy = {}
    local setting = Settings.RegisterAddOnSetting(category,
        variable, variable, proxy,
        Settings.VarType.Boolean, label, ResolveNativeDefault(defaultValue) and true or false)
    if type(defaultValue) == "function" then
        setting.GetDefaultValue = defaultValue
    end
    setting.GetValue = function()
        return getValue() and true or false
    end
    setting.SetValue = function(_, value)
        setValue(value and true or false)
    end
    setting.Commit = function() end
    return NativeTrack(Settings.CreateCheckbox(category, setting, tooltip))
end

local function AddNativeSlider(category, variable, label, tooltip, minValue, maxValue, step,
    defaultValue, getValue, setValue)
    local proxy = {}
    local setting = Settings.RegisterAddOnSetting(category,
        variable, variable, proxy,
        Settings.VarType.Number, label,
        ResolveNativeDefault(defaultValue) or minValue)
    if type(defaultValue) == "function" then
        setting.GetDefaultValue = defaultValue
    end
    setting.GetValue = function()
        return tonumber(getValue()) or minValue
    end
    setting.SetValue = function(_, value)
        setValue(tonumber(value) or minValue)
    end
    setting.Commit = function() end

    local options = Settings.CreateSliderOptions(minValue, maxValue, step)
    if type(MinimalSliderWithSteppersMixin) == "table"
        and type(options.SetLabelFormatter) == "function" then
        pcall(options.SetLabelFormatter, options,
            MinimalSliderWithSteppersMixin.Label.Right, FormatUnitValue)
    end
    return NativeTrack(Settings.CreateSlider(category, setting, options, tooltip))
end

-- One native Settings button row used for both reset actions: the row's own
-- button becomes "Reset to Blizzard" and a second button is added next to it,
-- centred side by side.
local function AddNativeResetButtons(layout, unitKey, hasPreset, blizzardClick,
    presetClick, blizzardTooltip, presetTooltip)
    if type(CreateSettingsButtonInitializer) ~= "function" then
        return
    end

    -- addSearchTags is asserted as non-nil by the client.
    local initializer = CreateSettingsButtonInitializer(
        "MCUnitReset" .. unitKey, "Reset to Blizzard", blizzardClick,
        blizzardTooltip, false)
    initializer.hideText = true
    if type(initializer.data) == "table" then
        initializer.data.hideText = true
    end

    local baseInit = initializer.InitFrame
    initializer.InitFrame = function(self, frame)
        if baseInit then
            baseInit(self, frame)
        end
        if not frame then
            return
        end

        local first = frame.Button
        if first then
            first:ClearAllPoints()
            first:SetSize(190, 22)
            first:SetPoint("CENTER", frame, "CENTER", hasPreset and -100 or 0, 0)
            if type(first.SetText) == "function" then
                first:SetText("Reset to Blizzard")
            end
        end

        if not hasPreset then
            if frame.MCPresetButton then
                frame.MCPresetButton:Hide()
            end
            return
        end

        if not frame.MCPresetButton then
            local button
            local ok, nativeButton = pcall(CreateFrame, "Button", nil, frame,
                "UIPanelButtonTemplate")
            if ok and nativeButton then
                button = nativeButton
            else
                button = CreateFrame("Button", nil, frame)
            end
            button:SetSize(190, 22)
            if type(button.SetText) == "function" then
                button:SetText("Reset to Preset")
            end
            button:SetScript("OnClick", presetClick)
            if type(button.HookScript) == "function" then
                button:HookScript("OnEnter", function(widget)
                    if not GameTooltip then
                        return
                    end
                    GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
                    GameTooltip:SetText("Reset to Preset", 1, 1, 1)
                    if widget.MCPresetTooltip then
                        GameTooltip:AddLine(widget.MCPresetTooltip, 1, 1, 1, true)
                    end
                    GameTooltip:Show()
                end)
                button:HookScript("OnLeave", function()
                    if GameTooltip then
                        GameTooltip:Hide()
                    end
                end)
            end
            frame.MCPresetButton = button
        end

        -- Rows are pooled: refresh the callback/tooltip for the current unit.
        frame.MCPresetButton.MCPresetTooltip = presetTooltip
        frame.MCPresetButton:SetScript("OnClick", presetClick)
        frame.MCPresetButton:ClearAllPoints()
        frame.MCPresetButton:SetPoint("CENTER", frame, "CENTER", 100, 0)
        frame.MCPresetButton:Show()
    end

    layout:AddInitializer(NativeTrack(initializer))
end

-- Non-expandable sub-group label inside the current expandable section.
local function AddNativeSubHeader(layout, text)
    layout:AddInitializer(NativeTrack(CreateSettingsListSectionHeaderInitializer(text)))
end

local function AddNativeUnitTextRows(category, layout, unitKey, kind)
    local kindLabel = UNIT_TEXT_LABELS[kind] or kind
    local unitLabel = UnitFrames:GetUnitLabel(unitKey)
    local variablePrefix = "MC" .. unitKey .. kind

    -- Non-expandable sub-group label ("Name", "Health", "Resource").
    AddNativeSubHeader(layout, kindLabel)

    AddNativeSlider(category, variablePrefix .. "Size", "Size",
        "Font size of the " .. kindLabel .. " text of the " .. unitLabel .. " frame.",
        UNIT_TEXT_SIZE_MIN, UNIT_TEXT_SIZE_MAX, 0.5,
        function() return UnitFrames:GetDefaultSize(unitKey, kind) end,
        function()
            local settings = UnitFrames:GetUnitTextSettings(unitKey, kind)
            return settings.size or UnitFrames:GetDefaultSize(unitKey, kind)
        end,
        function(value)
            UnitFrames:SetUnitTextSetting(unitKey, kind, "size", value)
        end)

    local isName = kind == "name"
    AddNativeSlider(category, variablePrefix .. "Left", isName and "Horizontal" or "Left",
        isName
            and ("Horizontal offset of the " .. kindLabel .. " text (-20..20).")
            or ("Horizontal inset of the " .. kindLabel .. " text, left side (-20..20)."),
        UNIT_TEXT_INSET_MIN, UNIT_TEXT_INSET_MAX, 0.5, 0,
        function()
            return UnitFrames:GetUnitTextSettings(unitKey, kind).leftInset or 0
        end,
        function(value)
            UnitFrames:SetUnitTextSetting(unitKey, kind, "leftInset", value)
        end)

    if not isName then
        AddNativeSlider(category, variablePrefix .. "Right", "Right",
            "Horizontal inset of the " .. kindLabel .. " text, right side (-20..20).",
            UNIT_TEXT_INSET_MIN, UNIT_TEXT_INSET_MAX, 0.5, 0,
            function()
                return UnitFrames:GetUnitTextSettings(unitKey, kind).rightInset or 0
            end,
            function(value)
                UnitFrames:SetUnitTextSetting(unitKey, kind, "rightInset", value)
            end)
    end

    AddNativeSlider(category, variablePrefix .. "Vertical", "Vertical",
        "Vertical offset of the " .. kindLabel .. " text (-20..20).",
        UNIT_TEXT_INSET_MIN, UNIT_TEXT_INSET_MAX, 0.5, 0,
        function()
            return UnitFrames:GetUnitTextSettings(unitKey, kind).verticalInset or 0
        end,
        function(value)
            UnitFrames:SetUnitTextSetting(unitKey, kind, "verticalInset", value)
        end)

    -- Last row of the sub-group.
    AddNativeCheckbox(category, variablePrefix .. "Decoration", "No Text Decoration",
        "Remove shadow and outline from the " .. kindLabel .. " text of the "
            .. unitLabel .. " frame.",
        false,
        function()
            return UnitFrames:GetUnitTextSettings(unitKey, kind).noShadow
        end,
        function(value)
            UnitFrames:SetUnitTextSetting(unitKey, kind, "noShadow", value)
        end)
end

local function AddNativeUnitSection(category, layout, db, unitKey)
    local unitLabel = UnitFrames:GetUnitLabel(unitKey)
    AddNativeExpandableSection(layout, unitLabel, unitKey, db)

    AddNativeResetButtons(layout, unitKey, UNIT_FRAME_PRESETS[unitKey] ~= nil,
        function() UnitFrames:ResetUnit(unitKey) end,
        function() UnitFrames:ApplyUnitPreset(unitKey) end,
        "Restore the client's own values for the " .. unitLabel .. " frame.",
        "Apply the saved preset for the " .. unitLabel .. " frame.")

    if unitKey == "pet" then
        AddNativeCheckbox(category, "MCUnitPetHappinessName", "Happiness Name",
            "Hides the default happiness icon and colours the pet name by its happiness state.",
            true,
            function() return UnitFrames:IsHappinessNameEnabled() end,
            function(value) UnitFrames:SetHappinessNameEnabled(value, true) end)
    end

    local unitKinds = GetUnitTextKinds(unitKey)
    for kindIndex = 1, #unitKinds do
        AddNativeUnitTextRows(category, layout, unitKey, unitKinds[kindIndex])
    end
    nativeCurrentSection = nil
end

function MC:CreateNativeOptionsPage()
    if type(Settings) ~= "table"
        or type(Settings.RegisterVerticalLayoutCategory) ~= "function"
        or type(Settings.RegisterAddOnSetting) ~= "function"
        or type(Settings.CreateCheckbox) ~= "function"
        or type(Settings.CreateSlider) ~= "function"
        or type(Settings.RegisterAddOnCategory) ~= "function"
        or type(CreateSettingsExpandableSectionInitializer) ~= "function" then
        return false
    end

    local ok, buildError = pcall(function()
        local db = GetDb()
        if type(db.options) ~= "table" then
            db.options = {}
        end
        if type(db.options.expanded) ~= "table" then
            db.options.expanded = {}
        end

        local category, layout = Settings.RegisterVerticalLayoutCategory(PANEL_NAME)

        -- Darkness and Colors ------------------------------------------------
        nativeCurrentSection = nil
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Darkness and Colors"))
        AddNativeSlider(category, "MCBordersDarkness", "Darkness Level",
            "0 makes the borders completely dark; 100 keeps the original Blizzard brightness.",
            DARKNESS_MIN, DARKNESS_MAX, 1, DARKNESS_DEFAULT,
            function() return WindowsBorders:GetDarkness() end,
            function(value) WindowsBorders:SetDarkness(value, true) end)

        AddNativeCheckbox(category, "MCBordersEnabled", "Window Borders",
            "Darken the native Blizzard window borders.", true,
            function() return WindowsBorders:IsEnabled() end,
            function(value) WindowsBorders:SetEnabled(value, true) end)
        AddNativeCheckbox(category, "MCBordersTooltips", "Tooltip Border",
            "Also darken the borders of tooltips.", true,
            function() return WindowsBorders:IsTooltipsEnabled() end,
            function(value) WindowsBorders:SetTooltipsEnabled(value, true) end)
        AddNativeCheckbox(category, "MCBordersClassColor", "Class Color Button",
            "Tint the action bar buttons with the player's class color.", true,
            function() return WindowsBorders:IsClassColorEnabled() end,
            function(value) WindowsBorders:SetClassColorEnabled(value, true) end)
        AddNativeCheckbox(category, "MCBordersBagNumbers", "WoW Yellow Bag Bar Numbers",
            "Colors the numbers of the bag bar slots with WoW's yellow.", true,
            function() return WindowsBorders:IsYellowBagNumbersEnabled() end,
            function(value) WindowsBorders:SetYellowBagNumbersEnabled(value, true) end)
        AddNativeCheckbox(category, "MCBordersActionBarNumbers", "WoW Yellow Action Bar Keybinds",
            "Colors the keybind labels of the action bar buttons with WoW's yellow. " ..
            "Item stack counts are left untouched.",
            true,
            function() return WindowsBorders:IsYellowActionBarNumbersEnabled() end,
            function(value) WindowsBorders:SetYellowActionBarNumbersEnabled(value, true) end)
        AddNativeSlider(category, "MCBordersBarNumberSize", "Bar Number Size",
            "Font size of the bag bar numbers and action bar keybinds (6-30).",
            BAR_NUMBER_SIZE_MIN, BAR_NUMBER_SIZE_MAX, BAR_NUMBER_SIZE_STEP,
            BAR_NUMBER_SIZE_DEFAULT,
            function() return WindowsBorders:GetBarNumberSize() end,
            function(value) WindowsBorders:SetBarNumberSize(value, true) end)

        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Nameplates"))
        AddNativeCheckbox(category, "MCNameplatesOnlyInCombat", "Enemy Plates: Combat Mode",
            "Hides enemy nameplates outside combat, keeping your current target, " ..
            "units already in combat and active quest objectives visible. " ..
            "Drives the client's own 'Show Enemy Nameplates' setting; out of " ..
            "combat only the NPC name the client draws for the unit stays.",
            true,
            function() return Nameplates:IsEnabled() end,
            function(value) Nameplates:SetEnabled(value, true) end)
        AddNativeCheckbox(category, "MCNameplatesFriendlyNpcOnlyName", "Friendly NPCs: Name Only",
            "Shows friendly NPC nameplates as names only, always green, using " ..
            "the client's own name text. Player nameplates keep the client " ..
            "layout but receive the same name decoration. Skipped in combat " ..
            "and in dungeons/raids, where the client protects friendly " ..
            "nameplates.",
            true,
            function() return Nameplates:IsFriendlyNpcOnlyNameEnabled() end,
            function(value)
                Nameplates:SetFriendlyNpcOnlyName(value, true)
                if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
                    pcall(C_Timer.After, 0, function()
                        if MC.SyncOptionsPanel then
                            MC:SyncOptionsPanel()
                        end
                    end)
                elseif MC.SyncOptionsPanel then
                    MC:SyncOptionsPanel()
                end
            end)
        AddNativeSlider(category, "MCNameplatesNpcNameSize", "Name Size",
            "Font size applied to all name-only plates (NPC, enemy and player " ..
            "names), including the friendly NPC title line (6-20).",
            NPC_NAME_SIZE_MIN, NPC_NAME_SIZE_MAX, NPC_NAME_SIZE_STEP,
            NPC_NAME_SIZE_DEFAULT,
            function() return Nameplates:GetNpcNameSize() end,
            function(value) Nameplates:SetNpcNameSize(value, true) end)

        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(QuestMarks.name))
        AddNativeCheckbox(category, "MCQuestMarksEnabled", "Show PvP Quest Icon",
            "Shows the game's icon next to the title of PvP quests.",
            true,
            function() return QuestMarks:IsEnabled() end,
            function(value) QuestMarks:SetEnabled(value, true) end)
        AddNativeCheckbox(category, "MCRaidQuestMarksEnabled",
            "Show Raid Quest Icon",
            "Shows the game's raid icon next to the title of Raid quests.",
            true,
            function() return QuestMarks:IsRaidEnabled() end,
            function(value) QuestMarks:SetRaidEnabled(value, true) end)
        AddNativeCheckbox(category, "MCGroupEliteQuestMarksEnabled",
            "Show Group/Elite Quest Icon",
            "Shows the white Heroic skull for Group and Elite quests.",
            true,
            function() return QuestMarks:IsGroupEliteEnabled() end,
            function(value) QuestMarks:SetGroupEliteEnabled(value, true) end)

        local breadcrumbInitializer = AddNativeCheckbox(category,
            "MCBreadcrumbWarningsEnabled", "Show Breadcrumb Warning",
            "Requires AllTheThings. Shows the purple Important icon on " ..
            "breadcrumb destination quests before they make the breadcrumb " ..
            "unobtainable.",
            true,
            function() return QuestMarks:IsBreadcrumbEnabled() end,
            function(value) QuestMarks:SetBreadcrumbEnabled(value, true) end)
        if breadcrumbInitializer and type(breadcrumbInitializer.InitFrame) == "function" then
            local baseInitFrame = breadcrumbInitializer.InitFrame
            breadcrumbInitializer.InitFrame = function(self, frame)
                baseInitFrame(self, frame)
                if frame then
                    MC.breadcrumbNativeControl = frame
                    MC:UpdateBreadcrumbControlState()
                end
            end
        end

        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(Advanced.name))
        AddNativeCheckbox(category, "MCAdvancedEnabled", "Enable Advanced Settings",
            "Apply the extra graphics settings below. Turning this off resets " ..
            "every CVar in this section to its client default (cvar_default).",
            true,
            function() return Advanced:IsEnabled() end,
            function(value) Advanced:SetEnabled(value, true) end)
        AddNativeCheckbox(category, "MCAdvancedSharpen", "Improve Image Sharpness",
            "Runs the sharpening pass even when the game is not using an " ..
            "upscaling method (ResampleAlwaysSharpen).",
            true,
            function() return Advanced:GetSharpen() end,
            function(value) Advanced:SetSharpen(value, true) end)
        AddNativeSlider(category, "MCAdvancedGroundDensity", "Grass and Ground Clutter Density",
            "Density of grass, flowers, ferns and small rocks " ..
            "(groundEffectDensity, 16-256).",
            ADVANCED_GROUND_DENSITY_MIN, ADVANCED_GROUND_DENSITY_MAX,
            ADVANCED_GROUND_DENSITY_STEP, ADVANCED_GROUND_DENSITY_DEFAULT,
            function() return Advanced:GetGroundDensity() end,
            function(value) Advanced:SetGroundDensity(value, true) end)
        AddNativeSlider(category, "MCAdvancedViewDistance", "Extend the Draw Distance",
            "Distance at which terrain and major world objects are drawn. Uses " ..
            "the client's View Distance slider (graphicsViewDistance, 0-9); the " ..
            "legacy farclip value is derived from it by the client.",
            ADVANCED_VIEW_DISTANCE_MIN, ADVANCED_VIEW_DISTANCE_MAX,
            ADVANCED_VIEW_DISTANCE_STEP, ADVANCED_VIEW_DISTANCE_DEFAULT,
            function() return Advanced:GetViewDistance() end,
            function(value) Advanced:SetViewDistance(value, true) end)
        AddNativeCheckbox(category, "MCAdvancedSmallObjects", "Adjust Small Object Visibility",
            "Sets lodObjectCullSize to 8 so smaller distant objects stay " ..
            "visible. Unchecking resets it to the client default.",
            true,
            function() return Advanced:GetSmallObjects() end,
            function(value) Advanced:SetSmallObjects(value, true) end)
        AddNativeSlider(category, "MCAdvancedLodFadeScale", "Delay Distant Object Fading",
            "How far distant objects keep their full detail before fading " ..
            "(lodObjectFadeScale, 0-200).",
            ADVANCED_LOD_FADE_MIN, ADVANCED_LOD_FADE_MAX,
            ADVANCED_LOD_FADE_STEP, ADVANCED_LOD_FADE_DEFAULT,
            function() return Advanced:GetLodFadeScale() end,
            function(value) Advanced:SetLodFadeScale(value, true) end)
        AddNativeSlider(category, "MCAdvancedShadowTextureSize", "Shadow Texture",
            "Shadow map resolution (shadowTextureSize, 1024-4096).",
            ADVANCED_SHADOW_TEXTURE_MIN, ADVANCED_SHADOW_TEXTURE_MAX,
            ADVANCED_SHADOW_TEXTURE_STEP, ADVANCED_SHADOW_TEXTURE_DEFAULT,
            function() return Advanced:GetShadowTexture() end,
            function(value) Advanced:SetShadowTexture(value, true) end)

        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Unit Frames"))
        AddNativeCheckbox(category, "MCUnitFramesEnabled", "Unit Frames",
            "Apply font size, padding and decoration to the unit frame texts.", true,
            function() return UnitFrames:IsEnabled() end,
            function(value) UnitFrames:SetEnabled(value, true) end)

        for unitIndex = 1, #UNIT_FRAME_UNIT_ORDER do
            AddNativeUnitSection(category, layout, db, UNIT_FRAME_UNIT_ORDER[unitIndex])
        end

        Settings.RegisterAddOnCategory(category)
        self.category = category
        self.panelRegistered = true
        self.nativeOptions = true
    end)

    if not ok then
        self.nativeOptions = false
        self.category = nil
        self.panelRegistered = false
        Print("Native options page failed: %s", tostring(buildError))
        return false
    end
    return true
end

-- Canvas fallback: only used when the native Settings page cannot be built.
function MC:BuildCanvasOptionsPanel()
    if self.panelRegistered or self.nativeOptions then
        return
    end
    local panelOK, panelError = pcall(self.CreateOptionsPanel, self)
    if not panelOK then
        self.optionsPanel = nil
        Print("The options panel could not be created on this client: %s",
            tostring(panelError))
    end
    self:RegisterOptionsPanel()
end

-- File-load registration, exactly like Uber UI's options/register.lua.
MC.nativeRegistrarAvailable = false
MC.nativeOptions = false
do
    local registrarOK, registrarErr = pcall(function()
        if type(SettingsRegistrar) ~= "table"
            or type(SettingsRegistrar.AddRegistrant) ~= "function" then
            error("SettingsRegistrar not available")
        end
        SettingsRegistrar:AddRegistrant(function()
            local ok, err = pcall(function()
                if not MC:CreateNativeOptionsPage() then
                    MC:BuildCanvasOptionsPanel()
                end
            end)
            if not ok then
                MC.nativeOptions = false
                MC.panelRegistered = false
                MC:BuildCanvasOptionsPanel()
                Print("Native options page failed, canvas panel used: %s",
                    tostring(err))
            end
        end)
    end)
    if registrarOK then
        MC.nativeRegistrarAvailable = true
    else
        Print("Native options unavailable, canvas panel will be used: %s",
            tostring(registrarErr))
    end
end

----------------------------------------------------------------------------
-- Boot
----------------------------------------------------------------------------

if type(MC.SetScript) == "function" then
    MC:SetScript("OnEvent", function(self, event, arg1)
        self:OnEvent(event, arg1)
    end)
end

AddEvent(MC, "ADDON_LOADED")
AddEvent(MC, "VARIABLES_LOADED")
AddEvent(MC, "PLAYER_LOGIN")
AddEvent(MC, "PLAYER_ENTERING_WORLD")
AddEvent(MC, "UI_SCALE_CHANGED")
AddEvent(MC, "DISPLAY_SIZE_CHANGED")
AddEvent(MC, "BAG_UPDATE_DELAYED")
AddEvent(MC, "UNIT_HAPPINESS")
AddEvent(MC, "PET_BAR_UPDATE")
AddEvent(MC, "UNIT_PET")
AddEvent(MC, "PLAYER_REGEN_DISABLED")
AddEvent(MC, "PLAYER_REGEN_ENABLED")
AddEvent(MC, "BANKFRAME_OPENED")
AddEvent(MC, "NAME_PLATE_UNIT_ADDED")
AddEvent(MC, "NAME_PLATE_UNIT_REMOVED")
AddEvent(MC, "CVAR_UPDATE")
AddEvent(MC, "UNIT_FLAGS")
AddEvent(MC, "UNIT_FACTION")
AddEvent(MC, "QUEST_LOG_UPDATE")
AddEvent(MC, "QUEST_ACCEPTED")
AddEvent(MC, "QUEST_COMPLETE")
AddEvent(MC, "QUEST_TURNED_IN")
AddEvent(MC, "QUEST_REMOVED")
AddEvent(MC, "PLAYER_TARGET_CHANGED")
AddEvent(MC, "ACTIONBAR_UPDATE_STATE")
AddEvent(MC, "ACTIONBAR_PAGE_CHANGED")
AddEvent(MC, "UPDATE_BINDINGS")
AddEvent(MC, "PLAYER_FOCUS_CHANGED")
AddEvent(MC, "GROUP_ROSTER_UPDATE")
