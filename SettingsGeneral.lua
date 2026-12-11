local addonName, ns = ...

local L = ns.L

-- The settings window's General page: which profile this character's settings come from (and
-- making, copying, resetting and deleting profiles), and debug messages and the debug log; and
-- its Credits page.

-- The page's controls that change with the profiles: the profile menus, and the buttons that ask
-- for a second click to confirm.
local controls = {}
-- The profile chosen in the copy and delete menus (nil: none chosen yet).
local duplicateFrom, deleteName

-- Says why a profile change did not happen, if it did not.
local function Report(isDone, reason)
  if not isDone and reason then
    ns:Print(reason)
  end
end

-- True when a profile of that name exists.
local function ProfileExists(name)
  for _, existing in ipairs(ns.Database:GetProfileNames()) do
    if existing == name then
      return true
    end
  end
  return false
end

-- Rebuilds the profile menus that are on show, after a profile was deleted (a profile change
-- rebuilds them through Options:RefreshPages).
local function RefreshProfileMenus()
  for _, dropdown in ipairs({ controls.profile, controls.duplicate, controls.delete }) do
    if dropdown:IsVisible() then
      dropdown:GenerateMenu()
    end
  end
end

-- Makes a button ask for a second click before it acts: the first click changes its label, and
-- a second one within Style.Options.CONFIRM_SECONDS runs action; otherwise it goes back.
local function MakeConfirmButton(button, label, action)
  local timer
  local function Restore()
    timer = nil
    button:SetText(label)
  end
  button:SetScript("OnClick", function()
    if timer then
      timer:Cancel()
      Restore()
      action()
    else
      button:SetText(L["Click again to confirm"])
      timer = C_Timer.NewTimer(ns.Style.Options.CONFIRM_SECONDS, Restore)
    end
  end)
  -- Leaving the page drops a half-made confirmation.
  button:HookScript("OnHide", function()
    if timer then
      timer:Cancel()
      Restore()
    end
  end)
end

