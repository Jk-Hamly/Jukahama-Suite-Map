local addonName, ns = ...

local L = ns.L

local GetTime, GetFramerate, InCombatLockdown = GetTime, GetFramerate, InCombatLockdown
local date = date

-- The debug log: while log recording is on (General page, or /jmap log on), and only then,
-- whatever debug messages in chat are set to, the addon keeps a
-- record of the session in its saved settings (JukahamaMapDB.debugLog, through Database), which the
-- game writes to disk on /reload and logout, so the addon's behaviour can be read back outside
-- the game. It holds every ns:Debug line (the windows' opening times among them), each
-- session's context (game build, locale, UI scale, zone, the addon's and its data's versions, the
-- other addons loaded, and BugGrabber's session number, so its saved errors can be matched to
-- this log: Lua errors themselves are left to BugGrabber), zone changes and combat, the frame
-- rate every SAMPLE_SECONDS with the slowest frame in between, every frame slower than
-- HITCH_SECONDS (a stutter) with the last Debug line before it, and the addon's memory use at
-- the start, on /jmap log and at logout. It keeps the last MAX_LINES lines across sessions;
-- /jmap log clear empties it.
local DebugLog = {}
ns.DebugLog = DebugLog

-- How many lines the log keeps: the oldest go first.
local MAX_LINES = 3000
-- How often the frame rate is noted while recording.
local SAMPLE_SECONDS = 30
-- A frame slower than this is noted as a stutter.
local HITCH_SECONDS = 0.05
-- The addon and its map data: their folders start with this.
local ADDON_PREFIX = "Jukahama_"
-- BugGrabber, whose saved errors this log points at (found at runtime, never a dependency).
local BUG_GRABBER = "!BugGrabber"

local isRecording = false
-- When this session's recording started (GetTime), the slowest frame since the last frame rate
-- note (seconds), the last Debug line, and the frame rate ticker.
local startTime = 0
local slowestFrame = 0
local lastDebug = ""
local ticker
-- Follows every frame's length while recording, made on first use.
local hitchFrame

-- Adds a line to the log: the time of day, the seconds since recording started, its kind and
-- text; the oldest line goes once the log is full.
local function AddLine(kind, text)
  local log = ns.Database.debugLog
  local line = ("%s +%.3f %s %s"):format(date("%H:%M:%S"), GetTime() - startTime, kind, text)
  -- In order (nil next), the line after the last; full, that is the oldest, the first.
  local index = log.next or #log.lines % MAX_LINES + 1
  log.lines[index] = line
  log.next = index % MAX_LINES + 1
end

-- Puts the log's lines in order, oldest first, so the saved file reads top to bottom.
local function Straighten()
  local log = ns.Database.debugLog
  local lines, first = log.lines, log.next or 1
  if #lines < MAX_LINES or first == 1 then
    log.next = nil
    return
  end
  local ordered = {}
  for i = 0, MAX_LINES - 1 do
    ordered[i + 1] = lines[(first - 1 + i) % MAX_LINES + 1]
  end
  log.lines, log.next = ordered, nil
end

