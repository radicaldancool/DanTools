-- Frame Style: the game's own player and target frames, made blockier. They stay the game's frames,
-- so everything they do still works: only how their bars are drawn changes.
--
--   Flat bars    the health and power bars as plain flat blocks of color
--   Dark health  health dark where you have it and bright where it's missing
--   Hide art     the frame's ornate border off, with a plain black block behind the bars
--   Square portrait, and sliders for the width and height of the health and power bars
--
-- The game redraws its bars as it likes (a new target, a form with another power), so each bar is
-- watched and put back the way this wants it.

local _, DanTools = ...
local plain = DanTools.plain

local WHITE = "Interface\\Buttons\\WHITE8x8"
local ROOTS = { "PlayerFrame", "TargetFrame", "TargetFrameToT", "PetFrame", "FocusFrame" }
local UNITS = { PlayerFrame = "player", TargetFrame = "target", TargetFrameToT = "targettarget", PetFrame = "pet", FocusFrame = "focus" }
-- the border art, by the names it has gone by
local ART = {
	PlayerFrame = { { "PlayerFrameContainer", "FrameTexture" }, { "PlayerFrameContainer", "AlternatePowerFrameTexture" } },
	TargetFrame = { { "TargetFrameContainer", "FrameTexture" } },
	FocusFrame = { { "TargetFrameContainer", "FrameTexture" } },
	TargetFrameToT = { { "FrameTexture" } },
}
local ART_GLOBAL = { PlayerFrame = "PlayerFrameTexture", TargetFrame = "TargetFrameTextureFrameTexture", PetFrame = "PetFrameTexture" }

local tool = DanTools:AddTool({
	key = "framestyle",
	name = "Frame Style",
	desc = "Blockier player and target frames",
	startOff = true,
	-- all drawn by this tool on its own page, grouped by what they change
	options = {
		{ key = "flat", own = true, default = true },
		{ key = "classColor", own = true, default = false },
		{ key = "typeColor", own = true, default = true },
		{ key = "healthColor", own = true, type = "color", default = { 0.1, 0.8, 0.1, 1 } },
		{ key = "lostColor", own = true, type = "color", default = { 0, 0, 0, 0.6 } },
		{ key = "powerColor", own = true, type = "color", default = { 0.1, 0.25, 0.95, 1 } },
		{ key = "spentColor", own = true, type = "color", default = { 0, 0, 0, 0.6 } },
		{ key = "art", own = true, default = false },
		{ key = "square", own = true, default = false },
		{ key = "level", own = true, default = false },
		{ key = "autoPort", own = true, default = false },
		{ key = "pNameColor", own = true, type = "color", default = { 0, 0, 0, 0.85 } },
		{ key = "tNameColor", own = true, type = "color", default = { 0, 0, 0, 0.85 } },
	},
})

-- { key, label, low, high }: the sliders, one set for the player frame ("p" before the key) and one
-- for the target frame ("t")
local SIZES = {
	{ "HealthW", "Health width", 60, 320 },
	{ "HealthH", "Health height", 6, 70 },
	{ "PowerW", "Power width", 60, 320 },
	{ "PowerH", "Power height", 4, 50 },
	{ "PortSize", "Portrait size", 20, 140 },
	{ "PortX", "Portrait X", -100, 100 },
	{ "PortY", "Portrait Y", -100, 100 },
	{ "NameSize", "Name size", 6, 24 },
	{ "NameH", "Name height", 8, 40 },
	{ "NameY", "Name offset", -20, 20 },
}
local PREFIX = { PlayerFrame = "p", TargetFrame = "t" }
local NAME_BACKS = { "Game", "None", "Color" }

