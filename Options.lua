-- DanTools settings window (minimap button or /dantools): a General page with every tool's on/off
-- switch, and a page per tool with its options, click bindings and, for text displays, its look.

local _, DanTools = ...
local Options = {}
DanTools.Options = Options

local PAGE_W = 430
local DEFAULT_FONT = "Game default"
local FONT_ROWS = 12
local CLEAR, BLACK = { 0, 0, 0, 0 }, { 0, 0, 0, 1 }

local window, scroll, selected
local listButtons, pages = {}, {}
local fontPopup, menu, minimapButton

---------------------------------------------------------------------------------------------------
-- Widgets. A page is laid out top to bottom: page.y is where the next row starts.

local function text(parent, str, font, width)
	local fs = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
	fs:SetJustifyH("LEFT")
	fs:SetJustifyV("TOP")
	if width then fs:SetWidth(width) end
	fs:SetText(str)
	if parent.group then table.insert(parent.group, fs) end
	return fs
end

local function add(page, widget, height, indent)
	widget:SetPoint("TOPLEFT", page, "TOPLEFT", indent or 0, page.y)
	page.y = page.y - height
	return widget
end

local function header(page, str)
	page.y = page.y - 8
	add(page, text(page, str, "GameFontNormal"), 20)
end

local function rowLabel(page, str)
	local fs = text(page, str)
	fs:SetPoint("TOPLEFT", page, "TOPLEFT", 4, page.y - 5)
	return fs
end

