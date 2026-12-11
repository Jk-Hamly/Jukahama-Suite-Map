local addonName, ns = ...

local L = ns.L

-- A drawer on the map holding the buttons other addons put on Blizzard's world map (Questie's and
-- RareScanner's, through the Krowi world map buttons library; ForeverDungeonJournal's), so their
-- functions are reached from this map. While the map is open, each such button is borrowed:
-- re-parented into the drawer, put back in its cell whenever its addon anchors it again, and
-- handed back to Blizzard's map with its own parent, anchors, strata and level as the map closes
-- (CLAUDE.md section 3 exception). Only addons' buttons are taken: never a Blizzard frame (its
-- overlay buttons, its named frames, anything protected) and never a search or text box.
local Drawer = {}
ns.AddonDrawer = Drawer

local panel, launcher
-- The borrowed buttons in drawer order, and each one's own place: { parent, points, strata,
-- level, scale }.
local borrowed, saved = {}, {}
-- True while this file anchors a borrowed button, so its SetPoint hook leaves that alone.
local isPlacing = false
local hookedButtons = {}

-- The set GetBlizzardFrames made, kept until Blizzard's map opens (it may add frames then).
local blizzardFramesCache

-- Returns the set of frames Blizzard's map code owns: its overlay frames, and the frames it keeps
-- as fields (BorderFrame, NavBar...). Walking the map's fields is slow, so the set is kept.
local function GetBlizzardFrames()
  if blizzardFramesCache then
    return blizzardFramesCache
  end
  local frames = {}
  for _, overlay in ipairs(WorldMapFrame.overlayFrames or {}) do
    frames[overlay] = true
  end
  for _, owner in ipairs({ WorldMapFrame, WorldMapFrame.ScrollContainer }) do
    for _, value in pairs(owner) do
      if type(value) == "table" then
        frames[value] = true
      end
    end
  end
  blizzardFramesCache = frames
  return frames
end

-- The shared library Questie's and RareScanner's map buttons are made with.
local KROWI_LIBRARY = "Krowi_WorldMapButtons-1.4"

