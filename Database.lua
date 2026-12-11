local addonName, ns = ...

-- Saved settings. JukahamaMapDB holds:
--   core         the addon's own, for the whole account (debug, the settings window's place)
--   profiles     name -> { part name -> that part's settings }
--   profileKeys  "Name - Realm" -> the profile that character uses (none: DEFAULT_PROFILE)
--   global       part name -> its account-wide data, which no profile holds (map pins)
--   imported     true once the suite's settings were brought over (Import.lua)
--   debugLog     { lines = { ... }, next } the debug log, kept only while log recording is on
--                (DebugLog.lua); not a setting
-- A part's settings table (part.db) stays the same table for the whole session: switching or
-- resetting a profile rewrites it in place, nested tables included, so whatever holds on to part
-- of it (a window's layout) sees the new values.
local Database = {}
ns.Database = Database

-- The shared profile every character starts on.
Database.DEFAULT_PROFILE = "Default"

-- Connected parts (they have part.db), in the order they connected.
local connected = {}
local characterKey

-- Returns a copy of value, nested tables copied too.
local function DeepCopy(value)
  if type(value) ~= "table" then
    return value
  end
  local copy = {}
  for key, inner in pairs(value) do
    copy[key] = DeepCopy(inner)
  end
  return copy
end
Database.DeepCopy = DeepCopy

-- Copies every key missing from target out of defaults, recursing into nested tables; a default
-- table that starts empty (a set, a map) is copied only where target has none.
local function ApplyDefaults(target, defaults)
  for key, value in pairs(defaults) do
    if type(value) == "table" then
      if type(target[key]) ~= "table" then
        target[key] = DeepCopy(value)
      elseif next(value) ~= nil then
        ApplyDefaults(target[key], value)
      end
    elseif target[key] == nil then
      target[key] = value
    end
  end
end

-- Makes target hold exactly what source holds, in place: keys source lacks go, and nested tables
-- both have stay the same tables, rewritten the same way.
local function Overwrite(target, source)
  for key in pairs(target) do
    if source[key] == nil then
      target[key] = nil
    end
  end
  for key, value in pairs(source) do
    if type(value) == "table" and type(target[key]) == "table" then
      Overwrite(target[key], value)
    else
      target[key] = DeepCopy(value)
    end
  end
end

-- Makes a part's live settings hold source (a profile's saved settings; nil: none), in place,
-- with every missing setting at its default.
local function LoadInto(part, source)
  local filled = DeepCopy(source or {})
  ApplyDefaults(filled, part.defaults)
  Overwrite(part.db, filled)
end
Database.LoadInto = LoadInto

-- Builds the addon's own defaults; sizes come from Style so they are defined once.
local function BuildCoreDefaults()
  local Style = ns.Style
  return {
    -- Shows ns:Debug messages in chat; switched with /jmap debug or on the General page.
    debug = false,
    -- Keeps the debug log (DebugLog.lua) in the saved settings; switched with /jmap log on and
    -- off, or on the General page.
    logRecording = false,
    -- The settings window's place and size.
    window = {
      isPlaced = true,
      point = "CENTER",
      relativePoint = "CENTER",
      x = 0,
      y = 0,
      width = Style.Options.WINDOW_WIDTH,
      height = Style.Options.WINDOW_HEIGHT,
    },
  }
end

-- Loads JukahamaMapDB and fills in any missing settings of the addon's own.
function Database:Initialize()
  -- No saved settings yet: the addon's first login on this account (Import.lua reads this).
  self.isFirstRun = type(JukahamaMapDB) ~= "table"
  if type(JukahamaMapDB) ~= "table" then
    JukahamaMapDB = {}
  end
  for _, key in ipairs({ "core", "profiles", "profileKeys", "global", "debugLog" }) do
    if type(JukahamaMapDB[key]) ~= "table" then
      JukahamaMapDB[key] = {}
    end
  end
  if type(JukahamaMapDB.profiles[self.DEFAULT_PROFILE]) ~= "table" then
    JukahamaMapDB.profiles[self.DEFAULT_PROFILE] = {}
  end
  -- The same form AceDB uses, read as the saved settings load.
  characterKey = UnitName("player") .. " - " .. GetRealmName()
  ApplyDefaults(JukahamaMapDB.core, BuildCoreDefaults())
  self.core = JukahamaMapDB.core
  if type(JukahamaMapDB.debugLog.lines) ~= "table" then
    JukahamaMapDB.debugLog.lines = {}
  end
  self.debugLog = JukahamaMapDB.debugLog
end

-- Returns this character's key ("Name - Realm"), which is also its own profile's name.
function Database:GetCharacterKey()
  return characterKey
end

-- Returns the name of the profile this character uses.
function Database:GetProfileName()
  local name = JukahamaMapDB.profileKeys[characterKey]
  if name and JukahamaMapDB.profiles[name] then
    return name
  end
  return self.DEFAULT_PROFILE
end

-- Returns every profile's name, sorted, the default profile first.
function Database:GetProfileNames()
  local names = {}
  for name in pairs(JukahamaMapDB.profiles) do
    if name ~= self.DEFAULT_PROFILE then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  table.insert(names, 1, self.DEFAULT_PROFILE)
  return names
end

-- Gives a part its settings from this character's profile (part.db) and, when it keeps
-- account-wide data, that too (part.global).
function Database:ConnectPart(part)
  local profile = JukahamaMapDB.profiles[self:GetProfileName()]
  if type(profile[part.name]) ~= "table" then
    profile[part.name] = {}
  end
  if part.globalDefaults then
    local store = JukahamaMapDB.global[part.name]
    if type(store) ~= "table" then
      store = {}
      JukahamaMapDB.global[part.name] = store
    end
    ApplyDefaults(store, part.globalDefaults)
    part.global = store
  end
  part.db = profile[part.name]
  ApplyDefaults(part.db, part.defaults)
  connected[#connected + 1] = part
end

-- Returns true when a profile may change now, else false and why not.
local function CheckCanChange()
  -- Windows move as settings change; protected frames cannot in combat.
  if InCombatLockdown() then
    return false, ns.L["Profiles cannot change during combat."]
  end
  return true
end

-- Switches this character to the named profile, made as a copy of the current one if it does
-- not exist yet. Returns true, or false and why not.
function Database:SetProfile(name)
  local canChange, reason = CheckCanChange()
  if not canChange then
    return false, reason
  end
  local profiles = JukahamaMapDB.profiles
  local oldName = self:GetProfileName()
  if name == oldName then
    return true
  end
  if not profiles[name] then
    profiles[name] = DeepCopy(profiles[oldName])
  end
  for _, part in ipairs(connected) do
    -- The old profile keeps a copy; the live table now belongs to the new one.
    profiles[oldName][part.name] = DeepCopy(part.db)
    LoadInto(part, profiles[name][part.name])
    profiles[name][part.name] = part.db
  end
  JukahamaMapDB.profileKeys[characterKey] = name ~= self.DEFAULT_PROFILE and name or nil
  ns:NotifyProfileChanged()
  return true
end

-- Puts every setting of this character's profile back to its default. Returns true, or false
-- and why not.
function Database:ResetProfile()
  local canChange, reason = CheckCanChange()
  if not canChange then
    return false, reason
  end
  local current = JukahamaMapDB.profiles[self:GetProfileName()]
  for _, part in ipairs(connected) do
    LoadInto(part, nil)
    current[part.name] = part.db
  end
  ns:NotifyProfileChanged()
  return true
end

-- Makes a new profile as a copy of another (fromName), named "<name> (copy)" (numbered if that
-- is taken), and returns its name. This character's profile does not change.
function Database:DuplicateProfile(fromName)
  local profiles = JukahamaMapDB.profiles
  local name = ns.L["%s (copy)"]:format(fromName)
  local number = 1
  while profiles[name] do
    number = number + 1
    name = ns.L["%s (copy %d)"]:format(fromName, number)
  end
  profiles[name] = DeepCopy(profiles[fromName])
  return name
end

-- Deletes a profile that is neither the default nor this character's; characters that used it
-- go back to the default profile.
function Database:DeleteProfile(name)
  if name == self.DEFAULT_PROFILE or name == self:GetProfileName() then
    error("Jukahama Map: Database:DeleteProfile(name) needs another character's or a custom "
      .. "profile", 2)
  end
  JukahamaMapDB.profiles[name] = nil
  for character, profileName in pairs(JukahamaMapDB.profileKeys) do
    if profileName == name then
      JukahamaMapDB.profileKeys[character] = nil
    end
  end
end
