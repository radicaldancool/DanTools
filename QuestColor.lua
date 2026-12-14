-- Quest Colors: gives each kind of quest its own colors, wherever a quest is shown: Questie's map and minimap
-- icons, the quest log list, the tracker, objective lines and the quest page. A kind has one color or two (top and
-- bottom); a quest new to Forever takes that color as its second one, so both facts show at once.
--
-- What kind a quest is comes from Questie's data when Questie is loaded, else only from the game's quest tag.
-- "New to Forever" is any quest ID above the last one of original Classic.
--
-- Questie is addon code like this. On the game's own frames only widget calls are made (text, text color, an
-- extra texture), from secure hooks.

local _, DanTools = ...

local tool = DanTools:AddTool({
	key = "questcolor",
	name = "Quest Colors",
	desc = "Colors quests by kind",
	options = {
		{ key = "icons", label = "Map icons", default = true },
		{ key = "log", label = "Quest log", default = true },
		{ key = "tracker", label = "Tracker", default = true },
		{ key = "objectives", label = "Objectives", default = true },
		{ key = "parchment", label = "Quest page", default = true },
		{ key = "wash", label = "Page tint (%)", type = "number", default = 35, min = 10, max = 80, step = 5, needs = "parchment" },
	},
})

local LAST_CLASSIC_ID = 9665
local YELLOW = { 1, 0.82, 0.1 } -- stands in as the top color of a new quest whose kind has no color

-- In order: the first kind a quest fits is its kind. "new" is not a kind, it adds the second color.
local KINDS = {
	{ key = "rep", label = "Reputation", c1 = { 0.2, 1, 0.2 } },
	{ key = "dungeon", label = "Dungeon", c1 = { 0.72, 0.42, 1 } },
	{ key = "raid", label = "Raid", c1 = { 1, 0.5, 0.1 } },
	{ key = "pvp", label = "PvP", c1 = { 0.9, 0.15, 0.15 } },
	{ key = "group", label = "Group", c1 = { 1, 0.55, 0.4 } },
	{ key = "class", label = "Class", c1 = { 1, 0.7, 0.85 } },
	{ key = "profession", label = "Profession", c1 = { 0.85, 0.7, 0.45 } },
	{ key = "event", label = "Event", c1 = { 1, 1, 1 } },
	{ key = "repeatable", label = "Repeatable", c1 = { 0.3, 0.65, 1 } },
	{ key = "normal", label = "Normal", c1 = { 1, 0.82, 0.1 }, off = true },
	{ key = "new", label = "New", c1 = { 0.2, 0.9, 0.8 }, single = true },
}

local CLOTH = { "Donation of Wool", "Donation of Silk", "Donation of Mageweave", "Donation of Runecloth", "Additional Runecloth" }

local SORTS = { -- Questie's names for the quest log categories that are not zones
	class = { "WARLOCK", "WARRIOR", "SHAMAN", "PALADIN", "MAGE", "ROGUE", "HUNTER", "PRIEST", "DRUID", "DEATHKNIGHT", "MONK" },
	profession = { "HERBALISM", "FISHING", "BLACKSMITHING", "ALCHEMY", "LEATHERWORKING", "ENGINEERING", "TAILORING",
		"COOKING", "FIRST_AID", "INSCRIPTION", "JEWELCRAFTING", "ARCHAEOLOGY" },
	event = { "HALLOWS_END", "SEASONAL", "DAY_OF_THE_DEAD", "DARKMOON_FAIRE", "LUNAR_FESTIVAL", "MIDSUMMER", "BREWFEST",
		"NOBLEGARDEN", "PILGRIMS_BOUNTY", "LOVE_IS_IN_THE_AIR", "CHILDRENS_WEEK", "HARVEST_FESTIVAL" },
	rep = { "REPUTATION" },
	pvp = { "BATTLEGROUNDS" },
}

local TAGS = { [81] = "dungeon", [85] = "dungeon", [62] = "raid", [88] = "raid", [89] = "raid", [41] = "pvp", [1] = "group", [21] = "class", [82] = "event" }

local map, quests -- Questie's QuestieMap and QuestieDB
local sortKind -- zoneOrSort -> kind, built once Questie is there
local rev = 0 -- goes up whenever colors may have changed
local kindCache = {}
local refreshAll

