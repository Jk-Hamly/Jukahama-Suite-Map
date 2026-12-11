local addonName, ns = ...

-- Panels docked beside the map (the dungeons, the quest log): one
-- at a time, sliding out from under the map window's right edge as they open and back in as they
-- close, the window moving aside to make room (shiftForPanels), cut off at the window's edge so
-- the map always draws over them.
local Module = ns.map

-- The panel docked beside the map (the dungeons, the quest
-- log): one at a time; the panels whose closing is followed; how far the window has moved left to
-- make room for the docked one (shiftForPanels), given back as it closes, where its slide aside
-- started and where it ends; the frame running the panel's slides out from under the window and
-- back in, how far the panel stands out (0 to 1), where the slide started and ends, the time spent
-- on it (0 to 1), and whether it slides back in to close; and true while a panel is closed to make
-- way for another.
local dockedPanel
local followedPanels = {}
-- What a docked panel is drawn in: everything right of the window's edge, so nothing of a panel
-- (its text, its buttons, at frame levels above the window's) ever shows over the map as it
-- slides out from under it or back in.
local dockClip
local panelShift, shiftStart, shiftGoal = 0, 0, 0
local dockSlider
local slideShare, slideFrom, slideTo, slideTime = 1, 1, 1, 1
local isClosingPanel = false
local isReplacingPanel = false

-- Moves the window left by shift (right when negative), keeping its own anchor.
local function ShiftWindow(shift)
  local window = Module.window
  local point, relativeTo, relativePoint, x, y = window:GetPoint(1)
  window:SetPoint(point, relativeTo, relativePoint, x - shift, y)
end

-- Places the docked panel share (0 to 1) of the way out from under the window's right edge, and
-- the window that share of the way aside.
local function PlaceDocked(share)
  local window = Module.window
  local overlap = ns.Style.Map.DOCK_OVERLAP
  local x = -overlap - (1 - share) * (dockedPanel:GetWidth() - overlap)
  dockedPanel:SetPoint("TOPLEFT", window, "TOPRIGHT", x, 0)
  dockedPanel:SetPoint("BOTTOMLEFT", window, "BOTTOMRIGHT", x, 0)
  local shift = shiftStart + (shiftGoal - shiftStart) * share
  ShiftWindow(shift - panelShift)
  panelShift = shift
end

-- Slides the docked panel out (slowing as it nears its place) or back in under the window
-- (gathering speed, as it closes); stops once there, hiding a closed panel.
local function OnDockSlideUpdate(_, elapsed)
  slideTime = math.min(1, slideTime + elapsed / ns.Style.Map.DOCK_SLIDE_SECONDS)
  local eased = isClosingPanel and slideTime ^ 3 or 1 - (1 - slideTime) ^ 3
  slideShare = slideFrom + (slideTo - slideFrom) * eased
  PlaceDocked(slideShare)
  if slideTime >= 1 then
    dockSlider:SetScript("OnUpdate", nil)
    if isClosingPanel then
      isClosingPanel = false
      dockedPanel:Hide()
    end
  end
end

-- Starts the docked panel's slide from where it stands to share (1: out, 0: under the window).
local function StartDockSlide(share)
  slideFrom, slideTo, slideTime = slideShare, share, 0
  dockSlider:SetScript("OnUpdate", OnDockSlideUpdate)
end

-- A docked panel closed: the window moves back where it was before making room for it, unless
-- another panel takes its place.
local function OnDockedPanelHide(panel)
  if panel ~= dockedPanel or isReplacingPanel then
    return
  end
  dockSlider:SetScript("OnUpdate", nil)
  slideShare, isClosingPanel = 1, false
  if panelShift ~= 0 then
    ShiftWindow(-panelShift)
  end
  panelShift, shiftStart, shiftGoal = 0, 0, 0
end
-- Docks a panel shown beside the map (the dungeons, the quest
-- log) to the window's right edge, as tall as the window, and shows it, moving the window left to
-- make room (shiftForPanels); the one docked before closes, so only one sits there at a time. It
-- becomes a child of the window (in dockClip), closed with it, and stands a little in under the
-- window's edge, cut off there, so its frame's corners never show beside the window's border.
function Module:DockPanel(panel)
  if dockedPanel and dockedPanel ~= panel then
    -- The window stays aside for the panel taking its place.
    isReplacingPanel = true
    dockedPanel:Hide()
    isReplacingPanel = false
    isClosingPanel, slideShare = false, 1
  end
  -- Docked again while sliding back in: it slides out again from where it is.
  if isClosingPanel and panel == dockedPanel then
    isClosingPanel = false
    StartDockSlide(1)
    return
  end
  local window = self.window
  local isOpening = not panel:IsShown()
  dockedPanel = panel
  if not dockClip then
    dockSlider = CreateFrame("Frame", nil, window)
    -- Dragged while moved for a docked panel: where it was dropped is where it stays.
    window.titleBar:HookScript("OnDragStop", function()
      panelShift, shiftStart, shiftGoal = 0, 0, 0
    end)
    dockClip = CreateFrame("Frame", nil, window)
    dockClip:SetClipsChildren(true)
    dockClip:SetPoint("TOPLEFT", window, "TOPRIGHT")
    dockClip:SetPoint("BOTTOMLEFT", window, "BOTTOMRIGHT")
  end
  -- As wide as the screen, so nothing the panel puts beside itself (the journal's side tabs) is
  -- cut off: a width, not an anchor to UIParent, which joins the window to UIParent's anchor
  -- family and can be refused ("anchor family connection").
  dockClip:SetWidth(UIParent:GetWidth() * UIParent:GetEffectiveScale()
    / dockClip:GetEffectiveScale())
  if panel:GetParent() ~= dockClip then
    panel:SetParent(dockClip)
  end
  -- Under the window: a frame level below it (a child is drawn over its parent by default).
  dockClip:SetFrameLevel(math.max(0, window:GetFrameLevel() - 1))
  panel:SetFrameLevel(dockClip:GetFrameLevel())
  panel:ClearAllPoints()
  ns.Style:RegisterPopup(panel)
  if not followedPanels[panel] then
    followedPanels[panel] = true
    panel:HookScript("OnHide", OnDockedPanelHide)
  end
  if not isOpening then
    dockSlider:SetScript("OnUpdate", nil)
    slideShare = 1
    PlaceDocked(1)
    return
  end
  -- Makes room for the panel: the window moves left by a share of the panel's width, no further
  -- than the screen's left edge (where it already stands counts), as the panel slides out.
  local metrics = ns.Style.Map
  shiftStart, shiftGoal = panelShift, 0
  if self.db.shiftForPanels then
    shiftGoal = math.max(0, math.min((panel:GetWidth() - metrics.DOCK_OVERLAP)
      * metrics.DOCK_SHIFT_SHARE, panelShift + (window:GetLeft() or 0)))
  end
  slideShare = 0
  PlaceDocked(0)
  panel:Show()
  StartDockSlide(1)
end

-- True while panel slides back in under the window to close: still shown, but on its way out.
function Module:IsPanelClosing(panel)
  return isClosingPanel and panel == dockedPanel
end

-- Closes a panel docked beside the map: it slides back in under the window (the window moving
-- back with it) and hides once there. A panel not docked, or with the map hidden, just hides.
function Module:ClosePanel(panel)
  if panel ~= dockedPanel or not panel:IsVisible() then
    panel:Hide()
    return
  end
  if isClosingPanel then
    return
  end
  isClosingPanel = true
  -- The window ends back where it stood before the panel (no shift with the panel all in).
  shiftGoal, shiftStart = slideShare > 0 and panelShift / slideShare or 0, 0
  StartDockSlide(0)
end
