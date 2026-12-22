-- This Week: what changes on a schedule. The "In Demand" weekly and the three bosses it wants, other
-- weekly quests in your log, raid lockouts, the calendar's events, and the time to the next resets.
-- The game doesn't say which "In Demand" quest is up, and their order isn't known, so it is learned:
-- when the quest is offered to you, is in your log, or was turned in. One character finding out is
-- enough for the whole account, until the weekly reset.

local _, DanTools = ...
local plain = DanTools.plain

local tool = DanTools:AddTool({
	key = "thisweek",
	name = "This Week",
	desc = "Weekly quest, lockouts, events, resets",
	group = "info", -- shares one settings page with the other info displays
	display = { width = 250, lines = 16, pos = { "CENTER", "CENTER", -300, 40 } },
	options = {
		{ key = "compact", label = "One line", default = true },
		{ key = "weekly", label = "Weekly quest", default = true },
		{ key = "others", label = "Other weeklies", default = true },
		{ key = "raids", label = "Raid lockouts", default = true },
		{ key = "events", label = "Events", default = true },
		{ key = "resets", label = "Resets", default = true },
	},
})

-- quest -> its name, and { boss, where, the item it drops }
local IN_DEMAND = {
	[96075] = { "Blackrock Legal Records",
		{ "General Drakkisath", "UBRS", "Nefarion's Remit" },
		{ "Overlord Wyrmthalak", "LBRS", "Overseer's License" },
		{ "Emperor Thaurissan", "BRD", "Bronzebeard Wedding Contract" } },
	[96076] = { "Ancient Elven Curiosities",
		{ "Alzzin the Wildshaper", "Dire Maul East", "Felvine Seed" },
		{ "Prince Tortheldrin", "Dire Maul West", "Ancient Memento" },
		{ "King Gordok", "Dire Maul North", "Earthstone Diamond Pinky Ring" } },
	[96087] = { "Plague Records",
		{ "Darkmaster Gandling", "Scholomance", "Headmaster's Records" },
		{ "Baron Rivendare", "Stratholme", "Grain Shipment Records" },
		{ "Grand Crusader Dathrohan", "Stratholme", "Dathrohan's Correspondence" } },
	[96088] = { "Titan Relics",
		{ "Shade of Eranikus", "Sunken Temple", "Ysera's Tear" },
		{ "Varrox Bleakhoof", "Blackmaw Hold", "Mark of Xavius" },
		{ "Nanaya", "Shaper's Terrace", "Freya's Sigil" } },
}

local HOUR, DAY = 3600, 86400
local WEEKLY = Enum and Enum.QuestFrequency and Enum.QuestFrequency.Weekly or 2

local function span(sec)
	if sec >= DAY then return ("%dd %dh"):format(sec / DAY, sec % DAY / HOUR) end
	if sec >= HOUR then return ("%dh %dm"):format(sec / HOUR, sec % HOUR / 60) end
	return ("%dm"):format(math.max(sec / 60, 0))
end

local function label(text) return "|cffffd100" .. text .. "|r " end
local function gray(text) return " |cff909090" .. text .. "|r" end
local function green(text) return "|cff40ff40" .. text .. "|r" end

---------------------------------------------------------------------------------------------------
-- The weekly

-- When this week ends, in server time, or nil while the game doesn't know yet.
local function weekEnds()
	local left = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset and C_DateAndTime.GetSecondsUntilWeeklyReset()
	if not left or left <= 0 then return end
	return GetServerTime() + left
end

local function sameWeek(a, b) return a and b and math.abs(a - b) < HOUR end

local loggedIn -- a fresh login, whose week is yet to be noted

-- Whether the quest log and the list of finished quests can be trusted to be this week's: across a
-- reset the game may go on showing last week's until you log in again.
local function fresh(ends)
	if loggedIn then
		loggedIn = nil
		tool.db.login = ends
	end
	return not tool.db.login or sameWeek(tool.db.login, ends)
end

local function found(id, ends)
	if not IN_DEMAND[id] or not ends then return end
	DanTools.account.week = { id = id, ends = ends }
end