local function enabled()
	return tool.db and tool.db.enabled
end

local function entry(key)
	return tool.db.types[key]
end

local function secret(value)
	return issecretvalue and issecretvalue(value) or false
end

-- ---------------------------------------------------------------- what a quest is

local function query(id, field)
	if not (quests and quests.QueryQuestSingle) then return end
	local ok, value = pcall(quests.QueryQuestSingle, id, field)
	if ok then return value end
end

local asked, waiting = {}, false

-- The game's own tag comes first, so a quest is colored as the quest log labels it. Questie's tag list has
-- corrections from other versions of the game (The Darkstone Tablet as a raid quest); it only fills in where the
-- game has no tag. The game can answer empty the first time it is asked: look again once, a moment later.
local function tagOf(id)
	local tag, label
	if C_QuestLog and C_QuestLog.GetQuestTagInfo then
		local info = C_QuestLog.GetQuestTagInfo(id)
		if type(info) == "table" then tag, label = info.tagID, info.tagName end
	elseif GetQuestTagInfo then
		tag, label = GetQuestTagInfo(id)
	end
	if tag == nil and quests and quests.GetQuestTagInfo then
		local ok, a, b = pcall(quests.GetQuestTagInfo, id)
		if ok then tag, label = a, b end
	end
	if tag == nil and label == nil and not asked[id] then
		asked[id] = true
		if not waiting then
			waiting = true
			C_Timer.After(3, function() waiting = false; refreshAll() end)
		end
	end
	return tag
end

local function sorts()
	if sortKind or not (quests and quests.sortKeys) then return sortKind end
	sortKind = {}
	for kind, names in pairs(SORTS) do
		for _, name in ipairs(names) do
			local key = quests.sortKeys[name]
			if key then sortKind[key] = kind end
		end
	end
	return sortKind
end

local function isRep(id, repeatable, sorted)
	if sorted == "rep" then return true end
	local reward = query(id, "reputationReward")
	if repeatable and type(reward) == "table" and next(reward) then return true end
	local name = query(id, "name")
	if type(name) == "string" then
		for _, part in ipairs(CLOTH) do
			if name:find(part, 1, true) then return true end
		end
	end
	return false
end

local function findKind(id)
	local tagged = TAGS[tagOf(id) or 0]
	local flags = query(id, "specialFlags")
	local repeatable = type(flags) == "number" and bit.band(flags, 1) ~= 0
	local sort = query(id, "zoneOrSort")
	local sorted = sort and sorts() and sortKind[sort]
	if isRep(id, repeatable, sorted) then return "rep" end
	if tagged == "dungeon" or tagged == "raid" then return tagged end
	if tagged == "pvp" or sorted == "pvp" then return "pvp" end
	if tagged == "group" then return "group" end
	local classes = query(id, "requiredClasses")
	if tagged == "class" or sorted == "class" or (type(classes) == "number" and classes > 0) then return "class" end
	if sorted == "profession" or type(query(id, "requiredSkill")) == "table" then return "profession" end
	if tagged == "event" or sorted == "event" then return "event" end
	if quests and quests.IsActiveEventQuest then
		local ok, active = pcall(quests.IsActiveEventQuest, id)
		if ok and active then return "event" end
	end
	if repeatable then return "repeatable" end
	return "normal"
end

local function kindOf(id)
	local kind = kindCache[id]
	if not kind then
		kind = findKind(id)
		kindCache[id] = kind
	end
	return kind
end

-- A quest's colors: top, bottom (nil for one color), the color that stands for it alone, and whether the top is
-- only the stand-in yellow.
local function colors(id)
	if type(id) ~= "number" or id <= 0 or not enabled() then return end
	local t = entry(kindOf(id))
	local c1 = t and t.on and t.c1 or nil
	local c2 = c1 and t.c2 or nil
	local fresh = entry("new")
	if fresh.on and id > LAST_CLASSIC_ID then
		if c1 then return c1, fresh.c1, c1, false end
		return YELLOW, fresh.c1, fresh.c1, true
	end
	if c1 then return c1, c2, c1, false end
end

