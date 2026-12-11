local addonName, ns = ...

-- The dungeons and raids, beside the map (its dungeons button, a boss marker inside an
-- instance): every dungeon and raid in a list with a search (DungeonList.lua), and the one picked
-- on a loot page (DungeonLootPage.lua, its bosses' drops from DungeonLoot.lua) with a side tab
-- for its quests (DungeonQuestsPage.lua, from DungeonQuests.lua). The panel itself is
-- DungeonPanel.lua.
local Module = ns:RegisterPart("Dungeons", {
  defaults = {
    -- The loot pages' item filter: the categories hidden (an armor or weapon type as
    -- "class:subclass", any other item class as "class") -> true. Set from the pages' Filter menu.
    lootFilter = {
      hidden = {},
    },
  },
})
ns.dungeons = Module

-- Re-applies the settings after the profile changed: the loot filter.
function Module:OnProfileChanged()
  ns.LootPage:ApplyFilter()
end
