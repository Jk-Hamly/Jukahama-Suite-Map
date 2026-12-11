local addonName, ns = ...

local L = ns.L

-- Brings over, once, what Jukahama Suite kept for its map and quest log, which this addon
-- replaces: every profile's settings of theirs, which profile each character used, and the map
-- pins and known flight paths. On the addon's first run the suite's settings replace its fresh
-- defaults; once the addon has been used, its own profiles and profile choices stay, and only
-- what it lacks comes over. Pins and flight paths are merged, never replaced. It reads the
-- suite's saved settings (JukahamaDB) at login, when the suite's core is enabled; without it,
-- this does nothing. Nothing of the suite's is changed.
local Import = {}
ns.Import = Import

-- The suite's addons this one replaces, which should not run beside it.
local OLD_ADDONS = { "Jukahama_Suite_Map", "Jukahama_Suite_Quest_Log" }
-- The parts whose settings a suite profile holds, under the same name.
local SOURCES = { Map = true, QuestLog = true }

-- Returns a part's settings in one suite profile (copied), or nil when it has none.
local function GetSuiteSettings(profile, partName)
  local settings = SOURCES[partName] and type(profile) == "table" and profile[partName]
  if type(settings) ~= "table" then
    return nil
  end
  local copy = ns.Database.DeepCopy(settings)
  -- The suite's own switch, which the addon does not have.
  copy.enabled = nil
  return copy
end

-- True when two values are the same: equal, or tables with equal fields (a pin's map and place).
local function IsSame(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then
    return a == b
  end
  for key, value in pairs(a) do
    if b[key] ~= value then
      return false
    end
  end
  for key in pairs(b) do
    if a[key] == nil then
      return false
    end
  end
  return true
end

-- Adds the suite's account-wide value to this addon's: a list (the pins) gains the entries it
-- lacks, a table by key (flight paths by character) the keys it lacks, and anything else comes
-- over only where this addon has none.
local function MergeGlobal(own, key, value)
  local mine = own[key]
  if type(mine) ~= "table" or type(value) ~= "table" then
    if mine == nil then
      own[key] = ns.Database.DeepCopy(value)
    end
    return
  end
  if #mine > 0 or #value > 0 then
    for _, entry in ipairs(value) do
      local isKnown = false
      for _, ownEntry in ipairs(mine) do
        if IsSame(ownEntry, entry) then
          isKnown = true
          break
        end
      end
      if not isKnown then
        mine[#mine + 1] = ns.Database.DeepCopy(entry)
      end
    end
    return
  end
  for subKey, subValue in pairs(value) do
    if mine[subKey] == nil then
      mine[subKey] = ns.Database.DeepCopy(subValue)
    end
  end
end

-- Copies the suite's profiles, profile choices and the map's account-wide data into this addon's,
-- then reloads the parts' live settings from this character's profile. Runs once.
local function CopySuiteData(suite, parts)
  local profiles = JukahamaMapDB.profiles
  -- The live settings tables leave the profile they belong to, which keeps a copy, so loading
  -- another profile into them below cannot change that one.
  local oldProfile = profiles[ns.Database:GetProfileName()]
  for _, part in ipairs(parts) do
    oldProfile[part.name] = ns.Database.DeepCopy(part.db)
  end
  -- Used before: what it already has is the player's own, and stays.
  local keepOwn = not ns.Database.isFirstRun
  for name, profile in pairs(suite.profiles or {}) do
    profiles[name] = profiles[name] or {}
    for _, part in ipairs(parts) do
      local own = profiles[name][part.name]
      if not (keepOwn and type(own) == "table") then
        profiles[name][part.name] = GetSuiteSettings(profile, part.name) or own
      end
    end
  end
  -- Which profile each character uses comes over only on the first run: after that, a
  -- character's choice is its own (on Default it has no entry, which must stay so).
  if not keepOwn then
    for character, name in pairs(suite.profileKeys or {}) do
      if profiles[name] then
        JukahamaMapDB.profileKeys[character] = name
      end
    end
  end
  local current = profiles[ns.Database:GetProfileName()]
  for _, part in ipairs(parts) do
    ns.Database.LoadInto(part, current[part.name])
    current[part.name] = part.db
    local store = type(suite.global) == "table" and suite.global[part.name]
    if part.global and type(store) == "table" then
      for key, value in pairs(store) do
        MergeGlobal(part.global, key, value)
      end
    end
  end
end

-- At login: brings the suite's data over, the first time the suite's core is enabled beside
-- this addon. Returns true when it did.
function Import:Run(parts)
  if JukahamaMapDB.imported then
    return
  end
  if type(JukahamaDB) ~= "table" or type(JukahamaDB.profiles) ~= "table" then
    ns:Debug("Import: no Jukahama Suite settings to bring over")
    return
  end
  JukahamaMapDB.imported = true
  CopySuiteData(JukahamaDB, parts)
  ns:Print(L["Brought over your map pins and your map and quest log settings from "
    .. "Jukahama Suite."])
  return true
end

-- Tells the player once a session when the suite's map or quest log still runs beside this
-- addon: both would take the map and quest log keys.
function Import:WarnAboutOldAddons()
  for _, name in ipairs(OLD_ADDONS) do
    if C_AddOns.IsAddOnLoaded(name) then
      ns:Print(L["%s is still enabled. Jukahama Map replaces it: disable or remove it, so the "
        .. "two do not both open on the same keys."]:format(name))
    end
  end
end
