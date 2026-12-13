-- Mouseover Cast: Forever's "Mouseover Cast" setting sends an action bar spell at whoever is under your
-- cursor: a heal at a friend there, an attack at an enemy there. This chooses which of the two it
-- does. A spell that doesn't follow the cursor goes to your target, as it would with the setting off.
--
-- The game's own action buttons are never changed: since 1.60.1 the game throws errors inside dungeons
-- when an addon has changed one. Instead there are hidden buttons of this tool's own that press an
-- action slot without following the cursor, and the key of every slot that shouldn't follow it is
-- pointed at one of those. Every other key presses the game's button as always.
-- Addons can't move keys during combat, so the answer for each of the 180 action slots is worked out
-- beforehand and handed to a secure frame. When the main bar changes page mid-fight (a druid form, a
-- stance, stealth), that frame moves the bar's 12 keys to suit the new page.
-- Something dragged onto a bar mid-fight is only picked up once the fight is over.
-- A click with the mouse on a game button isn't changed.
-- A spell that works on friends and enemies alike (a dispel, say) follows the cursor to both if
-- either box is ticked: a button can't be told who is under the cursor.

local _, DanTools = ...
local plain = DanTools.plain

local PER_BAR, SLOTS = 12, 180
-- changes whenever the main bar's page might have: a bar picked, or a form, stance or stealth
local PAGE_CHANGES = "[bar:2] 2; [bar:3] 3; [bar:4] 4; [bar:5] 5; [bar:6] 6; [bonusbar:1] 7; [bonusbar:2] 8; "
	.. "[bonusbar:3] 9; [bonusbar:4] 10; [bonusbar:5] 11; [bonusbar:6] 12; 1"

-- "Hover bar": while a friend is under the cursor, the main bar's keys press this bar's buttons
-- instead, so one set of keys attacks your target and heals whoever you point at.
-- The bars go by their Edit Mode numbers. Picking one lights its buttons up green for a few seconds.
local HOVER_CHOICES = { "Off", "Bar 2", "Bar 3", "Bar 4", "Bar 5", "Bar 6", "Bar 7", "Bar 8" }
local HOVER_BARS = { ["Bar 2"] = "MultiBarBottomLeftButton", ["Bar 3"] = "MultiBarBottomRightButton",
	["Bar 4"] = "MultiBarRightButton", ["Bar 5"] = "MultiBarLeftButton", ["Bar 6"] = "MultiBar5Button",
	["Bar 7"] = "MultiBar6Button", ["Bar 8"] = "MultiBar7Button",
	-- the names 2.6.0 saved
	["Bottom Left"] = "MultiBarBottomLeftButton", ["Bottom Right"] = "MultiBarBottomRightButton",
	["Right"] = "MultiBarRightButton", ["Left"] = "MultiBarLeftButton" }
local FLASH_FOR = 4
-- the action page each of those bars shows
local HOVER_PAGES = { MultiBarBottomLeftButton = 6, MultiBarBottomRightButton = 5, MultiBarRightButton = 3,
	MultiBarLeftButton = 4, MultiBar5Button = 13, MultiBar6Button = 14, MultiBar7Button = 15 }
-- and the name its keys go by in the game's key bindings
local BAR_KEYS = { MultiBarBottomLeftButton = "MULTIACTIONBAR1BUTTON", MultiBarBottomRightButton = "MULTIACTIONBAR2BUTTON",
	MultiBarRightButton = "MULTIACTIONBAR3BUTTON", MultiBarLeftButton = "MULTIACTIONBAR4BUTTON",
	MultiBar5Button = "MULTIACTIONBAR5BUTTON", MultiBar6Button = "MULTIACTIONBAR6BUTTON",
	MultiBar7Button = "MULTIACTIONBAR7BUTTON" }
local OWN_MAIN, OWN_SLOT = "DanToolsMouseoverMain", "DanToolsMouseoverSlot" -- this tool's hidden buttons

