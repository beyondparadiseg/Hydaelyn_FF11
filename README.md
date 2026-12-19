# Hydaelyn v3.2.1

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
| C | Character window (set it in Options > Keys > Character) |
| F / Shift+F | Set focus target / target your focus |
| Scroll Lock | Hide or show everything Hydaelyn draws |

Unbound actions you can give a key in Options > Keys: Mark target 1-3, Clear target mark, Target next mark.
Letters only work while chat is closed. If you move with WASD, don't bind W A S D.

## Hotbars
- Up to 5 rows on screen, 10 bars per job. Each row shows one bar (its number is on the grip).
- Click a button to use it. Hover it for MP, cast time, recast and targets.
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
- FFXI doesn't let addons draw your 3D character, so there's no model preview.
- `//hy char` also opens it. Drag the title to move it.

## Target bar
- Name colored like FFXIV: yellow unclaimed, red yours or your party's, purple someone else's.
- HP, distance (green melee, yellow spells, red too far), who claimed it, who it's attacking.
- What it's casting or readying, with a progress bar.
- Debuffs (red border) and the mob's own buffs (gold border), with timers. Hover an icon for its name.

## Other boxes
- **Cast bar**: your spell and time left.
- **Enemy list**: mobs fighting your party, nearest first. Left marker: red = on you, yellow = on a party member, gray = no one. Click to target.
- **Focus bar**: name, HP and distance of your focus target.
- **Job gauge**: Finishing Moves, COR roll, Stratagems, runes, shadows, pet HP and more. Shows your SP ability timer and "SP READY".
- **Cooldown list**: everything on recast.
- **Damage numbers**: damage dealt (white, gold crits), taken (red), heals (green).
- **Target marks**: `//hy mark 1` puts [1] by a mob's name. `//hy mark next` targets the lowest mark.
- Everything hides while zoning and in cutscenes.

## Moving things
`//hy move` (or Options > Extras > Move boxes) shows every box. Drag each by its title, name or `::` grip. Run it again to finish. The gold "Effects" tab moves the debuff and buff icons away from the target bar; right-click it to put them back.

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
- `//hy iconlist` writes `icons/custom/needed.txt` with every name your bars use.
- FFXI icons need equipviewer installed (it doesn't need to be loaded).
- Job emblems and status icons: put job icons in `icons/jobIcons/` (`rdm.png`, `whm.png`..., plus `bg.png` and `frame.png`) and status icons in `icons/buffIcons/` named by buff id (`33.png` = Haste). XivParty's `assets/jobIcons` and `assets/buffIcons` folders work as-is. Options > Extras > Job/status icon packs turns them off. Don't upload these to GitHub.
- `tools\get_ffxiv_icons.bat` downloads FFXIV icons from XIVAPI. Personal use only; don't share Hydaelyn with them in it.

## Commands
- `//hy help` - list of commands
- `//hy edit` / `//hy options` / `//hy items [name]` / `//hy char`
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
