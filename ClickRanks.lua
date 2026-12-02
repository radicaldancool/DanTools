-- Click Cast: two helpers for the game's click casting.
-- "Spellbook button" puts a button in the spellbook that opens the click casting window.
-- "Highest rank": click casting keeps the rank of a spell you bound. This swaps each bound spell for
-- the highest rank you know, when you log in and whenever you learn spells.
-- Bindings can't be changed in a fight or while the game's own click casting window is open (it would
-- save its older copy over the change), so both are waited out.

local _, DanTools = ...
local plain = DanTools.plain

local tool = DanTools:AddTool({
	key = "clickcast",
	name = "Click Cast",
	desc = "Spellbook button, auto highest rank",
	options = {
		{ key = "button", label = "Spellbook button", default = true },
		{ key = "ranks", label = "Always highest rank", default = false }, -- it rewrites your click bindings, so it's yours to switch on
	},
})

local queued, warned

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

-- Every spell in your spellbook, by name: name -> { spell IDs }.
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

-- The highest rank you know of the spell with this ID, or nil if that's the one given (or it's too
-- early to tell).
local function best(id, byName)
	local name = spellName(id)
	if not name then return end
	local top, topRank = id, rankOf(id)
	local candidates = byName[name] or {}
	local named = C_Spell and call(C_Spell.GetSpellInfo, name) -- by name the game answers with the rank you'd cast
	if type(named) == "table" and plain(named.spellID) then candidates[#candidates + 1] = plain(named.spellID) end
	local bound = topRank
	for _, other in ipairs(candidates) do
		local rank = rankOf(other)
		if bound == 0 and rank > 0 then -- the bound one's rank hasn't loaded: ask for it and try again later
			if C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, id) end
			return
		end
		if rank > topRank or (rank == topRank and rank == 0 and other > top) then top, topRank = other, rank end
	end
	if top ~= id and call(C_ClickBindings.CanSpellBeClickBound, top) ~= false then return top, name, topRank end
end

local function update()
	queued = false
	if not (tool.db.enabled and tool.db.ranks) or not C_ClickBindings or InCombatLockdown() then return end
	if ClickBindingFrame and ClickBindingFrame:IsShown() then return end
	local ok, profile = pcall(C_ClickBindings.GetProfileInfo)
	if not ok or type(profile) ~= "table" then return end
	local spell = Enum.ClickBindingType and Enum.ClickBindingType.Spell
	local byName, changed = spellbook(), {}
	for _, binding in ipairs(profile) do
		if binding.type == spell and type(plain(binding.actionID)) == "number" then
			local id, name, rank = best(binding.actionID, byName)
			if id then
				binding.actionID = id
				changed[#changed + 1] = rank > 0 and ("%s %d"):format(name, rank) or name
			end
		end
	end
	if #changed == 0 then return end
	pcall(C_ClickBindings.SetProfileByInfo, profile)
	-- read it back: the game may refuse an addon's change without saying so
	local okNow, now = pcall(C_ClickBindings.GetProfileInfo)
	local saved = okNow and type(now) == "table"
	if saved then
		local want = {}
		for _, binding in ipairs(profile) do
			if binding.type == spell then want[binding.actionID] = true end
		end
		for _, binding in ipairs(now) do
			if binding.type == spell and not want[binding.actionID] then saved = false end
		end
	end
	if saved then
		print("|cffffd100DanTools|r click cast: " .. table.concat(changed, ", "))
	elseif not warned then
		warned = true
		print("|cffffd100DanTools|r click cast: blocked")
	end
end

local function refresh()
	if queued then return end
	queued = true
	C_Timer.After(1, update) -- once the spellbook has settled
end

-- The spellbook's button. The spellbook only exists once it has first been opened.
local button
local function placeButton()
	local book = PlayerSpellsFrame and PlayerSpellsFrame.SpellBookFrame
	if not book or not tool.db then return end
	if not button then
		button = CreateFrame("Button", nil, book, "UIPanelButtonTemplate")
		button:SetSize(84, 20)
		button:SetText("Click Cast")
		button:SetFrameStrata("HIGH")
		-- on the title bar, left of the window's size and close buttons: the row below is full of tabs
		local corner = PlayerSpellsFrame.MaximizeMinimizeButton or PlayerSpellsFrame.CloseButton
		if corner then
			button:SetPoint("RIGHT", corner, "LEFT", -4, 0)
		else
			button:SetPoint("TOPRIGHT", PlayerSpellsFrame, "TOPRIGHT", -64, -2)
		end
		button:SetScript("OnClick", function()
			if not InCombatLockdown() and ToggleClickBindingFrame then ToggleClickBindingFrame() end
		end)
	end
	button:SetShown(tool.db.enabled and tool.db.button)
end

-- "Always highest rank" again, as a checkbox in the game's click casting window (which only exists
-- once it has first been opened). Closing that window is when a waiting swap can go ahead.
local rankBox
local function placeRankBox()
	if not ClickBindingFrame or not tool.db then return end
	if not rankBox then
		rankBox = CreateFrame("CheckButton", nil, ClickBindingFrame, "UICheckButtonTemplate")
		rankBox:SetSize(26, 26)
		local label = rankBox:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
		label:SetPoint("LEFT", rankBox, "RIGHT", 0, 0)
		label:SetText("Always highest rank")
		rankBox:SetScript("OnClick", function(self)
			tool.db.ranks = self:GetChecked() and true or false
		end)
		rankBox:SetScript("OnShow", function(self) self:SetChecked(tool.db.ranks and true or false) end)
		ClickBindingFrame:HookScript("OnHide", refresh)
		-- At the top, with the game's own "Mouseover Cast" checkbox: under it, or beside the key
		-- dropdown that takes that spot while Mouseover Cast is on.
		local function place()
			local frame = ClickBindingFrame
			local above, dropdown = frame.EnableMouseoverCastCheckbox, frame.MouseoverCastKeyDropdown
			rankBox:ClearAllPoints()
			if dropdown and dropdown:IsShown() then
				rankBox:SetPoint("LEFT", dropdown, "RIGHT", 14, 0)
			elseif above then
				rankBox:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, 0)
			else
				rankBox:SetPoint("TOPLEFT", 60, -56)
			end
		end
		if ClickBindingFrame.UpdateMouseoverCastUI then
			hooksecurefunc(ClickBindingFrame, "UpdateMouseoverCastUI", place)
		end
		place()
	end
	rankBox:SetShown(tool.db.enabled)
	rankBox:SetChecked(tool.db.ranks and true or false)
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, addon)
	if event == "ADDON_LOADED" then
		if addon == "Blizzard_PlayerSpells" then placeButton() end
		if addon == "Blizzard_ClickBindingUI" then placeRankBox() end
		return
	end
	if tool.db and tool.db.enabled then refresh() end
end)
events:RegisterEvent("ADDON_LOADED")
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE",
	"PLAYER_REGEN_ENABLED" }) do
	pcall(events.RegisterEvent, events, event) -- not every version of the game has every one
end

function tool:OnOption()
	placeButton()
	placeRankBox()
	refresh()
end

function tool:OnEnable()
	placeButton()
	placeRankBox()
	refresh()
end

function tool:OnDisable()
	placeButton()
	placeRankBox()
end
