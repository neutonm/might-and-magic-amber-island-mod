if not Game.Debug or Game.ImprovedPathfinding == false or Game.ImprovedPathfinding == 0 then
	return
end

-- In-world debug markers for PathfinderAsm/MonsterPathfinding.
-- Markers are injected into the per-frame sprite draw list.  No map sprites are
-- added and nothing is written to a save game.
--
-- Ctrl+F7                         toggle all active monster routes (debug mode)
-- PathfinderDebug.Enable(12)     show one monster's route (zero-based id)
-- PathfinderDebug.Enable()       show every active monster route
-- PathfinderDebug.CaptureCells() snapshot cells from the last A* search
-- PathfinderDebug.SetAreas(true) show the baked area waypoints
-- PathfinderDebug.Disable()      hide the overlay

PathfinderDebug = PathfinderDebug or {}

local Debug = PathfinderDebug
local i4, i2, u1, u2, u4 = mem.i4, mem.i2, mem.u1, mem.u2, mem.u4
local mmver = Game.Version

local function mmv(...)
	return select(mmver - 5, ...)
end

local function status(text)
	print("[PathfinderDebug] " .. text)
	if Game and Game.ShowStatusText then
		Game.ShowStatusText("Pathfinder: " .. text)
	end
end

Debug.Enabled = Debug.Enabled or false
Debug.MonsterId = Debug.MonsterId -- nil means all monsters
Debug.ShowRoutes = Debug.ShowRoutes ~= false
Debug.ShowAreas = Debug.ShowAreas or false
Debug.DrawDistance = Debug.DrawDistance or 12000
Debug.MaxMarkers = Debug.MaxMarkers or 512
Debug.ZOffset = Debug.ZOffset or 36
Debug.MarkerSprites = Debug.MarkerSprites or {
	Route = "Editor i1",
	Completed = "Editor i6",
	Current = "EditorLight",
	Cell = "Editor i7",
	Area = "Editor i3",
}
Debug.MarkerScale = Debug.MarkerScale or {
	Route = 0.22,
	Completed = 0.15,
	Current = 0.36,
	Cell = 0.10,
	Area = 0.24,
}

local CapturedCells = {}
local LoadedSprites = {}
local Palette
local Drawing = false
local RenderErrorShown = false

-- MM7 stores its sprite draw list in these locations.  MM6/MM8 values are
-- retained because the editor uses the same layout and collection functions.
local DrawCount = mmv(0x4DA9B8, 0x518660, 0x529F40)
local DrawSize = mmv(0x20, 0x34, 0x34)
local DrawPal = mmv(0xA, 0x1A, 0x1A)
local DrawSprite = mmv(0x8, 0x18, 0x18)
local DrawObjRef = mmv(0x4, 0x10, 0x10)
local DrawBits = mmv(0x0E, 0x1E, 0x1E)
local DecName = mmv("Pending!", "Dec34", "pending")
local CollectIndoor = mmv(0x433530, 0x43FA56, 0x43C95F)
local CollectOutdoor = mmv(0x46A890, 0x47A962, 0x479B4A)
local DrawMaxInstruction = mmv(0x4338AB, 0x43FC72, 0x43CBF6)
local DrawPtrInstruction = mmv(0x4338A4, 0x43FC6B, 0x43CBEF)

local function getDrawMax()
	return u4[DrawMaxInstruction]
end

local function getDrawPtr()
	return u4[DrawPtrInstruction + 2]
end

local function getBaseScale()
	local dec = Game.DecListBin[Game.LoadDecSprite(DecName)]
	local scale = Game.SFTBin[dec.SFTIndex].Scale
	return scale ~= 0 and 80000/scale or 1
end

local function getPalette()
	if not Palette then
		-- This is the editor marker palette.  The editor LODs are loaded by
		-- General/Editor Lods.lua during GameInitialized1.
		Palette = Game.LoadPalette(23391)
	end
	return Palette
end

local function getSprite(name)
	local sprite = LoadedSprites[name]
	if not sprite then
		sprite = Game.SpritesLod:LoadSprite(name, 23391)
		LoadedSprites[name] = sprite
	end
	return sprite
