local addonName, ns = ...
local Jukahama = Jukahama

local L = Jukahama.L
local Module = ns.module

local debugprofilestop = debugprofilestop
local GameTooltip = GameTooltip

-- Townsfolk (auctioneers, bankers, innkeepers, trainers, vendors...), mailboxes, dungeon entrances
-- and boat and zeppelin ports, from the data addon's Places.lua (built from forever-db and the
-- cMaNGOS world database; see tools/build_map_places.py), so none of it needs another addon. Each
-- kind is switched in the legend; the search finds them all, whatever the legend shows.
local Places = {}
ns.Places = Places

-- The kinds of townsfolk, in the order the legend lists them and an icon is chosen by (a vendor
-- that also repairs shows the repair icon while repairs are shown).
Places.TOWNSFOLK = {
  { key = "auctioneers", label = L["Auctioneers"] },
  { key = "bankers", label = L["Bankers"] },
  { key = "innkeepers", label = L["Innkeepers"] },
  { key = "mailboxes", label = L["Mailboxes"] },
  { key = "stableMasters", label = L["Stable masters"] },
  { key = "guildMasters", label = L["Guild masters"] },
  { key = "battlemasters", label = L["Battlemasters"] },
}
Places.TRAINERS = {
  { key = "classTrainers", label = L["Class trainers"] },
  { key = "professionTrainers", label = L["Profession trainers"] },
  { key = "weaponMasters", label = L["Weapon masters"] },
  { key = "ridingTrainers", label = L["Riding trainers"] },
  { key = "petTrainers", label = L["Pet trainers"] },
}
Places.VENDORS = {
  { key = "repair", label = L["Repairs"] },
  { key = "ammo", label = L["Arrows and bullets"] },
  { key = "food", label = L["Food and drink"] },
  { key = "reagents", label = L["Reagents"] },
  { key = "poisons", label = L["Poisons"] },
  { key = "tradeSupplies", label = L["Trade supplies"] },
  { key = "weapons", label = L["Weapons"] },
  { key = "armor", label = L["Armor"] },
  { key = "generalGoods", label = L["General goods"] },
}
Places.DUNGEONS = { key = "dungeons", label = L["Dungeon entrances"] }
Places.PORTS_KEY = "ports"
-- A port's name, by what sails from it.
local PORT_NAMES = { boat = L["Boat"], zeppelin = L["Zeppelin"] }
-- Shown with the kinds above: other classes' trainers. The other faction's townsfolk and ports
-- are never shown, unless picked in a search.
Places.OTHER_CLASSES_KEY = "otherClassTrainers"

