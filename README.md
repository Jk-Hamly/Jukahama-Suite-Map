# Jukahama Suite - Map

**One seamless map of both continents: zoom from the whole world down to a single street.**

Map replaces the world map with one continuous, zoomable map of Kalimdor and the Eastern Kingdoms,
drawn in a detailed topographic style: hill shading, contour lines, roads, rivers, coastlines,
buildings and drifting clouds. No more switching between zone maps: scroll to zoom, drag to pan.

*Requires [Jukahama Suite - Core](https://www.curseforge.com/wow/addons/jukahama-suite-core) and
[Jukahama Suite - Map Data](https://www.curseforge.com/wow/addons/jukahama-suite-map-data).*

## Features

- **Seamless zoom** from both continents at once to the stalls of a market square.
- **Place search:** type "storm" and get Stormwind City, Stormwind Harbor, Stormrage Barrow Dens,
  Altar of Storms and more, each with its zone and **its distance from you**, nearest first. The list
  re-sorts live as you move. Pick one to fly the map there.
- **Dungeon and raid maps:** inside an instance, or after clicking its entrance on the world map,
  the map shows its floor maps on parchment, with floor buttons, its entrances and its bosses as
  round portraits. Scarlet Monastery's four wings (Graveyard, Library, Armory, Cathedral) each
  show on their own, with a picker to switch between them or see the whole monastery.
- **Quest log beside the map** (with Jukahama Suite - Quest Log): the map's quest button, or your
  quest log key while the map is open, opens your quest log on a page docked beside the map.
- **Dungeons and raids beside the map** (with Jukahama Suite - Warband Journal): the
  map's dungeons button, under its quest button, opens every dungeon and raid with a
  search on a page docked beside the map, and each one's loot.
- **Your way:** brightness, wheel zoom step and speed, how far out caves show, the opening
  zoom, a remembered window position, icon and pin sizes, tooltip side, coordinates and
  their decimals (options page).
- **Underground view:** one button switches to the underground layer, showing caves and mines
  beneath the surface; they fade in as you zoom in close.
- **Center on me:** one button centres the map on you and follows you as you move.
- **Where you are:** the zone and sub-zone under the cursor, your coordinates and the cursor's.
- **Townsfolk and places:** vendors (by what they sell), trainers, innkeepers, bankers,
  auctioneers, stable masters, flight paths, mailboxes, dungeon entrances, boats and zeppelins,
  each with its own icon.
- **Filter panel:** turn each kind of marker on or off, and choose from which zoom level it shows,
  so the zoomed-out map stays clean. Markers fade in and out as you zoom.
- **Your group** on the map.
- **Resizable** window that remembers its size and place; opens with your usual map key.

## Works with

All optional; each is picked up automatically when installed.

- **Questie**: quest givers, objectives and turn-ins on the map.
- **GatherMate2**: your herb, ore and fishing nodes.
- **HandyNotes**: your notes and its plugins' markers.
- **RareScanner**: rare spawns, treasures and events.
- **Addon drawer:** the buttons other addons put on Blizzard's world map (Questie, RareScanner,
  ForeverDungeonJournal...) move into a drawer on this map while it is open.

## Removing it

Remove the folder and Blizzard's world map comes back unchanged.

## Source code

This addon is open source on GitHub: [Jk-Hamly/Jukahama-Suite-Map](https://github.com/Jk-Hamly/Jukahama-Suite-Map), one of the Jukahama Suite's repositories (one per addon). Its code is under the MIT License, so you are free to use, change and share it; the game data and art it ships keep their own licences (see its LICENSE.txt).

## Credits

The suite's data and art come from these sources, with thanks. Their licences travel with the
data that uses them.

- **Blizzard Entertainment**: World of Warcraft: Forever's art, interface templates and client
  data, which every window and the map's images are made from. World of Warcraft is a trademark of
  Blizzard Entertainment, Inc.; this suite is not affiliated with or endorsed by Blizzard.
- **MapGen**: the world and dungeon map images and zone data, rendered from the game client's
  files.
- **AI-generated art**: the Alliance and Horde wax seals on the work order page, made for the
  suite (not covered by the code's MIT License).
- **[forever-db](https://github.com/foreverfraddons/forever-db)** (GPL-3.0): WoW Forever's
  townsfolk, vendors and their stock, mailboxes, dungeon entrances, the boats and zeppelins
  with their routes, the boss drops of the WoW Forever dungeons ForeverDB.net has no data on yet,
  and the drop chances ForeverDB.net gives none for.
- **Data from [ForeverDB.net](https://foreverdb.net)** (GPL-3.0): the Warband Journal's dungeon
  and raid bosses and what each drops, and each instance's own trash drops, with drop chances
  from players' kills in WoW Forever
  (Classic's from cMaNGOS classic-db where Forever has none), and each instance's quests and
  attunements.
- **[cMaNGOS classic-db](https://github.com/cmangos/classic-db)** (GPL-3.0): what each NPC does,
  vendors' stock, dungeons' levels, where instance entrances lead, where bosses and rare mobs
  stand, and the drops of rare mobs ForeverDB.net has no entry for.
- **WoW Forever and WoW Classic client tables** (from [wago.tools](https://wago.tools);
  Blizzard Entertainment's game data): where each instance portal stands, so every door of an
  instance has its own entrance, every recipe a work order can ask for, with its materials, and
  the flight masters the map finds the player from inside instances.
- **[Dungeon Journal](https://www.curseforge.com/wow/addons/dungeonjournal)** by Exehn: the idea of
  finding the player inside instances from the game's navigation distances to flight masters
  (the map's way of doing it is written anew, with none of its code), and the Warband Journal's
  bosses, loot item IDs and quest IDs of the WoW Forever dungeons ForeverDB.net has no data on
  yet (Drowned City, Blackmaw Hold, Alcaz Prison, Shaper's Terrace, Krol'dok Stronghold), and
  those dungeons' boss positions on the map, estimated from its maps: game facts only, none of
  its text or art. It states no licence.

Through forever-db:

- [QuestieDB (WoW Forever)](https://github.com/Questie/QuestieDB) (GPL-3.0)
- [VMaNGOS world database](https://github.com/vmangos/core) (GPL-2.0-or-later)
- [pfQuest database](https://github.com/shagu/pfQuest) (MIT)
- [AllTheThings (WoW Forever database)](https://github.com/ATTWoWAddon/AllTheThings) (MIT)
- WoW Forever client tables ([wago.tools](https://wago.tools), via AllTheThings): Blizzard
  Entertainment's game data
- [LegacyForever](https://github.com/cjber/legacy-forever) (GPL-3.0-or-later)
- [Shortest Path Forever](https://github.com/cjber/shortest-path-forever) (GPL-3.0-or-later)
- [Drop Tables](https://github.com/valcheffnet/DropTables) (CC BY-SA 4.0), with Blackthornes
  Farmer (MIT), EG Link (CC BY 4.0) and Everloot (CC BY-SA 4.0) data
- WoW Forever client terrain ([wago.tools](https://wago.tools)), zone borders after OpenMap's
  method (MIT)