-- One color for places that take only one.
local function main(id)
	local _, _, color = colors(id)
	return color
end

-- ---------------------------------------------------------------- text

local function strip(text)
	return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function code(r, g, b)
	return ("|cff%02x%02x%02x"):format(r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5)
end

-- The text in one color, or fading from the first to the second across its letters.
local function blend(text, c1, c2)
	if not c2 or text:find("|", 1, true) then
		return code(c1[1], c1[2], c1[3]) .. text .. "|r"
	end
	local letters = {}
	for letter in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do letters[#letters + 1] = letter end
	local last = math.max(1, #letters - 1)
	for i, letter in ipairs(letters) do
		if letter ~= " " then
			local f = (i - 1) / last
			letters[i] = code(c1[1] + (c2[1] - c1[1]) * f, c1[2] + (c2[2] - c1[2]) * f, c1[3] + (c2[3] - c1[3]) * f) .. letter
		end
	end
	return table.concat(letters) .. "|r"
end

-- A name fading from its first color at the top to its second at the bottom. Text takes one color per letter, so
-- copies of the name lie over it, each a little further along and each cut down to its own band of the height.
-- While they show, the name underneath is made see-through, so nothing is drawn twice.
local BANDS = 8
local shades = setmetatable({}, { __mode = "k" })

local function unshade(fs, s)
	if not s then return end
	s.frame:Hide()
	if s.hid then
		s.hid = false
		fs:SetAlpha(1)
	end
end

local function shade(fs, plain, c1, c2)
	local s = shades[fs]
	local parent = fs:GetParent()
	local font, size, flags = fs:GetFont()
	local words = fs.GetStringHeight and fs:GetStringHeight() or 0
	if not (c2 and plain and parent and font and size and words >= 1 and fs:IsShown()) or plain:find("|", 1, true) then
		return unshade(fs, s)
	end
	if not s then
		s = { frame = CreateFrame("Frame", nil, parent) }
		s.frame:SetAllPoints(fs)
		for i = 1, BANDS do
			local clip = CreateFrame("Frame", nil, s.frame)
			clip:SetClipsChildren(true)
			local copy = clip:CreateFontString(nil, "OVERLAY")
			copy:SetAllPoints(fs)
			s[i] = { clip = clip, copy = copy }
		end
		shades[fs] = s
	end
	-- Where the letters are: the words sit at the top, middle or bottom of the text's box, and on one line the
	-- letters themselves fill only the middle of the line.
	local box = fs:GetHeight()
	if not box or box < words then box = words end
	local justify = fs:GetJustifyV()
	local top = justify == "BOTTOM" and (box - words) or justify == "TOP" and 0 or (box - words) / 2
	local from, to = top, top + words
	if words < size * 1.7 then from, to = top + words * 0.18, top + words * 0.86 end
	local sx, sy = 0, 0
	local sr, sg, sb, sa = 0, 0, 0, 0
	if fs.GetShadowOffset then sx, sy = fs:GetShadowOffset() end
	if fs.GetShadowColor then sr, sg, sb, sa = fs:GetShadowColor() end
	-- Band edges land on whole screen pixels: an edge part way through a pixel shows as a line across the letters.
	local pixel, topAt = 0, fs:GetTop()
	if PixelUtil and PixelUtil.GetPixelToUIUnitFactor and fs.GetEffectiveScale then
		local scale = fs:GetEffectiveScale()
		if scale and scale > 0 then pixel = PixelUtil.GetPixelToUIUnitFactor() / scale end
	end
	local function snap(offset)
		if pixel <= 0 or not topAt then return offset end
		return topAt - math.floor((topAt - offset) / pixel + 0.5) * pixel
	end
	local edge = {}
	for i = 1, BANDS - 1 do edge[i] = snap(from + (to - from) * i / BANDS) end
	for i = 1, BANDS do
		local clip, copy = s[i].clip, s[i].copy
		local upper = i == 1 and -4 or edge[i - 1]
		local lower = i == BANDS and box + 4 or edge[i]
		clip:SetShown(lower - upper > 0.01)
		-- Each band runs a little way under the next, which is drawn over it: no gap is left between two bands
		-- for the dark background to show through.
		if i < BANDS then lower = lower + math.max(pixel * 2, 1.5) end
		clip:SetFrameLevel(s.frame:GetFrameLevel() + i)
		clip:ClearAllPoints()
		clip:SetPoint("TOPLEFT", fs, "TOPLEFT", -2, -upper)
		clip:SetPoint("BOTTOMRIGHT", fs, "TOPRIGHT", 2, -lower)
		copy:SetFont(font, size, flags)
		copy:SetShadowOffset(sx or 0, sy or 0)
		copy:SetShadowColor(sr or 0, sg or 0, sb or 0, sa or 0)
		copy:SetJustifyH(fs:GetJustifyH())
		copy:SetJustifyV(justify)
		if fs.CanWordWrap then copy:SetWordWrap(fs:CanWordWrap()) end
		if fs.GetMaxLines and copy.SetMaxLines then copy:SetMaxLines(fs:GetMaxLines() or 0) end
		copy:SetText(plain)
		local f = (i - 1) / (BANDS - 1)
		copy:SetTextColor(c1[1] + (c2[1] - c1[1]) * f, c1[2] + (c2[2] - c1[2]) * f, c1[3] + (c2[3] - c1[3]) * f)
	end
	s.frame:Show()
	s.hid = true
	fs:SetAlpha(0)
end

local marks = setmetatable({}, { __mode = "k" }) -- font string -> { plain = its own text, shown = what we set }
local busy = false

-- Colors a quest's name where it is written, or puts the name back.
local function mark(fs, id, on)
	local now = fs:GetText()
	if type(now) ~= "string" or now == "" or secret(now) then return end
	local m = marks[fs]
	local plain = (m and now == m.shown) and m.plain or strip(now)
	local c1, c2
	if on then c1, c2 = colors(id) end
	if c1 then
		local shown = blend(plain, c1)
		if shown ~= now then
			busy = true
			fs:SetText(shown)
			busy = false
		end
		shade(fs, plain, c1, c2)
		m = m or {}
		m.plain, m.shown = plain, shown
		marks[fs] = m
	elseif m then
		if now == m.shown then
			busy = true
			fs:SetText(m.plain)
			busy = false
		end
		marks[fs] = nil
		shade(fs)
	end
end

local function near(a, b)
	return math.abs(a - b) < 0.02
end

-- Colors plain white lines (objectives) and gives each its own color back once it is no longer wanted. A line the
-- game has colored itself, such as a finished objective, is left alone.
local function tinter()
	local set, pass = setmetatable({}, { __mode = "k" }), 0
	local self = {}
	function self.apply(fs, color)
		local r, g, b = fs:GetTextColor()
		local t = set[fs]
		local ours = t and near(r, t[1]) and near(g, t[2]) and near(b, t[3])
		if color then
			if ours or (near(r, g) and near(g, b) and r >= 0.75) then
				if not ours then t = { o = { r, g, b } } end
				t[1], t[2], t[3], t.pass = color[1], color[2], color[3], pass
				set[fs] = t
				fs:SetTextColor(color[1], color[2], color[3])
			else
				set[fs] = nil
			end
		elseif t then
			if ours then fs:SetTextColor(t.o[1], t.o[2], t.o[3]) end
			set[fs] = nil
		end
	end
	function self.finish() -- lines not seen this time around
		for fs, t in pairs(set) do
			if t.pass ~= pass then
				local r, g, b = fs:GetTextColor()
				if near(r, t[1]) and near(g, t[2]) and near(b, t[3]) then fs:SetTextColor(t.o[1], t.o[2], t.o[3]) end
				set[fs] = nil
			end
		end
		pass = pass + 1
	end
	return self
end

-- ---------------------------------------------------------------- Questie's map icons

local painted = setmetatable({}, { __mode = "k" }) -- icon frames we colored
local hooked = setmetatable({}, { __mode = "k" })
local seen = setmetatable({}, { __mode = "k" }) -- icon -> { data, rev, icon type, c1, c2 }: skips the lookup while Questie only fades it

local paint

-- Questie colors an icon again whenever it fades or redraws it, which wipes ours: follow each time.
local function follow(icon)
	if hooked[icon] then return end
	hooked[icon] = true
	hooksecurefunc(icon.texture, "SetVertexColor", function() paint(icon) end)
	if type(icon.UpdateTexture) == "function" then
		hooksecurefunc(icon, "UpdateTexture", function()
			seen[icon] = nil
			paint(icon)
		end)
	end
	icon.dtLow, icon.dtHigh = CreateColor(1, 1, 1, 1), CreateColor(1, 1, 1, 1)
end

local function restore(icon, data, tex)
	local s = seen[icon]
	tex:SetDesaturated(false)
	if icon.overlayTexture then
		icon.overlayTexture:SetDesaturated(false)
		icon.overlayTexture:SetVertexColor(1, 1, 1)
	end
	if tex.OLDSetVertexColor then tex:OLDSetVertexColor(tex.r or 1, tex.g or 1, tex.b or 1, tex.a or 1) end
	local used = Questie and Questie.usedIcons
	if s and s.data == data and used and used[data.Icon] and icon.SetQuestIcon then icon:SetQuestIcon(used[data.Icon]) end
	painted[icon] = nil
end

-- The "!" and "?" are yellow art, which a tint can only darken toward green or red. So the art is turned gray
-- first and then takes any color. The blue repeatable art is swapped for the yellow one, the gray art (low level,
-- not yet available) stays and so comes out dimmer.
function paint(icon)
	local data = type(icon) == "table" and icon.data
	local tex = data and icon.texture
	if not tex or type(tex.OLDSetVertexColor) ~= "function" then return end
	follow(icon)
	local s = seen[icon]
	if not (s and s.data == data and s.rev == rev and s.icon == data.Icon) then
		local c1, c2
		local kind = data.Type
		if tool.db.icons and (kind == "available" or kind == "complete") then
			c1, c2 = colors(data.Id or (data.QuestData and data.QuestData.Id))
		end
		if not c1 and painted[icon] then restore(icon, data, tex) end
		s = s or {}
		s.data, s.rev, s.icon, s.c1, s.c2 = data, rev, data.Icon, c1, c2
		seen[icon] = s
		if not c1 then return end
		local used = Questie and Questie.usedIcons
		if used and icon.SetQuestIcon then
			local art
			if kind == "complete" then
				art = data.Icon ~= Questie.ICON_TYPE_INCOMPLETE and used[Questie.ICON_TYPE_COMPLETE]
			else
				art = data.Icon ~= Questie.ICON_TYPE_AVAILABLE_GRAY and used[Questie.ICON_TYPE_AVAILABLE]
			end
			if art then icon:SetQuestIcon(art) end
		end
		painted[icon] = true
	end
	local c1, c2 = s.c1, s.c2
	if not c1 then return end
	-- A quest starter that is an object or item shows the "!" as a badge on the overlay; others as the picture.
	local badge = data.StarterType and icon.overlayTexture
	local target = badge or tex
	local r, g, b, a = 1, 1, 1, 1
	if badge then
		tex:SetDesaturated(false)
	else
		r, g, b, a = tex.r or 1, tex.g or 1, tex.b or 1, tex.a or 1 -- Questie's own fade and highlight stay
		if icon.overlayTexture then icon.overlayTexture:SetDesaturated(false) end
	end
	target:SetDesaturated(true)
	if c2 then
		icon.dtLow:SetRGBA(c2[1] * r, c2[2] * g, c2[3] * b, a)
		icon.dtHigh:SetRGBA(c1[1] * r, c1[2] * g, c1[3] * b, a)
		target:SetGradient("VERTICAL", icon.dtLow, icon.dtHigh)
	elseif badge then
		badge:SetVertexColor(c1[1], c1[2], c1[3])
	else
		tex:OLDSetVertexColor(c1[1] * r, c1[2] * g, c1[3] * b, a)
	end
end

local function sweep()
	if not map then return end
	for _, names in pairs(map.questIdFrames or {}) do
		for _, name in pairs(names) do
			local icon = _G[name]
			if icon then paint(icon) end
		end
	end
end

local function hookQuestie()
	if map or not QuestieLoader then return end
	local found = QuestieLoader:ImportModule("QuestieMap")
	if not (found and found.DrawWorldIcon) then return end
	map = found
	quests = QuestieLoader:ImportModule("QuestieDB")
	local draw = map.DrawWorldIcon
	map.DrawWorldIcon = function(...)
		local a, b = draw(...)
		if enabled() or painted[a] or painted[b] then
			paint(a)
			paint(b)
		end
		return a, b
	end
	refreshAll()
end

-- ---------------------------------------------------------------- quest log list

local logTint = tinter()

local function refreshLogNow()
	local scroll = QuestScrollFrame
	if not scroll then return end
	local db = tool.db
	local names = enabled() and db.log
	local lines = enabled() and db.objectives
	local pool = scroll.titleFramePool
	if pool and pool.EnumerateActive then
		for button in pool:EnumerateActive() do
			if button.Text then mark(button.Text, button.questID, names) end
		end
	end
	pool = scroll.objectiveFramePool
	if pool and pool.EnumerateActive then
		for line in pool:EnumerateActive() do
			if line.Text then
				-- a kind's own color only: a plain quest that is merely new keeps white lines, easier to read
				local c1, _, _, standIn = colors(line.questID)
				logTint.apply(line.Text, lines and c1 and not standIn and c1 or nil)
			end
		end
	end
	logTint.finish()
end

-- ---------------------------------------------------------------- trackers

local trackTint = tinter()
local questieLines = {}

local function titles()
	local found = {}
	if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
		for i = 1, C_QuestLog.GetNumQuestLogEntries() do
			local info = C_QuestLog.GetInfo(i)
			if info and not info.isHeader and info.title and info.questID then found[info.title] = info.questID end
		end
	elseif GetNumQuestLogEntries and GetQuestLogTitle then
		for i = 1, GetNumQuestLogEntries() do
			local title, _, _, isHeader, _, _, _, id = GetQuestLogTitle(i)
			if title and not isHeader and id then found[title] = id end
		end
	end
	return found
end

local function trackerRoot()
	return ObjectiveTrackerFrame or WatchFrame or QuestWatchFrame
end

-- The lines under a quest's name in its own block.
local function tintBlock(block, header, color)
	local function each(...)
		for i = 1, select("#", ...) do
			local region = select(i, ...)
			if region ~= header and region.GetObjectType and region:GetObjectType() == "FontString" then
				trackTint.apply(region, color)
			end
		end
	end
	each(block:GetRegions())
	for _, child in ipairs({ block:GetChildren() }) do
		if not (child.IsForbidden and child:IsForbidden()) then each(child:GetRegions()) end
	end
end

-- The game's tracker differs between clients, so it is read by what it shows: any text that is the name of a quest
-- in the log is that quest's title.
local function walk(frame, depth, known, root)
	if depth > 6 or (frame.IsForbidden and frame:IsForbidden()) then return end
	local db = tool.db
	local count, header, quest = 0, nil, nil
	for _, region in ipairs({ frame:GetRegions() }) do
		if region.GetObjectType and region:GetObjectType() == "FontString" then
			local text = region:GetText()
			if type(text) == "string" and not secret(text) then
				local m = marks[region]
				local id = known[(m and text == m.shown) and m.plain or strip(text)]
				if id or m then mark(region, id, id and enabled() and db.tracker) end
				if id then count, header, quest = count + 1, region, id end
			end
		end
	end
	-- Objectives are only told apart where each quest has a frame of its own.
	if count == 1 and frame ~= root then
		tintBlock(frame, header, enabled() and db.objectives and main(quest) or nil)
	end
	for _, child in ipairs({ frame:GetChildren() }) do walk(child, depth + 1, known, root) end
end

local function questieLine(line)
	if busy or not line.label then return end
	local quest = line.mode == "quest" and type(line.Quest) == "table" and line.Quest
	mark(line.label, quest and quest.Id, quest and enabled() and tool.db.tracker)
end

-- Questie's own tracker: a pool of lines, each written through its label.
local function hookQuestieLines()
	local i = #questieLines + 1
	while true do
		local line = _G["linePool" .. i]
		if not (type(line) == "table" and line.label and type(line.SetQuest) == "function") then break end
		questieLines[i] = line
		hooksecurefunc(line.label, "SetText", function() questieLine(line) end)
		i = i + 1
	end
end

local function refreshLog()
	local start = debugprofilestop()
	refreshLogNow()
	DanTools.Clock("Quest Colors", start)
end

local function scanTrackers()
	hookQuestieLines()
	for _, line in ipairs(questieLines) do
		if line:IsShown() then questieLine(line) end
	end
	local root = trackerRoot()
	if root and root:IsShown() then
		pcall(walk, root, 0, titles(), root)
		trackTint.finish()
	end
end

local queued = false
local function queueScan()
	if queued then return end
	queued = true
	C_Timer.After(0.2, function()
		queued = false
		scanTrackers()
		if QuestScrollFrame and QuestScrollFrame:IsVisible() then refreshLog() end
	end)
end

-- ---------------------------------------------------------------- quest page

local washes = {}
local giverId, logId

local function wash(host, id)
	if not host then return end
	local w = washes[host]
	local c1, c2, alone, standIn
	if id and tool.db.parchment then c1, c2, alone, standIn = colors(id) end
	if standIn then c1, c2 = alone, nil end
	if not c1 then
		if w then w:Hide() end
		return
	end
	if not w then
		w = host:CreateTexture(nil, "BACKGROUND", nil, 7)
		w:SetPoint("TOPLEFT", -4, 4)
		w:SetPoint("BOTTOMRIGHT", 4, -4)
		w:SetColorTexture(1, 1, 1, 1)
		w.low, w.high = CreateColor(1, 1, 1, 1), CreateColor(1, 1, 1, 1)
		washes[host] = w
	end
	local a = (tool.db.wash or 35) / 100
	if c2 then
		w.low:SetRGBA(c2[1], c2[2], c2[3], a)
		w.high:SetRGBA(c1[1], c1[2], c1[3], a * 0.6)
	else
		w.low:SetRGBA(c1[1], c1[2], c1[3], a)
		w.high:SetRGBA(c1[1], c1[2], c1[3], 0)
	end
	w:SetGradient("VERTICAL", w.low, w.high)
	w:Show()
end

local function washGiver()
	wash(QuestDetailScrollFrame, giverId)
	wash(QuestProgressScrollFrame, giverId)
	wash(QuestRewardScrollFrame, giverId)
end

local function washLog()
	local details = QuestMapFrame and QuestMapFrame.DetailsFrame
	if not details then return end
	local id = logId or (C_QuestLog and C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest())
	wash(details.ScrollFrame or details, id)
end

-- ---------------------------------------------------------------- wiring

function refreshAll()
	if not (tool.db and tool.db.types) then return end
	rev = rev + 1
	wipe(kindCache)
	sweep()
	refreshLog()
	scanTrackers()
	washGiver()
	washLog()
end

local gameHooked = false
local function hookGame()
	if gameHooked then return end
	gameHooked = true
	if type(QuestLogQuests_Update) == "function" then hooksecurefunc("QuestLogQuests_Update", refreshLog) end
	if type(QuestMapFrame_ShowQuestDetails) == "function" then
		hooksecurefunc("QuestMapFrame_ShowQuestDetails", function(id)
			logId = type(id) == "number" and id or nil
			washLog()
		end)
	end
	for _, name in ipairs({ "ObjectiveTracker_Update", "WatchFrame_Update", "QuestWatch_Update", "QuestObjectiveTracker_Update" }) do
		if type(_G[name]) == "function" then hooksecurefunc(name, queueScan) end
	end
	local root = trackerRoot()
	if root and type(root.Update) == "function" then hooksecurefunc(root, "Update", queueScan) end
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event)
	if event == "ADDON_LOADED" or event == "PLAYER_LOGIN" then
		hookQuestie()
	elseif event == "QUEST_DETAIL" or event == "QUEST_PROGRESS" or event == "QUEST_COMPLETE" then
		giverId = GetQuestID and GetQuestID() or nil
		washGiver()
	elseif event == "QUEST_FINISHED" or event == "QUEST_GREETING" then
		giverId = nil
		washGiver()
	else
		if event == "PLAYER_ENTERING_WORLD" then hookGame() end
		queueScan()
	end
end)

