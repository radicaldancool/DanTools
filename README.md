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
| Quest Sound | Plays a clip when you accept a quest. |
| Quest Item | Shows which quest an item is for on its tooltip. |
| Quest Log | Compact quest list on the map: smaller zone headers, tighter rows, current zone on top. |
| Quest Colors | Tints chosen Questie map icons. Cloth donation quests show green. Needs Questie. |
| Zone Arrows | Green arrows on the world map at zone entrances, learned as you walk between zones. Covers the new zones Leatrix Maps has none for. Shift-right-click an arrow to remove it. |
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

Four tools play a sound clip, each with a toggle on that tool's settings page: Enemy Alert (an enemy
player is detected), Drink Timer (you start drinking), XP Rate (you level up) and Quest Sound (you
accept a quest). The Sounds page lists them all, and each can play one of the game's sounds instead. To use your own,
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
