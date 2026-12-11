-- Quest Colors: tints Questie's map and minimap icons for chosen quests. Questie draws each icon through
-- QuestieMap:DrawWorldIcon, so that call is wrapped and the icon it returns is tinted. Questie is addon
-- code like this, so nothing of the game's own UI is touched.

local _, DanTools = ...

local tool = DanTools:AddTool({
	key = "questcolor",
	name = "Quest Colors",
	desc = "Tints Questie map icons",
	options = {
		{ key = "cloth", label = "Cloth donations", default = true },
	},
})

local GREEN = { 0.2, 1, 0.2 }

local CLOTH = { "Donation of Wool", "Donation of Silk", "Donation of Mageweave", "Donation of Runecloth", "Additional Runecloth" }

-- The tint for a quest, or nil to leave its icon alone.
local function colorFor(quest)
	local db = tool.db
	local name = quest and quest.name
	if not (db and db.enabled and name) then return end
	if db.cloth then
		for _, part in ipairs(CLOTH) do
			if name:find(part, 1, true) then return GREEN end
		end
	end
end

local painted = setmetatable({}, { __mode = "k" }) -- icon frames we tinted

-- A quest starter that is an object or item shows the "!" as a badge on the overlay; others show it as the picture.
local function paint(icon)
	local data = type(icon) == "table" and icon.data
	if not (data and icon.texture) then return end
	local color = data.Type == "available" and colorFor(data.QuestData)
	if not color and not painted[icon] then return end
	local used = Questie and Questie.usedIcons
	local art = used and used[data.Icon]
	if color and used and data.Icon == Questie.ICON_TYPE_REPEATABLE then
		art = used[Questie.ICON_TYPE_AVAILABLE] -- the repeatable icon is blue, which a tint only darkens
	end
	if art and icon.SetQuestIcon then icon:SetQuestIcon(art) end
	local r, g, b = 1, 1, 1
	if color then r, g, b = color[1], color[2], color[3] end
	if data.StarterType and icon.overlayTexture then
		icon.overlayTexture:SetVertexColor(r, g, b)
	else
		icon.texture:SetVertexColor(r, g, b, icon.texture.a or 1)
		if icon.overlayTexture then icon.overlayTexture:SetVertexColor(1, 1, 1) end
	end
	painted[icon] = color and true or nil
end

local map

local function sweep()
	if not map then return end
	for _, names in pairs(map.questIdFrames or {}) do
		for _, name in pairs(names) do
			paint(_G[name])
		end
	end
end

local function hook()
	if map or not QuestieLoader then return end
	local found = QuestieLoader:ImportModule("QuestieMap")
	if not (found and found.DrawWorldIcon) then return end
	map = found
	local draw = map.DrawWorldIcon
	map.DrawWorldIcon = function(...)
		local a, b = draw(...)
		paint(a)
		paint(b)
		return a, b
	end
	sweep()
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", hook)

function tool:OnEnable()
	frame:RegisterEvent("ADDON_LOADED")
	frame:RegisterEvent("PLAYER_LOGIN")
	hook()
	sweep()
end

function tool:OnDisable()
	frame:UnregisterAllEvents()
	sweep()
end

function tool:OnOption()
	sweep()
end
