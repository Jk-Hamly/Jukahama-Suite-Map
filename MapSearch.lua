local addonName, ns = ...
local Jukahama = Jukahama

local L = Jukahama.L

-- A search panel floating over the map's top-left corner: type a few letters of a place name, of
-- a townsfolk's name, title or trade (MapPlaces.lua), or of another addon's marker that has a name
-- (Questie's NPCs and objects, RareScanner's rares, GatherMate2's nodes), pick one of the
-- suggestions, and the map goes there. The panel is the core's Style:CreateSuggestionSearch.
local Search = {}
ns.Search = Search

local panel, getOrigin
-- The townsfolk and dungeon entrances, listed on the first search; and other addons' markers,
-- listed as a search starts (they change as those addons update) and dropped as it ends.
local pointEntries, markerEntries
-- The typed words, reused for every search.
local words = {}
-- Where the distances of the matches were last measured from, whether that is the player (else
-- the map's middle, which no distance is shown from), and the continent there.
local originX, originY, isOriginPlayer, originMap

-- Orders matches: zones and subzones first (names starting with the text first, zones before
-- subzones, then A-Z), then townsfolk, dungeons and ports, nearest the player first.
local function CompareMatches(a, b)
  if a.isPoint ~= b.isPoint then
    return not a.isPoint
  end
  if a.isPoint then
    -- The other continent's places last: the two lie side by side on this map, so a distance
    -- across them means nothing.
    if a.isElsewhere ~= b.isElsewhere then
      return not a.isElsewhere
    end
    return a.distance < b.distance
  end
  if a.matchRank ~= b.matchRank then
    return a.matchRank < b.matchRank
  end
  if a.isZone ~= b.isZone then
    return a.isZone
  end
  return a.name < b.name
end

-- Returns where in a place's search text the first typed word is, or nil unless every typed
-- word is in it.
local function FindWords(searchName)
  local at
  for i = 1, #words do
    local found = searchName:find(words[i], 1, true)
    if not found then
      return nil
    end
    at = at or found
  end
  return at
end

-- Measures a townsfolk, dungeon or port's distance from the origin (squared yards), noting
-- whether it is on another continent than the origin.
local function Measure(place)
  if place.map == nil then
    place.map = ns.Data:GetMapAtPoint(place.x, place.y) or false
  end
  local dx, dy = place.x - originX, place.y - originY
  place.distance = dx * dx + dy * dy
  place.isElsewhere = place.map ~= originMap
end

-- Adds a place matching the typed words to matches, ranked for CompareMatches: by where the
-- first word is in its name, and a townsfolk, dungeon or port by its distance from the origin.
local function AddMatch(matches, place, at)
  place.matchRank = at == 1 and 0 or 1
  if place.isPoint then
    Measure(place)
  end
  matches[#matches + 1] = place
end

-- Returns other addons' named markers as search entries (their name with their addon's, nearest
-- first like townsfolk), listing them the first time a search asks.
local function GetMarkerEntries()
  if markerEntries then
    return markerEntries
  end
  markerEntries = {}
  local yards = Jukahama.Style.Map.SEARCH_POINT_YARDS
  local function Add(name, addon, x, y, words)
    local shown = L["%s (%s)"]:format(name, addon)
    markerEntries[#markerEntries + 1] = { name = shown,
      searchName = (words and shown .. " " .. words or shown):lower(), x = x, y = y,
      width = yards, height = yards, isPoint = true }
  end
  ns.Pins:AddSearchMarkers(Add)
  ns.RareScanner:AddSearchMarkers(Add)
  ns.Gather:AddSearchMarkers(Add)
  return markerEntries
end

-- Notes where distances are measured from (the player, or the map's middle).
local function UpdateOrigin()
  originX, originY, isOriginPlayer = getOrigin()
  originMap = ns.Data:GetMapAtPoint(originX, originY) or false
end

-- Returns the text beside a suggestion: a townsfolk, dungeon or port's distance from the player,
-- or the continent it is on when that is another; nothing for zones, or away from the player.
local function GetDistanceText(place)
  if not place.isPoint or not isOriginPlayer then
    return ""
  end
  if place.isElsewhere then
    local map = place.map
    if not map then
      return ""
    end
    local name = GetRealZoneText(map.id)
    return name ~= "" and name or map.name
  end
  return L["%d yd"]:format(math.floor(math.sqrt(place.distance) + 0.5))
end

-- Fills matches with the places whose search text holds every typed word, in any order.
local function FindMatches(text, matches)
  wipe(words)
  if text == "" then
    -- A new search lists other addons' markers afresh.
    markerEntries = nil
  end
  for word in strtrim(text):lower():gmatch("%S+") do
    words[#words + 1] = word
  end
  if #words > 0 then
    UpdateOrigin()
    for _, place in ipairs(ns.Data:GetPlaces(L["%s, %s"])) do
      local at = FindWords(place.searchName)
      if at then
        AddMatch(matches, place, at)
      end
    end
    pointEntries = pointEntries or ns.Places:GetSearchEntries()
    for _, place in ipairs(pointEntries) do
      local at = FindWords(place.searchName)
      if at then
        AddMatch(matches, place, at)
      end
    end
    for _, place in ipairs(GetMarkerEntries()) do
      local at = FindWords(place.searchName)
      if at then
        AddMatch(matches, place, at)
      end
    end
    table.sort(matches, CompareMatches)
  end
end

-- Returns a suggestion's text: the place's name, and its distance (or continent) on the right.
local function DescribePlace(place)
  return place.name, GetDistanceText(place)
end

-- Sorts the suggestions on show again by distance as the player moves (the map calls this every
-- Style.Map.SEARCH_RESORT_SECONDS while open), keeping the highlight on the same place.
function Search:Resort()
  local matches = panel.matches
  if #matches < 2 then
    return
  end
  local x, y = getOrigin()
  local moved = Jukahama.Style.Map.SEARCH_RESORT_YARDS
  if math.abs(x - originX) < moved and math.abs(y - originY) < moved then
    return
  end
  UpdateOrigin()
  local highlightedPlace = panel:GetHighlighted()
  for _, place in ipairs(matches) do
    if place.isPoint then
      Measure(place)
    end
  end
  table.sort(matches, CompareMatches)
  panel:ShowMatches(highlightedPlace)
end

-- Closes the suggestions and leaves the box, as the map closes; the typed text stays.
function Search:Close()
  markerEntries = nil
  panel:Close()
end

-- Creates the search panel over parent's top-left corner; select(place) runs when a place is
-- picked, with a place from Data:GetPlaces or Places:GetSearchEntries, and origin() returns the
-- atlas point the nearest townsfolk are found from, and true when that is the player (whose
-- distance to each is then shown). Returns the panel.
function Search:Create(parent, select, origin)
  local Style = Jukahama.Style
  local metrics = Style.Map
  getOrigin = origin
  panel = Style:CreateSuggestionSearch(parent, metrics.SEARCH_PADDING,
    L["Search for a location, NPC, or objective"], FindMatches, DescribePlace, select)
  panel:SetPoint("TOPLEFT", metrics.EDGE_OFFSET, -metrics.EDGE_OFFSET)
  panel:SetWidth(metrics.SEARCH_WIDTH)
  panel:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.CONTROLS)
  return panel
end