end

local function validPoint(point)
	return point and type(point.X) == "number" and
		type(point.Y) == "number" and type(point.Z) == "number"
end

local function inRange(point)
	local dx = point.X - Party.X
	local dy = point.Y - Party.Y
	local dz = point.Z - Party.Z
	local limit = Debug.DrawDistance
	return dx*dx + dy*dy + dz*dz <= limit*limit
end

local function addMarker(ctx, point, kind)
	if ctx.Count >= Debug.MaxMarkers or not validPoint(point) or not inRange(point) then
		return
	end

	local oldCount = i4[DrawCount]
	ctx.Sprite.X = point.X
	ctx.Sprite.Y = point.Y
	ctx.Sprite.Z = point.Z + Debug.ZOffset

	if ctx.Indoor then
		mem.call(CollectIndoor, 2, 0, 0)
	else
		mem.call(CollectOutdoor, 0)
	end

	if i4[DrawCount] <= oldCount then
		return
	end

	local p = ctx.DrawPtr + DrawSize*oldCount
	local scale = Debug.MarkerScale[kind] or 0.2
	local drawScale = i4[p]*scale*ctx.BaseScale
	if drawScale == 0 then
		drawScale = 1
	end
	i4[p] = drawScale
	if mmver > 6 then
		i4[p + 4] = drawScale
	end
	i2[p + DrawPal] = ctx.Palette
	i2[p + DrawSprite] = getSprite(Debug.MarkerSprites[kind])
	u2[p + DrawObjRef] = 0 -- no mouse target/object reference
	if kind == "Current" then
		u2[p + DrawBits] = u2[p + DrawBits]:Or(0x100)
	end
	ctx.Count = ctx.Count + 1
end

local function addRoutes(ctx)
	if not Debug.ShowRoutes then
		return
	end
	local pathfinder = rawget(_G, "Pathfinder")
	local ways = pathfinder and pathfinder.MonsterWays
	if not ways then
		return
	end

	for monsterId, monWay in pairs(ways) do
		if Debug.MonsterId == nil or Debug.MonsterId == monsterId then
			local route = monWay.WayMap
			local step = monWay.Step or 1
			if route then
				for i = 1, #route do
					local kind = i < step and "Completed" or
						(i == step and "Current" or "Route")
					addMarker(ctx, route[i], kind)
					if ctx.Count >= Debug.MaxMarkers then
						return
					end
				end
			end
		end
	end
end

local function addCells(ctx)
	local count = #CapturedCells
	if count == 0 then
		return
	end

	-- Keep a representative sample when A* examined thousands of cells.
	local remaining = math.max(Debug.MaxMarkers - ctx.Count, 1)
	local stride = math.max(math.ceil(count/remaining), 1)
	for i = 1, count, stride do
		addMarker(ctx, CapturedCells[i], "Cell")
		if ctx.Count >= Debug.MaxMarkers then
			return
		end
	end
end

local function addAreas(ctx)
	if not Debug.ShowAreas then
		return
	end
	local pathfinder = rawget(_G, "Pathfinder")
	local areas = pathfinder and pathfinder.MapAreas
	if not areas then
		return
	end
	for _, area in pairs(areas) do
		addMarker(ctx, area.WayPoint, "Area")
		if ctx.Count >= Debug.MaxMarkers then
			return
		end
	end
end

