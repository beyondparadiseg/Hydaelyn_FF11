# Hydaelyn v3.19.0

FFXIV-style hotbars, Tab targeting and combat UI for Windower 4. By Rain. (Formerly TabBar. `//tb` still works as a short command.)

## Install
1. Copy the `Hydaelyn` folder to `Windower4/addons/`.
2. In game: `//lua l hydaelyn`
3. To load it every time, add `lua l hydaelyn` to `Windower4/scripts/init.txt`.
4. After changing files: `//lua r hydaelyn` (or `//hy reload` for bars and keys only).

## Default keys
Change any key in Options (O) > Keys, or in `data/keys.lua`.

| Key | What it does |
|---|---|
| 1-0 | Row 1 |
| Shift + 1-0 | Row 2 |
| Ctrl + 1-0 | Row 3 |
| Alt + 1-0 | Row 4 |
| Tab / Shift+Tab | Next / previous enemy, in front of you first |
| Escape | Drop target |
| Page Up / Page Down | Flip row 1 to the next / previous bar |
| U | Editor |
| O | Options |
| I | Item Search |
| C | Character window |
| M | Mounts window |
| J | Journal (story, quests, tracked) |
| Shift+M | My map |
| Shift+T | Timers |
| Shift+C | Currency |
| Shift+E | Emotes |
| F / Shift+F | Set focus target / target your focus |
| Scroll Lock | Hide or show everything Hydaelyn draws |

