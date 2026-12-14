-- NPC Watch: tells you when an NPC you are after comes into view. A name is watched because a quest
-- in your log needs exactly one of it killed, or because you added it: "/watch Name", "/watch" with it
-- targeted, or the box on this tool's settings page. The same again takes a name off.
-- A watched NPC is noticed when its nameplate appears, or when it is under your cursor or targeted.
-- Then its name lands mid-screen with a sound and, outside a group, it gets a skull over its head.
-- "Target watched NPC" in the game's key bindings targets whichever watched NPC is near: addons can't
-- target for you, so the key runs "/targetexact" for each watched name. That list of names can't be
-- changed in a fight, so a name added mid-fight is on the key once the fight is over.

local _, DanTools = ...
local plain = DanTools.plain

local tool = DanTools:AddTool({
	key = "npcwatch",
	name = "NPC Watch",
	desc = "Alerts when a watched NPC is near",
	display = { width = 180, lines = 6, icons = true, pos = { "CENTER", "CENTER", 300, 40 }, hideIdle = true },
	options = {
		{ key = "list", label = "List", default = true },
		{ key = "quests", label = "Quest targets", default = true },
		{ key = "mark", label = "Skull", default = true },
		{ key = "sound", label = "Sound", default = true },
		{ key = "pick", label = "Plays", type = "choice", choices = DanTools.SOUND_CHOICES, default = "Dan: Spotted",
			needs = "sound", clip = "Spotted" },
	},
})
tool.sounds = { { toggle = "sound", pick = "pick" } }

local AGAIN = 60       -- seconds before the same NPC is announced again
local SHOW_FOR, FADE = 3, 0.8
local SKULL = 8
local MACRO_MAX = 255  -- the most text a button's macro may hold
local ROWS = 10

_G["BINDING_HEADER_DANTOOLS"] = "DanTools"
_G["BINDING_NAME_CLICK DanToolsNpcWatchTarget:LeftButton"] = "Target watched NPC"

local quest = {}   -- lower-case name -> the name as the quest gives it
local questZone = {} -- lower-case name -> the zone its quest is listed under
local told = {}    -- lower-case name -> when it was last announced
local refreshList  -- redraws the settings page's list, once that page has been opened

local function manual()
	tool.db.names = tool.db.names or {}
	return tool.db.names
end

local function watched(name)
	local key = name:lower()
	return manual()[key] or (tool.db.quests and quest[key]) or nil
end

-- "Kurzen Commander slain: 0/1" and "0/1 Kurzen Commander slain" both give "Kurzen Commander".
-- Anything that isn't a kill ("Tower Four marked", "Scout the camp") gives nothing: the game files
-- those under the same kind of objective, but there is no NPC of that name to look for.
local function objectiveName(text)
	local name = text:match("^(.-)%s*:%s*%d+%s*/%s*%d+$") or text:match("^%d+%s*/%s*%d+%s+(.+)$") or text
	local kill
	for _, word in ipairs({ "slain", "killed", "defeated" }) do
		local cut, found = name:gsub("%s+" .. word .. "$", "")
		if found > 0 then name, kill = cut, true end
	end
	if not kill then return "" end
	return (name:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- The names your quests want one of.
local function readQuests()
	wipe(quest)
	wipe(questZone)
	local header
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and C_QuestLog.GetQuestObjectives) then return end
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info and info.isHeader then header = info.title end
		if info and not info.isHeader and not info.isHidden and info.questID then
			for _, o in ipairs(C_QuestLog.GetQuestObjectives(info.questID) or {}) do
				if o.type == "monster" and o.numRequired == 1 and not o.finished and o.text and o.text ~= "" then
					local name = objectiveName(o.text)
					if name ~= "" then
						quest[name:lower()] = name
						questZone[name:lower()] = header
					end
				end
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- The key: a hidden button whose macro targets each watched name in turn.

local targeter = CreateFrame("Button", "DanToolsNpcWatchTarget", UIParent, "SecureActionButtonTemplate")
targeter:RegisterForClicks("AnyUp", "AnyDown") -- the game's setting picks which of the two acts
targeter:SetAttribute("type", "macro")
local macroQueued

