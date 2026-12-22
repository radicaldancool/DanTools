-- Buffs and Debuffs: each in one bar of your own shaping, in place of the game's.
--
-- The game draws the icons itself, in an "aura container": addons say how to lay the icons out, and
-- the game fills them, in a fight as well, when it tells addons nothing of the auras on you. It
-- won't leave a spell out for auras on you, so there is no hiding one by name.

local _, DanTools = ...
local plain = DanTools.plain

-- What can be set: { key, label, low, high, step, start }.
local SHAPE = {
	{ "cols", "Columns", 1, 20, 1, 8 },
	{ "rows", "Rows", 1, 6, 1, 2 },
	{ "gap", "Spacing", 0, 20, 1, 4 },
	{ "size", "Icon size", 12, 120, 2, 48 },
	{ "text", "Timer text", 0, 40, 1, 16 },
	{ "count", "Stack text", 0, 40, 1, 14 },
}

-- The target frame's own auras sit in one frame of the game's, buffs and debuffs together. Each
-- target bar says here whether it wants its kind hidden. If that frame can switch a kind off by
-- itself, it does; if not, the whole of it goes as soon as either bar asks.
local TARGET_HIDE = {}
local GROUP_KEYS = {
	HARMFUL = { "Debuffs", "debuffs", "Debuff", "debuff", "HARMFUL", "Harmful", "harmful" },
	HELPFUL = { "Buffs", "buffs", "Buff", "buff", "HELPFUL", "Helpful", "helpful" },
}

local function hideTargetAuras()
	local target = _G.TargetFrame
	local content = target and target.TargetFrameContent and target.TargetFrameContent.TargetFrameContentContextual
	local auras = content and content.Auras
	if not auras then return end
	local found = {}
	if auras.HasAuraGroup and auras.SetAuraGroupEnabled then
		for kind, keys in pairs(GROUP_KEYS) do
			for _, key in ipairs(keys) do
				local ok, has = pcall(auras.HasAuraGroup, auras, key)
				if ok and has == true and pcall(auras.SetAuraGroupEnabled, auras, key, not TARGET_HIDE[kind]) then found[kind] = true end
			end
		end
	end
	local all = not (found.HARMFUL and found.HELPFUL) and (TARGET_HIDE.HARMFUL or TARGET_HIDE.HELPFUL) or false
	pcall(auras.SetAlpha, auras, all and 0 or 1)
	if not InCombatLockdown() then pcall(auras.SetShown, auras, not all) end
end

local function make(spec)