local tool = DanTools:AddTool({
	key = "mouseover",
	name = "Mouseover Cast",
	desc = "Choose which spells follow the cursor",
	startOff = true, -- it changes where your spells go, so it's yours to switch on
	options = {
		{ type = "header", label = "At cursor" },
		{ key = "heal", label = "Heals", default = true },
		{ key = "harm", label = "Attacks", default = false },
		{ type = "header", label = "On friend" },
		{ key = "hoverBar", label = "Use bar", type = "choice", choices = HOVER_CHOICES, default = "Off" },
		{ key = "hoverFrames", label = "Frames only", default = true, needs = "hoverBar" },
	},
})

local pager = CreateFrame("Frame", "DanToolsMouseoverPager", UIParent, "SecureHandlerStateTemplate")
-- Run by the game, fights included, when the main bar's page might have changed. Works the page out
-- the way the game's own bar does, then moves the keys.
pager:SetAttribute("_onstate-page", [[
	local page
	if HasVehicleActionBar() then
		page = GetVehicleBarIndex()
	elseif HasOverrideActionBar() then
		page = GetOverrideBarIndex()
	elseif HasTempShapeshiftActionBar() then
		page = GetTempShapeshiftBarIndex()
	elseif HasBonusActionBar() and GetActionBarPage() == 1 then
		page = GetBonusBarIndex()
	else
		page = GetActionBarPage()
	end
	if not page then return end
	self:SetAttribute("page", page)
	self:RunAttribute("bind")
]])
-- Points the main bar's key at this tool's own button for each slot of the page that doesn't follow
-- the cursor. While the hover bar has the keys, they are left to it.
pager:SetAttribute("bind", [[
	self:ClearBindings()
	local page = self:GetAttribute("page")
	if not page or self:GetAttribute("hovering") then return end
	for i = 1, 12 do
		local slot = i + (page - 1) * 12
		local own = self:GetFrameRef("m" .. i)
		if own and self:GetAttribute("ok" .. slot) == false then
			own:SetAttribute("action", slot)
			local first, second = GetBindingKey("ACTIONBUTTON" .. i)
			if first then self:SetBindingClick(true, first, "DanToolsMouseoverMain" .. i, "LeftButton") end
			if second then self:SetBindingClick(true, second, "DanToolsMouseoverMain" .. i, "LeftButton") end
		end
	end
]])

-- Run by the game when a friend comes under the cursor or leaves it (it looks about five times a
-- second): moves the main bar's keys onto the hover bar's buttons, or hands them back.
local hover = CreateFrame("Frame", "DanToolsMouseoverHover", UIParent, "SecureHandlerStateTemplate")
hover:SetAttribute("_onstate-hover", [[
	self:SetAttribute("friend", newstate == "friend")
	self:RunAttribute("apply")
]])
-- "Frames only": the unit frames tell this frame when the cursor comes onto one and leaves it, and
-- a friend out in the world doesn't count.
hover:SetAttribute("apply", [[
	self:ClearBindings()
	local prefix, page, pager = self:GetAttribute("bar"), self:GetAttribute("page"), self:GetFrameRef("pager")
	local on = self:GetAttribute("friend") and prefix and page
	if on and self:GetAttribute("frames") and not self:GetAttribute("onframe") then on = nil end
	pager:SetAttribute("hovering", on and true or nil)
	pager:RunAttribute("bind")
	if not on then return end
	for i = 1, 12 do -- the main bar's keys press the hover bar's buttons, or this tool's own for a slot that doesn't follow the cursor
		local slot = i + (page - 1) * 12
		local name = prefix .. i
		if pager:GetAttribute("ok" .. slot) == false then name = "DanToolsMouseoverSlot" .. slot end
		local first, second = GetBindingKey("ACTIONBUTTON" .. i)
		if first then self:SetBindingClick(true, first, name, "LeftButton") end
		if second then self:SetBindingClick(true, second, name, "LeftButton") end
	end
]])
hover:SetFrameRef("pager", pager)
local hoverSent -- the bar the secure frame was last given
local others = CreateFrame("Frame", "DanToolsMouseoverKeys", UIParent) -- holds the other bars' moved keys