-- An NPC or a party member offers it: that is this week's, and so is the quest log from here on.
local function offered(id, ends)
	if not IN_DEMAND[id] or not ends then return end
	loggedIn = nil
	tool.db.login = ends
	found(id, ends)
end

local function current(ends)
	local week = DanTools.account.week
	return week and sameWeek(week.ends, ends) and week.id or nil
end

local function finished(id)
	return C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(id) or false
end

local function eachQuest(fn)
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info and not info.isHeader and info.questID then fn(info) end
	end
end

-- The quests the NPC you are talking to has for you.
local function readGossip()
	local ends = weekEnds()
	if not (ends and C_GossipInfo and C_GossipInfo.GetAvailableQuests) then return end
	for _, quest in ipairs(C_GossipInfo.GetAvailableQuests() or {}) do
		local id = plain(quest.questID)
		if id then offered(id, ends) end
	end
end

local function addWeekly(add, ends)
	local trusted = ends and fresh(ends)
	local inLog
	if trusted then
		eachQuest(function(info) if IN_DEMAND[info.questID] then inLog = info.questID end end)
		if inLog then
			found(inLog, ends)
		elseif not current(ends) then
			for id in pairs(IN_DEMAND) do if finished(id) then found(id, ends) end end
		end
	end
	local id = current(ends)
	if not id then return add(label("Weekly") .. "?") end
	local done = trusted and finished(id)
	add(label("Weekly") .. (done and green(IN_DEMAND[id][1]) or IN_DEMAND[id][1]))
	if done then return end
	local objectives = inLog == id and C_QuestLog.GetQuestObjectives(id) or {}
	for i = 2, 4 do
		local boss = IN_DEMAND[id][i]
		local have
		for _, o in ipairs(objectives) do
			if o.finished and o.text and o.text:find(boss[3], 1, true) then have = true end
		end
		add((have and green(boss[1]) or boss[1]) .. gray(boss[2]))
	end
end

local function addOthers(add)
	eachQuest(function(info)
		local title = info.title or ""
		if IN_DEMAND[info.questID] or not (info.frequency == WEEKLY or title:find("^Field of Honor")) then return end
		local at, need = 0, 0
		for _, o in ipairs(C_QuestLog.GetQuestObjectives(info.questID) or {}) do
			at, need = at + (o.numFulfilled or 0), need + (o.numRequired or 0)
		end
		local ready = need > 0 and at >= need
		add((ready and green(title) or title) .. (need > 0 and gray(at .. "/" .. need) or ""))
	end)
end

---------------------------------------------------------------------------------------------------
-- Lockouts and events

local function addRaids(add)
	if not (GetNumSavedInstances and GetSavedInstanceInfo) then return end
	for i = 1, GetNumSavedInstances() do
		local name, _, reset, _, locked, _, _, isRaid, _, _, bosses, killed = GetSavedInstanceInfo(i)
		if name and locked and isRaid and (reset or 0) > 0 then
			local count = (bosses or 0) > 0 and (killed or 0) .. "/" .. bosses .. "  " or ""
			add(name .. gray(count .. span(reset)))
		end
	end
end

local function stamp(t)
	return time({ year = t.year, month = t.month, day = t.monthDay, hour = t.hour, min = t.minute })
end

local events, eventsAt = {}, nil -- the events on now: { title, ends }, both in the realm's time

