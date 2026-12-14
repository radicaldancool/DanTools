-- Enemy Alert: lists enemy-faction players as soon as you can see them (their nameplate appears, or you
-- target or mouse over them) with a class icon, their name and their level. Players on your Grudge list
-- go to the top, on a red row with a skull.
-- A player stays listed while their nameplate is up, and for "Stay (s)" seconds after.
--
-- Left-clicking a row, icon included, targets that player. Only the game's own "secure" buttons may
-- target, and those can't be changed, shown, hidden or moved during combat. So an invisible secure
-- button sits over each row. Out of combat it exists only while its row is filled, and targets that
-- player by name. If anyone is listed when a fight starts, all of them are up for the length of it
-- and target the nearest enemy player instead (click again for the next one), because the list
-- changes mid-fight and the buttons can't follow it.

local _, DanTools = ...
local plain, isEnemyPlayer = DanTools.plain, DanTools.IsEnemyPlayer

local KEEP = 20      -- most players remembered at once; the display shows the top few
local REALERT = 60   -- seconds out of sight before the same player can sound the alert again
local MIN_GAP = 2     -- sounds are never closer together than this many seconds, whatever the cooldown
local SOUND = SOUNDKIT and SOUNDKIT.MAP_PING or 3175
local GRUDGE_SOUND = SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959
local PAD = DanTools.PAD
local CLASS_ICONS = [[Interface\GLUES\CHARACTERCREATE\UI-CHARACTERCREATE-CLASSES]]
local NO_CLASS = [[Interface\Icons\INV_Misc_QuestionMark]]
local SKULL = [[|TInterface\TargetingFrame\UI-RaidTargetingIcon_8:0|t]]
local HOVER = [[Interface\QuestFrame\UI-QuestTitleHighlight]]

local tool = DanTools:AddTool({
	key = "enemy",
	name = "Enemy Alert",
	desc = "Lists enemies nearby, remembers killers",
	display = { width = 320, lines = 10, icons = true, pos = { "CENTER", "CENTER", 0, 160 }, hideIdle = true },
	options = {
		{ key = "list", label = "Enemy list", default = true },
		{ key = "grudgeOn", label = "Grudge list", default = true },
		{ type = "header", label = "Sound" },
		{ key = "sound", label = "Sound", default = true },
		{ key = "soundPick", label = "Plays", type = "choice", choices = DanTools.SOUND_CHOICES, default = "DanTools", needs = "sound", clip = "EnemyAlert" },
		{ key = "cooldown", label = "Cooldown (s)", type = "number", default = 2, min = 0, max = 60, step = 1, needs = "sound" },
		{ key = "muteTowns", label = "Mute neutral towns", default = true, needs = "sound" },
		{ type = "header", label = "Grudge" },
		{ key = "warn", label = "Screen warning", default = true, needs = "grudgeOn" },
		{ key = "grudgeSound", label = "Grudge sound", default = true, needs = "grudgeOn" },
		{ key = "grudgePick", label = "Plays", type = "choice", choices = DanTools.SOUND_CHOICES, default = "Dan: Grudge", needs = "grudgeSound", clip = "Grudge" },
		{ type = "header", label = "List" },
		{ key = "announce", label = "Announce to", type = "choice", choices = { "Party", "Raid", "Guild", "Say" }, default = "Party", needs = "list" },
		{ key = "grudgeOnly", label = "Grudge only", default = false, needs = "grudgeOn" },
		{ key = "click", label = "Click to target", default = true, needs = "list" },
		{ key = "stay", label = "Stay (s)", type = "number", default = 60, min = 10, max = 600, step = 10, needs = "list" },
		{ key = "rows", label = "Rows", type = "number", default = 5, min = 1, max = 10, step = 1, needs = "list" }, -- max = display.lines
	},
})

local entries = {} -- oldest first: { name, first, class, grudge, text, seenAt }
local shown = {}   -- the entries on the rows, top to bottom: Grudge players, then the newest
local alerted = {} -- name -> when the alert last sounded for them
tool.sounds = { { toggle = "sound", pick = "soundPick" }, { toggle = "grudgeSound", pick = "grudgePick", label = "Grudge" } }
local syncGrudge, applyList -- defined with the tool's handlers, at the end
local lastSound, lastWarning = -1000, -1000 -- when your sound or the ping last played, and the raid warning

