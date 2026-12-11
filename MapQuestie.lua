local addonName, ns = ...

local GameTooltip = GameTooltip

-- Questie's tooltips on this map. Hovering a Questie icon builds its tooltip (and tints the icons
-- of the same quest) from the pins Blizzard's own, hidden, world map holds, and that map stays on
-- the player's zone: in other zones Questie found nothing. While a Questie icon is on this map,
-- its hover handler is swapped for one that hands Questie's own tooltip function the Questie icons
-- clustered around it here; Questie's handler goes back as soon as the icon leaves this map.
-- Questie's internals: if an update renames them, its icons simply keep Questie's own handler.
local QuestieTooltips = {}
ns.QuestieTooltips = QuestieTooltips

local TOOLTIP_MODULE, WAYPOINT_HOVER_MODULE = "MapIconTooltip", "WaypointHover"

-- Icons whose hover handler is swapped.
local isSwapped = {}

-- Returns Questie's module of this name, or nil without Questie.
local function GetQuestieModule(name)
  local questieLoader = _G.QuestieLoader
  local modules = questieLoader and questieLoader._modules
  return modules and modules[name]
end

-- Shows a hovered Questie icon's tooltip, listing the Questie icons clustered around it here.
local function OnQuestieIconEnter(icon)
  local tooltip = GetQuestieModule(TOOLTIP_MODULE)
  if not tooltip or type(tooltip.ShowOnTooltip) ~= "function" then
    return
  end
  -- As Questie's own handler does: a hovered patrol path's tooltip must end first.
  local waypointHover = GetQuestieModule(WAYPOINT_HOVER_MODULE)
  if waypointHover and type(waypointHover.End) == "function" then
    waypointHover.End(icon)
  end
  tooltip.ShowOnTooltip(icon, GameTooltip, nil, ns.Pins:GetIconsNear(icon))
end

-- Swaps a Questie icon's hover handler while the icon is on this map.
function QuestieTooltips:Attach(icon)
  if isSwapped[icon] then
    return
  end
  local tooltip = GetQuestieModule(TOOLTIP_MODULE)
  if tooltip and tooltip.Show and icon:GetScript("OnEnter") == tooltip.Show then
    icon:SetScript("OnEnter", OnQuestieIconEnter)
    isSwapped[icon] = true
  end
end

-- Gives a Questie icon its own hover handler back as it leaves this map.
function QuestieTooltips:Detach(icon)
  if isSwapped[icon] then
    isSwapped[icon] = nil
    local tooltip = GetQuestieModule(TOOLTIP_MODULE)
    if tooltip and tooltip.Show then
      icon:SetScript("OnEnter", tooltip.Show)
    end
  end
end

-- True when an icon is one of Questie's for this quest, and shown: its objectives and its
-- turn-in. Questie keeps the quest on its icons (data.Id) and hides filtered ones (hidden); its
-- manual icons (townsfolk) carry other kinds of IDs, which are left out.
function QuestieTooltips:IsQuestIcon(icon, questID)
  local data = icon.data
  return data ~= nil and data.Id == questID and not icon.hidden and not icon.isManualIcon
end

-- Returns the name a Questie icon shows (its NPC or object), and its quest's title when it has
-- one, or nil. Questie keeps them on its icons (data.Name, data.QuestData.name).
function QuestieTooltips:GetIconName(icon)
  local data = icon.data
  if type(data) ~= "table" or type(data.Name) ~= "string" then
    return nil
  end
  local quest = type(data.QuestData) == "table" and data.QuestData.name
  return data.Name, type(quest) == "string" and quest or nil
end
