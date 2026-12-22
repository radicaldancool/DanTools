-- Loot Sparkles: keeps the game's sparkle on things you can loot for a quest. The game has a setting
-- for it, and graphics presets switch that setting off; this switches it back on at login and
-- whenever something changes it. Turned off, the tool puts the setting back to off.

local _, DanTools = ...

local SETTING = "outlineModeShowLootEffectWhenDisabled"

local tool = DanTools:AddTool({
	key = "lootsparkles",
	name = "Loot Sparkles",
	desc = "Keeps quest loot sparkling",
	startOff = true,
})

local waiting

local function read()
	local value = C_CVar and C_CVar.GetCVar and C_CVar.GetCVar(SETTING) or GetCVar and GetCVar(SETTING)
	return value
end

local function write(value)
	if read() == nil or read() == value then return end -- no such setting here, or as wanted already
	if InCombatLockdown() then
		waiting = true
		return
	end
	if C_CVar and C_CVar.SetCVar then pcall(C_CVar.SetCVar, SETTING, value) elseif SetCVar then pcall(SetCVar, SETTING, value) end
end

local function keep()
	write(tool.db.enabled and "1" or "0")
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, name)
	if event == "PLAYER_REGEN_ENABLED" then
		if not waiting then return end
		waiting = nil
	elseif event == "CVAR_UPDATE" then
		-- a graphics preset changes a batch of settings at once: looked at once they have all landed
		C_Timer.After(0.5, keep)
		return
	end
	keep()
end)

function tool:OnEnable()
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("CVAR_UPDATE")
	frame:RegisterEvent("PLAYER_REGEN_ENABLED")
	keep()
end

function tool:OnDisable()
	frame:UnregisterAllEvents()
	frame:RegisterEvent("PLAYER_REGEN_ENABLED") -- to finish switching it off, if this came mid-fight
	keep()
end
