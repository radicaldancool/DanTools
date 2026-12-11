-- Bar Ranks: finds spells on your action bars that you know a higher rank of, and asks whether to
-- swap them. Each spell has a checkbox; "Update" swaps the ticked ones and remembers the unticked ones
-- as wanted at that rank, "Ignore" remembers them all. A remembered spell isn't asked about again.
-- Bars can't be changed in a fight, so the question waits for the fight to end.

local _, DanTools = ...
local plain = DanTools.plain

local tool = DanTools:AddTool({
	key = "barranks",
	name = "Bar Ranks",
	desc = "Offers to update low-rank spells on your bars",
	options = {
		{ key = "remember", label = "Remember ignored", default = true },
	},
})

local SLOTS, MAX_ROWS, ROW_H, WIDTH = 180, 12, 24, 250

local function call(fn, ...)
	if not fn then return nil end
	local ok, result = pcall(fn, ...)
	if ok then return plain(result) end
end

local function spellName(id)
	return C_Spell and call(C_Spell.GetSpellName, id) or call(GetSpellInfo, id)
end

-- "Rank 6" -> 6; 0 for a spell with no rank, or one whose rank the game hasn't loaded yet.
local function rankOf(id)
	local text = C_Spell and call(C_Spell.GetSpellSubtext, id) or call(GetSpellSubtext, id)
	return type(text) == "string" and tonumber(text:match("%d+")) or 0
end

-- Every castable spell in your spellbook, by name: name -> { spell IDs }.
local function spellbook()
	local byName = {}
	local book, bank = C_SpellBook, Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
	if not (book and book.GetNumSpellBookSkillLines and bank) then return byName end
	for line = 1, call(book.GetNumSpellBookSkillLines) or 0 do
		local ok, info = pcall(book.GetSpellBookSkillLineInfo, line)
		if ok and info then
			local first, count = plain(info.itemIndexOffset) or 0, plain(info.numSpellBookItems) or 0
			for index = first + 1, first + count do
				local okItem, item = pcall(book.GetSpellBookItemInfo, index, bank)
				local id = okItem and item and plain(item.spellID)
				local name = id and not plain(item.isPassive) and spellName(id)
				if name then
					byName[name] = byName[name] or {}
					table.insert(byName[name], id)
				end
			end
		end
	end
	return byName
end

local retry -- a rank wasn't loaded yet: look again shortly

