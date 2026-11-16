--------------------------------------------------------------------------------
-- FlipSide: two layouts mirrored, without touching the addons that own them.
--
--  * World map: the quest log sits on the LEFT of the map instead of the right.
--    Whatever anchors Blizzard gives the quest log and the map's canvas are
--    recorded and applied mirrored (left <-> right), so it keeps working when
--    Blizzard re-lays the map out (log opened/closed, full screen, windowed).
--  * Baganator (category view): each row packs from the right. The first
--    category sits at the far right, the next one to its left, and so on; the
--    empty space ends up on the left. Section headers ("Equipment") stay left.
--
-- /flipside            status
-- /flipside map|bags   turn one half on or off
-- /flipside headers    also move Baganator's section headers to the right
-- /flipside dump       print the map's anchors (also saved for debugging)
--------------------------------------------------------------------------------

local ADDON = ...
local DEFAULTS = { map = true, bags = true, headers = false }
local db = DEFAULTS                 -- (the saved table once ADDON_LOADED has run)

local function Print(...)
	print("|cff66ccffFlipSide|r:", ...)
end

--------------------------------------------------------------------------------
-- Baganator
--
-- Baganator's packer is private, so this works per view: after a view's
-- LayoutManager:Display() has placed everything (a dirty flag), and once the
-- view has sized its Container (the callback right after), each visible
-- category block and its label is moved to x' = W - x - width. Only the
-- TOPLEFT anchor's x changes: Baganator re-sets TOPLEFT without clearing
-- points, so any other anchor would pile up and stretch the frame.
--------------------------------------------------------------------------------

local hookedViews = setmetatable({}, { __mode = "k" })

local function MirrorX(region, container, W)
	if not region.GetNumPoints or region:GetNumPoints() ~= 1 then return end
	local point, rel, relPoint, x, y = region:GetPoint(1)
	if point ~= "TOPLEFT" or relPoint ~= "TOPLEFT" or rel ~= container then return end
	region:SetPoint("TOPLEFT", container, "TOPLEFT", W - (x or 0) - region:GetWidth(), y or 0)
end

local function MirrorView(view)
	local container, manager = view.Container, view.LayoutManager
	local W = container:GetWidth()
	if not W or W <= 0 or type(view.activeLayouts) ~= "table" then return end
	local moved = {}
	for i, layout in ipairs(view.activeLayouts) do
		if layout.visible and layout.GetPoint and layout:IsShown() then
			if layout.type == "category" and layout.buttons and #layout.buttons > 0 then
				MirrorX(layout, container, W)
				moved[i] = true
			elseif layout.type == "section" and db.headers then
				MirrorX(layout, container, W)
			end
		end
	end
	local pool = manager and manager.labelsPool
	if pool and pool.EnumerateActive then
		for label in pool:EnumerateActive() do
			if label.index and moved[label.index] then MirrorX(label, container, W) end
		end
	end
end

local function HookView(view)
	if hookedViews[view] then return false end
	local manager, container = view.LayoutManager, view.Container
	if not (manager and container and type(manager.Display) == "function" and container.SetSize) then return false end
	hookedViews[view] = true
	local dirty = false
	hooksecurefunc(manager, "Display", function() dirty = true end)
	hooksecurefunc(container, "SetSize", function()
		if not dirty then return end
		dirty = false
		if db.bags then MirrorView(view) end
	end)
	return true
end

local function RelayoutBags()
	local api = Baganator and Baganator.API
	if api and api.RequestLayoutUpdate then api.RequestLayoutUpdate() end
end