-- Notes the memory use of this addon and its data (each, in KB) and the other loaded addons'.
local function AddMemoryLine(reason)
  UpdateAddOnMemoryUsage()
  local parts, others = {}, 0
  for index = 1, C_AddOns.GetNumAddOns() do
    local name = C_AddOns.GetAddOnInfo(index)
    if C_AddOns.IsAddOnLoaded(name) then
      local kilobytes = GetAddOnMemoryUsage(name)
      if name:sub(1, #ADDON_PREFIX) == ADDON_PREFIX then
        parts[#parts + 1] = ("%s=%.0f"):format(name, kilobytes)
      else
        others = others + kilobytes
      end
    end
  end
  AddLine("MEMORY", ("%s (KB): %s; other addons %.0f"):format(reason,
    table.concat(parts, " "), others))
end

-- Notes the session's context: the game, the screen, where the player is, and the addons.
local function AddSessionLines()
  local version, build, _, interface = GetBuildInfo()
  local bugSession = C_AddOns.IsAddOnLoaded(BUG_GRABBER) and BugGrabber
    and BugGrabber.GetSessionId and BugGrabber:GetSessionId()
  AddLine("SESSION", ("%s, game %s (%s), interface %s, locale %s, UI scale %.2f, "
    .. "BugGrabber session %s"):format(date("%Y-%m-%d"), version, build, tostring(interface),
    GetLocale(), UIParent:GetEffectiveScale(), tostring(bugSession or "none")))
  local ours, others = {}, {}
  for index = 1, C_AddOns.GetNumAddOns() do
    local name = C_AddOns.GetAddOnInfo(index)
    if C_AddOns.IsAddOnLoaded(name) then
      if name:sub(1, #ADDON_PREFIX) == ADDON_PREFIX then
        ours[#ours + 1] = ("%s %s"):format(name,
          C_AddOns.GetAddOnMetadata(name, "Version") or "?")
      else
        others[#others + 1] = name
      end
    end
  end
  AddLine("ADDONS", "Jukahama: " .. table.concat(ours, ", "))
  AddLine("ADDONS", "others: " .. table.concat(others, ", "))
  AddLine("ZONE", ("%s, in an instance: %s"):format(GetRealZoneText() or "?",
    tostring(IsInInstance())))
  AddMemoryLine("start")
end

-- Notes a frame slower than HITCH_SECONDS, and keeps the slowest frame for the next frame rate
-- note. Runs every frame while recording: no tables, no text unless it notes one.
local function OnUpdate(_, elapsed)
  if elapsed > slowestFrame then
    slowestFrame = elapsed
  end
  if elapsed > HITCH_SECONDS then
    AddLine("HITCH", ("%.0f ms frame%s; last debug: %s"):format(elapsed * 1000,
      InCombatLockdown() and " in combat" or "", lastDebug))
  end
end

-- Notes the frame rate and the slowest frame since the last note.
local function AddFramerateLine()
  AddLine("FPS", ("%.1f, slowest frame %.0f ms"):format(GetFramerate(), slowestFrame * 1000))
  slowestFrame = 0
end

-- Notes the zone the player arrives in.
local function OnZoneChanged()
  AddLine("ZONE", ("%s, in an instance: %s"):format(GetRealZoneText() or "?",
    tostring(IsInInstance())))
end

-- Notes combat starting and ending, since protected frames act differently in it.
local function OnCombat(_, event)
  AddLine("COMBAT", event == "PLAYER_REGEN_DISABLED" and "started" or "ended")
end

-- Notes the memory use as the game is about to save, and leaves the log in order.
local function OnLogout()
  AddMemoryLine("logout")
  AddLine("END", "logout or reload")
  Straighten()
end

local EVENTS = {
  ZONE_CHANGED_NEW_AREA = OnZoneChanged,
  PLAYER_REGEN_DISABLED = OnCombat,
  PLAYER_REGEN_ENABLED = OnCombat,
  PLAYER_LOGOUT = OnLogout,
}

-- Starts recording: the session's context first, then its events, frames and frame rate.
local function Start()
  isRecording = true
  startTime, slowestFrame, lastDebug = GetTime(), 0, ""
  AddSessionLines()
  for event, handler in pairs(EVENTS) do
    ns.Events:Register(DebugLog, event, handler)
  end
  hitchFrame = hitchFrame or CreateFrame("Frame")
  hitchFrame:SetScript("OnUpdate", OnUpdate)
  ticker = C_Timer.NewTicker(SAMPLE_SECONDS, AddFramerateLine)
end

-- Stops recording and leaves the log in order.
local function Stop()
  AddLine("END", "log recording switched off")
  isRecording = false
  for event in pairs(EVENTS) do
    ns.Events:Unregister(DebugLog, event)
  end
  hitchFrame:SetScript("OnUpdate", nil)
  ticker:Cancel()
  ticker = nil
  Straighten()
end

-- Records while log recording is on and stops when it goes off; called at login and whenever
-- it is switched.
function DebugLog:Apply()
  local isOn = ns.Database.core.logRecording == true
  if isOn and not isRecording then
    Start()
  elseif not isOn and isRecording then
    Stop()
  end
end

-- Adds an ns:Debug line (already joined into text) while recording.
function DebugLog:AddDebug(text)
  if isRecording then
    lastDebug = text
    AddLine("DEBUG", text)
  end
end

-- /jmap log: "clear" empties the log; anything else notes the memory use now and says how many
-- lines the log holds.
function DebugLog:RunCommand(input)
  local log = ns.Database.debugLog
  if input == "on" or input == "off" then
    ns.Database.core.logRecording = input == "on"
    self:Apply()
    ns:Print(isRecording and L["Log recording on."] or L["Log recording off."])
    return
  end
  if input == "clear" then
    log.lines, log.next = {}, nil
    if isRecording then
      AddSessionLines()
    end
    ns:Print(L["Debug log cleared."])
    return
  end
  if not isRecording then
    ns:Print(L["The debug log records only while log recording is on (/jmap log on)."])
    return
  end
  AddMemoryLine("on /jmap log")
  ns:Print(L["Debug log: %d lines, saved on /reload or logout."]:format(#log.lines))
end
