local addonName, ns = ...

local L = ns.L

local floor = math.floor
local UnitPosition = UnitPosition
local GetTime = GetTime

-- Text over the map's bottom-left corner: the zone under the cursor with its level range, and the
-- player's and the cursor's zone coordinates (0-100, as on Blizzard's zone maps).
local Coordinates = {}
ns.Coordinates = Coordinates

-- Coordinates are kept in tenths; they are shown to the decimal places set (coordinateDecimals),
-- and a change smaller than a tenth leaves the text alone.
local PRECISION = 10
local NO_VALUE = "-"
-- The coordinates' format for each number of decimal places.
local FORMATS = { [0] = "%.0f, %.0f", [1] = "%.1f, %.1f" }

local zoneText, coordinatesText
-- What is on show (coordinates in tenths), to skip setting the same text again.
local shownZone, shownZoneMap, shownPlayerX, shownPlayerY, shownCursorX, shownCursorY
-- The last positions asked about and their answers in tenths: the player's world position, and
-- the cursor's atlas point. Asking the game makes new tables, so it is asked only on a change.
local askedWorldX, askedWorldY, playerTenthsX, playerTenthsY
local askedCursorX, askedCursorY, cursorZoneMap, cursorTenthsX, cursorTenthsY
-- When the game was last asked: no more often than Style.Map.COORDINATES_SECONDS.
local askedAt = 0
-- The game's zone map ID -> its level range as shown before the zone's name ("[10-20] ", or ""
-- without one).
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
  return FORMATS[ns.map.db.coordinateDecimals]:format(x / PRECISION, y / PRECISION)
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
      text = L["[%d] "]:format(maxLevel)
    else
      text = L["[%d-%d] "]:format(minLevel, maxLevel)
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
  local Style = ns.Style
  local metrics = Style.Map
  -- A frame of its own only to draw above the tiles and other addons' icons.
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetAllPoints()
  panel:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.CONTROLS)
  coordinatesText = Style:CreateText(panel, "SMALL")
  coordinatesText:SetPoint("BOTTOMLEFT", metrics.EDGE_OFFSET, metrics.EDGE_OFFSET)
  zoneText = Style:CreateText(panel, "BODY")
  Coordinates:ApplySettings()
  return panel
end

-- Shows the zone name (nil: none) with the level range of the game's zone map under the cursor,
-- the player's coordinates, and the cursor's at atlas point (cursorX, cursorY), or a dash for the
-- cursor when cursorX is nil (off the map).
function Coordinates:Update(cursorX, cursorY, zone)
  -- Asking the game for a zone position makes a table, so while the player or the cursor moves
  -- it is asked at most every COORDINATES_SECONDS; the text keeps the last answer between.
  local now = GetTime()
  local canAsk = now - askedAt >= ns.Style.Map.COORDINATES_SECONDS
  -- UnitPosition makes no table; without it (in an instance) the player's map is asked each time.
  local worldY, worldX = UnitPosition("player")
  if canAsk and (not worldX or worldX ~= askedWorldX or worldY ~= askedWorldY) then
    askedWorldX, askedWorldY, askedAt = worldX, worldY, now
    playerTenthsX, playerTenthsY = ToTenths(GetPlayerZonePosition())
  end
  local playerX, playerY = playerTenthsX, playerTenthsY
  -- Leaving the map shows the dash at once; it makes no table.
  if (canAsk or not cursorX) and (cursorX ~= askedCursorX or cursorY ~= askedCursorY) then
    askedAt = now
    askedCursorX, askedCursorY = cursorX, cursorY
    cursorZoneMap, cursorTenthsX, cursorTenthsY = nil, nil, nil
    if cursorX then
      local position
      cursorZoneMap, position = GetCursorZonePosition(cursorX, cursorY)
      cursorTenthsX, cursorTenthsY = ToTenths(position)
    end
  end
  local zoneMap, atX, atY = cursorZoneMap, cursorTenthsX, cursorTenthsY
  if zone ~= shownZone or zoneMap ~= shownZoneMap then
    shownZone, shownZoneMap = zone, zoneMap
    zoneText:SetText(zone and GetLevelText(zoneMap) .. zone or "")
  end
  if playerX == shownPlayerX and playerY == shownPlayerY and atX == shownCursorX
      and atY == shownCursorY then
    return
  end
  shownPlayerX, shownPlayerY, shownCursorX, shownCursorY = playerX, playerY, atX, atY
  coordinatesText:SetText(L["Player: %s   Cursor: %s"]:format(FormatTenths(playerX, playerY),
    FormatTenths(atX, atY)))
end

-- Shows or hides the coordinates line (showCoordinates), and writes it again for the decimal
-- places set.
function Coordinates:ApplySettings()
  local isShown = ns.map.db.showCoordinates
  local metrics = ns.Style.Map
  coordinatesText:SetShown(isShown)
  -- The zone name takes the coordinates' place when they are hidden.
  zoneText:ClearAllPoints()
  if isShown then
    zoneText:SetPoint("BOTTOMLEFT", coordinatesText, "TOPLEFT", 0, metrics.LEGEND_GAP)
  else
    zoneText:SetPoint("BOTTOMLEFT", coordinatesText:GetParent(), "BOTTOMLEFT",
      metrics.EDGE_OFFSET, metrics.EDGE_OFFSET)
  end
  shownPlayerX = false
end

-- Shows two lines of its own in place of the zone and coordinates (the instance view's dungeon
-- and floor); the next Update writes both lines again.
function Coordinates:ShowText(title, line)
  zoneText:SetText(title)
  coordinatesText:SetText(line)
  shownZone, shownPlayerX = false, false
end
