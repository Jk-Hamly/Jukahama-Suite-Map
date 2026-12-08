local addonName, ns = ...

local floor = math.floor
local UnitPosition = UnitPosition
local issecretvalue = issecretvalue

-- Positions on the one world map ("atlas" yards: east and south of its north-west corner), from
-- MapGen's data (Jukahama_Suite_Map_Data/assets/map-asset-instructions.md, sections 3 and 6).
local Data = {}
ns.Data = Data

-- Map table ID (UnitPosition's 4th value) -> map data, and back.
local mapsById, idsByMap = {}, {}
-- map -> the first cell of each run in map.zones.rle, for a binary search; built on first use.
local runStarts = {}

-- Drops MapGen's fills of open sea (most of its fill tiles), which the map's background already
-- shows, so the loaded data does not keep them; MapGen's files stay as shipped.
local function DropSeaFills(map, sea)
  for _, layer in pairs(map.layers) do
    if layer.fill then
      for _, fills in pairs(layer.fill) do
        for key, color in pairs(fills) do
          if color[1] == sea[1] and color[2] == sea[2] and color[3] == sea[3] then
            fills[key] = nil
          end
        end
      end
    end
  end
end

-- Each continent's Map table ID by its map key (map-asset-instructions.md section 3), for map data
-- shipped without its own (map.id, missing from the 2026-12-08 ship).
local CONTINENT_IDS = { azeroth = 0, kalimdor = 1 }

-- Indexes the shipped maps and works out the world's bounds.
function Data:Initialize()
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  local maps = {}
  for _, key in ipairs(MapGenData.atlas.maps) do
    local map = MapGenData.maps[key]
    maps[#maps + 1] = map
    DropSeaFills(map, MapGenData.atlas.sea)
    map.id = map.id or CONTINENT_IDS[key]
    local id = map.id
    mapsById[id], idsByMap[map] = map, id
    local bounds = map.atlas.bounds
    x0, y0 = math.min(x0, bounds[1]), math.min(y0, bounds[2])
    x1, y1 = math.max(x1, bounds[3]), math.max(y1, bounds[4])
  end
  self.maps = maps
  self.bounds = { x0, y0, x1, y1 }
  self.finestYardsPerPixel = maps[1].levels[0].ypp
end

-- Returns a unit's atlas point (the player or a group member), or nil where the map has no data
-- (instances) or the game keeps the position secret.
function Data:GetUnitPosition(unit)
  -- UnitPosition's first value grows north and its second west (guide section 3; to be checked
  -- in game, section 7).
  local north, west, _, mapID = UnitPosition(unit)
  if not north or issecretvalue(north) then
    return nil
  end
  return self:GetWorldAtlasPosition(mapID, north, west)
end

-- Returns the atlas point of a world position (map table ID, then yards north and west), or nil
-- for maps not on this one (instances).
function Data:GetWorldAtlasPosition(mapID, north, west)
  local map = mapsById[mapID]
  if not map then
    return nil
  end
  return (map.H - west) + map.atlas.east, (map.H - north) + map.atlas.south
end

-- Returns the map whose bounds hold an atlas point, or nil over open sea.
local function GetMapAt(maps, atlasX, atlasY)
  for i = 1, #maps do
    local bounds = maps[i].atlas.bounds
    if atlasX >= bounds[1] and atlasX < bounds[3] and atlasY >= bounds[2]
        and atlasY < bounds[4] then
      return maps[i]
    end
  end
end

-- Returns the map (continent) holding an atlas point, or nil over open sea.
function Data:GetMapAtPoint(atlasX, atlasY)
  return GetMapAt(self.maps, atlasX, atlasY)
end

-- Returns the world position of an atlas point: its map table ID, then yards north and west; or
-- nil over open sea between the maps.
function Data:GetAtlasWorldPosition(atlasX, atlasY)
  local map = GetMapAt(self.maps, atlasX, atlasY)
  if not map then
    return nil
  end
  return idsByMap[map], map.H - (atlasY - map.atlas.south), map.H - (atlasX - map.atlas.east)
end

-- Returns the atlas point of a position on one of the game's zone or continent maps (uiMapID,
-- position 0-1), or nil for maps not on this one.
function Data:GetMapPositionAtlas(uiMapID, position)
  local continentID, worldPosition = C_Map.GetWorldPosFromMapPos(uiMapID, position)
  if not worldPosition then
    return nil
  end
  -- The world position's first value is yards north, its second yards west (guide section 3).
  local north, west = worldPosition:GetXY()
  return self:GetWorldAtlasPosition(continentID, north, west)