local function drawMarkersUnsafe()
	local originalCount = Map.Sprites.Count
	Map.Sprites.Count = 1
	local sprite = Map.Sprites[0]
	sprite["?ptr"] = sprite["?ptr"] -- cache struct offsets before replacing it
	local originalSprite = mem.string(sprite["?ptr"], sprite["?size"], true)

	local ok, err = pcall(function()
		mem.fill(sprite)
		sprite.DecName = DecName
		local ctx = {
			Sprite = sprite,
			Indoor = Map.IsIndoors(),
			DrawPtr = getDrawPtr(),
			BaseScale = getBaseScale(),
			Palette = getPalette(),
			Count = 0,
		}
		if i4[DrawCount] < getDrawMax() then
			addRoutes(ctx)
			addCells(ctx)
			addAreas(ctx)
		end
	end)

	mem.copy(sprite["?ptr"], originalSprite, #originalSprite)
	sprite["?ptr"] = nil
	Map.Sprites.Count = originalCount
	if not ok then
		error(err)
	end
end

local function drawMarkers()
	if not Debug.Enabled or Drawing or Game.CurrentScreen ~= 0 or
		not Map or not Map.Sprites or Map.Sprites.Limit == 0 then
		return
	end
	Drawing = true
	local ok, err = pcall(drawMarkersUnsafe)
	Drawing = false
	if not ok then
		Debug.Enabled = false
		if not RenderErrorShown then
			RenderErrorShown = true
			print("[PathfinderDebug] overlay disabled after render error: " .. tostring(err))
		end
	end
end

function Debug.Enable(monsterId)
	if monsterId ~= nil then
		monsterId = tonumber(monsterId)
		if not monsterId or monsterId < 0 or
			(Map and Map.Monsters and monsterId >= Map.Monsters.Count) then
			status("invalid monster id")
			return false
		end
	end
	Debug.MonsterId = monsterId
	Debug.Enabled = true
	RenderErrorShown = false
	status(monsterId == nil and "showing all active routes" or
		("showing route for monster " .. monsterId))
	return true
end

function Debug.Disable()
	Debug.Enabled = false
	status("overlay hidden")
end

function Debug.Toggle(monsterId)
	if Debug.Enabled then
		Debug.Disable()
	else
		Debug.Enable(monsterId)
	end
end

function Debug.CaptureCells(show)
	if show == false then
		CapturedCells = {}
		status("A* cells hidden")
		return 0
	end
	local pathfinder = rawget(_G, "Pathfinder")
	if not pathfinder or not pathfinder.dumpAllCells then
		status("PathfinderAsm is not loaded")
		return 0
	end
	CapturedCells = pathfinder.dumpAllCells() or {}
	Debug.Enabled = true
	RenderErrorShown = false
	status("captured " .. #CapturedCells .. " A* cells")
	return #CapturedCells
end

function Debug.SetAreas(show)
	Debug.ShowAreas = show ~= false
	if Debug.ShowAreas then
		Debug.Enabled = true
		RenderErrorShown = false
	end
	status(Debug.ShowAreas and "area waypoints shown" or "area waypoints hidden")
end

function Debug.SetRoutes(show)
	Debug.ShowRoutes = show ~= false
	if Debug.ShowRoutes then
		Debug.Enabled = true
		RenderErrorShown = false
	end
	status(Debug.ShowRoutes and "monster routes shown" or "monster routes hidden")
end

function Debug.ClearCells()
	return Debug.CaptureCells(false)
end

function Debug.GetCapturedCells()
	return CapturedCells
end

function events.KeyDown(t)
	if Game and Game.Debug and t.Key == const.Keys.F7 and Keys.IsPressed(const.Keys.CTRL) then
		Debug.Toggle()
		t.Key = 0
	end
end

function events.BeforeLoadMap()
	CapturedCells = {}
end

-- Hook the called function rather than the editor's call site.  This lets the
-- Pathfinder overlay coexist with Global/Editor Navigate.lua markers.
function events.ScriptsLoaded()
	local function callTarget(instruction)
		if u1[instruction] == 0xE8 then
			return instruction + 5 + i4[instruction + 1]
		end
	end

	local indoorCall = mmv(0x433187, 0x43F525, 0x43C40A)
	local outdoorCall = mmv(0x46A242, 0x47A808, 0x4799FF)
	local indoorTarget = callTarget(indoorCall)
	local outdoorTarget = callTarget(outdoorCall)
	if not indoorTarget or not outdoorTarget then
		print("[PathfinderDebug] renderer hook unavailable for this executable")
		return
	end
	local hooks = HookManager()
	hooks.autohook(indoorTarget, drawMarkers)
	hooks.autohook(outdoorTarget, drawMarkers)
	Debug.RenderHooks = hooks
end