New keys are only added if that key is free. Unbound actions you can give a key in Options > Keys: Pull countdown, Mark target 1-3, Clear target mark, Target next mark.
FFXI still shows its own macro bar while you hold Ctrl or Alt (addons can't stop that). Pick an empty FFXI macro set so its macros don't fire too, or move rows 3 and 4 to other keys. Letters only work while chat is closed. If you move with WASD, don't bind W A S D.

## Hotbars
- Up to 5 rows on screen, 10 bars per job. Each row shows one bar (its number is on the grip).
- Click a button to use it. Hover it for MP, cast time, recast, targets and which jobs can use it (`*` = your job). The editor list shows the same tooltip.
- Drag a row by the `::` grip on its left.
- Icons go dark with a timer while recasting, gray when you can't use them, red when out of range.
- Gold glow: a self buff on the bar has worn off. Gold at 1000 TP for weapon skills, cyan when a WS would skillchain.
- Press a button while casting and it waits (violet glow), then fires after the cast.
- Items show how many you carry.
- Heals and buffs go on your target if it's in your party, otherwise on you (no party cursor).
- Bars fade out of combat and come back when you fight, cast, press a key or hover them.

## Bars per job
Bars switch when you change jobs. First file found wins:
1. `data/<Character>/RDM_WHM.lua`
2. `data/<Character>/RDM.lua`
3. `data/jobs/RDM_WHM.lua`
4. `data/jobs/RDM.lua`
5. `data/bars.lua`

Own bars per sub job (Options > Bars, on by default): the first time you play a main/sub pair, Hydaelyn copies your main job's bars into `RDM_WHM.lua`, so each sub job keeps its own bars.

## Editor (U)
- Tabs: All, Magic, Ability, Pet, WS, Trust, Item, Gear, Basic. Only what you have learned and can use at your level.
- Drag an action onto a slot. Drag slots onto each other to swap. Right-click a slot to clear it.
- `<` `>` picks which bar you're editing (it shows in row 1).
- Click a trust to call it. Trusts show their role and job.
- Gear tab: FFXI equip sets, lockstyle sets, and the sets in your GearSwap file.
- **Macro**: turn it on, then drop more actions onto a filled slot. They run in order with a wait between (`//hy macrowait 2`). In a bars file a macro looks like `'/ja "Composure" <me> | /wait 2 | /ma "Refresh III" <stpt>'`.
- Click the search box and type to filter. Right-click it to clear.

## Item Search (I)
- Finds items in every bag: inventory, satchel, sack, case, all wardrobes, Mog Safe 1 and 2, Storage, Mog Locker and the Recycle Bin.
- Tabs: All, Carry, Wardrobe, Mog House, Furniture, Bin.
- Click an item to see how many are in each bag. The bottom shows free space, e.g. `Inv 72/80` (a `!` means 5 or fewer left).
- Drag an item onto a hotbar slot. Gear with charges (Warp Ring) becomes equip, wait, use.
- Mog House bags fill after you enter your Mog House once per login. `//hy bags` shows what Hydaelyn sees.

## Character window (C)
- **Gear**: your 16 equipment slots with item icons, like FFXIV. Hover a slot for the item, the bag it's in and its description. The middle shows job, levels, item level, HP/MP/TP, attack and defense.
- **Stats**: STR to CHR with the gear bonus, attack, defense and resistances. Stats fill in after your next zone or job change.
- **Jobs**: every job's level. `>` marks your main job, `+` your support job.
- **Sets**: gear sets. Press **Save what I wear**, then click a set to put it all on (from your inventory and wardrobes). Right-click deletes. Drag a set onto a hotbar slot, or use `//hy gearset <name>`.
- FFXI doesn't let addons draw your 3D character, so there's no model preview.
- `//hy char` also opens it. Drag the title to move it.

## Mounts
- `//hy mount` opens the mount guide: every mount you own.
- Click a mount to ride it. Drag it onto a hotbar slot to keep it there.
- **Random** picks one of your mounts. **Dismount** gets off. Drag either onto a hotbar slot to keep it there.
- **All mounts** shows every mount in the game, with the ones you don't have yet grayed out. Click **My mounts** to go back.
- The editor's Basic tab has Mount Roulette and Dismount buttons. Give Mount Roulette its own picture with `icons/custom/Mount Roulette.png`.
- Mount pictures: `icons/custom/<Mount>.png` (e.g. `Raptor.png`) shows on that mount's button and in the window. `tools\get_mount_icons.bat` downloads them from BG-Wiki (personal use only).
- `//hy mount random`, `//hy mount off`, `//hy mount Raptor` work from chat or macros.

## Journal (J)
- **Story**: your current mission in each storyline (nation, Zilart, Promathia, Aht Urhgan, Goddess, the three add-ons, Adoulin, Rhapsodies), with where each one starts when it's known (`Starts at:`). That's where it begins, not your next step. Right-click a mission to track it; it shows `[done]` once the story moves on.
- **Quests**: every quest you have in progress, grouped by area. Click an area name to fold it shut (`+`) or open it (`-`). Click one to see where it starts (`Starts at:`, not your next step); right-click to track it (`*` = tracked).
- **Tracked**: your list. Right-click removes. `//hy track <text>` adds anything (a goal, a step), `//hy track note <text>` adds a note to the one you picked, `//hy track done` removes finished quests.
- Tracked items also show on screen in a small **Tracking** box, like FFXIV's duty list. Drag its title to move it; Options > Extras > Quest tracker turns it off.
- The game sends your mission and quest log when you log in or zone. If the Journal is empty, zone once.
- **[Find]** on a `Starts at` line opens the Find box. With the map pack in `Hydaelyn\maps\`, it shows the zone's real map with you (blue) and the spot (red pin); in another zone it shows that zone's map and says where to go. Without a map for that zone it falls back to a small north-up radar: you in the middle, the spot in gold, with distance and direction. In another zone it says which zone to go to. Hold Ctrl and use the mouse wheel over the map to make it bigger or smaller (or Options > Extras > Find map size). Drag its title to move it; click its **X** (or `//hy find`) to close.
- Names come from LandSandBoat's lists, so some lose their punctuation (e.g. "Kazhams Chieftainess").

## Look
Options > Extras > Look switches between **Dark (FFXIV)**, the default, and **Blue (FFXI)**. Hydaelyn reloads itself to apply it.

## My map
Your marker is a blue arrow that points the way you're facing (if it turns the wrong way, `//hy map flip`).
`//hy map` (or a key: Options > Keys > My map) shows the map of the zone you're in with you on it, and follows you when you change zones. It uses the same box as Find. Run it again, or click X, to close.

## Experience bar
A thin bar like FFXIV's: EXP to next level below 99; at 99 it shows Limit Points and Merits, or Capacity Points and Job Points, whichever you're earning. Drag its text to move it. Options > Extras > Experience bar turns it off. It fills in after you zone once.

## Timers (`//hy timers`)
- **Times**: Vana'diel time, day and moon, and countdowns to the daily reset (Japan midnight) and the weekly reset (Monday, Japan time: RoE weekly, Sparks and Accolade limits, Conquest tally).
- **Alarms**: `//hy alarm 20:00 Check the AH` (your clock, every day), `//hy alarm in 10m Boat` (once), `//hy alarm vana 06:00 Shop opens` (Vana'diel time, every day). When one goes off you get a chime, a chat line and a big message. Right-click one in the list to delete it, or `//hy alarm clear`.
- **Checklist**: your own daily and weekly to-dos. `//hy todo daily Login points`, `//hy todo weekly Ambuscade`. Click to tick, right-click to delete. Ticks clear at the daily or weekly reset.

## Teleport (`//hy teleport`)
Your warp items (Warp Ring, Dim. rings, Nexus Cape...) and warp spells, with which are ready and how long the rest have. Click to use: rings and capes are put on first, then used once the game allows it.

## Places (`//hy places`)
- **Content**: where Ambuscade, Dynamis, Escha, Monstrosity and more start. Click to see the spot on the map. Positions come from LandSandBoat.
- **My pins**: `//hy pin <name>` saves where you stand. Target an NPC and `//hy pin` to save them. Right-click a pin to delete it.

## Backup and restore
`//hy backup` saves your bars, keys, settings, gear sets, layouts, checklist, pins, alarms and tracked quests into one file in `backups/`. Copy that file into `backups/` on another PC and type `//hy restore`. Restore makes a backup of what you had first.

## Warnings
A sound and big text when your HP drops low, and 10 seconds before a buff you care about wears off. Options > Extras > Low HP warning / Buff warnings, or `//hy warn hp 30` and `//hy warn buffs Refresh,Haste,Protect`.

## Import FFXI macros
`//hy import <book> <set>` puts that macro set's Ctrl macros on bar 3 and Alt macros on bar 4, for your current job. Multi-line macros keep every line. A backup is made first.

## Crafting log (`//hy craft`)
Every recipe by craft (WW, SMT, GSM, CLT, LTH, BON, ALC, CUL) and level. `+` means you have everything for it. Click a recipe for its crystal and ingredients, with how many you have. `//hy craft <text>` searches every craft; right-click clears the search. Recipe data comes from LandSandBoat.

## Currency (`//hy currency`)
Gil and every point currency the game sends (Sparks, Accolades, Conquest Points, Bayld and more). Only ones you have show.

## Emotes (`//hy emotes`)
Click to emote with no chat text, right-click for the normal emote with text, or drag one onto a hotbar slot.

## Pull countdown
`//hy countdown 10` shows a big 10...1 then "Engage!" on your screen. Add `party` to also post it in party chat. You can give it a key in Options > Keys.

## Target bar
- Name colored like FFXIV: yellow unclaimed, red yours or your party's, purple someone else's.
- HP, distance (green melee, yellow spells, red too far), who claimed it, who it's attacking.
- What it's casting or readying, with a progress bar.
- Target of target: `> Name 82%` shows who it's attacking and their HP.
- Debuffs (red border) and the mob's own buffs (gold border), with timers. Hover an icon for its name.

## Other boxes
- **Cast bar**: your spell and time left.
- **Your status**: your buffs, then your debuffs (red border), with time left under each. Hover for the name; right-click a buff to remove it.
- **Pet bar**: shows only with a pet out. Pet name and HP, then your pet commands. Click to use, drag one onto a hotbar slot.
- **Enemy list**: mobs fighting your party, nearest first. Left marker: red = on you, yellow = on a party member, gray = no one. Click to target.
- **Focus bar**: name, HP and distance of your focus target.
- **Job gauge**: Finishing Moves, COR roll, Stratagems, runes, shadows, pet HP and more. Shows your SP ability timer and "SP READY".
- **Cooldown list**: everything on recast.
- **Damage numbers**: damage dealt (white, gold crits), taken (red), heals (green).
- **Target marks**: `//hy mark 1` puts [1] by a mob's name. `//hy mark next` targets the lowest mark.
- Everything hides while zoning and in cutscenes.

## Menu bar
A row of buttons (like FFXIV's main menu) for Character, Journal, Item Search, Mounts, My map, Timers, Currency, Emotes, Crafting Log, Teleport, Places, Editor and Options.
- Click a button to open that window. Hover to see its name and key.
- Drag a button onto a hotbar slot to keep it there. The Editor's Basic tab has them too ("Open Journal"...).
- Move it by its `::` grip (or in Move mode). Turn it off in Options > Extras > Menu bar.

## Help
Every window has a **?** next to its **X**. Click it for a short guide beside the window; click it again to hide it.

## Moving things
Windows stack like FFXIV: the one you open or click comes to the front.
`//hy move` (or Options > Extras > Move boxes) shows every box. Drag each by its title, name or `::` grip. Run it again to finish. The gold "Effects" tab moves the debuff and buff icons away from the target bar; right-click it to put them back.

**Layouts**: save where everything sits and switch between setups (solo, party...). Options > Extras > Save layout / Switch layout, or `//hy layout save <name>`, `//hy layout <name>`, `//hy layout next`.

## Options (O)
- **Keys**: click an action, press its new key. Right-click removes the key.
- **Bars**: rows on screen, which bar each row shows, icons, icon size, names, FFXI icons, lock.
- **Targeting**: in front or nearest, view cone, range, Escape drops target, heals/buffs target, undo lock-on.
- **Extras**: cooldowns, gray out, buff glow, cast bar, target bar, enemy list, focus bar, WS glow, queue, fade out of combat and how faded, job gauge, cooldown list, damage numbers, enemy cast bar, hide my name, queue wait, move boxes.

"Hide my name" needs the separate Nameless addon in `Windower4/addons/nameless/`.

## Icons
Order: your PNG in `icons/custom/` > FFXI's own icon > built-in icon.
- `Cure IV.png` is for Cure IV only. `Cure.png` covers every tier.
- `icons/custom/map.lua` matches other file names to actions.
- `icons/custom/mount.png` (or `gear.png`, `ws.png`, `basic.png`...) replaces that built-in icon.
- `//hy iconlist` writes `icons/custom/needed.txt` with every name your bars use.
- FFXI icons need equipviewer installed (it doesn't need to be loaded).
- Job emblems and status icons: put job icons in `icons/jobIcons/` (`rdm.png`, `whm.png`..., plus `bg.png` and `frame.png`) and status icons in `icons/buffIcons/` named by buff id (`33.png` = Haste). XivParty's `assets/jobIcons` and `assets/buffIcons` folders work as-is. Options > Extras > Job/status icon packs turns them off. Don't upload these to GitHub.
- `tools\get_ffxiv_icons.bat` downloads FFXIV icons from XIVAPI. Personal use only; don't share Hydaelyn with them in it.

## Commands
- `//hy help` - list of commands
- `//hy edit` / `//hy options` / `//hy items [name]` / `//hy char` / `//hy mount [random|off|name]`
- `//hy find <text>` / `//hy ofind <text>` - search the editor / options
- `//hy set <bar> <slot> <name>` / `//hy label <bar> <slot> <text>` / `//hy clear <bar> <slot>`
- `//hy page <row> <bar>` / `//hy page up|down`
- `//hy show 1-5` / `//hy lock` / `//hy unlock`
- `//hy move` / `//hy casttest` / `//hy castwidth <px>` / `//hy targetwidth <px>`
- `//hy focus` / `//hy hideui` / `//hy untarget`
- `//hy mark 1-9|clear|clearall|next` / `//hy macrowait <sec>`
- `//hy tab front|nearest` / `//hy frontangle <deg>` / `//hy range <yalms>`
- `//hy esc on|off` / `//hy tabunlock on|off`
- `//hy icons|names|gameicons on|off` / `//hy iconsize <px>` / `//hy namesize <n>` / `//hy iconlist`
- `//hy bags` / `//hy which` / `//hy new [char]` / `//hy reload`
- `//hy gearset save [name]` / `//hy gearset <name>` / `//hy gearset delete <name>`
- `//hy layout save <name>` / `//hy layout <name>` / `//hy layout next` / `//hy layout delete <name>`
- `//hy todo daily|weekly <text>` / `//hy craft [text]`
- `//hy fit` - pull boxes that are off the screen back into view (also done on load)
