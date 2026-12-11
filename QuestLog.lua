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
	},
})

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

local function zoneCounts()
	local counts, zone = {}
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return counts end
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info then
			if info.isHeader then
				zone = info.title
				if zone then counts[zone] = counts[zone] or 0 end
			elseif zone and not info.isHidden and not info.isTask and not info.isBounty then
				counts[zone] = counts[zone] + 1
			end
		end
	end
	return counts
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
		if child:IsShown() and anchor == root and not objectives[child] and child:GetTop() then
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

	local counts = not off and db.counts and zoneCounts()
	for header in pairs(headers) do
		local pure, fs = headerText(header)
		if fs and pure then
			local n = counts and counts[pure]
			local shown = (n and n > 0) and (pure .. "  |cff909090" .. n .. "|r") or pure
			if fs:GetText() ~= shown then fs:SetText(shown) end
			label[header] = { pure = pure, shown = shown }
		end
	end

	if not off and db.zoneFirst then
		local lead, blocks, current = {}, {}
		for _, child in ipairs(list) do
			if headers[child] then
				current = { child }
				blocks[#blocks + 1] = current
			elseif current then
				current[#current + 1] = child
			else
				lead[#lead + 1] = child
			end
		end
		for i, block in ipairs(blocks) do
			if here(label[block[1]] and label[block[1]].pure) then
				table.insert(blocks, 1, table.remove(blocks, i))
				break
			end
		end
		list = lead
		for _, block in ipairs(blocks) do
			for _, child in ipairs(block) do list[#list + 1] = child end
		end
	end

	local scale = off and 1 or (db.headerSize or 80) / 100
	local extra = off and 0 or (db.spacing or 0)
	local gapHeader, gapTitle, gapObjective = 2, 1, 0
	if off then gapHeader, gapTitle, gapObjective = 10, 6, 2 end
	local rootLeft = root:GetLeft() or 0
	local y, first = 0, true
	local showLines = off or db.objectives
	for line in pairs(objectives) do line:SetShown(showLines) end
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
			local s = 1
			if headers[child] then
				s = scale
				stockWidth[child] = stockWidth[child] or child:GetWidth() * child:GetScale()
				child:SetScale(s)
				child:SetWidth(stockWidth[child] / s)
			end
			if not first then
				y = y + (headers[child] and gapHeader or isObjective and gapObjective or gapTitle) + extra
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
local function run()
	if tool.db and tool.db.enabled then layout() end
	if syncButtons and tool.db then syncButtons() end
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

local foldButton, trackButton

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

local function watched(id)
	return C_QuestLog.GetQuestWatchType and C_QuestLog.GetQuestWatchType(id) ~= nil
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
	trackButton:SetShown(on)
	if not on then return end
	local open = anyOpen()
	foldButton.tip = open and "Collapse all" or "Expand all"
	foldButton:SetNormalTexture(open and "Interface\Buttons\UI-MinusButton-Up" or "Interface\Buttons\UI-PlusButton-Up")
	local all = allWatched()
	trackButton.tip = all and "Untrack all" or "Track all"
	trackButton.check:SetShown(all)
end

local function makeButton(onClick)
	local b = CreateFrame("Button", nil, QuestScrollFrame)
	b:SetSize(18, 18)
	b:SetFrameLevel(QuestScrollFrame:GetFrameLevel() + 20)
	b:SetHighlightTexture("Interface\Buttons\UI-PlusButton-Hilight", "ADD")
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
	trackButton:SetNormalTexture("Interface\Buttons\UI-CheckBox-Up")
	trackButton.check = trackButton:CreateTexture(nil, "OVERLAY")
	trackButton.check:SetTexture("Interface\Buttons\UI-CheckBox-Check")
	trackButton.check:SetAllPoints()
	local gear = QuestScrollFrame.SettingsDropdown
	if gear then
		trackButton:SetPoint("RIGHT", gear, "LEFT", -4, 0)
	else
		trackButton:SetPoint("BOTTOMRIGHT", QuestScrollFrame, "TOPRIGHT", -60, 6)
	end
	foldButton:SetPoint("RIGHT", trackButton, "LEFT", -3, 0)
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
	run()
end
