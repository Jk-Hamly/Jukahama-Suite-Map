local addonName, ns = ...
local Jukahama = Jukahama

local L = Jukahama.L
local Module = ns.module

local GameTooltip = GameTooltip

-- Blizzard's quest markers for the quests in the player's log, as its own map shows them: each
-- quest's objective, or its turn-in once complete, drawn with Blizzard's quest marker button.
-- Questie draws its own (MapPins.lua), so with Questie loaded these stay off.
local Quests = {}
ns.Quests = Quests

local QUESTIE_ADDON = "Questie"
local QUEST_LOG_MODULE = "QuestLog"
-- The events that move, add or remove quest markers, followed while the map is open.
local QUEST_EVENTS = { "QUEST_LOG_UPDATE", "QUEST_POI_UPDATE" }

local layer
-- One marker button per quest on show, reused; each knows its atlas point (atlasX, atlasY).
local buttons = {}
local drawnYardsPerPixel
local isRefreshQueued = false
-- Reused by every refresh, which runs on each quest log update while the map is open: the
-- game's quest points per map, and the point being turned into atlas yards.
local pointsByMap = {}
local spot

-- True when Questie is loaded, which marks quests on the map itself.
function Quests:IsQuestieLoaded()
  return C_AddOns.IsAddOnLoaded(QUESTIE_ADDON)
end

-- Returns where a quest's marker goes, from the game's quest data as Blizzard's map uses it: the
-- next waypoint when the way leads through another map, else its point on its own map.
local function GetQuestSpot(questID, pointsByMap)
  local uiMapID, x, y = C_QuestLog.GetNextWaypoint(questID)
  if uiMapID and uiMapID ~= 0 and x then
    return uiMapID, x, y
  end
  uiMapID = GetQuestUiMapID(questID)
  if not uiMapID or uiMapID == 0 then
    return nil
  end
  local points = pointsByMap[uiMapID]
  if not points then
    points = C_QuestLog.GetQuestsOnMap(uiMapID)
    pointsByMap[uiMapID] = points
  end
  for _, point in ipairs(points) do
    if point.questID == questID then
      return uiMapID, point.x, point.y
    end
  end
end

-- Names a quest in the marker's tooltip, with its objectives, as Blizzard's quest pins do.
local function OnMarkerEnter(button)
  local questID = button:GetQuestID()
  ns.SetTooltipOwner(button)
  GameTooltip:SetText(C_QuestLog.GetTitleForQuestID(questID) or "")
  for _, objective in ipairs(C_QuestLog.GetQuestObjectives(questID) or {}) do
    if objective.text and objective.text ~= "" then
      local color = objective.finished and GRAY_FONT_COLOR or HIGHLIGHT_FONT_COLOR
      GameTooltip:AddLine(L["- %s"]:format(objective.text), color.r, color.g, color.b, true)
    end
  end
  GameTooltip:Show()
end

-- Hides the marker's tooltip.
local function OnMarkerLeave(button)
  if GameTooltip:IsOwned(button) then
    GameTooltip:Hide()
  end
end

-- A right-click opens the quest in the Jukahama quest log, when it is loaded (a soft link).
-- Left-clicks are Blizzard's: they track and focus the quest.
local function OnMarkerClick(button, mouseButton)
  local questLog = Jukahama:GetModule(QUEST_LOG_MODULE)
  if mouseButton == "RightButton" and questLog and questLog.isEnabled then
    questLog:OpenWindow(button:GetQuestID())
  end
end

-- Returns marker button number i, made the first time that many are shown.
local function GetButton(i)
  local button = buttons[i]
  if not button then
    button = CreateFrame("Button", nil, layer, "POIButtonTemplate")
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:HookScript("OnEnter", OnMarkerEnter)
    button:HookScript("OnLeave", OnMarkerLeave)
    button:HookScript("OnClick", OnMarkerClick)
    buttons[i] = button
  end
  return button
end

-- Places a marker for the current zoom.
local function PlaceButton(button)
  button:ClearAllPoints()
  button:SetPoint("CENTER", layer, "TOPLEFT", button.atlasX / drawnYardsPerPixel,
    -button.atlasY / drawnYardsPerPixel)
