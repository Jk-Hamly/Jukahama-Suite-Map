local addonName, ns = ...
local Jukahama = Jukahama

local L = Jukahama.L
local Module = ns.module

local GameTooltip = GameTooltip

-- The player's own markers: pins they drop (Shift-click the map), the game's waypoint (set from a
-- pin, or anywhere else, such as Blizzard's map) and their corpse while they are dead. Pins are
-- saved by world position (map table ID, yards north and west), so they survive map layout
-- changes (MapGen guide, section 8).
local Markers = {}
ns.Markers = Markers

-- The events the markers follow while the map is open.
local WAYPOINT_EVENT = "USER_WAYPOINT_UPDATED"
local DEATH_EVENTS = { "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }

local layer
-- One button per saved pin, by its index in db.pins; reused, never more than ever were pinned.
local pinButtons = {}
local waypointButton, corpseButton
local drawnYardsPerPixel

-- Places a marker at its atlas point (button.x, button.y), or hides it without one.
local function PlaceMarker(button)
  if not button.x or not drawnYardsPerPixel then
    button:Hide()
    return
  end
  button:ClearAllPoints()
  button:SetPoint("CENTER", layer, "TOPLEFT", button.x / drawnYardsPerPixel,
    -button.y / drawnYardsPerPixel)
  button:Show()
end

-- Shows a marker's tooltip: its name, then what clicking it does.
local function OnMarkerEnter(button)
  GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
  GameTooltip:SetText(button.label)
  for _, line in ipairs(button.instructions) do
    GameTooltip:AddLine(line, 1, 1, 1)
  end
  GameTooltip:Show()
end

-- Hides a marker's tooltip.
local function OnMarkerLeave(button)
  if GameTooltip:IsOwned(button) then
    GameTooltip:Hide()
  end
end

-- Creates a hidden marker button with a tooltip naming it and listing its clicks.
local function CreateMarker(label, instructions, onClick)
  local size = Jukahama.Style.Map.MARKER_SIZE
  local button = CreateFrame("Button", nil, layer)
  button:SetSize(size, size)
  button.icon = button:CreateTexture(nil, "ARTWORK")
  button.icon:SetAllPoints()
  button.label, button.instructions = label, instructions
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:SetScript("OnClick", onClick)
  button:SetScript("OnEnter", OnMarkerEnter)
  button:SetScript("OnLeave", OnMarkerLeave)
  button:Hide()
  return button
end

-- Makes a world position the game's waypoint, which the game marks in the world and tracks.
local function SetWaypoint(mapID, north, west)
  local uiMapID, position = ns.Data:GetZoneMapPosition(mapID, north, west)
  if not uiMapID or not C_Map.CanSetUserWaypointOnMap(uiMapID) then
    Jukahama:Debug("Map: the game allows no waypoint here")
    return
  end
  C_Map.SetUserWaypoint(UiMapPoint.CreateFromVector2D(uiMapID, position))
  C_SuperTrack.SetSuperTrackedUserWaypoint(true)
end

-- Shows the game's waypoint, wherever it was set.
local function RefreshWaypoint()
  local point = C_Map.GetUserWaypoint()
  waypointButton.x, waypointButton.y = nil, nil
  if point then
    waypointButton.x, waypointButton.y = ns.Data:GetMapPositionAtlas(point.uiMapID,
      point.position)
  end
  PlaceMarker(waypointButton)
end

-- Shows the player's corpse, if they have one on these continents.
local function RefreshCorpse()
  corpseButton.x, corpseButton.y = nil, nil
  for _, continent in ipairs(ns.Data:GetContinentMaps()) do
    local position = C_DeathInfo.GetCorpseMapPosition(continent)
    if position then
      corpseButton.x, corpseButton.y = ns.Data:GetMapPositionAtlas(continent, position)
      break
    end
  end
  PlaceMarker(corpseButton)
end

-- A click on a pin: left makes it the waypoint, right removes it.
local function OnPinClick(button, mouseButton)
  local pins = Module.global.pins
  local pin = pins[button.index]
  if not pin then
    return
  end
  if mouseButton == "RightButton" then
    table.remove(pins, button.index)
    OnMarkerLeave(button)
    Markers:RefreshPins()
  else
    SetWaypoint(pin.mapID, pin.north, pin.west)
  end
end

-- A click on the waypoint: left tracks it, right clears it.
local function OnWaypointClick(_, mouseButton)
  if mouseButton == "RightButton" then
    C_Map.ClearUserWaypoint()
  else
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
  end
end

-- Shows every saved pin.
function Markers:RefreshPins()
  local pins = Module.global.pins
  for index, pin in ipairs(pins) do
    local button = pinButtons[index]
    if not button then
      button = CreateMarker(L["Map pin"],
        { L["Click: set as waypoint"], L["Right-click: remove"] }, OnPinClick)
      button.icon:SetAtlas(Jukahama.Style.Atlases.MAP_PIN)
      button.index = index
      pinButtons[index] = button
    end
    button.x, button.y = ns.Data:GetWorldAtlasPosition(pin.mapID, pin.north, pin.west)
    PlaceMarker(button)
  end
  for index = #pins + 1, #pinButtons do
    pinButtons[index].x = nil
    pinButtons[index]:Hide()
  end
end

-- Drops a pin at an atlas point and makes it the waypoint.
function Markers:AddPinAt(atlasX, atlasY)
  local mapID, north, west = ns.Data:GetAtlasWorldPosition(atlasX, atlasY)
  if not mapID then
    return
  end
  local pins = Module.global.pins
  pins[#pins + 1] = { mapID = mapID, north = north, west = west }
  self:RefreshPins()
  SetWaypoint(mapID, north, west)
end

-- Creates the markers' layer, above other addons' icons and below the player arrow.
function Markers:Create(parent)
  local Style = Jukahama.Style
  layer = CreateFrame("Frame", nil, parent)
  layer:SetSize(1, 1)
  layer:SetFrameLevel(parent:GetFrameLevel() + Style.Map.FRAME_LEVELS.MARKERS)
  waypointButton = CreateMarker(L["Waypoint"],
    { L["Click: track"], L["Right-click: clear"] }, OnWaypointClick)
  waypointButton.icon:SetAtlas(Style.Atlases.WAYPOINT)
  -- Above the pins: a pin that is the waypoint shows as the waypoint.
  waypointButton:SetFrameLevel(layer:GetFrameLevel() + 2)
  corpseButton = CreateMarker(L["Your corpse"], {})
  corpseButton.icon:SetTexture(Style.Textures.CORPSE)
  corpseButton.icon:SetTexCoord(unpack(Style.Map.CORPSE_TEXCOORD))
end

-- Starts or stops following the waypoint and the player's death, as the map opens or closes;
-- opening shows everything afresh.
function Markers:SetActive(isActive)
  if isActive then
    Module:RegisterEvent(WAYPOINT_EVENT, RefreshWaypoint)
    for _, event in ipairs(DEATH_EVENTS) do
      Module:RegisterEvent(event, RefreshCorpse)
    end
    self:RefreshPins()
    RefreshWaypoint()
    RefreshCorpse()
  else
    Module:UnregisterEvent(WAYPOINT_EVENT)
    for _, event in ipairs(DEATH_EVENTS) do
      Module:UnregisterEvent(event)
    end
  end
end

-- Moves the markers' layer with the camera and places the markers for a new zoom. Markers sit in
-- atlas yards on the layer, so panning moves the layer only.
function Markers:Draw(camX, camY, yardsPerPixel, width, height)
  layer:ClearAllPoints()
  layer:SetPoint("TOPLEFT", layer:GetParent(), "TOPLEFT", width / 2 - camX / yardsPerPixel,
    -(height / 2 - camY / yardsPerPixel))
  if yardsPerPixel ~= drawnYardsPerPixel then
    drawnYardsPerPixel = yardsPerPixel
    for _, button in ipairs(pinButtons) do
      PlaceMarker(button)
    end
    PlaceMarker(waypointButton)
    PlaceMarker(corpseButton)
  end
end

-- Removes every saved pin.
function Module:ClearPins()
  wipe(self.global.pins)
  if layer then
    Markers:RefreshPins()
  end
end