for _, line in ipairs(tool.lines) do line.back:SetColorTexture(0.9, 0, 0, 0.4) end -- shown on Grudge rows

-- Neutral towns, where the other faction stands around and the guards keep the peace. Matched on the
-- area's name as the game gives it for these numbers, so it works in any language.
local TOWNS = { [35] = "Booty Bay", [392] = "Ratchet", [976] = "Gadgetzan", [2255] = "Everlook",
	[2361] = "Nighthaven", [3425] = "Cenarion Hold" }
local zoneKind = C_PvP and C_PvP.GetZonePVPInfo or GetZonePVPInfo
local townNames -- the names above in the game's language, looked up on first use

local function inNeutralTown()
	if zoneKind and plain(zoneKind()) == "sanctuary" then return true end
	if not townNames then
		townNames = {}
		local areaName = C_Map and C_Map.GetAreaInfo
		for id, english in pairs(TOWNS) do
			local name = areaName and plain(areaName(id))
			if type(name) ~= "string" or name == "" then name = english end -- an empty one would match open country
			townNames[name] = true
		end
	end
	local here = GetSubZoneText and plain(GetSubZoneText())
	return here ~= nil and townNames[here] == true
end

-- Your own sound if it's on and the file is there, else the ping, at most once per "Cooldown (s)",
-- and not in a neutral town with "Mute neutral towns" on.
-- Grudge players get the raid warning as well, whatever the cooldown and wherever you are.
local function alertSound(grudge, now)
	local quiet = tool.db.muteTowns and inNeutralTown()
	grudge = grudge and tool.db.grudgeSound
	if tool.db.sound and not quiet and now - lastSound >= math.max(tool.db.cooldown, MIN_GAP) then
		if not DanTools.PlayPick(tool.db.soundPick, "EnemyAlert") then PlaySound(SOUND, "Master") end
		lastSound = now
	end
	if grudge and now - lastWarning >= MIN_GAP then
		lastWarning = now
		if not DanTools.PlayPick(tool.db.grudgePick, "Grudge") then PlaySound(GRUDGE_SOUND, "Master") end
	end
end

local function setIcon(icon, class)
	local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
	if coords then
		icon:SetTexture(CLASS_ICONS)
		icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
	else
		icon:SetTexture(NO_CLASS)
		icon:SetTexCoord(0, 1, 0, 1)
	end
end

-- Whether this version of the game can act on the press of a click rather than its release (a game
-- setting decides which). Where it can, a button has to hear both; the game only acts on one.
local getCVar = C_CVar and C_CVar.GetCVar or GetCVar
local PRESS_OR_RELEASE = getCVar and getCVar("ActionButtonUseKeyDown") ~= nil

local openMenu     -- the right-click menu, defined below
local CAN_PASS = false -- whether a button can let some mouse buttons through to what's behind it
local rows = {}    -- the secure click-to-target button over each row
local rowsState    -- what the buttons were last set up for, so they're only touched when that changes
for i = 1, #tool.lines do
	local row = CreateFrame("Button", "DanToolsEnemyRow" .. i, UIParent, "SecureActionButtonTemplate")
	row:SetFrameLevel(tool.frame:GetFrameLevel() + 5)
	if PRESS_OR_RELEASE then row:RegisterForClicks("AnyUp", "AnyDown") else row:RegisterForClicks("AnyUp") end
	row:SetAttribute("useOnKeyDown", false)
	row:SetAttribute("type1", "macro")
	row:SetHighlightTexture(HOVER, "ADD")
	-- middle clicks go to whatever is behind the button
	if row.SetPassThroughButtons then CAN_PASS = pcall(row.SetPassThroughButtons, row, "MiddleButton") end
	row:SetScript("PostClick", function(_, button, down)
		if button == "RightButton" and not down and shown[i] then openMenu(shown[i]) end
	end)
	row:Hide()
	rows[i] = row
end

-- Puts button i over row i of the display. Returns false if the display has no position yet.
local function placeRow(row, i)
	local frame = tool.frame
	local x, top = frame:GetCenter(), frame:GetTop()
	if not x or not top then return false end
	local height = DanTools:RowHeight(tool)
	row:SetSize(frame:GetWidth(), height)
	row:ClearAllPoints()
	row:SetPoint("TOP", UIParent, "BOTTOMLEFT", x, top - PAD - (i - 1) * height)
	return true
