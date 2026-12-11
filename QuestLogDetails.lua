local addonName, ns = ...

-- The selected quest's details on the window's right: the location card across the top, then
-- the quest's text, objectives, timer, required money, group size, description and rewards, drawn
-- by Blizzard's own QuestInfo (the quest log template its pop-up quest window uses), so they look
-- and behave as in the default quest log. The text sits on Blizzard's quest parchment, framed
-- like the card.
local Details = {}
ns.QuestDetails = Details

local frame, card, box, border, page, scrollFrame, scrollChild
-- Blizzard's quest log template, with the text as wide as this pane.
local template
local shownQuestID

-- Sizes the scrolling area to the quest's details; QuestInfo ends every page with its spacer.
local function FitScrollChild()
  local top, bottom = scrollChild:GetTop(), QuestInfoSpacerFrame:GetBottom()
  if top and bottom then
    scrollChild:SetHeight(math.max(1, top - bottom))
  end
end

-- Puts the parchment right under the location card, or at the top without one.
local function AnchorBox(hasCard)
  box:ClearAllPoints()
  if hasCard then
    box:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -ns.Style.Layout.SPACING)
  else
    box:SetPoint("TOPLEFT")
  end
  box:SetPoint("BOTTOMRIGHT")
end

-- Creates the details pane filling parent.
function Details:Create(parent)
  local Style = ns.Style
  local padding, spacing = Style.QuestLog.CARD_PADDING, Style.Layout.SPACING
  frame = CreateFrame("Frame", nil, parent)
  frame:SetAllPoints()

  card = ns.QuestCard:Create(frame)
  if card then
    card:SetPoint("TOPLEFT")
    card:SetPoint("TOPRIGHT")
  end

  -- The parchment's frame: the same border as the card, the page set inside it as the card's map.
  box = CreateFrame("Frame", nil, frame)
  border = CreateFrame("Frame", nil, box, Style.Templates.FLOATING_PANEL)
  border:SetAllPoints()
  page = CreateFrame("Frame", nil, box)
  -- Over the border's dark background, inside its edge.
  page:SetFrameLevel(border:GetFrameLevel() + 1)
  page:SetPoint("TOPLEFT", padding, -padding)
  page:SetPoint("BOTTOMRIGHT", -padding, padding)
  -- Blizzard's quest parchment, as on its own quest windows.
  page.parchment = page:CreateTexture(nil, "BACKGROUND", nil, -1)
  page.parchment:SetAllPoints()
  -- QuestInfo reads the quest and a background for quest-specific art from the frame two
  -- levels above its content (content, scroll frame, this page); that art goes over the parchment.
  page.SealMaterialBG = page:CreateTexture(nil, "BACKGROUND", nil, 0)
  page.SealMaterialBG:SetAllPoints()
  page.SealMaterialBG:Hide()

  -- The text keeps a margin from the parchment's edges; the scroll bar sits in the right one.
  scrollFrame, scrollChild = Style:CreateScrollFrame(page)
  scrollFrame:SetPoint("TOPLEFT", spacing, -spacing)
  scrollFrame:SetPoint("BOTTOMRIGHT", -Style.Layout.SCROLLBAR_GAP, spacing)
  AnchorBox(false)
  template = CopyTable(QUEST_TEMPLATE_LOG)
end

-- Shows a quest's details (nil: none), keeping the scroll position when it is the same quest.
function Details:ShowQuest(questID)
  page.questID = questID
  if not questID then
    shownQuestID = nil
    box:Hide()
    if card then
      card:Hide()
    end
    return
  end
  box:Show()
  AnchorBox(ns.QuestCard:ShowQuest(questID))
  -- QuestInfo shows the log's selected quest.
  C_QuestLog.SetSelectedQuest(questID)
  -- Before the window's first layout the pane has no width yet: Blizzard's own width until then.
  template.contentWidth = math.max(QUEST_TEMPLATE_LOG.contentWidth,
    scrollChild:GetWidth() - ns.Style.Layout.SPACING)
  -- The parchment follows the player's quest text contrast setting, as Blizzard's does, and
  -- QuestInfo then picks matching text colours for the parchment material.
  page.parchment:SetAtlas(QuestTextContrast.GetDefaultBackgroundAtlas())
  QuestInfo_Display(template, scrollChild, nil, ns.Style.QuestLog.TEXT_MATERIAL)
  FitScrollChild()
  -- Text sizes settle on the next frame; measure again then.
  C_Timer.After(0, FitScrollChild)
  if questID ~= shownQuestID then
    shownQuestID = questID
    scrollFrame:SetVerticalScroll(0)
  end
end

-- Sets the details on a page (isOn: beside the map: no frame or parchment of their own, the text
-- on the page itself) or in their own framed parchment (the quest log window); the location card
-- is on top in both.
function Details:SetOnPage(isOn)
  border:SetShown(not isOn)
  page.parchment:SetShown(not isOn)
end
