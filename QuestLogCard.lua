local addonName, ns = ...

local L = ns.L

-- The location card across the top of a quest's details: a piece of the Jukahama map centred on
-- where the quest's objective is, with its zone's name and the quest's objectives marked, from
-- Questie when it is loaded, else Blizzard's quest marker. Only that quest's are shown. Clicking it
-- opens the map there, as far zoomed in as it goes.
-- It stays hidden for quests with no location from the game or Questie.
local Card = {}
ns.QuestCard = Card

local card, preview, zoneText, waypointText

-- Returns where a quest's objective is, from the game's own quest data as Blizzard's quest log
-- uses it: the next waypoint when the way leads through another map (true is returned then), else
-- the quest's point on its own map. Nil when the game gives none.
local function GetQuestLocation(questID)
  local uiMapID, x, y = C_QuestLog.GetNextWaypoint(questID)
  if uiMapID and uiMapID ~= 0 and x then
    return uiMapID, x, y, true
  end
  uiMapID = GetQuestUiMapID(questID)
  if uiMapID and uiMapID ~= 0 then
    for _, point in ipairs(C_QuestLog.GetQuestsOnMap(uiMapID)) do
      if point.questID == questID then
        return uiMapID, point.x, point.y, false
      end
    end
  end
end

-- Creates the card (the map's location card), hidden, across the top of parent; returns it.
function Card:Create(parent)
  card = ns.map:CreateLocationCard(parent)
  -- The zone's name over the map, and the way there along its bottom.
  preview, zoneText, waypointText = card.preview, card.label, card.detail
  return card
end

-- Shows where a quest's objectives are; hides the card (returns false) when there is no place to
-- show.
function Card:ShowQuest(questID)
  if not card then
    return false
  end
  -- The game's spot, if any; the preview adds the quest's objectives from Blizzard's quest data
  -- or from Questie, and with Questie can centre on them when the game gives no spot.
  local uiMapID, x, y, isWaypoint = GetQuestLocation(questID)
  if not preview:ShowQuest(questID, uiMapID, x, y, isWaypoint,
      ns.Style.QuestLog.CARD_LEVEL) then
    card:Hide()
    return false
  end
  -- The full place ("The Shimmering Flats, Thousand Needles"), else the game's zone name.
  local mapInfo = preview.uiMapID and C_Map.GetMapInfo(preview.uiMapID)
  local location = preview.locationName or (mapInfo and mapInfo.name) or L["Unknown"]
  zoneText:SetText(L["Location: %s"]:format(location))
  -- When the way leads through another place, the game says how (a boat, a portal).
  waypointText:SetText(isWaypoint and C_QuestLog.GetNextWaypointText(questID) or "")
  card:Show()
  return true
end
