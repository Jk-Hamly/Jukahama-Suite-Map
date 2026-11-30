local addonName, ns = ...
local Jukahama = Jukahama

local GameTooltip = GameTooltip
local UnitName = UnitName

-- The player's party or raid members on the map: a class-coloured blip each, named in a tooltip
-- while the cursor is over it.
local Group = {}
ns.Group = Group

local overlay
-- Group unit tokens other than the player, and a blip for each; both only ever grow.
local units, blips = {}, {}
local memberCount = 0
-- The blips under the cursor as a bit mask, so the tooltip is only rebuilt when that changes.
local hoveredMask = 0

-- Sets the frame the blips are drawn on.
function Group:Create(parent)
  overlay = parent
end

-- Returns blip number index, made the first time the group is that large.
local function GetBlip(index)
  local blip = blips[index]
  if not blip then
    local Style = Jukahama.Style
    blip = overlay:CreateTexture(nil, "OVERLAY")
    blip:SetAtlas(Style.Atlases.GROUP_MEMBER)
    local size = ns.module.db.iconSizes.groupMembers
    blip:SetSize(size, size)
    blips[index] = blip
  end
  return blip
end

-- Lists the group's members and tints their blips by class. A plain function, as it is also
-- the GROUP_ROSTER_UPDATE handler.
function Group.UpdateRoster()
  local prefix, total = "party", GetNumGroupMembers() - 1
  if IsInRaid() then
    -- Raid units include the player, who is skipped below.
    prefix, total = "raid", GetNumGroupMembers()
  end
  memberCount = 0
  for i = 1, total do
    local unit = prefix .. i
    if not UnitIsUnit(unit, "player") then
      memberCount = memberCount + 1
      units[memberCount] = unit
      local blip = GetBlip(memberCount)
      local classFile = UnitClassBase(unit)
      if classFile then
        blip:SetVertexColor(C_ClassColor.GetClassColor(classFile):GetRGB())
      else
        blip:SetVertexColor(1, 1, 1)
      end
    end
  end
  for i = memberCount + 1, #blips do
    blips[i]:Hide()
  end
  hoveredMask = -1
end

-- Resizes every blip, after the size setting changed.
function Group:SetBlipSize(size)
  for _, blip in ipairs(blips) do
    blip:SetSize(size, size)
  end
end

-- Places a unit's icon at its point (dx, dy pixels from the middle of a width x height map) or,
-- when that is off the map, on the map's edge where the line from the middle to it leaves, so the
-- icon points the way to its unit. Returns true when it is held on the edge.
function Group:PlaceUnitIcon(icon, dx, dy, width, height)
  local margin = icon:GetWidth() / 2 + ns.module.db.edgeIconInset
  local halfWidth, halfHeight = width / 2 - margin, height / 2 - margin
  local absX, absY = math.abs(dx), math.abs(dy)
  local isOffMap = absX > halfWidth or absY > halfHeight
  if isOffMap and halfWidth > 0 and halfHeight > 0 then
    -- Shrink the offset along its own line until the farther-out axis meets the edge.
    local scale = math.min(absX > 0 and halfWidth / absX or math.huge,
      absY > 0 and halfHeight / absY or math.huge)
    dx, dy = dx * scale, dy * scale
  end
  icon:ClearAllPoints()
  icon:SetPoint("CENTER", overlay, "TOPLEFT", width / 2 + dx, -(height / 2 + dy))
  icon:Show()
  return isOffMap
end

-- Places each member's blip for the camera (on the edge when off the map on show), hiding
-- members the map has no position for.
function Group:Update(camX, camY, yardsPerPixel, width, height)
  local Data = ns.Data
  for i = 1, memberCount do
    local blip = blips[i]
    local x, y = Data:GetUnitPosition(units[i])
    if x then
      self:PlaceUnitIcon(blip, (x - camX) / yardsPerPixel, (y - camY) / yardsPerPixel, width,
        height)
    else
      blip:Hide()
    end
  end
end

-- Names the members under the cursor in a tooltip owned by owner.
function Group:UpdateTooltip(owner)
  local mask = 0
  for i = 1, memberCount do
    if blips[i]:IsShown() and blips[i]:IsMouseOver() then
      mask = mask + 2 ^ (i - 1)
    end
  end
  if mask == hoveredMask then
    return
  end
  hoveredMask = mask
  if mask == 0 then
    self:HideTooltip(owner)
    return
  end
  GameTooltip:SetOwner(owner, "ANCHOR_CURSOR")
  for i = 1, memberCount do
    local blip = blips[i]
    if blip:IsShown() and blip:IsMouseOver() then
      local r, g, b = blip:GetVertexColor()
      GameTooltip:AddLine((UnitName(units[i])), r, g, b)
    end
  end
  GameTooltip:Show()
end

-- Hides the members' tooltip if owner still has it.
function Group:HideTooltip(owner)
  hoveredMask = 0
  if GameTooltip:IsOwned(owner) then
    GameTooltip:Hide()
  end
end