-- The game rounds its bars and portraits off with masks: taken off for a square edge, kept to put back.
local function unmask(texture, kept)
	if not texture or not texture.GetNumMaskTextures then return end
	for i = texture:GetNumMaskTextures(), 1, -1 do
		local mask = texture:GetMaskTexture(i)
		if mask then
			kept[#kept + 1] = mask
			texture:RemoveMaskTexture(mask)
		end
	end
end

local function remask(texture, kept)
	if not texture or not texture.AddMaskTexture then return end
	for i = #kept, 1, -1 do
		pcall(texture.AddMaskTexture, texture, kept[i])
		kept[i] = nil
	end
end

local druidMana -- below
local styled = {} -- bar -> { kind, unit, texture or atlas it had, the bright block behind it }
local busy

local function powerColor(unit)
	local index, token = UnitPowerType(unit)
	index, token = plain(index), plain(token)
	local c = PowerBarColor and (token and PowerBarColor[token] or index and PowerBarColor[index])
	if c and c.r then return c.r, c.g, c.b end
	return 0.1, 0.25, 0.95
end

-- Health in the color picked, or the class's where that is asked for and the unit is a player.
local function healthColor(unit)
	local db = tool.db
	if db.classColor and unit and UnitExists(unit) and UnitIsPlayer(unit) then
		local _, class = UnitClass(unit)
		local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
		if c then return c.r, c.g, c.b end
	end
	local c = db.healthColor or { 0.1, 0.8, 0.1 }
	return c[1], c[2], c[3]
end

local function paint(bar)
	local s = styled[bar]
	if not s or busy then return end
	local db = tool.db
	local on = db.enabled
	busy = true
	local texture = bar:GetStatusBarTexture()
	local typed
	if on and db.flat then
		pcall(bar.SetStatusBarTexture, bar, WHITE)
		texture = bar:GetStatusBarTexture()
		if texture then
			-- the game trims its bars to rounded slots with masks: off, for square blocks. The health
			-- bar is taller than its slot under the mask, which is why its height is set below.
			unmask(texture, s.masks)
			if s.kind == "health" then
				texture:SetVertexColor(healthColor(s.unit))
			elseif s.kind == "mana" then
				texture:SetVertexColor(0.1, 0.25, 0.95)
			elseif db.typeColor == false and db.powerColor then
				texture:SetVertexColor(db.powerColor[1], db.powerColor[2], db.powerColor[3])
			else
				-- by type, the spent part too: one of the pair bright and the other its dark shade,
				-- dark on bright for high contrast
				local r, g, b = powerColor(s.unit)
				if db.contrast then
					texture:SetVertexColor(r * 0.18, g * 0.18, b * 0.18)
					-- a color dim to the eye (mana's blue) is lifted toward white, to stand off its dark shade
					if 0.3 * r + 0.59 * g + 0.11 * b < 0.35 then
						r, g, b = r + (1 - r) * 0.45, g + (1 - g) * 0.45, b + (1 - b) * 0.45
					end
					typed = { r, g, b, 1 }
				else
					texture:SetVertexColor(r, g, b)
					typed = { r * 0.22, g * 0.22, b * 0.22, 0.9 }
				end
			end
		end
	end
	-- the block that shows through where health is missing, or power spent
	local c = on and db.flat and (s.kind == "health" and db.lostColor or s.kind == "power" and (typed or db.spentColor)) or nil
	if c and not s.back then
		-- over the black block behind the bars, under the game's incoming heal (background, 1)
		s.back = bar:CreateTexture(nil, "BACKGROUND", nil, -7)
		s.back:SetAllPoints(bar)
	end
	if s.back then
		if c then s.back:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end
		s.back:SetShown(c and true or false)
	end
	busy = false
end

local function watch(bar, kind, unit)
	if not bar or styled[bar] or not bar.GetStatusBarTexture then return end
	local texture = bar:GetStatusBarTexture()
	styled[bar] = { kind = kind, unit = unit, masks = {}, atlas = texture and texture.GetAtlas and texture:GetAtlas(), file = texture and texture:GetTexture() }
	hooksecurefunc(bar, "SetStatusBarTexture", function() paint(bar) end)
	hooksecurefunc(bar, "SetStatusBarColor", function() paint(bar) end)
	if bar.SetStatusBarAtlas then hooksecurefunc(bar, "SetStatusBarAtlas", function() paint(bar) end) end
end

-- Back to how the game drew it. A reload does this for certain.
local function restore(bar)
	local s = styled[bar]
	busy = true
	if s.atlas and bar.SetStatusBarAtlas then
		pcall(bar.SetStatusBarAtlas, bar, s.atlas)
	elseif s.atlas or s.file then
		pcall(bar.SetStatusBarTexture, bar, s.atlas or s.file)
	end
	local texture = bar:GetStatusBarTexture()
	if texture then
		texture:SetVertexColor(1, 1, 1)
		remask(texture, s.masks)
	end
	if s.back then s.back:Hide() end
	busy = false
end

local backs = {} -- root name -> the black block behind its bars

local function art(name, root)
	local hide = tool.db.enabled and tool.db.art
	local found = {}
	for _, path in ipairs(ART[name] or {}) do
		local region = root
		for _, key in ipairs(path) do region = region and region[key] end
		if region and region.SetAlpha then found[#found + 1] = region end
	end
	local global = ART_GLOBAL[name] and _G[ART_GLOBAL[name]]
	if global and global.SetAlpha then found[#found + 1] = global end
	for _, region in ipairs(found) do region:SetAlpha(hide and 0 or 1) end

	local health, power = root.healthbar, root.manabar
	if hide and #found > 0 and health and power and not backs[name] then
		local back = health:CreateTexture(nil, "BACKGROUND", nil, -8)
		back:SetColorTexture(0, 0, 0, 0.85)
		back:SetPoint("TOPLEFT", health, "TOPLEFT", -2, 2)
		back:SetPoint("BOTTOMRIGHT", power, "BOTTOMRIGHT", 2, -2)
		backs[name] = back
	end
	if backs[name] then backs[name]:SetShown(hide and #found > 0) end
end

local function points(region)
	local list = {}
	for i = 1, region:GetNumPoints() do list[i] = { region:GetPoint(i) } end
	return list
end

local function repoint(region, list)
	region:ClearAllPoints()
	for _, p in ipairs(list) do region:SetPoint(p[1], p[2], p[3], p[4], p[5]) end
end

-- The same points, moved up by y.
local function lifted(list, y, x)
	local out = {}
	for i, p in ipairs(list) do out[i] = { p[1], p[2], p[3], (p[4] or 0) + (x or 0), (p[5] or 0) + y } end
	return out
end

local nameStrip -- below
local sizes = {} -- root name -> how the game had its bars, portrait and name
local waiting

local function round(n) return math.floor(n + 0.5) end

-- Where the sliders start: what the game shows. Its health bar runs on under the power bar (a mask
-- hides the rest), so health's height is taken down to where the power bar begins.
local function defaults(name, s)
	local db, p = tool.db, PREFIX[name]
	if db[p .. "NameY"] == nil then db[p .. "NameY"] = 3 end
	if db[p .. "PortSize"] == nil then -- one size now, where there were a width and a height
		db[p .. "PortSize"] = db[p .. "PortW"] or round(s.portW or 60)
		db[p .. "PortX"], db[p .. "PortY"] = 0, 0
		db[p .. "PortW"], db[p .. "PortH"] = nil, nil
	end
	if db[p .. "HealthW"] then return end
	if p == "t" and db.pHealthW then -- the target starts as the player is
		for _, key in ipairs({ "HealthW", "HealthH", "PowerW", "PowerH" }) do db["t" .. key] = db["p" .. key] end
	elseif db.healthW then -- from when one set of sliders did for both
		db[p .. "HealthW"], db[p .. "HealthH"], db[p .. "PowerW"], db[p .. "PowerH"] = db.healthW, db.healthH, db.powerW, db.powerH
	else
		local shown = s.top and s.next and s.top - s.next - 1
		if not shown or shown < 4 or shown > s.hh then shown = s.hh end
		db[p .. "HealthW"], db[p .. "HealthH"] = round(s.hw), round(shown)
		db[p .. "PowerW"], db[p .. "PowerH"] = round(s.hw), round(s.ph)
	end
	db[p .. "NameSize"], db[p .. "NameH"] = round(s.fontSize or 10), 16
	db[p .. "NameBack"] = "Game"
end

local function measure(name, root)
	local s = sizes[name]
	if s then return s end
	local health, power = root.healthbar, root.manabar
	s = { hw = health:GetWidth(), hh = health:GetHeight(), pw = power:GetWidth(), ph = power:GetHeight(),
		hp = points(health), pp = points(power), top = health:GetTop(), next = power:GetTop() }
	-- health sits in a box with its numbers: the box is what gets sized, so the numbers keep to its edges
	local box = health:GetParent()
	if not (box and box.HealthBarMask and box ~= root) then box = nil end
	local outer = box or health
	local parent = outer:GetParent()
	local left, top, pl, pt = health:GetLeft(), health:GetTop(), parent and parent:GetLeft(), parent and parent:GetTop()
	if not (left and top and pl and pt) then return nil end -- not laid out yet: next time
	-- the bar can run on up under the name, where a mask hid it: it starts below the name
	local under = root.name and root.name.GetBottom and root.name:GetBottom()
	if under and under < top and under > top - s.hh then top = under - 2 end
	s.box, s.boxParent, s.bx, s.by = box, parent, left - pl, top - pt
	if box then s.bp, s.bw, s.bh = points(box), box:GetWidth(), box:GetHeight() end
	local portrait = root.portrait or root.Portrait
	if portrait and portrait.GetWidth then
		s.portW, s.portH = portrait:GetWidth(), portrait:GetHeight()
		s.portPoints = points(portrait)
		s.portCX, s.portCY = portrait:GetCenter()
	end
	local label = root.name
	if label and label.GetFont then
		s.font, s.fontSize, s.fontFlags = label:GetFont()
		s.namePoints = points(label)
		local strip = nameStrip(root)
		if strip and strip.GetNumPoints then s.stripPoints = points(strip) end
	end
	-- what each slider goes back to
	local shown = s.top and s.next and s.top - s.next - 1
	if not shown or shown < 4 or shown > s.hh then shown = s.hh end
	s.def = { HealthW = round(s.hw), HealthH = round(shown), PowerW = round(s.hw), PowerH = round(s.ph),
		PortSize = round(s.portW or 60), PortX = 0, PortY = 0, NameSize = round(s.fontSize or 10), NameH = 16, NameY = 3 }
	sizes[name] = s
	defaults(name, s)
	return s
end

-- The frame answers the mouse over its own old outline only: stretched to take in the bars wherever
-- they now reach, so a hover or a click on them counts.
local function reach(root, s, on, a, b)
	if not root.GetHitRectInsets then return end
	s.insets = s.insets or { root:GetHitRectInsets() }
	if not on then
		root:SetHitRectInsets(s.insets[1], s.insets[2], s.insets[3], s.insets[4])
		return
	end
	local L, R, T, B = root:GetLeft(), root:GetRight(), root:GetTop(), root:GetBottom()
	if not (L and R and T and B) then return end
	local l, r, t, bt = L + s.insets[1], R - s.insets[2], T - s.insets[3], B + s.insets[4]
	for _, bar in ipairs({ a, b }) do
		local bl, br, btop, bb = bar:GetLeft(), bar:GetRight(), bar:GetTop(), bar:GetBottom()
		if bl and br and btop and bb then
			l, r, t, bt = math.min(l, bl), math.max(r, br), math.max(t, btop), math.min(bt, bb)
		end
	end
	root:SetHitRectInsets(l - L, R - r, T - t, bt - B)
end

-- The two bars at the sizes asked for: health where the game put it, power right under it.
local function resize(name, root)
	local health, power = root.healthbar, root.manabar
	local p = PREFIX[name]
	if not health or not power or not p then return end
	if InCombatLockdown() then
		waiting = true
		return
	end
	local db = tool.db
	local s = measure(name, root)
	if not s then return end
	if db.enabled then
		local outer = s.box or health
		outer:ClearAllPoints()
		outer:SetPoint("TOPLEFT", s.boxParent, "TOPLEFT", s.bx, s.by)
		if s.box then
			health:ClearAllPoints()
			health:SetAllPoints(s.box)
		end
		outer:SetSize(db[p .. "HealthW"], db[p .. "HealthH"])
		power:ClearAllPoints()
		power:SetPoint("TOPLEFT", outer, "BOTTOMLEFT", 0, -1)
		power:SetSize(db[p .. "PowerW"], db[p .. "PowerH"])
		s.changed = true
		local okReach, errReach = pcall(reach, root, s, true, outer, power)
		DanTools.reachLog = DanTools.reachLog or {}
		DanTools.reachLog[name] = tostring(okReach) .. " " .. tostring(errReach)
	elseif s.changed then
		if s.box then
			repoint(s.box, s.bp)
			s.box:SetSize(s.bw, s.bh)
		end
		repoint(health, s.hp)
		if not s.box then health:SetSize(s.hw, s.hh) end
		repoint(power, s.pp)
		power:SetSize(s.pw, s.ph)
		s.changed = nil
		pcall(reach, root, s, false)
	end
end

-- The target's target and the pet: the power bar runs on under the portrait, so it is cut to the
-- health bar's width and sat under it, and the portrait can sit against the two bars as the big frames' do.
local smalls = {}
local function small(name, root)
	if name ~= "TargetFrameToT" and name ~= "PetFrame" then return end
	local health, power = root.healthbar, root.manabar
	local portrait = root.portrait or root.Portrait
	if not health or not power then return end
	if InCombatLockdown() then
		waiting = true
		return
	end
	local db = tool.db
	local s = smalls[name]
	if not s then
		local hw, hh, pw, ph = health:GetWidth(), health:GetHeight(), power:GetWidth(), power:GetHeight()
		if not hw or hw <= 0 or not ph or ph <= 0 then return end
		s = { hw = hw, hh = hh, pw = pw, ph = ph, pp = points(power) }
		local label = root.name or root.Name
		if label and label.GetNumPoints then s.label, s.namePoints, s.nameW = label, points(label), label:GetWidth() end
		if label and label.GetFont then
			s.font, s.fontSize, s.fontFlags = label:GetFont()
			if s.fontSize then s.fontSize = round(s.fontSize) end
		end
		if portrait and portrait.GetNumPoints then
			s.portPoints, s.portW, s.portH = points(portrait), portrait:GetWidth(), portrait:GetHeight()
		end
		smalls[name] = s
	end
	-- the name's text size: the target's target has a slider of its own
	if s.label and s.font and s.fontSize and name == "TargetFrameToT" then
		if db.oNameSize == nil then db.oNameSize = s.fontSize end
		s.label:SetFont(s.font, db.enabled and db.oNameSize or s.fontSize, s.fontFlags)
	end
	if db.enabled and db.flat then
		power:ClearAllPoints()
		power:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, -1)
		power:SetSize(s.hw, s.ph)
		if s.label then -- the name hung off parts that have moved: over the health bar, where it can't be lost
			s.label:ClearAllPoints()
			s.label:SetPoint("BOTTOMLEFT", health, "TOPLEFT", 0, 2)
			s.label:SetWidth(s.hw)
			s.label:SetAlpha(1)
			s.label:Show()
		end
		s.changed = true
	elseif s.changed then
		repoint(power, s.pp)
		power:SetSize(s.pw, s.ph)
		if s.label then
			repoint(s.label, s.namePoints)
			if s.nameW and s.nameW > 0 then s.label:SetWidth(s.nameW) end
		end
		s.changed = nil
	end
	if not s.portPoints then return end
	if db.enabled and db.flat and db.autoPort then
		local size = s.hh + 1 + s.ph
		portrait:ClearAllPoints()
		portrait:SetPoint("TOPRIGHT", health, "TOPLEFT", -2, 0)
		portrait:SetSize(size, size)
		s.portChanged = true
	elseif s.portChanged then
		repoint(portrait, s.portPoints)
		portrait:SetSize(s.portW, s.portH)
		s.portChanged = nil
	end
end

-- The strip the game colors behind a target's name, by the names it has gone by.
function nameStrip(root)
	local content = root.TargetFrameContent and root.TargetFrameContent.TargetFrameContentMain
	return content and content.ReputationColor or root == _G.TargetFrame and _G.TargetFrameNameBackground or nil
end

local nameBacks = {} -- root name -> this tool's own block behind the name

-- The name: its text size, and what is behind it: the game's strip, nothing, or a black block of
-- your own height, sat on top of the health bar.
local function nameBar(name, root)
	local p, label, health = PREFIX[name], root.name, root.healthbar
	local s = sizes[name]
	if not p or not label or not health or not s or not s.font then return end
	local db = tool.db
	if db[p .. "NameBack"] == "Black" then db[p .. "NameBack"] = "Color" end
	local mode = db.enabled and db[p .. "NameBack"] or "Game"
	label:SetFont(s.font, db.enabled and db[p .. "NameSize"] or s.fontSize, s.fontFlags)
	local strip = nameStrip(root)
	if strip then strip:SetAlpha(mode == "Game" and 1 or 0) end
	local lift = db.enabled and db[p .. "NameY"] or 0
	if mode == "Game" then
		repoint(label, lifted(s.namePoints, lift))
		if strip and s.stripPoints then repoint(strip, lifted(s.stripPoints, lift)) end
		if nameBacks[name] then nameBacks[name]:Hide() end
		return
	end
	local back = nameBacks[name]
	if not back then
		back = health:CreateTexture(nil, "BACKGROUND", nil, -7)
		nameBacks[name] = back
	end
	local c = db[p .. "NameColor"] or { 0, 0, 0, 0.85 }
	back:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
	back:ClearAllPoints()
	back:SetPoint("BOTTOMLEFT", health, "TOPLEFT", 0, 1 + lift)
	back:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", 0, 1 + lift)
	back:SetHeight(db[p .. "NameH"])
	back:Show()
	back:SetAlpha(mode == "Color" and 1 or 0) -- unseen, it still holds the name's place
	label:ClearAllPoints()
	label:SetPoint("LEFT", back, "LEFT", 4, 0)
	label:SetPoint("RIGHT", back, "RIGHT", -4, 0)
	s.nameMoved = true
end

-- The game's glows round a portrait (in combat, resting) are cut for its own round one: kept unseen
-- while the portrait is another size or shape, however often the game fades them back in.
local muted, muteHooked = {}, {}
local function mute(texture, on)
	if not texture or not texture.SetAlpha then return end
	if on and not muteHooked[texture] then
		muteHooked[texture] = true
		hooksecurefunc(texture, "SetAlpha", function(self, alpha)
			if muted[self] and alpha ~= 0 then self:SetAlpha(0) end
		end)
	end
	if on then
		muted[texture] = true
		texture:SetAlpha(0)
	elseif muted[texture] then
		muted[texture] = nil
		texture:SetAlpha(1)
	end
end

local function portraitSize(name, root)
	local p, s = PREFIX[name], sizes[name]
	local portrait = root.portrait or root.Portrait
	if not p or not s or not s.portW or not portrait or not portrait.SetSize then return end
	local db = tool.db
	local box = root.PlayerFrameContainer or root.TargetFrameContainer
	local size = db[p .. "PortSize"] or round(s.portW)
	local x, y = db[p .. "PortX"] or 0, db[p .. "PortY"] or 0
	local fit = db.enabled and db.autoPort and db[p .. "HealthH"] and db[p .. "PowerH"]
	if fit then
		-- as tall as the two bars together, and hard against them: outside the player's, and the target's
		size = db[p .. "HealthH"] + 1 + db[p .. "PowerH"]
		local outer = s.box or root.healthbar
		portrait:ClearAllPoints()
		if name == "PlayerFrame" then
			portrait:SetPoint("TOPRIGHT", outer, "TOPLEFT", -2, 0)
		else
			portrait:SetPoint("TOPLEFT", outer, "TOPRIGHT", 2, 0)
		end
		portrait:SetSize(size, size)
		s.portChanged = true
		-- how far that took it, for the level number and the badge to follow
		local cx, cy = portrait:GetCenter()
		if cx and cy and s.portCX and s.portCY then x, y = cx - s.portCX, cy - s.portCY else x, y = 0, 0 end
	elseif db.enabled then
		-- it grows and shrinks about its middle, then moves by the two offsets
		local slack = (s.portW - size) / 2
		if s.portPoints and #s.portPoints > 0 then
			local first = s.portPoints[1]
			local dx = first[1]:find("LEFT") and slack or first[1]:find("RIGHT") and -slack or 0
			local dy = first[1]:find("TOP") and -slack or first[1]:find("BOTTOM") and slack or 0
			repoint(portrait, lifted({ first }, y + dy, x + dx))
		end
		portrait:SetSize(size, size)
		s.portChanged = true
	elseif s.portChanged then
		if s.portPoints then repoint(portrait, s.portPoints) end
		portrait:SetSize(s.portW, s.portH)
		s.portChanged = nil
	end
	local odd = db.enabled and (fit or db.square or db.art or size ~= round(s.portW) or x ~= 0 or y ~= 0) or false
	-- the ring round the level number
	local content = root.PlayerFrameContent and root.PlayerFrameContent.PlayerFrameContentMain
		or root.TargetFrameContent and root.TargetFrameContent.TargetFrameContentMain
	mute(content and content.LevelBackgroundCircle, db.enabled and db.level or false)

	-- the level number and the faction badge ride with the portrait, tucked in as it shrinks
	local extra = root.PlayerFrameContent and root.PlayerFrameContent.PlayerFrameContentContextual
		or root.TargetFrameContent and root.TargetFrameContent.TargetFrameContentContextual
	if not s.riders then
		s.riders = {}
		local list = {}
		if content then
			list[#list + 1] = content.LevelBackgroundCircle
			list[#list + 1] = content.LevelText
			list[#list + 1] = content.PvpBackgroundIcon
		end
		if extra then
			list[#list + 1] = extra.PvpBackgroundIcon
			list[#list + 1] = extra.PVPIcon
			list[#list + 1] = extra.PvpIcon
			list[#list + 1] = extra.HighLevelTexture
		end
		if name == "PlayerFrame" then list[#list + 1] = _G.PlayerLevelText end
		local riding = {}
		for _, region in ipairs(list) do riding[region] = true end
		for _, region in ipairs(list) do
			if region.GetNumPoints and region:GetNumPoints() > 0 then
				-- one hung on another of these (the number, on its ring) is carried by it already
				local _, hungOn = region:GetPoint(1)
				if not riding[hungOn] then s.riders[#s.riders + 1] = { region, points(region) } end
			end
		end
	end
	local tuck = db.enabled and (s.portW - size) / 2 * 0.7 or 0
	local side = name == "PlayerFrame" and 1 or -1 -- the player's sit to the left of the portrait, the target's to the right
	for _, rider in ipairs(s.riders) do
		if db.enabled then
			pcall(repoint, rider[1], lifted(rider[2], y + tuck, x + side * tuck))
			rider.moved = true
		elseif rider.moved then
			pcall(repoint, rider[1], rider[2])
			rider.moved = nil
		end
	end

	-- elite and rare: the game's dragon is cut for its own round portrait, so on any other an edge
	-- of this tool's own goes round the portrait: gold for elite, silver for rare
	if name == "TargetFrame" then
		mute(box and box.BossPortraitFrameTexture, odd)
		local kind = odd and UnitExists("target") and UnitClassification("target") or nil
		local color = (kind == "elite" or kind == "worldboss") and { 1, 0.8, 0.1 }
			or (kind == "rare" or kind == "rareelite") and { 0.8, 0.85, 0.9 } or nil
		if color and not s.edges then
			s.edges = {}
			for i = 1, 4 do s.edges[i] = box:CreateTexture(nil, "OVERLAY") end
			local t, b, l, r = s.edges[1], s.edges[2], s.edges[3], s.edges[4]
			t:SetPoint("BOTTOMLEFT", portrait, "TOPLEFT", -2, 0)
			t:SetPoint("BOTTOMRIGHT", portrait, "TOPRIGHT", 2, 0)
			t:SetHeight(2)
			b:SetPoint("TOPLEFT", portrait, "BOTTOMLEFT", -2, 0)
			b:SetPoint("TOPRIGHT", portrait, "BOTTOMRIGHT", 2, 0)
			b:SetHeight(2)
			l:SetPoint("TOPRIGHT", portrait, "TOPLEFT", 0, 0)
			l:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMLEFT", 0, 0)
			l:SetWidth(2)
			r:SetPoint("TOPLEFT", portrait, "TOPRIGHT", 0, 0)
			r:SetPoint("BOTTOMLEFT", portrait, "BOTTOMRIGHT", 0, 0)
			r:SetWidth(2)
		end
		for _, edge in ipairs(s.edges or {}) do
			if color then edge:SetColorTexture(color[1], color[2], color[3]) end
			edge:SetShown(color and true or false)
		end
	end
	local main = root.PlayerFrameContent and root.PlayerFrameContent.PlayerFrameContentMain
	mute(box and (box.FrameFlash or box.Flash), odd)
	mute(main and main.StatusTexture, odd)
	-- the damage numbers over the portrait, kept to its size
	local hits = main and main.HitIndicator
	if hits and hits.SetScale then
		local scale = db.enabled and size / math.max(s.portW, 1) or 1
		pcall(hits.SetScale, hits, math.max(0.4, math.min(1, scale)))
	end
end

local portraits = {} -- root name -> the masks its portrait had

local function square(name, root)
	local portrait = root.portrait or root.Portrait
	if not portrait or not portrait.SetTexCoord then return end
	local on = tool.db.enabled and tool.db.square
	if on then
		portraits[name] = portraits[name] or {}
		unmask(portrait, portraits[name])
		portrait:SetTexCoord(0.15, 0.85, 0.15, 0.85) -- the square that fits inside the round picture
	elseif portraits[name] then
		remask(portrait, portraits[name])
		portrait:SetTexCoord(0, 1, 0, 1)
		portraits[name] = nil
	end
end

-- A druid's mana while a form shows another power: the game's bar for it is ornate, so it is hidden
-- and a flat one of this tool's own sits under the power bar, there whenever the game's would be.
local ownMana
local manaHooked = {}
function druidMana()
	local power = _G.PlayerFrame and _G.PlayerFrame.manabar
	if not power then return end
	local on = tool.db.enabled and tool.db.flat
	local games, shown = {}, false
	games[#games + 1] = _G.PlayerFrameAlternateManaBar
	games[#games + 1] = _G.PlayerFrame.activeAlternatePowerBar
	games[#games + 1] = _G.AlternatePowerBar
	for _, bar in ipairs(games) do
		if not manaHooked[bar] and bar.HookScript then
			manaHooked[bar] = true
			bar:HookScript("OnShow", function() C_Timer.After(0, druidMana) end)
			bar:HookScript("OnHide", function() C_Timer.After(0, druidMana) end)
		end
		pcall(bar.SetAlpha, bar, on and 0 or 1)
		if bar:IsShown() then shown = true end
	end
	if #games == 0 then -- no bar of the game's found: by the form itself
		local _, class = UnitClass("player")
		shown = class == "DRUID" and UnitPowerType("player") ~= 0
	end
	if not on then
		if ownMana then ownMana:Hide() end
		return
	end
	if not ownMana then
		ownMana = CreateFrame("StatusBar", nil, power)
		ownMana:SetStatusBarTexture(WHITE)
		ownMana:SetStatusBarColor(0.1, 0.25, 0.95)
		ownMana.back = ownMana:CreateTexture(nil, "BACKGROUND")
		ownMana.back:SetAllPoints()
		ownMana.back:SetColorTexture(0, 0, 0, 0.85)
		ownMana.text = ownMana:CreateFontString(nil, "OVERLAY", "TextStatusBarText")
		ownMana.text:SetPoint("RIGHT", -2, 0)
	end
	ownMana:ClearAllPoints()
	ownMana:SetPoint("TOPLEFT", power, "BOTTOMLEFT", 0, -1)
	ownMana:SetPoint("TOPRIGHT", power, "BOTTOMRIGHT", 0, -1)
	ownMana:SetHeight(math.max(power:GetHeight(), 6))
	local show = shown
	ownMana:SetShown(show)
	if show then
		pcall(ownMana.SetMinMaxValues, ownMana, 0, UnitPowerMax("player", 0))
		pcall(ownMana.SetValue, ownMana, UnitPower("player", 0))
		if not pcall(ownMana.text.SetFormattedText, ownMana.text, "%d", UnitPower("player", 0)) then ownMana.text:SetText("") end
	end
end

-- The strip that shows power just spent, sliding away: the game draws it rounded and shorter than a
-- flat bar, so it is made a flat block of the bar's own height. Its glows go: flat, they'd be white.
local function feedback(power, health)
	if not (tool.db.enabled and tool.db.flat) then return end
	-- the same for health just lost: a red bar of the game's that drains away, kept to its old slot
	local lost = health and health.AnimatedLossBar
	if lost and lost.SetStatusBarTexture then
		lost:ClearAllPoints()
		lost:SetAllPoints(health)
		lost:SetStatusBarTexture(WHITE)
		lost:SetStatusBarColor(0.8, 0.1, 0.1)
		unmask(lost:GetStatusBarTexture(), {})
	end
	-- incoming heals and shields: cut to the old slot by its mask, and green on green over a flat bar
	for _, key in ipairs({ "MyHealPredictionBar", "OtherHealPredictionBar", "TotalAbsorbBar", "HealAbsorbBar" }) do
		local fill = health and health[key] and health[key].Fill
		if fill and fill.SetVertexColor then
			if key == "MyHealPredictionBar" or key == "OtherHealPredictionBar" then
				fill:SetTexture(WHITE)
				fill:SetVertexColor(0.8, 1, 0.9, key == "MyHealPredictionBar" and 0.9 or 0.6)
			end
		end
	end
	local fb = power and power.FeedbackFrame
	if not fb then return end
	-- the strip is placed by the size of the frame it lives in, which the game keeps at the old slot
	fb:ClearAllPoints()
	fb:SetAllPoints(power)
	local strip = fb.BarTexture
	if strip and strip.SetTexture then
		strip:SetTexture(WHITE)
		strip:SetHeight(power:GetHeight())
		unmask(strip, {})
	end
	for _, key in ipairs({ "LossGlowTexture", "GainGlowTexture" }) do
		if fb[key] and fb[key].SetAlpha then fb[key]:SetAlpha(0) end
	end
end

-- Incoming heals: the game's own strip is cut to the old bar's shape, so it is hidden and one of this
-- tool's own runs on from the end of the health fill, the bar's full height, stopping at the bar's end.
local healBars = {}

local function healRead(name)
	local h = healBars[name]
	if not h or not h:IsShown() then return end
	local unit = UNITS[name]
	if not UnitExists(unit) then
		h.bar:SetValue(0)
		return
	end
	pcall(h.bar.SetMinMaxValues, h.bar, 0, UnitHealthMax(unit))
	local ok, amount = pcall(UnitGetIncomingHeals, unit)
	if not ok or type(amount) ~= "number" then amount = 0 end
	pcall(h.bar.SetValue, h.bar, amount)
end

local function heals(name, root)
	local health = root.healthbar
	if not health or not PREFIX[name] then return end
	local on = tool.db.enabled and tool.db.flat and UnitGetIncomingHeals and true or false
	local h = healBars[name]
	if on and not h then
		h = CreateFrame("Frame", nil, health)
		h:SetAllPoints(health)
		h:SetClipsChildren(true)
		h:SetFrameLevel(health:GetFrameLevel())
		h.bar = CreateFrame("StatusBar", nil, h)
		h.bar:SetStatusBarTexture(WHITE)
		h.bar:SetStatusBarColor(0.8, 1, 0.9, 0.85)
		h.bar:SetFrameLevel(health:GetFrameLevel())
		healBars[name] = h
	end
	for _, key in ipairs({ "MyHealPredictionBar", "OtherHealPredictionBar" }) do
		local fill = health[key] and health[key].Fill
		if fill and (on or h) then fill:SetAlpha(on and 0 or 1) end
	end
	if not h then return end
	h:SetShown(on)
	if on then
		local fill = health:GetStatusBarTexture()
		h.bar:ClearAllPoints()
		h.bar:SetPoint("TOPLEFT", fill, "TOPRIGHT")
		h.bar:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT")
		h.bar:SetWidth(math.max(health:GetWidth(), 1))
		healRead(name)
	end
end

local function apply()
	local on = tool.db.enabled
	if tool.db.dark ~= nil then -- from when dark health was one switch: now it is the high contrast colors
		if tool.db.dark then tool.db.healthColor, tool.db.lostColor = { 0.04, 0.15, 0.04, 1 }, { 0.2, 0.75, 0.1, 1 } end
		tool.db.dark = nil
	end
	for _, name in ipairs(ROOTS) do
		local root = _G[name]
		if root then
			local unit = UNITS[name]
			local health = root.healthbar or name == "PlayerFrame" and PlayerFrame_GetHealthBar and PlayerFrame_GetHealthBar()
			local power = root.manabar or name == "PlayerFrame" and PlayerFrame_GetManaBar and PlayerFrame_GetManaBar()
			if on then
				watch(health, "health", unit)
				watch(power, "power", unit)
			end
			pcall(art, name, root)
			pcall(resize, name, root)
			pcall(small, name, root)
			if name == "PetFrame" then -- its glows are cut for the round frame
				local odd = on and (tool.db.art or tool.db.square or tool.db.flat and tool.db.autoPort) or false
				mute(_G.PetFrameFlash, odd)
				mute(_G.PetAttackModeTexture, odd)
			end
			pcall(feedback, power, health)
			pcall(heals, name, root)
			pcall(square, name, root)
			pcall(portraitSize, name, root)
			pcall(nameBar, name, root)
		end
	end
	druidMana()
	for bar in pairs(styled) do
		if on and tool.db.flat then
			restore(bar) -- from clean, so a switched-off option leaves nothing behind
			paint(bar)
		else
			restore(bar)
		end
	end
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, unit)
	if event == "UNIT_DISPLAYPOWER" then
		for bar, s in pairs(styled) do
			if s.kind == "power" and s.unit == unit then paint(bar) end
		end
		if unit == "player" then C_Timer.After(0, apply) end -- a form's extra mana bar turns up now
	elseif event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" then
		if unit == "player" and ownMana and ownMana:IsShown() then druidMana() end
	elseif event == "UNIT_HEAL_PREDICTION" or event == "UNIT_MAXHEALTH" then
		if unit == "player" then pcall(healRead, "PlayerFrame") end
		pcall(healRead, "TargetFrame") -- whoever it was for: the target may be that unit under another name
	elseif event == "PLAYER_REGEN_ENABLED" then
		if waiting then
			waiting = nil
			apply()
		end
	else
		apply()
	end
end)

-- The settings page, in three groups: the bars, the portrait, the name. Each group has its switches
-- and colors first, then its sliders, the player frame's and the target frame's side by side. What
-- does nothing as things stand is greyed, and a slider moved off its start gets a button back.
local LAYOUT = {
	{ head = "Bars" },
	{ checks = { { "flat", "Flat bars" }, { "art", "Hide art" } } },
	{ checks = { { "classColor", "Class health" }, { "typeColor", "Power by type" } } },
	{ colors = { { "healthColor", "Health" }, { "lostColor", "Lost" }, { "powerColor", "Power" }, { "spentColor", "Spent" } } },
	{ presets = true },
	{ columns = true },
	{ "HealthW", "Health width" }, { "HealthH", "Health height" }, { "PowerW", "Power width" }, { "PowerH", "Power height" },
	{ head = "Portrait" },
	{ checks = { { "square", "Square" }, { "autoPort", "Fit to bars" }, { "level", "Hide level ring" } } },
	{ columns = true },
	{ "PortSize", "Size" }, { "PortX", "X" }, { "PortY", "Y" },
	{ head = "Name" },
	{ columns = true },
	{ pick = true }, { backColor = true }, { "NameSize", "Text size" }, { "NameY", "Offset" }, { "NameH", "Back height" },
	{ "NameSize", "Target's target", lone = "o" },
}
local pageRefresh

local function idle(p, key)
	local db = tool.db
	if key == "PortSize" or key == "PortX" or key == "PortY" then return db.autoPort and true or false end
	if key == "NameH" then return (db[p .. "NameBack"] or "Game") == "Game" end
	if key == "NameColor" then return (db[p .. "NameBack"] or "Game") ~= "Color" end
	if key == "healthColor" then return not db.flat or db.classColor and true or false end
	if key == "powerColor" then return not db.flat or db.typeColor ~= false end
	if key == "spentColor" then return not db.flat or db.typeColor ~= false end
	if key == "lostColor" or key == "classColor" or key == "typeColor" then return not db.flat end
	return false
end

local function colors(health, lost, power, spent, byType, contrast)
	local db = tool.db
	db.contrast = contrast or nil
	db.healthColor, db.lostColor, db.powerColor, db.spentColor, db.typeColor = health, lost, power, spent, byType
	apply()
	if pageRefresh then pageRefresh() end
end

function tool:BuildPreview(parent)
	local LABEL, WIDE, STEP = 96, 104, 24
	local COL = WIDE + 64
	local page = CreateFrame("Frame", nil, parent)
	page:SetSize(LABEL + 2 * COL, 6 + #LAYOUT * STEP)
	local widgets, range = {}, {}
	for _, def in ipairs(SIZES) do range[def[1]] = def end
	local function text(str, x, y, font)
		local fs = page:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
		fs:SetPoint("TOPLEFT", x, y)
		fs:SetText(str)
		return fs
	end
	local function refresh()
		for _, widget in ipairs(widgets) do widget.read() end
	end
	local function dim(widget, off, label)
		widget:SetAlpha(off and 0.3 or 1)
		if widget.SetEnabled then widget:SetEnabled(not off) else widget:EnableMouse(not off) end
		if label then label:SetAlpha(off and 0.3 or 1) end
	end

	local function checkBox(x, y, key, label)
		local box = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
		box:SetSize(22, 22)
		box:SetPoint("TOPLEFT", x, y + 3)
		local fs = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetPoint("LEFT", box, "RIGHT", 1, 0)
		fs:SetText(label)
		box:SetScript("OnClick", function(self)
			tool.db[key] = self:GetChecked() and true or false
			apply()
			refresh()
		end)
		box.read = function()
			box:SetChecked(tool.db[key] and true or false)
			dim(box, idle(nil, key), fs)
		end
		widgets[#widgets + 1] = box
	end

	local function colorBox(x, y, key, label, p, idleKey)
		local b = CreateFrame("Button", nil, page)
		b:SetSize(18, 18)
		b:SetPoint("TOPLEFT", x, y + 1)
		local edge = b:CreateTexture(nil, "BACKGROUND")
		edge:SetAllPoints()
		edge:SetColorTexture(1, 1, 1)
		local fill = b:CreateTexture(nil, "ARTWORK")
		fill:SetPoint("TOPLEFT", 1, -1)
		fill:SetPoint("BOTTOMRIGHT", -1, 1)
		local fs
		if label then
			fs = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetPoint("LEFT", b, "RIGHT", 4, 0)
			fs:SetText(label)
		end
		b.read = function()
			local c = tool.db[key] or { 0, 0, 0, 1 }
			fill:SetColorTexture(c[1], c[2], c[3])
			dim(b, idle(p, idleKey or key), fs)
		end
		b:SetScript("OnClick", function()
			local c = tool.db[key] or { 0, 0, 0, 1 }
			DanTools.PickColor(c[1], c[2], c[3], c[4] or 1, true, function(r, g, bl, a)
				tool.db[key] = { r, g, bl, a }
				apply()
				b.read()
			end)
		end)
		widgets[#widgets + 1] = b
	end

	local function slider(x, y, p, def)
		local key, low, high = p .. def[1], def[3], def[4]
		local function start()
			if p == "o" then return smalls.TargetFrameToT and smalls.TargetFrameToT.fontSize end
			local s = sizes[p == "p" and "PlayerFrame" or "TargetFrame"]
			return s and s.def and s.def[def[1]]
		end
		local s = CreateFrame("Slider", nil, page)
		s:SetOrientation("HORIZONTAL")
		s:SetSize(WIDE, 16)
		s:SetPoint("TOPLEFT", x, y)
		local track = s:CreateTexture(nil, "BACKGROUND")
		track:SetColorTexture(1, 1, 1, 0.3)
		track:SetPoint("LEFT")
		track:SetPoint("RIGHT")
		track:SetHeight(2)
		s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
		local thumb = s:GetThumbTexture()
		if thumb then thumb:SetSize(18, 18) end
		s:SetMinMaxValues(low, high)
		s:SetValueStep(1)
		if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
		s.value = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		s.value:SetPoint("LEFT", s, "RIGHT", 5, 0)
		local back = CreateFrame("Button", nil, page)
		back:SetSize(14, 14)
		back:SetPoint("LEFT", s, "RIGHT", 34, 0)
		back:SetNormalTexture("Interface\\Buttons\\UI-RefreshButton")
		back:SetHighlightTexture("Interface\\Buttons\\UI-RefreshButton", "ADD")
		local function mark()
			local off = idle(p, def[1])
			s:SetEnabled(not off)
			s:EnableMouseWheel(not off)
			s:SetAlpha(off and 0.3 or 1)
			s.value:SetAlpha(off and 0.3 or 1)
			local to = start()
			back:SetShown(not off and to ~= nil and tool.db[key] ~= nil and to ~= tool.db[key])
		end
		back:SetScript("OnClick", function()
			local to = start()
			if not to then return end
			tool.db[key] = to
			apply()
			refresh()
		end)
		s:SetScript("OnValueChanged", function(_, value)
			value = math.floor(value + 0.5)
			s.value:SetText(value)
			if s.reading or tool.db[key] == value then return end
			tool.db[key] = value
			apply()
			mark()
		end)
		s:SetScript("OnMouseWheel", function(self, turn)
			self:SetValue(math.min(high, math.max(low, self:GetValue() + turn)))
		end)
		s.read = function()
			s.reading = true
			s:SetValue(tool.db[key] or low)
			s.reading = nil
			s.value:SetText(tool.db[key] or "")
			mark()
		end
		widgets[#widgets + 1] = s
	end

	for row, item in ipairs(LAYOUT) do
		local y = -6 - (row - 1) * STEP
		if item.head then
			local head = text(item.head, 0, y - 4, "GameFontNormal")
			local line = page:CreateTexture(nil, "ARTWORK")
			line:SetColorTexture(1, 0.82, 0, 0.3)
			line:SetHeight(1)
			line:SetPoint("LEFT", head, "RIGHT", 6, 0)
			line:SetPoint("RIGHT", page, "RIGHT", -4, 0)
		elseif item.checks then
			for i, c in ipairs(item.checks) do checkBox(10 + (i - 1) * 140, y, c[1], c[2]) end
		elseif item.colors then
			for i, c in ipairs(item.colors) do colorBox(14 + (i - 1) * 104, y, c[1], c[2]) end
		elseif item.presets then
			local a = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
			a:SetSize(138, 20)
			a:SetPoint("TOPLEFT", 12, y + 2)
			a:SetText("Blizzard colors")
			a:SetScript("OnClick", function()
				colors({ 0, 1, 0, 1 }, { 0, 0, 0, 0.6 }, { 0, 0, 1, 1 }, { 0, 0, 0, 0.6 }, true)
			end)
			local b = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
			b:SetSize(138, 20)
			b:SetPoint("LEFT", a, "RIGHT", 6, 0)
			b:SetText("High contrast")
			b:SetScript("OnClick", function()
				colors({ 0.04, 0.15, 0.04, 1 }, { 0.2, 0.75, 0.1, 1 }, { 0.03, 0.07, 0.25, 1 }, { 0.2, 0.45, 1, 1 }, true, true)
			end)
		elseif item.columns then
			for col = 1, 2 do text(col == 1 and "Player" or "Target", LABEL + (col - 1) * COL, y - 6, "GameFontDisableSmall") end
		elseif item.lone then
			text(item[2], 14, y - 2)
			slider(LABEL, y, item.lone, range[item[1]])
		else
			text(item.pick and "Back" or item.backColor and "Back color" or item[2], 14, y - 2)
			for col, p in ipairs({ "p", "t" }) do
				local x = LABEL + (col - 1) * COL
				if item.pick then
					local pick = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
					pick:SetSize(WIDE + 4, 20)
					pick:SetPoint("TOPLEFT", x - 2, y + 2)
					pick.read = function() pick:SetText(tool.db[p .. "NameBack"] or "Game") end
					pick:SetScript("OnClick", function()
						local now = tool.db[p .. "NameBack"] or "Game"
						for i, choice in ipairs(NAME_BACKS) do
							if choice == now then tool.db[p .. "NameBack"] = NAME_BACKS[i % #NAME_BACKS + 1] end
						end
						apply()
						refresh()
					end)
					widgets[#widgets + 1] = pick
				elseif item.backColor then
					colorBox(x, y, p .. "NameColor", nil, p, "NameColor")
				else
					slider(x, y, p, range[item[1]])
				end
			end
		end
	end
	pageRefresh = refresh
	refresh()
	return page, page:GetHeight(), refresh
end

function tool:OnEnable()
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("PLAYER_TARGET_CHANGED")
	frame:RegisterEvent("UNIT_DISPLAYPOWER")
	frame:RegisterEvent("UNIT_POWER_UPDATE")
	frame:RegisterEvent("UNIT_MAXPOWER")
	frame:RegisterEvent("UNIT_HEAL_PREDICTION")
	frame:RegisterEvent("UNIT_MAXHEALTH")
	frame:RegisterEvent("PLAYER_REGEN_ENABLED")
	apply()
end

function tool:OnDisable()
	frame:UnregisterAllEvents()
	frame:RegisterEvent("PLAYER_REGEN_ENABLED") -- to finish putting sizes back, if this came mid-fight
	apply()
end

function tool:OnOption()
	apply()
	if pageRefresh then pcall(pageRefresh) end
end
