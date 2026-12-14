-- Quest Log: tightens the map's quest list. The game's own rows stay (so clicks, tracking and tooltips
-- are untouched); after each time the game lays the list out, this places the rows again with smaller
-- zone headers and less space between them, puts the current zone on top and counts each zone's quests.
-- Only widget calls are made on the game's frames, from secure hooks, so nothing of the map is tainted.

local _, DanTools = ...

local tool = DanTools:AddTool({
	key = "questlog",
	name = "Quest Log",
	desc = "Compact quest list",
	options = {
		{ key = "objectives", label = "Objectives", default = true },
		{ key = "counts", label = "Counts", default = true },
		{ key = "zoneFirst", label = "Current zone first", default = true },
		{ key = "buttons", label = "Buttons", default = true },
		{ key = "zoneOpen", label = "Open current zone only", default = true },
		{ key = "headerSize", label = "Header size (%)", type = "number", default = 80, min = 50, max = 100, step = 5 },
		{ key = "spacing", label = "Spacing", type = "number", default = 0, min = -12, max = 12, step = 1 },
		{ key = "questGap", label = "Quest gap", type = "number", default = 5, min = 0, max = 14, step = 1 },
		{ key = "stripes", label = "Stripes", default = true },
		{ key = "nameSize", label = "Name size (%)", type = "number", default = 100, min = 60, max = 120, step = 5 },
		{ key = "textSize", label = "Objective size (%)", type = "number", default = 85, min = 60, max = 120, step = 5, needs = "objectives" },
		{ key = "dim", label = "Dim objectives", default = true, needs = "objectives" },
		{ key = "trackBoxes", label = "Track boxes", default = true },
		{ key = "zoneSort", label = "Zone order", type = "choice", choices = { "Game", "Name", "Most quests" }, default = "Game" },
		{ key = "questSort", label = "Quest order", type = "choice", choices = { "Game", "Level", "Name", "Done first" }, default = "Game" },
		{ type = "header", label = "Groups" },
		{ key = "gDungeon", label = "Dungeons", default = true },
		{ key = "gRaid", label = "Raids", default = true },
		{ key = "gPvp", label = "PvP", default = true },
		{ key = "gClass", label = "Class", default = true },
		{ key = "gProfession", label = "Professions", default = true },
		{ key = "gEvent", label = "Events", default = true },
	},
})

-- Groups: zone headers are gathered under a label by what they are. A header that fits no group that is switched
-- on stays with the zones.
local GROUPS = {
	{ key = "zone", label = "Zones" },
	{ key = "dungeon", label = "Dungeons", option = "gDungeon" },
	{ key = "raid", label = "Raids", option = "gRaid" },
	{ key = "pvp", label = "PvP", option = "gPvp" },
	{ key = "class", label = "Class", option = "gClass" },
	{ key = "profession", label = "Professions", option = "gProfession" },
	{ key = "event", label = "Events", option = "gEvent" },
}

local NAMED = {}
for kind, names in pairs({
	dungeon = { "Ragefire Chasm", "Wailing Caverns", "The Deadmines", "Shadowfang Keep", "Blackfathom Deeps", "The Stockade",
		"Gnomeregan", "Razorfen Kraul", "Scarlet Monastery", "Razorfen Downs", "Uldaman", "Zul'Farrak", "Maraudon",
		"Sunken Temple", "The Temple of Atal'Hakkar", "Blackrock Depths", "Blackrock Spire", "Dire Maul", "Scholomance",
		"Stratholme" },
	raid = { "Molten Core", "Onyxia's Lair", "Blackwing Lair", "Zul'Gurub", "Ruins of Ahn'Qiraj", "Ahn'Qiraj",
		"Temple of Ahn'Qiraj", "Naxxramas" },
	pvp = { "Battlegrounds", "Alterac Valley", "Warsong Gulch", "Arathi Basin", "PvP" },
	profession = { "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "First Aid", "Fishing", "Herbalism",
		"Leatherworking", "Mining", "Skinning", "Tailoring", "Professions" },
	event = { "Seasonal", "Darkmoon Faire", "Lunar Festival", "Midsummer", "Hallow's End", "Winter Veil", "Love is in the Air",
		"Children's Week", "Harvest Festival", "Brewfest", "Noblegarden", "World Events" },
}) do
	for _, name in ipairs(names) do NAMED[name] = kind end