local function FindBagViews()
	if not (Baganator and Baganator.API) then return end
	local new = false
	for _, f in ipairs({ UIParent:GetChildren() }) do
		local ok, name = pcall(function() return not f:IsForbidden() and f:GetName() end)
		if ok and type(name) == "string" and name:find("^Baganator_CategoryView") then
			if HookView(f) then new = true end
			for _, key in ipairs({ "Character", "Warband" }) do   -- (the bank's views)
				if type(f[key]) == "table" and HookView(f[key]) then new = true end
			end
		end
	end
	if new then RelayoutBags() end
end

--------------------------------------------------------------------------------
-- The world map's quest log
--
-- For the quest log, the map's ScrollContainer and whatever the container is
-- anchored to (Blizzard's canvas spacer): every SetPoint Blizzard (or OpenMap)
-- makes is recorded as asked, then the frame is re-anchored with every point
-- mirrored. The window itself isn't touched, so its border, title and buttons
-- stay put; only what's inside swaps sides.
--------------------------------------------------------------------------------

local MIRROR = {
	TOPLEFT = "TOPRIGHT", TOPRIGHT = "TOPLEFT",
	LEFT = "RIGHT", RIGHT = "LEFT",
	BOTTOMLEFT = "BOTTOMRIGHT", BOTTOMRIGHT = "BOTTOMLEFT",
	TOP = "TOP", BOTTOM = "BOTTOM", CENTER = "CENTER",
}

local asked = {}                    -- frame -> { [POINT] = { rel, relPoint, x, y } }, as its owner set it
local order = {}                    -- the watched frames, in order
local busy, pending = false, false
local map, mapDone

local function ReadPoint(f, want)
	for i = 1, f:GetNumPoints() do
		local p, rel, rp, x, y = f:GetPoint(i)
		if p == want then return { rel, rp, x or 0, y or 0 } end
	end
end

local function Capture(f)
	local s = {}
	for i = 1, f:GetNumPoints() do
		local p, rel, rp, x, y = f:GetPoint(i)
		s[p] = { rel, rp, x or 0, y or 0 }
	end
	asked[f] = s
end

local function Place(f)
	local s = asked[f]
	if not s then return end
	if InCombatLockdown() and f:IsProtected() then pending = true return end
	busy = true
	local ok, err = pcall(function()
		f:ClearAllPoints()
		for p, a in pairs(s) do
			if db.map then
				f:SetPoint(MIRROR[p] or p, a[1], MIRROR[a[2]] or a[2], -a[3], a[4])
			else
				f:SetPoint(p, a[1], a[2], a[3], a[4])
			end
		end
	end)
	busy = false
	if not ok then Print("couldn't place", f:GetDebugName(), err) end
end

local function Watch(f)
	if asked[f] then return end
	Capture(f)
	order[#order + 1] = f
	hooksecurefunc(f, "SetPoint", function(self, point)
		if busy then return end
		point = type(point) == "string" and point:upper()
		local a = point and ReadPoint(self, point)
		if a then asked[self][point] = a end
		Place(self)
	end)
	hooksecurefunc(f, "ClearAllPoints", function(self)
		if not busy then wipe(asked[self]) end
	end)
	hooksecurefunc(f, "SetAllPoints", function(self)
		if not busy then Capture(self) Place(self) end
	end)
	Place(f)
end

local function PlaceAll()
	for _, f in ipairs(order) do Place(f) end
end

-- The quest log toggle's arrows: OpenMap turns them for a log that comes in
-- from the right; with the log on the left, Blizzard's own art is the right way.
local function FixArrows()
	local toggle = map and map.SidePanelToggle
	if not (toggle and toggle.OpenButton and toggle.CloseButton and toggle.OpenButton.SetNormalAtlas) then return end
	local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
	if not (loaded and loaded("OpenMap")) then return end   -- (only OpenMap turns them)
	local open, close = db.map and "QuestCollapse-Show" or "QuestCollapse-Hide", db.map and "QuestCollapse-Hide" or "QuestCollapse-Show"
	if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(open .. "-Up")) then return end
	toggle.OpenButton:SetNormalAtlas(open .. "-Up")
	toggle.OpenButton:SetPushedAtlas(open .. "-Down")
	toggle.CloseButton:SetNormalAtlas(close .. "-Up")
	toggle.CloseButton:SetPushedAtlas(close .. "-Down")
end

local function SetupMap()
	if mapDone then return end
	map = _G.WorldMapFrame
	local log = map and (map.QuestLog or _G.QuestMapFrame)
	local sc = map and map.ScrollContainer
	if not (log and sc) then return end
	mapDone = true
	local frames, seen = { log, sc }, { [log] = true, [sc] = true }
	for i = 1, sc:GetNumPoints() do
		local _, rel = sc:GetPoint(i)
		if rel and not seen[rel] and rel ~= map and rel ~= map.BorderFrame and rel ~= UIParent then
			seen[rel] = true
			frames[#frames + 1] = rel
		end
	end
	for _, f in ipairs(frames) do Watch(f) end
	local function Later() C_Timer.After(0, FixArrows) end
	map:HookScript("OnShow", Later)
	if map.RefreshOverlayFrames then hooksecurefunc(map, "RefreshOverlayFrames", Later) end
	Later()
end

local function Describe(f)
	if not f then return "nil" end
	local lines = {}
	for i = 1, f:GetNumPoints() do
		local p, rel, rp, x, y = f:GetPoint(i)
		lines[#lines + 1] = string.format("%s -> %s %s (%.1f, %.1f)", p, rel and rel:GetDebugName() or "screen", rp, x or 0, y or 0)
	end
	return f:GetDebugName() .. string.format(" [%dx%d]: ", f:GetWidth() or 0, f:GetHeight() or 0) .. table.concat(lines, "; ")
end

local function Dump(quiet)
	local out = {}
	for _, f in ipairs(order) do
		out[#out + 1] = Describe(f)
		local asks = {}
		for p, a in pairs(asked[f] or {}) do
			asks[#asks + 1] = string.format("%s -> %s %s (%.1f, %.1f)", p, a[1] and a[1]:GetDebugName() or "screen", a[2], a[3], a[4])
		end
		out[#out + 1] = "   asked: " .. table.concat(asks, "; ")
	end
	if map then
		out[#out + 1] = Describe(map)
		if map.NavBar then out[#out + 1] = Describe(map.NavBar) end
		if map.SidePanelToggle then out[#out + 1] = Describe(map.SidePanelToggle) end
	end
	db.dump = out
	if not quiet then for _, line in ipairs(out) do Print(line) end end
end

--------------------------------------------------------------------------------
-- Events and the slash command
--------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("BANKFRAME_OPENED")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", function(_, event, arg)
	if event == "ADDON_LOADED" then
		if arg == ADDON then
			FlipSideDB = FlipSideDB or {}
			db = FlipSideDB
			for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
		elseif arg == "Blizzard_WorldMap" then
			SetupMap()
		end
	elseif event == "PLAYER_LOGIN" then
		-- (after OpenMap and Baganator have set up theirs: they load first)
		C_Timer.After(0, function() SetupMap() FindBagViews() end)
		C_Timer.After(3, FindBagViews)
		for _, name in ipairs({ "ToggleAllBags", "OpenAllBags", "ToggleBackpack" }) do
			if type(_G[name]) == "function" then hooksecurefunc(name, FindBagViews) end
		end
	elseif event == "PLAYER_ENTERING_WORLD" or event == "BANKFRAME_OPENED" then
		FindBagViews()
	elseif event == "PLAYER_REGEN_ENABLED" then
		if pending then pending = false PlaceAll() end
	elseif event == "PLAYER_LOGOUT" then
		if mapDone then pcall(Dump, true) end   -- (kept in SavedVariables for debugging)
	end
end)

SLASH_FLIPSIDE1 = "/flipside"
SlashCmdList.FLIPSIDE = function(msg)
	msg = (msg or ""):lower():match("^%s*(%S*)")
	if msg == "map" then
		db.map = not db.map
		PlaceAll()
		FixArrows()
		if map and map.OnFrameSizeChanged and map:IsShown() then pcall(map.OnFrameSizeChanged, map) end
	elseif msg == "bags" then
		db.bags = not db.bags
		RelayoutBags()
	elseif msg == "headers" then
		db.headers = not db.headers
		RelayoutBags()
	elseif msg == "dump" then
		Dump()
		return
	end
	local hooked = 0
	for _ in pairs(hookedViews) do hooked = hooked + 1 end
	Print(string.format("map %s%s, bags %s (%d views), headers %s. /flipside map | bags | headers | dump",
		db.map and "on" or "off", mapDone and "" or " (map not found)",
		db.bags and "on" or "off", hooked, db.headers and "right" or "left"))
end
