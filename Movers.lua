local addonName, ns = ...

local InCombatLockdown = InCombatLockdown

-- Places the addon's windows from their saved layouts, and lets the player drag and size them,
-- saving the result.
local Movers = {}
ns.Movers = Movers

-- frame -> layout table { isPlaced, point, relativePoint, x, y [, width, height] }
local layouts = {}
-- frame -> function that applies its layout, made once so the combat queue can dedupe it.
local applyFunctions = {}
-- handle or grip -> the frame it moves or sizes
local targets = {}
-- frame -> true while the player is moving or sizing it
local isMoving = {}

-- True when the frame cannot be touched until combat ends.
local function IsLocked(frame)
  return InCombatLockdown() and frame:IsProtected()
end

-- Limits value to [minimum, maximum]; a maximum of 0 means unbounded.
local function Clamp(value, minimum, maximum)
  if value < minimum then
    return minimum
  end
  if maximum > 0 and value > maximum then
    return maximum
  end
  return value
end

-- Anchors (and sizes, when the layout stores a size) a frame from its saved layout.
local function ApplyLayout(frame)
  local layout = layouts[frame]
  if not layout.isPlaced then
    return
  end
  frame:ClearAllPoints()
  frame:SetPoint(layout.point, UIParent, layout.relativePoint, layout.x, layout.y)
  if layout.width and layout.height then
    local minWidth, minHeight, maxWidth, maxHeight = frame:GetResizeBounds()
    frame:SetSize(Clamp(layout.width, minWidth, maxWidth),
      Clamp(layout.height, minHeight, maxHeight))
  end
end

-- Copies the frame's current anchor (and size) into its layout.
local function SaveLayout(frame)
  local layout = layouts[frame]
  local point, _, relativePoint, x, y = frame:GetPoint(1)
  layout.point, layout.relativePoint, layout.x, layout.y = point, relativePoint, x, y
  layout.isPlaced = true
  if layout.width and layout.height then
    layout.width, layout.height = frame:GetSize()
  end
end

-- Ends a move or resize and stores the result.
local function FinishMoving(frame)
  if not isMoving[frame] then
    return
  end
  isMoving[frame] = nil
  frame:StopMovingOrSizing()
  -- The layout is saved by us; keep the client's layout cache from restoring it as well.
  frame:SetUserPlaced(false)
  SaveLayout(frame)
end

-- Starts moving the target frame when its handle is dragged.
local function OnHandleDragStart(handle)
  local frame = targets[handle]
  if IsLocked(frame) then
    return
  end
  isMoving[frame] = true
  frame:StartMoving()
end

-- Stops moving when the handle drag ends.
local function OnHandleDragStop(handle)
  FinishMoving(targets[handle])
end

-- Starts resizing from the bottom-right corner on a left click.
local function OnGripMouseDown(grip, mouseButton)
  local frame = targets[grip]
  if mouseButton ~= "LeftButton" or IsLocked(frame) then
    return
  end
  isMoving[frame] = true
  frame:StartSizing("BOTTOMRIGHT")
end

-- Stops resizing when the grip is released.
local function OnGripMouseUp(grip)
  FinishMoving(targets[grip])
end

-- Closing a frame mid-drag would otherwise leave it stuck to the cursor.
local function OnTargetHide(frame)
  FinishMoving(frame)
end

-- Puts a frame under Movers' control and applies its layout.
function Movers:Register(frame, layout)
  if type(layout) ~= "table" or type(layout.isPlaced) ~= "boolean" then
    error("Jukahama Map: Movers:Register(frame, layout) needs a layout with boolean isPlaced", 2)
  end
  if not applyFunctions[frame] then
    applyFunctions[frame] = function()
      ApplyLayout(frame)
    end
    frame:HookScript("OnHide", OnTargetHide)
  end
  layouts[frame] = layout
  self:Apply(frame)
end

-- Re-applies a registered frame's layout, waiting for combat to end if the frame is protected.
function Movers:Apply(frame)
  if not layouts[frame] then
    error("Jukahama Map: Movers:Apply(frame) called for a frame that was never registered", 2)
  end
  if IsLocked(frame) then
    ns.Combat:Queue(applyFunctions[frame])
  else
    ApplyLayout(frame)
  end
end

-- Restores a registered frame's layout from a defaults table and applies it.
function Movers:Reset(frame, defaultLayout)
  local layout = layouts[frame]
  if not layout then
    error("Jukahama Map: Movers:Reset(frame) called for a frame that was never registered", 2)
  end
  for key, value in pairs(defaultLayout) do
    layout[key] = value
  end
  self:Apply(frame)
end

-- Lets the player drag a registered frame by a handle frame.
function Movers:AttachDragHandle(frame, handle)
  targets[handle] = frame
  frame:SetMovable(true)
  handle:EnableMouse(true)
  handle:RegisterForDrag("LeftButton")
  handle:SetScript("OnDragStart", OnHandleDragStart)
  handle:SetScript("OnDragStop", OnHandleDragStop)
end

-- Lets the player resize a registered frame with a grip; the layout must store a size.
function Movers:AttachResizeGrip(frame, grip)
  targets[grip] = frame
  frame:SetResizable(true)
  grip:SetScript("OnMouseDown", OnGripMouseDown)
  grip:SetScript("OnMouseUp", OnGripMouseUp)
end
