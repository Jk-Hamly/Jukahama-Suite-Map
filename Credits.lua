local addonName, ns = ...

-- Every source the addon's data and art come from, shown on the settings' Credits page
-- (and the same list on its CurseForge page). Add a source here the day it is first
-- used. Each: its name, what the addon uses it for, its licence and where it lives; through, for
-- a source reached through another (forever-db's own sources), names that one.
ns.CREDITS = {
  {
    name = "Blizzard Entertainment",
    use = "World of Warcraft: Forever's art, interface templates and client data, which every "
      .. "window and the map's images are made from.",
    licence = "World of Warcraft is a trademark of Blizzard Entertainment, Inc.; not affiliated "
      .. "with or endorsed by Blizzard",
    url = "blizzard.com",
  },
  {
    name = "MapGen",
    use = "The world and dungeon map images and zone data, rendered from the game client's files.",
    licence = "Generated from Blizzard Entertainment's game files",
    url = "Jukahama_Map_Data/assets",
  },
  {
    name = "forever-db",
    use = "WoW Forever's townsfolk, vendors and their stock, mailboxes, dungeon entrances, the "
      .. "boats and zeppelins with their routes, the boss drops of the WoW Forever dungeons "
      .. "ForeverDB.net has no data on yet, and the drop chances ForeverDB.net gives none for.",
    licence = "GPL-3.0",
    url = "github.com/foreverfraddons/forever-db",
  },
  {
    name = "ForeverDB.net",
    use = "Data from ForeverDB.net: the dungeon and raid bosses and what each "
      .. "drops, with drop chances from players' kills in WoW Forever (Classic's from cMaNGOS "
      .. "classic-db where Forever has none), and each instance's quests and attunements.",
    licence = "GPL-3.0 (credit and link required)",
    url = "https://foreverdb.net",
  },
  {
    name = "cMaNGOS classic-db",
    use = "What each NPC does, vendors' stock, dungeons' levels, where instance entrances lead, "
      .. "where bosses and rare mobs stand, and the drops of rare mobs ForeverDB.net has no "
      .. "entry for.",
    licence = "GPL-3.0",
    url = "github.com/cmangos/classic-db",
  },
  {
    name = "WoW Forever and WoW Classic client tables (from wago.tools)",
    use = "Where each instance portal stands, so every door of an instance has its own entrance "
      .. "(AreaTrigger), and the flight masters the map finds the player from inside instances "
      .. "(TaxiNodes).",
    licence = "Blizzard Entertainment's game data",
    url = "wago.tools",
  },
  {
    name = "Dungeon Journal (by Exehn)",
    use = "The idea of finding the player inside instances from the game's navigation distances "
      .. "to flight masters (the map's way of doing it is written anew, with none of its code), "
      .. "and the bosses, loot item IDs and quest IDs of the WoW Forever "
      .. "dungeons ForeverDB.net has no data on yet, and those dungeons' boss positions on the "
      .. "map, estimated from its maps: game facts only, none of its text or art.",
    licence = "No licence stated; no code used",
    url = "curseforge.com/wow/addons/dungeonjournal",
  },
  { name = "QuestieDB (WoW Forever)", through = "forever-db", licence = "GPL-3.0",
    url = "github.com/Questie/QuestieDB" },
  { name = "VMaNGOS world database", through = "forever-db", licence = "GPL-2.0-or-later",
    url = "github.com/vmangos/core" },
  { name = "pfQuest database", through = "forever-db", licence = "MIT",
    url = "github.com/shagu/pfQuest" },
  { name = "AllTheThings (WoW Forever database)", through = "forever-db", licence = "MIT",
    url = "github.com/ATTWoWAddon/AllTheThings" },
  { name = "WoW Forever client tables (wago.tools, via AllTheThings)", through = "forever-db",
    licence = "Blizzard Entertainment's game data", url = "wago.tools" },
  { name = "LegacyForever", through = "forever-db", licence = "GPL-3.0-or-later",
    url = "github.com/cjber/legacy-forever" },
  { name = "Shortest Path Forever", through = "forever-db", licence = "GPL-3.0-or-later",
    url = "github.com/cjber/shortest-path-forever" },
  { name = "Drop Tables (with Blackthornes Farmer, EG Link and Everloot data)",
    through = "forever-db",
    licence = "CC BY-SA 4.0 (Blackthornes Farmer MIT, EG Link CC BY 4.0, Everloot CC BY-SA 4.0)",
    url = "github.com/valcheffnet/DropTables" },
  { name = "WoW Forever client terrain (zone borders, after OpenMap's method)",
    through = "forever-db", licence = "Blizzard Entertainment's game data; method MIT",
    url = "wago.tools" },
}
