local addonName, ns = ...
local Jukahama = Jukahama

local L = Jukahama.L

local GetCursorPosition = GetCursorPosition
local abs, max, min = math.abs, math.max, math.min

-- The map window's view inside dungeons and raids, where the one world map has no place for the
-- player (the game gives no world position there). It shows the instance's floor maps from the
-- map data (MapGenData.dungeons, map-asset-instructions.md section 6b), every floor stacked, the
-- picked one on top and the others dimmed beneath it, on parchment. It zooms with the wheel and
-- pans with a drag, as the world map does. Its entrances and bosses are marked (the map data's
-- places), each on its floor, dimmed with it. With no position there is no player arrow and no
-- automatic floor: a stack of floor buttons picks it, and each dungeon's last pick is kept for
-- the session.
local Instance = {}
ns.Instance = Instance

-- Level 0 is drawn while the screen shows less than twice its yards per pixel (as the world map
-- picks its levels in MapTiles.lua), else level 1, the coarsest a dungeon has.
local LEVEL_SWITCH_FACTOR = 2
-- The floor on show is drawn on the top draw sublevel; the others each on their own beneath it,
-- lowest first, from the bottom sublevel up.
local TOP_SUBLEVEL = 7
local BOTTOM_SUBLEVEL = -8

local view, floorPanel, markerLayer
-- The shown dungeon's entrance and boss markers, reused across dungeons, and how many are in use.
local markers = {}
local markerCount = 0
-- The floor picker's buttons, one per floor of the dungeon with the most, reused.
local floorButtons = {}
-- One canvas per level: a frame holding that level's pieces of every floor at their size in the
-- level's pixels, scaled and moved as one for the camera. Each keeps the dungeon it is built for,
-- its pieces (reused across dungeons, each with its floor), and how many are built so far: a
-- canvas is filled over several frames, within the map's frame budget.
local canvases = {}
-- The shown dungeon's pieces per level, as two lists in step: each piece's floor and its key.
local pieceFloors, pieceKeys = { [0] = {}, [1] = {} }, { [0] = {}, [1] = {} }
-- The dungeon on show (its MapGenData.dungeons entry), its floor on top, and the floor last on
-- top in each dungeon this session (Map table ID -> floor).
local shownDungeon, shownFloor
local chosenFloors = {}
-- The shown dungeon's extent over all its floors at level 1, in yards: left, top, right, bottom.
local extent = {}
-- The camera: the point at the view's centre (yards) and the yards per view unit (the zoom), the
-- zoom it glides to, and how far out it may go (the whole dungeon fits).
local camX, camY, yardsPerPixel, targetYardsPerPixel, maxYardsPerPixel
-- While zooming: the point held under the cursor and the cursor's offset from the centre.
local zoomX, zoomY, zoomOffsetX, zoomOffsetY
-- While dragging: the cursor's last screen position.
local isDragging, dragX, dragY = false, 0, 0
-- True while the level the zoom wants is still being built (Place goes on each update).
local isBuilding = false
-- Whether the view shows a dungeon opened from its entrance on the world map rather than the
-- player's own.
local isBrowsing = false
-- Called on a right-click in the view: back to the world map.
local onExit
-- Colours the floor buttons (defined further down, after ShowFloor, which their clicks call).
local ColorFloorButtons

-- Returns the map data's floor maps of an instance (its Map table ID), or nil.
local function GetDungeon(instanceMapID)
  return instanceMapID and MapGenData.dungeons and MapGenData.dungeons[instanceMapID]
end

-- Returns a piece key's ("x_y") tile column and row.
local function ParseKey(key)
  local x, y = key:match("(%d+)_(%d+)")
  return tonumber(x), tonumber(y)
end

