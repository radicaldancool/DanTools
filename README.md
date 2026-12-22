# DanTools

A set of small tools for World of Warcraft: Forever. Each tool can be turned on or off, and each
on-screen display can be dragged, locked and restyled (font, size, background, border).

## Tools

| Tool | What it does |
| --- | --- |
| Speed | Your movement speed as a percentage. |
| Time to Kill | How long the current fight has lasted, an estimate of when the target dies, and mana spent per kill. |
| XP Rate | XP per minute or per hour, and time to level. |
| Gold Rate | Gold per hour, with earned and spent totals. |
| Five-Second Rule | Countdown until mana regen resumes after spending mana, as a bar or text. |
| Drink Timer | Time until you are full while eating or drinking, as bars or text. |
| Enemy Alert | Lists nearby enemy players, Grudge players on top. Click a row to target them. Its Grudge list remembers enemy players who killed you, and marks their nameplate and tooltip. |
| Bag Value | Vendor price on bag items, with the cheapest item outlined. |
| Item Level | Item level on gear in your bags and on the character screen. |
| Export | Copy your gear, bags and talents as text, from a button on each window. |
| Quest Sound | Plays a clip when you accept a quest. |
| Bar Copy | Copies your action bars on demand and pastes them back: copy in one spec, switch, paste in the other. Paste everything, all form bars, or only the cat or bear bar. `/bars copy`, `/bars paste`. |
| Loot Sparkles | Keeps the game's sparkle on quest loot switched on, at login and whenever a graphics preset turns it off. |
| Target Cast Bar | Puts your target's cast bar wherever you drag it, at a size you pick. |
| Nameplates | Flattens the game's nameplates: a plain health block on a dark back, no dimming of plates that are not your target, and no plaque behind the level number. |
| Frame Style | Makes the game's own player and target frames blockier: flat health and power bars in your own colors (with Blizzard and high contrast presets, class colored health and power colored by type), hidden border art, square portraits that can be sized, moved or fitted to the bars, a name bar with its own back, and separate sliders for the player and target frames. The target of target and pet frames follow along. Starts off. |
| Quest Item | Shows which quest an item is for on its tooltip. Darkmoon cards and decks also show the trinket they turn in for, and what it does. |
| NPC Watch | Alerts when an NPC you are after comes into view: quest targets you need one of, and names you add with `/watch`. A small list shows the ones for your zone; click a row, or use the key binding, to target. |
| This Week | What changes on a schedule: the "In Demand" weekly quest and its three bosses, other weeklies in your log, raid lockouts, calendar events, and time to the daily and weekly resets. The weekly is learned when it is offered to you, in your log or turned in, and is then known to all your characters until the reset. |
| Buffs, Debuffs, Target Buffs, Target Debuffs | Your buffs and debuffs, and your target's, each in a bar of its own in place of the game's, with your own columns, rows, spacing, icon size, text sizes, orientation and fill direction. Target debuffs can show only yours. All start off. |
| Quest Log | Compact quest list on the map: smaller zone headers, tighter rows, current zone on top. Groups zones, dungeons, raids, PvP, class, profession and event quests under their own labels; a click on a label folds the group. Boxes on groups and zones track or untrack everything in them. Zones and quests can be sorted. |
| Quest Colors | Colors quests by kind (reputation, dungeon, raid, PvP, group, class, profession, event, repeatable, normal) and marks quests new to Forever with a second color. One or two colors per kind. Shows on Questie's map icons, the quest log, the tracker, objectives and the quest page. Kinds beyond dungeon, raid, PvP and group need Questie. |
| Zone Arrows | Green arrows on the world map at zone entrances. Known crossings are shown up front; others are learned as you walk between zones. Covers the new zones Leatrix Maps has none for. Shift-right-click an arrow to remove it. |
| Mouseover Cast | Picks which action bar spells follow your cursor: heals, attacks, both or neither. Starts off. |
| Click Cast | Adds a spellbook button for the game's click casting, and can keep its spells on the highest rank you know. |
| Bar Ranks | Spots spells on your action bars that you know a higher rank of and offers to update them. Untick or ignore the ones you want kept low. |

## Install

**CurseForge:** [DanTools on CurseForge](https://www.curseforge.com/wow/addons/dantools), or search for DanTools in the CurseForge app under World of Warcraft, Forever.

**By hand:** download the zip from the
[latest release](https://github.com/radicaldancool/DanTools/releases/latest) and unzip it into
`World of Warcraft\_forever_\Interface\AddOns`. Use the release zip, not the green "Code" button:
the folder has to be named `DanTools`.

## Sounds

Several tools play a sound clip, each with a toggle on that tool's settings page: Enemy Alert (an enemy
player is detected, with a second clip for someone on your grudge list), NPC Watch (a watched NPC is
found), Drink Timer (you start drinking), XP Rate (you level up), Quest Sound (you accept a quest) and
Death (you die). The Sounds page lists them all, and each can play one of the game's sounds instead. To use your own,
replace the `.ogg` files in the `Sounds` folder and restart the game.

## Commands

- `/dantools` opens the settings window. The minimap button does the same.
- `/grudge` opens the Grudge list.
- `/dantools mana` prints what the mana watcher last saw (for the Five-Second Rule).
- `/dantools mouseover` prints whether Mouseover Cast is on and how many action slots it keeps off the cursor.

## Releasing

Set the new number on the `## Version:` line of `DanTools.toc`, commit, then push a matching tag:

```
git tag -a v2.0.1 -m "v2.0.1"
git push origin main v2.0.1
```

The tag starts the Release workflow, which builds the zip and publishes it.
