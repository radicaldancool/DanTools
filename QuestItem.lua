-- Quest Item: adds the quest an item belongs to on its tooltip. Looks through the quest log for
-- objectives that name the item, quests with a usable item, and bag items that start a quest.

local _, DanTools = ...

local tool = DanTools:AddTool({
	key = "questitem",
	name = "Quest Item",
	desc = "Quest name on item tooltips",
	options = {
		{ key = "reward", label = "Turn-in reward", default = true },
	},
})

-- Things handed in for one fixed reward: a Darkmoon card's suit, or its deck, to the trinket it makes.
local SUITS = {
	Beasts = { 19288, "Darkmoon Card: Blue Dragon" },
	Warlords = { 19287, "Darkmoon Card: Heroism" },
	Elementals = { 19289, "Darkmoon Card: Maelstrom" },
	Portals = { 19290, "Darkmoon Card: Twisting Nether" },
}

local function rewardOf(name)
	if not name then return end
	local suit = name:match("^%a+ of (%a+)$") or name:match("^(%a+) Deck$")
	return suit and SUITS[suit]
end

-- What a reward does: its "Equip:" and "Use:" lines, read off a tooltip nobody sees. Empty till the
-- game has the item's details, which it fetches on the first ask.
local scan
local effects = {}
local function effectsOf(id)
	if effects[id] then return effects[id] end
	scan = scan or CreateFrame("GameTooltip", "DanToolsRewardScan", nil, "GameTooltipTemplate")
	scan:SetOwner(WorldFrame, "ANCHOR_NONE")
	scan:ClearLines()
	local ok = pcall(scan.SetHyperlink, scan, "item:" .. id)
	local lines = {}
	if ok then
		for i = 2, scan:NumLines() do
			local line = _G["DanToolsRewardScanTextLeft" .. i]
			local text = line and DanTools.plain(line:GetText())
			if type(text) == "string" and (text:find("^Equip:") or text:find("^Use:")) then lines[#lines + 1] = text end
		end
	end
	scan:Hide()
	if #lines > 0 then effects[id] = lines end
	return lines
end

local function addReward(tooltip, name)
	local reward = rewardOf(name)
	if not reward then return end
	local id, plainName = reward[1], reward[2]
	local _, link = C_Item.GetItemInfo(id)
	tooltip:AddLine(" ")
	tooltip:AddLine(link or plainName, 0.64, 0.21, 0.93)
	for _, text in ipairs(effectsOf(id)) do tooltip:AddLine(text, 0, 1, 0, true) end
	return true
end

local byName, byID, dirty = {}, {}, true

local function add(map, key, title, progress)
	local list = map[key]
	if not list then list = {}; map[key] = list end
	for _, q in ipairs(list) do
		if q.title == title then return end
	end
	list[#list + 1] = { title = title, progress = progress }
end

-- "Wolf Pelt: 3/8" and "3/8 Wolf Pelt" both give "Wolf Pelt".
local function itemOf(text)
	local name = text:match("^(.-)%s*:%s*%d+%s*/%s*%d+$") or text:match("^%d+%s*/%s*%d+%s+(.+)$") or text
	return (name:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function rebuild()
	dirty = false
	wipe(byName)
	wipe(byID)
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return end
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info and not info.isHeader and not info.isHidden and info.title then
			local objectives = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(info.questID)
			for _, o in ipairs(objectives or {}) do
				if o.type == "item" and o.text and o.text ~= "" then
					local progress = o.numRequired and o.numRequired > 0 and (o.numFulfilled .. "/" .. o.numRequired) or nil
					add(byName, itemOf(o.text), info.title, progress)
				end
			end
			local link = GetQuestLogSpecialItemInfo and GetQuestLogSpecialItemInfo(i)
			local id = link and tonumber(link:match("item:(%d+)"))
			if id then add(byID, id, info.title) end
		end
	end
end

-- An item in the bags that starts a quest, or belongs to one the game knows about.
local function fromBags(id)
	if not (C_Container and C_Container.GetContainerItemQuestInfo) then return end
	for bag = 0, NUM_BAG_SLOTS or 4 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			if C_Container.GetContainerItemID(bag, slot) == id then
				local info = C_Container.GetContainerItemQuestInfo(bag, slot)
				local quest = info and info.questID
				return quest and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(quest)
			end
		end
	end
end

local function addTooltip(tooltip, data)
	if not tool.db.enabled then return end
	if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
	local name, link, id
	if tooltip.GetItem then name, link = tooltip:GetItem() end
	id = (data and data.id) or (link and tonumber(link:match("item:(%d+)")))
	if not name and id then name = C_Item.GetItemInfo(id) end
	if not name and not id then return end
	if dirty then rebuild() end
	local shown = {}
	local function show(list)
		for _, q in ipairs(list or shown) do
			if not shown[q.title] then
				shown[q.title] = true
				if q.progress then
					tooltip:AddDoubleLine(q.title, q.progress, 1, 0.82, 0, 1, 1, 1)
				else
					tooltip:AddLine(q.title, 1, 0.82, 0)
				end
			end
		end
	end
	if name then show(byName[name] or {}) end
	if id then show(byID[id] or {}) end
	if not next(shown) and id then
		local title = fromBags(id)
		if title then show({ { title = title } }) end
	end
	local rewarded = tool.db.reward and addReward(tooltip, name)
	if next(shown) or rewarded then tooltip:Show() end
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function() dirty = true end)

function tool:OnLoad()
	if TooltipDataProcessor and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, addTooltip)
	else
		GameTooltip:HookScript("OnTooltipSetItem", addTooltip)
		ItemRefTooltip:HookScript("OnTooltipSetItem", addTooltip)
	end
end

function tool:OnEnable()
	dirty = true
	frame:RegisterEvent("QUEST_LOG_UPDATE")
	frame:RegisterEvent("QUEST_ACCEPTED")
	frame:RegisterEvent("QUEST_REMOVED")
end

function tool:OnDisable()
	frame:UnregisterAllEvents()
end
