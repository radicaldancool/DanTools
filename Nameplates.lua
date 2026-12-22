-- Nameplates: the game's own plates, flatter. A plain block for health in the color the game gives
-- it, a dark block behind, and the art taken off the level number.
--
-- The game won't let addons measure a plate's parts, so nothing here is resized: only repainted.

local _, DanTools = ...
local plain = DanTools.plain

local WHITE = "Interface\\Buttons\\WHITE8x8"
local BAR = "UI-HUD-CoolDownManager-Bar" -- what the game draws health with, to put back

local tool = DanTools:AddTool({
	key = "nameplates",
	name = "Nameplates",
	desc = "Flatter nameplates",
	startOff = true,
	options = {
		{ key = "flat", label = "Flat bars", default = true },
		{ key = "dim", label = "No dimming", default = true },
		{ key = "level", label = "Hide level art", default = true },
	},
})

local styled = setmetatable({}, { __mode = "k" }) -- a plate's unit frame -> what was done to it
local busy

local function alpha(region, a)
	if region and region.SetAlpha then pcall(region.SetAlpha, region, a) end
end

local style
function style(uf)
	local box = uf.HealthBarsContainer
	local bar = uf.healthBar or box and box.healthBar
	if not bar or not bar.GetStatusBarTexture then return end
	local db = tool.db
	local on = db.enabled
	local s = styled[uf]
	if not s then
		if not on then return end
		s = {}
		local ok, texture = pcall(bar.GetStatusBarTexture, bar)
		if ok and texture and texture.GetAtlas then
			local got, atlas = pcall(texture.GetAtlas, texture)
			s.atlas = got and plain(atlas) or nil
		end
		styled[uf] = s
		-- the game puts its own texture back now and then
		hooksecurefunc(bar, "SetStatusBarTexture", function()
			if not busy and tool.db.enabled and tool.db.flat then pcall(style, uf) end
		end)
	end

	if on and db.flat then
		busy = true
		pcall(bar.SetStatusBarTexture, bar, WHITE)
		busy = false
		if not s.back then
			local ok, back = pcall(bar.CreateTexture, bar, nil, "BACKGROUND", nil, -8)
			if ok and back then
				back:SetColorTexture(0, 0, 0, 0.9)
				pcall(back.SetPoint, back, "TOPLEFT", bar, "TOPLEFT", -1, 1)
				pcall(back.SetPoint, back, "BOTTOMRIGHT", bar, "BOTTOMRIGHT", 1, -1)
				s.back = back
			end
		end
		if s.back then s.back:Show() end
		alpha(bar.bgTexture, 0)
		s.flat = true
	elseif s.flat then
		busy = true
		pcall(bar.SetStatusBarTexture, bar, s.atlas or BAR)
		busy = false
		if s.back then s.back:Hide() end
		alpha(bar.bgTexture, 1)
		s.flat = nil
	end

	-- the grey laid over every plate but your target's
	alpha(bar.deselectedOverlay, on and db.dim and 0 or 1)

	-- the plaque behind the level number
	local diff = uf.PlayerLevelDiffFrame
	if diff then
		local hide = on and db.level
		alpha(diff.playerLevelDiffIcon, hide and 0 or 1)
		alpha(diff.selectedBorder, hide and 0 or 1)
	end
end

local function sweep()
	if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
	local ok, plates = pcall(C_NamePlate.GetNamePlates)
	if not ok or type(plates) ~= "table" then return end
	-- what was met, kept for reading if some plates are left as they were
	local seen = { plates = #plates, done = 0, noFrame = 0, failed = 0 }
	local okAll, all = pcall(C_NamePlate.GetNamePlates, true)
	seen.withForbidden = okAll and type(all) == "table" and #all or -1
	for _, plate in ipairs(plates) do
		local uf = plate.UnitFrame
		if uf then
			local fine, err = pcall(style, uf)
			if fine then
				seen.done = seen.done + 1
				local s = styled[uf]
				local bar = uf.healthBar or uf.HealthBarsContainer and uf.HealthBarsContainer.healthBar
				if not bar then seen.noBar = (seen.noBar or 0) + 1 end
				if s and not s.back then seen.noBack = (seen.noBack or 0) + 1 end
			else
				seen.failed = seen.failed + 1
				seen.err = tostring(err)
			end
		else
			seen.noFrame = seen.noFrame + 1
		end
	end
	if seen.plates >= (tool.db.seen and tool.db.seen.plates or 0) then tool.db.seen = seen end
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function()
	sweep()
	C_Timer.After(0, sweep) -- a plate just put up is dressed by the game a moment after
end)

function tool:OnEnable()
	frame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("PLAYER_TARGET_CHANGED")
	sweep()
end

function tool:OnDisable()
	frame:UnregisterAllEvents()
	sweep()
	for uf in pairs(styled) do pcall(style, uf) end -- plates out of sight as well
end

function tool:OnOption()
	sweep()
	for uf in pairs(styled) do pcall(style, uf) end
end