end

-- Rebuilds the markers from the quest log; a marker is restyled or moved only when its quest, look
-- or spot changed.
local function Refresh()
  isRefreshQueued = false
  wipe(pointsByMap)
  spot = spot or CreateVector2D(0, 0)
  local count = 0
  local superTracked = C_SuperTrack.GetSuperTrackedQuestID()
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(index)
    if info and not info.isHeader and not info.isHidden then
      local questID = info.questID
      local uiMapID, x, y = GetQuestSpot(questID, pointsByMap)
      local atlasX, atlasY
      if uiMapID then
        spot:SetXY(x, y)
        atlasX, atlasY = ns.Data:GetMapPositionAtlas(uiMapID, spot)
      end
      if atlasX then
        count = count + 1
        local button = GetButton(count)
        local style, isSelected = POIButtonUtil.GetStyle(questID), questID == superTracked
        if button.questID ~= questID or button.style ~= style
            or button.isSelected ~= isSelected then
          button.questID, button.style, button.isSelected = questID, style, isSelected
          button:SetQuestID(questID)
          button:SetSelected(isSelected)
          button:SetStyle(style)
          button:UpdateButtonStyle()
        end
        if button.atlasX ~= atlasX or button.atlasY ~= atlasY or not button:IsShown() then
          button.atlasX, button.atlasY = atlasX, atlasY
          if drawnYardsPerPixel then
            PlaceButton(button)
          end
        end
        button:Show()
      end
    end
  end
  for i = count + 1, #buttons do
    buttons[i]:Hide()
    -- Restyled when shown again, whatever quest it then marks.
    buttons[i].questID = nil
  end
end

-- Rebuilds the markers once on the next frame, however many changes arrive in this one.
local function QueueRefresh()
  if not isRefreshQueued then
    isRefreshQueued = true
    C_Timer.After(0, Refresh)
  end
end

-- Lights up the marker of the quest Blizzard's highlight manager names (a quest hovered in a quest
-- log), and dims the rest, as Blizzard's own markers do.
local function OnHighlightedQuestChanged()
  for _, button in ipairs(buttons) do
    if button:IsShown() then
      button:EvaluateManagedHighlight()
    end
  end
end

-- Creates the markers' layer, unless Questie marks the quests itself.
function Quests:Create(parent)
  if self:IsQuestieLoaded() then
    return
  end
  layer = CreateFrame("Frame", nil, parent)
  layer:SetSize(1, 1)
  layer:SetFrameLevel(parent:GetFrameLevel() + Jukahama.Style.Map.FRAME_LEVELS.QUESTS)
  EventRegistry:RegisterCallback("SetHighlightedQuestPOI", OnHighlightedQuestChanged, Quests)
  EventRegistry:RegisterCallback("ClearHighlightedQuestPOI", OnHighlightedQuestChanged, Quests)
end

-- Starts or stops following the quest log as the map opens or closes; opening shows the markers
-- afresh on the next frame, out of the opening's time.
function Quests:SetActive(isActive)
  if not layer then
    return
  end
  for _, event in ipairs(QUEST_EVENTS) do
    if isActive then
      Module:RegisterEvent(event, QueueRefresh)
    else
      Module:UnregisterEvent(event)
    end
  end
  if isActive then
    QueueRefresh()
  end
end

-- Moves the markers' layer with the camera and places the markers for a new zoom. Markers sit in
-- atlas yards on the layer, so panning moves the layer only.
function Quests:Draw(camX, camY, yardsPerPixel, width, height)
  if not layer then
    return
  end
  layer:ClearAllPoints()
  layer:SetPoint("TOPLEFT", layer:GetParent(), "TOPLEFT", width / 2 - camX / yardsPerPixel,
    -(height / 2 - camY / yardsPerPixel))
  if yardsPerPixel ~= drawnYardsPerPixel then
    drawnYardsPerPixel = yardsPerPixel
    for _, button in ipairs(buttons) do
      if button:IsShown() then
        PlaceButton(button)
      end
    end
  end
end
