# KEK map bundle 2.4

Fair map scripts for Civilization V: Brave New World multiplayer (made for KEK Mod, also work without it).

## Download

Get **KEK-Maps-2.4.zip** from the [Releases](../../releases) page (older versions are there too), or *Code → Download ZIP*.

## Install

1. Unzip. You get a folder **KEK Maps**.
2. Put it in `Steam\steamapps\common\Sid Meier's Civilization V\Assets\Maps\`
   so you have `Assets\Maps\KEK Maps\MirrorSkirmish_v2.4.lua` and so on.
3. Start Civ V. The maps are in the map list.

**Every player in the game needs the same files.**

Every file and every map name carries the bundle version (`MirrorSkirmish_v2.4.lua` = "Mirror Map: Skirmish 2.4"). Different versions can sit side by side; in the lobby, pick a map with the same version number for everyone.

## The maps

**Mirrored (one team per side, for teamer games)**

| Map | What it is |
|---|---|
| Mirror Map: Skirmish | The game's Skirmish (all land), exact left-right mirror, a dead strip in the middle (or none). Every capital gets Horses, Iron, Coal and Aluminium within 3 tiles. |
| Mirror Map: Pangaea | One oval continent, mirrored left-right, with a wide open middle. Resources spread evenly. "Middle of the map" option: Rich / Normal / Barren (a bare 2-3 tile strip, almost a divider); Normal is calmer on duel and tiny. Duel maps are bigger, with no islands linking the two sides. Luxury types scale with map size (duel 4, tiny 6, small 8, regional ones included). Land per player: about 90 tiles by default (75 / 105 / 125 as options). |
| Mirror Map: KEK Archipelago | Our KEK Archipelago, mirrored: start islands with islands of every size around them. Many options (island size, hills, resources, Fish, deep ocean). |
| Mirror Map: East vs West | Mirrored, one team in the east, one in the west. |
| Mirror Map: Ring | Mirrored ring-shaped land. |

**Free for all**

| Map | What it is |
|---|---|
| KEK Archipelago | Archipelago where every capital gets the same food, luxuries and strategic resources. |
| KEK Large Islands | The game's Large Islands made fair: everyone starts alone on an own island of the same size, away from the poles. |
| Vanilla Pangaea v1.0 Reroll stringy maps 2.4 | Vanilla Pangaea v1.0 (the game's Pangaea with Coal and Aluminium for every capital) exactly as it is, except that a bad continent is thrown away and rolled again. See below. |
| KEK BitMoreFairPangea 2.4 | The game's Pangaea made fairer: players spaced out, no hopeless or runaway starts, no 1-tile land bridges, city states spread out. **Recommended: 4 Billion Years, Land -10%.** See below. |


**For KEK Mod's game stats (all maps):** each player's regional luxury (the luxury type the map gave their region) is saved in the game as `KEKLUX:RESOURCE_X` in the player's script data, so the stats read it instead of guessing it from the tiles.

Every map has its options on the game setup screen (map size, land, hills, resources, ...).

**Mirror maps, new in 2.4:** both sides now get the same amount of every strategic resource. Before, a deposit could be 6 Iron on one side and 2 on the other (Skirmish, KEK Archipelago, East vs West and Ring). The other maps are the same as in 2.3.

**City states (all maps):** a city state has at most 1 luxury within 3 tiles (Mercantile ones 2), and a "City states" option: Poor (at most 1 food resource nearby) / Game's normal / Not terrible (at least 3 food resources within 2 tiles) / Good (3 extra food resources; 2 if on the coast or fresh water, 1 if both; never less than Not terrible).

## KEK BitMoreFairPangea 2.4

The game's own Pangaea, made fairer: starts still differ, but none are hopeless and none run away.

**Recommended settings: 4 Billion Years and Land -10%** (both are the defaults).

* **Defaults:** 4 Billion Years, Temperate, Normal rainfall, Low sea level, Strategic Balance, Land -10%, Continent shape "Pangaea", Rivers "Normal", Mountain clumps "Game's own, fewer", Tundra "Improved", City states "Not terrible".
* **Land option:** +10% / +5% / Normal / -5% / -10% (recommended) / -15% / -20% / -25%. Every minus setting builds the continent at Normal size, places the players, then cuts the extra land away as bays from the coast, only where land is 6+ tiles from every capital. So less land never brings players closer together.
* **Continent shape option:** Pangaea (small lakes and small inland seas can stay) / Compact Pangaea (round and solid, no lakes) / Pangaea with inland seas (big enclosed seas are kept).
* **No 1-tile land bridges:** narrow passages between two parts of the continent are widened. No mountains on the sea coast (natural wonders aside). A player walled into a corner by mountains gets a way through.
* **Spacing:** capitals at least 12 tiles apart; capitals shift a few tiles so every player has about the same land around them.
* **Start biases:** work as well as on the game's Pangaea or better. Which civ picks first when two want the same terrain is decided by the map seed, not the lobby slot. A coastal civ starts on the open ocean, not on a lake or inland sea. A jungle civ (Brazil, Aztecs) never starts in the tundra and has at least 3 jungle tiles nearby. A civ's regional luxury matches its start terrain, as on the game's Pangaea.
* **No cold starts:** no capital starts in a snow or tundra field, not even for tundra civs (Russia): a capital has at most 4 tundra / snow tiles within 2, so a tundra civ still finds some tundra near its capital. A cold start moves to warmer land nearby; if there is none, the snow and tundra next to it turn green.
* **No sea luxuries for inland capitals:** whales, pearls, crabs and other sea luxuries are never within 3 tiles of a capital that is not on the coast (it could never work them); that capital gets land luxuries instead.
* **Fresh water:** a dry inland capital moves onto fresh water or the coast nearby. Rivers option: Normal / Fill dry areas (more rivers where a big area has none).
* **Capitals:** every capital has a tile with 2+ food next to it, so it can always grow. A flat grassland capital or one without fresh water stands on a hill. No oasis or marsh on a start tile.
* **Best starts capped, weak ones lifted:** within 3 tiles at most 4 food bonus and at most 2 region luxuries + 1 other; every capital has 2 regional + 1 other luxury within 3 tiles and a food bonus (not Sheep) within 2. Regional luxuries never sit within 7 tiles of another player's capital.
* **Resources:** bonus resources per land tile about as on the game's Pangaea; no land far from any resource. Stone only on flat grassland or desert.
* **City states:** at least 9 tiles from every capital and spread out evenly between players, so nobody is ringed in by them. They lean to the coast and the outer rim of the continent, but stay off the coast players settle near their capitals. On the coast or 3+ tiles inland, never one tile back from the shore. At most 2 on islands. Each keeps one luxury of its own (Mercantile 2).
* **Mountain clumps option:** Game's own / Thinner clumps / No clumps / Game's own, fewer (default: the game's mountains with a bit under half taken away; no range bigger than 9 tiles, medium ranges, small groups and single peaks all still appear). No 1-tile passes between mountains and no land pockets walled in by mountains.
* **Forest and jungle option:** Game's own / 5% fewer / 10% fewer. Jungle and forest on grassland / plains are a bit more scattered (as on the game's Pangaea). Jungle always stands on plains.
* **Tundra option:** Improved (more hills, forest, rivers, Deer and Sheep on the game's tundra; no snow within 3 tiles of a capital) / Game's own.
* **No big bare areas:** bare tundra / desert / plains stretches are broken up; flat desert never more than 3 tiles together; no plains within 3 tiles of snow.
* **Strategic Balance:** Horses, Iron, Coal and Aluminium within 3 tiles of every capital.

## Vanilla Pangaea v1.0 Reroll stringy maps 2.4

File `VanillaPangaeaRerollStringy_v2.4.lua` (called "Reroll snakey maps" without a version number before 2.3). It needs no other files.

Vanilla Pangaea v1.0 by Fish (the game's Pangaea; Strategic Balance also gives every capital Coal and Aluminium), unchanged, except for one thing: when the continent comes out bad, the map script throws it away and makes a new one. Nothing is filled in or reshaped; every map you get is an ordinary Vanilla Pangaea map.

A continent is rolled again when it has:
* **a huge inland sea:** closed water (or water joined to the ocean only by a 1-tile channel) bigger than about 30 tiles on a small map (3.5% of the land, at least 28 tiles). Normal lakes stay. Water that reaches the top or bottom rows of the map (iced in at the poles) never counts.
* **a stringy shape:** a long thin arm of land (more than 12% of the land, at least 60 tiles), or land that is thin almost everywhere.

Measured on 132 real league games played on Vanilla Pangaea: about 1 map in 5 would have been rolled again. It tries up to 60 times. All players in a multiplayer game get the same map. Lua.log lists every roll and why it was kept or thrown away.