function tool:OnLoad()
	local db = self.db
	db.types = type(db.types) == "table" and db.types or {}
	for _, kind in ipairs(KINDS) do
		local t = db.types[kind.key]
		if type(t) ~= "table" then
			t = { on = not kind.off }
			db.types[kind.key] = t
		end
		if type(t.c1) ~= "table" then t.c1 = { kind.c1[1], kind.c1[2], kind.c1[3] } end
		if type(t.c2) ~= "table" then t.c2 = false end
	end
end

function tool:OnEnable()
	for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "QUEST_DETAIL", "QUEST_PROGRESS",
		"QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_GREETING", "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED" }) do
		frame:RegisterEvent(event)
	end
	hookQuestie()
	if IsLoggedIn() then hookGame() end
	refreshAll()
end

function tool:OnDisable()
	frame:UnregisterAllEvents()
	refreshAll()
end

function tool:OnOption()
	refreshAll()
end

-- ---------------------------------------------------------------- settings: one row per kind

-- A color box. Empty (no second color) it shows a plus.
local function chip(row, x, get, set)
	local b = CreateFrame("Button", nil, row)
	b:SetSize(20, 20)
	b:SetPoint("LEFT", x, 0)
	local edge = b:CreateTexture(nil, "BACKGROUND")
	edge:SetAllPoints()
	edge:SetColorTexture(1, 1, 1)
	local fill = b:CreateTexture(nil, "ARTWORK")
	fill:SetPoint("TOPLEFT", 1, -1)
	fill:SetPoint("BOTTOMRIGHT", -1, 1)
	local plus = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	plus:SetPoint("CENTER", 0, 1)
	plus:SetText("+")
	function b.redraw()
		local c = get()
		if c then fill:SetColorTexture(c[1], c[2], c[3]) else fill:SetColorTexture(0.08, 0.08, 0.08) end
		plus:SetShown(not c)
	end
	b:SetScript("OnClick", function()
		local had = get()
		local c = had or { 1, 1, 1 }
		DanTools.PickColor(c[1], c[2], c[3], 1, false, function(r, g, b2)
			if not had and r == 1 and g == 1 and b2 == 1 then set(false) else set({ r, g, b2 }) end -- cancelled: still none
		end)
	end)
	return b