-- Returns the frames that may be addons' buttons on Blizzard's map, each once: the children of
-- the map and of its scroll container (the Krowi library parents its buttons to either, by which
-- addon loaded it first), and the library's own list of buttons.
local function GetCandidates()
  local candidates, seen = {}, {}
  local function Add(frame)
    if type(frame) == "table" and not seen[frame] and type(frame.IsObjectType) == "function" then
      seen[frame] = true
      candidates[#candidates + 1] = frame
    end
  end
  for _, frame in ipairs({ WorldMapFrame:GetChildren() }) do
    Add(frame)
  end
  if WorldMapFrame.ScrollContainer then
    for _, frame in ipairs({ WorldMapFrame.ScrollContainer:GetChildren() }) do
      Add(frame)
    end
  end
  local libStub = _G.LibStub
  local krowi = libStub and libStub(KROWI_LIBRARY, true)
  if krowi and type(krowi.Buttons) == "table" then
    for _, frame in ipairs(krowi.Buttons) do
      Add(frame)
    end
  end
  return candidates
end

-- True for a frame Blizzard's map code owns.
local function IsBlizzardFrame(frame, blizzardFrames)
  if blizzardFrames[frame] then
    return true
  end
  local name = frame:GetName()
  -- Blizzard's frames get their globals from secure code; an addon's never do.
  return name ~= nil and issecurevariable(name)
end

-- Returns true for another addon's button on Blizzard's map that the drawer should borrow, else
-- false and why not (for /jmap debug), or nothing for frames that are no buttons at all.
local function IsAddonButton(frame, blizzardFrames)
  local objectType = frame:GetObjectType()
  if frame == panel or objectType ~= "Button" and objectType ~= "DropdownButton" then
    return false
  end
  if frame:IsForbidden() or frame:IsProtected() then
    return false, "protected"
  end
  if IsBlizzardFrame(frame, blizzardFrames) then
    return false
  end
  if not frame:IsShown() then
    return false, "hidden by its addon"
  end
  return true
end

-- Anchors a borrowed button in its cell of the drawer.
local function Place(button, index)
  local metrics = ns.Style.Map
  local columns = metrics.ADDON_DRAWER_COLUMNS
  local column, row = (index - 1) % columns, math.floor((index - 1) / columns)
  local cell = metrics.ADDON_DRAWER_CELL_SIZE
  isPlacing = true
  button:ClearAllPoints()
  button:SetPoint("CENTER", panel, "TOPLEFT", metrics.SEARCH_PADDING + (column + 0.5) * cell,
    -(metrics.SEARCH_PADDING + (row + 0.5) * cell))
  isPlacing = false
end

-- An addon anchored one of the borrowed buttons (Krowi's library does on every map change of
-- Blizzard's map): back into its cell.
local function OnBorrowedSetPoint(button)
  if isPlacing or not saved[button] then
    return
  end
  for index, other in ipairs(borrowed) do
    if other == button then
      Place(button, index)
      return
    end
  end
end

-- Notes where a button sits on Blizzard's map, to hand it back there.
local function Save(button)
  local points = {}
  for i = 1, button:GetNumPoints() do
    points[i] = { button:GetPoint(i) }
  end
  saved[button] = { parent = button:GetParent(), points = points,
    strata = button:GetFrameStrata(), level = button:GetFrameLevel(), scale = button:GetScale() }
end

-- Sizes the drawer to its buttons, and shows its launcher only while it has some.
local function Layout()
  local metrics = ns.Style.Map
  local count = #borrowed
  local columns = math.min(count, metrics.ADDON_DRAWER_COLUMNS)
  local rows = math.ceil(count / metrics.ADDON_DRAWER_COLUMNS)
  local cell = metrics.ADDON_DRAWER_CELL_SIZE
  panel:SetSize(metrics.SEARCH_PADDING * 2 + math.max(1, columns) * cell,
    metrics.SEARCH_PADDING * 2 + math.max(1, rows) * cell)
  launcher:SetShown(count > 0)
  if count == 0 then
    panel:Hide()
  end
end

-- Borrows every addon button now on Blizzard's map, as this map opens.
function Drawer:Borrow()
  if #borrowed > 0 or WorldMapFrame:IsShown() then
    return
  end
  local blizzardFrames = GetBlizzardFrames()
  for _, frame in ipairs(GetCandidates()) do
    local isTaken, whyNot = IsAddonButton(frame, blizzardFrames)
    if whyNot then
      ns:Debug(("Map: the drawer left %s (%s)"):format(frame:GetDebugName(), whyNot))
    end
    if isTaken then
      ns:Debug(("Map: the drawer took %s"):format(frame:GetDebugName()))
      Save(frame)
      borrowed[#borrowed + 1] = frame
      if not hookedButtons[frame] then
        hookedButtons[frame] = true
        hooksecurefunc(frame, "SetPoint", OnBorrowedSetPoint)
      end
      frame:SetParent(panel)
      frame:SetFrameStrata(panel:GetFrameStrata())
      frame:SetFrameLevel(panel:GetFrameLevel() + 1)
      frame:SetScale(1)
      Place(frame, #borrowed)
    end
  end
  Layout()
end

-- Hands every borrowed button back to Blizzard's map, as this map closes or Blizzard's opens.
function Drawer:Return()
  for _, button in ipairs(borrowed) do
    local place = saved[button]
    saved[button] = nil
    button:SetParent(place.parent)
    button:SetFrameStrata(place.strata)
    button:SetFrameLevel(place.level)
    button:SetScale(place.scale)
    isPlacing = true
    button:ClearAllPoints()
    for _, point in ipairs(place.points) do
      button:SetPoint(unpack(point))
    end
    isPlacing = false
  end
  wipe(borrowed)
  Layout()
end

-- Opens or closes the drawer, with the on and off click sounds.
local function OnLauncherClick()
  local isShown = not panel:IsShown()
  -- One menu open on the map at a time: opening this closes any other.
  if isShown then
    ns.Style:ClosePopupsIn(panel:GetParent())
  end
  panel:SetShown(isShown)
  local sounds = ns.Style.ClickSounds
  C_Sound.PlaySound(isShown and sounds.ON or sounds.OFF)
end

-- Creates the drawer, left of its launcher and growing upward from the launcher's foot (the
-- launcher sits low on the map), and the launcher (made by makeButton, the map's round button
-- factory, below anchor; the map may move it). getMapID() returns the game's map for the zone
-- the map shows. Returns the launcher.
function Drawer:Create(parent, anchor, makeButton, getMapID)
  launcher = makeButton(ns.Style.Map.ADDON_DRAWER_ICON, L["Other addons' map buttons"],
    anchor)
  launcher:SetScript("OnClick", OnLauncherClick)
  panel = CreateFrame("Frame", nil, parent, ns.Style.Templates.FLOATING_PANEL)
  panel:SetPoint("BOTTOMRIGHT", launcher, "BOTTOMLEFT", -ns.Style.Layout.SPACING, 0)
  -- Closed with the map.
  ns.Style:RegisterPopup(panel)
  panel:SetFrameLevel(launcher:GetFrameLevel() + ns.Style.Map.PANEL_LEVEL_OFFSET)
  -- Clicks on the drawer must not start a pan of the map below.
  panel:EnableMouse(true)
  panel:Hide()
  -- Left open with the pointer away, it closes by itself.
  ns.Style:AutoClose(panel, launcher)
  -- Borrowed buttons ask their parent which map is shown, as Blizzard's map answers it
  -- (RareScanner's builds its menu and zone filters for it): the zone this map shows.
  function panel:GetMapID()
    return getMapID()
  end
  -- Blizzard's map opening (the quest log, another addon) gets its buttons back at once.
  WorldMapFrame:HookScript("OnShow", function()
    blizzardFramesCache = nil
    Drawer:Return()
  end)
  Layout()
  return launcher
end
