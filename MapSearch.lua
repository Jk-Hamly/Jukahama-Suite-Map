local addonName, ns = ...
local Jukahama = Jukahama

local L = Jukahama.L

-- A search panel floating over the map's top-left corner: type a few letters of a place name, of
-- a townsfolk's name, title or trade (MapPlaces.lua), or of another addon's marker that has a name
-- (Questie's NPCs and objects, RareScanner's rares, GatherMate2's nodes), pick one of the
-- suggestions, and the map goes there.
local Search = {}
ns.Search = Search

-- The most suggestions shown at once.
local MAX_SUGGESTIONS = 8

local panel, searchBox, onSelect, getOrigin
-- The townsfolk and dungeon entrances, listed on the first search; and other addons' markers,
-- listed as a search starts (they change as those addons update) and dropped as it ends.
local pointEntries, markerEntries
local rows = {}
-- The places matching the typed text, best first, and the row picked with the arrow keys.
local matches = {}
local highlighted = 1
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

-- Adds a place matching the typed words, ranked for CompareMatches: by where the first word is
-- in its name, and a townsfolk, dungeon or port by its distance from the origin.
local function AddMatch(place, at)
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

-- Sizes the panel to the search box and the suggestions on show.
local function UpdatePanelHeight(shownRows)
  local Style = Jukahama.Style
  local padding = Style.Map.SEARCH_PADDING
  panel:SetHeight(padding * 2 + Style.Toolbar.SEARCH_HEIGHT + shownRows * Style.List.ROW_HEIGHT)
end

-- Starts the wait after which the suggestions close by themselves (Style:AutoClose), set up with
-- the panel.
local restartAutoClose

-- Shows the best matches under the search box, the highlighted one marked; while any show, they
-- close by themselves once the pointer has been off the panel a while (typing starts it over).
local function ShowSuggestions()
  local shown = math.min(#matches, MAX_SUGGESTIONS)
  if shown > 0 and restartAutoClose then
    restartAutoClose()
  end
  for i, row in ipairs(rows) do
    if i <= shown then
      row.place = matches[i]
      row.label:SetText(matches[i].name)
      row.distance:SetText(GetDistanceText(matches[i]))
      Jukahama.Style:SetRowSelected(row, i == highlighted)
      row:Show()
    else
      row:Hide()
    end
  end
  UpdatePanelHeight(shown)
end

-- Finds the places whose search text holds every typed word, in any order.
local function UpdateMatches(text)
  wipe(matches)
  wipe(words)
  highlighted = 1
  for word in strtrim(text):lower():gmatch("%S+") do
    words[#words + 1] = word
  end
  if #words > 0 then
    UpdateOrigin()
    for _, place in ipairs(ns.Data:GetPlaces(L["%s, %s"])) do
      local at = FindWords(place.searchName)
      if at then
        AddMatch(place, at)
      end
    end
    pointEntries = pointEntries or ns.Places:GetSearchEntries()
    for _, place in ipairs(pointEntries) do
      local at = FindWords(place.searchName)
      if at then
        AddMatch(place, at)
      end
    end
    for _, place in ipairs(GetMarkerEntries()) do
      local at = FindWords(place.searchName)
      if at then
        AddMatch(place, at)
      end
    end
    table.sort(matches, CompareMatches)
  end
  ShowSuggestions()
end

-- Sorts the suggestions on show again by distance as the player moves (the map calls this every
-- Style.Map.SEARCH_RESORT_SECONDS while open), keeping the highlight on the same place.
function Search:Resort()
  if #matches < 2 then
    return
  end
  local x, y = getOrigin()
  local moved = Jukahama.Style.Map.SEARCH_RESORT_YARDS
  if math.abs(x - originX) < moved and math.abs(y - originY) < moved then
    return
  end
  UpdateOrigin()
  local highlightedPlace = matches[highlighted]
  for _, place in ipairs(matches) do
    if place.isPoint then
      Measure(place)
    end
  end
  table.sort(matches, CompareMatches)
  for i = 1, math.min(#matches, MAX_SUGGESTIONS) do
    if matches[i] == highlightedPlace then
      highlighted = i
    end
  end
  ShowSuggestions()
end

-- Closes the suggestions and leaves the box, as the map closes; the typed text stays.
function Search:Close()
  markerEntries = nil
  wipe(matches)
  ShowSuggestions()
  searchBox:ClearFocus()
end

-- Goes to a place and puts its name in the box.
local function SelectPlace(place)
  searchBox:SetText(place.name)
  searchBox:ClearFocus()
  wipe(matches)
  ShowSuggestions()
  onSelect(place)
end

-- Typing updates the suggestions; text set by code (a picked place) leaves them closed, except
-- that clearing the box always closes them.
local function OnSearchTextChanged(box, isUserInput)
  local text = box:GetText()
  if text == "" then
    -- A new search lists other addons' markers afresh.
    markerEntries = nil
  end
  if isUserInput or text == "" then
    UpdateMatches(text)
  end
end

-- Enter goes to the highlighted suggestion.
local function OnSearchEnterPressed()
  local place = matches[highlighted]
  if place then
    SelectPlace(place)
  end
end

-- The up and down arrows move the highlight through the suggestions.
local function OnSearchArrowPressed(_, key)
  local shown = math.min(#matches, MAX_SUGGESTIONS)
  if shown == 0 then
    return
  end
  if key == "UP" then
    highlighted = highlighted > 1 and highlighted - 1 or shown
  elseif key == "DOWN" then
    highlighted = highlighted < shown and highlighted + 1 or 1
  end
  ShowSuggestions()
end

-- A clicked suggestion is picked.
local function OnRowClick(row)
  SelectPlace(row.place)
end

-- Creates the search panel over parent's top-left corner; select(place) runs when a place is
-- picked, with a place from Data:GetPlaces or Places:GetSearchEntries, and origin() returns the
-- atlas point the nearest townsfolk are found from, and true when that is the player (whose
-- distance to each is then shown). Returns the panel.
function Search:Create(parent, select, origin)
  local Style = Jukahama.Style
  local metrics = Style.Map
  local padding = metrics.SEARCH_PADDING
  onSelect, getOrigin = select, origin

  panel = CreateFrame("Frame", nil, parent, Style.Templates.FLOATING_PANEL)
  panel:SetPoint("TOPLEFT", metrics.EDGE_OFFSET, -metrics.EDGE_OFFSET)
  panel:SetWidth(metrics.SEARCH_WIDTH)
  panel:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.CONTROLS)
  -- Clicks on the panel must not start a pan of the map below.
  panel:EnableMouse(true)
  restartAutoClose = Style:AutoClose(panel, nil, function()
    return #matches > 0
  end, function()
    Search:Close()
  end)

  searchBox = Style:CreateSearchBox(panel)
  searchBox:SetPoint("TOPLEFT", padding + Style.Toolbar.SEARCH_INSET, -padding)
  searchBox:SetPoint("TOPRIGHT", -padding, -padding)
  searchBox.Instructions:SetText(L["Search for a place"])
  searchBox:HookScript("OnTextChanged", OnSearchTextChanged)
  searchBox:HookScript("OnEnterPressed", OnSearchEnterPressed)
  searchBox:HookScript("OnArrowPressed", OnSearchArrowPressed)

  local rowHeight = Style.List.ROW_HEIGHT
  for i = 1, MAX_SUGGESTIONS do
    local row = CreateFrame("Button", nil, panel)
    row:SetHeight(rowHeight)
    row:SetPoint("TOPLEFT", padding, -(padding + Style.Toolbar.SEARCH_HEIGHT
      + (i - 1) * rowHeight))
    row:SetPoint("RIGHT", -padding, 0)
    -- The distance on the right, whole; the name fills what is left and is cut short.
    local distance = Style:CreateText(row, "SMALL")
    distance:SetPoint("RIGHT")
    distance:SetJustifyH("RIGHT")
    row.distance = distance
    local label = Style:CreateText(row, "BODY")
    label:SetPoint("LEFT", Style.Toolbar.SEARCH_INSET, 0)
    label:SetPoint("RIGHT", distance, "LEFT", -Style.Layout.SPACING, 0)
    label:SetWordWrap(false)
    row.label = label
    Style:SetUpRowHighlight(row)
    row:SetScript("OnClick", OnRowClick)
    row:Hide()
    rows[i] = row
  end
  UpdatePanelHeight(0)
  return panel
end
