local addonName, ns = ...
local Jukahama = Jukahama

local L = Jukahama.L
local Style = Jukahama.Style

local Module = Jukahama:RegisterModule("Map", {
  defaults = {
    enabled = true,
    -- Draws the cave view (dimmed surface with caves and mines) instead of the surface view.
    underground = false,
    -- Every opening centres the map on the player and follows them ("Center on me").
    followOnOpen = true,
    -- Switches to the cave view by itself while the player is in a cave.
    autoUnderground = true,
    -- Fades the map to fadeOpacity percent while the player moves.
    fadeWhileMoving = true,
    fadeOpacity = 50,
    -- How bright the map's own art is drawn (its tiles, the sea, dungeon floor maps), in percent;
    -- markers and icons keep their own.
    brightness = 100,
    -- The kinds of places shown on the map (MapLegend.lua, MapPlaces.lua): travel, the services
    -- and trainers most players look for, and repairs and ammunition at first; the other
    -- faction's, other classes' trainers and other vendors are hidden.
    legend = {
      flightPaths = true,
      enemyFlightPaths = false,
      ports = true,
      dungeons = true,
      auctioneers = true,
      bankers = true,
      innkeepers = true,
      mailboxes = true,
      stableMasters = true,
      guildMasters = false,
      battlemasters = false,
      classTrainers = true,
      professionTrainers = true,
      weaponMasters = true,
      ridingTrainers = true,
      petTrainers = false,
      otherClassTrainers = false,
      repair = true,
      ammo = true,
      food = false,
      reagents = false,
      poisons = false,
      tradeSupplies = false,
      weapons = false,
      armor = false,
      generalGoods = false,
    },
    -- The addons whose icons the legend hides, by name: a set.
    hiddenAddons = {},
    -- Each group of markers hides once the map is zoomed out past this stop (a key of
    -- Style.Map.ZOOM_STOPS): townsfolk, trainers and vendors past a town, dungeon entrances past
    -- a continent; flight paths, ports and other addons' icons never (their addons' own limits
    -- still apply).
    hideZoom = {
      travel = "never",
      dungeons = "continent",
      townsfolk = "town",
      trainers = "town",
      vendors = "town",
      addons = "never",
    },
    -- Off the map on show, the player and group icons are held this far inside its edge (pixels),
    -- and the player arrow gets a gold ring this big (percent of the arrow), whose pointer to the
    -- player is this big (percent of its own size).
    edgeIconInset = Style.Map.EDGE_ICON_INSET,
    playerRingSize = Style.Map.PLAYER_RING_SIZE,
    playerPointerSize = Style.Map.PLAYER_POINTER_SIZE,
    -- Seconds between the pulses that draw the eye to the player arrow on the edge.
    pulseInterval = Style.Map.PLAYER_PULSE_INTERVAL,
    -- Icon sizes in pixels: the player arrow, group members' blips, and places (flight paths).
    iconSizes = {
      player = Style.Map.ARROW_SIZE,
      groupMembers = Style.Map.GROUP_MEMBER_SIZE,
      places = Style.Map.POINT_SIZE,
    },
    layout = {
      isPlaced = true,
      -- Until the player drags the window it opens in the middle of the screen (a resize keeps
      -- the top-left corner, which would push it off centre).
      wasDragged = false,
      point = "CENTER",
      relativePoint = "CENTER",
      x = 0,
      y = 0,
      width = Style.Map.DEFAULT_WIDTH,
      height = Style.Map.DEFAULT_HEIGHT,
    },
  },
  -- Saved data rather than settings, kept for the whole account whatever the profile.
  global = {
    -- The player's map pins, by world position: { mapID, north, west } each.
    pins = {},
    -- The flight paths each character has been seen to know at flight masters, by "Name-Realm":
    -- a set of node IDs (Forever's world map does not say which are undiscovered).
    knownFlightPaths = {},
  },
})
ns.module = Module

-- Blizzard's world map lives in this addon; its ToggleWorldMap is what the map buttons call.
local BLIZZARD_MAP_ADDON = "Blizzard_WorldMap"
local MAP_BINDING = "TOGGLEWORLDMAP"

-- True when the game turns the world map off, as Blizzard's ToggleWorldMap checks.
local function IsWorldMapDisabled()
  return C_GameRules.IsGameRuleActive(Enum.GameRule.WorldMapDisabled)
end

-- Returns the most zoomed-out view (yards per pixel) a group of markers (a key of
-- db.hideZoom) shows at, or math.huge when it never hides.
function Module:GetZoomLimit(group)
  local key = self.db.hideZoom[group]
  for _, stop in ipairs(Style.Map.ZOOM_STOPS) do
    if stop.key == key then
      return stop.yardsPerPixel or math.huge
    end
  end
  return math.huge