-- Fills the profile menu: every profile, and this character's own one even before it exists;
-- picking one switches this character to it.
local function BuildProfileMenu(_, root)
  local Database = ns.Database
  local names = Database:GetProfileNames()
  local own = Database:GetCharacterKey()
  local hasOwn = false
  for _, name in ipairs(names) do
    hasOwn = hasOwn or name == own
  end
  if not hasOwn then
    names[#names + 1] = own
  end
  for _, name in ipairs(names) do
    local text = name
    if name == Database.DEFAULT_PROFILE then
      text = L["Default (shared)"]
    elseif name == own then
      text = L["%s (this character)"]:format(name)
    end
    root:CreateRadio(text, function(value)
      return Database:GetProfileName() == value
    end, function(value)
      Report(Database:SetProfile(value))
    end, name)
  end
end

-- Returns a menu builder listing the profiles, checking the one stored by choose: every one but
-- the current one (with withCurrent, that too) and, with withoutDefault, the default one. With
-- none to list it says so, rather than opening empty.
local function OtherProfilesMenu(isChosen, choose, withoutDefault, withCurrent)
  return function(_, root)
    local Database = ns.Database
    local current = Database:GetProfileName()
    local count = 0
    for _, name in ipairs(Database:GetProfileNames()) do
      if (withCurrent or name ~= current)
          and not (withoutDefault and name == Database.DEFAULT_PROFILE) then
        root:CreateRadio(name, isChosen, choose, name)
        count = count + 1
      end
    end
    if count == 0 then
      root:CreateTitle(L["No other profiles yet"])
    end
  end
end

-- Creates a profile from the name typed in, as a copy of the current one, and switches to it.
local function CreateNamedProfile()
  local box = controls.newName
  local name = strtrim(box:GetText())
  if name == "" then
    return
  end
  box:SetText("")
  box:ClearFocus()
  Report(ns.Database:SetProfile(name))
end

-- Builds the page the first time it is shown.
local function BuildPage(panel)
  local Options = ns.Options
  local Database = ns.Database
  local Style = ns.Style
  local layout = Options:CreateLayout(panel)
  Options:AddHeading(layout, L["General"], "HEADING")
  Options:AddDescription(layout, L["Settings for the whole addon: profiles, and finding "
    .. "problems."])

  Options:AddHeading(layout, L["Profile"], "HEADER")
  Options:AddDescription(layout, L["A profile holds every part's settings. Every character "
    .. "starts on the shared Default profile, so changing it changes all characters on it; a "
    .. "character can have a profile of its own, or share a named one with others."])
  controls.profile = Options:AddDropdown(layout, L["Current profile"], BuildProfileMenu,
    L["The profile this character's settings come from. Picking this character's own profile "
    .. "the first time makes it as a copy of the current one."])

  -- The text box's art reaches past its left edge: set it in so it lines up with the dropdowns.
  local inset = Style.Options.EDIT_BOX_ART_INSET
  local boxHolder = CreateFrame("Frame", nil, layout.panel)
  boxHolder:SetSize(Style.Options.DROPDOWN_WIDTH, Style.Toolbar.SEARCH_HEIGHT)
  controls.newName = Style:CreateEditBox(boxHolder, Style.Options.DROPDOWN_WIDTH - inset)
  controls.newName:SetPoint("LEFT", inset, 0)
  controls.newName:SetScript("OnEnterPressed", CreateNamedProfile)
  controls.newName:SetScript("OnEscapePressed", controls.newName.ClearFocus)
  local newTooltip = L["Type a name, then Create (or press Enter): a new profile, starting as a "
    .. "copy of the current one, which this character switches to and others can choose too."]
  Options:AddRow(layout, L["New profile"], boxHolder, newTooltip)
  Options:AddRowButton(boxHolder, L["Create"], CreateNamedProfile, newTooltip)

  local duplicateTooltip = L["Choose a profile, then Duplicate: a copy of it is made under a new "
    .. "name, which any character can then choose. This character's profile does not change."]
  controls.duplicate = Options:AddDropdown(layout, L["Duplicate profile"], OtherProfilesMenu(
    function(name) return duplicateFrom == name end,
    function(name) duplicateFrom = name end, false, true), duplicateTooltip)
  -- Shown until a profile is chosen, and again after the chosen one is gone.
  controls.duplicate:SetDefaultText(L["Choose a profile"])
  Options:AddRowButton(controls.duplicate, L["Duplicate"], function()
    if duplicateFrom and ProfileExists(duplicateFrom) then
      ns:Print(L["Made the profile %s."]:format(Database:DuplicateProfile(duplicateFrom)))
      RefreshProfileMenus()
    end
  end, duplicateTooltip)

  local deleteTooltip = L["Choose a profile, then Delete (click twice). Characters using it, "
    .. "this one too, go back to the Default profile, which cannot be deleted."]
  controls.delete = Options:AddDropdown(layout, L["Delete profile"], OtherProfilesMenu(
    function(name) return deleteName == name end,
    function(name) deleteName = name end, true, true), deleteTooltip)
  controls.delete:SetDefaultText(L["Choose a profile"])
  local delete = Options:AddRowButton(controls.delete, L["Delete"], nil, deleteTooltip)
  MakeConfirmButton(delete, L["Delete"], function()
    if deleteName and ProfileExists(deleteName) then
      -- The profile this character is on: back to Default first, then it can go.
      if deleteName == Database:GetProfileName() then
        local isDone, reason = Database:SetProfile(Database.DEFAULT_PROFILE)
        if not isDone then
          Report(isDone, reason)
          return
        end
      end
      Database:DeleteProfile(deleteName)
      if duplicateFrom == deleteName then
        duplicateFrom = nil
      end
      deleteName = nil
      RefreshProfileMenus()
    end
  end)

  -- No control to choose from: an empty one keeps the button in the buttons' column.
  local resetHolder = CreateFrame("Frame", nil, layout.panel)
  resetHolder:SetSize(Style.Options.DROPDOWN_WIDTH, Style.Button.HEIGHT)
  local resetTooltip = L["Puts every setting of the current profile back to the addon's "
    .. "defaults (click twice). Other profiles, and your map pins, are left alone."]
  Options:AddRow(layout, L["Reset current profile"], resetHolder, resetTooltip)
  local reset = Options:AddRowButton(resetHolder, L["Reset"], nil, resetTooltip)
  MakeConfirmButton(reset, L["Reset"], function()
    Report(Database:ResetProfile())
  end)

  Options:AddHeading(layout, L["Troubleshooting"], "HEADER")
  Options:AddCheckbox(layout, L["Enable debug messages in chatlog"], function()
    return Database.core.debug
  end, function(checkbox)
    Database.core.debug = checkbox:GetChecked()
  end, L["Writes to chat why the addon quietly did not do something (also /jmap debug). For "
    .. "the whole account."])
  Options:AddCheckbox(layout, L["Enable logs recording"], function()
    return Database.core.logRecording
  end, function(checkbox)
    Database.core.logRecording = checkbox:GetChecked()
    ns.DebugLog:Apply()
  end, L["Keeps a log of the addon's debug messages, windows' opening times, stutters, frame "
    .. "rate and memory in the saved settings, written on /reload or logout, to help track "
    .. "down a problem (also /jmap log on and off). For the whole account."])
  Options:AddCheckbox(layout, L["Show the map's debug panel"], function()
    return ns.map:IsDebugShown()
  end, function(checkbox)
    ns.map:SetDebugShown(checkbox:GetChecked())
  end, L["Shows the map's own debug view: its detail level and yards per pixel (also /jmap "
    .. "debug-map). This session only."])
end

-- Builds the Credits page: every source the addon's data and art come from (ns.CREDITS), with
-- what it is used for, its licence and where it lives; those reached through another under it.
local function BuildCreditsPage(panel)
  local Options, Style = ns.Options, ns.Style
  local layout = Options:CreateLayout(panel)
  Options:AddHeading(layout, L["Credits"], "HEADING")
  Options:AddDescription(layout, L["The addon's data and art come from these sources, with "
    .. "thanks. Their licences travel with the data that uses them."])
  local nameHex, mutedHex = Style.Colors.NAME_HEX, Style.Colors.MUTED_HEX
  local reached = {}
  for _, credit in ipairs(ns.CREDITS) do
    if credit.through then
      reached[#reached + 1] = credit
    else
      Options:AddDescription(layout, ("%s: %s %s"):format(Style:Colorize(credit.name, nameHex),
        credit.use, Style:Colorize(("(%s; %s)"):format(credit.licence, credit.url), mutedHex)))
    end
  end
  -- The sources reached through another, under the one they came through.
  local throughName
  for _, credit in ipairs(reached) do
    if credit.through ~= throughName then
      throughName = credit.through
      Options:AddDescription(layout, L["Through %s:"]:format(throughName))
    end
    Options:AddDescription(layout, ("  %s %s"):format(Style:Colorize(credit.name, nameHex),
      Style:Colorize(("(%s; %s)"):format(credit.licence, credit.url), mutedHex)))
  end
end

-- Adds the General page, first in the settings window, and the addon's entry in the game's
-- Options.
function ns.Options:RegisterGeneralPages()
  self:RegisterPage("General", L["General"], BuildPage, ns.Style.Options.NAV_ICONS.general)
  self:RegisterGameSettingsEntry()
end

-- Adds the Credits page, last in the settings window, after the parts' pages.
function ns.Options:RegisterCreditsPage()
  self:RegisterPage("Credits", L["Credits"], BuildCreditsPage, ns.Style.Options.NAV_ICONS.credits)
end
