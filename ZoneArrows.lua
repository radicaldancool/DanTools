-- Zone Arrows: green arrows on the world map where one zone leads into the next, like Leatrix Maps
-- draws for the original zones. Leatrix's are a hand-made list that stops at the new zones, so these
-- are learned instead: when you walk or ride from one zone into another, an arrow is saved on each
-- zone's map at the spot you crossed, pointing the way you went (and back). They are kept for every
-- character on the account. Shift-right-click an arrow to remove it.
-- Two original zones are left to Leatrix Maps when it is loaded.

local _, DanTools = ...
local plain = DanTools.plain

local tool = DanTools:AddTool({
	key = "zonearrows",
	name = "Zone Arrows",
	desc = "Learns zone entrances as you travel",
	options = {
		{ key = "size", label = "Size (%)", type = "number", default = 100, min = 50, max = 200, step = 10 },
		{ key = "announce", label = "Announce", default = true },
	},
})

local ATLAS, WIDTH, HEIGHT, SCALE = "Garr_LevelUpgradeArrow", 48, 54, 0.7 -- as Leatrix Maps draws them
local TICK = 0.5
local JUMP = 0.03   -- further than this between two looks is a teleport, not a walk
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
	local old = last.map
	if old and old ~= map and last.x and isZone(old) and isZone(map) and not UnitOnTaxi("player") and not IsInInstance()
		and not (leatrix() and isClassic(old) and isClassic(map)) then
		local ox, oy = position(old) -- where you are now, on the map you just left
		if ox and x and math.abs(ox - last.x) < JUMP and math.abs(oy - last.y) < JUMP then
			local facing = plain(GetPlayerFacing())
			if type(facing) ~= "number" then -- no facing: go by the way you moved (the map is half again as wide as tall)
				facing = math.atan2(-(ox - last.x) * 1.5, -(oy - last.y))
			end
			local there = add(old, ox, oy, facing, map)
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
		if button == "RightButton" and IsShiftKeyDown() then forget(self) end
	end)
	return pin
end

function redraw()
	if not (WorldMapFrame and WorldMapFrame.GetCanvas and db) then return end
	local canvas = WorldMapFrame:GetCanvas()
	local map = WorldMapFrame:GetMapID()
	local list = tool.db and tool.db.enabled and map and db[map] or {}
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
events:SetScript("OnEvent", function()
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