local function button(parent, label, width, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(label)
	b:SetScript("OnClick", onClick)
	if parent.group then table.insert(parent.group, b) end
	return b
end

local function check(page, label, get, set)
	local box = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
	box:SetSize(24, 24)
	if page.group then table.insert(page.group, box) end
	local fs = text(page, label)
	fs:SetPoint("LEFT", box, "RIGHT", 2, 0)
	box:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
	table.insert(page.refreshers, function() box:SetChecked(get() and true or false) end)
	return add(page, box, 26)
end

local function pickColor(r, g, b, a, hasAlpha, onChange)
	local r0, g0, b0, a0 = r, g, b, a
	if hasAlpha and a == 0 then a = 0.6 end -- an invisible color: start it visible, or picking one shows nothing
	local function changed()
		local nr, ng, nb = ColorPickerFrame:GetColorRGB()
		local na = a
		if hasAlpha then
			if ColorPickerFrame.GetColorAlpha then
				na = ColorPickerFrame:GetColorAlpha()
			elseif OpacitySliderFrame then
				na = 1 - OpacitySliderFrame:GetValue()
			end
		end
		onChange(nr, ng, nb, na)
	end
	local function cancelled()
		onChange(r0, g0, b0, a0)
	end
	if ColorPickerFrame.SetupColorPickerAndShow then
		ColorPickerFrame:SetupColorPickerAndShow({
			r = r, g = g, b = b, opacity = a, hasOpacity = hasAlpha,
			swatchFunc = changed, opacityFunc = changed, cancelFunc = cancelled,
		})
	else
		ColorPickerFrame.func, ColorPickerFrame.opacityFunc, ColorPickerFrame.cancelFunc = changed, changed, cancelled
		ColorPickerFrame.hasOpacity, ColorPickerFrame.opacity = hasAlpha, 1 - a
		ColorPickerFrame:SetColorRGB(r, g, b)
		ColorPickerFrame:Hide()
		ColorPickerFrame:Show()
	end
	if a ~= a0 then onChange(r, g, b, a) end
end

-- A small color square that opens the color picker. get() returns { r, g, b, a }; set gets a new one.
DanTools.PickColor = pickColor

local function swatch(page, get, set)
	local s = CreateFrame("Button", nil, page)
	s:SetSize(20, 20)
	if page.group then table.insert(page.group, s) end
	local edge = s:CreateTexture(nil, "BACKGROUND")
	edge:SetAllPoints()
	edge:SetColorTexture(1, 1, 1)
	local fill = s:CreateTexture(nil, "ARTWORK")
	fill:SetPoint("TOPLEFT", 1, -1)
	fill:SetPoint("BOTTOMRIGHT", -1, 1)
	local function refresh()
		local c = get()
		fill:SetColorTexture(c[1], c[2], c[3])
	end
	s:SetScript("OnClick", function()
		local c = get()
		pickColor(c[1], c[2], c[3], c[4] or 1, true, function(r, g, b, a)
			set({ r, g, b, a })
			refresh()
		end)
	end)
	table.insert(page.refreshers, refresh)
	return s
end

-- "Size   [-] 12 [+]"
local function stepper(page, label, get, set, min, max, step)
	rowLabel(page, label)
	local value = text(page, "")
	local function change(by)
		set(math.max(min, math.min(max, get() + by)))
		value:SetText(get())
	end
	local less = button(page, "-", 24, function() change(-step) end)
	less:SetPoint("TOPLEFT", page, "TOPLEFT", 110, page.y)
	value:SetWidth(30)
	value:SetJustifyH("CENTER")
	value:SetPoint("LEFT", less, "RIGHT", 4, 0)
	local more = button(page, "+", 24, function() change(step) end)
	more:SetPoint("LEFT", less, "RIGHT", 38, 0)
	table.insert(page.refreshers, function() value:SetText(get()) end)
	page.y = page.y - 26
end

-- "Keep item   [ Alt + Right-click ]  [Default]": click the middle button, then click it again with
-- the new modifier keys and mouse button.
local function bindingRow(page, tool, b)
	rowLabel(page, b.label):SetWidth(172)
	local capture = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	capture:SetSize(160, 22)
	capture:SetPoint("TOPLEFT", page, "TOPLEFT", 180, page.y)
	capture:RegisterForClicks("AnyUp")
	local function refresh()
		capture.waiting = false
		capture:SetText(DanTools.ComboText(DanTools:Binding(tool, b.key)))
	end
	capture:SetScript("OnClick", function(self, mouseButton)
		if self.waiting then
			tool.db.bindings[b.key] = DanTools.ClickCombo(mouseButton)
			refresh()
		else
			self.waiting = true
			self:SetText("Click...")
		end
	end)
	local default = button(page, "Default", 70, function()
		tool.db.bindings[b.key] = nil
		refresh()
	end)
	default:SetPoint("LEFT", capture, "RIGHT", 6, 0)
	table.insert(page.refreshers, refresh)
	page.y = page.y - 26
end

-- A list of choices under a button. onHover, if given, hears of each one the mouse passes over.
local function showMenu(anchor, choices, current, onPick, onHover)
	if not menu then
		menu = CreateFrame("Frame", nil, window, BackdropTemplateMixin and "BackdropTemplate" or nil)
		menu:SetFrameStrata("TOOLTIP")
		menu:EnableMouse(true)
		DanTools.Skin(menu)
		menu.rows = {}
	end
	if menu:IsShown() and menu.anchor == anchor then
		menu:Hide()
		return
	end
	menu.anchor, menu.onPick, menu.onHover = anchor, onPick, onHover
	for i, choice in ipairs(choices) do
		local row = menu.rows[i]
		if not row then
			row = CreateFrame("Button", nil, menu)
			row:SetHeight(18)
			row:SetPoint("TOPLEFT", 6, -5 - (i - 1) * 18)
			row:SetPoint("TOPRIGHT", -6, -5 - (i - 1) * 18)
			row:SetHighlightTexture([[Interface\QuestFrame\UI-QuestTitleHighlight]], "ADD")
			row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			row.text:SetPoint("LEFT", 2, 0)
			row:SetScript("OnClick", function(self)
				menu:Hide()
				menu.onPick(self.choice)
			end)
			row:SetScript("OnEnter", function(self)
				if menu.onHover then menu.onHover(self.choice) end
			end)
			menu.rows[i] = row
		end
		row.choice = choice
		row.text:SetText(choice)
		if choice == current then
			row.text:SetTextColor(1, 0.82, 0)
		else
			row.text:SetTextColor(1, 1, 1)
		end
		row:Show()
	end
	for i = #choices + 1, #menu.rows do menu.rows[i]:Hide() end
	menu:SetSize(anchor:GetWidth(), #choices * 18 + 10)
	menu:ClearAllPoints()
	menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	menu:Show()
end

local function showFontPopup(anchor, onPick)
	if not fontPopup then
		fontPopup = CreateFrame("Frame", nil, window, BackdropTemplateMixin and "BackdropTemplate" or nil)
		fontPopup:SetFrameStrata("TOOLTIP")
		fontPopup:SetSize(220, FONT_ROWS * 18 + 10)
		fontPopup:EnableMouse(true)
		fontPopup:EnableMouseWheel(true)
		DanTools.Skin(fontPopup)
		fontPopup.rows = {}
		for i = 1, FONT_ROWS do
			local row = CreateFrame("Button", nil, fontPopup)
			row:SetSize(208, 18)
			row:SetPoint("TOPLEFT", 6, -5 - (i - 1) * 18)
			row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
			row.text = row:CreateFontString(nil, "OVERLAY")
			row.text:SetFont(STANDARD_TEXT_FONT, 12, "")
			row.text:SetPoint("LEFT", 2, 0)
			row:SetScript("OnClick", function(self)
				fontPopup:Hide()
				fontPopup.onPick(self.font)
			end)
			fontPopup.rows[i] = row
		end
		function fontPopup:Fill()
			for i, row in ipairs(self.rows) do
				local name = self.names[i + self.offset]
				row:SetShown(name ~= nil)
				if name then
					row.font = name ~= DEFAULT_FONT and name or nil
					row.text:SetFont(DanTools:FontPath(row.font), 12, "")
					row.text:SetText(name)
				end
			end
		end
		fontPopup:SetScript("OnMouseWheel", function(self, delta)
			self.offset = math.max(0, math.min(#self.names - FONT_ROWS, self.offset - delta * 3))
			self:Fill()
		end)
	end
	if fontPopup:IsShown() and fontPopup.anchor == anchor then
		fontPopup:Hide()
		return
	end
	fontPopup.anchor, fontPopup.onPick, fontPopup.offset = anchor, onPick, 0
	fontPopup.names = DanTools:FontNames()
	table.insert(fontPopup.names, 1, DEFAULT_FONT)
	fontPopup:ClearAllPoints()
	fontPopup:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	fontPopup:Fill()
	fontPopup:Show()
end

-- Font, text size, background and border for one text display.
-- With no tool it's the info panel's look.
local function appearance(page, tool)
	local look = tool and tool.db.look or DanTools.panelDB.look
	local function apply()
		if tool then DanTools:ApplyLook(tool) else DanTools:ApplyPanel() end
		page:Refresh()
	end
	header(page, "Appearance")

	rowLabel(page, "Font")
	local fontButton = button(page, "", 200, function(self)
		showFontPopup(self, function(name)
			look.font = name
			apply()
		end)
	end)
	fontButton:SetPoint("TOPLEFT", page, "TOPLEFT", 110, page.y)
	table.insert(page.refreshers, function() fontButton:SetText(look.font or DEFAULT_FONT) end)
	page.y = page.y - 26

	stepper(page, "Size", function() return look.size or 12 end, function(size)
		look.size = size
		apply()
	end, 8, 32, 1)

	rowLabel(page, "Text")
	local textColor = swatch(page, function() return look.color or { 1, 1, 1, 1 } end, function(c)
		look.color = c
		apply()
	end)
	textColor:SetPoint("TOPLEFT", page, "TOPLEFT", 110, page.y - 1)
	page.y = page.y - 26

	rowLabel(page, "Background")
	local bg = swatch(page, function() return look.bg or CLEAR end, function(c)
		look.bg = c
		apply()
	end)
	bg:SetPoint("TOPLEFT", page, "TOPLEFT", 110, page.y - 1)
	local noBg = button(page, "None", 60, function()
		look.bg = nil
		apply()
	end)
	noBg:SetPoint("LEFT", bg, "RIGHT", 8, 0)
	page.y = page.y - 26

	local borderY = page.y
	check(page, "Border", function() return look.border end, function(on)
		look.border = on or nil
		apply()
	end)
	local borderColor = swatch(page, function() return look.borderColor or BLACK end, function(c)
		look.borderColor = c
		apply()
	end)
	borderColor:SetPoint("TOPLEFT", page, "TOPLEFT", 110, borderY - 2)
	stepper(page, "Border size", function() return look.borderSize or 1 end, function(size)
		look.borderSize = size
		apply()
	end, 1, 6, 1)

	page.y = page.y - 6
	local all = button(page, "Apply to all", 110, function()
		for _, other in ipairs(DanTools.tools) do
			if other.display and other ~= tool then
				wipe(other.db.look)
				for k, v in pairs(look) do
					other.db.look[k] = type(v) == "table" and CopyTable(v) or v
				end
				DanTools:ApplyLook(other)
			end
		end
		if tool then -- the panel takes it too
			local panelLook = DanTools.panelDB.look
			wipe(panelLook)
			for k, v in pairs(look) do panelLook[k] = type(v) == "table" and CopyTable(v) or v end
			DanTools:ApplyPanel()
		end
	end)
	all:SetPoint("TOPLEFT", page, "TOPLEFT", 0, page.y)
	local resetLook = button(page, "Reset look", 100, function()
		wipe(look)
		apply()
	end)
	resetLook:SetPoint("LEFT", all, "RIGHT", 6, 0)
	page.y = page.y - 26
end

---------------------------------------------------------------------------------------------------
-- Pages

local function newPage()
	local page = CreateFrame("Frame", nil, scroll)
	page:SetSize(PAGE_W, 10)
	page:Hide()
	page.y = 0
	page.refreshers = {}
	function page:Refresh()
		for _, refresh in ipairs(self.refreshers) do refresh() end
	end
	return page
end

local function toggleTool(tool, on)
	DanTools:SetEnabled(tool, on)
	Options.RefreshList()
end

local function buildGeneralPage()
	local page = newPage()
	add(page, text(page, "General", "GameFontNormalLarge"), 28)
	check(page, "Minimap button",
		function() return not DanTools.account.minimap.hide end,
		function(on)
			DanTools.account.minimap.hide = not on or nil
			Options.UpdateMinimapButton()
		end)
	check(page, "Lock displays", function() return DanTools.account.locked end, function(on) DanTools:SetLocked(on) end)
	header(page, "Tools")
	for _, tool in ipairs(DanTools.tools) do
		if not tool.hidden then
			local label = tool.desc and ("%s  |cff808080%s|r"):format(tool.name, tool.desc) or tool.name
			check(page, label, function() return tool.db.enabled end, function(on) toggleTool(tool, on) end)
		end
	end
	page:SetHeight(-page.y + 10)
	return page
end

-- One setting's row. With o.needs, it greys out while that other setting is off.
local function optionRow(page, tool, o)
	local function get() return tool.db[o.key] end
	local function set(value)
		tool.db[o.key] = value
		if o.clip then DanTools.PlayPick(value, o.clip) end -- a sound just picked: hear it
		if tool.OnOption then tool:OnOption(o.key, value) end
		page:Refresh()
	end
	page.group = {}
	if o.type == "number" then
		stepper(page, o.label, get, set, o.min, o.max, o.step)
	elseif o.type == "color" then
		rowLabel(page, o.label)
		swatch(page, get, set):SetPoint("TOPLEFT", page, "TOPLEFT", 110, page.y - 1)
		page.y = page.y - 26
	elseif o.type == "choice" then -- a button showing the current choice; a click lists the rest
		rowLabel(page, o.label)
		local pick = button(page, "", 110, function(self)
			showMenu(self, o.choices, get(), set, tool.OnPreview and function(choice)
				tool:OnPreview(o.key, choice)
			end)
		end)
		pick:SetPoint("TOPLEFT", page, "TOPLEFT", 110, page.y)
		local arrow = pick:CreateTexture(nil, "OVERLAY")
		arrow:SetSize(12, 12)
		arrow:SetPoint("RIGHT", -4, 0)
		arrow:SetTexture([[Interface\ChatFrame\ChatFrameExpandArrow]])
		arrow:SetRotation(-math.pi / 2)
		table.insert(page.refreshers, function() pick:SetText(get()) end)
		page.y = page.y - 26
	else
		check(page, o.label, get, set)
	end
	local group = page.group
	page.group = nil
	if not o.needs then return end
	table.insert(page.refreshers, function()
		local need = tool.db[o.needs]
		local on = need and need ~= "Off" and true or false
		for _, widget in ipairs(group) do
			widget:SetAlpha(on and 1 or 0.35)
			if widget.SetEnabled then widget:SetEnabled(on) end
		end
	end)
end

-- Tools with the same "group" share one entry in the list: the page of each has the group's name
-- on top and a button per tool in it.
local GROUPS = { info = "Draggable Info Displays" }
local groupLast = {} -- group -> the tool of it last looked at

-- Every sound alert in one place: the same switches and choices as on each tool's own page.
local function buildSoundsPage()
	local page = newPage()
	add(page, text(page, "Sounds", "GameFontNormalLarge"), 28)
	for _, tool in ipairs(DanTools.tools) do
		for _, sound in ipairs(tool.sounds or {}) do
			header(page, sound.label or tool.name)
			for _, o in ipairs(tool.options or {}) do
				if o.key and (o.key == sound.toggle or o.key == sound.pick) then optionRow(page, tool, o) end
			end
		end
	end
	page:SetHeight(-page.y + 10)
	return page
end

local PANEL_KEY = "info:panel" -- the page for the info panel itself

local function groupOf(key)
	if key == PANEL_KEY then return "info" end
	local tool = DanTools.byKey[key]
	return tool and GROUPS[tool.group] and tool.group or nil
end

local function groupTabs(page, group, current)
	add(page, text(page, GROUPS[group], "GameFontNormalLarge"), 28)
	local members = { { name = "Panel", key = PANEL_KEY } }
	for _, other in ipairs(DanTools.tools) do
		if other.group == group and not other.hidden then members[#members + 1] = other end
	end
	for i, other in ipairs(members) do
		local tab = button(page, other.name, 138, function() Options.Select(other.key) end)
		tab:SetPoint("TOPLEFT", page, "TOPLEFT", ((i - 1) % 3) * 144, page.y)
		if other.key == current then tab:LockHighlight() end
		if i % 3 == 0 or i == #members then page.y = page.y - 26 end
	end
	page.y = page.y - 10
end

local function buildPanelPage()
	local page = newPage()
	groupTabs(page, "info", PANEL_KEY)
	check(page, "Single panel", function() return DanTools.panelDB.on end, function(on)
		DanTools.panelDB.on = on or nil
		DanTools:ApplyPanel()
	end)
	local reset = button(page, "Reset position", 138, function() DanTools:ResetPanel() end)
	reset:SetPoint("TOPLEFT", page, "TOPLEFT", 0, page.y - 6)
	page.y = page.y - 32
	appearance(page)
	page:SetHeight(-page.y + 10)
	return page
end

local function buildToolPage(tool)
	local page = newPage()
	if GROUPS[tool.group] then groupTabs(page, tool.group, tool.key) end
	add(page, text(page, tool.name, GROUPS[tool.group] and "GameFontNormal" or "GameFontNormalLarge"), tool.desc and 20 or 28)
	if tool.desc then add(page, text(page, tool.desc, "GameFontDisableSmall"), 20) end
	check(page, "Enabled", function() return tool.db.enabled end, function(on) toggleTool(tool, on) end)
	if tool.display and tool.display.hideIdle ~= nil then
		check(page, "Hide when inactive", function() return tool.db.hideIdle end, function(on)
			tool.db.hideIdle = on
			DanTools:UpdateVisibility(tool)
		end)
	end
	for _, o in ipairs(tool.options or {}) do
		if o.type == "header" then
			header(page, o.label)
		elseif not o.own then -- "own": the tool draws that one itself, on its picture below
			optionRow(page, tool, o)
		end
	end
	if tool.BuildPreview then -- the tool's own picture of what its settings do
		local frame, height, refresh = tool:BuildPreview(page)
		page.y = page.y - 6
		add(page, frame, height)
		table.insert(page.refreshers, refresh)
	end

	if tool.bindings then
		header(page, "Clicks")
		for _, b in ipairs(tool.bindings) do bindingRow(page, tool, b) end
	end

	local buttons = {}
	if tool.frame then
		buttons[1] = { text = "Reset position", onClick = function()
			tool.db.pos = nil
			DanTools:Place(tool)
		end }
	end
	for _, b in ipairs(tool.buttons or {}) do buttons[#buttons + 1] = b end
	if #buttons > 0 then
		page.y = page.y - 6
		for i, b in ipairs(buttons) do
			local widget = button(page, b.text, 138, b.onClick)
			widget:SetPoint("TOPLEFT", page, "TOPLEFT", ((i - 1) % 3) * 144, page.y)
			if i % 3 == 0 or i == #buttons then page.y = page.y - 26 end
		end
	end

	if tool.display then appearance(page, tool) end
	page:SetHeight(-page.y + 10)
	return page
end

---------------------------------------------------------------------------------------------------
-- Window

function Options.RefreshList()
	if not window then return end
	for key, b in pairs(listButtons) do
		local tool = DanTools.byKey[key]
		b.selected:SetShown(key == selected or (selected ~= nil and groupOf(selected) == key))
		if tool and not tool.db.enabled then
			b.text:SetTextColor(0.5, 0.5, 0.5)
		else
			b.text:SetTextColor(1, 1, 1)
		end
	end
end

function Options.Select(key)
	if fontPopup then fontPopup:Hide() end
	if menu then menu:Hide() end
	if selected and pages[selected] then pages[selected]:Hide() end
	if GROUPS[key] then -- the group's entry in the list: back to its tool last looked at, or its first
		local first
		for _, tool in ipairs(DanTools.tools) do
			if tool.group == key and not tool.hidden then first = first or tool.key end
		end
		key = groupLast[key] or first
	end
	if groupOf(key) then groupLast[groupOf(key)] = key end
	selected = key
	local page = pages[key]
	if not page then
		page = key == "general" and buildGeneralPage() or key == PANEL_KEY and buildPanelPage() or key == "sounds" and buildSoundsPage()
			or buildToolPage(DanTools.byKey[key])
		pages[key] = page
	end
	scroll:SetScrollChild(page)
	page:Show()
	page:Refresh()
	scroll:SetVerticalScroll(0)
	Options.RefreshList()
end

local listChild -- the list of tools, inside its own scrolling frame

-- The list, under headings: { heading, the keys of the tools under it }. A tool in none of them
-- goes under "Other".
local CATEGORIES = {
	{ "Frames", { "framestyle", "nameplates", "targetcast", "buffs", "debuffs", "targetbuffs", "targetdebuffs" } },
	{ "Combat", { "enemy", "grudge", "mouseover", "clickcast" } },
	{ "Action Bars", { "barcopy", "barranks" } },
	{ "Quests", { "quest", "questitem", "questlog", "questcolor", "npcwatch", "zonearrows", "lootsparkles" } },
	{ "Items", { "bagvalue", "ilvl", "export" } },
}

local function listButton(key, name, y)
	local b = CreateFrame("Button", nil, listChild)
	b:SetSize(144, 22)
	b:SetPoint("TOPLEFT", 4, -y)
	b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	b.selected = b:CreateTexture(nil, "BACKGROUND")
	b.selected:SetAllPoints()
	b.selected:SetColorTexture(1, 0.82, 0, 0.18)
	b.selected:Hide()
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.text:SetPoint("LEFT", 6, 0)
	b.text:SetText(name)
	if b.text:GetStringWidth() > 134 then b.text:SetFontObject("GameFontHighlightSmall") end
	b:SetScript("OnClick", function() Options.Select(key) end)
	listButtons[key] = b
end

local function build()
	window = CreateFrame("Frame", "DanToolsOptions", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	window:Hide()
	window:SetSize(650, 500)
	window:SetPoint("CENTER")
	window:SetFrameStrata("HIGH")
	window:SetToplevel(true)
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window:SetMovable(true)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", window.StartMoving)
	window:SetScript("OnDragStop", window.StopMovingOrSizing)
	DanTools.Skin(window)
	table.insert(UISpecialFrames, "DanToolsOptions") -- Escape closes it

	local title = window:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 14, -12)
	title:SetText("DanTools")
	local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)

	-- the list scrolls by the mouse wheel once it is longer than the window; a thin bar shows where
	local listScroll = CreateFrame("ScrollFrame", nil, window)
	listScroll:SetPoint("TOPLEFT", 6, -38)
	listScroll:SetPoint("BOTTOMLEFT", 6, 12)
	listScroll:SetWidth(152)
	listChild = CreateFrame("Frame", nil, listScroll)
	listChild:SetSize(152, 10)
	listScroll:SetScrollChild(listChild)
	local thumb = listScroll:CreateTexture(nil, "OVERLAY")
	thumb:SetColorTexture(1, 0.82, 0, 0.5)
	thumb:SetWidth(2)
	local function place(to)
		local view, all = listScroll:GetHeight(), listChild:GetHeight()
		local most = math.max(0, all - view)
		to = math.max(0, math.min(most, to))
		listScroll:SetVerticalScroll(to)
		thumb:SetShown(most > 0)
		if most > 0 then
			local tall = math.max(20, view * view / all)
			thumb:SetHeight(tall)
			thumb:ClearAllPoints()
			thumb:SetPoint("TOPRIGHT", listScroll, "TOPRIGHT", 0, -(view - tall) * to / most)
		end
	end
	listScroll:EnableMouseWheel(true)
	listScroll:SetScript("OnMouseWheel", function(self, turn) place(self:GetVerticalScroll() - turn * 46) end)
	listScroll:SetScript("OnSizeChanged", function(self) place(self:GetVerticalScroll()) end)
	listScroll:SetScript("OnShow", function(self) place(self:GetVerticalScroll()) end)

	local y = 0
	local function entry(key, name)
		listButton(key, name, y)
		y = y + 23
	end
	local function heading(name)
		local fs = listChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetPoint("TOPLEFT", 6, -(y + 8))
		fs:SetText(name:upper())
		fs:SetTextColor(1, 0.82, 0, 0.8)
		local line = listChild:CreateTexture(nil, "ARTWORK")
		line:SetColorTexture(1, 0.82, 0, 0.25)
		line:SetHeight(1)
		line:SetPoint("TOPLEFT", 6, -(y + 21))
		line:SetPoint("TOPRIGHT", -8, -(y + 21))
		y = y + 25
	end
	entry("general", "General")
	entry("sounds", "Sounds")
	-- the shared pages (the info displays) sit with the first two
	for _, tool in ipairs(DanTools.tools) do
		local group = GROUPS[tool.group] and tool.group
		if group and not tool.hidden and not listButtons[group] then entry(group, GROUPS[group]) end
	end
	local placed = {}
	for _, category in ipairs(CATEGORIES) do
		local any
		for _, key in ipairs(category[2]) do
			local tool = DanTools.byKey[key]
			if tool and not tool.hidden and not GROUPS[tool.group] then
				if not any then heading(category[1]) end
				any = true
				placed[key] = true
				entry(key, tool.name)
			end
		end
	end
	local other
	for _, tool in ipairs(DanTools.tools) do
		if not tool.hidden and not GROUPS[tool.group] and not placed[tool.key] then
			if not other then heading("Other") end
			other = true
			entry(tool.key, tool.name)
		end
	end
	listChild:SetHeight(y)
	local divider = window:CreateTexture(nil, "ARTWORK")
	divider:SetColorTexture(1, 1, 1, 0.12)
	divider:SetWidth(1)
	divider:SetPoint("TOPLEFT", 160, -38)
	divider:SetPoint("BOTTOMLEFT", 160, 12)

	scroll = DanTools.ScrollFrame(window, "DanToolsOptionsScroll")
	scroll:SetPoint("TOPLEFT", 172, -38)
	scroll:SetPoint("BOTTOMRIGHT", -32, 12)

	window:SetScript("OnShow", function()
		DanTools:SetSettingsOpen(true)
		Options.Select(selected or "general")
	end)
	window:SetScript("OnHide", function()
		DanTools:SetSettingsOpen(false)
		if fontPopup then fontPopup:Hide() end
		if menu then menu:Hide() end
	end)
end

function Options.Toggle(show)
	if not window then build() end
	if show == true then
		window:Show()
	else
		window:SetShown(not window:IsShown())
	end
end

---------------------------------------------------------------------------------------------------
-- Minimap button: click opens or closes the settings window, drag moves it around the minimap.

local function placeMinimapButton()
	local angle = DanTools.account.minimap.angle or 3.6
	local radius = Minimap:GetWidth() / 2 + 6
	minimapButton:ClearAllPoints()
	minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

function Options.UpdateMinimapButton()
	minimapButton:SetShown(not DanTools.account.minimap.hide)
end

local function buildMinimapButton()
	local b = CreateFrame("Button", "DanToolsMinimapButton", Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:RegisterForClicks("LeftButtonUp")
	b:RegisterForDrag("LeftButton")
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local back = b:CreateTexture(nil, "BACKGROUND")
	back:SetSize(20, 20)
	back:SetPoint("TOPLEFT", 7, -5)
	back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetSize(17, 17)
	icon:SetPoint("TOPLEFT", 7, -6)
	icon:SetTexture("Interface\\Icons\\INV_Misc_Wrench_01")
	icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
	local ring = b:CreateTexture(nil, "OVERLAY")
	ring:SetSize(53, 53)
	ring:SetPoint("TOPLEFT")
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	b:SetScript("OnClick", function() Options.Toggle() end)
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local scale = Minimap:GetEffectiveScale()
			DanTools.account.minimap.angle = math.atan2(cy / scale - my, cx / scale - mx)
			placeMinimapButton()
		end)
	end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("DanTools")
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	minimapButton = b
	placeMinimapButton()
	Options.UpdateMinimapButton()
end

-- Esc > Options > AddOns > DanTools: just a button that opens the real window.
local function registerBlizzardPanel()
	local panel = CreateFrame("Frame")
	panel.name = "DanTools"
	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("DanTools")
	local open = button(panel, "Open", 100, function()
		if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
		Options.Toggle(true)
	end)
	open:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12)
	if Settings and Settings.RegisterCanvasLayoutCategory then
		Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, "DanTools"))
	elseif InterfaceOptions_AddCategory then
		InterfaceOptions_AddCategory(panel)
	end
end

function Options.Init()
	buildMinimapButton()
	registerBlizzardPanel()
end

SLASH_DANTOOLS1 = "/dantools"
SlashCmdList.DANTOOLS = function(msg)
	local word = msg and msg:lower():match("^%s*(%a+)")
	if word == "mana" then -- what the mana watcher last saw
		DanTools:PrintManaLog()
	elseif word == "mouseover" then
		DanTools:PrintMouseover()
	elseif word == "perf" then -- time spent in the map's handlers since the last look
		for name, p in pairs(DanTools.perf) do
			print(("|cffffd100DanTools|r %s: %d runs, %.1f ms, worst %.1f"):format(name, p.n, p.ms, p.max))
		end
		wipe(DanTools.perf)
	elseif word == "buffs" then -- what a right-click on a buff saw, said in chat as it happens
		DanTools.account.buffDebug = not DanTools.account.buffDebug or nil
		print("|cffffd100DanTools|r buffs debug " .. (DanTools.account.buffDebug and "on" or "off"))
	elseif word == "dump" then -- how the game builds a frame, saved for reading after a reload
		local lines = {}
		DanTools.account.dump = lines -- kept even if a step below fails
		local function step(what, fn, ...)
			local ok, err = pcall(fn, ...)
			if not ok then
				lines[#lines + 1] = "!! " .. what .. ": " .. tostring(err)
				print("|cffffd100DanTools|r dump " .. what .. ": " .. tostring(err))
			end
		end
		local function fields(frame)
			local keys = {}
			for key, value in pairs(frame) do
				if type(key) == "string" and type(value) == "table" and #keys < 40 then keys[#keys + 1] = key end
			end
			table.sort(keys)
			return table.concat(keys, ",")
		end
		local function walk(frame, depth, label)
			if depth > 7 or #lines > 1100 then return end
			local ok, kind = pcall(frame.GetObjectType, frame)
			if not ok then return end
			local name = frame.GetName and frame:GetName() or ""
			local w, h
			if frame.GetSize then w, h = frame:GetSize() end
			w, h = DanTools.plain(w), DanTools.plain(h)
			lines[#lines + 1] = ("%s%s [%s] %s %s %dx%d {%s}"):format(("  "):rep(depth), label or "", kind, name or "",
				frame.IsShown and frame:IsShown() and "shown" or "hidden", w or 0, h or 0, fields(frame))
			if frame.GetChildren then
				for i, child in ipairs({ frame:GetChildren() }) do walk(child, depth + 1, "c" .. i) end
			end
			if frame.GetRegions and depth < 7 then
				for i, region in ipairs({ frame:GetRegions() }) do
					local rok, rkind = pcall(region.GetObjectType, region)
					if rok and #lines <= 1100 then
						lines[#lines + 1] = ("%sr%d [%s] %s %s"):format(("  "):rep(depth + 1), i, rkind, region:GetName() or "",
							region.GetAtlas and region:GetAtlas() or region.GetTexture and tostring(region:GetTexture()) or "")
					end
				end
			end
		end
		-- the target's nameplate first, when it has one up
		local plate
		step("find plate", function()
			plate = C_NamePlate.GetNamePlateForUnit("target")
		end)
		local mine = plate ~= nil
		if not plate then -- any plate on screen will do: they are all built alike
			step("any plate", function() plate = C_NamePlate.GetNamePlates()[1] end)
		end
		lines[#lines + 1] = "== plate " .. tostring(plate ~= nil) .. " target's " .. tostring(mine) .. " target " .. tostring(UnitExists("target")) .. " count " .. tostring(C_NamePlate and C_NamePlate.GetNamePlates and #C_NamePlate.GetNamePlates() or "-")
			.. " driver " .. type(NamePlateDriverFrame) .. " setup " .. type(DefaultCompactNamePlateFrameSetup) .. " cuf " .. type(CompactUnitFrame_UpdateHealthColor)
		if plate then step("plate", function()
			step("walk", walk, plate, 0)
			local uf = plate.UnitFrame
			for _, key in ipairs({ "healthBar", "HealthBarsContainer", "castBar", "CastBar", "name", "LevelFrame", "selectionHighlight", "border", "Border", "RaidTargetFrame", "ClassificationFrame", "AurasFrame", "BuffFrame" }) do
				local part = uf and uf[key]
				if part and part.GetObjectType then
					local w, h = 0, 0
					if part.GetSize then pcall(function() w, h = part:GetSize() end) end
					local p = {}
					pcall(function() if part:GetNumPoints() > 0 then p = { part:GetPoint(1) } end end)
					local rel = p[2] and (p[2].GetName and p[2]:GetName() or p[2].GetObjectType and p[2]:GetObjectType()) or ""
					lines[#lines + 1] = ("part %s [%s] %dx%d shown %s point %s %s %s %s %s"):format(key, part:GetObjectType(), DanTools.plain(w) or -1, DanTools.plain(h) or -1,
						tostring(part.IsShown and part:IsShown()), tostring(p[1]), tostring(rel), tostring(p[3]), tostring(p[4]), tostring(p[5]))
				end
			end
		end) end
		-- what the mouse is on right now, and where the target frame answers it
		step("hover", function()
			local function rect(f)
				if not f then return "nil" end
				local ok, text = pcall(function()
					return ("%s L%.0f R%.0f T%.0f B%.0f sc%.2f mouse %s lvl %s strata %s"):format(tostring(f.GetName and f:GetName()), f:GetLeft() or -1, f:GetRight() or -1,
						f:GetTop() or -1, f:GetBottom() or -1, f:GetEffectiveScale() or 0, tostring(f.IsMouseEnabled and f:IsMouseEnabled()),
						tostring(f.GetFrameLevel and f:GetFrameLevel()), tostring(f.GetFrameStrata and f:GetFrameStrata()))
				end)
				return ok and text or "err " .. tostring(text)
			end
			local x, y = GetCursorPosition()
			local us = UIParent:GetEffectiveScale()
			lines[#lines + 1] = ("== hover cursor %.0f %.0f (ui %.0f %.0f) mouseover unit %s"):format(x, y, x / us, y / us, tostring(UnitExists("mouseover")))
			local foci = GetMouseFoci and GetMouseFoci() or { GetMouseFocus and GetMouseFocus() }
			for i, f in ipairs(foci) do lines[#lines + 1] = "focus " .. i .. " " .. rect(f) end
			local t = _G.TargetFrame
			if t then
				lines[#lines + 1] = "target " .. rect(t)
				local okI, a, b, c, d = pcall(t.GetHitRectInsets, t)
				lines[#lines + 1] = "insets " .. tostring(okI) .. " " .. tostring(a) .. " " .. tostring(b) .. " " .. tostring(c) .. " " .. tostring(d)
					.. " over " .. tostring(t.IsMouseOver and t:IsMouseOver())
				lines[#lines + 1] = "health " .. rect(t.healthbar)
				lines[#lines + 1] = "power " .. rect(t.manabar)
				local at = t.healthbar and t.healthbar:GetParent()
				for i = 1, 5 do
					if not at or at == t then break end
					lines[#lines + 1] = "up" .. i .. " " .. rect(at)
					at = at:GetParent()
				end
			end
			for name, text in pairs(DanTools.reachLog or {}) do lines[#lines + 1] = "reach " .. name .. " " .. text end
		end)
		for _, name in ipairs({ "TargetFrame", "PlayerFrame" }) do
			if _G[name] and #lines < 600 then
				lines[#lines + 1] = "== " .. name
				step(name, walk, _G[name], 0)
			end
		end
		-- the heal overlay on the player's health bar, as it is this moment
		local function say(v)
			if v == nil then return "nil" end
			local p = DanTools.plain(v)
			return p == nil and "secret" or tostring(p)
		end
		local function try(obj, method, ...)
			if not obj or not obj[method] then return "-" end
			local ok, a, b, c, d, e = pcall(obj[method], obj, ...)
			if not ok then return "err" end
			if type(b) == "table" then b = b.GetName and b:GetName() or (b.GetObjectType and b:GetObjectType()) or "tbl" end
			return say(a) .. (b ~= nil and "," .. say(b) or "") .. (c ~= nil and "," .. say(c) or "") .. (d ~= nil and "," .. say(d) or "") .. (e ~= nil and "," .. say(e) or "")
		end
		local hb = PlayerFrame and PlayerFrame.healthbar
		lines[#lines + 1] = "== heals: api " .. type(UnitGetIncomingHeals) .. " calc " .. type(CreateUnitHealPredictionCalculator)
			.. " incoming " .. (UnitGetIncomingHeals and try({ f = function() return UnitGetIncomingHeals("player") end }, "f") or "-")
		if hb then
			lines[#lines + 1] = "health size " .. try(hb, "GetSize") .. " level " .. try(hb, "GetFrameLevel") .. " tex " .. try(hb:GetStatusBarTexture(), "GetSize")
				.. " layer " .. try(hb:GetStatusBarTexture(), "GetDrawLayer")
			for _, key in ipairs({ "MyHealPredictionBar", "OtherHealPredictionBar", "TotalAbsorbBar", "HealAbsorbBar", "AnimatedLossBar" }) do
				local bar = hb[key]
				if bar then
					local fill = bar.Fill
					lines[#lines + 1] = key .. " [" .. try(bar, "GetObjectType") .. "] shown " .. try(bar, "IsShown") .. " vis " .. try(bar, "IsVisible")
						.. " a " .. try(bar, "GetAlpha") .. " lvl " .. try(bar, "GetFrameLevel") .. " size " .. try(bar, "GetSize")
						.. " pts " .. try(bar, "GetNumPoints") .. " p1 " .. try(bar, "GetPoint", 1) .. " p2 " .. try(bar, "GetPoint", 2)
					if fill then
						lines[#lines + 1] = "  fill shown " .. try(fill, "IsShown") .. " a " .. try(fill, "GetAlpha") .. " size " .. try(fill, "GetSize")
							.. " tex " .. try(fill, "GetTexture") .. " atlas " .. try(fill, "GetAtlas") .. " masks " .. try(fill, "GetNumMaskTextures")
							.. " layer " .. try(fill, "GetDrawLayer") .. " color " .. try(fill, "GetVertexColor") .. " p1 " .. try(fill, "GetPoint", 1)
					end
					if bar.GetStatusBarTexture then
						lines[#lines + 1] = "  bar value " .. try(bar, "GetValue") .. " minmax " .. try(bar, "GetMinMaxValues") .. " tex " .. try(bar:GetStatusBarTexture(), "GetSize")
					end
				end
			end
		end
		DanTools.account.dump = lines
		print("|cffffd100DanTools|r dump: " .. #lines)
	else
		Options.Toggle()
	end
end
