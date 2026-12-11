local addonName, ns = ...

local L = ns.L
local Module = ns.questLog

-- Registers the quest log's page with the core options window.
function Module:RegisterOptionsPage()
  local Options = ns.Options

  -- Builds the page the first time it is shown.
  local function BuildPage(panel)
    local layout = Options:CreateLayout(panel)
    Options:AddHeading(layout, L["Quest Log"], "HEADING")
    Options:AddDescription(layout, L["Your quests grouped by zone, with a map of where each one "
      .. "takes you. It opens with the quest log key."])
    Options:AddHeading(layout, L["Position"], "HEADER")
    Options:AddButton(layout, L["Reset window position"], function()
      self:ResetLayout()
    end, L["Puts the window back in the middle of the screen at its first size."])
  end

  Options:RegisterPage(self.name, L["Quest Log"], BuildPage,
    ns.Style.Options.NAV_ICONS.questLog)
end
