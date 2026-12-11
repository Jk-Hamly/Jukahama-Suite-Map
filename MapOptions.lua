local addonName, ns = ...

local L = ns.L
local Module = ns.map

-- The icons whose size is a setting: a key of db.iconSizes, its name on the page and its tooltip.
local ICON_SIZES = {
  { key = "player", label = L["Player"], tooltip = L["The size of your arrow, in pixels."] },
  { key = "groupMembers", label = L["Party and raid"],
    tooltip = L["The size of your group's icons, in pixels."] },
  { key = "places", label = L["Places"], tooltip = L["The size of flight paths, ports, "
    .. "townsfolk, trainers, vendors and dungeon entrances, in pixels."] },
  { key = "pins", label = L["Pins and waypoint"],
    tooltip = L["The size of your pins, the waypoint and your corpse, in pixels."] },
}

-- The groups of markers that can hide as the map zooms out: a key of db.hideZoom, its name, and
-- its tooltip.
local ZOOM_GROUPS = {
  { key = "travel", label = L["Flight paths and ports"] },
  { key = "dungeons", label = L["Dungeon entrances"] },
  { key = "townsfolk", label = L["Townsfolk"] },
  { key = "trainers", label = L["Trainers"] },
  { key = "vendors", label = L["Vendors"] },
  { key = "addons", label = L["Other addons' icons"],
    tooltip = L["Slide to where other addons' icons hide as the map zooms out. GatherMate2, "
      .. "HandyNotes and RareScanner icons always hide past a zone, as on their own maps."] },
}
-- The names of the zooms they can hide past (Style.Map.ZOOM_STOPS), and the map can open at
-- (Style.Map.OPEN_ZOOMS), over the sliders.
local ZOOM_STOP_LABELS = {
  close = L["Close"], town = L["Town"], zone = L["Zone"], region = L["Region"],
  continent = L["Continent"], never = L["Never Hide"],
}
-- How the map can go to a place (db.travelStyle), in the menu's order.
local TRAVEL_STYLES = {
  { key = "snap", label = L["Snap to location"] },
  { key = "slide", label = L["Slide to location"] },
  { key = "fly", label = L["Fly to location"] },
}
-- The sides a map icon's tooltip can show on (db.tooltipSide), in the menu's order.
local TOOLTIP_SIDES = {
  { key = "left", label = L["Left"] },
  { key = "right", label = L["Right"] },
  { key = "auto", label = L["Away from the screen's edge"] },
}

-- Returns the index in stops (a list of { key }) of the stop whose key is key, else the last.
local function GetStopIndex(stops, key)
  for index, stop in ipairs(stops) do
    if stop.key == key then
      return index
    end
  end
  return #stops
end

-- Returns the names of stops (a list of { key }), in order, for a step slider's heading.
local function GetStopNames(stops)
  local names = {}
  for index, stop in ipairs(stops) do
    names[index] = ZOOM_STOP_LABELS[stop.key]
  end
  return names
end

-- Asks before running onAccept, which deletes saved data, with Blizzard's confirmation dialog.
local function Confirm(text, onAccept)
  StaticPopup_ShowCustomGenericConfirmation({ text = text, callback = onAccept })
end