-- Every unit frame (the game's, Grid's, any addon's) is taught to tell the hover frame about the
-- cursor. Frames made during a fight are picked up after it.
local wrapped, scanQueued = {}, false
local ENTER = [[ control:SetAttribute("onframe", self:GetName()); control:RunAttribute("apply") ]]
local LEAVE = [[
	if control:GetAttribute("onframe") == self:GetName() then
		control:SetAttribute("onframe", nil)
		control:RunAttribute("apply")
	end
]]

local function isUnitFrame(frame)
	if frame:IsForbidden() or not frame:IsProtected() or not frame:IsObjectType("Button") then return false end
	local name = frame:GetName()
	if not name or name:find("^NamePlate") then return false end
	return frame:GetAttribute("unit") ~= nil
end

local function scanFrames()
	scanQueued = false
	if InCombatLockdown() or not tool.db.enabled or not tool.db.hoverFrames or not HOVER_BARS[tool.db.hoverBar] then return end
	local frame = EnumerateFrames()
	while frame do
		if not wrapped[frame] then
			local ok, yes = pcall(isUnitFrame, frame)
			if ok and yes then
				wrapped[frame] = true
				SecureHandlerWrapScript(frame, "OnEnter", hover, ENTER)
				SecureHandlerWrapScript(frame, "OnLeave", hover, LEAVE)
			end
		end
		frame = EnumerateFrames(frame)
	end
end

local function queueScan()
	if scanQueued then return end
	scanQueued = true
	C_Timer.After(1, scanFrames)
end

local sent = {}    -- slot -> the answer the secure frame was last given
local ready, queued

local function call(fn, ...)
	if not fn then return nil end
	local ok, result = pcall(fn, ...)
	if ok then return plain(result) end
end

-- Whether what's in an action slot goes on friends, and whether on enemies: what the game itself
-- asks before it sends a press at the cursor.
local function slotKind(slot)
	local bar = C_ActionBar or {}
	local help, harm = call(bar.IsHelpfulAction, slot, false), call(bar.IsHarmfulAction, slot, false)
	if help or harm then return help, harm end
	-- no answer for a macro: go by the spell it would cast now
	local ok, kind, id, sub = pcall(GetActionInfo, slot)
	if not ok or plain(kind) ~= "macro" then return end
	id, sub = plain(id), plain(sub)
	local spell = id and (sub == "spell" and id or call(GetMacroSpell, id))
	if spell and C_Spell then return call(C_Spell.IsSpellHelpful, spell), call(C_Spell.IsSpellHarmful, spell) end
end

-- Whether what's in this action slot may follow the cursor.
local function allowed(slot)
	local db = tool.db
	if not db.enabled then return true end
	local help, harm = slotKind(slot)
	if help and not harm then return db.heal end
	if harm and not help then return db.harm end
	return db.heal or db.harm -- both kinds, or neither (nothing that takes a target)
end

-- The action slot a button shows now, its bar's page counted in.
local function slotOf(button)
	local slot = plain(button.action)
	if type(slot) == "number" and slot > 0 then return slot end
end

-- Brings the secure frame's answers, and the moved keys, in line with what's on the bars now.
local function apply()
	queued = false
	if not ready or InCombatLockdown() then return end -- the end of the fight comes back to it
	for slot = 1, SLOTS do
		local ok = allowed(slot)
		if sent[slot] ~= ok then
			sent[slot] = ok
			pager:SetAttribute("ok" .. slot, ok)
		end
	end
	local bar = tool.db.enabled and HOVER_BARS[tool.db.hoverBar] or nil
	local hoverNow = tostring(bar) .. tostring(tool.db.hoverFrames)
	if hoverNow ~= hoverSent then
		hoverSent = hoverNow
		hover:SetAttribute("bar", bar)
		hover:SetAttribute("page", bar and HOVER_PAGES[bar])
		hover:SetAttribute("frames", tool.db.hoverFrames)
	end
	-- the other bars never change page, so their keys are moved here
	ClearOverrideBindings(others)
	for prefix, page in pairs(HOVER_PAGES) do
		for i = 1, PER_BAR do
			local slot = i + (page - 1) * PER_BAR
			local button = _G[prefix .. i]
			if sent[slot] == false and button and button:IsVisible() then -- a hidden bar's keys do nothing, and stay that way
				local first, second = GetBindingKey(BAR_KEYS[prefix] .. i)
				if first then SetOverrideBindingClick(others, true, first, OWN_SLOT .. slot, "LeftButton") end
				if second then SetOverrideBindingClick(others, true, second, OWN_SLOT .. slot, "LeftButton") end
			end
		end
	end
	-- the main bar's keys, and the hover bar's if a friend is under the cursor right now
	pager:Execute([[ self:RunAttribute("bind") ]])
	hover:Execute([[ self:RunAttribute("apply") ]])
end

local function refresh()
	if queued then return end
	queued = true
	C_Timer.After(0.1, apply) -- once the game has finished updating its bars
end

local function ownButton(name, slot)
	local button = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
	button:RegisterForClicks("AnyUp", "AnyDown") -- the game's setting picks which of the two casts
	button:SetAttribute("type", "action")
	button:SetAttribute("checkselfcast", true)
	button:SetAttribute("checkfocuscast", true)
	if slot then button:SetAttribute("action", slot) end
	return button
end

-- Makes the hidden buttons and starts following the main bar's page. Waits out a fight.
local function setup()
	if ready or InCombatLockdown() then return end
	for i = 1, PER_BAR do
		pager:SetFrameRef("m" .. i, ownButton(OWN_MAIN .. i))
	end
	for _, page in pairs(HOVER_PAGES) do
		for i = 1, PER_BAR do
			local slot = i + (page - 1) * PER_BAR
			ownButton(OWN_SLOT .. slot, slot)
		end
	end
	ready = true
	apply() -- the answers first, so the secure frame finds them there on its first run
	RegisterStateDriver(pager, "page", PAGE_CHANGES)
	RegisterStateDriver(hover, "hover", "[@mouseover,help] friend; none")
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function()
	if not tool.db then return end
	if tool.db.enabled then setup() end
	refresh()
	queueScan()
end)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE", "ACTIONBAR_SLOT_CHANGED",
	"ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "UPDATE_SHAPESHIFT_FORM", "UPDATE_VEHICLE_ACTIONBAR",
	"UPDATE_OVERRIDE_ACTIONBAR", "SPELLS_CHANGED", "UPDATE_MACROS", "UPDATE_BINDINGS" }) do
	pcall(events.RegisterEvent, events, event) -- not every version of the game has every one
