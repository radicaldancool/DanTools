-- Bar Copy: takes a copy of your action bars when you ask, and puts it back when you ask: copy in
-- one spec, switch, paste in the other, and both have the same bars. Form bars are bars like any
-- other (a druid's cat bar is slots 73 to 84), so they come along, or go alone if that is all you pick.
--
-- "/bars copy" and "/bars paste", or the two buttons on the settings page.

local _, DanTools = ...
local plain = DanTools.plain

local WHICH = { "All", "Forms", "Cat", "Bear" }
-- the slots each choice covers: forms have a bar apiece from 73 up (cat, cat prowling, bear, moonkin)
local RANGE = { All = { 1, 120 }, Forms = { 73, 120 }, Cat = { 73, 96 }, Bear = { 97, 108 } }

local tool = DanTools:AddTool({
	key = "barcopy",
	name = "Bar Copy",
	desc = "Copy action bars between specs",
	options = {
		{ key = "which", label = "Paste", type = "choice", choices = WHICH, default = "All" },
	},
})

local function say(text) print("|cffffd100DanTools|r Bars: " .. text) end

-- What sits in a slot, in a form that can be put back: { kind, id, name }.
local function read(slot)
	local kind, id, sub = GetActionInfo(slot)
	kind, id = plain(kind), plain(id)
	if not kind then return end
	if kind == "macro" then
		-- by name: a macro's number moves when macros are added or removed
		local name = plain(GetActionText(slot))
		if type(name) ~= "string" and type(id) == "number" and GetMacroInfo then name = GetMacroInfo(id) end
		if type(name) ~= "string" then return end
		return { "macro", 0, name }
	end
	if type(id) ~= "number" and type(id) ~= "string" then return end
	return { kind, id, plain(sub) }
end

local function same(a, b)
	if not a or not b then return a == b end
	if a[1] ~= b[1] then return false end
	if a[1] == "macro" then return a[3] == b[3] end
	return a[2] == b[2]
end

-- Puts a saved thing on the cursor; true if the cursor then holds something.
local function pickup(entry)
	local kind, id, name = entry[1], entry[2], entry[3]
	ClearCursor()
	if kind == "spell" then
		if C_Spell and C_Spell.PickupSpell then pcall(C_Spell.PickupSpell, id) elseif PickupSpell then pcall(PickupSpell, id) end
	elseif kind == "item" then
		if C_Item and C_Item.PickupItem then pcall(C_Item.PickupItem, id) elseif PickupItem then pcall(PickupItem, id) end
	elseif kind == "macro" then
		if GetMacroIndexByName and GetMacroIndexByName(name) > 0 then pcall(PickupMacro, name) end
	elseif kind == "companion" or kind == "summonmount" then
		if C_MountJournal and C_MountJournal.Pickup and kind == "summonmount" then
			for i = 1, C_MountJournal.GetNumDisplayedMounts() do
				if select(12, C_MountJournal.GetDisplayedMountInfo(i)) == id then pcall(C_MountJournal.Pickup, i) break end
			end
		elseif PickupCompanion and name then
			pcall(PickupCompanion, name, id)
		end
	elseif kind == "equipmentset" then
		if C_EquipmentSet and C_EquipmentSet.PickupEquipmentSet then
			local set = C_EquipmentSet.GetEquipmentSetID(id)
			if set then pcall(C_EquipmentSet.PickupEquipmentSet, set) end
		end
	elseif kind == "petaction" then
		if PickupPetSpell then pcall(PickupPetSpell, id) end
	end
	return GetCursorInfo() ~= nil
end

local function copy()
	local saved, count = {}, 0
	for slot = 1, 120 do
		local entry = read(slot)
		if entry then
			saved[slot] = entry
			count = count + 1
		end
	end
	tool.db.saved = saved
	say("copied " .. count)
end

local function paste()
	local saved = tool.db.saved
	if not saved then return say("nothing copied") end
	if InCombatLockdown() then return say("not in combat") end
	local range = RANGE[tool.db.which] or RANGE.All
	local placed, missing = 0, {}
	for slot = range[1], range[2] do
		local want, have = saved[slot], read(slot)
		if not same(want, have) then
			if not want then
				PickupAction(slot)
				ClearCursor()
				placed = placed + 1
			elseif pickup(want) then
				PlaceAction(slot)
				ClearCursor()
				placed = placed + 1
			else
				ClearCursor()
				local label = want[1] == "macro" and want[3]
					or want[1] == "spell" and (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(want[2]) or GetSpellInfo and GetSpellInfo(want[2]))
					or want[1] == "item" and C_Item.GetItemInfo(want[2])
					or (want[1] .. " " .. tostring(want[2]))
				missing[#missing + 1] = tostring(label or want[2])
			end
		end
	end
	say("pasted " .. placed .. (#missing > 0 and ", missing " .. #missing or ""))
	-- what couldn't be placed: a spell this spec doesn't have, a macro since deleted, an item used up
	for i = 1, math.min(#missing, 8) do print("  " .. missing[i]) end
end

tool.buttons = {
	{ text = "Copy bars", onClick = function() copy() end },
	{ text = "Paste bars", onClick = function() paste() end },
}

SLASH_DANTOOLSBARS1 = "/bars"
SlashCmdList.DANTOOLSBARS = function(text)
	if not tool.db or not tool.db.enabled then return end
	text = (text or ""):lower():match("^%s*(%S*)")
	if text == "copy" then copy() elseif text == "paste" then paste() else say("copy, paste") end
end