-- Registers the map's pages with the options window: the map itself, navigation, icons, and the
-- player and group.
function Module:RegisterOptionsPage()
  local Options = ns.Options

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
  -- Returns a slider's onChange or a checkbox's onClick writing one setting.
  local function Set(key)
    return function(value)
      self:SetMapSetting(key, value)
    end
  end
  local function SetChecked(key)
    return function(checkbox)
      self:SetMapSetting(key, checkbox:GetChecked())
    end
  end

  -- Builds the map's own page (opening, look, underground, coordinates, window) the first time
  -- it is shown.
  local function BuildMapPage(panel)
    local metrics = ns.Style.Map
    local layout = Options:CreateLayout(panel)
    Options:AddHeading(layout, L["Map"], "HEADING")
    -- The underground view and the legend's kinds are switched on the map itself (its round
    -- buttons and the Filter panel), so they have no control here.
    Options:AddDescription(layout, L["One seamless map of both continents. The underground "
      .. "view and what the map shows are switched with the map's own buttons (Underground "
      .. "view, Filter)."])

    Options:AddHeading(layout, L["When the map opens"], "HEADER")
    Options:AddCheckbox(layout, L["Open centred on me and following"], Get("followOnOpen"),
      SetChecked("followOnOpen"), L["Every opening centres the map on you and keeps you in "
        .. "the middle as you move, until you drag the map."])
    local openZooms = metrics.OPEN_ZOOMS
    Options:AddStepSliders(layout, GetStopNames(openZooms), { {
      label = L["Zoom on the first opening"],
      get = function()
        return GetStopIndex(openZooms, self.db.openZoom)
      end,
      set = function(index)
        self:SetMapSetting("openZoom", openZooms[index].key)
      end,
      tooltip = L["How far in the map is zoomed the first time you open it in a session; "
        .. "later openings keep the zoom you left it at."],
    } })

    Options:AddHeading(layout, L["Look"], "HEADER")
    Options:AddSlider(layout, L["Brightness (%)"], Get("brightness"), metrics.BRIGHTNESS_MIN,
      metrics.BRIGHTNESS_MAX, Set("brightness"), L["How bright the map itself is drawn: its "
        .. "land, sea and dungeon maps. Markers and icons keep their own brightness."])
    Options:AddCheckbox(layout, L["Fade the map while moving"], Get("fadeWhileMoving"),
      SetChecked("fadeWhileMoving"), L["The map turns see-through while you move, unless the "
        .. "pointer is over it."])
    Options:AddSlider(layout, L["Opacity while moving (%)"], Get("fadeOpacity"),
      metrics.FADE_OPACITY_MIN, metrics.FADE_OPACITY_MAX, Set("fadeOpacity"),
      L["How solid the map stays while you move, when fading while moving is on."])

    Options:AddHeading(layout, L["Underground"], "HEADER")
    Options:AddCheckbox(layout, L["Show caves and mines while in one"], Get("autoUnderground"),
      SetChecked("autoUnderground"), L["Switches to the underground view by itself while you "
        .. "are in a cave or mine, and back as you leave."])
    Options:AddSlider(layout, L["Cave distance (%)"], Get("caveZoomPercent"),
      metrics.CAVE_ZOOM_PERCENT_MIN, metrics.CAVE_ZOOM_PERCENT_MAX, Set("caveZoomPercent"),
      L["How far zoomed out caves and mines still show in the underground view: higher shows "
        .. "them further out."])

    Options:AddHeading(layout, L["Coordinates"], "HEADER")
    Options:AddCheckbox(layout, L["Show coordinates"], Get("showCoordinates"),
      SetChecked("showCoordinates"), L["Shows your and the cursor's coordinates in the map's "
        .. "bottom-left corner, under the zone's name."])
    Options:AddSlider(layout, L["Decimal places"], Get("coordinateDecimals"), 0, 1,
      Set("coordinateDecimals"), L["Coordinates to whole numbers (0) or to one decimal place "
        .. "(1)."])

    Options:AddHeading(layout, L["Window"], "HEADER")
    Options:AddCheckbox(layout, L["Remember where the window was dragged"],
      Get("rememberPosition"), SetChecked("rememberPosition"), L["The map opens where you "
        .. "last dragged it by its title bar, instead of in the middle of the screen."])
    Options:AddCheckbox(layout, L["Make room for panels beside the map"],
      Get("shiftForPanels"), SetChecked("shiftForPanels"), L["A panel opening beside the "
        .. "map (the quest log, the dungeons and raids) moves the map left by half its width, "
        .. "and back as it closes."])
    Options:AddButton(layout, L["Reset window size and position"], function()
      self:ResetLayout()
    end, L["Puts the map window back in the middle of the screen at its first size."])
  end

  -- Builds the navigation page (zoom, going to a place) the first time it is shown.
  local function BuildNavigationPage(panel)
    local metrics = ns.Style.Map
    local layout = Options:CreateLayout(panel)
    Options:AddHeading(layout, L["Navigation"], "HEADING")
    Options:AddDescription(layout, L["How the map zooms, and how it takes you to a place you "
      .. "search for or pick."])

    Options:AddHeading(layout, L["Zoom"], "HEADER")
    Options:AddSlider(layout, L["Zoom per wheel notch (%)"], Get("zoomStepPercent"),
      metrics.ZOOM_STEP_PERCENT_MIN, metrics.ZOOM_STEP_PERCENT_MAX, Set("zoomStepPercent"),
      L["How much one turn of the mouse wheel zooms the map: more takes fewer turns."])
    Options:AddSlider(layout, L["Zoom speed"], Get("zoomSpeed"), metrics.ZOOM_SPEED_MIN,
      metrics.ZOOM_SPEED_MAX, Set("zoomSpeed"),
      L["How quickly the map glides to a new zoom: higher is snappier."])

    Options:AddHeading(layout, L["Going to a place"], "HEADER")
    Options:AddDropdown(layout, L["Transition"], function(_, root)
      for _, travelStyle in ipairs(TRAVEL_STYLES) do
        root:CreateRadio(travelStyle.label, function(key)
          return self.db.travelStyle == key
        end, function(key)
          self:SetMapSetting("travelStyle", key)
        end, travelStyle.key)
      end
    end, L["How the map goes to a place you search for or pick (the quest log's or the "
      .. "dungeons' location cards). Snap: there at once. Slide: pans there without zooming. "
      .. "Fly: zooms out, across and back in, further out the further it goes."])
    Options:AddSlider(layout, L["Transition speed (%)"], Get("travelSpeed"),
      metrics.TRAVEL_SPEED_MIN, metrics.TRAVEL_SPEED_MAX, Set("travelSpeed"),
      L["How fast the map slides or flies to a place, in percent of the usual speed."])
    Options:AddSlider(layout, L["Pulses on a found place"], Get("placePulseCount"),
      metrics.PLACE_PULSE_COUNT_MIN, metrics.PLACE_PULSE_COUNT_MAX, Set("placePulseCount"),
      L["How many rings land on a place you pick in the search, to catch the eye; 0 for none."])
  end

  -- Builds the icons page (sizes, hiding as the map zooms out, tooltips, pins) the first time it
  -- is shown.
  local function BuildIconsPage(panel)
    local metrics = ns.Style.Map
    local layout = Options:CreateLayout(panel)
    Options:AddHeading(layout, L["Icons"], "HEADING")
    Options:AddDescription(layout, L["The map's icons: their size, when they hide as the map "
      .. "zooms out, their tooltips, and your saved pins."])

    Options:AddHeading(layout, L["Icon sizes"], "HEADER")
    for _, icon in ipairs(ICON_SIZES) do
      Options:AddSlider(layout, icon.label, GetIconSize(icon.key), metrics.ICON_SIZE_MIN,
        metrics.ICON_SIZE_MAX, function(size)
          self:SetIconSize(icon.key, size)
        end, icon.tooltip)
    end
    Options:AddSlider(layout, L["Other addons' icons (%)"], Get("addonIconScale"),
      metrics.ADDON_ICON_SCALE_MIN, metrics.ADDON_ICON_SCALE_MAX, Set("addonIconScale"),
      L["The size of GatherMate2, HandyNotes and RareScanner icons on the map, in percent of "
        .. "their own."])

    Options:AddHeading(layout, L["Hide when zoomed out past"], "HEADER")
    Options:AddDescription(layout, L["Each kind of marker hides once the map is zoomed out "
      .. "further than this, so the zoomed-out map stays clear."])
    local stops = metrics.ZOOM_STOPS
    local rows = {}
    for _, group in ipairs(ZOOM_GROUPS) do
      rows[#rows + 1] = {
        label = group.label,
        get = function()
          return GetStopIndex(stops, self.db.hideZoom[group.key])
        end,
        set = function(index)
          self:SetHideZoom(group.key, stops[index].key)
        end,
        tooltip = group.tooltip or L["Slide to where these markers hide as the map zooms "
          .. "out: past a town, a zone, a region or a continent, or never."],
      }
    end
    Options:AddStepSliders(layout, GetStopNames(stops), rows)

    Options:AddHeading(layout, L["Tooltips"], "HEADER")
    Options:AddDropdown(layout, L["Tooltip side"], function(_, root)
      for _, side in ipairs(TOOLTIP_SIDES) do
        root:CreateRadio(side.label, function(key)
          return self.db.tooltipSide == key
        end, function(key)
          self:SetMapSetting("tooltipSide", key)
        end, side.key)
      end
    end, L["Which side of a map icon its tooltip shows on. Away from the screen's edge puts it "
      .. "on the side with more room."])

    Options:AddHeading(layout, L["Saved data"], "HEADER")
    Options:AddButton(layout, L["Remove all pins"], function()
      Confirm(L["Remove every pin you dropped on the map, for all your characters?"],
        function()
          self:ClearPins()
        end)
    end, L["Removes every pin you dropped on the map (Shift-click), after asking. Pins are kept "
      .. "for all your characters, whatever the profile."])
    Options:AddButton(layout, L["Forget this character's flight paths"], function()
      Confirm(L["Forget the flight paths this character is known to have?"], function()
        self:ForgetKnownFlightPaths()
      end)
    end, L["After asking: the map shows flight paths this character has not been seen to know "
      .. "as undiscovered; the next flight master you talk to notes them again."])
  end

  -- Builds the player and group page (the arrow's ring, the icons at the map's edge, pulses) the
  -- first time it is shown.
  local function BuildPlayerPage(panel)
    local metrics = ns.Style.Map
    local layout = Options:CreateLayout(panel)
    Options:AddHeading(layout, L["Player and Group"], "HEADING")
    Options:AddDescription(layout, L["How you and your group are marked on the map."])

    Options:AddHeading(layout, L["Your arrow's ring"], "HEADER")
    Options:AddDescription(layout, L["Zoomed far out, a ring marks your arrow."])
    Options:AddSlider(layout, L["Player ring size (%)"], Get("playerRingSize"),
      metrics.PLAYER_RING_SIZE_MIN, metrics.PLAYER_RING_SIZE_MAX, Set("playerRingSize"),
      L["The gold ring round your arrow: the size of its inside, in percent of the arrow."])
    Options:AddSlider(layout, L["Pointer size (%)"], Get("playerPointerSize"),
      metrics.PLAYER_POINTER_SIZE_MIN, metrics.PLAYER_POINTER_SIZE_MAX, Set("playerPointerSize"),
      L["The pointer on the ring, aimed at where you are, in percent of its own size."])

    Options:AddHeading(layout, L["Off the map's edge"], "HEADER")
    Options:AddDescription(layout, L["When you or your group are off the part of the map on "
      .. "show, your icons wait at its edge, pointing the way."])
    Options:AddSlider(layout, L["Distance from the edge"], Get("edgeIconInset"),
      metrics.EDGE_ICON_INSET_MIN, metrics.EDGE_ICON_INSET_MAX, Set("edgeIconInset"),
      L["How far inside the map's edge the icons wait, in pixels."])

    Options:AddHeading(layout, L["Pulses"], "HEADER")
    Options:AddSlider(layout, L["Pulse every (seconds)"], Get("pulseInterval"),
      metrics.PLAYER_PULSE_INTERVAL_MIN, metrics.PLAYER_PULSE_INTERVAL_MAX, Set("pulseInterval"),
      L["How often a ring pulses in towards your arrow to catch the eye."])
    Options:AddCheckbox(layout, L["Pulse group members"], Get("groupPulse"),
      SetChecked("groupPulse"), L["Each party or raid member's icon pulses every few seconds, "
        .. "so they are easy to find."])
  end

  local icons = ns.Style.Options.NAV_ICONS
  Options:RegisterPage(self.name, L["Map"], BuildMapPage, icons.map)
  Options:RegisterPage("MapNavigation", L["Navigation"], BuildNavigationPage, icons.navigation)
  Options:RegisterPage("MapIcons", L["Icons"], BuildIconsPage, icons.icons)
  Options:RegisterPage("MapPlayer", L["Player and Group"], BuildPlayerPage, icons.player)
end