end

-- "/dantools mouseover": whether the game's own setting is on, and how many action slots don't follow
-- the cursor right now.
function DanTools:PrintMouseover()
	local getCVar = C_CVar and C_CVar.GetCVar or GetCVar
	local off = 0
	for slot = 1, SLOTS do
		if sent[slot] == false then off = off + 1 end
	end
	print(("|cffffd100DanTools|r mouseover: %s, game setting %s, %d slots off"):format(
		tool.db.enabled and "on" or "off", tostring(call(getCVar, "enableMouseoverCast")), off))
end

-- Lights up the buttons of the hover bar just picked, so you can see which bar that is.
local flash = CreateFrame("Frame", nil, UIParent)
flash:SetFrameStrata("TOOLTIP")
flash:Hide()
flash.marks = {}
flash:SetScript("OnUpdate", function(self, dt)
	self.left = self.left - dt
	if self.left <= 0 then self:Hide() end
end)

local function showBar(prefix)
	flash:Hide()
	if not prefix then return end
	for i = 1, PER_BAR do
		local mark = flash.marks[i] or flash:CreateTexture(nil, "OVERLAY")
		flash.marks[i] = mark
		local button = _G[prefix .. i]
		mark:SetShown(button ~= nil)
		if button then
			mark:SetColorTexture(0.2, 1, 0.2, 0.55)
			mark:ClearAllPoints()
			mark:SetAllPoints(button)
		end
	end
	flash.left = FLASH_FOR
	flash:Show()