-- Asks the game's calendar, which has to be turned to this month: left alone while it is open.
local function readEvents()
	if not (C_Calendar and C_Calendar.GetNumDayEvents and C_DateAndTime.GetCurrentCalendarTime) then return end
	if CalendarFrame and CalendarFrame:IsShown() then return end
	local today = C_DateAndTime.GetCurrentCalendarTime()
	if not today or not today.monthDay then return end
	C_Calendar.SetAbsMonth(today.month, today.year)
	wipe(events)
	local now = stamp(today)
	for i = 1, C_Calendar.GetNumDayEvents(0, today.monthDay) do
		local event = C_Calendar.GetDayEvent(0, today.monthDay, i)
		if event and event.calendarType == "HOLIDAY" and event.startTime and event.endTime then
			local title = plain(event.title)
			if title and stamp(event.startTime) <= now and stamp(event.endTime) > now then
				events[#events + 1] = { title = title, ends = stamp(event.endTime) }
			end
		end
	end
end

local function addEvents(add)
	-- just after login the calendar is still empty, so an empty one is looked at again sooner
	if not eventsAt or GetTime() - eventsAt > (#events > 0 and 600 or 25) then
		eventsAt = GetTime()
		pcall(readEvents)
	end
	if #events == 0 then return end
	local now = stamp(C_DateAndTime.GetCurrentCalendarTime())
	for _, event in ipairs(events) do
		if event.ends > now then add(event.title .. gray(span(event.ends - now))) end
	end
end

local function addResets(add, ends)
	local daily = C_DateAndTime.GetSecondsUntilDailyReset and C_DateAndTime.GetSecondsUntilDailyReset()
	if daily and daily > 0 then add(label("Daily reset") .. span(daily)) end
	if ends then add(label("Weekly reset") .. span(ends - GetServerTime())) end
end

---------------------------------------------------------------------------------------------------

local full = {} -- every line, for the tooltip while the display shows only one

local function redraw()
	local db = tool.db
	if not db or not db.enabled then return end
	local texts, ends = {}, weekEnds()
	local function add(text) texts[#texts + 1] = text end
	if db.weekly then addWeekly(add, ends) end
	if db.others then addOthers(add) end
	if db.raids then addRaids(add) end
	if db.events then addEvents(add) end
	if db.resets then addResets(add, ends) end
	if #texts == 0 then add(label("This Week") .. "--") end
	full = texts
	if db.compact and not db.open then
		-- one line: the weekly, or failing that the first thing there is, and the time left in the week
		local first = texts[1]
		if db.weekly and ends and not first:find("reset", 1, true) then first = first .. gray(span(ends - GetServerTime())) end
		texts = { first }
	end
	DanTools:SetLines(tool, unpack(texts, 1, #tool.lines))
end

local queued
local function queue() -- the quest log speaks up many times in a row
	if queued then return end
	queued = true
	C_Timer.After(0.5, function()
		queued = nil
		redraw()
	end)
end

function tool:OnClick()
	if not self.db.compact then return end
	self.db.open = not self.db.open or nil
	redraw()
end

function tool:OnTooltip(tooltip)
	local id = current(weekEnds())
	if self.db.compact and not self.db.open then
		for i = 2, #full do tooltip:AddLine(full[i], 1, 1, 1) end
	end
	tooltip:AddDoubleLine("Pix Xizzix", "Booty Bay 28, 76", 1, 1, 1, 0.6, 0.6, 0.6)
	if not id then return end
	for i = 2, 4 do
		local boss = IN_DEMAND[id][i]
		tooltip:AddDoubleLine(boss[1], boss[3], 1, 1, 1, 0.6, 0.6, 0.6)
	end
end

local EVENTS = { "PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "UPDATE_INSTANCE_INFO",
	"CALENDAR_UPDATE_EVENT_LIST", "GOSSIP_SHOW", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE" }

local frame, ticker = CreateFrame("Frame"), nil
frame:SetScript("OnEvent", function(_, event, isLogin)
	if event == "PLAYER_ENTERING_WORLD" then
		if isLogin then loggedIn = true end
		if RequestRaidInfo then RequestRaidInfo() end
		if C_Calendar and C_Calendar.OpenCalendar then pcall(C_Calendar.OpenCalendar) end
	elseif event == "GOSSIP_SHOW" then
		readGossip()
	elseif event == "QUEST_DETAIL" then
		local id = GetQuestID and plain(GetQuestID())
		if id then offered(id, weekEnds()) end
	elseif event == "CALENDAR_UPDATE_EVENT_LIST" then
		-- turning the calendar to this month brings this event up again: no more than once in a while
		if not eventsAt or GetTime() - eventsAt > 5 then eventsAt = nil end
	end
	queue()
end)

function tool:OnEnable()
	for _, event in ipairs(EVENTS) do pcall(frame.RegisterEvent, frame, event) end
	if not ticker then ticker = C_Timer.NewTicker(30, redraw) end
	if RequestRaidInfo then RequestRaidInfo() end
	queue()
end

function tool:OnDisable()
	frame:UnregisterAllEvents()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
end

function tool:OnOption()
	redraw()
end