end

-- Targets a player by name. A line that finds them replaces the one before, so the full name wins,
-- and a name nobody answers to leaves your target alone. The first name on its own, and the two
-- joined the game's way, are tried in case that's what this version of the game goes by.
local JOIN = Constants and Constants.CharacterNameSeparatorConsts
	and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
local function targetMacro(entry)
	local lines = {}
	if entry.first ~= entry.name then
		lines[1] = "/targetexact " .. entry.first
		if type(JOIN) == "string" and JOIN ~= "" and JOIN ~= " " then
			lines[2] = "/targetexact " .. entry.first .. JOIN .. entry.name:sub(#entry.first + 2)
		end
	end
	lines[#lines + 1] = "/targetexact " .. entry.name
	return table.concat(lines, "\n")
end

-- Out of combat: a button for each listed player, targeting them by name.
local function syncRows()
	if InCombatLockdown() then return end
	local frame = tool.frame
	-- with "Click to target" off the buttons stay for the right-click menu, where left clicks can go through
	local click = tool.db.click
	local on = tool.db.enabled and (click or CAN_PASS)
	local state = { tostring(on), tostring(click), tostring((frame:GetCenter())), tostring(frame:GetTop()), frame:GetWidth(),
		tool.db.look.size or 12 }
	for _, entry in ipairs(shown) do state[#state + 1] = entry.name end
	state = table.concat(state, "|")
	if state == rowsState then return end
	rowsState = state
	for i, row in ipairs(rows) do
		local entry = on and shown[i]
		if entry and placeRow(row, i) then
			if CAN_PASS then
				if click then row:SetPassThroughButtons("MiddleButton") else row:SetPassThroughButtons("LeftButton", "MiddleButton") end
			end
			row:SetAttribute("macrotext1", targetMacro(entry))
			row:Show()
		else
			row:Hide()
		end
	end
end

-- Entering combat with someone listed: every button up, each targeting the nearest enemy player.
-- With no one listed they stay away, so the display's patch of screen doesn't swallow clicks.
local function armRows()
	if not (tool.db.enabled and tool.db.click) or #shown == 0 then return end
	rowsState = nil
	for i, row in ipairs(rows) do
		if i <= tool.db.rows and placeRow(row, i) then
			row:SetAttribute("macrotext1", "/targetenemyplayer")
			row:Show()
		end
	end
end

local combat = CreateFrame("Frame")
combat:RegisterEvent("PLAYER_REGEN_DISABLED") -- fires just before the combat lockdown starts
combat:RegisterEvent("PLAYER_REGEN_ENABLED")
combat:SetScript("OnEvent", function(_, event)
	if not tool.db then return end
	if event == "PLAYER_REGEN_DISABLED" then armRows() else syncRows() end
end)

-- "Name  34 (+10)", the name in its class color.
local function describe(unit, name, class)
	local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	local level, levelText = plain(UnitLevel(unit)), "??"
	if level and level > 0 then
		local gap = level - UnitLevel("player")
		levelText = gap == 0 and tostring(level) or ("%d (%+d)"):format(level, gap)
		if gap >= 5 then levelText = "|cffff2020" .. levelText .. "|r" end
	elseif level == -1 then
		levelText = "|cffff2020?? (10+ above)|r"
	end
	local text = ("%s  %s"):format(color and color.colorStr and ("|c" .. color.colorStr .. name .. "|r") or name,
		levelText)
	return text
end

-- A row's text. Grudge players get a skull in front and "GRUDGE x2" (how often they killed you) behind.
local function rowText(entry)
	local grudge = entry.grudge and DanTools.GrudgeEntry and DanTools.GrudgeEntry(entry.name)
	if not grudge then return entry.pinned and (entry.text .. "  |cff909090PIN|r") or entry.text end
	local kills = #grudge.deaths
	if entry.pinned then return ("%s %s  |cffffd100GRUDGE%s|r  |cff909090PIN|r"):format(SKULL, entry.text,
		kills > 0 and (" x" .. kills) or "") end
	return ("%s %s  |cffffd100GRUDGE%s|r"):format(SKULL, entry.text, kills > 0 and (" x" .. kills) or "")
end

-- Pinned players: name -> { class, text }, kept between sessions. They stay on the list, seen or
-- not, until unpinned.
local function pins()
	local account = DanTools.account
	if not account then return {} end
	account.pins = account.pins or {}
	return account.pins
end

-- Picks who is on the rows ("Rows" of them at most): pinned players first, then Grudge players, then
-- everyone else, newest on top in each.
local function arrange()
	local limit = math.min(tool.db.rows, #tool.lines)
	wipe(shown)
	for pass = 1, 3 do
		for i = #entries, 1, -1 do
			local entry = entries[i]
			local rank = entry.pinned and 1 or entry.grudge and 2 or 3
			if #shown < limit and rank == pass then shown[#shown + 1] = entry end
		end
	end
end

local function redraw()
	local pinned, have = pins(), {}
	for _, entry in ipairs(entries) do -- the Grudge list and the pins may have changed since they were seen
		entry.grudge = DanTools.GrudgeEntry and DanTools.GrudgeEntry(entry.name) and true or false
		entry.pinned = pinned[entry.name] ~= nil
		have[entry.name] = true
	end
	for name, pin in pairs(pinned) do -- a pinned player not seen yet: listed from what the pin remembers
		if not have[name] then
			local color = pin.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[pin.class]
			entries[#entries + 1] = { name = name, first = name:match("^%S+") or name, class = pin.class,
				text = pin.text or (color and color.colorStr and ("|c" .. color.colorStr .. name .. "|r")) or name, seenAt = GetTime(), pinned = true, unseen = true,
				grudge = DanTools.GrudgeEntry and DanTools.GrudgeEntry(name) and true or false }
		end
	end
	arrange()
	local lines, idle = tool.lines, #shown == 0
	local texts = {}
	for i, line in ipairs(lines) do
		local entry = shown[i]
		texts[i] = entry and rowText(entry) or ""
		line.back:SetShown(entry ~= nil and entry.grudge)
		if entry then setIcon(line.icon, entry.class) end
	end
	if idle then texts[1] = "|cffffd100Enemies|r --" end
	local relayout = (lines[1].noIcon or false) ~= idle
	lines[1].noIcon = idle -- the placeholder is plain text, with no icon
	DanTools:SetLines(tool, unpack(texts, 1, #lines))
	if relayout then DanTools:Layout(tool) end
	DanTools:SetIdle(tool, idle)
	syncRows()
end

-- Takes pinned players who were never seen this session off the list once their pin is gone.
local function dropUnpinned()
	local pinned = pins()
	for i = #entries, 1, -1 do
		if entries[i].unseen and not pinned[entries[i].name] then table.remove(entries, i) end
	end
	if tool.db.enabled then redraw() end
end

function DanTools.EnemyPinned(name)
	return pins()[name] ~= nil
end

-- Pins a player to the list, or unpins them. Returns whether they're pinned now.
function DanTools.EnemyPin(name, class)
	local pinned = pins()
	if pinned[name] then
		pinned[name] = nil
	else
		local pin = { class = class }
		for _, entry in ipairs(entries) do
			if entry.name == name then pin.class, pin.text = entry.class, entry.text end
		end
		pinned[name] = pin
	end
	dropUnpinned()
	return pinned[name] ~= nil
end

-- Ignored players: name -> true, kept between sessions. They never get listed.
local function ignored()
	local account = DanTools.account
	if not account then return {} end
	account.ignored = account.ignored or {}
	return account.ignored
end

local function ignore(name)
	ignored()[name] = true
	pins()[name] = nil
	for i = #entries, 1, -1 do
		if entries[i].name == name then table.remove(entries, i) end
	end
end

-- "Name, 34 Rogue, Booty Bay" to the chat picked under "Announce to".
local CHANNELS = { Party = "PARTY", Raid = "RAID", Guild = "GUILD", Say = "SAY" }
local function announce(entry)
	local where = plain(GetSubZoneText())
	if type(where) ~= "string" or where == "" then where = plain(GetZoneText()) or "" end
	local level = entry.level and entry.level > 0 and tostring(entry.level) or "??"
	local text = ("%s, %s %s, %s"):format(entry.name, level, entry.className or "", where)
	local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
	if send then pcall(send, text, CHANNELS[tool.db.announce] or "PARTY") end
end

tool.buttons = {
	{ text = "Clear pins", onClick = function()
		wipe(pins())
		dropUnpinned()
	end },
	{ text = "Clear ignores", onClick = function() wipe(ignored()) end },
	{ text = "Grudge list", onClick = function() if DanTools.GrudgeWindow then DanTools.GrudgeWindow() end end },
}

-- Right-clicking a row: a small menu at the cursor to pin that player, and to add them to the Grudge
-- list or take them off. It goes away by itself if left alone.
local menu
function openMenu(entry)
	if not menu then
		menu = CreateFrame("Frame", nil, UIParent)
		menu:SetFrameStrata("DIALOG")
		menu:SetSize(130, 48)
		menu.items = {}
		local function item(row, onClick)
			local b = CreateFrame("Button", nil, menu, "UIPanelButtonTemplate")
			b:SetSize(130, 24)
			menu.items[row] = b
			b:SetScript("OnClick", function()
				menu:Hide()
				onClick(menu.entry)
				redraw()
			end)
			return b
		end
		menu.pin = item(1, function(picked) DanTools.EnemyPin(picked.name, picked.class) end)
		menu.grudge = item(2, function(picked)
			if not DanTools.GrudgeToggle(picked.name) and tool.db.grudgeOnly and not picked.pinned then
				for i = #entries, 1, -1 do
					if entries[i].name == picked.name then table.remove(entries, i) end
				end
			end
		end)
		menu.announce = item(3, announce)
		menu.announce:SetText("Announce")
		menu.ignore = item(4, function(picked) ignore(picked.name) end)
		menu.ignore:SetText("Ignore")
		menu:SetScript("OnUpdate", function(self, dt)
			self.away = self:IsMouseOver() and 0 or self.away + dt
			if self.away > 2.5 then self:Hide() end
		end)
	end
	menu.entry, menu.away = entry, 0
	menu.pin:SetText(pins()[entry.name] and "Unpin" or "Pin")
	local grudgeTool = DanTools.byKey.grudge
	local grudgeOn = grudgeTool and grudgeTool.db.enabled and DanTools.GrudgeToggle and true or false
	menu.grudge:SetShown(grudgeOn)
	if grudgeOn then menu.grudge:SetText(DanTools.GrudgeEntry(entry.name) and "Remove grudge" or "Add grudge") end
	menu.announce:SetShown(not entry.unseen)
	local at = 0
	for _, b in ipairs(menu.items) do
		if b:IsShown() then
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", 0, -at * 24)
			at = at + 1
		end
	end
	menu:SetHeight(at * 24)
	local x, y = GetCursorPosition()
	local scale = UIParent:GetEffectiveScale()
	menu:ClearAllPoints()
	menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 2, y / scale - 2)
	menu:Show()
end

local function note(unit)
	if not tool.db.list or not plain(UnitExists(unit)) or not isEnemyPlayer(unit) then return end
	local name, first = DanTools.FullName(unit)
	if not name or ignored()[name] then return end
	local at
	for i, e in ipairs(entries) do
		if e.name == name then at = i end
	end
	if plain(UnitIsDead(unit)) then -- a corpse comes off the list
		if at and not entries[at].pinned then
			table.remove(entries, at)
			redraw()
		end
		return
	end
	local grudge = DanTools.GrudgeEntry and DanTools.GrudgeEntry(name)
	local pin = pins()[name]
	if tool.db.grudgeOnly and not grudge and not pin then return end
	local now = GetTime()
	local entry = at and entries[at]
	-- new to the list, or back after long enough out of sight: the only times the alert may sound
	local arrived = not entry or entry.unseen or now - entry.seenAt > REALERT
	if not entry then
		entry = { name = name, first = first }
		entries[#entries + 1] = entry
	end
	local _, class = UnitClass(unit)
	entry.class, entry.grudge = plain(class), grudge and true or false
	entry.level, entry.className = plain(UnitLevel(unit)), plain((UnitClass(unit)))
	entry.text, entry.seenAt, entry.unseen = describe(unit, name, entry.class), now, nil
	if pin then pin.class, pin.text = entry.class, entry.text end
	if #entries > KEEP then -- full: whoever was seen longest ago goes, pinned players aside
		local oldest
		for i, e in ipairs(entries) do
			if not pins()[e.name] and (not oldest or e.seenAt < entries[oldest].seenAt) then oldest = i end
		end
		if oldest then table.remove(entries, oldest) end
	end
	if arrived and (not alerted[name] or now - alerted[name] > REALERT) then
		alerted[name] = now
		alertSound(grudge, now)
		if grudge and tool.db.warn and RaidNotice_AddMessage and RaidWarningFrame then
			RaidNotice_AddMessage(RaidWarningFrame, name, ChatTypeInfo["RAID_WARNING"])
		end
	end
	redraw()
end

local function inBattleground()
	local _, kind = IsInInstance()
	return kind == "pvp" or kind == "arena"
end

local tick = 0
tool.frame:SetScript("OnUpdate", function(_, dt)
	tick = tick + dt
	if tick < 1 then return end
	tick = 0
	if not inBattleground() then
		for _, plate in ipairs(C_NamePlate.GetNamePlates()) do -- whoever is still in view stays listed
			local unit = plate.UnitFrame and plain(plate.UnitFrame.unit)
			if unit then note(unit) end
		end
		note("target") -- stays listed while targeted, and comes off if it dies
	end
	local now = GetTime()
	for i = #entries, 1, -1 do
		if not entries[i].pinned and now - entries[i].seenAt > tool.db.stay then table.remove(entries, i) end
	end
	redraw() -- also keeps the buttons over the rows after the display is moved or resized
end)
tool.frame:SetScript("OnEvent", function(_, event, unit)
	if inBattleground() then return end
	if event == "NAME_PLATE_UNIT_ADDED" then
		unit = plain(unit)
		if unit then note(unit) end
	elseif event == "PLAYER_TARGET_CHANGED" then
		note("target")
	else
		note("mouseover")
	end
end)

function tool:OnOption(key, value)
	if key == "grudgeOnly" and value then -- the others come off now, not when their time runs out
		for i = #entries, 1, -1 do
			if not entries[i].grudge and not entries[i].pinned then table.remove(entries, i) end
		end
	end
	if key == "list" then applyList() end
	if key == "grudgeOn" then syncGrudge() end
	if self.db.enabled and self.db.list then redraw() else syncRows() end
end

-- The Grudge list is its own hidden tool (Grudge.lua), switched from here: on while this tool and
-- "Grudge list" both are.
function syncGrudge()
	local grudge = DanTools.byKey.grudge
	if grudge and grudge.db then DanTools:SetEnabled(grudge, tool.db.enabled and tool.db.grudgeOn) end
end

-- "Enemy list" off: nothing is listed and the display is gone, while the Grudge list carries on.
function applyList()
	local frame = tool.frame
	frame:UnregisterAllEvents()
	if tool.db.enabled and tool.db.list then
		frame:Show()
		frame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
		frame:RegisterEvent("PLAYER_TARGET_CHANGED")
		frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
		redraw()
	else
		frame:Hide()
		wipe(entries)
		wipe(shown)
		syncRows()
	end
end

-- Enemy Alert and Grudge List were two tools: the first run after they became one carries over
-- which of them was on.
function tool:OnLoad()
	local db, grudge = self.db, DanTools.byKey.grudge
	if db.ownSound == false then db.soundPick = "Ping" end -- "Custom sound" off, from before sounds could be picked
	db.ownSound = nil
	if not db.grudgeClip then -- once: the grudge alert has its own clip now, in place of the raid warning it began with
		db.grudgeClip = true
		if db.grudgePick == "Raid warning" then db.grudgePick = "Dan: Grudge" end
	end
	if not db.merged then
		db.merged = true
		local listWas, grudgeWas = db.enabled, grudge and grudge.db.enabled
		if listWas or grudgeWas then
			db.list, db.grudgeOn, db.enabled = listWas and true or false, grudgeWas and true or false, true
		end
	end
	if grudge then grudge.db.enabled = db.enabled and db.grudgeOn and true or false end
end

function tool:OnEnable()
	applyList()
	syncGrudge()
end

function tool:OnDisable()
	applyList()
	syncGrudge()
end
