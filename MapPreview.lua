local addonName, ns = ...
local Jukahama = Jukahama

local L = Jukahama.L
local Module = ns.module

-- A small, still view of the map for other modules: a spot drawn from the same tiles, centred on
-- it, and the location card made of it (the quest log's, the Warband Journal's dungeon entrance).
-- Other modules reach them through this module's CreatePreview and CreateLocationCard, and only
-- when it is loaded (a soft link, CLAUDE.md section 5).
local PreviewMixin = {}

-- Keeps drawing while tiles are still being made or loaded; removed once they are in.
local function OnPreviewUpdate(preview)
  preview:Redraw()
end

-- Draws the preview's spot, and goes on next frame while tiles are still coming in.
function PreviewMixin:Redraw()
  if not self.atlasX then
    return
  end
  local width, height = self:GetSize()
  if width <= 0 or height <= 0 then
    -- Shown before its holder is laid out (a list row's first frame): tries again next frame
    -- until it has a size, as nothing else may ask it to draw once it gets one.
    self:SetScript("OnUpdate", self:IsVisible() and OnPreviewUpdate or nil)
    return
  end
  local Tiles = ns.Tiles
  Tiles:Draw(self.renderer, self.atlasX, self.atlasY, self.yardsPerPixel, "surface", width,
    height, debugprofilestop() + Jukahama.Style.Map.FRAME_BUDGET_MS)
  self:SetScript("OnUpdate", Tiles:IsPending(self.renderer) and OnPreviewUpdate or nil)
end

-- Centres the preview on an atlas point at the detail of MapGen level `level`.
function PreviewMixin:SetCenter(atlasX, atlasY, level)
  self.atlasX, self.atlasY = atlasX, atlasY
  self.yardsPerPixel = ns.Data.maps[1].levels[level].ypp
  self:Redraw()
end

-- Returns the atlas point in the middle, for Module:ShowAtlasPosition.
function PreviewMixin:GetCenter()
  return self.atlasX, self.atlasY
end

-- Hides every marker on the preview.
function PreviewMixin:ClearMarkers()
  for _, marker in ipairs(self.markers) do
    marker:Hide()
  end
  self.poiButton:Hide()
end

-- Notes the place at the preview's middle: preview.uiMapID, the game's zone map there (uiMapID
-- when the caller knows it), and preview.locationName ("Subzone, Zone"; nil without map data).
local function SetLocation(preview, centerX, centerY, uiMapID)
  local Data = ns.Data
  if not uiMapID then
    local mapID, north, west = Data:GetAtlasWorldPosition(centerX, centerY)
    uiMapID = mapID and Data:GetZoneMapPosition(mapID, north, west)
  end
  preview.uiMapID = uiMapID
  local areaID, map = Data:GetAreaAt(centerX, centerY)
  preview.locationName = areaID and Data:GetAreaName(map, areaID, L["%s, %s"]) or nil
end

-- Places marker texture number i at an atlas point, relative to the middle.
local function PlaceMarker(preview, i, atlasX, atlasY)
  local marker = preview.markers[i]
  if not marker then
    marker = preview.markerLayer:CreateTexture(nil, "OVERLAY")
    preview.markers[i] = marker
  end
  marker:ClearAllPoints()
  marker:SetPoint("CENTER", preview, "CENTER", (atlasX - preview.atlasX) / preview.yardsPerPixel,
    -(atlasY - preview.atlasY) / preview.yardsPerPixel)
  marker:Show()
  return marker
end

-- Shows where a quest's objectives are, around the spot the game gives for it (uiMapID, x, y;
-- nil without one), at MapGen level `level`. With Questie, its own icons for this quest (its
-- objectives and turn-in), and nothing else; it also centres them when the game gives no spot.
-- Without Questie, Blizzard's quest marker on the game's spot (its waypoint style when isWaypoint).
-- Returns false when there is nothing to show. Once shown, preview.uiMapID is the game's zone map
-- at the middle, and preview.locationName the place there ("Subzone, Zone"; nil without map data).
function PreviewMixin:ShowQuest(questID, uiMapID, x, y, isWaypoint, level)
  self:ClearMarkers()
  local centerX, centerY
  if uiMapID then
    centerX, centerY = ns.Data:GetMapPositionAtlas(uiMapID, CreateVector2D(x, y))
  end
  if ns.Quests:IsQuestieLoaded() then
    local icons, iconX, iconY = self.questIcons, self.questX, self.questY
    local count, sumX, sumY = 0, 0, 0
    ns.Pins:ForEachIcon(function(icon, atlasX, atlasY)
      if ns.QuestieTooltips:IsQuestIcon(icon, questID) then
        count = count + 1
        icons[count], iconX[count], iconY[count] = icon, atlasX, atlasY
        sumX, sumY = sumX + atlasX, sumY + atlasY
      end
    end)
    if not centerX and count > 0 then
      centerX, centerY = sumX / count, sumY / count
    end
    if not centerX then
      return false
    end
    self:SetCenter(centerX, centerY, level)
    -- A copy of each Questie icon's look, at its spot.
    for i = 1, count do
      local icon = icons[i]
      local marker = PlaceMarker(self, i, iconX[i], iconY[i])
      marker:SetTexture(icon.texture:GetTexture())
      marker:SetTexCoord(0, 1, 0, 1)
      marker:SetVertexColor(icon.texture:GetVertexColor())
      marker:SetSize(icon:GetSize())
    end
  else
    if not centerX then
      return false
    end
    self:SetCenter(centerX, centerY, level)
    local button = self.poiButton
    button:SetQuestID(questID)
    button:SetStyle(isWaypoint and POIButtonUtil.Style.Waypoint or POIButtonUtil.GetStyle(questID))
    button:UpdateButtonStyle()
    button:Show()
  end
  SetLocation(self, centerX, centerY, uiMapID)
  return true
