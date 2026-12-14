-- Export: a button on the character screen, the bags and the talent window. Each opens a box of plain
-- text (your gear, what your bags hold, the talents you have taken) to copy out of the game.

local _, DanTools = ...

local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local GetDetailedItemLevelInfo = C_Item and C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo

local tool = DanTools:AddTool({
	key = "export",
	name = "Export",
	desc = "Gear, bags, talents as text",
	options = {
		{ key = "stats", label = "Item stats", default = true },
		{ key = "junk", label = "Gray items", default = false },
	},
})

-- equip slots, in the order they are listed
local SLOTS = {
	{ "Head", 1 }, { "Neck", 2 }, { "Shoulder", 3 }, { "Back", 15 }, { "Chest", 5 }, { "Wrist", 9 },
	{ "Hands", 10 }, { "Waist", 6 }, { "Legs", 7 }, { "Feet", 8 }, { "Ring 1", 11 }, { "Ring 2", 12 },
	{ "Trinket 1", 13 }, { "Trinket 2", 14 }, { "Main hand", 16 }, { "Off hand", 17 }, { "Ranged", 18 },
}
-- things you can equip that aren't gear worth describing
local NOT_GEAR = {
	[""] = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_BODY = true, INVTYPE_TABARD = true,
	INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true,
}
-- tooltip lines that say nothing about what an item does
local DULL = { "^Durability", "^Sell Price", "^<", "^Equipment Sets", "^Soulbound", "^Binds when",
	"^Item Level", "^Unique" }

---------------------------------------------------------------------------------------------------
-- reading items

local function clean(text)
	if type(text) ~= "string" then return end
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
	text = text:gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
	if text ~= "" then return text end
end