end

-- Sets the zoom a group of markers hides past (a key of Style.Map.ZOOM_STOPS).
function Module:SetHideZoom(group, key)
  self.db.hideZoom[group] = key
  ns.QueueSettingsRefresh()
end

-- Opens or closes the suite map, unless the game has the world map turned off.
function Module:ToggleWindow()
  if IsWorldMapDisabled() then
    Jukahama:Debug("Map: the world map is turned off by a game rule")
    return
  end
  if self.window and self.window:IsShown() then
    self.window:Hide()
  else
    self:OpenWindow()
  end
end

-- True while the player is somewhere the suite map shows: on the world map, or in an instance
-- (dungeon, raid) the map data has a floor map for, which the map shows in its instance view
-- (MapInstance.lua). Elsewhere the world map keys and buttons stay Blizzard's: leaving its
-- binding in place, rather than opening its map from addon code, keeps its map untainted.
local function IsOnSuiteMap()
  return ns.Data:GetUnitPosition("player") ~= nil or ns.Instance:IsAvailable()
end

-- Something else opened Blizzard's map through ToggleWorldMap (the minimap's zone button, the
-- micro menu): close it and toggle ours. The quest log opens through ToggleQuestLog instead,
-- which this module leaves alone. Where the suite map has nothing to show, Blizzard's stays.
local function OnBlizzardMapToggled()
  if not IsOnSuiteMap() then
    return
  end
  if WorldMapFrame:IsShown() then
    HideUIPanel(WorldMapFrame)
  end
  Module:ToggleWindow()
end

-- Hooks Blizzard's world map toggle, and starts watching its other addons' icons if that did not
-- start at load.
local function TakeOverWorldMap()
  hooksecurefunc("ToggleWorldMap", OnBlizzardMapToggled)
  ns.Pins:Watch()
  ns.RareScanner:Watch()
end

-- Brings settings saved by older versions up to date, in this profile (at login and after a
-- profile change).
function Module:PrepareSettings()
  -- Always on, with no switch (CLAUDE.md section 7): this undoes one set before.
  self.db.enabled = true
  -- Undiscovered flight paths briefly had a toggle of their own; they share "flightPaths" now.
  self.db.legend.undiscoveredFlightPaths = nil
  -- Group members' icons were made smaller; a size never changed from the old default follows.
  if self.db.iconSizes.groupMembers == Style.Map.OLD_GROUP_MEMBER_SIZE then
    self.db.iconSizes.groupMembers = Style.Map.GROUP_MEMBER_SIZE
  end
  -- MapGen no longer ships zone borders (2026-11-28), so their toggle went.
  self.db.borders = nil
  -- The fog over undiscovered areas was tried again and taken out.
  self.db.fogOfWar = nil
end

-- Re-applies every setting after the profile changed.
function Module:OnProfileChanged()
  self:PrepareSettings()
  self:ApplyProfileSettings()
end

-- Registers this module's options page, and starts watching the icons other addons put on
-- Blizzard's map: now, while this addon loads, so addons loading later are seen from the start.
function Module:OnInitialize()
  Jukahama:RegisterCommand("debug-map", L["Show or hide the map's debug panel."], function()
    self:ToggleMapDebug()
  end)
  self:PrepareSettings()
  self:RegisterOptionsPage()
  if self.db.enabled and C_AddOns.IsAddOnLoaded(BLIZZARD_MAP_ADDON) then
    ns.Pins:Watch()
  end
end

-- Takes over the world map key and Blizzard's map toggle.
function Module:OnEnable()
  ns.Data:Initialize()
  ns.Legend:Watch()
  -- The map key opens this map while the player is on it; in instances it stays Blizzard's.
  Jukahama.Bindings:TakeOver(MAP_BINDING, "Map", function()
    Module:ToggleWindow()
  end, IsOnSuiteMap)
  if C_AddOns.IsAddOnLoaded(BLIZZARD_MAP_ADDON) then
    TakeOverWorldMap()
  end
  self:RegisterEvent("ADDON_LOADED", "OnAddOnLoaded")
end

-- Hooks Blizzard's map toggle once its addon has loaded, and RareScanner's map icons once it has.
function Module:OnAddOnLoaded(_, loadedName)
  if loadedName == BLIZZARD_MAP_ADDON then
    TakeOverWorldMap()
  elseif loadedName == ns.RareScanner.ADDON then
    ns.RareScanner:Watch()
  end
end