end
for _, names in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
	for _, name in pairs(names) do NAMED[name] = "class" end
end

local QUESTIE_SORTS = {
	class = { "WARLOCK", "WARRIOR", "SHAMAN", "PALADIN", "MAGE", "ROGUE", "HUNTER", "PRIEST", "DRUID" },
	profession = { "HERBALISM", "FISHING", "BLACKSMITHING", "ALCHEMY", "LEATHERWORKING", "ENGINEERING", "TAILORING", "COOKING", "FIRST_AID" },
	event = { "HALLOWS_END", "SEASONAL", "DARKMOON_FAIRE", "LUNAR_FESTIVAL", "MIDSUMMER", "LOVE_IS_IN_THE_AIR", "CHILDRENS_WEEK", "HARVEST_FESTIVAL" },
	pvp = { "BATTLEGROUNDS" },
}

local kindCache = {} -- header name -> kind
local stripes = {} -- faint bands behind every other quest
local stockFont = setmetatable({}, { __mode = "k" }) -- objective text -> the font the game gave it

-- Text at a share of the size the game gave it. Returns how much taller its words became.
local function sizeText(text, percent)
	if not (text and text.GetFont and text.GetStringHeight) then return 0 end
	local font, size, flags = text:GetFont()
	if not font or not size then return 0 end
	local stock = stockFont[text]
	if not stock then
		stock = { font, size, flags }
		stockFont[text] = stock
	end
	local want = math.max(6, stock[2] * percent / 100)
	if math.abs(size - want) < 0.2 then return 0 end
	local before = text:GetStringHeight()
	text:SetFont(stock[1], want, stock[3])
	return text:GetStringHeight() - before
end

-- An objective line keeps the room it had around its text.
local function sizeLine(line, percent)
	local grew = sizeText(line.Text, percent)
	if grew ~= 0 then line:SetHeight(math.max(1, line:GetHeight() + grew)) end
end

-- A quest row: its name and whatever else is written on it (level, tag).
local function sizeTitle(title, percent)
	local grew = sizeText(title.Text, percent)
	for _, region in ipairs({ title:GetRegions() }) do
		if region ~= title.Text and region.GetObjectType and region:GetObjectType() == "FontString" then sizeText(region, percent) end
	end
	if grew ~= 0 then title:SetHeight(math.max(1, title:GetHeight() + grew)) end
end

-- Questie knows every zone a quest is filed under, new dungeons included: asked when the name alone does not say.
local function questieKind(id)
	if not (id and QuestieLoader) then return end
	local ok, kind = pcall(function()
		local db = QuestieLoader:ImportModule("QuestieDB")
		local sort = db.QueryQuestSingle(id, "zoneOrSort")
		if type(sort) ~= "number" then return end
		if sort > 0 then
			local zones = QuestieLoader:ImportModule("ZoneDB")
			return zones.IsDungeonZone(sort) and "dungeon" or nil
		end
		for found, names in pairs(QUESTIE_SORTS) do
			for _, name in ipairs(names) do
				if db.sortKeys[name] == sort then return found end
			end
		end
	end)
	return ok and kind or nil
end

local function kindOf(name, ids)
	local kind = kindCache[name]
	if kind == nil then
		kind = NAMED[name] or questieKind(ids and ids[1]) or "zone"
		if NAMED[name] or (ids and ids[1]) then kindCache[name] = kind end
	end
	for _, group in ipairs(GROUPS) do
		if group.key == kind then
			return (not group.option or tool.db[group.option]) and kind or "zone"
		end
	end
	return "zone"
end

