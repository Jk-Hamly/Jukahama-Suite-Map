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
-- places), each on its floor, dimmed with it. The player's marker shows where
-- MapInstancePosition.lua finds them in their own instance. There is no automatic floor: a stack
-- of floor buttons picks it, and each dungeon's last pick is kept for the session. An instance
-- made of wings the game enters apart (the map data's places.wings: Scarlet Monastery) shows
-- one wing at a time, or all of them: a wing picker above the floor
-- buttons chooses, the wing's own piece of the floor maps, its floors and markers only. The game
-- does not say which wing the player is in, so the view opens on the last pick this session,
-- else the whole instance.
local Instance = {}
ns.Instance = Instance

-- Level 0 is drawn while the screen shows less than twice its yards per pixel (as the world map
-- picks its levels in MapTiles.lua), else level 1, the coarsest a dungeon has.
local LEVEL_SWITCH_FACTOR = 2
-- The floor on show is drawn on the top draw sublevel; the others each on their own beneath it,
-- lowest first, from the bottom sublevel up.
local TOP_SUBLEVEL = 7
local BOTTOM_SUBLEVEL = -8

-- The module whose journal a boss marker opens on its boss (a soft link: without it, a boss
-- marker only shows its name).
local JOURNAL_MODULE = "WarbandJournal"
-- The player's marker glides to each new fit rather than jumping: the share of the way it goes
-- per second (exponential), and how far away (yards) a fit is a jump made at once (the first
-- one, a port).
local PLAYER_GLIDE_SPEED = 6
local PLAYER_SNAP_YARDS = 60

local view, floorPanel, wingPanel, markerLayer, parchment
-- The player's marker (a group member's, in their class's colour), where MapInstancePosition.lua
-- puts them in their own instance.
local playerMarker
-- Where the player's marker shows (floor map yards, east and south of the grid's corner), gliding
-- to the fit; nil while it is hidden.
local markerX, markerY
-- Where the player's position fit starts in the shown dungeon (north, west, height): its middle.
local seedNorth, seedWest, seedHeight
-- How bright the floor maps and their parchment are drawn (the map's brightness setting).
local brightness = 1
-- The shown dungeon's entrance and boss markers, reused across dungeons, and how many are in use.
local markers = {}
local markerCount = 0
-- The floor picker's buttons, one per floor of the dungeon with the most, reused.
local floorButtons = {}
-- The wing picker's buttons (the whole instance first, then each wing), reused.
local wingButtons = {}
-- One canvas per level: a frame holding that level's pieces of every floor at their size in the
-- level's pixels, scaled and moved as one for the camera. Each keeps the dungeon it is built for,
-- its pieces (reused across dungeons, each with its floor), and how many are built so far: a
-- canvas is filled over several frames, within the map's frame budget.
local canvases = {}
-- The shown dungeon's pieces per level, as two lists in step: each piece's floor and its key.
local pieceFloors, pieceKeys = { [0] = {}, [1] = {} }, { [0] = {}, [1] = {} }
-- The dungeon on show (its MapGenData.dungeons entry), its wing on show (a places.wings row, nil
-- for the whole dungeon) and what is on show as one (the wing, else the dungeon), its floor on
-- top, and the floor last on top in each this session (the wing or dungeon -> floor).
local shownDungeon, shownWing, shownView, shownFloor
local chosenFloors = {}
-- The shown dungeon's wings (places.wings rows, none for most), the floors on show (indexes in
-- the dungeon's floors, lowest first), and the wing last picked in each dungeon this session
-- (Map table ID -> wing row, false for the whole dungeon).
local wings, shownFloors = {}, {}
local chosenWings = {}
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
-- Whether the camera keeps the player in the middle ("Center on me"), and what to call when a
-- drag stops that.
local isFollowing = false
local onFollowStop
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

-- True when a point of the shown dungeon (yards east and south of its grid's corner) lies in the
-- wing on show, or always while the whole dungeon shows.
local function IsInWing(x, y)
  local wing = shownWing
  return not wing or (x >= wing[3] and x <= wing[5] and y >= wing[4] and y <= wing[6])
end

-- True when a piece (its key, at a level) of the dungeon is on show: its middle in the wing.
local function IsPieceShown(dungeon, level, key)
  if not shownWing then
    return true
  end
  local x, y = ParseKey(key)
  local yards = dungeon.size * dungeon.levels[level].ypp
  return IsInWing((x + 0.5) * yards, (y + 0.5) * yards)
end

-- Returns the floor with the most pieces on show at level 1 (the instance's main floor).
local function GetLargestFloor(dungeon)
  local best, bestCount = shownFloors[1] or 1, 0
  for index, floor in ipairs(dungeon.floors) do
    local count = 0
    for key in pairs(floor.tiles[1] or {}) do
      if IsPieceShown(dungeon, 1, key) then
        count = count + 1
      end
    end
    if count > bestCount then
      best, bestCount = index, count
    end
  end
  return best
end

-- Works out the extent of the dungeon's pieces on show over all its floors at level 1, so the
-- stacked floors share one origin.
local function MeasureExtent(dungeon)
  local x0, y0, x1, y1
  for _, floor in ipairs(dungeon.floors) do
    for key in pairs(floor.tiles[1] or {}) do
      if IsPieceShown(dungeon, 1, key) then
        local x, y = ParseKey(key)
        x0, y0 = min(x0 or x, x), min(y0 or y, y)
        x1, y1 = max(x1 or x, x), max(y1 or y, y)
      end
    end
  end
  local yards = dungeon.size * dungeon.levels[1].ypp
  extent[1], extent[2] = (x0 or 0) * yards, (y0 or 0) * yards
  extent[3], extent[4] = ((x1 or 0) + 1) * yards, ((y1 or 0) + 1) * yards
end

-- Lists the dungeon's pieces on show of every floor at both levels, lowest floor first, and the
-- floors that have any.
local function ListPieces(dungeon)
  local floorCount = 0
  for level = 0, 1 do
    local floors, keys = pieceFloors[level], pieceKeys[level]
    local count = 0
    for floorIndex, floor in ipairs(dungeon.floors) do
      for key in pairs(floor.tiles[level] or {}) do
        if IsPieceShown(dungeon, level, key) then
          count = count + 1
          floors[count], keys[count] = floorIndex, key
          if level == 1 and shownFloors[floorCount] ~= floorIndex then
            floorCount = floorCount + 1
            shownFloors[floorCount] = floorIndex
          end
        end
      end
    end
    for i = #keys, count + 1, -1 do
      floors[i], keys[i] = nil, nil
    end
  end
  for i = #shownFloors, floorCount + 1, -1 do
    shownFloors[i] = nil
  end
end

-- Gives a piece its place in the stack: the floor on show on top in full colour, the others
-- beneath it, lowest first, dimmed.
local function StackPiece(piece)
  if piece.floor == shownFloor then
    piece:SetDrawLayer("ARTWORK", TOP_SUBLEVEL)
    piece:SetVertexColor(brightness, brightness, brightness)
  else
    local dim = Jukahama.Style.Map.INSTANCE_FLOOR_DIM * brightness
    piece:SetDrawLayer("ARTWORK", min(BOTTOM_SUBLEVEL + piece.floor - 1, TOP_SUBLEVEL - 1))
    piece:SetVertexColor(dim, dim, dim)
  end
end

-- Builds a level's canvas for the shown dungeon on until the deadline (a debugprofilestop time),
-- going on where it stopped. Returns true once every piece is in place.
local function BuildCanvas(level, deadline)
  local canvas = canvases[level]
  if canvas.view ~= shownView then
    canvas.view, canvas.count = shownView, 0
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

-- Puts the player's marker at its spot for the camera.
local function AnchorPlayer()
  playerMarker:SetPoint("CENTER", view, "CENTER", (markerX - camX) / yardsPerPixel,
    -(markerY - camY) / yardsPerPixel)
end

-- Glides the player's marker towards where MapInstancePosition.lua last found them, so the fits'
-- small differences do not shake it, or hides it while there is no point.
local function PlacePlayer(elapsed)
  local north, west = ns.InstancePosition:GetPosition()
  playerMarker:SetShown(north ~= nil)
  if not north then
    markerX = nil
    return
  end
  local x, y = shownDungeon.H - west, shownDungeon.H - north
  if not markerX or abs(x - markerX) + abs(y - markerY) > PLAYER_SNAP_YARDS then
    markerX, markerY = x, y
  else
    local step = min(1, elapsed * PLAYER_GLIDE_SPEED)
    markerX, markerY = markerX + (x - markerX) * step, markerY + (y - markerY) * step
  end
  AnchorPlayer()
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

-- Shows the dungeon's name (its wing's on show), its floor and the way out over the map's
-- bottom-left corner, where the world map shows the zone and coordinates.
local function ShowCaption()
  local line = L["Right-click: world map"]
  if #shownFloors > 1 then
    -- Floors by their number, as their buttons name them: of the highest on show.
    line = L["Floor %d of %d   %s"]:format(shownFloor, shownFloors[#shownFloors], line)
  end
  ns.Coordinates:ShowText(shownWing and shownWing[2] or shownDungeon.name, line)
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
  ns.SetTooltipOwner(marker)
  GameTooltip:SetText(marker.label)
  if #shownFloors > 1 then
    GameTooltip:AddLine(L["%dF"]:format(marker.floor), 1, 1, 1)
  end
  if marker.bossName then
    GameTooltip:AddLine(L["Click: show its loot"],
      GREEN_FONT_COLOR:GetRGB())
    marker.glow:Show()
  end
  GameTooltip:Show()
end

-- Hides the marker's tooltip and hover glow.
local function OnMarkerLeave(marker)
  GameTooltip:Hide()
  marker.glow:Hide()
end

-- Returns the Warband Journal module when it is loaded and running, or nil.
local function GetJournal()
  local journal = Jukahama:GetModule(JOURNAL_MODULE)
  if journal and journal.isEnabled and journal.ShowBoss then
    return journal
  end
  return nil
end

-- A boss marker was clicked: shows its loot on the Warband Journal's dungeons page beside the
-- map.
local function OnMarkerMouseUp(marker, button)
  local journal = GetJournal()
  if button == "LeftButton" and marker.bossName and marker:IsMouseOver() and journal then
    C_Sound.PlaySound(Jukahama.Style.ClickSounds.ON)
    journal:ShowBoss(ns.module, shownDungeon.id, marker.bossName)
  end
end

-- Returns the next free marker, made on first use: an icon that shows a tooltip and lets clicks
-- and drags through to the view, unless it shows its boss's loot.
local function GetMarker()
  markerCount = markerCount + 1
  local marker = markers[markerCount]
  if not marker then
    marker = CreateFrame("Frame", nil, markerLayer)
    marker.icon = marker:CreateTexture(nil, "ARTWORK")
    marker.icon:SetAllPoints()
    -- A boss's round portrait, under its ring.
    marker.portrait = marker:CreateTexture(nil, "ARTWORK")
    marker.portrait:SetPoint("CENTER")
    marker.ring = marker:CreateTexture(nil, "ARTWORK", nil, 1)
    marker.ring:SetAllPoints()
    marker.ring:SetTexture(Jukahama.Style.Map.INSTANCE_BOSS_RING_FILE)
    marker.ring:SetTexCoord(unpack(Jukahama.Style.Map.INSTANCE_BOSS_RING_TEXCOORD))
    -- The hover glow: the icon again, added on top, shown while the pointer is on a clickable one.
    marker.glow = marker:CreateTexture(nil, "OVERLAY")
    marker.glow:SetAllPoints()
    marker.glow:SetBlendMode("ADD")
    marker.glow:Hide()
    marker:SetMouseMotionEnabled(true)
    marker:SetScript("OnEnter", OnMarkerEnter)
    marker:SetScript("OnLeave", OnMarkerLeave)
    marker:SetScript("OnMouseUp", OnMarkerMouseUp)
    markers[markerCount] = marker
  end
  return marker
end

-- Sizes a marker for the place icon size: a boss's portrait in its ring larger than an icon.
local function SizeMarker(marker, size)
  local metrics = Jukahama.Style.Map
  if marker.displayID then
    size = size * metrics.INSTANCE_BOSS_SCALE
    local portrait = size * metrics.INSTANCE_BOSS_PORTRAIT_SHARE
    marker.portrait:SetSize(portrait, portrait)
  end
  marker:SetSize(size, size)
end

-- Draws a boss's round portrait from its creature's model (the game renders portraits as it can,
-- and says so with PORTRAITS_UPDATED).
local function SetPortrait(marker)
  SetPortraitTextureFromCreatureDisplayID(marker.portrait, marker.displayID)
end

-- Adds a marker at a point inside the dungeon (yards north, west and height), with its icon and
-- tooltip text, if it lies in the wing on show; a boss's (bossName) shows its loot beside the
-- map when clicked, while that module runs, and its round portrait in place of the icon when its
-- model is known (displayID).
local function AddMarker(north, west, height, atlas, label, bossName, displayID)
  -- The floor maps' yards: east and south of the map data's grid corner.
  local x, y = shownDungeon.H - west, shownDungeon.H - north
  if not IsInWing(x, y) then
    return
  end
  local marker = GetMarker()
  local metrics = Jukahama.Style.Map
  marker.displayID = displayID and displayID > 0 and displayID or nil
  local isPortrait = marker.displayID ~= nil
  marker.icon:SetShown(not isPortrait)
  marker.portrait:SetShown(isPortrait)
  marker.ring:SetShown(isPortrait)
  if isPortrait then
    SetPortrait(marker)
    marker.glow:SetTexture(metrics.INSTANCE_BOSS_RING_FILE)
    marker.glow:SetTexCoord(unpack(metrics.INSTANCE_BOSS_GLOW_TEXCOORD))
  else
    marker.icon:SetAtlas(atlas)
    marker.glow:SetAtlas(atlas)
  end
  SizeMarker(marker, ns.module.db.iconSizes.places)
  marker.label = label
  marker.bossName = bossName and GetJournal() and bossName or nil
  marker:SetMouseClickEnabled(marker.bossName ~= nil)
  marker.x, marker.y = x, y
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
        L["%d. %s"]:format(row[2], row[3]), row[3], row[7])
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
    marker.portrait:SetVertexColor(shade, shade, shade)
    marker.ring:SetVertexColor(shade, shade, shade)
    marker:SetFrameLevel(isOnFloor and base + 1 or base)
  end
end

-- Puts a floor of the shown dungeon on top. The camera stays where it is.
local function ShowFloor(floorIndex)
  shownFloor = floorIndex
  chosenFloors[shownView] = floorIndex
  for _, canvas in pairs(canvases) do
    if canvas.view == shownView then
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
  for _, button in ipairs(floorButtons) do
    button.rect:SetColorTexture(unpack(button.floor == shownFloor and colors.SELECTED_COLOR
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

-- Stacks a button per floor on show, the top floor highest, and sizes the panel round them.
local function LayOutFloorButtons()
  local Style = Jukahama.Style
  local metrics = Style.Map.INSTANCE_FLOOR_BUTTON
  local padding = Style.Map.SEARCH_PADDING
  local count = #shownFloors
  for index = 1, max(count, #floorButtons) do
    local button = floorButtons[index]
    if index <= count then
      if not button then
        button = CreateFloorButton()
        floorButtons[index] = button
      end
      button.floor = shownFloors[index]
      button.label:SetText(L["%dF"]:format(button.floor))
      button:ClearAllPoints()
      button:SetPoint("TOPLEFT", padding,
        -(padding + (count - index) * (button:GetHeight() + metrics.GAP)))
      button:Show()
    else
      button:Hide()
    end
  end
  local first = floorButtons[1]
  if first then
    floorPanel:SetSize(padding * 2 + first:GetWidth(),
      padding * 2 + count * first:GetHeight() + (count - 1) * metrics.GAP)
  end
  ColorFloorButtons()
end

-- Lists the shown dungeon's wings (the map data's places.wings rows for it), in their order.
local function ListWings(dungeon)
  local count = 0
  for _, row in ipairs(MapGenData.places and MapGenData.places.wings or {}) do
    if row[1] == dungeon.id then
      count = count + 1
      wings[count] = row
    end
  end
  for i = #wings, count + 1, -1 do
    wings[i] = nil
  end
end

-- Colours the wing buttons: the wing on show in gold, the others white.
local function ColorWingButtons()
  for _, button in ipairs(wingButtons) do
    local color = button.wing == shownWing and NORMAL_FONT_COLOR or HIGHLIGHT_FONT_COLOR
    button.label:SetTextColor(color:GetRGB())
  end
end

-- Lays out the wing picker: the whole instance, then each wing by its own name (what follows the
-- instance's name), and sizes the panel round them; the floor buttons go under it.
local function LayOutWingButtons()
  local Style = Jukahama.Style
  local metrics = Style.Map.INSTANCE_WING_BUTTON
  local padding = Style.Map.SEARCH_PADDING
  local count = #wings > 0 and #wings + 1 or 0
  for index = 1, max(count, #wingButtons) do
    local button = wingButtons[index]
    if index <= count then
      button.wing = wings[index - 1]
      button.label:SetText(button.wing and (button.wing[2]:match(": (.+)$") or button.wing[2])
        or L["All wings"])
      button:SetPoint("TOPLEFT", padding, -(padding + (index - 1) * (metrics.HEIGHT + metrics.GAP)))
      button:Show()
    elseif button then
      button:Hide()
    end
  end
  wingPanel:SetSize(padding * 2 + metrics.WIDTH,
    padding * 2 + count * metrics.HEIGHT + (count - 1) * metrics.GAP)
  floorPanel:ClearAllPoints()
  if count > 0 then
    floorPanel:SetPoint("TOPLEFT", wingPanel, "BOTTOMLEFT", 0, -Style.Layout.SPACING)
  else
    -- No wings: the floors take the wing picker's place, under the search box.
    floorPanel:SetPoint("TOPLEFT", wingPanel, "TOPLEFT")
  end
  ColorWingButtons()
end

-- Shows a dungeon, or one of its wings (a places.wings row), fitted to the view, with the floor
-- last on top there this session, else its main floor, on top. The same again keeps its camera.
local function ShowDungeon(dungeon, wing)
  if (wing or dungeon) ~= shownView then
    if dungeon ~= shownDungeon then
      ListWings(dungeon)
    end
    shownDungeon, shownWing, shownView = dungeon, wing, wing or dungeon
    chosenWings[dungeon.id] = wing or false
    ListPieces(dungeon)
    shownFloor = chosenFloors[shownView] or GetLargestFloor(dungeon)
    MeasureExtent(dungeon)
    camX, camY = (extent[1] + extent[3]) / 2, (extent[2] + extent[4]) / 2
    local mainFloor = dungeon.floors[GetLargestFloor(dungeon)]
    seedNorth, seedWest = dungeon.H - camY, dungeon.H - camX
    seedHeight = (mainFloor.z_min + mainFloor.z_max) / 2
    yardsPerPixel, targetYardsPerPixel = math.huge, math.huge
    isDragging = false
    LayOutWingButtons()
    LayOutFloorButtons()
    ListMarkers()
    StackMarkers()
    OnViewSizeChanged()
  end
  wingPanel:SetShown(#wings > 0)
  floorPanel:SetShown(#shownFloors > 1)
  ShowCaption()
end

-- Shows the clicked button's wing (or the whole instance).
local function OnWingButtonClick(button)
  if button.wing ~= shownWing then
    C_Sound.PlaySound(Jukahama.Style.ClickSounds.ON)
    ShowDungeon(shownDungeon, button.wing)
  end
end

-- Makes the wing picker's buttons, one for the whole instance and one per wing of the instance
-- with the most: a row with its name and a glow under the pointer.
local function CreateWingButtons()
  local Style = Jukahama.Style
  local metrics = Style.Map.INSTANCE_WING_BUTTON
  local most = 0
  local perInstance = {}
  for _, row in ipairs(MapGenData.places and MapGenData.places.wings or {}) do
    perInstance[row[1]] = (perInstance[row[1]] or 0) + 1
    most = max(most, perInstance[row[1]])
  end
  for index = 1, most > 0 and most + 1 or 0 do
    local button = CreateFrame("Button", nil, wingPanel)
    button:SetSize(metrics.WIDTH, metrics.HEIGHT)
    local glow = button:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetColorTexture(unpack(metrics.HOVER_COLOR))
    glow:SetBlendMode("ADD")
    button.label = Style:CreateText(button, "SMALL")
    button.label:SetPoint("LEFT", Style.Layout.SPACING, 0)
    button:SetScript("OnClick", OnWingButtonClick)
    button:Hide()
    wingButtons[index] = button
  end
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
  local zoomStep = ns.GetZoomStep()
  local factor = delta > 0 and 1 / zoomStep or zoomStep
  targetYardsPerPixel = max(GetMinYardsPerPixel(),
    min(maxYardsPerPixel, targetYardsPerPixel * factor))
  zoomOffsetX, zoomOffsetY = GetCursorOffset()
  zoomX = camX + zoomOffsetX * yardsPerPixel
  zoomY = camY + zoomOffsetY * yardsPerPixel
end

-- Starts a pan; a drag ends any zoom glide where it is, and stops following the player.
local function OnViewMouseDown(_, mouseButton)
  if mouseButton == "LeftButton" then
    if isFollowing and onFollowStop then
      onFollowStop()
    end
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

-- Finds the player in their own instance and places their marker; pans with a drag, glides the
-- zoom, and goes on building a level. Called from the map's update while the view shows.
function Instance:Update(elapsed)
  if not shownDungeon then
    return
  end
  -- The player's own instance: where they are, every update (not only as the camera moves).
  if not isBrowsing then
    ns.InstancePosition:Update(seedNorth, seedWest, seedHeight)
    if yardsPerPixel ~= math.huge then
      PlacePlayer(elapsed)
    end
  end
  local isMoved = false
  if isDragging then
    local x, y = GetCursorPosition()
    if x ~= dragX or y ~= dragY then
      local scale = view:GetEffectiveScale()
      -- Screen y grows up; the map's y grows south.
      camX = camX - (x - dragX) / scale * yardsPerPixel
      camY = camY + (y - dragY) / scale * yardsPerPixel
      dragX, dragY = x, y
      isMoved = true
    end
  elseif yardsPerPixel ~= targetYardsPerPixel then
    local step = min(1, elapsed * ns.GetZoomSpeed())
    yardsPerPixel = yardsPerPixel * (targetYardsPerPixel / yardsPerPixel) ^ step
    if abs(yardsPerPixel / targetYardsPerPixel - 1) < ns.ZOOM_SNAP then
      yardsPerPixel = targetYardsPerPixel
    end
    -- While following, the zoom keeps the player in the middle instead of the cursor's point.
    if not isFollowing then
      camX = zoomX - zoomOffsetX * yardsPerPixel
      camY = zoomY - zoomOffsetY * yardsPerPixel
    end
    isMoved = true
  end
  -- Following: the camera glides towards the player's marker, as on the world map.
  if isFollowing and not isDragging and not isBrowsing and markerX then
    local snap = ns.FOLLOW_SNAP_PIXELS * yardsPerPixel
    if abs(markerX - camX) > snap or abs(markerY - camY) > snap then
      local step = min(1, elapsed * ns.FOLLOW_SPEED)
      camX, camY = camX + (markerX - camX) * step, camY + (markerY - camY) * step
      isMoved = true
    end
  end
  if not isMoved and not isBuilding then
    return
  end
  isBuilding = Place()
  if isMoved and markerX and playerMarker:IsShown() then
    AnchorPlayer()
  end
end

-- True while the player is in an instance (dungeon, raid) off the world map that the map data has
-- floor maps for: the map shows its instance view there.
function Instance:IsAvailable()
  return IsInInstance() and ns.Data:GetUnitPosition("player") == nil
    and GetDungeon(select(8, GetInstanceInfo())) ~= nil
end

-- Shows the view for the player's instance, or keeps a dungeon opened from the world map.
function Instance:Show()
  local size = ns.module.db.iconSizes.groupMembers * Jukahama.Style.Map.INSTANCE_PLAYER_SCALE
  playerMarker:SetSize(size, size)
  if not isBrowsing then
    local dungeon = GetDungeon(select(8, GetInstanceInfo()))
    if not dungeon then
      Jukahama:Debug("Map: no floor map for this instance")
      return
    end
    ShowDungeon(dungeon, chosenWings[dungeon.id] or nil)
  end
  view:Show()
end

-- Hides the view (back on the world map), dropping a pan in progress.
function Instance:Hide()
  view:Hide()
  floorPanel:Hide()
  wingPanel:Hide()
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

-- Shows a dungeon's map opened from the world map (its entrance), wherever the player is: of an
-- instance made of wings, the wing the entrance's door leads to (its name after the colon), else
-- the one last picked this session, else its first.
function Instance:Browse(instanceMapID, door)
  isBrowsing = true
  -- Another dungeon than the player's: the player's own super-tracking back.
  ns.InstancePosition:Stop()
  playerMarker:Hide()
  markerX = nil
  local wing = chosenWings[instanceMapID]
  local first
  for _, row in ipairs(MapGenData.places and MapGenData.places.wings or {}) do
    if row[1] == instanceMapID then
      first = first or row
      if door and row[2]:match(": (.+)$") == door then
        wing = row
        break
      end
    end
  end
  if wing == nil then
    wing = first
  end
  ShowDungeon(GetDungeon(instanceMapID), wing or nil)
  view:Show()
end

-- Returns the shown wing's door (its name after the colon), or nil with no wing on show.
function Instance:GetWingDoor()
  return shownWing and shownWing[2]:match(": (.+)$") or nil
end

-- True while the view shows a dungeon opened from the world map, not the player's own instance.
function Instance:IsBrowsing()
  return isBrowsing
end

-- Sizes the entrance and boss markers (the map's place icon size setting).
function Instance:SetMarkerSize(size)
  for i = 1, markerCount do
    SizeMarker(markers[i], size)
  end
end

-- Draws the bosses' portraits again once the game has rendered more of them.
local function OnPortraitsUpdated()
  for i = 1, markerCount do
    if markers[i].displayID then
      SetPortrait(markers[i])
    end
  end
end

-- Sets how bright the floor maps and their parchment are drawn (1 as made, less darker), on
-- those on show too.
function Instance:SetBrightness(value)
  brightness = value
  if not view then
    return
  end
  parchment:SetVertexColor(value, value, value)
  for _, canvas in pairs(canvases) do
    for i = 1, canvas.count do
      StackPiece(canvas.pieces[i])
    end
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
  parchment = view:CreateTexture(nil, "BACKGROUND")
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
  -- Over the markers (one level over the marker on top), as on the world map.
  local playerLayer = CreateFrame("Frame", nil, view)
  playerLayer:SetAllPoints()
  playerLayer:SetFrameLevel(markerLayer:GetFrameLevel() + 3)
  playerMarker = playerLayer:CreateTexture(nil, "OVERLAY")
  playerMarker:SetAtlas(Style.Atlases.GROUP_MEMBER)
  -- UnitClassBase also returns the class's ID, which GetClassColor would take as its tint.
  local classFile = UnitClassBase("player")
  playerMarker:SetVertexColor(C_ClassColor.GetClassColor(classFile):GetRGB())
  playerMarker:Hide()
  view:SetScript("OnSizeChanged", OnViewSizeChanged)
  -- Follows the game rendering portraits only while the view shows.
  view:HookScript("OnShow", function()
    ns.module:RegisterEvent("PORTRAITS_UPDATED", OnPortraitsUpdated)
  end)
  view:HookScript("OnHide", function()
    ns.module:UnregisterEvent("PORTRAITS_UPDATED")
    -- Closed, or back on the world map: the player's own super-tracking back.
    ns.InstancePosition:Stop()
  end)
  view:SetScript("OnMouseWheel", OnViewWheel)
  view:SetScript("OnMouseDown", OnViewMouseDown)
  view:SetScript("OnMouseUp", OnViewMouseUp)

  -- The floor buttons and the wing picker sit under the map's search box (MapSearch.lua), which
  -- stays over the instance view.
  local panelTop = metrics.EDGE_OFFSET * 2 + metrics.SEARCH_PADDING * 2
    + Style.Toolbar.SEARCH_HEIGHT
  floorPanel = CreateFrame("Frame", nil, parent, Style.Templates.FLOATING_PANEL)
  floorPanel:SetPoint("TOPLEFT", metrics.EDGE_OFFSET, -panelTop)
  floorPanel:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.CONTROLS)
  -- Clicks on the panel must not start a pan of the map below.
  floorPanel:EnableMouse(true)
  floorPanel:Hide()
  -- The wing picker, where the floor buttons would be; they go under it.
  wingPanel = CreateFrame("Frame", nil, parent, Style.Templates.FLOATING_PANEL)
  wingPanel:SetPoint("TOPLEFT", metrics.EDGE_OFFSET, -panelTop)
  wingPanel:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.CONTROLS)
  wingPanel:EnableMouse(true)
  wingPanel:Hide()
  CreateWingButtons()
end

-- Starts or stops keeping the player in the middle of the view ("Center on me").
function Instance:SetFollowing(isOn)
  isFollowing = isOn
end

-- Sets what a drag in the view calls as it stops following the player.
function Instance:SetOnFollowStop(callback)
  onFollowStop = callback
end

-- Sets what a right-click on the view does (the map window's way back to the world map).
function Instance:SetOnExit(callback)
  onExit = callback
end
