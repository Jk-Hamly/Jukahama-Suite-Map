local addonName, ns = ...
local Jukahama = Jukahama

local L = Jukahama.L

local floor = math.floor

-- Text over the map's bottom-left corner: the zone under the cursor with its level range, and the
-- player's and the cursor's zone coordinates (0-100, as on Blizzard's zone maps).
local Coordinates = {}
ns.Coordinates = Coordinates

-- Coordinates are shown to one decimal place; a change smaller than that leaves the text alone.
local PRECISION = 10
local NO_VALUE = "-"

local zoneText, coordinatesText
-- What is on show (coordinates in tenths), to skip setting the same text again.
local shownZone, shownZoneMap, shownPlayerX, shownPlayerY, shownCursorX, shownCursorY
-- The game's zone map ID -> its level range as shown (" (10-20)", or "" without one).
local levelTexts = {}

-- Returns a zone map position (0-1) in tenths of a coordinate, or nil without one.
local function ToTenths(position)
  if not position then
    return nil, nil
  end
  local x, y = position:GetXY()
  return floor(x * 100 * PRECISION + 0.5), floor(y * 100 * PRECISION + 0.5)
end

-- Formats coordinates given in tenths, or a dash for none.
local function FormatTenths(x, y)
  if not x then
    return NO_VALUE
  end
  return ("%.1f, %.1f"):format(x / PRECISION, y / PRECISION)
end

-- Returns a zone map's level range as shown after its name, worked out once per map.
local function GetLevelText(uiMapID)
  if not uiMapID then
    return ""
  end
  local text = levelTexts[uiMapID]
  if not text then
    local minLevel, maxLevel = C_Map.GetMapLevels(uiMapID)
    if not maxLevel or maxLevel <= 0 then
      text = ""
    elseif minLevel == maxLevel then
      text = L[" (%d)"]:format(maxLevel)
    else
      text = L[" (%d-%d)"]:format(minLevel, maxLevel)
    end
    levelTexts[uiMapID] = text
  end
  return text
end

-- Returns the player's position on the zone map they are in, or nil (instances, no map).
local function GetPlayerZonePosition()
  local uiMapID = C_Map.GetBestMapForUnit("player")
  return uiMapID and C_Map.GetPlayerMapPosition(uiMapID, "player")
end

-- Returns the game's zone map and the position on it of an atlas point, or nil over the sea or
-- outside any zone.
local function GetCursorZonePosition(atlasX, atlasY)
  local mapID, north, west = ns.Data:GetAtlasWorldPosition(atlasX, atlasY)
  if not mapID then
    return nil
  end
  return ns.Data:GetZoneMapPosition(mapID, north, west)
end

-- Creates the text over parent's bottom-left corner: plain text, its font's shadow keeping it
-- readable over the map. Returns the frame it is on.
function Coordinates:Create(parent)
  local Style = Jukahama.Style
  local metrics = Style.Map
  -- A frame of its own only to draw above the tiles and other addons' icons.
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetAllPoints()
  panel:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.CONTROLS)
  coordinatesText = Style:CreateText(panel, "SMALL")
  coordinatesText:SetPoint("BOTTOMLEFT", metrics.EDGE_OFFSET, metrics.EDGE_OFFSET)
  zoneText = Style:CreateText(panel, "BODY")
  zoneText:SetPoint("BOTTOMLEFT", coordinatesText, "TOPLEFT", 0, metrics.LEGEND_GAP)
  shownPlayerX = false
  return panel
end

-- Shows the zone name (nil: none) with the level range of the game's zone map under the cursor,
-- the player's coordinates, and the cursor's at atlas point (cursorX, cursorY), or a dash for the
-- cursor when cursorX is nil (off the map).
function Coordinates:Update(cursorX, cursorY, zone)
  local playerX, playerY = ToTenths(GetPlayerZonePosition())
  local zoneMap, atX, atY
  if cursorX then
    local position
    zoneMap, position = GetCursorZonePosition(cursorX, cursorY)
    atX, atY = ToTenths(position)
  end
  if zone ~= shownZone or zoneMap ~= shownZoneMap then
    shownZone, shownZoneMap = zone, zoneMap
    zoneText:SetText(zone and zone .. GetLevelText(zoneMap) or "")
  end
  if playerX == shownPlayerX and playerY == shownPlayerY and atX == shownCursorX
      and atY == shownCursorY then
    return
  end
  shownPlayerX, shownPlayerY, shownCursorX, shownCursorY = playerX, playerY, atX, atY
  coordinatesText:SetText(L["Player: %s   Cursor: %s"]:format(FormatTenths(playerX, playerY),
    FormatTenths(atX, atY)))
end

-- Shows two lines of its own in place of the zone and coordinates (the instance view's dungeon
-- and floor); the next Update writes both lines again.
function Coordinates:ShowText(title, line)
  zoneText:SetText(title)
  coordinatesText:SetText(line)
  shownZone, shownPlayerX = false, false
end