local label = setmetatable({}, { __mode = "k" }) -- header -> { pure = zone name, shown = text we set }
local stockWidth = setmetatable({}, { __mode = "k" }) -- header -> its width at full size

local function contents()
	local scroll = QuestScrollFrame
	return scroll and (scroll.Contents or (scroll.GetScrollChild and scroll:GetScrollChild()))
end

local function active(pool)
	local set = {}
	if pool and pool.EnumerateActive then
		for frame in pool:EnumerateActive() do set[frame] = true end
	end
	return set
end

local function headerText(header)
	local fs = header.ButtonText or header.Text or (header.GetFontString and header:GetFontString())
	if not (fs and fs.GetText) then return end
	local text = fs:GetText()
	local known = label[header]
	if known and known.shown == text then return known.pure, fs end
	return text, fs
end

-- The log as the game holds it: each zone header's quests, and each quest's level, name and whether it is done.
local function readLog()
	local zones, quests, zone = {}, {}
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return zones, quests end
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info then
			if info.isHeader then
				zone = info.title and (zones[info.title] or { ids = {} })
				if zone then zones[info.title] = zone end
			elseif zone and not info.isHidden and not info.isTask and not info.isBounty and info.questID then
				zone.ids[#zone.ids + 1] = info.questID
				local done = info.isComplete
				if C_QuestLog.IsComplete then done = C_QuestLog.IsComplete(info.questID) end
				quests[info.questID] = { level = info.level or 0, name = info.title or "", done = done and true or false }
			end
		end
	end
	return zones, quests
end

local function watched(id)
	return C_QuestLog.GetQuestWatchType and C_QuestLog.GetQuestWatchType(id) ~= nil
end

local function allWatchedIn(ids)
	if not ids or #ids == 0 then return false end
	for _, id in ipairs(ids) do
		if not watched(id) then return false end
	end
	return true
end

local run

local function trackSet(ids, on)
	if not (ids and C_QuestLog.AddQuestWatch and C_QuestLog.RemoveQuestWatch) then return end
	for _, id in ipairs(ids) do
		if on and not watched(id) then
			C_QuestLog.AddQuestWatch(id)
		elseif not on and watched(id) then
			C_QuestLog.RemoveQuestWatch(id)
		end
	end
	C_Timer.After(0.1, function() run() end)
end

local groupOf = {} -- header name -> group key, as last laid out

-- Closes every zone of a group, or opens them all when none is open.
local function foldGroup(key)
	if not (ExpandQuestHeader and CollapseQuestHeader and C_QuestLog and C_QuestLog.GetInfo) then return end
	local open = false
	local n = C_QuestLog.GetNumQuestLogEntries()
	for i = 1, n do
		local info = C_QuestLog.GetInfo(i)
		if info and info.isHeader and groupOf[info.title] == key and not info.isCollapsed then open = true break end
	end
	for i = n, 1, -1 do
		local info = C_QuestLog.GetInfo(i)
		if info and info.isHeader and groupOf[info.title] == key then
			if open and not info.isCollapsed then
				CollapseQuestHeader(i)
			elseif not open and info.isCollapsed then
				ExpandQuestHeader(i)
			end
		end
	end
end

-- Our own rows and boxes in the list.
local mine = {} -- group labels, so the list reader skips them
local labels = {}
local zoneBox = setmetatable({}, { __mode = "k" }) -- zone header -> its track box

local function trackBox(parent)
	local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	box:SetSize(18, 18)
	box:SetScript("OnClick", function(self) trackSet(self.ids, self:GetChecked() and true or false) end)
	return box
end

local function groupLabel(i, root)
	local row = labels[i]
	if row then return row end
	row = CreateFrame("Button", nil, root)
	row:SetHeight(16)
	row.text = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	row.text:SetPoint("LEFT", 4, 0)
	row.box = trackBox(row)
	row.box:SetPoint("RIGHT", -4, 0)
	row.line = row:CreateTexture(nil, "ARTWORK")
	row.line:SetColorTexture(1, 0.82, 0, 0.3)
	row.line:SetHeight(1)
	row.line:SetPoint("LEFT", row.text, "RIGHT", 6, 0)
	row.line:SetPoint("RIGHT", row.box, "LEFT", -4, 0)
	row:SetScript("OnClick", function(self) foldGroup(self.group) end)
	labels[i], mine[row] = row, true
	return row
end

local function here(name)
	return name and name ~= "" and (name == GetRealZoneText() or name == GetZoneText())
end

-- The rows the game stacks in the list, in its order. Objective lines hang off their quest's row
-- (they are anchored to it, not to the list), so they follow it and are left alone.
local function ordered(root, objectives)
	local list, indexed = {}, true
	for _, child in ipairs({ root:GetChildren() }) do
		local _, anchor = child:GetPoint(1)
		if child:IsShown() and anchor == root and not objectives[child] and not mine[child] and child:GetTop() then
			list[#list + 1] = child
			if not child.layoutIndex then indexed = false end
		end
	end
	if indexed then
		table.sort(list, function(a, b) return a.layoutIndex < b.layoutIndex end)
	else
		table.sort(list, function(a, b)
			return a:GetTop() * a:GetEffectiveScale() > b:GetTop() * b:GetEffectiveScale()
		end)
	end
	return list
end

-- A quest row is as tall as its title plus its objective lines. With the lines hidden it shrinks to
-- the title; the game's own height is remembered so it can come back.
local stockHeight = setmetatable({}, { __mode = "k" })
local setHeight = setmetatable({}, { __mode = "k" })

local function fitTitle(title, short, bottom)
	local height = title:GetHeight()
	if not setHeight[title] or math.abs(height - setHeight[title]) > 0.5 then stockHeight[title] = height end
	local want = stockHeight[title]
	local text = title.Text
	if short and text and text.GetStringHeight and text:GetTop() and title:GetTop() then
		local pad = math.max(0, title:GetTop() - text:GetTop())
		want = math.min(want, text:GetStringHeight() + pad * 2)
	end
	if not short and bottom and title:GetTop() then
		want = math.min(want, math.max(title:GetTop() - bottom + 3, 10))
	end
	setHeight[title] = want
	if math.abs(height - want) > 0.5 then title:SetHeight(want) end
end

-- off: put things back roughly as the game had them (it lays the list out itself next time it updates).
local function layout(off)
	local root = contents()
	if not root or not root:IsVisible() then return end
	local db = tool.db
	local titles = active(QuestScrollFrame.titleFramePool)
	local objectives = active(QuestScrollFrame.objectiveFramePool)
	local headers = active(QuestScrollFrame.headerFramePool)
	local list = ordered(root, objectives)

	local zones, quests = readLog()
	for header in pairs(headers) do
		local pure, fs = headerText(header)
		if fs and pure then
			local zone = zones[pure]
			local n = not off and db.counts and zone and #zone.ids
			local shown = (n and n > 0) and (pure .. "  |cff909090" .. n .. "|r") or pure
			if fs:GetText() ~= shown then fs:SetText(shown) end
			label[header] = { pure = pure, shown = shown }
			-- A box on the zone's header tracks or untracks all of its quests.
			local box = zoneBox[header]
			local want = not off and db.trackBoxes and zone and #zone.ids > 0
			if want and not box then
				box = trackBox(header)
				box:SetPoint("RIGHT", header, "RIGHT", -26, 0)
				zoneBox[header] = box
			end
			if box then
				box:SetShown(want and true or false)
				if want then
					box.ids = zone.ids
					box:SetChecked(allWatchedIn(zone.ids))
				end
			end
		end
	end

	for _, row in ipairs(labels) do row:Hide() end
	local before = {} -- zone header -> the group label that goes above it
	if not off then
		local lead, blocks, current = {}, {}
		for _, child in ipairs(list) do
			if headers[child] then
				current = { child, name = label[child] and label[child].pure or "", at = #blocks + 1 }
				blocks[#blocks + 1] = current
			elseif current then
				current[#current + 1] = child
			else
				lead[#lead + 1] = child
			end
		end

		-- Quests inside a zone. Only the quest rows move; their objective lines hang off them.
		local by = db.questSort
		if by and by ~= "Game" then
			for _, block in ipairs(blocks) do
				local rows, sortable = {}, true
				for i = 2, #block do
					rows[#rows + 1] = { row = block[i], at = i, q = quests[block[i].questID] }
					if not (titles[block[i]] and rows[#rows].q) then sortable = false end
				end
				if sortable then
					table.sort(rows, function(a, b)
						if by == "Level" and a.q.level ~= b.q.level then return a.q.level < b.q.level end
						if by == "Name" and a.q.name ~= b.q.name then return a.q.name < b.q.name end
						if by == "Done first" and a.q.done ~= b.q.done then return a.q.done end
						return a.at < b.at
					end)
					for i, entry in ipairs(rows) do block[i + 1] = entry.row end
				end
			end
		end

		by = db.zoneSort
		if by and by ~= "Game" then
			table.sort(blocks, function(a, b)
				if by == "Name" and a.name ~= b.name then return a.name < b.name end
				if by == "Most quests" then
					local na, nb = zones[a.name] and #zones[a.name].ids or 0, zones[b.name] and #zones[b.name].ids or 0
					if na ~= nb then return na > nb end
				end
				return a.at < b.at
			end)
		end

		local top
		if db.zoneFirst then
			for i, block in ipairs(blocks) do
				if here(block.name) then
					top = table.remove(blocks, i)
					break
				end
			end
		end

		local buckets, used = {}, 0
		wipe(groupOf)
		for _, block in ipairs(blocks) do
			local kind = kindOf(block.name, zones[block.name] and zones[block.name].ids)
			groupOf[block.name] = kind
			if not buckets[kind] then
				buckets[kind] = {}
				used = used + 1
			end
			table.insert(buckets[kind], block)
		end

		list = lead
		if top then
			for _, child in ipairs(top) do list[#list + 1] = child end
		end
		local shownLabels = 0
		for _, group in ipairs(GROUPS) do
			local bucket = buckets[group.key]
			if bucket then
				if used > 1 then -- one group alone needs no label
					shownLabels = shownLabels + 1
					local row = groupLabel(shownLabels, root)
					local ids = {}
					for _, block in ipairs(bucket) do
						for _, id in ipairs(zones[block.name] and zones[block.name].ids or {}) do ids[#ids + 1] = id end
					end
					row.group, row.box.ids = group.key, ids
					row.text:SetText(group.label)
					row.box:SetShown(db.trackBoxes and #ids > 0)
					row.box:SetChecked(allWatchedIn(ids))
					before[bucket[1][1]] = row
				end
				for _, block in ipairs(bucket) do
					for _, child in ipairs(block) do list[#list + 1] = child end
				end
			end
		end
	end

	local scale = off and 1 or (db.headerSize or 80) / 100
	local extra = off and 0 or (db.spacing or 0)
	local gapHeader, gapTitle, gapObjective = 2, 1, 0
	if off then gapHeader, gapTitle, gapObjective = 10, 6, 2 end
	local rootLeft = root:GetLeft() or 0
	local y, first = 0, true
	local showLines = off or db.objectives
	for line in pairs(objectives) do
		line:SetShown(showLines)
		sizeLine(line, off and 100 or (db.textSize or 100))
		if line.Text then line.Text:SetAlpha((not off and db.dim) and 0.8 or 1) end
	end
	for title in pairs(titles) do sizeTitle(title, off and 100 or (db.nameSize or 100)) end
	for _, band in ipairs(stripes) do band:Hide() end
	local bands, odd = 0, false
	-- Each quest row's lowest objective line, found by following what the line is anchored to.
	local lowest = {}
	for line in pairs(objectives) do
		local owner, at = nil, line
		for _ = 1, 20 do
			local _, anchor = at:GetPoint(1)
			if not anchor then break end
			if titles[anchor] then owner = anchor break end
			if objectives[anchor] then
				at = anchor
			else
				local parent = anchor.GetParent and anchor:GetParent()
				if titles[parent] then owner = parent break end
				if not objectives[parent] then break end
				at = parent
			end
		end
		if not owner and line.questID then
			for title in pairs(titles) do
				if title.questID == line.questID then owner = title break end
			end
		end
		local text = line.Text
		local bottom = line:IsShown() and ((text and text.GetBottom and text:GetBottom()) or line:GetBottom())
		if owner and bottom and (not lowest[owner] or bottom < lowest[owner]) then lowest[owner] = bottom end
	end
	for title in pairs(titles) do fitTitle(title, not showLines, not off and lowest[title]) end
	for _, child in ipairs(list) do
		local isObjective = false
		do
			local left = child:GetLeft()
			local x = left and (left * child:GetScale() - rootLeft) or 0
			local row = before[child]
			if row then
				if not first then y = y + 6 + extra end
				first = false
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", root, "TOPLEFT", x, -y)
				row:SetWidth(math.max(60, stockWidth[child] or child:GetWidth() * child:GetScale()))
				row:Show()
				y = y + row:GetHeight()
			end
			local s = 1
			if headers[child] then
				s = scale
				stockWidth[child] = stockWidth[child] or child:GetWidth() * child:GetScale()
				child:SetScale(s)
				child:SetWidth(stockWidth[child] / s)
			end
			if not first then
				y = y + (headers[child] and gapHeader or isObjective and gapObjective or gapTitle) + extra
				if titles[child] and not off then y = y + (db.questGap or 0) end
			end
			if headers[child] then
				odd = false
			elseif titles[child] then
				odd = not odd
				if odd and not off and db.stripes then
					bands = bands + 1
					local band = stripes[bands]
					if not band then
						band = root:CreateTexture(nil, "BACKGROUND")
						band:SetColorTexture(1, 1, 1, 0.07)
						stripes[bands] = band
					end
					band:ClearAllPoints()
					band:SetPoint("TOPLEFT", child, "TOPLEFT", -6, 2)
					band:SetPoint("BOTTOMRIGHT", child, "BOTTOMRIGHT", 6, -2)
					band:Show()
				end
			end
			-- A quest row keeps empty space above its title; slide it up over that.
			local text = titles[child] and child.Text
			if not off and not first and text and text.GetTop and text:GetTop() and child:GetTop() then
				y = y - math.max(0, child:GetTop() - text:GetTop() - 3)
			end
			first = false
			child:ClearAllPoints()
			child:SetPoint("TOPLEFT", root, "TOPLEFT", x / s, -y / s)
			y = y + child:GetHeight() * s
		end
	end
	root:SetHeight(math.max(y, 1))
end

local syncButtons
local function runNow()
	local start = debugprofilestop()
	if tool.db and tool.db.enabled then layout() end
	if syncButtons and tool.db then syncButtons() end
	DanTools.Clock("Quest Log", start)
end

-- The game redoes the list several times as the map opens, and each of those lands here. The first
-- in a frame is done at once; the rest of that frame's are done together, once, before it is drawn.
local ranAt, running
local later = CreateFrame("Frame")
later:Hide()
later:SetScript("OnUpdate", function(self)
	self:Hide()
	running = true
	local ok, err = pcall(runNow)
	running = false -- even after an error, or the list would never be redone again
	if not ok then error(err, 0) end
end)

function run()
	if running then return end
	local now = GetTime()
	if ranAt == now then
		later:Show()
		return
	end
	ranAt = now
	running = true
	local ok, err = pcall(runNow)
	running = false -- even after an error, or the list would never be redone again
	if not ok then error(err, 0) end
end

-- Opens the zone you are in and closes the rest, when you have quests there.
local function openZone()
	local db = tool.db
	if not (db and db.enabled and db.zoneOpen and ExpandQuestHeader and CollapseQuestHeader) then return end
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return end
	local n, found = C_QuestLog.GetNumQuestLogEntries(), false
	for i = 1, n do
		local info = C_QuestLog.GetInfo(i)
		if info and info.isHeader and here(info.title) then found = true break end
	end
	if not found then return end
	for i = n, 1, -1 do
		local info = C_QuestLog.GetInfo(i)
		if info and info.isHeader then
			if here(info.title) then
				if info.isCollapsed then ExpandQuestHeader(i) end
			elseif not info.isCollapsed then
				CollapseQuestHeader(i)
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Two buttons beside the search box: open or close every zone, track or untrack every quest.

local foldButton, trackButton, sizeButton, sizePanel
local sliders = {}

local function eachEntry(fn)
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return end
	for i = C_QuestLog.GetNumQuestLogEntries(), 1, -1 do
		local info = C_QuestLog.GetInfo(i)
		if info then fn(i, info) end
	end
end

local function anyOpen()
	local open = false
	eachEntry(function(_, info) if info.isHeader and not info.isCollapsed then open = true end end)
	return open
end

local function isQuest(info)
	return not info.isHeader and not info.isHidden and not info.isTask and not info.isBounty and info.questID
end

local function allWatched()
	local all, any = true, false
	eachEntry(function(_, info)
		if isQuest(info) then
			any = true
			if not watched(info.questID) then all = false end
		end
	end)
	return any and all
end

local function foldAll()
	if not (ExpandQuestHeader and CollapseQuestHeader) then return end
	local close = anyOpen()
	eachEntry(function(i, info)
		if info.isHeader then
			if close and not info.isCollapsed then
				CollapseQuestHeader(i)
			elseif not close and info.isCollapsed then
				ExpandQuestHeader(i)
			end
		end
	end)
end

local function trackAll()
	if not (C_QuestLog.AddQuestWatch and C_QuestLog.RemoveQuestWatch) then return end
	local remove = allWatched()
	eachEntry(function(_, info)
		if isQuest(info) then
			if remove then
				C_QuestLog.RemoveQuestWatch(info.questID)
			elseif not watched(info.questID) then
				C_QuestLog.AddQuestWatch(info.questID)
			end
		end
	end)
end

function syncButtons()
	if not foldButton then return end
	local on = tool.db.enabled and tool.db.buttons
	foldButton:SetShown(on)
	if sizeButton then
		sizeButton:SetShown(on)
		if not on then sizePanel:Hide() end
		for _, slider in ipairs(sliders) do
			local value = tool.db[slider.key] or 100
			if slider:GetValue() ~= value then slider:SetValue(value) end
			slider.value:SetText(value .. "%")
		end
	end
	trackButton:SetShown(on)
	if not on then return end
	local open = anyOpen()
	foldButton.tip = open and "Collapse all" or "Expand all"
	foldButton:SetNormalTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
	local all = allWatched()
	trackButton.tip = all and "Untrack all" or "Track all"
	trackButton.check:SetShown(all)
end

local function makeButton(onClick)
	local b = CreateFrame("Button", nil, QuestScrollFrame)
	b:SetSize(18, 18)
	b:SetFrameLevel(QuestScrollFrame:GetFrameLevel() + 20)
	b:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
	b:SetScript("OnClick", function()
		onClick()
		C_Timer.After(0.1, syncButtons)
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(self.tip or "")
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function makeButtons()
	if foldButton or not QuestScrollFrame then return end
	foldButton = makeButton(foldAll)
	trackButton = makeButton(trackAll)
	trackButton:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
	trackButton.check = trackButton:CreateTexture(nil, "OVERLAY")
	trackButton.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
	trackButton.check:SetAllPoints()
	local gear = QuestScrollFrame.SettingsDropdown
	if gear then
		trackButton:SetPoint("RIGHT", gear, "LEFT", -4, 0)
	else
		trackButton:SetPoint("BOTTOMRIGHT", QuestScrollFrame, "TOPRIGHT", -60, 6)
	end
	foldButton:SetPoint("RIGHT", trackButton, "LEFT", -3, 0)

	-- Text sizes, right on the panel: a button that opens three sliders.
	sizePanel = CreateFrame("Frame", nil, QuestScrollFrame, "BackdropTemplate")
	sizePanel:SetSize(236, 86)
	sizePanel:SetFrameStrata("DIALOG")
	sizePanel:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	sizePanel:SetBackdropColor(0, 0, 0, 0.95)
	sizePanel:SetBackdropBorderColor(0.6, 0.6, 0.6)
	sizePanel:EnableMouse(true)
	sizePanel:Hide()

	sizeButton = CreateFrame("Button", nil, QuestScrollFrame)
	sizeButton:SetSize(22, 18)
	sizeButton:SetFrameLevel(QuestScrollFrame:GetFrameLevel() + 20)
	sizeButton:SetPoint("RIGHT", foldButton, "LEFT", -4, 0)
	local face = sizeButton:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	face:SetPoint("CENTER")
	face:SetText("Aa")
	sizeButton:SetScript("OnEnter", function() face:SetTextColor(1, 1, 1) end)
	sizeButton:SetScript("OnLeave", function() face:SetTextColor(1, 0.82, 0) end)
	sizeButton:SetScript("OnClick", function() sizePanel:SetShown(not sizePanel:IsShown()) end)
	sizePanel:SetPoint("TOPRIGHT", sizeButton, "BOTTOMRIGHT", 40, -4)

	for i, def in ipairs({ { "headerSize", "Headers", 50, 100 }, { "nameSize", "Names", 60, 120 }, { "textSize", "Objectives", 60, 120 } }) do
		local key, label, low, high = def[1], def[2], def[3], def[4]
		local y = -12 - (i - 1) * 24
		local name = sizePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		name:SetPoint("TOPLEFT", 12, y)
		name:SetText(label)
		local s = CreateFrame("Slider", nil, sizePanel)
		s.key = key
		s:SetOrientation("HORIZONTAL")
		s:SetSize(100, 14)
		s:SetPoint("TOPLEFT", 84, y + 1)
		local track = s:CreateTexture(nil, "BACKGROUND")
		track:SetColorTexture(1, 1, 1, 0.3)
		track:SetPoint("LEFT", 0, 0)
		track:SetPoint("RIGHT", 0, 0)
		track:SetHeight(2)
		s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
		local thumb = s:GetThumbTexture()
		if thumb then thumb:SetSize(18, 18) end
		s:SetMinMaxValues(low, high)
		s:SetValueStep(5)
		if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
		s.value = sizePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		s.value:SetPoint("LEFT", s, "RIGHT", 8, 0)
		s:SetValue(tool.db[key] or 100)
		s.value:SetText((tool.db[key] or 100) .. "%")
		s:SetScript("OnValueChanged", function(self, value)
			value = math.floor(value / 5 + 0.5) * 5
			self.value:SetText(value .. "%")
			if tool.db[key] == value then return end
			tool.db[key] = value
			run()
		end)
		sliders[#sliders + 1] = s
	end
end

local hooked
local function hook()
	if hooked then return end
	local root = contents()
	if not root then return end
	hooked = true
	makeButtons()
	if QuestLogQuests_Update then hooksecurefunc("QuestLogQuests_Update", run) end
	if type(root.Layout) == "function" then hooksecurefunc(root, "Layout", run) end
	QuestScrollFrame:HookScript("OnShow", run)
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function()
	hook()
	C_Timer.After(1, function()
		openZone()
		run()
	end)
end)

function tool:OnEnable()
	hook()
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	layout()
end

function tool:OnDisable()
	frame:UnregisterAllEvents()
	layout(true)
	syncButtons()
end

function tool:OnOption(key, value)
	if key == "zoneOpen" and value then openZone() end
	wipe(kindCache)
	run()
end