end

-- Shows an instance's entrance (its map table ID; of one of its doors, a wing's name after the
-- colon, when given) with the map's dungeon or raid icon, at MapGen level `level`. Returns false
-- when the map's data has no entrance for it. Once shown, preview.uiMapID and
-- preview.locationName are set as ShowQuest sets them.
function PreviewMixin:ShowDungeon(instanceMapID, level, door)
  self:ClearMarkers()
  local x, y, isRaid = ns.Places:FindDungeonSpot(instanceMapID, door)
  if not x then
    return false
  end
  self:SetCenter(x, y, level)
  local metrics = Jukahama.Style.Map
  local marker = PlaceMarker(self, 1, x, y)
  marker:SetVertexColor(1, 1, 1)
  marker:SetAtlas(isRaid and metrics.RAID_ATLAS or metrics.DUNGEON_ATLAS, true)
  SetLocation(self, x, y, nil)
  return true
end

-- Frees the preview's tiles while it is hidden.
local function OnPreviewHide(preview)
  preview:SetScript("OnUpdate", nil)
  ns.Tiles:Clear(preview.renderer)
end

-- Creates a preview filling parent. Returns it; show a quest on it with preview:ShowQuest.
function Module:CreatePreview(parent)
  local Style = Jukahama.Style
  local preview = CreateFrame("Frame", nil, parent)
  preview:SetAllPoints()
  preview:SetClipsChildren(true)
  Mixin(preview, PreviewMixin)

  local sea = preview:CreateTexture(nil, "BACKGROUND")
  sea:SetAllPoints()
  sea:SetColorTexture(unpack(Style.Map.SEA_COLOR))
  preview.renderer = ns.Tiles:Create(preview)

  -- Quest markers above the tiles: copies of Questie's icons, or Blizzard's quest marker. Neither
  -- takes the mouse, so clicks reach whatever holds the preview.
  preview.markerLayer = CreateFrame("Frame", nil, preview)
  preview.markerLayer:SetAllPoints()
  preview.markerLayer:SetFrameLevel(preview:GetFrameLevel() + Style.Map.FRAME_LEVELS.QUESTS)
  -- Reused lists: the marker textures, and Questie's icons found for a quest with their spots.
  preview.markers, preview.questIcons, preview.questX, preview.questY = {}, {}, {}, {}
  preview.poiButton = CreateFrame("Button", nil, preview.markerLayer, "POIButtonTemplate")
  preview.poiButton:SetPoint("CENTER", preview)
  preview.poiButton:EnableMouse(false)

  preview:HookScript("OnHide", OnPreviewHide)
  preview:HookScript("OnShow", preview.Redraw)
  preview:HookScript("OnSizeChanged", preview.Redraw)
  return preview
