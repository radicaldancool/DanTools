-- Wammy!: when you die, "WAMMY!" lands mid-screen with a sound. It lives on the Sounds page only.
-- Off unless your character's name has "Wammy" in it. The sound is Sounds\Wammy.ogg if that file is
-- there; without it the game's text-to-speech says it, if this version of the game has one.

local _, DanTools = ...

local tool = DanTools:AddTool({
	key = "wammy",
	name = "Wammy!",
	hidden = true,
	options = {
		{ key = "on", label = "Enabled", default = false },
		{ key = "pick", label = "Plays", type = "choice", choices = DanTools.SOUND_CHOICES, default = "Charge",
			needs = "on", clip = "Wammy" },
	},
})
tool.sounds = { { toggle = "on", pick = "pick" } }

local SHOW_FOR, FADE = 2.5, 0.8
local banner

local function show()
	if not banner then
		banner = CreateFrame("Frame", nil, UIParent)
		banner:SetFrameStrata("FULLSCREEN_DIALOG")
		banner:SetSize(10, 10)
		banner:SetPoint("CENTER", 0, 120)
		local text = banner:CreateFontString(nil, "OVERLAY")
		text:SetFont(STANDARD_TEXT_FONT, 96, "THICKOUTLINE")
		text:SetPoint("CENTER")
		text:SetTextColor(1, 0.82, 0)
		text:SetText("WAMMY!")
		banner:SetScript("OnUpdate", function(self, dt)
			self.age = self.age + dt
			local pop = math.min(self.age / 0.15, 1) -- lands big, settles
			self:SetScale(1.6 - 0.6 * pop)
			local left = SHOW_FOR - self.age
			if left <= 0 then
				self:Hide()
			else
				self:SetAlpha(math.min(left / FADE, 1))
			end
		end)
	end
	banner.age = 0
	banner:SetAlpha(1)
	banner:Show()
end

local function say()
	if DanTools.PlayPick(tool.db.pick, "Wammy") then return end
	local voice = C_VoiceChat
	local where = Enum and Enum.VoiceTtsDestination and Enum.VoiceTtsDestination.LocalPlayback
	if voice and voice.SpeakText and where then
		if pcall(voice.SpeakText, 0, "Whammy!", where, 0, 100) then return end
	end
	PlaySound(8959, "Master")
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function()
	if not tool.db or not tool.db.on then return end
	show()
	say()
end)

function tool:OnLoad()
	if self.db.named == nil then -- first run on this character: on for a Wammy
		local first, last = UnitName("player")
		local name = (tostring(first or "") .. " " .. tostring(last or "")):lower()
		self.db.named = name:find("wammy", 1, true) ~= nil
		if self.db.named then self.db.on = true end
	end
	self.db.enabled = true
end

function tool:OnOption(key, value)
	if key == "on" and value then show() end
end

function tool:OnEnable()
	events:RegisterEvent("PLAYER_DEAD")
end

function tool:OnDisable()
	events:UnregisterAllEvents()
end
