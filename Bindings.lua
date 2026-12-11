local addonName, ns = ...

-- Lets a part take over the keys bound to one of Blizzard's actions (the map key, the quest
-- log key) so they open the part's window, and Blizzard's window never opens or plays its
-- sounds for them. Override bindings change no saved setting: Blizzard's own binding comes back as
-- soon as the takeover lets go (isActive false) or the addon is gone.
local Bindings = {}
ns.Bindings = Bindings

-- Every takeover: { action, button, isActive, key1, key2 (the keys overridden now) }.
local takeovers = {}

-- Points one takeover's keys at its button while it is active, or gives them back.
local function Apply(takeover)
  local key1, key2
  if not takeover.isActive or takeover.isActive() then
    -- The action's own keys; none when it was unbound, which clears the keys taken before.
    -- UNVERIFIED: GetBindingKey without its checkOverride argument reads the saved binding, not
    -- our override; check that the map key still opens this map after a /reload.
    key1, key2 = GetBindingKey(takeover.action)
  end
  if key1 == takeover.key1 and key2 == takeover.key2 then
    -- Our own override fires UPDATE_BINDINGS too; nothing changed.
    return
  end
  takeover.key1, takeover.key2 = key1, key2
  local button = takeover.button
  ClearOverrideBindings(button)
  if key1 then
    SetOverrideBindingClick(button, false, key1, button:GetName())
  end
  if key2 then
    SetOverrideBindingClick(button, false, key2, button:GetName())
  end
end

-- Re-applies every takeover; bindings cannot change in combat, so this waits for it to end.
local function ApplyAll()
  for _, takeover in ipairs(takeovers) do
    Apply(takeover)
  end
end

-- Queues ApplyAll: when bindings change, and on zone changes, where isActive may change.
local function OnBindingsChanged()
  ns.Combat:Queue(ApplyAll)
end

-- Points the keys bound to a Blizzard binding action (such as "TOGGLEQUESTLOG") at onPress, for
-- as long as isActive() is true (or always, without it). name makes the key button's frame name,
-- JukahamaMap_<name>KeyButton, which the binding clicks.
function Bindings:TakeOver(action, name, onPress, isActive)
  if type(action) ~= "string" or type(name) ~= "string" or type(onPress) ~= "function" then
    error("Jukahama Map: Bindings:TakeOver(action, name, onPress, isActive) needs an action, a name"
      .. " and an onPress function", 2)
  end
  if isActive ~= nil and type(isActive) ~= "function" then
    error("Jukahama Map: Bindings:TakeOver needs isActive to be a function or nil", 2)
  end
  local button = CreateFrame("Button", "JukahamaMap_" .. name .. "KeyButton", UIParent)
  button:SetScript("OnClick", onPress)
  takeovers[#takeovers + 1] = { action = action, button = button, isActive = isActive }
  if #takeovers == 1 then
    ns.Events:Register(Bindings, "UPDATE_BINDINGS", OnBindingsChanged)
    ns.Events:Register(Bindings, "PLAYER_ENTERING_WORLD", OnBindingsChanged)
    ns.Events:Register(Bindings, "ZONE_CHANGED_NEW_AREA", OnBindingsChanged)
  end
  OnBindingsChanged()
end