end

function tool:OnOption(key, value)
	if key == "hoverBar" then showBar(HOVER_BARS[value]) end
	refresh()
	queueScan()
end

function tool:OnEnable()
	setup()
	refresh()
	queueScan()
end

function tool:OnDisable()
	refresh() -- with the tool off every slot may follow the cursor, which puts the buttons back
end

function tool:OnPreview(key, value) -- the mouse is over a choice in the settings window
	if key == "hoverBar" then showBar(HOVER_BARS[value]) end
end

---------------------------------------------------------------------------------------------------
-- The picture on the settings page: the main bar's keys across the top, and under each what it casts,
-- normally and (with a bar picked) with a friend under the cursor. A small cursor on an icon means
-- that one goes to whoever you point at.

local ICON, GAP, LABEL_W = 26, 2, 76
local CURSOR = [[Interface\CURSOR\Point]]

local function keyText(i)
	local key = GetBindingKey("ACTIONBUTTON" .. i)
	if not key then return "" end
	key = key:gsub("SHIFT%-", "s"):gsub("CTRL%-", "c"):gsub("ALT%-", "a"):gsub("MOUSEWHEEL", "W"):gsub("BUTTON", "M")
		:gsub("NUMPAD", "N")
	return key:sub(1, 4)
end

function tool:BuildPreview(parent)
	local frame = CreateFrame("Frame", nil, parent)
	local step = ICON + GAP
	frame:SetSize(LABEL_W + PER_BAR * step, 18 + 2 * step + 4)
	local keys, rows = {}, {}
	for i = 1, PER_BAR do
		local key = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
		key:SetPoint("TOP", frame, "TOPLEFT", LABEL_W + (i - 1) * step + ICON / 2, -4)
		keys[i] = key
	end
	for r, name in ipairs({ "Normal", "On friend" }) do
		local row = CreateFrame("Frame", nil, frame)
		row:SetAllPoints()
		row.cells = {}
		local top = -18 - (r - 1) * step
		local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		label:SetPoint("LEFT", frame, "TOPLEFT", 4, top - ICON / 2)
		label:SetText(name)
		for i = 1, PER_BAR do
			local icon = row:CreateTexture(nil, "ARTWORK")
			icon:SetSize(ICON, ICON)
			icon:SetPoint("TOPLEFT", LABEL_W + (i - 1) * step, top)
			local mark = row:CreateTexture(nil, "OVERLAY")
			mark:SetSize(16, 16)
			mark:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 5, -5)
			mark:SetTexture(CURSOR)
			row.cells[i] = { icon = icon, mark = mark }
		end
		rows[r] = row
	end

	-- friend: this row is what the keys do with a friend under the cursor, so only heals follow it
	local function fill(row, slotAt, friend)
		for i, cell in ipairs(row.cells) do
			local slot = slotAt(i)
			local texture = slot and call(GetActionTexture, slot)
			local follows = false
			if texture then
				cell.icon:SetTexture(texture)
				cell.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
				local help, harm = slotKind(slot)
				follows = (help or (harm and not friend)) and allowed(slot) and true or false
			else
				cell.icon:SetColorTexture(0, 0, 0, 0.4)
			end
			cell.mark:SetShown(follows)
		end
	end
	local function redraw()
		local bar = tool.db.enabled and HOVER_BARS[tool.db.hoverBar]
		local page = bar and HOVER_PAGES[bar]
		for i = 1, PER_BAR do keys[i]:SetText(keyText(i)) end
		fill(rows[1], function(i)
			local button = _G["ActionButton" .. i]
			return button and slotOf(button)
		end)
		rows[2]:SetShown(page ~= nil)
		if page then fill(rows[2], function(i) return (page - 1) * PER_BAR + i end, true) end
	end
	local wait = 0
	frame:SetScript("OnUpdate", function(_, dt) -- the bars can change while the window is open
		wait = wait + dt
		if wait < 0.5 then return end
		wait = 0
		redraw()
	end)
	return frame, frame:GetHeight(), redraw
end
