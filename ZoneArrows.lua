-- Zone Arrows: green arrows on the world map where one zone leads into the next, like Leatrix Maps
-- draws for the original zones. Leatrix's are a hand-made list that stops at the new zones, so these
-- are learned instead: when you walk or ride from one zone into another, an arrow is saved on each
-- zone's map at the spot you crossed, pointing the way you went (and back). They are kept for every
-- character on the account. Shift-right-click an arrow to remove it.
-- Crossings you have not found yet come from the list of known ones below.
-- Two original zones are left to Leatrix Maps when it is loaded.

local _, DanTools = ...
local plain = DanTools.plain

local tool = DanTools:AddTool({
	key = "zonearrows",
	name = "Zone Arrows",
	desc = "Zone entrances on the map",
	options = {
		{ key = "known", label = "Known crossings", default = true },
		{ key = "size", label = "Size (%)", type = "number", default = 100, min = 50, max = 200, step = 10 },
		{ key = "announce", label = "Announce", default = true },
	},
})

local ATLAS, WIDTH, HEIGHT, SCALE = "Garr_LevelUpgradeArrow", 48, 54, 0.7 -- as Leatrix Maps draws them
local TICK = 0.5
local JUMP = 150    -- yards: further than this between two looks is a teleport, not a walk
local NEAR = 0.05   -- an arrow this close to one already there, to the same zone, isn't saved again
local EDGE = 0.03
local CLASSIC_FIRST, CLASSIC_LAST = 1411, 1458

local db -- DanTools.account.zoneArrows: { [mapID] = { { x, y, r, dest }, ... } }

local function isZone(map)
	local info = map and C_Map.GetMapInfo(map)
	return info and info.mapType == (Enum.UIMapType and Enum.UIMapType.Zone or 3) or false
end

local function mapName(map)
	local info = map and C_Map.GetMapInfo(map)
	return info and info.name or "?"
end

local function position(map)
	local ok, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
	if not ok or not pos then return end
	local x, y = pos:GetXY()
	x, y = plain(x), plain(y)
	if type(x) == "number" and type(y) == "number" then return x, y end
end

local function clamp(v)
	return math.max(EDGE, math.min(1 - EDGE, v))
end

local function isClassic(map)
	return map >= CLASSIC_FIRST and map <= CLASSIC_LAST
end

local function leatrix()
	local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
	return loaded and loaded("Leatrix_Maps") or false
end

local redraw

-- Where you are in the world, in yards, and which world that is. Nothing inside an instance.
local function world()
	local ok, y, x, _, instance = pcall(UnitPosition, "player")
	if not ok then return end
	x, y, instance = plain(x), plain(y), plain(instance)
	if type(x) == "number" and type(y) == "number" then return x, y, instance end
end