end

-- Opens the Jukahama map on the spot a location card is centred on.
local function OnCardClick(card)
  local atlasX, atlasY = card.preview:GetCenter()
  if atlasX then
    Module:ShowAtlasPosition(atlasX, atlasY, Jukahama.Style.QuestLog.MAP_LEVEL)
  end
end

-- Lights a location card up under the pointer, and says what clicking does.
local function OnCardEnter(card)
  card.highlight:Show()
  GameTooltip:SetOwner(card, "ANCHOR_BOTTOM")
  GameTooltip:SetText(L["Click to show on the map"])
  GameTooltip:Show()
end

-- Ends a location card's hover.
local function OnCardLeave(card)
  card.highlight:Hide()
  if GameTooltip:IsOwned(card) then
    GameTooltip:Hide()
  end
end

-- Creates a location card, hidden, in parent: a framed preview (card.preview) with a place's
-- name over its top-left corner (card.label, on a dark band so it reads over pale terrain) and a
-- line along its bottom (card.detail). Clicking it opens the map on the spot it shows. Its look
-- is the quest log's card (Style.QuestLog); the caller places and sizes it.
function Module:CreateLocationCard(parent)
  local Style = Jukahama.Style
  local metrics = Style.QuestLog
  local card = CreateFrame("Button", nil, parent)
  card:SetHeight(metrics.CARD_HEIGHT)
  card:Hide()

  local frame = CreateFrame("Frame", nil, card, Style.Templates.FLOATING_PANEL)
  frame:SetAllPoints()
  local holder = CreateFrame("Frame", nil, card)
  holder:SetPoint("TOPLEFT", metrics.CARD_PADDING, -metrics.CARD_PADDING)
  holder:SetPoint("BOTTOMRIGHT", -metrics.CARD_PADDING, metrics.CARD_PADDING)
  card.preview = self:CreatePreview(holder)

  local overlay = CreateFrame("Frame", nil, card)
  overlay:SetAllPoints(holder)
  overlay:SetFrameLevel(card.preview:GetFrameLevel() + Style.Map.FRAME_LEVELS.CONTROLS)
  card.label = Style:CreateText(overlay, "HEADER")
  card.label:SetPoint("TOPLEFT", Style.Layout.SPACING, -Style.Layout.SPACING)
  local padding = metrics.LABEL_PADDING
  local backdrop = overlay:CreateTexture(nil, "BACKGROUND")
  backdrop:SetColorTexture(0, 0, 0, metrics.LABEL_BACKDROP_ALPHA)
  backdrop:SetPoint("TOPLEFT", card.label, "TOPLEFT", -padding, padding)
  backdrop:SetPoint("BOTTOMRIGHT", card.label, "BOTTOMRIGHT", padding, -padding)
  card.detail = Style:CreateText(overlay, "SMALL")
  card.detail:SetPoint("BOTTOMLEFT", Style.Layout.SPACING, Style.Layout.SPACING)
  card.detail:SetPoint("RIGHT", -Style.Layout.SPACING, 0)
  -- A faint brightening under the pointer, so the map stays in view.
  card.highlight = overlay:CreateTexture(nil, "OVERLAY")
  card.highlight:SetAllPoints()
  card.highlight:SetColorTexture(1, 1, 1, metrics.CARD_HOVER_ALPHA)
  card.highlight:SetBlendMode("ADD")
  card.highlight:Hide()

  card:SetScript("OnClick", OnCardClick)
  card:SetScript("OnEnter", OnCardEnter)
  card:SetScript("OnLeave", OnCardLeave)
  return card
end