local options = {
	{ key = "lock", label = "Lock", default = false },
	{ key = "hideGame", label = "Hide game's", default = true },
	{ key = "swipe", label = "Swipe", default = true },
	{ key = "tips", label = "Tooltips", default = true },
}
if spec.border then table.insert(options, 4, { key = "border", label = "Type border", default = true }) end
if spec.mine then options[#options + 1] = { key = "mine", label = "Mine only", default = false } end

local tool = DanTools:AddTool({
	key = spec.key,
	name = spec.name,
	desc = spec.desc,
	startOff = true, -- it takes the place of the game's own, so it's yours to switch on
	options = options,
})

local HAS = type(C_Secrets) == "table" and AnchorUtil and AnchorUtil.FlowLayoutAxis
local function secret() return C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() or false end

local POS = spec.pos
local holder, handle, container
local made = setmetatable({}, { __mode = "k" }) -- button = its parts
local apply -- below

-- The time left is the game's to write, by rules given to it: seconds, then "3m", then "2h".
local timeRules
if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter then
	local ok, rules = pcall(function()
		local f = C_StringUtil.CreateNumericRuleFormatter()
		f:SetBreakpoints({
			{ threshold = 0, format = "%.0f", step = 1 },
			{ threshold = 60, format = "%.0fm", step = 1, components = { { div = 60 } } },
			{ threshold = 3600, format = "%.0fh", step = 1, components = { { div = 3600 } } },
		})
		return f
	end)
	timeRules = ok and rules or nil
end

---------------------------------------------------------------------------------------------------
-- An icon

local function dress(button)
	local db = tool.db
	local size = db.size
	local parts = made[button]
	if not parts then
		parts = {}
		parts.icon = button:CreateTexture(nil, "ARTWORK")
		parts.icon:SetAllPoints(button)
		parts.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		button:SetIcon(parts.icon)
		parts.over = CreateFrame("Frame", nil, button)
		parts.over:SetAllPoints()
		parts.edge = parts.over:CreateTexture(nil, "OVERLAY")
		parts.edge:SetTexture([[Interface\Buttons\UI-Debuff-Overlays]])
		parts.edge:SetTexCoord(0.296875, 0.5703125, 0, 0.515625)
		parts.edge:SetPoint("TOPLEFT", -1, 1)
		parts.edge:SetPoint("BOTTOMRIGHT", 1, -1)
		parts.cool = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
		parts.cool:SetAllPoints(button)
		parts.cool:SetReverse(true)
		parts.cool:SetDrawEdge(false)
		parts.cool:SetDrawBling(false)
		button:SetDurationCooldown(parts.cool)
		parts.count = parts.over:CreateFontString(nil, "OVERLAY")
		parts.count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
		parts.time = parts.over:CreateFontString(nil, "OVERLAY")
		parts.time:SetPoint("CENTER", button, "CENTER", 0, 0)
		made[button] = parts
	end
	button:SetSize(size, size)
	parts.over:SetFrameLevel(button:GetFrameLevel() + 3)
	parts.cool:SetFrameLevel(button:GetFrameLevel() + 1)
	parts.cool:SetDrawSwipe(db.swipe and true or false)

	button:ClearDispelTypeTextures()
	parts.edge:SetShown(db.border and true or false)
	if db.border then button:AddDispelTypeTexture(parts.edge, { showWhenHarmful = true, showWhenHelpful = false }) end

	local font = DanTools:FontPath(nil) or STANDARD_TEXT_FONT
	button:ClearDurationText()
	parts.time:SetShown(db.text > 0 and timeRules ~= nil)
	parts.cool:SetHideCountdownNumbers(timeRules ~= nil or db.text == 0)
	if db.text > 0 and timeRules then
		parts.time:SetFont(font, db.text, "OUTLINE")
		parts.time:SetTextColor(1, 0.82, 0)
		button:SetDurationText(parts.time, { textFormatter = timeRules })
	end
	button:ClearApplicationCount()
	parts.count:SetShown(db.count > 0)
	if db.count > 0 then
		parts.count:SetFont(font, db.count, "OUTLINE")
		parts.count:SetTextColor(1, 1, 1)
		button:SetApplicationCount(parts.count, {})
	end
	button:EnableMouse(db.tips and true or false)
	if db.tips and button.SetTooltipAnchorPoint then button:SetTooltipAnchorPoint("ANCHOR_BOTTOMLEFT") end
end

---------------------------------------------------------------------------------------------------
-- The bar: a holder you drag, and the game's container inside it

local function place()
	local p = tool.db.mainPos or POS
	holder:ClearAllPoints()
	holder:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

local function build()
	holder = CreateFrame("Frame", "DanToolsAuras_" .. spec.key, UIParent)
	holder:SetClampedToScreen(true)
	holder:SetMovable(true)
	-- the handle: lies over the bar while displays are unlocked and the settings are open
	handle = CreateFrame("Frame", nil, holder)
	handle:SetAllPoints()
	handle:SetFrameStrata("DIALOG")
	handle:EnableMouse(true)
	handle:RegisterForDrag("LeftButton")
	handle.fill = handle:CreateTexture(nil, "BACKGROUND")
	handle.fill:SetAllPoints()
	handle.fill:SetColorTexture(0.1, 0.5, 0.9, 0.15)
	handle.squares = {} -- one where each icon will sit
	handle.text = handle:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	handle.text:SetPoint("BOTTOMLEFT", handle, "TOPLEFT", 0, 2)
	handle.text:SetText(spec.name)
	handle:SetScript("OnDragStart", function() holder:StartMoving() end)
	handle:SetScript("OnDragStop", function()
		holder:StopMovingOrSizing()
		local x, top = holder:GetLeft(), holder:GetTop()
		if x and top then tool.db.mainPos = { "TOPLEFT", "BOTTOMLEFT", x, top } end
		place()
	end)
	handle:Hide()
	container = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate")
end

local function layout()
	local db = tool.db
	local cols, rows, gap, size = db.cols, db.rows, db.gap, db.size
	local width, height = cols * size + (cols - 1) * gap, rows * size + (rows - 1) * gap
	holder:SetSize(width, height)
	place()
	-- which way it fills, as the game's own debuff frame has it
	local vertical = db.orient == "Vertical"
	local left, up = db.growX == "Left", db.growY == "Up"
	local corner = (up and "BOTTOM" or "TOP") .. (left and "RIGHT" or "LEFT")
	local sx, sy = left and -1 or 1, up and 1 or -1
	local perLine = vertical and rows or cols
	local squares = handle.squares
	for i = 1, math.max(cols * rows, #squares) do
		local square = squares[i] or handle:CreateTexture(nil, "ARTWORK")
		squares[i] = square
		square:SetShown(i <= cols * rows)
		if i <= cols * rows then
			square:SetSize(size, size)
			square:ClearAllPoints()
			local along, line = (i - 1) % perLine, math.floor((i - 1) / perLine)
			local cx, cy = vertical and line or along, vertical and along or line
			square:SetPoint(corner, sx * cx * (size + gap), sy * cy * (size + gap))
			square:SetColorTexture(0.1, 0.5, 0.9, i == 1 and 0.95 or 0.55) -- the first slot stands out
		end
	end

	local c = container
	c:SetEnabled(false)
	c:Hide()
	if not db.enabled then return end
	c:ClearAllPoints()
	c:SetPoint(corner, holder, corner, 0, 0)
	c:SetSize(width, height)
	c:SetUnit(spec.unit or "player")
	local filter = spec.filter .. (spec.mine and db.mine and "|PLAYER" or "")
	local Flow = AnchorUtil.FlowDirection
	c:SetFlowLayoutAxis(vertical and AnchorUtil.FlowLayoutAxis.Vertical or AnchorUtil.FlowLayoutAxis.Horizontal)
	c:SetFlowLayoutAnchorPoint(corner)
	c:SetFlowLayoutGrowthDirection(left and Flow.Left or Flow.Right, up and Flow.Up or Flow.Down)
	c:SetFlowLayoutMaximumLineSize((vertical and height or width) + 0.5)
	local shape = { elementWidth = size, elementHeight = size, elementSpacing = gap, lineSpacing = gap }
	if c:HasAuraGroup("d") then
		c:SetAuraGroupMaxFrameCount("d", cols * rows)
		if c.SetAuraGroupFilterString then pcall(c.SetAuraGroupFilterString, c, "d", filter) end
		c:SetAuraGroupLayout("d", shape)
	else
		c:AddAuraGroup("d", filter, {
			maxFrameCount = cols * rows,
			layout = shape,
			initializeFrame = function(button) dress(button) end,
		})
	end
	if not secret() then
		for button in pairs(made) do dress(button) end
	end
	c:Show()
	c:SetEnabled(true)
end

---------------------------------------------------------------------------------------------------
-- The game's own frame

local hidden = CreateFrame("Frame")
hidden:Hide()
local gameParent

local function hideGame(on)
	if spec.unit == "target" then
		TARGET_HIDE[spec.filter] = on and true or nil
		hideTargetAuras()
		return
	end
	local frame = _G[spec.game]
	if not frame or InCombatLockdown() then return end
	if on and not gameParent then
		gameParent = frame:GetParent() or UIParent
		pcall(frame.SetParent, frame, hidden)
	elseif not on and gameParent then
		pcall(frame.SetParent, frame, gameParent)
		gameParent = nil
	end
end

---------------------------------------------------------------------------------------------------

local waiting

function apply()
	if not HAS then return end
	if InCombatLockdown() then -- the game's frames aren't to be reshaped mid-fight
		waiting = true
		return
	end
	waiting = nil
	local on = tool.db.enabled
	if on and not holder then build() end
	if not holder then return end
	local ok, err = pcall(layout)
	if not ok then geterrorhandler()(err) end
	holder:SetShown(on and true or false)
	hideGame(on and tool.db.hideGame)
end

local frame, since = CreateFrame("Frame"), 0
frame:SetScript("OnUpdate", function(_, dt)
	since = since + dt
	if since < 0.3 then return end
	since = 0
	-- the drag handle: there while the settings window is open and displays aren't locked
	if handle then
		handle:SetShown(tool.db.enabled and DanTools.settingsOpen and not tool.db.lock and not DanTools.account.locked or false)
	end
	if waiting then apply() end
end)
frame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_TARGET_CHANGED" then -- the same unit name, another unit: read its auras afresh
		if container and container.UpdateAllAuras then pcall(container.UpdateAllAuras, container) end
		hideTargetAuras()
	else
		apply()
	end
end)

-- A right-click takes a buff off, out of a fight. The game's icons won't say where they are or
-- what they hold, so the buff is named by the tooltip the icon under the mouse has up, and failing
-- that by the place in the bar the mouse is at.
local function tipAura()
	local tip = GameTooltip
	if not tip or not tip:IsShown() then return end
	local okOwner, owner = pcall(tip.GetOwner, tip)
	if not okOwner or not owner or not made[owner] then return end
	local id, name
	if tip.GetPrimaryTooltipData then
		local ok, data = pcall(tip.GetPrimaryTooltipData, tip)
		if ok and type(data) == "table" then id = plain(data.id) end
	end
	local line = _G.GameTooltipTextLeft1
	if line then
		local ok, text = pcall(line.GetText, line)
		if ok then name = plain(text) end
	end
	return id, name, true
end

local function mouseSlot()
	local db = tool.db
	local x, y = GetCursorPosition()
	local scale = holder:GetEffectiveScale()
	local l, r, t, b = holder:GetLeft(), holder:GetRight(), holder:GetTop(), holder:GetBottom()
	if not (x and y and scale and l and r and t and b) then return end
	x, y = x / scale, y / scale
	local step = db.size + db.gap
	local dx = db.growX == "Left" and r - x or x - l
	local dy = db.growY == "Up" and y - b or t - y
	if dx < 0 or dy < 0 then return end
	local cx, cy = math.floor(dx / step), math.floor(dy / step)
	if cx >= db.cols or cy >= db.rows or dx - cx * step > db.size or dy - cy * step > db.size then return end
	if db.orient == "Vertical" then return cx * db.rows + cy + 1 end
	return cy * db.cols + cx + 1
end

local clicks = CreateFrame("Frame")
clicks:SetScript("OnEvent", function(_, _, mouse)
	if mouse ~= "RightButton" or not holder or not holder:IsShown() then return end
	local note = {} -- what happened, kept for reading if it goes wrong
	if InCombatLockdown() then return end
	local okTip, id, name, onIcon = pcall(tipAura)
	if not okTip then
		note[#note + 1] = "tip failed " .. tostring(id)
		id, name, onIcon = nil, nil, nil
	end
	local okSlot, slot = pcall(mouseSlot)
	if not okSlot then
		note[#note + 1] = "slot failed " .. tostring(slot)
		slot = nil
	end
	note[#note + 1] = "tip " .. tostring(onIcon) .. " id " .. tostring(id) .. " name " .. tostring(name) .. " slot " .. tostring(slot)
	if not onIcon and not slot then return end
	-- the last fifteen clicks on the bar are kept, each one line
	local log = tool.db.cancelLog
	if type(log) ~= "table" then
		log = {}
		tool.db.cancelLog = log
	end
	tool.db.lastCancel = nil
	local names = {}
	local function keep()
		log[#log + 1] = date("%H:%M:%S ") .. table.concat(note, " | ") .. " | on you: " .. table.concat(names, ", ")
		while #log > 15 do table.remove(log, 1) end
	end
	-- the buffs on you, in the game's order
	local byId, byName, count = nil, nil, 0
	for i = 1, 40 do
		local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, spec.filter)
		if not ok or not aura then
			if not ok then note[#note + 1] = "read failed at " .. i end
			break
		end
		count = i
		names[i] = i .. "=" .. tostring(plain(aura.name))
		if id and not byId and plain(aura.spellId) == id then byId = i end
		if name and not byName and plain(aura.name) == name then byName = i end
	end
	-- only a buff named by its tooltip goes: its place in the bar is not proof of which one it is
	local found = byId or byName or nil
	note[#note + 1] = "auras " .. count .. " byId " .. tostring(byId) .. " byName " .. tostring(byName) .. " found " .. tostring(found)
	if found and CancelUnitBuff then
		local ok, err = pcall(CancelUnitBuff, "player", found, spec.filter)
		note[#note + 1] = "cancel " .. tostring(ok) .. " " .. tostring(err)
	end
	keep()
end)

function tool:OnLoad()
	local db = self.db
	db.orient, db.growX, db.growY = db.orient or "Horizontal", db.growX or "Right", db.growY or "Down"
	for _, def in ipairs(SHAPE) do
		if db[def[1]] == nil then db[def[1]] = spec.start[def[1]] or def[6] end
	end
	-- left from the two-bar version
	for _, key in ipairs(spec.key ~= "debuffs" and {} or { "black", "blackPos", "combatMax", "borient", "bgrowX", "bgrowY", "bcols", "brows", "bgap", "bsize", "btext", "bcount" }) do
		db[key] = nil
	end
end

-- The settings page: orientation, wrap and direction to click through, then a slider for each size.
function tool:BuildPreview(parent)
	local LABEL, WIDE, STEP, PICKS = 86, 150, 26, 3
	local TOP = PICKS * STEP
	local page = CreateFrame("Frame", nil, parent)
	page:SetSize(LABEL + WIDE + 46, TOP + #SHAPE * STEP)
	local widgets = {}
	local OTHER = { Horizontal = "Vertical", Vertical = "Horizontal", Right = "Left", Left = "Right", Down = "Up", Up = "Down" }
	local function label(text, y)
		local name = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		name:SetPoint("TOPLEFT", 4, y)
		name:SetText(text)
	end
	for row, text in ipairs({ "Orientation", "Wrap", "Direction" }) do
		label(text, -(row - 1) * STEP - 4)
		-- across, a line wraps down or up and runs right or left; upright, the other way about
		local function key()
			if row == 1 then return "orient" end
			local across = tool.db.orient ~= "Vertical"
			return (row == 2) == across and "growY" or "growX"
		end
		local pick = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
		pick:SetSize(WIDE + 4, 20)
		pick:SetPoint("TOPLEFT", LABEL - 2, -(row - 1) * STEP)
		pick.read = function() pick:SetText(tool.db[key()]) end
		pick:SetScript("OnClick", function()
			tool.db[key()] = OTHER[tool.db[key()]]
			for _, other in ipairs(widgets) do other.read() end
			apply()
		end)
		widgets[#widgets + 1] = pick
	end
	for row, def in ipairs(SHAPE) do
		local key, low, high, step = def[1], def[3], def[4], def[5]
		local y = -TOP - (row - 1) * STEP
		label(def[2], y - 1)
		local s = CreateFrame("Slider", nil, page)
		s:SetOrientation("HORIZONTAL")
		s:SetSize(WIDE, 16)
		s:SetPoint("TOPLEFT", LABEL, y)
		local track = s:CreateTexture(nil, "BACKGROUND")
		track:SetColorTexture(1, 1, 1, 0.3)
		track:SetPoint("LEFT")
		track:SetPoint("RIGHT")
		track:SetHeight(2)
		s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
		local thumb = s:GetThumbTexture()
		if thumb then thumb:SetSize(18, 18) end
		s:SetMinMaxValues(low, high)
		s:SetValueStep(step)
		if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
		s:EnableMouseWheel(true)
		s.value = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		s.value:SetPoint("LEFT", s, "RIGHT", 6, 0)
		local function show(value) s.value:SetText(value == 0 and (key == "text" or key == "count") and "Off" or value) end
		s:SetScript("OnValueChanged", function(_, value)
			value = math.floor(value / step + 0.5) * step
			show(value)
			if tool.db[key] == value then return end
			tool.db[key] = value
			apply()
		end)
		s:SetScript("OnMouseWheel", function(self, turn)
			self:SetValue(math.min(high, math.max(low, self:GetValue() + turn * step)))
		end)
		s.read = function()
			s:SetValue(tool.db[key])
			show(tool.db[key])
		end
		widgets[#widgets + 1] = s
	end
	local function refresh()
		for _, widget in ipairs(widgets) do widget.read() end
	end
	refresh()
	return page, page:GetHeight(), refresh
end

function tool:OnEnable()
	if not HAS then return print("|cffffd100DanTools|r " .. spec.name .. ": not on this client") end
	if spec.cancel then clicks:RegisterEvent("GLOBAL_MOUSE_UP") end
	if spec.unit == "target" then frame:RegisterEvent("PLAYER_TARGET_CHANGED") end
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("PLAYER_REGEN_ENABLED")
	apply()
end

function tool:OnDisable()
	frame:UnregisterAllEvents()
	clicks:UnregisterAllEvents()
	apply()
end

function tool:OnOption()
	apply()
end

tool.buttons = {
	{ text = "Reset bar", onClick = function()
		tool.db.mainPos = nil
		apply()
	end },
}

end -- make

make({ key = "debuffs", name = "Debuffs", desc = "Your debuffs, your layout", filter = "HARMFUL", game = "DebuffFrame",
	border = true, pos = { "TOPRIGHT", "TOPRIGHT", -260, -180 }, start = {} })
make({ key = "buffs", name = "Buffs", desc = "Your buffs, your layout", filter = "HELPFUL", game = "BuffFrame",
	cancel = true, pos = { "TOPRIGHT", "TOPRIGHT", -260, -20 }, start = { cols = 10, size = 32, text = 11, count = 11 } })
make({ key = "targetdebuffs", name = "Target Debuffs", desc = "Your target's debuffs, your layout", filter = "HARMFUL", unit = "target",
	border = true, mine = true, pos = { "CENTER", "CENTER", 220, -60 }, start = { cols = 8, rows = 2, size = 30, text = 12, count = 11 } })
make({ key = "targetbuffs", name = "Target Buffs", desc = "Your target's buffs, your layout", filter = "HELPFUL", unit = "target",
	pos = { "CENTER", "CENTER", 220, -130 }, start = { cols = 8, rows = 2, size = 24, text = 10, count = 10 } })