local function add(map, x, y, r, dest)
	x, y = clamp(x), clamp(y)
	local list = db[map] or {}
	for _, a in ipairs(list) do
		if a.dest == dest and math.abs(a.x - x) < NEAR and math.abs(a.y - y) < NEAR then return false end
	end
	list[#list + 1] = { x = x, y = y, r = r, dest = dest }
	db[map] = list
	return true
end

-- Known crossings: a zone and the spot on its map, then the zone it leads to and the spot on that one's map.
local CROSSINGS = {
	{ "Ashenvale", 19.0, 18.3, "Darkshore", 37.5, 96.3 },
	{ "Ashenvale", 29.2, 15.0, "Darkshore", 43.1, 93.6 },
	{ "Ashenvale", 42.3, 71.1, "Stonetalon Mountains", 78.2, 42.7 },
	{ "Ashenvale", 55.8, 29.3, "Felwood", 54.8, 91.2 },
	{ "Ashenvale", 68.6, 86.5, "The Barrens", 48.2, 4.3 },
	{ "Ashenvale", 94.7, 47.8, "Azshara", 10.6, 75.1 },
	{ "Darnassus", 86.3, 35.6, "Teldrassil", 36.2, 54.4 },
	{ "Desolace", 40.9, 90.7, "Feralas", 45.5, 3.1 },
	{ "Desolace", 53.4, 5.7, "Stonetalon Mountains", 30.2, 76.0 },
	{ "Durotar", 45.5, 12.1, "Orgrimmar", 52.5, 84.8 },
	{ "Dustwallow Marsh", 28.8, 47.1, "The Barrens", 49.6, 78.4 },
	{ "Felwood", 65.1, 8.0, "Felwood", 65.4, 7.0 },
	{ "Moonglade", 35.7, 72.5, "Moonglade", 35.5, 74.2 },
	{ "Winterspring", 27.9, 34.5, "Felwood", 67.9, 5.2 },
	{ "Mulgore", 64.4, 63.7, "The Barrens", 41.9, 58.6 },
	{ "Un'Goro Crater", 29.3, 22.4, "Silithus", 84.0, 13.9 },
	{ "Stonetalon Mountains", 83.4, 97.7, "The Barrens", 35.7, 27.5 },
	{ "The Barrens", 44.5, 86.6, "Thousand Needles", 32.3, 22.2 },
	{ "Thousand Needles", 74.2, 93.3, "Tanaris", 50.8, 24.1 },
	{ "Tanaris", 27.1, 56.8, "Un'Goro Crater", 71.6, 77.4 },
	{ "Desolace", 57.9, 87.5, "Shen'dralas", 23.6, 25.0 },
	{ "Desolace", 63.8, 79.9, "Shen'dralas", 33.3, 7.8 },
	{ "Desolace", 77.9, 38.1, "Mulgore", 31.8, 22.6 },
	{ "Winterspring", 51.3, 84.1, "Mount Hyjal", 85.2, 73.6 },
	{ "Elwynn Forest", 32.5, 50.1, "Stormwind City", 73.3, 90.7 },
	{ "Duskwood", 44.9, 79.8, "Stranglethorn Vale", 39.3, 5.6 },
	{ "Duskwood", 88.6, 41.0, "Deadwind Pass", 35.6, 35.6 },
	{ "Deadwind Pass", 59.1, 41.2, "Swamp of Sorrows", 10.4, 50.2 },
	{ "Swamp of Sorrows", 35.6, 62.1, "Blasted Lands", 52.0, 7.8 },
	{ "Elwynn Forest", 92.1, 72.8, "Redridge Mountains", 4.3, 71.9 },
	{ "Redridge Mountains", 1.9, 89.6, "Duskwood", 93.8, 11.4 },
	{ "Redridge Mountains", 41.5, 8.5, "Burning Steppes", 78.3, 77.6 },
	{ "Redridge Mountains", 44.0, 11.0, "Riverglades", 17.1, 68.1 },
	{ "Riverglades", 32.1, 30.6, "Badlands", 54.5, 88.6 },
	{ "Riverglades", 25.4, 72.2, "Redridge Mountains", 67.2, 21.0 },
	{ "Redridge Mountains", 97.2, 66.7, "Swamp of Sorrows", 67.6, 10.7 },
	{ "Searing Gorge", 69.5, 54.3, "Badlands", 4.2, 61.6 },
	{ "Burning Steppes", 29.4, 38.7, "Searing Gorge", 36.0, 112.0 },
	{ "Badlands", 49.3, 7.4, "Loch Modan", 46.8, 77.8 },
	{ "Dun Morogh", 80.2, 52.6, "Loch Modan", 22.3, 70.0 },
	{ "Dun Morogh", 84.4, 31.0, "Loch Modan", 19.1, 17.3 },
	{ "Loch Modan", 25.6, 10.3, "Wetlands", 53.9, 70.3 },
	{ "Wetlands", 51.1, 11.7, "Arathi Highlands", 45.5, 89.2 },
	{ "Arathi Highlands", 20.4, 29.8, "Hillsbrad Foothills", 82.2, 57.1 },
	{ "Hillsbrad Foothills", 84.4, 32.3, "The Hinterlands", 11.2, 51.2 },
	{ "The Hinterlands", 20.7, 48.0, "Western Plaguelands", 65.3, 86.8 },
	{ "Alterac Mountains", 79.9, 42.6, "Western Plaguelands", 44.0, 86.4 },
	{ "Silverpine Forest", 65.8, 79.5, "Hillsbrad Foothills", 14.1, 46.2 },
	{ "Tirisfal Glades", 54.9, 72.6, "Silverpine Forest", 66.0, 7.7 },
	{ "Tirisfal Glades", 84.5, 70.4, "Western Plaguelands", 29.0, 57.5 },
	{ "Dun Morogh", 53.4, 35.0, "Ironforge", 16.2, 84.6 },
	{ "Tirisfal Glades", 61.9, 65.0, "Undercity", 66.2, 1.9 },
	{ "Tirisfal Glades", 15.3, 30.9, "Undercity", 14.8, 35.3 },
}

-- The same, by map: { [map] = { { x, y, r, dest, known = true }, ... } }. Built the first time it is wanted.
local known, knownBuilt, knownTried = {}, false, nil
local RETRY = 10 -- seconds between tries at the list: the walk over every map is slow, and inside a dungeon it comes up empty

local function toward(map, x, y, dest)
	-- the way from this spot to the middle of the zone it leads to, on the continent's map
	local info = C_Map.GetMapInfo(map)
	local parent = info and info.parentMapID
	if parent and C_Map.GetMapRectOnMap then
		local ok, l, r, t, b = pcall(C_Map.GetMapRectOnMap, map, parent)
		local ok2, dl, dr, dt, db2 = pcall(C_Map.GetMapRectOnMap, dest, parent)
		if ok and ok2 and l and dl then
			local px, py = l + (r - l) * x, t + (b - t) * y
			local dx, dy = (dl + dr) / 2 - px, (dt + db2) / 2 - py
			if dx ~= 0 or dy ~= 0 then return math.atan2(-dx * 1.5, -dy) end
		end
	end
	return math.atan2(-(x - 0.5) * 1.5, -(y - 0.5)) -- outward from the middle of this zone
end

local function readKnown()
	if knownBuilt then return end
	local now = GetTime()
	if knownTried and now - knownTried < RETRY then return end
	knownTried = now
	if IsInInstance and IsInInstance() then return end
	-- zone names to maps, from the world map down
	local byName = {}
	local root = C_Map.GetFallbackWorldMapID and C_Map.GetFallbackWorldMapID() or 947
	for _, info in ipairs(C_Map.GetMapChildrenInfo(root, nil, true) or {}) do
		if info.name and info.mapID and isZone(info.mapID) and not byName[info.name] then byName[info.name] = info.mapID end
	end
	if not next(byName) then return end -- the maps are not there yet: try again next time
	knownBuilt = true
	local function put(map, x, y, dest)
		if not map or not dest or map == dest then return end
		x, y = clamp(x / 100), clamp(y / 100)
		local list = known[map] or {}
		known[map] = list
		list[#list + 1] = { x = x, y = y, r = toward(map, x, y, dest), dest = dest, known = true }
	end
	for _, c in ipairs(CROSSINGS) do
		local a, b = byName[c[1]], byName[c[4]]
		put(a, c[2], c[3], b)
		put(b, c[5], c[6], a)
	end
end

-- What to draw on a map: the crossings you have learned, then the known ones that are not already among them.
local function arrowsFor(map)
	local list = {}
	for _, a in ipairs(db[map] or {}) do list[#list + 1] = a end
	if tool.db.known and type(map) == "number" then
		pcall(readKnown)
		for _, a in ipairs(known[map] or {}) do
			local skip = leatrix() and isClassic(map) and isClassic(a.dest)
			for _, mine in ipairs(db[map] or {}) do
				if mine.dest == a.dest and math.abs(mine.x - a.x) < NEAR * 2 and math.abs(mine.y - a.y) < NEAR * 2 then skip = true end
			end
			if not skip then list[#list + 1] = a end
		end
	end
	return list
end

-- Looks where you are twice a second. A new zone map with you still next to where you just were is a crossing.
local last = {}
local function look()
	if not (tool.db and tool.db.enabled) then return end
	local map = plain(C_Map.GetBestMapForUnit("player"))
	if type(map) ~= "number" then
		last.map = nil
		return
	end
	local x, y = position(map)
	local wx, wy, land = world()
	local old = last.map
	if old and old ~= map and last.x and x and isZone(old) and isZone(map) and not UnitOnTaxi("player") and not IsInInstance()
		and not (leatrix() and isClassic(old) and isClassic(map)) then
		-- A walk, not a teleport: still close, in yards, to where you were half a second ago. Where the game gives
		-- no yards, a loading screen in between has already made this forget the old zone.
		local walked = true
		if wx and last.wx then
			walked = land == last.land and math.abs(wx - last.wx) < JUMP and math.abs(wy - last.wy) < JUMP
		end
		if walked then
			-- The old zone's arrow goes where you last stood in it; the new zone's where you stand now.
			local facing = plain(GetPlayerFacing())
			if type(facing) ~= "number" then
				local ox, oy = position(old)
				facing = ox and math.atan2(-(ox - last.x) * 1.5, -(oy - last.y)) or 0
			end
			local there = add(old, last.x, last.y, facing, map)
			local back = add(map, x, y, facing + math.pi, old)
			if there or back then
				if tool.db.announce then
					print(("|cffffd100DanTools|r %s > %s"):format(mapName(old), mapName(map)))
				end
				redraw()
			end
		end
	end
	last.map, last.x, last.y = map, x, y
	last.wx, last.wy, last.land = wx, wy, land
end

---------------------------------------------------------------------------------------------------
-- The arrows on the world map: plain frames on the map's canvas, placed again whenever the map shows
-- another zone or changes size.

local pins = {}

local function forget(pin)
	local list = pin.map and db[pin.map]
	for i, a in ipairs(list or {}) do
		if a == pin.arrow then
			table.remove(list, i)
			break
		end
	end
	GameTooltip:Hide()
	redraw()
end

local function makePin(canvas)
	local pin = CreateFrame("Frame", nil, canvas)
	pin:SetFrameStrata("HIGH")
	pin:SetFrameLevel(100)
	pin:SetSize(WIDTH, HEIGHT)
	pin.icon = pin:CreateTexture(nil, "ARTWORK")
	pin.icon:SetAllPoints()
	pin.icon:SetAtlas(ATLAS)
	pin:EnableMouse(true)
	if pin.SetPassThroughButtons then pcall(pin.SetPassThroughButtons, pin, "LeftButton", "MiddleButton") end
	pin:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(mapName(self.arrow.dest))
		GameTooltip:Show()
	end)
	pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
	pin:SetScript("OnMouseUp", function(self, button)
		if button == "RightButton" and IsShiftKeyDown() and not self.arrow.known then forget(self) end
	end)
	return pin
end

local function redrawNow()
	if not (WorldMapFrame and WorldMapFrame.GetCanvas and db) then return end
	local canvas = WorldMapFrame:GetCanvas()
	local map = WorldMapFrame:GetMapID()
	local list = tool.db and tool.db.enabled and map and arrowsFor(map) or {}
	local canvasScale = WorldMapFrame:GetCanvasScale()
	local scale = SCALE * (tool.db and tool.db.size or 100) / 100 / (canvasScale and canvasScale > 0 and canvasScale or 1)
	for i, arrow in ipairs(list) do
		local pin = pins[i] or makePin(canvas)
		pins[i] = pin
		pin.map, pin.arrow = map, arrow
		pin:SetScale(scale)
		pin.icon:SetRotation(arrow.r or 0)
		pin:ClearAllPoints()
		pin:SetPoint("CENTER", canvas, "TOPLEFT", canvas:GetWidth() * arrow.x / scale, -canvas:GetHeight() * arrow.y / scale)
		pin:Show()
	end
	for i = #list + 1, #pins do pins[i]:Hide() end
end

function redraw()
	local start = debugprofilestop()
	redrawNow()
	DanTools.Clock("Zone Arrows", start)
end

local hooked
local function hook()
	if hooked or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
	hooked = true
	if WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", redraw) end
	if WorldMapFrame.OnCanvasScaleChanged then hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", redraw) end
	WorldMapFrame:HookScript("OnShow", redraw)
	WorldMapFrame:HookScript("OnSizeChanged", redraw)
end

local ticker
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_ENTERING_WORLD" or event == "LOADING_SCREEN_DISABLED" then last.map = nil end -- no crossing across a loading screen
	hook()
	redraw()
end)

function tool:OnLoad()
	DanTools.account.zoneArrows = DanTools.account.zoneArrows or {}
	db = DanTools.account.zoneArrows
end

function tool:OnEnable()
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
	events:RegisterEvent("ADDON_LOADED")
	events:RegisterEvent("LOADING_SCREEN_DISABLED")
	hook()
	last.map = nil
	if not ticker then ticker = C_Timer.NewTicker(TICK, look) end
	redraw()
end

function tool:OnDisable()
	events:UnregisterAllEvents()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
	redraw()
end

function tool:OnOption()
	redraw()
end
