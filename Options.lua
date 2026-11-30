local addonName, ns = ...
local Jukahama = Jukahama

local L = Jukahama.L
local Module = ns.module

-- The icons whose size is a setting: a key of db.iconSizes, and its name on the page.
local ICON_SIZES = {
  { key = "player", label = L["Player"] },
  { key = "groupMembers", label = L["Party and raid"] },
  { key = "places", label = L["Places (flight paths, townsfolk, dungeons)"] },
}

-- The groups of markers that can hide as the map zooms out: a key of db.hideZoom, and its name.
local ZOOM_GROUPS = {
  { key = "travel", label = L["Flight paths and ports"] },
  { key = "dungeons", label = L["Dungeon entrances"] },
  { key = "townsfolk", label = L["Townsfolk"] },
  { key = "trainers", label = L["Trainers"] },
  { key = "vendors", label = L["Vendors"] },
  { key = "addons", label = L["Other addons' icons"] },
}
-- The names of the zooms they can hide past (Style.Map.ZOOM_STOPS), in order, over the sliders.
local ZOOM_STOP_LABELS = {
  town = L["Town"], zone = L["Zone"], region = L["Region"],
  continent = L["Continent"], never = L["Never Hide"],
}

-- Returns the index in Style.Map.ZOOM_STOPS of a group's zoom (a key of db.hideZoom).
local function GetZoomStopIndex(module, group)
  local key = module.db.hideZoom[group]
  for index, stop in ipairs(Jukahama.Style.Map.ZOOM_STOPS) do
    if stop.key == key then
      return index
    end
  end
  return #Jukahama.Style.Map.ZOOM_STOPS
end