local function setMacro()
	macroQueued = false
	if InCombatLockdown() then
		macroQueued = true -- the end of the fight comes back to it
		return
	end
	local lines, length, seen = {}, 0, {}
	local function take(names)
		for key, name in pairs(names) do
			local line = "/targetexact " .. name
			if not seen[key] and length + #line + 1 <= MACRO_MAX then
				seen[key] = true
				lines[#lines + 1] = line
				length = length + #line + 1
			end
		end
	end
	if tool.db.enabled then
		take(manual()) -- yours first, should they not all fit
		if tool.db.quests then take(quest) end
	end
	targeter:SetAttribute("macrotext", table.concat(lines, "\n"))
end

---------------------------------------------------------------------------------------------------
-- The alert

local banner

local function show(name)
	if not banner then
		banner = CreateFrame("Frame", nil, UIParent)
		banner:SetFrameStrata("FULLSCREEN_DIALOG")
		banner:SetSize(10, 10)
		banner:SetPoint("CENTER", 0, 160)
		banner.text = banner:CreateFontString(nil, "OVERLAY")
		banner.text:SetFont(STANDARD_TEXT_FONT, 40, "THICKOUTLINE")
		banner.text:SetPoint("CENTER")
		banner.text:SetTextColor(1, 0.82, 0)
		banner:SetScript("OnUpdate", function(self, dt)
			self.age = self.age + dt
			local left = SHOW_FOR - self.age
			if left <= 0 then
				self:Hide()
			else
				self:SetAlpha(math.min(left / FADE, 1))
			end
		end)
	end
	banner.text:SetText(name)
	banner.age = 0
	banner:SetAlpha(1)
	banner:Show()
end

local function check(unit)
	if not tool.db.enabled or not plain(UnitExists(unit)) then return end
	local name = plain(UnitName(unit)) -- hidden from addons inside dungeons
	if type(name) ~= "string" or name == "" then return end
	local shown = watched(name)
	if not shown or plain(UnitIsDead(unit)) then return end
	if tool.db.mark and not IsInGroup() and not plain(GetRaidTargetIndex(unit)) then
		pcall(SetRaidTarget, unit, SKULL)
	end
	local key, now = name:lower(), GetTime()
	if told[key] and now - told[key] < AGAIN then
		told[key] = now -- still in view: the wait starts over, so it speaks up again only after it has been gone a while
		return
	end
	told[key] = now
	show(name)
	if tool.db.sound then DanTools.PlayPick(tool.db.pick, "Spotted") end
	print("|cffffd100DanTools|r " .. name)
end

---------------------------------------------------------------------------------------------------
-- The list: the watched NPCs for where you are. Yours are always on it; a quest's are on it in that
-- quest's zone; one that is in view is on it wherever you are, in green with a skull.
-- Clicking a row targets that NPC. Only the game's own "secure" buttons may target, and those can't
-- be changed, shown, hidden or moved during combat, so an invisible one sits over each row and is
-- set up between fights. A row that turns up mid-fight is text only until the fight ends.

local PAD = DanTools.PAD
local SKULL_ICON = [[Interface\TargetingFrame\UI-RaidTargetingIcon_8]]
local HOVER = [[Interface\QuestFrame\UI-QuestTitleHighlight]]
local getCVar = C_CVar and C_CVar.GetCVar or GetCVar
local PRESS_OR_RELEASE = getCVar and getCVar("ActionButtonUseKeyDown") ~= nil

local near = {}      -- nameplate unit -> the lower-case name of the watched NPC it shows
local listed = {}    -- the rows now: { key, name, near }
local rows, rowsState = {}, nil
local syncRows
for i = 1, #tool.lines do
	local row = CreateFrame("Button", "DanToolsNpcWatchRow" .. i, UIParent, "SecureActionButtonTemplate")
	row:SetFrameLevel(tool.frame:GetFrameLevel() + 5)
	if PRESS_OR_RELEASE then row:RegisterForClicks("AnyUp", "AnyDown") else row:RegisterForClicks("AnyUp") end
	row:SetAttribute("useOnKeyDown", false)
	row:SetAttribute("type1", "macro")
	row:SetHighlightTexture(HOVER, "ADD")
	if row.SetPassThroughButtons then pcall(row.SetPassThroughButtons, row, "RightButton", "MiddleButton") end
	-- The buttons lie over the list and would swallow a drag: hand it on to the list itself.
	row:RegisterForDrag("LeftButton")
	row:SetScript("OnDragStart", function()
		local start = tool.frame:GetScript("OnDragStart")
		if start then start(tool.frame) end
	end)
	row:SetScript("OnDragStop", function()
		local stop = tool.frame:GetScript("OnDragStop")
		if stop then stop(tool.frame) end
		C_Timer.After(0, function() rowsState = nil; if syncRows then syncRows() end end)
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

function syncRows()
	if InCombatLockdown() then return end
	local frame = tool.frame
	local on = tool.db.enabled and tool.db.list
	local state = { tostring(on), tostring((frame:GetCenter())), tostring(frame:GetTop()), frame:GetWidth(),
		tool.db.look and tool.db.look.size or 12 }
	for _, entry in ipairs(listed) do state[#state + 1] = entry.name end
	state = table.concat(state, "|")
	if state == rowsState then return end
	rowsState = state
	for i, row in ipairs(rows) do
		local entry = on and listed[i]
		if entry and placeRow(row, i) then
			row:SetAttribute("macrotext1", "/targetexact " .. entry.name)
			row:Show()
		else
			row:Hide()
		end
	end
end

local function relist()
	wipe(listed)
	local seen, inView = {}, {}
	for _, key in pairs(near) do inView[key] = true end
	local zone, real = plain(GetZoneText()), plain(GetRealZoneText())
	local function take(key, name, isNear)
		if seen[key] or #listed >= #tool.lines then return end
		seen[key] = true
		listed[#listed + 1] = { key = key, name = name, near = isNear }
	end
	if tool.db.enabled and tool.db.list then
		for key in pairs(inView) do -- in view first
			local name = manual()[key] or (tool.db.quests and quest[key])
			if name then take(key, name, true) end
		end
		local rest = {}
		for key, name in pairs(manual()) do rest[#rest + 1] = { key, name } end
		for key, name in pairs(tool.db.quests and quest or {}) do
			local where = questZone[key]
			if where and (where == zone or where == real) then rest[#rest + 1] = { key, name } end
		end
		table.sort(rest, function(a, b) return a[2] < b[2] end)
		for _, entry in ipairs(rest) do take(entry[1], entry[2], false) end
	end
	local texts, idle = {}, #listed == 0
	for i, line in ipairs(tool.lines) do
		local entry = listed[i]
		texts[i] = entry and (entry.near and ("|cff40ff40" .. entry.name .. "|r") or entry.name) or ""
		if line.back then line.back:Hide() end
		if entry and line.icon then
			line.icon:SetTexture(SKULL_ICON)
			line.icon:SetDesaturated(not entry.near)
			line.icon:SetAlpha(entry.near and 1 or 0.35)
		end
	end
	if idle then texts[1] = "|cffffd100Watch|r --" end
	local relayout = (tool.lines[1].noIcon or false) ~= idle
	tool.lines[1].noIcon = idle -- the placeholder is plain text, with no icon
	DanTools:SetLines(tool, unpack(texts, 1, #tool.lines))
	if relayout then DanTools:Layout(tool) end
	DanTools:SetIdle(tool, idle)
	syncRows()
end

-- A nameplate came or went: whether it shows a watched NPC.
local function plate(unit, gone)
	local key
	if not gone and plain(UnitExists(unit)) and not plain(UnitIsDead(unit)) then
		local name = plain(UnitName(unit))
		if type(name) == "string" and watched(name) then key = name:lower() end
	end
	if near[unit] ~= key then
		near[unit] = key
		relist()
	end
end

local function checkPlates()
	if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
	for _, frame in ipairs(C_NamePlate.GetNamePlates()) do
		local unit = frame.UnitFrame and plain(frame.UnitFrame.unit)
		if type(unit) == "string" then
			check(unit)
			plate(unit)
		end
	end
end

local function changed()
	setMacro()
	for unit in pairs(near) do plate(unit) end -- a name taken off may still be in view
	checkPlates()
	relist()
	if refreshList then refreshList() end
end

-- Adds a name, or takes it off if it's there.
local function toggle(name)
	name = name:gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" then return end
	local names, key = manual(), name:lower()
	if names[key] then
		names[key] = nil
		print("|cffffd100DanTools|r - " .. name)
	else
		names[key] = name
		told[key] = nil
		print("|cffffd100DanTools|r + " .. name)
	end
	changed()
end

SLASH_DANTOOLSWATCH1 = "/watch"
SlashCmdList.DANTOOLSWATCH = function(msg)
	if not tool.db then return end
	msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if msg ~= "" then return toggle(msg) end
	local target = plain(UnitExists("target")) and plain(UnitName("target"))
	if type(target) == "string" then return toggle(target) end
	local list = {}
	for _, name in pairs(manual()) do list[#list + 1] = name end
	for key, name in pairs(tool.db.quests and quest or {}) do
		if not manual()[key] then list[#list + 1] = name end
	end
	table.sort(list)
	print("|cffffd100DanTools|r " .. (#list > 0 and table.concat(list, ", ") or "-"))
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, unit)
	if event == "NAME_PLATE_UNIT_ADDED" then
		unit = plain(unit)
		if type(unit) == "string" then
			check(unit)
			plate(unit)
		end
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		unit = plain(unit)
		if type(unit) == "string" then plate(unit, true) end
	elseif event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" then
		relist()
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		check("mouseover")
	elseif event == "PLAYER_TARGET_CHANGED" then
		check("target")
	elseif event == "PLAYER_REGEN_ENABLED" then
		if macroQueued then setMacro() end
		syncRows()
	else -- the quest log changed
		readQuests()
		changed()
	end
end)

function tool:OnLoad()
	if not self.db.ownClip then -- once: its own clip, in place of the raid warning it began with
		self.db.ownClip = true
		if self.db.pick == "Raid warning" then self.db.pick = "Dan: Spotted" end
	end
end

function tool:OnEnable()
	for _, event in ipairs({ "NAME_PLATE_UNIT_ADDED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_ENABLED",
		"PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "NAME_PLATE_UNIT_REMOVED", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED" }) do
		pcall(events.RegisterEvent, events, event)
	end
	readQuests()
	changed()
end

function tool:OnDisable()
	events:UnregisterAllEvents()
	events:RegisterEvent("PLAYER_REGEN_ENABLED") -- to empty the key's macro and the rows if this was switched off mid-fight
	setMacro()
	wipe(near)
	relist()
end

function tool:OnOption()
	changed()
end

---------------------------------------------------------------------------------------------------
-- The settings page: a box to add a name, and the names watched. Yours have an "x"; a quest's are gray.

function tool:BuildPreview(parent)
	local frame = CreateFrame("Frame", nil, parent)
	local width, rowHeight = 240, 18
	frame:SetSize(width, 26 + ROWS * rowHeight)

	local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
	box:SetSize(width - 12, 20)
	box:SetPoint("TOPLEFT", 8, 0)
	box:SetAutoFocus(false)
	box:SetScript("OnEnterPressed", function(self)
		toggle(self:GetText())
		self:SetText("")
		self:ClearFocus()
	end)
	box:SetScript("OnEscapePressed", box.ClearFocus)

	local rows = {}
	for i = 1, ROWS do
		local row = CreateFrame("Frame", nil, frame)
		row:SetSize(width, rowHeight)
		row:SetPoint("TOPLEFT", 4, -26 - (i - 1) * rowHeight)
		row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		row.text:SetPoint("LEFT")
		row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
		row.remove:SetSize(18, 18)
		row.remove:SetPoint("RIGHT")
		row.remove:SetScript("OnClick", function() toggle(row.name) end)
		rows[i] = row
	end

	local function redraw()
		local list = {}
		for key, name in pairs(manual()) do list[#list + 1] = { name = name, own = true } end
		for key, name in pairs(tool.db.quests and quest or {}) do
			if not manual()[key] then list[#list + 1] = { name = name } end
		end
		table.sort(list, function(a, b)
			if (a.own or false) ~= (b.own or false) then return a.own or false end
			return a.name < b.name
		end)
		for i, row in ipairs(rows) do
			local entry = list[i]
			row:SetShown(entry ~= nil)
			if entry then
				row.name = entry.name
				row.text:SetText(entry.name)
				if entry.own then row.text:SetTextColor(1, 1, 1) else row.text:SetTextColor(0.6, 0.6, 0.6) end
				row.remove:SetShown(entry.own or false)
			end
		end
	end
	refreshList = redraw
	return frame, frame:GetHeight(), redraw
end
