-- Target Cast Bar: the game's own bar for what your target is casting, put where you drag it.
--
-- The game hangs that bar under the target frame and moves it as the target's auras come and go.
-- Here it is tied to a holder of this tool's own, and tied again each time the game moves it.

local _, DanTools = ...

local POS = { "CENTER", "CENTER", 0, -120 }

local tool = DanTools:AddTool({
	key = "targetcast",
	name = "Target Cast Bar",
	desc = "Drag your target's cast bar anywhere",
	startOff = true,
	options = {
		{ key = "lock", label = "Lock", default = false },
		{ key = "scale", label = "Size", type = "number", min = 50, max = 250, step = 5, default = 100 },
	},
})

local holder, handle
local busy, hooked

local function bar()
	return _G.TargetFrame and _G.TargetFrame.spellbar or _G.TargetFrameSpellBar
end

local function place()
	local p = tool.db.pos or POS
	holder:ClearAllPoints()
	holder:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

-- The bar onto the holder. The game is left to think it placed the bar itself.
local function tie()
	local cast = bar()
	if not cast or busy or not holder or not tool.db.enabled then return end
	busy = true
	pcall(function()
		cast:ClearAllPoints()
		cast:SetPoint("CENTER", holder, "CENTER", 0, 0)
		cast:SetScale((tool.db.scale or 100) / 100)
	end)
	busy = false
end

local function build()
	holder = CreateFrame("Frame", "DanToolsTargetCast", UIParent)
	holder:SetSize(150, 14)
	holder:SetClampedToScreen(true)
	holder:SetMovable(true)
	-- the handle: lies over the bar's place while displays are unlocked and the settings are open
	handle = CreateFrame("Frame", nil, holder)
	handle:SetAllPoints()
	handle:SetFrameStrata("DIALOG")
	handle:EnableMouse(true)
	handle:RegisterForDrag("LeftButton")
	handle.fill = handle:CreateTexture(nil, "BACKGROUND")
	handle.fill:SetAllPoints()
	handle.fill:SetColorTexture(0.1, 0.5, 0.9, 0.55)
	handle.text = handle:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	handle.text:SetPoint("BOTTOMLEFT", handle, "TOPLEFT", 0, 2)
	handle.text:SetText(tool.name)
	handle:SetScript("OnDragStart", function() holder:StartMoving() end)
	handle:SetScript("OnDragStop", function()
		holder:StopMovingOrSizing()
		local x, y = holder:GetCenter()
		if x and y then tool.db.pos = { "CENTER", "BOTTOMLEFT", x, y } end
		place()
	end)
	handle:Hide()
end

local function apply()
	local on = tool.db.enabled
	if on and not holder then build() end
	if not holder then return end
	local cast = bar()
	if on then
		local scale = (tool.db.scale or 100) / 100
		holder:SetSize(150 * scale, 14 * scale)
		place()
		if cast and not hooked then
			hooked = true
			hooksecurefunc(cast, "SetPoint", tie)
		end
		tie()
	elseif cast and hooked then
		-- back under the target frame, by the game's own hand where it will lend one
		pcall(cast.SetScale, cast, 1)
		if cast.AdjustPosition then
			pcall(cast.AdjustPosition, cast)
		elseif Target_Spellbar_AdjustPosition then
			pcall(Target_Spellbar_AdjustPosition, cast)
		end
	end
	holder:SetShown(on and true or false)
end

local frame, since = CreateFrame("Frame"), 0
frame:SetScript("OnUpdate", function(_, dt)
	since = since + dt
	if since < 0.3 then return end
	since = 0
	if handle then
		handle:SetShown(tool.db.enabled and DanTools.settingsOpen and not tool.db.lock and not DanTools.account.locked or false)
	end
end)
frame:SetScript("OnEvent", apply)

function tool:OnEnable()
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("PLAYER_TARGET_CHANGED")
	apply()
end

function tool:OnDisable()
	frame:UnregisterAllEvents()
	apply()
end

function tool:OnOption()
	apply()
end