-- Registers the map's page with the core options window.
function Module:RegisterOptionsPage()
  local Options = Jukahama.Options

  -- Returns a function reading one setting (a key of db, or of db.iconSizes), so its control
  -- follows a profile change.
  local function Get(key)
    return function()
      return self.db[key]
    end
  end
  local function GetIconSize(key)
    return function()
      return self.db.iconSizes[key]
    end
  end

  -- Builds the page the first time it is shown.
  local function BuildPage(panel)
    local layout = Options:CreateLayout(panel)
    Options:AddHeading(layout, L["Map"], "HEADING")
    Options:AddDescription(layout, L["One seamless map of both continents. Caves and what the "
      .. "map shows (Filter) are switched with the map's own buttons."])
    -- Caves and the legend's kinds are switched on the map itself (its round buttons
    -- and legend panel), so they have no control here.
    Options:AddHeading(layout, L["When the map opens"], "HEADER")
    Options:AddCheckbox(layout, L["Open centred on me and following"], Get("followOnOpen"),
      function(checkbox)
        self:SetMapSetting("followOnOpen", checkbox:GetChecked())
      end, L["Every opening centres the map on you and keeps you in the middle as you move, "
        .. "until you drag the map."])
    Options:AddHeading(layout, L["Look"], "HEADER")
    Options:AddSlider(layout, L["Brightness (%)"], Get("brightness"),
      Jukahama.Style.Map.BRIGHTNESS_MIN, Jukahama.Style.Map.BRIGHTNESS_MAX,
      function(brightness)
        self:SetMapSetting("brightness", brightness)
      end, L["How bright the map itself is drawn: its land, sea and dungeon maps. Markers and "
        .. "icons keep their own brightness."])
    Options:AddHeading(layout, L["Show on the map"], "HEADER")
    Options:AddCheckbox(layout, L["Show caves and mines while in one"], Get("autoUnderground"),
      function(checkbox)
        self:SetMapSetting("autoUnderground", checkbox:GetChecked())
      end, L["Switches to the underground view by itself while you are in a cave or mine, and "
        .. "back as you leave."])
    Options:AddHeading(layout, L["Hide when zoomed out past"], "HEADER")
    Options:AddDescription(layout, L["Each kind of marker hides once the map is zoomed out "
      .. "further than this, so the zoomed-out map stays clear."])
    local stops = Jukahama.Style.Map.ZOOM_STOPS
    local stopNames, rows = {}, {}
    for index, stop in ipairs(stops) do
      stopNames[index] = ZOOM_STOP_LABELS[stop.key]
    end
    for _, group in ipairs(ZOOM_GROUPS) do
      rows[#rows + 1] = {
        label = group.label,
        get = function()
          return GetZoomStopIndex(self, group.key)
        end,
        set = function(index)
          self:SetHideZoom(group.key, stops[index].key)
        end,
        tooltip = L["Slide to where these markers hide as the map zooms out: past a town, "
          .. "a zone, a region or a continent, or never."],
      }
    end
    Options:AddStepSliders(layout, stopNames, rows)
    Options:AddHeading(layout, L["While moving"], "HEADER")
    Options:AddCheckbox(layout, L["Fade the map while moving"], Get("fadeWhileMoving"),
      function(checkbox)
        self:SetMapSetting("fadeWhileMoving", checkbox:GetChecked())
      end, L["The map turns see-through while you move, unless the pointer is over it."])
    Options:AddSlider(layout, L["Opacity (%)"], Get("fadeOpacity"),
      Jukahama.Style.Map.FADE_OPACITY_MIN, Jukahama.Style.Map.FADE_OPACITY_MAX,
      function(opacity)
        self:SetMapSetting("fadeOpacity", opacity)
      end, L["How solid the map stays while you move."])
    Options:AddHeading(layout, L["Pins"], "HEADER")
    Options:AddButton(layout, L["Remove all pins"], function()
      self:ClearPins()
    end, L["Removes every pin you dropped on the map (Shift-click). Pins are kept for all "
      .. "your characters, whatever the profile."])
    Options:AddHeading(layout, L["Flight paths"], "HEADER")
    Options:AddButton(layout, L["Forget this character's flight paths"], function()
      self:ForgetKnownFlightPaths()
    end, L["The map shows flight paths this character has not been seen to know as "
      .. "undiscovered; the next flight master you talk to notes them again."])
    Options:AddHeading(layout, L["Icon sizes"], "HEADER")
    local metrics = Jukahama.Style.Map
    for _, icon in ipairs(ICON_SIZES) do
      Options:AddSlider(layout, icon.label, GetIconSize(icon.key), metrics.ICON_SIZE_MIN,
        metrics.ICON_SIZE_MAX, function(size)
          self:SetIconSize(icon.key, size)
        end, L["The size of these icons on the map, in pixels."])
    end
    Options:AddHeading(layout, L["Off the map on show"], "HEADER")
    Options:AddDescription(layout, L["When you or your group are off the part of the map on "
      .. "show, your icons wait at its edge, pointing the way."])
    Options:AddSlider(layout, L["Distance from the edge"], Get("edgeIconInset"),
      metrics.EDGE_ICON_INSET_MIN, metrics.EDGE_ICON_INSET_MAX, function(inset)
        self:SetMapSetting("edgeIconInset", inset)
      end, L["How far inside the map's edge the icons wait, in pixels."])
    Options:AddSlider(layout, L["Player ring size (%)"], Get("playerRingSize"),
      metrics.PLAYER_RING_SIZE_MIN, metrics.PLAYER_RING_SIZE_MAX, function(size)
        self:SetMapSetting("playerRingSize", size)
      end, L["The gold ring round your arrow: the size of its inside, in percent of the arrow."])
    Options:AddSlider(layout, L["Pointer size (%)"], Get("playerPointerSize"),
      metrics.PLAYER_POINTER_SIZE_MIN, metrics.PLAYER_POINTER_SIZE_MAX, function(size)
        self:SetMapSetting("playerPointerSize", size)
      end, L["The pointer on the ring, aimed at where you are, in percent of its own size."])
    Options:AddSlider(layout, L["Pulse every (seconds)"], Get("pulseInterval"),
      metrics.PLAYER_PULSE_INTERVAL_MIN, metrics.PLAYER_PULSE_INTERVAL_MAX, function(seconds)
        self:SetMapSetting("pulseInterval", seconds)
      end, L["How often a ring pulses in towards your arrow to catch the eye."])
    Options:AddHeading(layout, L["Position"], "HEADER")
    Options:AddButton(layout, L["Reset window position"], function()
      self:ResetLayout()
    end, L["Puts the map window back in the middle of the screen at its first size."])
  end

  Options:RegisterPage(self.name, L["Map"], BuildPage, Jukahama.Style.Options.NAV_ICONS.map)
end