-- The highest rank you know of this spell and its rank, if that's above the one given.
local function best(id, byName)
	local name = spellName(id)
	if not name then return end
	local rank = rankOf(id)
	local candidates = {}
	for _, other in ipairs(byName[name] or {}) do candidates[#candidates + 1] = other end
	local named = C_Spell and call(C_Spell.GetSpellInfo, name) -- by name the game answers with the rank you'd cast
	if type(named) == "table" and plain(named.spellID) then candidates[#candidates + 1] = plain(named.spellID) end
	local top, topRank = nil, rank
	for _, other in ipairs(candidates) do
		local otherRank = rankOf(other)
		if rank == 0 and otherRank > 0 then
			if C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, id) end
			retry = true
			return
		end
		if otherRank > topRank then top, topRank = other, otherRank end
	end
	if top and rank > 0 then return top, name, rank, topRank end
end

-- The low-rank spells on the bars: { old, new, name, rank, top, slots }, one per spell.
local function find()
	local list, byOld, byName = {}, {}, spellbook()
	local ignore = tool.db.remember and tool.db.ignore or {}
	for slot = 1, SLOTS do
		local ok, kind, id, sub = pcall(GetActionInfo, slot)
		kind, id, sub = plain(kind), plain(id), plain(sub)
		if ok and kind == "spell" and type(id) == "number" and (sub == nil or sub == "spell") and not ignore[id] then
			local entry = byOld[id]
			if entry == nil then
				local new, name, rank, top = best(id, byName)
				entry = new and { old = id, new = new, name = name, rank = rank, top = top, slots = {} } or false
				byOld[id] = entry
				if entry then list[#list + 1] = entry end
			end
			if entry then entry.slots[#entry.slots + 1] = slot end
		end
	end
	table.sort(list, function(a, b) return a.name < b.name end)
	return list
end

local function pickup(id)
	if C_Spell and C_Spell.PickupSpell then return pcall(C_Spell.PickupSpell, id) end
	return pcall(PickupSpell, id)
end

-- Puts the higher rank on every slot that still holds the lower one.
local function swap(entry)
	for _, slot in ipairs(entry.slots) do
		if InCombatLockdown() then return end
		local ok, kind, id = pcall(GetActionInfo, slot)
		if ok and plain(kind) == "spell" and plain(id) == entry.old then
			ClearCursor()
			pickup(entry.new)
			if call(GetCursorInfo) == "spell" then -- an empty cursor would lift the old spell off the bar
				PlaceAction(slot)
			end
			ClearCursor()
		end
	end
end

local popup, shown, dismissed
local refresh

local function signature(list)
	local ids = {}
	for i, entry in ipairs(list) do ids[i] = entry.old end
	return table.concat(ids, ",")
end

local function remember(entry)
	if not tool.db.remember then return end
	tool.db.ignore = tool.db.ignore or {}
	tool.db.ignore[entry.old] = true
end

local function makePopup()
	popup = CreateFrame("Frame", "DanToolsBarRanks", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	DanTools.Skin(popup)
	popup:SetFrameStrata("DIALOG")
	popup:SetPoint("TOP", UIParent, "TOP", 0, -160)
	popup:SetClampedToScreen(true)
	popup:SetMovable(true)
	popup:EnableMouse(true)
	popup:RegisterForDrag("LeftButton")
	popup:SetScript("OnDragStart", popup.StartMoving)
	popup:SetScript("OnDragStop", popup.StopMovingOrSizing)
	popup:SetScript("OnHide", function()
		if shown then dismissed = signature(shown) end -- closed without an answer: not asked again this session
		shown = nil
	end)
	popup:Hide()
	tinsert(UISpecialFrames, "DanToolsBarRanks")

	local title = popup:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	title:SetPoint("TOP", 0, -10)
	title:SetText("Update ranks")

	popup.rows = {}
	for i = 1, MAX_ROWS do
		local row = CreateFrame("Frame", nil, popup)
		row:SetSize(WIDTH - 20, ROW_H)
		row:SetPoint("TOPLEFT", 10, -30 - (i - 1) * ROW_H)
		row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
		row.check:SetSize(22, 22)
		row.check:SetPoint("LEFT")
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(18, 18)
		row.icon:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		row.ranks = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		row.ranks:SetPoint("RIGHT")
		row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
		row.name:SetPoint("RIGHT", row.ranks, "LEFT", -6, 0)
		row.name:SetJustifyH("LEFT")
		row.name:SetWordWrap(false)
		popup.rows[i] = row
	end

	local function answer(update)
		local list = shown
		shown = nil
		popup:Hide()
		if not list or InCombatLockdown() then return end
		if not update then dismissed = signature(list) end -- with nothing remembered, still not asked again this session
		for i, entry in ipairs(list) do
			if update and popup.rows[i].check:GetChecked() then
				swap(entry)
			else
				remember(entry)
			end
		end
		refresh() -- more than fit in the window: the rest come next
	end

	popup.update = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
	popup.update:SetSize(100, 22)
	popup.update:SetText("Update")
	popup.update:SetPoint("BOTTOMLEFT", 12, 10)
	popup.update:SetScript("OnClick", function() answer(true) end)

	popup.ignore = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
	popup.ignore:SetSize(100, 22)
	popup.ignore:SetText("Ignore")
	popup.ignore:SetPoint("BOTTOMRIGHT", -12, 10)
	popup.ignore:SetScript("OnClick", function() answer(false) end)
end

local function show(list)
	if not popup then makePopup() end
	local count = math.min(#list, MAX_ROWS)
	local now = {}
	for i = 1, MAX_ROWS do
		local row, entry = popup.rows[i], i <= count and list[i] or nil
		row:SetShown(entry ~= nil)
		if entry then
			now[i] = entry
			row.check:SetChecked(true)
			row.icon:SetTexture(C_Spell and call(C_Spell.GetSpellTexture, entry.new) or call(GetSpellTexture, entry.new))
			row.name:SetText(entry.name)
			row.ranks:SetText(("%d > |cff40ff40%d|r"):format(entry.rank, entry.top))
		end
	end
	popup:SetSize(WIDTH, 30 + count * ROW_H + 42)
	shown = now
	popup:Show()
end

local queued, tries = false, 0

local function scan()
	queued = false
	if not (tool.db and tool.db.enabled) or InCombatLockdown() then return end
	if popup and popup:IsShown() then return end -- an answer is pending
	retry = false
	local list = find()
	if retry and tries < 5 then
		tries = tries + 1
		refresh()
	end
	if #list == 0 or signature(list) == dismissed then return end
	show(list)
end

function refresh()
	if queued then return end
	queued = true
	C_Timer.After(2, scan) -- once the spellbook and bars have settled
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_DISABLED" then
		if popup and popup:IsShown() then
			shown = nil -- hidden by the fight, not by you: asked again after it
			popup:Hide()
		end
		return
	end
	if event ~= "ACTIONBAR_SLOT_CHANGED" then tries = 0 end
	refresh()
end)

function tool:OnEnable()
	for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "SPELLS_CHANGED",
		"LEARNED_SPELL_IN_TAB", "ACTIONBAR_SLOT_CHANGED" }) do
		pcall(events.RegisterEvent, events, event) -- not every version of the game has every one
	end
	refresh()
end

function tool:OnDisable()
	events:UnregisterAllEvents()
	if popup then
		shown = nil
		popup:Hide()
	end
end

function tool:OnOption(key, value)
	if key == "remember" and not value then tool.db.ignore = nil end -- switched off: ask about them again
	dismissed = nil
	refresh()
end