end

function tool:BuildPreview(parent)
	local holder = CreateFrame("Frame", nil, parent)
	local width, rowHeight = 250, 24
	holder:SetSize(width, #KINDS * rowHeight)
	local rows = {}

	local function redraw()
		for _, row in ipairs(rows) do row.redraw() end
	end
	local function changed()
		refreshAll()
		redraw()
	end

	for i, kind in ipairs(KINDS) do
		local row = CreateFrame("Frame", nil, holder)
		row:SetSize(width, rowHeight)
		row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
		local on = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
		on:SetSize(22, 22)
		on:SetPoint("LEFT", 2, 0)
		on:SetScript("OnClick", function(self)
			entry(kind.key).on = self:GetChecked() and true or false
			changed()
		end)
		local name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		name:SetPoint("LEFT", on, "RIGHT", 4, 0)
		local first = chip(row, 130, function() return entry(kind.key).c1 end, function(c)
			entry(kind.key).c1 = c
			changed()
		end)
		local second, clear
		if not kind.single then
			second = chip(row, 156, function() return entry(kind.key).c2 or nil end, function(c)
				entry(kind.key).c2 = c
				changed()
			end)
			clear = CreateFrame("Button", nil, row, "UIPanelCloseButton")
			clear:SetSize(20, 20)
			clear:SetPoint("LEFT", 178, 0)
			clear:SetScript("OnClick", function()
				entry(kind.key).c2 = false
				changed()
			end)
		end
		function row.redraw()
			local t = entry(kind.key)
			on:SetChecked(t.on)
			if t.on then
				name:SetText(blend(kind.label, t.c1))
				shade(name, kind.label, t.c1, t.c2 or nil)
			else
				name:SetText("|cff808080" .. kind.label .. "|r")
				shade(name)
			end
			first.redraw()
			if second then
				second.redraw()
				clear:SetShown(t.c2 and true or false)
			end
		end
		rows[i] = row
	end

	return holder, holder:GetHeight(), redraw
end