end

-- Returns the game's continent map IDs (its world map's children), listed once.
function Data:GetContinentMaps()
  if not self.continentMaps then
    local continents = {}
    local world = C_Map.GetFallbackWorldMapID()
    for _, continent in ipairs(C_Map.GetMapChildrenInfo(world, Enum.UIMapType.Continent)) do
      continents[#continents + 1] = continent.mapID
    end
    self.continentMaps = continents
  end
  return self.continentMaps
end

-- Returns every continent of the world map and every zone in them, listed once.
function Data:GetZoneMaps()
  if not self.zoneMaps then
    local maps = {}
    for _, continent in ipairs(self:GetContinentMaps()) do
      maps[#maps + 1] = continent
      for _, zone in ipairs(C_Map.GetMapChildrenInfo(continent, Enum.UIMapType.Zone, true)) do
        maps[#maps + 1] = zone.mapID
      end
    end
    self.zoneMaps = maps
  end
  return self.zoneMaps
end

-- One world position, reused for every look-up below.
local lookupPosition

-- Returns the game's zone map holding a world position (map table ID, yards north and west), and
-- the position on it (0-1); nil outside any zone. The game gives a continent position first; the
-- zone map there gives the zone position.
function Data:GetZoneMapPosition(mapID, north, west)
  lookupPosition = lookupPosition or CreateVector2D(0, 0)
  -- World positions are (north, west), as C_Map.GetWorldPosFromMapPos gives them.
  lookupPosition:SetXY(north, west)
  local uiMapID, position = C_Map.GetMapPosFromWorldPos(mapID, lookupPosition)
  if not uiMapID or not position then
    return nil
  end
  local zone = C_Map.GetMapInfoAtPosition(uiMapID, position:GetXY())
  if zone and zone.mapID ~= uiMapID then
    uiMapID = zone.mapID
    position = select(2, C_Map.GetMapPosFromWorldPos(mapID, lookupPosition, uiMapID))
  end
  return uiMapID, position
end

-- True when MapGen's cave layer has caves at an atlas point (its finest level's 66-yard tile).
function Data:IsCaveAt(atlasX, atlasY)
  local map = GetMapAt(self.maps, atlasX, atlasY)
  if not map then
    return false
  end
  local layer, level = map.layers.underground, map.levels[0]
  local tileYards = layer.size * level.ypp
  local key = floor((atlasX - map.atlas.east) / tileYards) .. "_"
    .. floor((atlasY - map.atlas.south) / tileYards)
  return layer.tiles[0][key] == true
end

-- Returns where each zone run starts, as a 0-based cell index.
local function GetRunStarts(map)
  local starts = runStarts[map]
  if not starts then
    starts = {}
    local rle, cell = map.zones.rle, 0
    for i = 1, #rle, 2 do
      starts[#starts + 1] = cell
      cell = cell + rle[i + 1]
    end
    runStarts[map] = starts
  end
  return starts
end

-- Returns the AreaTable ID at an atlas point and the map it is on, or nil.
function Data:GetAreaAt(atlasX, atlasY)
  local map = GetMapAt(self.maps, atlasX, atlasY)
  if not map then
    return nil
  end
  local zones = map.zones
  -- Atlas yards less the map's shift are (H - worldY) and (H - worldX), the guide's chunk inputs.
  local col = floor((atlasX - map.atlas.east) / zones.chunk_yd) - zones.origin_chunk[1]
  local row = floor((atlasY - map.atlas.south) / zones.chunk_yd) - zones.origin_chunk[2]
  if col < 0 or row < 0 or col >= zones.size[1] or row >= zones.size[2] then
    return nil
  end
  local cell = row * zones.size[1] + col
  local starts = GetRunStarts(map)
  -- The last run starting at or before the cell holds it.
  local low, high = 1, #starts
  while low < high do
    local middle = floor((low + high + 1) / 2)
    if starts[middle] <= cell then
      low = middle
    else
      high = middle - 1
    end
  end
  local areaID = zones.rle[low * 2 - 1]
  if areaID == 0 then
    return nil
  end
  return areaID, map
end

-- Adds n cells of one zone-lookup row (columns col..col+n-1) to an area's running totals.
local function AddCells(place, row, col, n)
  place.count = place.count + n
  place.sumCol = place.sumCol + n * col + n * (n - 1) / 2
  place.sumRow = place.sumRow + n * row
  place.minCol = math.min(place.minCol, col)
  place.maxCol = math.max(place.maxCol, col + n - 1)
  place.minRow = math.min(place.minRow, row)
  place.maxRow = math.max(place.maxRow, row)
end

-- Returns the running totals for an area, made on first use.
local function GetPlace(byArea, areaID)
  local place = byArea[areaID]
  if not place then
    place = { count = 0, sumCol = 0, sumRow = 0, minCol = math.huge, maxCol = -math.huge,
      minRow = math.huge, maxRow = -math.huge }
    byArea[areaID] = place
  end
  return place
end

-- Adds every named area of one map to places, each at the middle of the ground it covers. A
-- subzone's ground also counts towards its zone, which owns few cells of its own.
-- shortcut: the middle of an odd-shaped area (37 of 863) lies just outside it; move those to
-- their nearest own cell if search lands beside such places.
local function AddMapPlaces(map, places, nameFormat)
  local zones = map.zones
  local cols, rle, chunk = zones.size[1], zones.rle, zones.chunk_yd
  local byArea = {}
  local cell = 0
  for i = 1, #rle, 2 do
    local areaID, length = rle[i], rle[i + 1]
    local area = areaID ~= 0 and map.areas[areaID]
    if area then
      local own = GetPlace(byArea, areaID)
      local zone = area[3] ~= areaID and map.areas[area[3]] and GetPlace(byArea, area[3])
      -- A run may wrap onto later rows of the lookup grid.
      local at, remaining = cell, length
      while remaining > 0 do
        local row = floor(at / cols)
        local col = at - row * cols
        local n = math.min(remaining, cols - col)
        AddCells(own, row, col, n)
        if zone then
          AddCells(zone, row, col, n)
        end
        at, remaining = at + n, remaining - n
      end
    end
    cell = cell + length
  end

  local originCol, originRow = zones.origin_chunk[1], zones.origin_chunk[2]
  for areaID, totals in pairs(byArea) do
    local area = map.areas[areaID]
    places[#places + 1] = {
      name = Data:GetAreaName(map, areaID, nameFormat),
      searchName = area[1]:lower(),
      isZone = area[3] == areaID,
      -- Chunk (col, row) spans atlas yards [col + origin, +1) * chunk, shifted by the map's atlas.
      x = map.atlas.east + (totals.sumCol / totals.count + originCol + 0.5) * chunk,
      y = map.atlas.south + (totals.sumRow / totals.count + originRow + 0.5) * chunk,
      width = (totals.maxCol - totals.minCol + 1) * chunk,
      height = (totals.maxRow - totals.minRow + 1) * chunk,
    }
  end
end

-- Returns every named place on the map ({ name, searchName, isZone, x, y, width, height }, in
-- atlas yards), built on first use. nameFormat joins a subzone's name to its zone's.
function Data:GetPlaces(nameFormat)
  if not self.places then
    local places = {}
    for _, map in ipairs(self.maps) do
      AddMapPlaces(map, places, nameFormat)
    end
    self.places = places
  end
  return self.places
end

-- Returns an area's display name: "Subzone, Zone" ("Zone, Subzone" with isZoneFirst), or just
-- the zone's name.
function Data:GetAreaName(map, areaID, format, isZoneFirst)
  local area = map.areas[areaID]
  if not area then
    return nil
  end
  local zone = map.areas[area[3]]
  if zone and area[3] ~= areaID then
    if isZoneFirst then
      return format:format(zone[1], area[1])
    end
    return format:format(area[1], zone[1])
  end
  return area[1]
end