local scanner
-- The lines of an item's tooltip, as plain text. how is "slot" (a = equip slot) or "bag" (a, b = bag, slot).
local function tipLines(how, a, b)
	local lines = {}
	local function add(left, right)
		left, right = clean(left), clean(right)
		if left and right then left = left .. " " .. right end
		if left or right then lines[#lines + 1] = left or right end
	end
	if C_TooltipInfo and C_TooltipInfo.GetInventoryItem and C_TooltipInfo.GetBagItem then
		local ok, data
		if how == "slot" then
			ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", a)
		else
			ok, data = pcall(C_TooltipInfo.GetBagItem, a, b)
		end
		if ok and data and data.lines then
			for _, line in ipairs(data.lines) do
				if TooltipUtil and TooltipUtil.SurfaceArgs then pcall(TooltipUtil.SurfaceArgs, line) end
				add(line.leftText, line.rightText)
			end
			return lines
		end
	end
	if not scanner then
		scanner = CreateFrame("GameTooltip", "DanToolsExportTip", UIParent, "GameTooltipTemplate")
	end
	scanner:SetOwner(UIParent, "ANCHOR_NONE")
	if how == "slot" then scanner:SetInventoryItem("player", a) else scanner:SetBagItem(a, b) end
	for i = 1, scanner:NumLines() do
		local left, right = _G["DanToolsExportTipTextLeft" .. i], _G["DanToolsExportTipTextRight" .. i]
		add(left and left:GetText(), right and right:IsShown() and right:GetText())
	end
	scanner:Hide()
	return lines
end

local function statText(how, a, b)
	local kept = {}
	for i, line in ipairs(tipLines(how, a, b)) do
		local dull = i == 1 -- the name
		for _, pattern in ipairs(DULL) do
			if line:find(pattern) then dull = true end
		end
		if not dull then kept[#kept + 1] = line end
	end
	if #kept > 0 then return table.concat(kept, "; ") end
end

local function qualityName(quality)
	return quality and _G["ITEM_QUALITY" .. quality .. "_DESC"]
end

-- "Name (ilvl 60, Rare)" and, on its own line, what the item does
local function describe(link, quality, how, a, b)
	local name = link:match("%[(.-)%]") or "?"
	local notes = {}
	local level = GetDetailedItemLevelInfo and GetDetailedItemLevelInfo(link)
	if level then notes[#notes + 1] = "ilvl " .. level end
	local rarity = qualityName(quality)
	if rarity then notes[#notes + 1] = rarity end
	if #notes > 0 then name = name .. " (" .. table.concat(notes, ", ") .. ")" end
	local stats = tool.db.stats and statText(how, a, b)
	return name, stats
end

local function isGear(link)
	local _, _, _, equipLoc = GetItemInfoInstant(link)
	return equipLoc and not NOT_GEAR[equipLoc]
end

---------------------------------------------------------------------------------------------------
-- the three lists

local function who()
	local first, last = UnitName("player")
	local name = first or "?"
	if last and last ~= "" then name = name .. " " .. last end
	local class, race = UnitClass("player"), UnitRace("player")
	return ("%s: level %d %s %s"):format(name, UnitLevel("player") or 0, race or "", class or "")
end

local function gearText()
	local out = { who(), "", "Equipped gear" }
	for _, slot in ipairs(SLOTS) do
		local link = GetInventoryItemLink("player", slot[2])
		if link then
			local name, stats = describe(link, GetInventoryItemQuality("player", slot[2]), "slot", slot[2])
			out[#out + 1] = slot[1] .. ": " .. name
			if stats then out[#out + 1] = "    " .. stats end
		else
			out[#out + 1] = slot[1] .. ": empty"
		end
	end
	return table.concat(out, "\n")
end

local function bagText()
	local gear, other, counts, order = {}, {}, {}, {}
	local last = (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0)
	for bag = 0, last do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local link = info and info.hyperlink
			if link and (tool.db.junk or info.quality ~= 0) then
				if isGear(link) then
					local name, stats = describe(link, info.quality, "bag", bag, slot)
					gear[#gear + 1] = name
					if stats then gear[#gear + 1] = "    " .. stats end
				else
					local name = link:match("%[(.-)%]") or "?"
					if not counts[name] then
						counts[name] = 0
						order[#order + 1] = name
					end
					counts[name] = counts[name] + (info.stackCount or 1)
				end
			end
		end
	end
	table.sort(order)
	for _, name in ipairs(order) do
		other[#other + 1] = counts[name] > 1 and (name .. " x" .. counts[name]) or name
	end
	local out = { who(), "", "Gear in bags" }
	if #gear == 0 then gear[1] = "None" end
	for _, line in ipairs(gear) do out[#out + 1] = line end
	out[#out + 1] = ""
	out[#out + 1] = "Other items in bags"
	if #other == 0 then other[1] = "None" end
	for _, line in ipairs(other) do out[#out + 1] = line end
	return table.concat(out, "\n")
end

-- talent trees the old way: tabs of talents with ranks
local function tabTalents(out)
	if not (GetNumTalentTabs and GetTalentTabInfo and GetNumTalents and GetTalentInfo) then return end
	local found
	for tab = 1, GetNumTalentTabs() or 0 do
		local a, b, c, _, e = GetTalentTabInfo(tab)
		local tabName, spent = a, c
		if type(a) == "number" then tabName, spent = b, e end -- later versions lead with an id
		local rows = {}
		for i = 1, GetNumTalents(tab) or 0 do
			local name, _, tier, column, rank, maxRank = GetTalentInfo(tab, i)
			if type(name) ~= "string" then return found end -- not this kind of talent system
			if (rank or 0) > 0 then
				rows[#rows + 1] = { tier or 0, column or 0, ("  %s %d/%d"):format(name, rank, maxRank or rank) }
			end
		end
		table.sort(rows, function(x, y)
			if x[1] ~= y[1] then return x[1] < y[1] end
			return x[2] < y[2]
		end)
		if type(tabName) == "string" then
			found = true
			out[#out + 1] = ("%s (%d)"):format(tabName, tonumber(spent) or #rows)
			if #rows == 0 then out[#out + 1] = "  None" end
			for _, row in ipairs(rows) do out[#out + 1] = row[3] end
		end
	end
	return found
end

-- talent trees the new way: nodes in a loadout
local function nodeTalents(out)
	if not (C_ClassTalents and C_Traits and C_ClassTalents.GetActiveConfigID) then return end
	local config = C_ClassTalents.GetActiveConfigID()
	local info = config and C_Traits.GetConfigInfo(config)
	if not info or not info.treeIDs then return end
	local rows = {}
	for _, tree in ipairs(info.treeIDs) do
		for _, nodeID in ipairs(C_Traits.GetTreeNodes(tree) or {}) do
			local node = C_Traits.GetNodeInfo(config, nodeID)
			local rank = node and (node.activeRank or node.ranksPurchased) or 0
			local entryID = node and node.activeEntry and node.activeEntry.entryID
			if rank > 0 and entryID then
				local entry = C_Traits.GetEntryInfo(config, entryID)
				local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
				local spell = def and (def.overriddenSpellID or def.spellID)
				local name = def and def.overrideName
				if not name and spell then
					name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spell) or (GetSpellInfo and GetSpellInfo(spell))
				end
				if name then
					rows[#rows + 1] = { node.posY or 0, node.posX or 0, ("  %s %d/%d"):format(name, rank, node.maxRanks or rank) }
				end
			end
		end
	end
	if #rows == 0 then return end
	table.sort(rows, function(x, y)
		if x[1] ~= y[1] then return x[1] < y[1] end
		return x[2] < y[2]
	end)
	for _, row in ipairs(rows) do out[#out + 1] = row[3] end
	return true
end

local function talentText()
	local out = { who(), "", "Talents taken" }
	local ok, found = pcall(tabTalents, out)
	if not (ok and found) then
		ok, found = pcall(nodeTalents, out)
	end
	if not (ok and found) then out[#out + 1] = "None" end
	return table.concat(out, "\n")
end

local LISTS = {
	gear = { "Gear", gearText },
	bags = { "Bags", bagText },
	talents = { "Talents", talentText },
	all = { "Everything", function()
		local gear, bags, talents = gearText(), bagText(), talentText()
		local head = who() .. "\n\n" -- said once, at the top
		return gear .. "\n\n" .. bags:sub(#head + 1) .. "\n\n" .. talents:sub(#head + 1)
	end },
}

---------------------------------------------------------------------------------------------------
-- the box of text

local window
local function open(which)
	local list = LISTS[which]
	if not window then
		window = CreateFrame("Frame", "DanToolsExportFrame", UIParent, "BackdropTemplate")
		window:SetSize(540, 440)
		window:SetPoint("CENTER")
		window:SetFrameStrata("DIALOG")
		window:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		window:SetBackdropColor(0, 0, 0, 0.92)
		window:SetBackdropBorderColor(0.6, 0.6, 0.6)
		window:EnableMouse(true)
		window:SetMovable(true)
		window:SetClampedToScreen(true)
		window:RegisterForDrag("LeftButton")
		window:SetScript("OnDragStart", window.StartMoving)
		window:SetScript("OnDragStop", window.StopMovingOrSizing)
		tinsert(UISpecialFrames, "DanToolsExportFrame") -- Escape closes it

		window.title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		window.title:SetPoint("TOPLEFT", 12, -10)
		local hint = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		hint:SetPoint("LEFT", window.title, "RIGHT", 10, 0)
		hint:SetText("Ctrl+C")
		local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", 0, 0)

		local scroll = CreateFrame("ScrollFrame", "DanToolsExportScroll", window, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 12, -32)
		scroll:SetPoint("BOTTOMRIGHT", -32, 12)
		local box = CreateFrame("EditBox", nil, scroll)
		box:SetMultiLine(true)
		box:SetAutoFocus(false)
		box:SetFontObject(ChatFontNormal)
		box:SetWidth(490)
		box:SetScript("OnEscapePressed", function() window:Hide() end)
		box:SetScript("OnTextChanged", function(self, typed)
			if typed then -- it is there to copy, not to edit
				self:SetText(window.text or "")
				self:HighlightText()
			end
		end)
		scroll:SetScrollChild(box)
		scroll:EnableMouse(true)
		scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
		window.box, window.scroll = box, scroll
	end
	local ok, text = pcall(list[2])
	window.text = ok and text or "Nothing to show"
	window.title:SetText(list[1])
	window:Show()
	window.box:SetText(window.text)
	window.scroll:SetVerticalScroll(0)
	window.box:SetCursorPosition(0)
	window.box:SetFocus()
	window.box:HighlightText()
end

---------------------------------------------------------------------------------------------------
-- the buttons on the game's windows

local buttons = {}

local function closeButtonOf(frame)
	local name = frame.GetName and frame:GetName()
	return frame.CloseButton or (name and _G[name .. "CloseButton"])
end

-- One "Export" button on a window's title bar, left of its corner buttons.
local function place(key, parent, host, which)
	if buttons[key] or not parent or not host then return end
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(58, 18)
	button:SetText("Export")
	button:SetFrameLevel((parent:GetFrameLevel() or 1) + 10)
	local corner = host.MaximizeMinimizeButton or closeButtonOf(host)
	if corner then
		button:SetPoint("RIGHT", corner, "LEFT", -2, 0)
	else
		button:SetPoint("TOPRIGHT", host, "TOPRIGHT", -34, -4)
	end
	button:SetScript("OnClick", function() open(which) end)
	buttons[key] = button
end

local function placeAll()
	if not tool.db then return end
	if CharacterFrame and PaperDollFrame then place("gear", PaperDollFrame, CharacterFrame, "gear") end
	if ContainerFrameCombinedBags then place("bags", ContainerFrameCombinedBags, ContainerFrameCombinedBags, "bags") end
	if ContainerFrame1 then place("backpack", ContainerFrame1, ContainerFrame1, "bags") end
	local spells = PlayerSpellsFrame
	if spells and spells.TalentsFrame then
		place("talents", spells.TalentsFrame, spells, "talents")
	elseif PlayerTalentFrame then
		place("talents", PlayerTalentFrame, PlayerTalentFrame, "talents")
	elseif ClassTalentFrame then
		place("talents", ClassTalentFrame, ClassTalentFrame, "talents")
	end
	for _, button in pairs(buttons) do button:SetShown(tool.db.enabled) end
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function() C_Timer.After(0, placeAll) end)

function tool:OnLoad()
	events:RegisterEvent("ADDON_LOADED") -- the talent window only exists once it has been opened
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
end

function tool:OnEnable()
	placeAll()
end

function tool:OnDisable()
	placeAll()
	if window then window:Hide() end
end

-- settings: the same lists, and all three in one
function tool:BuildPreview(parent)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(360, 24)
	local x = 0
	for _, which in ipairs({ "gear", "bags", "talents", "all" }) do
		local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		button:SetSize(which == "all" and 92 or 76, 22)
		button:SetText(LISTS[which][1])
		button:SetPoint("LEFT", x, 0)
		button:SetScript("OnClick", function() open(which) end)
		x = x + button:GetWidth() + 6
	end
	return row, 24, function() end
end