-- Returns the floor with the most pieces at level 1 (the instance's main floor).
local function GetLargestFloor(dungeon)
  local best, bestCount = 1, -1
  for index, floor in ipairs(dungeon.floors) do
    local count = 0
    for _ in pairs(floor.tiles[1] or {}) do
      count = count + 1
    end
    if count > bestCount then
      best, bestCount = index, count
    end
  end
  return best
end

-- Works out the dungeon's extent over all its floors from their level 1 pieces, so the stacked
-- floors share one origin.
local function MeasureExtent(dungeon)
  local x0, y0, x1, y1
  for _, floor in ipairs(dungeon.floors) do
    for key in pairs(floor.tiles[1] or {}) do
      local x, y = ParseKey(key)
      x0, y0 = min(x0 or x, x), min(y0 or y, y)
      x1, y1 = max(x1 or x, x), max(y1 or y, y)
    end
  end
  local yards = dungeon.size * dungeon.levels[1].ypp
  extent[1], extent[2] = (x0 or 0) * yards, (y0 or 0) * yards
  extent[3], extent[4] = ((x1 or 0) + 1) * yards, ((y1 or 0) + 1) * yards
end

-- Lists the dungeon's pieces of every floor at both levels, lowest floor first.
local function ListPieces(dungeon)
  for level = 0, 1 do
    local floors, keys = pieceFloors[level], pieceKeys[level]
    local count = 0
    for floorIndex, floor in ipairs(dungeon.floors) do
      for key in pairs(floor.tiles[level] or {}) do
        count = count + 1
        floors[count], keys[count] = floorIndex, key
      end
    end
    for i = #keys, count + 1, -1 do
      floors[i], keys[i] = nil, nil
    end
  end
end

-- Gives a piece its place in the stack: the floor on show on top in full colour, the others
-- beneath it, lowest first, dimmed.
local function StackPiece(piece)
  if piece.floor == shownFloor then
    piece:SetDrawLayer("ARTWORK", TOP_SUBLEVEL)
    piece:SetVertexColor(1, 1, 1)
  else
    local dim = Jukahama.Style.Map.INSTANCE_FLOOR_DIM
    piece:SetDrawLayer("ARTWORK", min(BOTTOM_SUBLEVEL + piece.floor - 1, TOP_SUBLEVEL - 1))
    piece:SetVertexColor(dim, dim, dim)
  end
end

-- Builds a level's canvas for the shown dungeon on until the deadline (a debugprofilestop time),
-- going on where it stopped. Returns true once every piece is in place.
local function BuildCanvas(level, deadline)
  local canvas = canvases[level]
  if canvas.dungeon ~= shownDungeon then
    canvas.dungeon, canvas.count = shownDungeon, 0
    for _, piece in ipairs(canvas.pieces) do
      piece:Hide()
    end
  end
  local floors, keys = pieceFloors[level], pieceKeys[level]
  local size = shownDungeon.size
  local ypp = shownDungeon.levels[level].ypp
  local originX, originY = extent[1] / ypp, extent[2] / ypp
  while canvas.count < #keys and debugprofilestop() < deadline do
    local index = canvas.count + 1
    local x, y = ParseKey(keys[index])
    local piece = canvas.pieces[index]
    if not piece then
      piece = canvas:CreateTexture(nil, "ARTWORK")
      canvas.pieces[index] = piece
    end
    piece.floor = floors[index]
    piece:SetTexture(MapGenData.root .. shownDungeon.texture:format(piece.floor, level, x, y),
      nil, nil, "TRILINEAR")
    piece:SetSize(size, size)
    piece:ClearAllPoints()
    piece:SetPoint("TOPLEFT", x * size - originX, -(y * size - originY))
    StackPiece(piece)
    piece:Show()
    canvas.count = index
  end
  return canvas.count >= #keys
end

-- Places the floors for the camera, kept over the dungeon: the level that suits the zoom, its
-- canvas scaled and moved as one, the other level's hidden. Level 1, the one the view opens on,
-- is built whole; level 0 is built within the frame budget, a part each update, while level 1
-- shows. Returns true while level 0 is still being built for the zoom.
local function Place()
  if not shownDungeon or yardsPerPixel == math.huge then
    return false
  end
  camX = max(extent[1], min(extent[3], camX))
  camY = max(extent[2], min(extent[4], camY))
  local level = yardsPerPixel < shownDungeon.levels[0].ypp * LEVEL_SWITCH_FACTOR and 0 or 1
  local isPending = false
  if level == 0 then
    local deadline = debugprofilestop() + Jukahama.Style.Map.FRAME_BUDGET_MS
    if not BuildCanvas(0, deadline) then
      level, isPending = 1, true
    end
  end
  BuildCanvas(1, math.huge)
  local canvas = canvases[level]
  canvases[1 - level]:Hide()
  local ypp = shownDungeon.levels[level].ypp
  canvas:SetScale(ypp / yardsPerPixel)
  -- Offsets are in the canvas's own scaled units: its level's pixels.
  canvas:ClearAllPoints()
  canvas:SetPoint("TOPLEFT", view, "CENTER", (extent[1] - camX) / ypp, -(extent[2] - camY) / ypp)
  canvas:Show()
  -- The markers keep their size at every zoom.
  for i = 1, markerCount do
    local marker = markers[i]
    marker:SetPoint("CENTER", view, "CENTER", (marker.x - camX) / yardsPerPixel,
      -(marker.y - camY) / yardsPerPixel)
  end
  return isPending
end

-- Returns how far in the zoom may go: past level 0's own detail, so small dungeons zoom too.
local function GetMinYardsPerPixel()
  return shownDungeon.levels[0].ypp * Jukahama.Style.Map.INSTANCE_ZOOM_IN_FACTOR
end

-- Lets the zoom go out until the whole dungeon fits the view, keeps the zoom within that and the
-- finest level, and places the floors for the new size.
local function OnViewSizeChanged()
  local width, height = view:GetSize()
  if not shownDungeon or width <= 0 or height <= 0 then
    return
  end
  maxYardsPerPixel = max((extent[3] - extent[1]) / width, (extent[4] - extent[2]) / height)
  local minYardsPerPixel = GetMinYardsPerPixel()
  yardsPerPixel = max(minYardsPerPixel, min(maxYardsPerPixel, yardsPerPixel))
  targetYardsPerPixel = max(minYardsPerPixel, min(maxYardsPerPixel, targetYardsPerPixel))
  isBuilding = Place()
end

-- Shows the dungeon's name, its floor and the way out over the map's bottom-left corner, where
-- the world map shows the zone and coordinates.
local function ShowCaption()
  local line = L["Right-click: world map"]
  if #shownDungeon.floors > 1 then
    line = L["Floor %d of %d   %s"]:format(shownFloor, #shownDungeon.floors, line)
  end
  ns.Coordinates:ShowText(shownDungeon.name, line)
end

-- Returns the floor of a dungeon a height (yards) is on: the one whose range holds it, else the
-- nearest.
local function GetFloorAt(dungeon, height)
  local best, bestGap = 1, math.huge
  for index, floor in ipairs(dungeon.floors) do
    local gap = max(floor.z_min - height, height - floor.z_max, 0)
    if gap < bestGap then
      best, bestGap = index, gap
    end
  end
  return best
end

-- Shows a marker's name, and its floor where the dungeon has several, in a tooltip.
local function OnMarkerEnter(marker)
  GameTooltip:SetOwner(marker, "ANCHOR_RIGHT")
  GameTooltip:SetText(marker.label)
  if #shownDungeon.floors > 1 then
    GameTooltip:AddLine(L["%dF"]:format(marker.floor), 1, 1, 1)
  end
  GameTooltip:Show()
end

-- Hides the marker's tooltip.
local function OnMarkerLeave()
  GameTooltip:Hide()
end

-- Returns the next free marker, made on first use: an icon that shows a tooltip and lets clicks
-- and drags through to the view.
local function GetMarker()
  markerCount = markerCount + 1
  local marker = markers[markerCount]
  if not marker then
    marker = CreateFrame("Frame", nil, markerLayer)
    marker.icon = marker:CreateTexture(nil, "ARTWORK")
    marker.icon:SetAllPoints()
    marker:SetMouseMotionEnabled(true)
    marker:SetMouseClickEnabled(false)
    marker:SetScript("OnEnter", OnMarkerEnter)
    marker:SetScript("OnLeave", OnMarkerLeave)
    markers[markerCount] = marker
  end
  return marker
end

-- Adds a marker at a point inside the dungeon (yards north, west and height), with its icon and
-- tooltip text.
local function AddMarker(north, west, height, atlas, label)
  local marker = GetMarker()
  local size = ns.module.db.iconSizes.places
  marker:SetSize(size, size)
  marker.icon:SetAtlas(atlas)
  marker.label = label
  -- The floor maps' yards: east and south of the map data's grid corner.
  marker.x, marker.y = shownDungeon.H - west, shownDungeon.H - north
  marker.floor = GetFloorAt(shownDungeon, height)
  marker:Show()
end

-- Marks the shown dungeon's entrances and bosses (the map data's places), in its own order.
local function ListMarkers()
  markerCount = 0
  local places = MapGenData.places
  local atlases = Jukahama.Style.Map
  local id = shownDungeon.id
  for _, row in ipairs(places and places.entrances or {}) do
    if row[1] == id then
      AddMarker(row[2], row[3], row[4], atlases.INSTANCE_ENTRANCE_ATLAS, L["Entrance"])
    end
  end
  for _, row in ipairs(places and places.bosses or {}) do
    if row[1] == id then
      AddMarker(row[4], row[5], row[6], atlases.INSTANCE_BOSS_ATLAS,
        L["%d. %s"]:format(row[2], row[3]))
    end
  end
  for i = markerCount + 1, #markers do
    markers[i]:Hide()
  end
end

-- Dims the markers off the floor on show, as their floors are, and keeps those on it on top.
local function StackMarkers()
  local dim = Jukahama.Style.Map.INSTANCE_FLOOR_DIM
  local base = markerLayer:GetFrameLevel() + 1
  for i = 1, markerCount do
    local marker = markers[i]
    local isOnFloor = marker.floor == shownFloor
    local shade = isOnFloor and 1 or dim
    marker.icon:SetVertexColor(shade, shade, shade)
    marker:SetFrameLevel(isOnFloor and base + 1 or base)
  end
end

-- Puts a floor of the shown dungeon on top. The camera stays where it is.
local function ShowFloor(floorIndex)
  shownFloor = floorIndex
  chosenFloors[shownDungeon.id] = floorIndex
  for _, canvas in pairs(canvases) do
    if canvas.dungeon == shownDungeon then
      for i = 1, canvas.count do
        StackPiece(canvas.pieces[i])
      end
    end
  end
  StackMarkers()
  ColorFloorButtons()
  ShowCaption()
end

-- Colours the floor buttons: the floor on show in its own colour, the others alike.
function ColorFloorButtons()
  local colors = Jukahama.Style.Map.INSTANCE_FLOOR_BUTTON
  for index, button in ipairs(floorButtons) do
    button.rect:SetColorTexture(unpack(index == shownFloor and colors.SELECTED_COLOR
      or colors.COLOR))
  end
end

-- Sizes a floor button's rectangle, grown while the pointer is on it; its glow matches it.
local function SizeFloorRect(button, isGrown)
  local metrics = Jukahama.Style.Map.INSTANCE_FLOOR_BUTTON
  local grow = isGrown and metrics.GROW or 1
  button.rect:SetSize(metrics.WIDTH * grow, metrics.HEIGHT * grow)
end

-- Grows the rectangle under the pointer.
local function OnFloorButtonEnter(button)
  SizeFloorRect(button, true)
end

-- Gives a rectangle its own size back as the pointer leaves.
local function OnFloorButtonLeave(button)
  SizeFloorRect(button, false)
end

-- Puts the clicked button's floor on top.
local function OnFloorButtonClick(button)
  if button.floor ~= shownFloor then
    C_Sound.PlaySound(Jukahama.Style.ClickSounds.ON)
    ShowFloor(button.floor)
  end
end

-- Creates one floor button: a rectangle centred in a slot with room for it to grow, its glow,
-- and the floor's name (1F, 2F...) to its right. The whole row is the button.
local function CreateFloorButton()
  local Style = Jukahama.Style
  local metrics = Style.Map.INSTANCE_FLOOR_BUTTON
  local button = CreateFrame("Button", nil, floorPanel)
  button:SetSize(metrics.WIDTH * metrics.GROW + Style.Layout.SPACING + metrics.LABEL_WIDTH,
    metrics.HEIGHT * metrics.GROW)
  local rect = button:CreateTexture(nil, "ARTWORK")
  rect:SetPoint("CENTER", button, "LEFT", metrics.WIDTH * metrics.GROW / 2, 0)
  button.rect = rect
  local glow = button:CreateTexture(nil, "HIGHLIGHT")
  glow:SetColorTexture(unpack(metrics.HOVER_COLOR))
  glow:SetBlendMode("ADD")
  glow:SetAllPoints(rect)
  local label = Style:CreateText(button, "SMALL")
  label:SetPoint("LEFT", metrics.WIDTH * metrics.GROW + Style.Layout.SPACING, 0)
  button.label = label
  SizeFloorRect(button, false)
  button:SetScript("OnEnter", OnFloorButtonEnter)
  button:SetScript("OnLeave", OnFloorButtonLeave)
  button:SetScript("OnClick", OnFloorButtonClick)
  return button
end

-- Stacks a button per floor of the shown dungeon, the top floor highest, and sizes the panel
-- round them.
local function LayOutFloorButtons()
  local Style = Jukahama.Style
  local metrics = Style.Map.INSTANCE_FLOOR_BUTTON
  local padding = Style.Map.SEARCH_PADDING
  local count = #shownDungeon.floors
  for index = 1, max(count, #floorButtons) do
    local button = floorButtons[index]
    if index <= count then
      if not button then
        button = CreateFloorButton()
        floorButtons[index] = button
      end
      button.floor = index
      button.label:SetText(L["%dF"]:format(index))
      button:ClearAllPoints()
      button:SetPoint("TOPLEFT", padding,
        -(padding + (count - index) * (button:GetHeight() + metrics.GAP)))
      button:Show()
    else
      button:Hide()
    end
  end
  local first = floorButtons[1]
  floorPanel:SetSize(padding * 2 + first:GetWidth(),
    padding * 2 + count * first:GetHeight() + (count - 1) * metrics.GAP)
  ColorFloorButtons()
end

-- Shows a dungeon whole, fitted to the view, with the floor last on top there this session, else
-- its main floor, on top. The same dungeon again keeps its camera.
local function ShowDungeon(dungeon)
  if dungeon ~= shownDungeon then
    shownDungeon = dungeon
    shownFloor = chosenFloors[dungeon.id] or GetLargestFloor(dungeon)
    MeasureExtent(dungeon)
    ListPieces(dungeon)
    camX, camY = (extent[1] + extent[3]) / 2, (extent[2] + extent[4]) / 2
    yardsPerPixel, targetYardsPerPixel = math.huge, math.huge
    isDragging = false
    LayOutFloorButtons()
    ListMarkers()
    StackMarkers()
    OnViewSizeChanged()
  end
  floorPanel:SetShown(#dungeon.floors > 1)
  ShowCaption()
end

-- Returns the cursor's offset from the view's centre, in view units.
local function GetCursorOffset()
  local x, y = GetCursorPosition()
  local scale = view:GetEffectiveScale()
  local width, height = view:GetSize()
  return x / scale - view:GetLeft() - width / 2, view:GetTop() - y / scale - height / 2
end

-- Starts a zoom step towards or away from the point under the cursor.
local function OnViewWheel(_, delta)
  if not shownDungeon or not maxYardsPerPixel then
    return
  end
  local factor = delta > 0 and 1 / ns.ZOOM_STEP or ns.ZOOM_STEP
  targetYardsPerPixel = max(GetMinYardsPerPixel(),
    min(maxYardsPerPixel, targetYardsPerPixel * factor))
  zoomOffsetX, zoomOffsetY = GetCursorOffset()
  zoomX = camX + zoomOffsetX * yardsPerPixel
  zoomY = camY + zoomOffsetY * yardsPerPixel
end

-- Starts a pan; a drag ends any zoom glide where it is.
local function OnViewMouseDown(_, mouseButton)
  if mouseButton == "LeftButton" then
    isDragging = true
    dragX, dragY = GetCursorPosition()
    targetYardsPerPixel = yardsPerPixel
  end
end

-- Ends a pan; a right-click goes back out to the world map.
local function OnViewMouseUp(_, mouseButton)
  if mouseButton == "LeftButton" then
    isDragging = false
  elseif mouseButton == "RightButton" and onExit then
    onExit()
  end
end

-- Pans with a drag, glides the zoom, and goes on building a level; called from the map's update
-- while the view shows.
function Instance:Update(elapsed)
  if not shownDungeon then
    return
  end
  if isDragging then
    local x, y = GetCursorPosition()
    if x == dragX and y == dragY and not isBuilding then
      return
    end
    local scale = view:GetEffectiveScale()
    -- Screen y grows up; the map's y grows south.
    camX = camX - (x - dragX) / scale * yardsPerPixel
    camY = camY + (y - dragY) / scale * yardsPerPixel
    dragX, dragY = x, y
  elseif yardsPerPixel ~= targetYardsPerPixel then
    local step = min(1, elapsed * ns.ZOOM_SPEED)
    yardsPerPixel = yardsPerPixel * (targetYardsPerPixel / yardsPerPixel) ^ step
    if abs(yardsPerPixel / targetYardsPerPixel - 1) < ns.ZOOM_SNAP then
      yardsPerPixel = targetYardsPerPixel
    end
    camX = zoomX - zoomOffsetX * yardsPerPixel
    camY = zoomY - zoomOffsetY * yardsPerPixel
  elseif not isBuilding then
    return
  end
  isBuilding = Place()
end

-- True while the player is in an instance (dungeon, raid) off the world map that the map data has
-- floor maps for: the map shows its instance view there.
function Instance:IsAvailable()
  return IsInInstance() and ns.Data:GetUnitPosition("player") == nil
    and GetDungeon(select(8, GetInstanceInfo())) ~= nil
end

-- Shows the view for the player's instance, or keeps a dungeon opened from the world map.
function Instance:Show()
  if not isBrowsing then
    local dungeon = GetDungeon(select(8, GetInstanceInfo()))
    if not dungeon then
      Jukahama:Debug("Map: no floor map for this instance")
      return
    end
    ShowDungeon(dungeon)
  end
  view:Show()
end

-- Hides the view (back on the world map), dropping a pan in progress.
function Instance:Hide()
  view:Hide()
  floorPanel:Hide()
  isBrowsing = false
  isDragging = false
end

-- Drops a pan in progress (the window closed mid-drag).
function Instance:StopDrag()
  isDragging = false
end

-- True when the map data has floor maps for an instance (its Map table ID).
function Instance:HasMap(instanceMapID)
  return GetDungeon(instanceMapID) ~= nil
end

-- Shows a dungeon's map opened from the world map (its entrance), wherever the player is.
function Instance:Browse(instanceMapID)
  isBrowsing = true
  ShowDungeon(GetDungeon(instanceMapID))
  view:Show()
end

-- True while the view shows a dungeon opened from the world map, not the player's own instance.
function Instance:IsBrowsing()
  return isBrowsing
end

-- Sizes the entrance and boss markers (the map's place icon size setting).
function Instance:SetMarkerSize(size)
  for i = 1, markerCount do
    markers[i]:SetSize(size, size)
  end
end

-- True while the view is on show.
function Instance:IsShown()
  return view ~= nil and view:IsShown()
end

-- Creates the view over parent (the map), hidden: parchment edge to edge and the floors'
-- canvases, above the world map's layers and below its controls; and the floor buttons in a panel
-- where the world map has its search box, so the map looks the same in and out of instances.
function Instance:Create(parent)
  local Style = Jukahama.Style
  local metrics = Style.Map
  view = CreateFrame("Frame", nil, parent)
  view:SetAllPoints()
  view:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.INSTANCE)
  -- Clicks and the wheel on the view must not reach the world map below.
  view:EnableMouse(true)
  view:EnableMouseWheel(true)
  view:Hide()
  local parchment = view:CreateTexture(nil, "BACKGROUND")
  parchment:SetAllPoints()
  parchment:SetColorTexture(unpack(metrics.INSTANCE_PARCHMENT))
  for level = 0, 1 do
    local canvas = CreateFrame("Frame", nil, view)
    canvas:SetSize(1, 1)
    canvas.pieces, canvas.count = {}, 0
    canvas:Hide()
    canvases[level] = canvas
  end
  -- Above every floor.
  markerLayer = CreateFrame("Frame", nil, view)
  markerLayer:SetAllPoints()
  markerLayer:SetFrameLevel(view:GetFrameLevel() + 2)
  view:SetScript("OnSizeChanged", OnViewSizeChanged)
  view:SetScript("OnMouseWheel", OnViewWheel)
  view:SetScript("OnMouseDown", OnViewMouseDown)
  view:SetScript("OnMouseUp", OnViewMouseUp)

  floorPanel = CreateFrame("Frame", nil, parent, Style.Templates.FLOATING_PANEL)
  floorPanel:SetPoint("TOPLEFT", metrics.EDGE_OFFSET, -metrics.EDGE_OFFSET)
  floorPanel:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.CONTROLS)
  -- Clicks on the panel must not start a pan of the map below.
  floorPanel:EnableMouse(true)
  floorPanel:Hide()
end

-- Sets what a right-click on the view does (the map window's way back to the world map).
function Instance:SetOnExit(callback)
  onExit = callback
end