-- Profession skill lines (the data's trainer field) -> their names.
local PROFESSION_NAMES = {
  ["129"] = L["First Aid"], ["164"] = L["Blacksmithing"], ["165"] = L["Leatherworking"],
  ["171"] = L["Alchemy"], ["182"] = L["Herbalism"], ["185"] = L["Cooking"],
  ["186"] = L["Mining"], ["197"] = L["Tailoring"], ["202"] = L["Engineering"],
  ["333"] = L["Enchanting"], ["356"] = L["Fishing"], ["393"] = L["Skinning"],
}
-- The data's faction letters by the player's faction.
local FACTION_LETTERS = { Alliance = "A", Horde = "H" }
local NEUTRAL = "N"
-- A raid's most players start here (the data gives 5 or 10 for dungeons).
local RAID_PLAYERS = 20

local townsfolkLayer, dungeonLayer, portLayer
-- Kind key -> its entry in the lists above, and every kind in icon order.
local kindsByKey, kindOrder = {}, {}
-- While building: the next data row of each list, the buckets being filled, and each instance's
-- first door made (instance map ID -> node).
local nextNpc, nextDungeon, npcBuckets, dungeonBuckets
local firstDoors = {}
-- The ports by their index in the data, for their destinations.
local portNodes = {}
local spotVector
local isBuilt = false
-- Every node made, for the search.
local allNodes = {}
-- The place a search picked, shown whatever the legend says until another is picked.
local focusNode
local playerFaction, playerClass

-- The groups of markers (keys of db.hideZoom) each list of kinds belongs to.
local GROUPS = { townsfolk = Places.TOWNSFOLK, trainers = Places.TRAINERS,
  vendors = Places.VENDORS }

-- Lists each kind once, in icon order, noting its group.
local function IndexKinds()
  for _, group in ipairs({ "townsfolk", "trainers", "vendors" }) do
    for _, kind in ipairs(GROUPS[group]) do
      kind.group = group
      kindsByKey[kind.key] = kind
      kindOrder[#kindOrder + 1] = kind
    end
  end
end

-- Returns a node's place name ("Subzone, Zone"), worked out once.
local function GetZoneName(node)
  if node.zoneName == nil then
    local areaID, map = ns.Data:GetAreaAt(node.x, node.y)
    node.zoneName = areaID and ns.Data:GetAreaName(map, areaID, L["%s, %s"]) or false
  end
  return node.zoneName or nil
end

-- Returns what a townsfolk node offers, as shown: its kinds' names, and its class or skill.
local function GetOfferText(node)
  local labels = {}
  for _, kind in ipairs(kindOrder) do
    if node.kinds[kind.key] then
      labels[#labels + 1] = kind.label
    end
  end
  local text = table.concat(labels, L[", "])
  if node.sub ~= "" then
    local sub = PROFESSION_NAMES[node.sub] or LOCALIZED_CLASS_NAMES_MALE[node.sub] or node.sub
    text = L["%s (%s)"]:format(text, sub)
  end
  return text
end

-- Returns a dungeon entrance's name: the game's own for its instance, else the data's, and its
-- door where the instance has several ("Dire Maul: North"), unless it stands for them all.
local function GetDungeonName(node, isForAll)
  local name = node.instanceMapID ~= 0 and GetRealZoneText(node.instanceMapID)
  if not name or name == "" then
    name = node.name
  end
  if node.door ~= "" and not isForAll then
    name = L["%s: %s"]:format(name, node.door)
  end
  return name
end

-- Returns the atlas point of a data row's spot: a world point (map table ID, yards north and
-- west), or a map spot ("m" .. uiMapID, 0-1 x and y); nil off this map.
local function GetSpotAtlas(where, a, b)
  if type(where) == "string" then
    spotVector = spotVector or CreateVector2D(0, 0)
    spotVector:SetXY(a, b)
    return ns.Data:GetMapPositionAtlas(tonumber(where:sub(2)), spotVector)
  end
  return ns.Data:GetWorldAtlasPosition(where, a, b)
end

-- Makes a townsfolk node from a data row, or nil for a spot off this map.
local function MakeNpcNode(row)
  local x, y = GetSpotAtlas(row[1], row[2], row[3])
  if not x then
    return nil
  end
  local kinds = {}
  for key in row[7]:gmatch("%S+") do
    kinds[key] = true
  end
  return { x = x, y = y, name = row[4], title = row[5], faction = row[6], kinds = kinds,
    sub = row[8], isTownsfolk = true }
end

-- Makes a dungeon entrance node from a data row, or nil for a spot off this map.
local function MakeDungeonNode(row)
  local x, y = GetSpotAtlas(row[1], row[2], row[3])
  if not x then
    return nil
  end
  local isRaid = row[8] >= RAID_PLAYERS
  -- Points inside the instance (where its entrances lead, its creatures), from which the game
  -- gives its map ("north west north west ..."). The door is "" for an instance's only one (and
  -- in data built before doors).
  return { x = x, y = y, instanceMapID = row[4], name = row[5], minLevel = row[6],
    maxLevel = row[7], players = row[8], isRaid = isRaid, inside = row[9] or "",
    door = row[10] or "",
    atlas = isRaid and Jukahama.Style.Map.RAID_ATLAS or Jukahama.Style.Map.DUNGEON_ATLAS }
end

-- Makes a port node from a data row (its destinations are linked once all are made), or nil for
-- a spot off this map.
local function MakePortNode(row)
  local x, y = GetSpotAtlas(row[1], row[2], row[3])
  if not x then
    return nil
  end
  local icons = Jukahama.Style.Map.PORT_ICONS
  return { x = x, y = y, portKind = row[4], faction = row[5], to = row[6], isPort = true,
    atlas = icons[row[5]] or icons.N }
end

-- Links a door to its instance's other doors: its gap (yards to the nearest door made before
-- it, so it shows once zoomed in far enough to stand apart from them), and the instance's first
-- door, which stands for them all until then, the levels of all its doors.
local function LinkDoor(node)
  if node.door == "" then
    return
  end
  local first = firstDoors[node.instanceMapID]
  if not first then
    firstDoors[node.instanceMapID] = node
    node.doorNodes, node.gapYards = { node }, math.huge
    node.allMinLevel, node.allMaxLevel = node.minLevel, math.max(node.minLevel, node.maxLevel)
    return
  end
  local gap = math.huge
  for _, other in ipairs(first.doorNodes) do
    gap = math.min(gap, math.sqrt((other.x - node.x) ^ 2 + (other.y - node.y) ^ 2))
  end
  node.gapYards = gap
  first.gapYards = math.min(first.gapYards,
    math.sqrt((first.x - node.x) ^ 2 + (first.y - node.y) ^ 2))
  first.doorNodes[#first.doorNodes + 1] = node
  first.allMinLevel = math.min(first.allMinLevel, node.minLevel)
  first.allMaxLevel = math.max(first.allMaxLevel, node.maxLevel)
end

-- Makes the ports and links each to the ports it sails to.
local function BuildPorts(rows, buckets)
  for index, row in ipairs(rows or {}) do
    local node = MakePortNode(row)
    if node then
      portNodes[index] = node
      ns.PointLayer:AddNode(buckets, node)
      allNodes[#allNodes + 1] = node
    end
  end
  for _, node in pairs(portNodes) do
    local destinations = {}
    for index in node.to:gmatch("%d+") do
      destinations[#destinations + 1] = portNodes[tonumber(index)]
    end
    node.destinations = destinations
  end
end

-- Makes the nodes from the data until the deadline (or all at once without one), then hands them
-- to the layers. Returns true once all are made.
local function Build(deadline)
  if isBuilt then
    return true
  end
  local data = MapGenData and MapGenData.places
  if not data then
    Jukahama:Debug("Map: the data addon has no Places.lua; no townsfolk or dungeons")
    isBuilt = true
    return true
  end
  if not nextNpc then
    nextNpc, nextDungeon = 1, 1
    npcBuckets, dungeonBuckets = ns.PointLayer:NewBuckets(), ns.PointLayer:NewBuckets()
  end
  local npcs, dungeons = data.npcs, data.dungeons
  while nextNpc <= #npcs do
    if deadline and debugprofilestop() > deadline then
      return false
    end
    local node = MakeNpcNode(npcs[nextNpc])
    if node then
      ns.PointLayer:AddNode(npcBuckets, node)
      allNodes[#allNodes + 1] = node
    end
    nextNpc = nextNpc + 1
  end
  local portBuckets = ns.PointLayer:NewBuckets()
  BuildPorts(data.ports, portBuckets)
  portLayer:SetBuckets(portBuckets)
  while nextDungeon <= #dungeons do
    local node = MakeDungeonNode(dungeons[nextDungeon])
    if node then
      LinkDoor(node)
      ns.PointLayer:AddNode(dungeonBuckets, node)
      allNodes[#allNodes + 1] = node
    end
    nextDungeon = nextDungeon + 1
  end
  townsfolkLayer:SetBuckets(npcBuckets)
  dungeonLayer:SetBuckets(dungeonBuckets)
  npcBuckets, dungeonBuckets, isBuilt = nil, nil, true
  wipe(firstDoors)
  return true
end

-- True when the legend shows a townsfolk node at this zoom (the place a search picked always
-- shows), choosing its icon from the first of its kinds shown: a kind shows while the map is
-- zoomed in within its group's limit (db.hideZoom).
local function IsTownsfolkShown(node, yardsPerPixel)
  local shown = Module.db.legend
  local isFocus = node == focusNode
  if not isFocus then
    if node.faction ~= NEUTRAL and node.faction ~= playerFaction then
      return false
    end
    if node.kinds.classTrainers and node.sub ~= playerClass
        and not shown[Places.OTHER_CLASSES_KEY] then
      return false
    end
  end
  local icons = Jukahama.Style.Map.PLACE_ICONS
  for _, kind in ipairs(kindOrder) do
    if node.kinds[kind.key] and (isFocus or shown[kind.key]
        and yardsPerPixel <= kind.zoomLimit) then
      local icon = icons[kind.key]
      node.atlas, node.texture = icon.atlas, icon.texture
      node.texCoord = icon.texture and Jukahama.Style.Map.ICON_TEXCOORD or nil
      return true
    end
  end
  return false
end

-- True when the legend shows ports and this one is the player's faction's (or neutral), or it was
-- picked in a search.
local function IsPortShown(node)
  if node == focusNode then
    return true
  end
  local shown = Module.db.legend
  return shown[Places.PORTS_KEY] and (node.faction == NEUTRAL or node.faction == playerFaction)
end

-- Returns where a port sails to, for its tooltip and the search.
local function GetDestinationText(node)
  local names = {}
  for _, destination in ipairs(node.destinations) do
    names[#names + 1] = GetZoneName(destination) or L["Unknown"]
  end
  return table.concat(names, L["; "])
end

-- Names a port, where it is and where it sails to, in a tooltip.
local function OnPortEnter(button, node)
  ns.SetTooltipOwner(button)
  GameTooltip:SetText(PORT_NAMES[node.portKind] or node.portKind)
  local zone = GetZoneName(node)
  if zone then
    GameTooltip:AddLine(zone, GRAY_FONT_COLOR:GetRGB())
  end
  if #node.destinations > 0 then
    GameTooltip:AddLine(L["To: %s"]:format(GetDestinationText(node)), 1, 1, 1, true)
    GameTooltip:AddLine(L["Click: show where it sails to"], GREEN_FONT_COLOR:GetRGB())
  end
  GameTooltip:Show()
end

-- A click on a port shows the first port it sails to.
local function OnPortClick(_, node)
  local destination = node.destinations[1]
  if destination then
    C_Sound.PlaySound(Jukahama.Style.ClickSounds.ON)
    Module:ShowAtlasArea(destination.x, destination.y, Jukahama.Style.Map.SEARCH_POINT_YARDS)
  end
end

-- True when the legend shows dungeon entrances, or this one was picked in a search. Of an
-- instance's doors, each shows once the zoom sets it an icon apart from the doors before it; the
-- first always shows, noting whether it stands for doors not shown yet (for its tooltip).
local function IsDungeonShown(node, yardsPerPixel)
  if node == focusNode then
    return true
  end
  if not Module.db.legend[Places.DUNGEONS.key] then
    return false
  end
  local isApart = not node.gapYards
    or yardsPerPixel * Module.db.iconSizes.places <= node.gapYards
  if node.doorNodes then
    node.isForAll = not isApart
    return true
  end
  return isApart
end

-- Names a townsfolk node, what it offers and where, in a tooltip.
local function OnTownsfolkEnter(button, node)
  ns.SetTooltipOwner(button)
  if node.name == "" then
    GameTooltip:SetText(L["Mailbox"])
  else
    GameTooltip:SetText(node.name)
    if node.title ~= "" then
      GameTooltip:AddLine(node.title, GRAY_FONT_COLOR:GetRGB())
    end
    GameTooltip:AddLine(GetOfferText(node), 1, 1, 1, true)
  end
  local zone = GetZoneName(node)
  if zone then
    GameTooltip:AddLine(zone, GRAY_FONT_COLOR:GetRGB())
  end
  GameTooltip:Show()
end

-- Names a dungeon entrance, its levels and size, in a tooltip (an instance's first door standing
-- for them all: the instance and the levels of all its doors).
local function OnDungeonEnter(button, node)
  ns.SetTooltipOwner(button)
  local isForAll = node.isForAll and node ~= focusNode
  GameTooltip:SetText(GetDungeonName(node, isForAll))
  if node.minLevel > 0 then
    local minLevel = isForAll and node.allMinLevel or node.minLevel
    local maxLevel = isForAll and node.allMaxLevel or math.max(node.minLevel, node.maxLevel)
    GameTooltip:AddLine(L["Level %d-%d"]:format(minLevel, maxLevel), 1, 1, 1)
  end
  if node.players > 0 then
    GameTooltip:AddLine((node.isRaid and L["Raid (%d players)"] or L["Dungeon (%d players)"])
      :format(node.players), 1, 1, 1)
  end
  GameTooltip:AddLine(L["Click: open its map"], GREEN_FONT_COLOR:GetRGB())
  GameTooltip:Show()
end

-- A left-click on a dungeon entrance opens the dungeon's own map in the map window.
local function OnDungeonClick(_, node, mouseButton)
  if mouseButton == "LeftButton" then
    C_Sound.PlaySound(Jukahama.Style.ClickSounds.ON)
    Module:OpenDungeonMap(node)
  end
end

-- Returns a dungeon entrance's name (the game's own for its instance, else the data's).
function Places:GetDungeonName(node)
  return GetDungeonName(node)
end

-- Returns the dungeon entrance of an instance (its map table ID): the door named (a wing's name
-- after the colon) when it has one, else its first; nil when there is none.
function Places:GetDungeonEntrance(instanceMapID, door)
  Build()
  local first
  for _, node in ipairs(allNodes) do
    if node.instanceMapID == instanceMapID and not node.isTownsfolk and not node.isPort then
      if node.door == door then
        return node
      end
      first = first or node
    end
  end
  return first
end

-- Returns the atlas point of an instance's entrance (its map table ID; of one door, a wing's
-- name after the colon, when given and the data has it, else its first) and whether it is a raid,
-- straight from the data (no places are built, so it is cheap before the map has opened); nil
-- when the data has none.
function Places:FindDungeonSpot(instanceMapID, door)
  local data = MapGenData and MapGenData.places
  local rows = data and data.dungeons or {}
  local hasDoor = false
  for _, row in ipairs(rows) do
    if row[4] == instanceMapID and row[10] == door then
      hasDoor = true
      break
    end
  end
  for _, row in ipairs(rows) do
    if row[4] == instanceMapID and (not hasDoor or row[10] == door) then
      local x, y = GetSpotAtlas(row[1], row[2], row[3])
      if x then
        return x, y, row[8] >= RAID_PLAYERS
      end
    end
  end
end

-- True while the places are still being made or placed.
function Places:IsPending()
  return not isBuilt or townsfolkLayer:IsPending() or dungeonLayer:IsPending()
    or portLayer:IsPending()
end

-- True when the data has ports, so the game's own map links are not shown as well.
function Places:HasPorts()
  local data = MapGenData and MapGenData.places
  return data ~= nil and data.ports ~= nil and #data.ports > 0
end

-- Makes the places within the frame budget, and shows those the legend allows, until deadline (a
-- debugprofilestop time).
function Places:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  if not Build(deadline) then
    return
  end
  portLayer:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  dungeonLayer:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  townsfolkLayer:Draw(camX, camY, yardsPerPixel, width, height, deadline)
end

-- Shows each kind as the legend says, from the next Draw. Each townsfolk kind notes its group's
-- zoom limit, as the townsfolk are checked against it for every node on every zoom.
function Places:ApplySettings()
  for _, kind in ipairs(kindOrder) do
    kind.zoomLimit = Module:GetZoomLimit(kind.group)
  end
  townsfolkLayer:SetMaxYardsPerPixel(math.max(Module:GetZoomLimit("townsfolk"),
    Module:GetZoomLimit("trainers"), Module:GetZoomLimit("vendors")))
  dungeonLayer:SetMaxYardsPerPixel(Module:GetZoomLimit("dungeons"))
  portLayer:SetMaxYardsPerPixel(Module:GetZoomLimit("travel"))
  townsfolkLayer:Refresh()
  dungeonLayer:Refresh()
  portLayer:Refresh()
end

-- Resizes every place's icon.
function Places:SetSize(size)
  townsfolkLayer:SetSize(size)
  dungeonLayer:SetSize(size)
  portLayer:SetSize(size)
end

-- Shows a place a search picked, whatever the legend says, until another is picked.
function Places:Focus(node)
  focusNode = node
  self:ApplySettings()
end

-- Returns a new list of search entries ({ name, searchName, x, y, width, height, node }), one per
-- townsfolk and dungeon entrance. Each is found by its name, title, kinds and zone.
function Places:GetSearchEntries()
  Build()
  local yards = Jukahama.Style.Map.SEARCH_POINT_YARDS
  local entries = {}
  for _, node in ipairs(allNodes) do
    local name, words
    if node.isTownsfolk then
      name = node.name == "" and L["Mailbox"] or node.name
      if node.title ~= "" then
        name = L["%s <%s>"]:format(name, node.title)
      end
      words = GetOfferText(node)
    elseif node.isPort then
      name = PORT_NAMES[node.portKind] or node.portKind
      words = L["Port"] .. " " .. GetDestinationText(node)
    else
      name = GetDungeonName(node)
      words = node.isRaid and L["Raid"] or L["Dungeon"]
    end
    local zone = GetZoneName(node)
    local shown = zone and L["%s, %s"]:format(name, zone) or name
    entries[#entries + 1] = { name = shown, searchName = (shown .. " " .. words):lower(),
      x = node.x, y = node.y, width = yards, height = yards, node = node, isPoint = true }
  end
  return entries
end

-- Creates the places' layers on the map, below other addons' icons.
function Places:Create(parent)
  IndexKinds()
  playerFaction = FACTION_LETTERS[UnitFactionGroup("player")] or NEUTRAL
  playerClass = select(2, UnitClass("player"))
  local metrics = Jukahama.Style.Map
  local size = Module.db.iconSizes.places
  -- The townsfolk's kinds each hide at their own group's zoom, so they are listed per zoom.
  townsfolkLayer = ns.PointLayer:Create(parent, metrics.FRAME_LEVELS.PLACES, {
    size = size, isShown = IsTownsfolkShown, onEnter = OnTownsfolkEnter, hasZoomLimits = true,
  })
  -- An instance's doors show apart as the zoom allows, so they are listed per zoom.
  dungeonLayer = ns.PointLayer:Create(parent, metrics.FRAME_LEVELS.PLACES, {
    size = size, isShown = IsDungeonShown, onEnter = OnDungeonEnter, onClick = OnDungeonClick,
    hasZoomLimits = true,
  })
  portLayer = ns.PointLayer:Create(parent, metrics.FRAME_LEVELS.PLACES, {
    size = size, isShown = IsPortShown, onEnter = OnPortEnter, onClick = OnPortClick,
  })
  self:ApplySettings()
end
