-- Death: when you die, words land mid-screen with a sound: "WAMMY!", or a line that comes with the sound
-- picked. "Random" takes one of them at each death. It lives on the Sounds page only.
-- Off unless your character's name has "Wammy" in it. The sound is Sounds\Wammy.ogg if that file is
-- there; without it the game's text-to-speech says it, if this version of the game has one.

local _, DanTools = ...

local RANDOM = { "Death: Wammy", "Death: Drums", "Death: Trombone", "Death: Toll", "Death: Arcade", "Death: Wasted" } -- what "Random" picks from
local CHOICES = { "Random" }
for _, choice in ipairs(DanTools.SOUND_CHOICES) do CHOICES[#CHOICES + 1] = choice end

local tool = DanTools:AddTool({
	key = "wammy",
	name = "Death",
	hidden = true,
	options = {
		{ key = "on", label = "Enabled", default = false },
		{ key = "pick", label = "Plays", type = "choice", choices = CHOICES, default = "Random",
			needs = "on", clip = "Wammy" },
	},
})
tool.sounds = { { toggle = "on", pick = "pick" } }

local SHOW_FOR, FADE = 2.5, 0.8
local banner
-- a sound that brings its own words: { text, size, seconds on screen }, and maybe a color and a slow fade in
-- over a dark band across the screen
local LINES = {
	["Death: Drums"] = { "I can feel it coming in the air tonight", 44, 4.2 },
	["Death: Trombone"] = { "Womp womp", 84, 3 },
	["Death: Toll"] = { "It tolls for thee", 66, 4.4 },
	["Death: Arcade"] = { "INSERT COIN", 84, 2.6 },
	["Death: Wasted"] = { "WASTED", 110, 4.2, color = { 0.78, 0.1, 0.1 }, slow = true },
}

local function resolve()
	local pick = tool.db.pick
	if pick == "Random" then pick = RANDOM[math.random(#RANDOM)] end
	return pick
end

local function show(pick)
	if not banner then
		banner = CreateFrame("Frame", nil, UIParent)
		banner:SetFrameStrata("FULLSCREEN_DIALOG")
		banner:SetSize(10, 10)
		banner:SetPoint("CENTER", 0, 120)
		local text = banner:CreateFontString(nil, "OVERLAY")
		banner.text = text
		text:SetPoint("CENTER")
		banner.band = banner:CreateTexture(nil, "BACKGROUND")
		banner.band:SetColorTexture(0, 0, 0, 0.55)
		banner.band:SetPoint("CENTER")
		banner:SetScript("OnUpdate", function(self, dt)
			self.age = self.age + dt
			local pop = math.min(self.age / 0.15, 1) -- lands big, settles
			self:SetScale(self.slow and 1 or (1.6 - 0.6 * pop))
			local left = self.stay - self.age
			if left <= 0 then
				self:Hide()
			else
				local alpha = math.min(left / FADE, 1)
				if self.slow then alpha = math.min(alpha, self.age / 0.7) end
				self:SetAlpha(alpha)
			end
		end)
	end
	local line = LINES[pick]
	banner.text:SetFont(STANDARD_TEXT_FONT, line and line[2] or 96, "THICKOUTLINE")
	banner.text:SetText(line and line[1] or "WAMMY!")
	local color = line and line.color
	banner.text:SetTextColor(color and color[1] or 1, color and color[2] or 0.82, color and color[3] or 0)
	banner.slow = line and line.slow or false
	banner.band:SetShown(banner.slow)
	banner.band:SetSize(UIParent:GetWidth() + 40, (line and line[2] or 96) * 1.7)
	banner.stay = line and line[3] or SHOW_FOR
	banner.age = 0
	banner:SetScale(banner.slow and 1 or 1.6)
	banner:SetAlpha(banner.slow and 0 or 1)
	banner:Show()
end

local function say(pick)
	if DanTools.PlayPick(pick, "Wammy") then return end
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
	local pick = resolve()
	show(pick)
	say(pick)
end)

function tool:OnLoad()
	if self.db.named == nil then -- first run on this character: on for a Wammy
		local first, last = UnitName("player")
		local name = (tostring(first or "") .. " " .. tostring(last or "")):lower()
		self.db.named = name:find("wammy", 1, true) ~= nil
		if self.db.named then self.db.on = true end
	end
	if not self.db.mixed then -- once: "Random" is the new usual
		self.db.mixed = true
		self.db.pick = "Random"
	end
	self.db.enabled = true
end

function tool:OnOption(key, value)
	if not ((key == "on" and value) or (key == "pick" and self.db.on)) then return end
	local pick = resolve()
	show(pick)
	if key == "on" or value == "Random" then say(pick) end -- a named sound was just played by the list itself
end

function tool:OnEnable()
	events:RegisterEvent("PLAYER_DEAD")
end

function tool:OnDisable()
	events:UnregisterAllEvents()
end
