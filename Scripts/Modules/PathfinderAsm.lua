
Pathfinder = {}
Pathfinder.UncompatibilityMessage = [[
Improved pathfinding does not work in windows 95, 98, ME, 2000.
Set compatibility mode of the game executable to win XP or higher.]]

local u1, i1, u2, i2, u4, i4 = mem.u1, mem.i1, mem.u2, mem.i2, mem.u4, mem.i4
local QueueSize = 50
local CellItemSize = 20
local CellsAmount = 8000
local AllCellsPtr = mem.StaticAlloc(CellItemSize*(CellsAmount+2))
local ReachableAsm = mem.StaticAlloc(CellsAmount*2)
local QueueFlag = mem.StaticAlloc(4)
local ThreadHandler = 0
local DataPointers = mem.StaticAlloc(24)
local MapVertexesPtr, MapFacetsPtr, MapRoomsPtr, SpacePtr, SpaceSizePtr, MapFacetsCountPtr = DataPointers, DataPointers + 4, DataPointers + 8, DataPointers + 12, DataPointers + 16, DataPointers + 20
local OutdoorBoundaries = {MinX = -27648, MaxX = 27648, MinY = -27648, MaxY = 27648, AreaSize = 1024} -- Z is fixed: 0 - 4096
local RoomLayout = mem.StaticAlloc(28)
local RoomSizePtr = RoomLayout
local RoomFloorsCountOffsetPtr = RoomLayout + 4
local RoomFloorsPtrOffsetPtr = RoomLayout + 8
local RoomWallsCountOffsetPtr = RoomLayout + 12
local RoomWallsPtrOffsetPtr = RoomLayout + 16
local RoomCeilsCountOffsetPtr = RoomLayout + 20
local RoomCeilsPtrOffsetPtr = RoomLayout + 24

local function SetRoomLayout(SyntheticOutdoor)
	if SyntheticOutdoor then
		u4[RoomSizePtr] = 0x78
		u4[RoomFloorsCountOffsetPtr], u4[RoomFloorsPtrOffsetPtr] = 0x8, 0xC
		u4[RoomWallsCountOffsetPtr], u4[RoomWallsPtrOffsetPtr] = 0x10, 0x14
		u4[RoomCeilsCountOffsetPtr], u4[RoomCeilsPtrOffsetPtr] = 0x18, 0x1C
	else
		u4[RoomSizePtr] = 0x74
		u4[RoomFloorsCountOffsetPtr], u4[RoomFloorsPtrOffsetPtr] = 0x4, 0x8
		u4[RoomWallsCountOffsetPtr], u4[RoomWallsPtrOffsetPtr] = 0xC, 0x10
		u4[RoomCeilsCountOffsetPtr], u4[RoomCeilsPtrOffsetPtr] = 0x14, 0x18
	end
end
SetRoomLayout(true)

local function BlockMapSuffix()
	local f = rawget(_G, "IsWarrior")
	if type(f) ~= "function" then
		return ""
	end

	local ok, ret = pcall(f)
	return ok and ret and ".warrior" or ""
end
Pathfinder.BlockMapSuffix = BlockMapSuffix

local function BlockMapFileExists(FilePath)
	local f = io.open(FilePath, "r")
	if f then
		io.close(f)
		return true
	end
	return false
end
Pathfinder.BlockMapFileExists = BlockMapFileExists

local function ResolveBlockMapPath(VariantPath, DefaultPath, ForWrite)
	if ForWrite or VariantPath == DefaultPath or BlockMapFileExists(VariantPath) then
		return VariantPath
	end
	return DefaultPath
end
Pathfinder.ResolveBlockMapPath = ResolveBlockMapPath

local function GetIndoorBlockMapPath(MapName, ForWrite)
	local Name = MapName or Map.Name
	local DefaultPath = "Data/BlockMaps/" .. Name .. ".txt"
	local VariantPath = "Data/BlockMaps/" .. Name .. BlockMapSuffix() .. ".txt"
	return ResolveBlockMapPath(VariantPath, DefaultPath, ForWrite)
end
Pathfinder.GetIndoorBlockMapPath = GetIndoorBlockMapPath

local function GetOutdoorBlockMapPath(MapName, ForWrite)
	local Name = MapName or Map.Name
	local DefaultPath = "Data/BlockMaps/" .. string.replace(Name, ".odm", ".bin")
	local VariantPath = "Data/BlockMaps/" .. string.replace(Name, ".odm", BlockMapSuffix() .. ".bin")
	return ResolveBlockMapPath(VariantPath, DefaultPath, ForWrite)
end
Pathfinder.GetOutdoorBlockMapPath = GetOutdoorBlockMapPath

local AllowedDirections = {
{X =  0, 	Y =  1,		Z = 0},
{X = -1, 	Y =  1, 	Z = 0},
{X = -1, 	Y =  0,		Z = 0},
{X = -1, 	Y = -1,		Z = 0},
{X =  0, 	Y = -1,		Z = 0},
{X =  1, 	Y = -1,		Z = 0},
{X =  1, 	Y =  0,		Z = 0},
{X =  1, 	Y =  1,		Z = 0},

{X =  0, 	Y =  1,		Z = 1},
{X = -1, 	Y =  1, 	Z = 1},
{X = -1, 	Y =  0,		Z = 1},
{X = -1, 	Y = -1,		Z = 1},
{X =  0, 	Y = -1,		Z = 1},
{X =  1, 	Y = -1,		Z = 1},
{X =  1, 	Y =  0,		Z = 1},
{X =  1, 	Y =  1,		Z = 1},

{X =  0, 	Y =  1,		Z = -1},
{X = -1, 	Y =  1, 	Z = -1},
{X = -1, 	Y =  0,		Z = -1},
{X = -1, 	Y = -1,		Z = -1},
{X =  0, 	Y = -1,		Z = -1},
{X =  1, 	Y = -1,		Z = -1},
{X =  1, 	Y =  0,		Z = -1},
{X =  1, 	Y =  1,		Z = -1}}

local AllowedDirsAsm = mem.StaticAlloc(#AllowedDirections*3)
for i,v in ipairs(AllowedDirections) do
	i1[AllowedDirsAsm+(i-1)*3]	 = v.X
	i1[AllowedDirsAsm+(i-1)*3+1] = v.Y
	i1[AllowedDirsAsm+(i-1)*3+2] = v.Z
end

local function cdataPtr(obj)
	return tonumber(string.sub(tostring(obj), -10))
end
mem.hookalloc(0x1000)

local function GetWinVersion()
	if Pathfinder.WinVersion then
		return Pathfinder.WinVersion
	end

	local GetVersionExA = mem.dll["Kernel32.dll"].GetVersionExA
	if not GetVersionExA then
		-- This method is deprecated in win 8 and higher, which is enough for pathfider.
		return 8
	end

	local VerStruct = mem.StaticAlloc(148)
	u4[VerStruct] = 148

	GetVersionExA(VerStruct)
	local VerNum = u4[VerStruct + 4]

	Pathfinder.WinVersion = VerNum
	return VerNum
end
Pathfinder.GetWinVersion = GetWinVersion

local function WinVersionCompatible()
	return true -- function temporary saved for backward compatibility.
end
Pathfinder.WinVersionCompatible = WinVersionCompatible

------------------------------------------------------
--					Base funcions					--
------------------------------------------------------

-- Takes eax, returns |eax|
local absAsm = mem.asmproc([[
	cmp eax, 0
	jge @end
	neg eax
	@end:
	retn]])

-- Takes x1,y1,x2,y2, returns distance in eax and st0, x1-x2 and y1-y2 in edx and ecx
local GetDistXYAsm = mem.asmproc([[
	mov edx, dword [ss:esp+0x4]
	sub edx, dword [ss:esp+0xC]
	mov ecx, dword [ss:esp+0x8]
	sub ecx, dword [ss:esp+0x10]

	; Square in the x87's extended precision.  A 32-bit IMUL wraps for
	; perfectly valid outdoor deltas greater than 46340.
	push edx
	fild dword [ss:esp]
	fmul st0, st0
	mov dword [ss:esp], ecx
	fild dword [ss:esp]
	fmul st0, st0
	faddp st1, st0
	fsqrt
	fist dword [ss:esp]
	pop eax

	retn]])

-- Takes x1,y1,z1,x2,y2,z2 returns distance in eax.
local GetDistAsm = mem.asmproc([[
	push ebp
	mov ebp, esp
	sub esp, 0x4

	mov eax, dword [ss:ebp+0x8]
	sub eax, dword [ss:ebp+0x14]
	mov dword [ss:esp], eax
	fild dword [ss:esp]
	fmul st0, st0

	mov eax, dword [ss:ebp+0xC]
	sub eax, dword [ss:ebp+0x18]
	mov dword [ss:esp], eax
	fild dword [ss:esp]
	fmul st0, st0
	faddp st1, st0

	mov eax, dword [ss:ebp+0x10]
	sub eax, dword [ss:ebp+0x1c]
	mov dword [ss:esp], eax
	fild dword [ss:esp]
	fmul st0, st0
	faddp st1, st0
	fsqrt
	fistp dword [ss:esp]
	pop eax

	mov esp, ebp
	pop ebp
	retn 0x18]])

-- Takes two vectors, returns cosine in st0
local GetCosVec = mem.asmproc([[
	push ebp
	mov ebp, esp

	; get scalar mul
	mov edx, dword [ss:ebp+0x8]
	mov eax, dword [ds:edx]
	mov edx, dword [ss:ebp+0xC]
	mov edx, dword [ds:edx]
	imul eax, edx

	mov edx, dword [ss:ebp+0x8]
	mov ecx, dword [ds:edx+0x4]
	mov edx, dword [ss:ebp+0xC]
	mov edx, dword [ds:edx+0x4]
	xchg eax, ecx
	imul eax, edx
	add eax, ecx

	mov edx, dword [ss:ebp+0x8]
	mov ecx, dword [ds:edx+0x8]
	mov edx, dword [ss:ebp+0xC]
	mov edx, dword [ds:edx+0x8]
	xchg eax, ecx
	imul eax, edx
	add eax, ecx
	push eax; store scalar mul for future FPU manipulations

	; get V1 module
	mov edx, dword [ss:ebp+0x8]
	mov eax, dword [ds:edx]
	imul eax, eax
	xchg eax, ecx
	mov eax, dword [ds:edx+0x4]
	imul eax, eax
	add eax, ecx
	xchg eax, ecx
	mov eax, dword [ds:edx+0x8]
	imul eax, eax
	add eax, ecx
	push eax; store V1 module for future FPU manipulations.

	; get V2 module
	mov edx, dword [ss:ebp+0xC]
	mov eax, dword [ds:edx]
	imul eax, eax
	xchg eax, ecx
	mov eax, dword [ds:edx+0x4]
	imul eax, eax
	add eax, ecx
	xchg eax, ecx
	mov eax, dword [ds:edx+0x8]
	imul eax, eax
	add eax, ecx
	push eax; store V2 module for future FPU manipulations.

	fild dword [ss:esp]
	pop eax
	fild dword [ss:esp]
	pop eax
	fild dword [ss:esp]
	pop eax

	fxch st2
	fsqrt
	fxch
	fsqrt
	fmul st0, st1
	fstp st1
	fxch
	fdiv st0, st1
	fstp st1

	mov esp, ebp
	pop ebp
	retn]])

-- Takes two vectors, returns angle in st0
local GetAngleVec = mem.asmproc([[
	push ebp
	mov ebp, esp

	; get scalar mul
	mov edx, dword [ss:ebp+0x8]
	mov eax, dword [ds:edx]
	mov edx, dword [ss:ebp+0xC]
	mov edx, dword [ds:edx]
	imul eax, edx

	mov edx, dword [ss:ebp+0x8]
	mov ecx, dword [ds:edx+0x4]
	mov edx, dword [ss:ebp+0xC]
	mov edx, dword [ds:edx+0x4]
	xchg eax, ecx
	imul eax, edx
	add eax, ecx

	mov edx, dword [ss:ebp+0x8]
	mov ecx, dword [ds:edx+0x8]
	mov edx, dword [ss:ebp+0xC]
	mov edx, dword [ds:edx+0x8]
	xchg eax, ecx
	imul eax, edx
	add eax, ecx
	push eax; store scalar mul for future FPU manipulations

	; get V1 module
	mov edx, dword [ss:ebp+0x8]
	mov eax, dword [ds:edx]
	imul eax, eax
	xchg eax, ecx
	mov eax, dword [ds:edx+0x4]
	imul eax, eax
	add eax, ecx
	xchg eax, ecx
	mov eax, dword [ds:edx+0x8]
	imul eax, eax
	add eax, ecx
	push eax; store V1 module for future FPU manipulations.

	; get V2 module
	mov edx, dword [ss:ebp+0xC]
	mov eax, dword [ds:edx]
	imul eax, eax
	xchg eax, ecx
	mov eax, dword [ds:edx+0x4]
	imul eax, eax
	add eax, ecx
	xchg eax, ecx
	mov eax, dword [ds:edx+0x8]
	imul eax, eax
	add eax, ecx
	push eax; store V2 module for future FPU manipulations.

	fild dword [ss:esp]
	pop eax
	fild dword [ss:esp]
	pop eax
	fild dword [ss:esp]
	pop eax

	fxch st2
	fsqrt
	fxch
	fsqrt
	fmul st0, st1
	fstp st1
	fxch
	fdiv st0, st1

	; get acos
	fst st1
	fmul st0, st0
	fld1
	fsub st0, st1
	fsqrt
	fstp st1
	fxch
	fpatan

	mov esp, ebp
	pop ebp
	retn]])

-- takes amount of integers, num1, num2, num3 ... Returns greatest common divisor.
local GetGCD = mem.asmproc([[
	push ebp
	mov ebp, esp
	push ebx
	push edi
	push esi

	mov edi, dword [ss:ebp+0x8]; amount of input
	lea esi, dword [ss:ebp+0xC]; input ptr
	xor ebx, ebx; accumulated unsigned GCD
	test edi, edi
	jle @all_zero

	@next_input:
	mov eax, dword [ds:esi]
	add esi, 0x4
	test eax, eax
	jge @have_magnitude
	; NEG intentionally leaves INT_MIN as 0x80000000, which is its correct
	; unsigned magnitude.  DIV below operates on unsigned magnitudes.
	neg eax

	@have_magnitude:
	test eax, eax
	je @continue
	test ebx, ebx
	jne @reduce
	mov ebx, eax
	jmp @continue

	@reduce:
	mov ecx, eax
	mov eax, ebx

	@euclid:
	xor edx, edx
	div ecx
	mov eax, ecx
	mov ecx, edx
	test ecx, ecx
	jne @euclid
	mov ebx, eax

	@continue:
	dec edi
	jne @next_input

	mov eax, ebx
	test eax, eax
	je @all_zero
	; 2^31 has no positive signed representation for VectorMul's IDIV.
	; 2^30 is still an exact common divisor in this sole edge case and keeps
	; the normalized component's sign (-2 instead of a sign-flipped +1).
	cmp eax, 0x80000000
	jne @end
	shr eax, 1
	jmp @end

	@all_zero:
	mov eax, 1; keep zero-vector normalization division-safe

	@end:
	pop esi
	pop edi
	pop ebx
	mov esp, ebp
	pop ebp
	retn]])

Pathfinder.GetGCD = GetGCD

-- Takes two points, returns vector from first to second
local MakeVec3D = mem.asmproc([[
	push ecx
	push edi

	mov edx, dword [ss:esp+0xC]; From
	mov ecx, dword [ss:esp+0x10]; To
	mov edi, dword [ss:esp+0x14]; Dest

	mov eax, dword [ds:ecx]
	sub eax, dword [ds:edx]
	mov dword [ds:edi], eax

	mov eax, dword [ds:ecx+0x4]
	sub eax, dword [ds:edx+0x4]
	mov dword [ds:edi+0x4], eax

	mov eax, dword [ds:ecx+0x8]
	sub eax, dword [ds:edx+0x8]
	mov dword [ds:edi+0x8], eax

	pop edi
	pop ecx

	retn 0xC]])

-- Ignores Z coordinate
local MakeVec2D = mem.asmproc([[
	push ecx
	push edi

	mov edx, dword [ss:esp+0xC]; From
	mov ecx, dword [ss:esp+0x10]; To
	mov edi, dword [ss:esp+0x14]; Dest

	mov eax, dword [ds:ecx]
	sub eax, dword [ds:edx]
	mov dword [ds:edi], eax

	mov eax, dword [ds:ecx+0x4]
	sub eax, dword [ds:edx+0x4]
	mov dword [ds:edi+0x4], eax

	mov dword [ds:edi+0x8], 0

	pop edi
	pop ecx

	retn]])

local VectorMul = mem.asmproc([[
	push edi
	push esi
	push ebx

	mov ebx, dword [ss:esp+0x10]; From
	mov esi, dword [ss:esp+0x14]; To
	mov edi, dword [ss:esp+0x18]; Dest

	; calc X
	mov eax, dword [ds:ebx+0x4]
	mov ecx, dword [ds:esi+0x8]
	imul eax, ecx
	mov edx, eax

	mov eax, dword [ds:ebx+0x8]
	mov ecx, dword [ds:esi+0x4]
	imul eax, ecx
	sub edx, eax

	mov dword [ds:edi], edx

	; calc Y
	mov eax, dword [ds:ebx+0x8]
	mov ecx, dword [ds:esi]
	imul eax, ecx
	mov edx, eax

	mov eax, dword [ds:ebx]
	mov ecx, dword [ds:esi+0x8]
	imul eax, ecx
	sub edx, eax

	mov dword [ds:edi+0x4], edx

	; calc Z
	mov eax, dword [ds:ebx]
	mov ecx, dword [ds:esi+0x4]
	imul eax, ecx
	mov edx, eax

	mov eax, dword [ds:ebx+0x4]
	mov ecx, dword [ds:esi]
	imul eax, ecx
	sub edx, eax

	mov dword [ds:edi+0x8], edx

	; simplify vector to avoid integer overflow
	push dword [ds:edi+0x8]
	push dword [ds:edi+0x4]
	push dword [ds:edi]
	push 3
	call absolute ]] .. GetGCD .. [[;
	add esp, 0x10
	mov ecx, eax

	mov eax, dword [ds:edi]
	cdq
	idiv ecx
	mov dword [ds:edi], eax

	mov eax, dword [ds:edi+0x4]
	cdq
	idiv ecx
	mov dword [ds:edi+0x4], eax

	mov eax, dword [ds:edi+0x8]
	cdq
	idiv ecx
	mov dword [ds:edi+0x8], eax

	pop ebx
	pop esi
	pop edi

	retn 0xC]])

-- takes X, Y, Z, VertexIds List, VertexesCount,
-- returns 1 in eax if point is in projection of polygon, defined by vertex list.
-- mem.call(Pathfinder.PointInProjection, 0, X, Y, Z, VertexIds, VertexesCount)
-- mem.call(Pathfinder.PointInProjection, 0, -32,	2214,	-26, Map.Facets[1411].VertexIds["?ptr"], Map.Facets[1411].VertexesCount)
local PointInProjection = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi
	push esi
	sub esp, 0x28
	mov edi, esp

	mov eax, dword [ss:ebp+0x8]
	mov dword [ds:edi], eax
	mov eax, dword [ss:ebp+0xC]
	mov dword [ds:edi+0x4], eax
	mov eax, dword [ss:ebp+0x10]
	mov dword [ds:edi+0x8], eax

	fldpi; Pi to check 180 deg angles
	fldz; 0.00 to accumulate total angle

	dec dword [ss:ebp+0x18]
	xor ecx, ecx
	dec ecx
	mov dword [ss:edi+0x24], ecx
	mov eax, dword [ss:ebp+0x18]
	jmp @start

	@rep:
	mov eax, ecx
	@start:
	shl eax, 1
	add eax, dword [ss:ebp+0x14]; VertexIds List
	movzx eax, word [ds:eax]; Vertex Id
	imul eax, eax, 0x6
	add eax, dword [ds:]] .. MapVertexesPtr .. [[]; MapVertexes ptr - 0x6f3c7c for indoor, custom - for outdoor

	movsx edx, word [ds:eax]
	mov dword [ds:edi+0xC], edx
	movsx edx, word [ds:eax+0x2]
	mov dword [ds:edi+0x10], edx
	movsx edx, word [ds:eax+0x4]
	mov dword [ds:edi+0x14], edx

	mov eax, ecx
	inc eax
	shl eax, 1
	add eax, dword [ss:ebp+0x14]; VertexIds List
	movzx eax, word [ds:eax]; Vertex Id
	imul eax, eax, 0x6
	add eax, dword [ds:]] .. MapVertexesPtr .. [[]; MapVertexes ptr - 0x6f3c7c for indoor, custom - for outdoor

	movsx edx, word [ds:eax]
	mov dword [ds:edi+0x18], edx
	movsx edx, word [ds:eax+0x2]
	mov dword [ds:edi+0x1C], edx
	movsx edx, word [ds:eax+0x4]
	mov dword [ds:edi+0x20], edx

	mov eax, dword [ds:edi+0xC]
	cmp eax, dword [ds:edi+0x18]
	jne @nodouble

	mov eax, dword [ds:edi+0x10]
	cmp eax, dword [ds:edi+0x1C]
	jne @nodouble

	mov eax, dword [ds:edi+0x14]
	cmp eax, dword [ds:edi+0x20]
	jne @nodouble
	jmp @con

	@nodouble:
	mov edx, edi
	add edx, 0xC
	push edx
	push edx
	push edi
	call absolute ]] .. MakeVec3D .. [[;

	mov edx, edi
	add edx, 0x18
	push edx
	push edx
	push edi
	call absolute ]] .. MakeVec3D .. [[;

	mov edx, edi
	add edx, 0xC
	push edx
	add edx, 0xC
	push edx
	call absolute ]] .. GetAngleVec .. [[;
	add esp, 0x8

	fldz
	fxch
	fst st1
	fsub st0, st3
	fabs
	push 100
	fild dword [ds:esp]
	fmul st0, st1
	frndint
	fist dword [ds:esp]
	fcompp
	pop eax
	cmp eax, 2
	;fcomi st2; compare angle in st0 with Pi in st2
	jle @atedge

	;check Z val of vector mul of V1 and V2
	mov eax, dword [ss:edi+0xC]
	mov edx, dword [ss:edi+0x1C]
	imul eax, edx
	xchg eax, ecx
	mov eax, dword [ss:edi+0x10]
	mov edx, dword [ss:edi+0x18]
	imul eax, edx
	xchg eax, ecx
	sub eax, ecx
	cmp eax, 0
	jle @neg
	faddp st1, st0
	jmp @con

	@neg:
	fsubp st1, st0

	@con:
	inc dword [ss:edi+0x24]
	mov ecx, dword [ss:edi+0x24]
	cmp ecx, dword [ss:ebp+0x18]
	jl @rep

	fdiv st0, st1
	fabs
	push 0xA
	fild dword [ds:esp]
	fmul st0, st1
	fistp dword [ds:esp]
	fcomp
	pop eax
	cmp eax, 0x14
	jge @inside
	fcomp
	xor eax, eax
	jmp @end

	@atedge:
	fcompp

	@inside:
	fcomp
	xor eax, eax
	inc eax

	@end:
	add esp, 0x28
	pop esi
	pop edi
	mov esp, ebp
	pop ebp
	retn 0x14]])

Pathfinder.PointInProjection = PointInProjection

-- takes three points, returns 1 in eax, if they are belong to same line.
local PointsOnLine = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi
	sub esp, 0x24
	mov edi, esp

	push edi
	push dword [ss:ebp+0xC]
	push dword [ss:ebp+0x8]
	call absolute ]] .. MakeVec3D ..[[;

	lea eax, dword [ds:edi+0xC]
	push eax
	push dword [ss:ebp+0x10]
	push dword [ss:ebp+0x8]
	call absolute ]] .. MakeVec3D ..[[;

	lea eax, dword [ds:edi+0x18]
	push eax
	lea eax, dword [ds:edi+0xC]
	push eax
	push edi
	call absolute ]] .. VectorMul .. [[;

	mov eax, dword [ds:edi+0x18]
	mov edx, dword [ds:edi+0x1C]
	mov ecx, dword [ds:edi+0x20]

	test eax, eax
	jne @nequ
	test ecx, ecx
	jne @nequ
	test edx, edx
	jne @nequ
	xor eax, eax
	inc eax
	jmp @end

	@nequ:
	xor eax, eax

	@end:
	add esp, 0x24
	pop edi
	mov esp, ebp
	pop ebp
	retn 0xC]])

-- Takes three vertexes and destination ptr (16 bytes), returns A, B, C, D params of plane function (Ax + Bx + Cx + D = 0)
local GetPlaneDefiners = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi
	push esi
	lea edi, dword [ss:ebp+0x8]

	; calc vertex mul
	mov eax, dword [ds:edi+0x4]
	push eax
	push eax
	push dword [ds:edi]
	call absolute ]] .. MakeVec3D .. [[;

	mov eax, dword [ds:edi+0x8]
	push eax
	push eax
	push dword [ds:edi]
	call absolute ]] .. MakeVec3D .. [[;

	push dword [ds:edi+0xC]
	push dword [ds:edi+0x4]
	push dword [ds:edi+0x8]
	call absolute ]] .. VectorMul .. [[;

	; calc D
	; - V1.X*VV.X - V1.Y*VV.Y - V1.Z*VV.Z
	mov esi, dword [ds:edi+0xC]
	mov edi, dword [ds:edi]
	xor edx, edx

	mov eax, dword [ds:edi]
	mov ecx, dword [ds:esi]
	imul eax, ecx
	add edx, eax

	mov eax, dword [ds:edi+0x4]
	mov ecx, dword [ds:esi+0x4]
	imul eax, ecx
	add edx, eax

	mov eax, dword [ds:edi+0x8]
	mov ecx, dword [ds:esi+0x8]
	imul eax, ecx
	add edx, eax

	neg edx
	mov dword [ds:esi+0xC], edx
	mov eax, esi

	pop esi
	pop edi
	mov esp, ebp
	pop ebp
	retn 0x10]])

Pathfinder.GetPlaneDefiners = GetPlaneDefiners

-- Takes Facet ptr and destination. Returns destination in eax on success,
-- or zero for a facet that cannot define a plane.
local GetFacetPlaneDefiners = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi
	push esi
	sub esp, 0x24
	mov edi, esp

	mov eax, dword [ss:ebp+0x8]
	cmp byte [ds:eax+0x5d], 3; VertexesCount
	jb @fault

	; choose vertexes
	mov ecx, dword [ds:eax+0x30]; VertexIds
	xor eax, eax

	;1 always first vertex
	movzx edx, word [ds:ecx]
	mov dword [ds:edi], edx

	@v2rep:
	;2 is the first vertex with a different id
	add eax, 0x2
	mov edx, dword [ss:ebp+0x8]
	movzx edx, byte [ds:edx+0x5d]; VertexesCount
	shl edx, 1
	cmp eax, edx
	jae @fault
	movzx edx, word [ds:ecx+eax]
	cmp edx, dword [ds:edi]
	je @v2rep
	mov dword [ds:edi+0xC], edx

	;3 choose any not on line with previous two
	add eax, 0x2
	mov edx, dword [ss:ebp+0x8]
	movzx ecx, byte [ds:edx+0x5d]; VertexesCount
	shl ecx, 1
	cmp eax, ecx
	jae @fault
	mov ecx, dword [ds:edx+0x30]; VertexIds
	movzx edx, word [ds:ecx+eax]
	mov dword [ds:edi+0x18], edx
	push eax

	; setup vertex coords
	xor ecx, ecx
	@rep1:
		mov eax, ecx
		imul eax, 0xC
		lea eax, dword [ds:edi+eax]
		mov esi, dword [ds:eax]; VertexId
		imul esi, esi, 0x6
		add esi, dword [ds:]] .. MapVertexesPtr .. [[]; MapVertexes ptr - 0x6f3c7c for indoor, custom - for outdoor

		movsx edx, word [ds:esi]
		mov dword [ds:eax], edx
		movsx edx, word [ds:esi+0x2]
		mov dword [ds:eax+0x4], edx
		movsx edx, word [ds:esi+0x4]
		mov dword [ds:eax+0x8], edx

		inc ecx
		cmp ecx, 3
		jl @rep1

	lea eax, dword [ds:edi+0x18]
	push eax
	lea eax, dword [ds:edi+0xC]
	push eax
	push edi
	call absolute ]] .. PointsOnLine .. [[;
	test eax, eax
	je @con

	pop eax
	; The first two local slots now contain expanded coordinates rather than
	; vertex ids.  On retries, expand only the new third vertex.
	add eax, 0x2
	mov edx, dword [ss:ebp+0x8]
	movzx ecx, byte [ds:edx+0x5d]; VertexesCount
	shl ecx, 1
	cmp eax, ecx
	jae @fault
	mov ecx, dword [ds:edx+0x30]; VertexIds
	movzx edx, word [ds:ecx+eax]
	mov dword [ds:edi+0x18], edx
	push eax
	mov ecx, 2
	jmp @rep1

	@con:
	pop eax
	push dword [ss:ebp+0xC]
	lea eax, dword [ds:edi+0x18]
	push eax
	lea eax, dword [ds:edi+0xC]
	push eax
	push edi
	call absolute ]] .. GetPlaneDefiners .. [[;
	jmp @end

	@fault:
	xor eax, eax

	@end:
	add esp, 0x24
	pop esi
	pop edi
	mov esp, ebp
	pop ebp
	retn 0x8]])

Pathfinder.GetFacetPlaneDefiners = GetFacetPlaneDefiners

-- takes point belonging to line, line's vector, plane definers, destination ptr, returns point of intersection.
local PlaneLineIntersect = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi
	push esi

	; calc divisor
	;(PlaneV.X*lV.X + PlaneV.Y*lV.Y + PlaneV.Z*lV.Z)
	mov edi, dword [ss:ebp+0xC]
	mov esi, dword [ss:ebp+0x10]

	mov eax, dword [ds:edi]
	mov ecx, dword [ds:esi]
	imul eax, ecx
	mov edx, eax

	mov eax, dword [ds:edi+0x4]
	mov ecx, dword [ds:esi+0x4]
	imul eax, ecx
	add edx, eax

	mov eax, dword [ds:edi+0x8]
	mov ecx, dword [ds:esi+0x8]
	imul eax, ecx
	add edx, eax
	test edx, edx
	je @noint

	; calc divident
	; -1*(PlaneV.X*lV0.X + PlaneV.Y*lV0.Y + PlaneV.Z*lV0.Z + PlaneV.D)
	push edx
	mov edi, dword [ss:ebp+0x8]

	mov eax, dword [ds:edi]
	mov ecx, dword [ds:esi]
	imul eax, ecx
	mov edx, eax

	mov eax, dword [ds:edi+0x4]
	mov ecx, dword [ds:esi+0x4]
	imul eax, ecx
	add edx, eax

	mov eax, dword [ds:edi+0x8]
	mov ecx, dword [ds:esi+0x8]
	imul eax, ecx
	add edx, eax

	add edx, dword [ds:esi+0xC]
	neg edx

	; calc t
	push edx
	fild dword [ss:esp+0x4]
	fild dword [ss:esp]
	fdiv st0, st1
	fstp st1
	add esp, 0x8

	; calc new point
	mov esi, dword [ss:ebp+0xC]

	push dword [ds:esi]
	fild dword [ss:esp]
	fmul st0, st1
	fistp dword [ss:esp]
	mov eax, dword [ds:edi]
	add dword [ss:esp], eax

	push dword [ds:esi+0x4]
	fild dword [ss:esp]
	fmul st0, st1
	fistp dword [ss:esp]
	mov eax, dword [ds:edi+0x4]
	add dword [ss:esp], eax

	push dword [ds:esi+0x8]
	fild dword [ss:esp]
	fmul st0, st1
	fistp dword [ss:esp]
	mov eax, dword [ds:edi+0x8]
	add dword [ss:esp], eax

	pop eax; Z
	pop ecx; Y
	pop edx; X
	fcomp; get rid of t in fpu stack.

	mov esi, dword [ds:ebp+0x14]
	mov dword [ds:esi], edx
	mov dword [ds:esi+0x4], ecx
	mov dword [ds:esi+0x8], eax
	jmp @end

	@noint:
	mov esi, dword [ds:ebp+0x14]
	mov eax, -30000
	mov dword [ds:esi], eax
	mov dword [ds:esi+0x4], eax
	mov dword [ds:esi+0x8], eax

	@end:
	mov eax, esi
	pop esi
	pop edi
	mov esp, ebp
	pop ebp
	retn 0x10]])

Pathfinder.PlaneLineIntersect = PlaneLineIntersect

------------------------------------------------------
--					Trace line  					--
------------------------------------------------------

-- mem.call(Pathfinder.AreaFromPoint, 0, Party.X, Party.Y, Party.Z)
-- takes X, Y, Z, returns area id (in indoor maps - room id)
local AreaFromPoint = mem.asmproc([[
	push ebp
	mov ebp, esp
	cmp dword [ds:0x6BE1E0], 1; is indoor
	je @indoor

	; Outdoor rooms are laid out as a 55 by 55 grid.  Validate each
	; coordinate independently before converting it to a linear room id;
	; validating only the final id lets an out-of-range Y alias another row.
	mov eax, dword [ds:]] .. MapVertexesPtr .. [[]
	test eax, eax
	je @end

	mov eax, dword [ss:ebp+0x8]
	cmp eax, ]] .. OutdoorBoundaries.MinX .. [[;
	jl @fault
	cmp eax, ]] .. OutdoorBoundaries.MaxX .. [[;
	jg @fault
	sub eax, ]] .. OutdoorBoundaries.MinX .. [[;
	sar eax, 10
	imul eax, 55

	mov ecx, dword [ss:ebp+0xC]
	cmp ecx, ]] .. OutdoorBoundaries.MinY .. [[;
	jl @fault
	cmp ecx, ]] .. OutdoorBoundaries.MaxY .. [[;
	jg @fault
	sub ecx, ]] .. OutdoorBoundaries.MinY .. [[;
	sar ecx, 10

	add eax, ecx
	inc eax
	jmp @end

	@fault:
	xor eax,eax
	jmp @end

	@indoor:
	mov ecx, 0x6BE248
	push dword [ss:ebp+0x10]; Z
	push dword [ss:ebp+0xC]; Y
	push dword [ss:ebp+0x8]; X
	call absolute 0x49ABA0
	jmp @end

	@end:
	mov esp, ebp
	pop ebp
	retn 0xC]])

Pathfinder.AreaFromPoint = AreaFromPoint

--~ FromX, FromY, FromZ = XYZ(Party)
--~ ToX, ToY, ToZ = XYZ(Map.Monsters[0])
--~ print(mem.call(Pathfinder.TraceLineAsm, 0, 0, 0, FromX, FromY, FromZ, ToX, ToY, ToZ))
local TraceLineAsm = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi
	push esi
	sub esp, 0x80
	mov edi, esp

	; Get room
	mov ecx, 0x6BE248
	push dword [ss:ebp+0x18]; Z
	push dword [ss:ebp+0x14]; Y
	push dword [ss:ebp+0x10]; X
	call absolute ]] .. AreaFromPoint .. [[; room from point - 0x4980ba
	test eax, eax
	je @fault
	mov dword [ss:edi], eax

	; calc Dist
	push dword [ss:ebp+0x18]
	push dword [ss:ebp+0x14]
	push dword [ss:ebp+0x10]
	push dword [ss:ebp+0x24]
	push dword [ss:ebp+0x20]
	push dword [ss:ebp+0x1C]
	call absolute ]] .. GetDistAsm .. [[;
	mov dword [ss:edi+0x4], eax

	; calc line bounding box
	mov eax, dword [ss:ebp+0x10]
	mov ecx, dword [ss:ebp+0x1c]
	cmp eax, ecx
	jl @con1
	xchg eax, ecx
	@con1:
	mov dword [ss:edi+0x8], eax; MinX
	mov dword [ss:edi+0xC], ecx; MaxX

	mov eax, dword [ss:ebp+0x14]
	mov ecx, dword [ss:ebp+0x20]
	cmp eax, ecx
	jl @con2
	xchg eax, ecx
	@con2:
	mov dword [ss:edi+0x10], eax; MinY
	mov dword [ss:edi+0x14], ecx; MaxY

	mov eax, dword [ss:ebp+0x18]
	mov ecx, dword [ss:ebp+0x24]
	cmp eax, ecx
	jl @con3
	xchg eax, ecx
	@con3:
	mov dword [ss:edi+0x18], eax; MinZ
	mov dword [ss:edi+0x1C], ecx; MaxZ

	; Get line vector
	lea eax, dword [ds:edi+0x28]
	push eax
	lea eax, dword [ss:ebp+0x10]
	push eax
	lea eax, dword [ss:ebp+0x1C]
	push eax
	call absolute ]] .. MakeVec3D .. [[;

	; Get walls list
	mov dword [ds:edi+0x7c], 0
	mov eax, dword [ss:edi]
	imul eax, dword [ds:]] .. RoomSizePtr .. [[]; MapRoom size
	add eax, dword [ds:]] .. MapRoomsPtr .. [[]; contain Rooms ptr, indoor - 0x6f3c94, outdoor - custom
	mov edx, dword [ds:]] .. RoomWallsCountOffsetPtr .. [[]
	movzx ecx, word [ds:eax+edx]; walls count
	mov edx, dword [ds:]] .. RoomWallsPtrOffsetPtr .. [[]
	mov eax, dword [ds:eax+edx]; walls ptr
	mov dword [ss:edi+0x20], eax
	mov dword [ss:edi+0x24], ecx
	jmp @rep

	; Get floors list
	@floorsCheck:
	inc dword [ds:edi+0x7c]
	mov eax, dword [ss:edi]
	imul eax, dword [ds:]] .. RoomSizePtr .. [[]; MapRoom size
	add eax, dword [ds:]] .. MapRoomsPtr .. [[]; contain Rooms ptr, indoor - 0x6f3c94, outdoor - custom
	mov edx, dword [ds:]] .. RoomFloorsCountOffsetPtr .. [[]
	movzx ecx, word [ds:eax+edx]; floors count
	mov edx, dword [ds:]] .. RoomFloorsPtrOffsetPtr .. [[]
	mov eax, dword [ds:eax+edx]; floors ptr
	mov dword [ss:edi+0x20], eax
	mov dword [ss:edi+0x24], ecx
	jmp @rep

	; Get ceils list
	@CeilsCheck:
	inc dword [ds:edi+0x7c]
	mov eax, dword [ss:edi]
	imul eax, dword [ds:]] .. RoomSizePtr .. [[]; MapRoom size
	add eax, dword [ds:]] .. MapRoomsPtr .. [[]; contain Rooms ptr, indoor - 0x6f3c94, outdoor - custom
	mov edx, dword [ds:]] .. RoomCeilsCountOffsetPtr .. [[]
	movzx ecx, word [ds:eax+edx]; ceils count
	mov edx, dword [ds:]] .. RoomCeilsPtrOffsetPtr .. [[]
	mov eax, dword [ds:eax+edx]; ceils ptr
	mov dword [ss:edi+0x20], eax
	mov dword [ss:edi+0x24], ecx

	; check every item
	@rep:
		dec dword [ss:edi+0x24]
		jl @exitrep
		mov edx, dword [ss:edi+0x20]
		mov eax, dword [ss:edi+0x24]
		shl eax, 1
		movzx eax, word [ds:edx+eax]

		imul eax, eax, 96; Facet size
		add eax, dword [ds:]] .. MapFacetsPtr .. [[]; MapFacets ptr, indoor - 0x6f3c84, outdoor - custom
		cmp byte [ds:eax+0x5d], 3; VertexesCount
		jl @rep

		mov edx, dword [ss:edi+0x1C]; MaxZ
		cmp dx, word [ds:eax+0x58]; MinZ
		jl @rep

		mov edx, dword [ss:edi+0x18]; MinZ
		cmp dx, word [ds:eax+0x5A]; MaxZ
		jg @rep

		mov edx, dword [ss:edi+0xC]; MaxX
		cmp dx, word [ds:eax+0x50]; MinX
		jl @rep

		mov edx, dword [ss:edi+0x8]; MinX
		cmp dx, word [ds:eax+0x52]; MaxX
		jg @rep

		mov edx, dword [ss:edi+0x14]; MaxY
		cmp dx, word [ds:eax+0x54]; MinY
		jl @rep

		mov edx, dword [ss:edi+0x10]; MinY
		cmp dx, word [ds:eax+0x56]; MaxY
		jg @rep

		; check for Invisible & Untouchable
		mov edx, dword [ds:eax+0x2c]
		bt edx, 0xd
		jnc @visible
		bt edx, 0x1d
		jc @rep

		@visible:

		; choose vertexes
		mov edx, dword [ds:eax+0x30]
		mov dword [ds:edi+0x74], edx
		movzx edx, byte [ds:eax+0x5d]
		mov dword [ds:edi+0x78], edx

		lea edx, dword [ds:edi+0x58]
		push edx
		push eax
		call absolute ]] .. GetFacetPlaneDefiners .. [[;
		test eax, eax
		je @rep

		lea eax, dword [ds:edi+0x68]; Destination
		push eax
		lea eax, dword [ds:edi+0x58]; Plane definers
		push eax
		lea eax, dword [ds:edi+0x28]; Line vector
		push eax
		lea eax, dword [ss:ebp+0x10]; From point
		push eax
		call absolute ]] .. PlaneLineIntersect .. [[;

		push dword [ds:edi+0x70]; Z
		push dword [ds:edi+0x6C]; Y
		push dword [ds:edi+0x68]; X
		push dword [ss:ebp+0x24]
		push dword [ss:ebp+0x20]
		push dword [ss:ebp+0x1C]
		call absolute ]] .. GetDistAsm .. [[;
		cmp eax, dword [ss:edi+0x4]
		jg @rep

		push dword [ds:edi+0x70]; Z
		push dword [ds:edi+0x6C]; Y
		push dword [ds:edi+0x68]; X
		push dword [ss:ebp+0x18]
		push dword [ss:ebp+0x14]
		push dword [ss:ebp+0x10]
		call absolute ]] .. GetDistAsm .. [[;
		cmp eax, dword [ss:edi+0x4]
		jg @rep

		push dword [ds:edi+0x78]; VertexesCount
		push dword [ds:edi+0x74]; VertexIds
		push dword [ds:edi+0x70]; Z
		push dword [ds:edi+0x6C]; Y
		push dword [ds:edi+0x68]; X
		call absolute ]] .. PointInProjection .. [[;
		test eax, eax
		je @rep

		jmp @fault

	@exitrep:
	cmp dword [ds:edi+0x7c], 1
	jl @floorsCheck
	cmp dword [ds:edi+0x7c], 2
	jl @CeilsCheck

	xor eax, eax
	inc eax
	jmp @end

	@fault:
	xor eax, eax

	@end:
	add esp, 0x80
	pop esi
	pop edi
	mov esp, ebp
	pop ebp
	retn 0x20]])

Pathfinder.TraceLineAsm = TraceLineAsm

------------------------------------------------------
--					GetFloorLevel					--
------------------------------------------------------
-- Unlike Map.GetFloorLevel, does not mess game data, when executed in separate thread

-- takes X, Y, Z, returns floor level in eax, facetid in ecx
-- mem.call(Pathfinder.AltGetFloorLevelAsm, 0, Party.X, Party.Y, Party.Z)
local AltGetFloorLevelAsm = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi
	push esi
	sub esp, 0x28
	mov edi, esp
	mov dword [ds:edi+0x10], 0x0
	mov dword [ds:edi+0x14], 0x0
	mov dword [ds:edi+0x18], 0x20

	mov ecx, 0x6BE248
	add dword [ss:ebp+0x10], 0xA
	push dword [ss:ebp+0x10]; Z
	add dword [ss:esp], 0x64
	push dword [ss:ebp+0xC]; Y
	push dword [ss:ebp+0x8]; X
	call absolute ]] .. AreaFromPoint .. [[; room from point - 0x4980ba
	test eax, eax
	push -1; facet ids list in stack border
	jne @con

	@fault:
	pop eax
	mov eax, -30000
	xor ecx, ecx
	jmp @end

	@con:
	imul eax, dword [ds:]] .. RoomSizePtr .. [[]; MapRoom size
	add eax, dword [ds:]] .. MapRoomsPtr .. [[]; contain Rooms ptr, indoor - 0x6f3c94, outdoor - custom
	mov edx, dword [ds:]] .. RoomFloorsCountOffsetPtr .. [[]
	movzx ecx, word [ds:eax+edx]; floors count
	mov edx, dword [ds:]] .. RoomFloorsPtrOffsetPtr .. [[]
	mov eax, dword [ds:eax+edx]; floors ptr
	mov esi, ecx
	imul esi, esi, 2
	add esi, eax

	@rep:
		sub esi, 2
		dec ecx
		cmp ecx, 0
		jl @con2

		movzx eax, word [ds:esi]; Facet id
		imul eax, eax, 96; Facet size
		add eax, dword [ds:]] .. MapFacetsPtr .. [[]; MapFacets ptr, indoor - 0x6f3c84, outdoor - custom
		cmp byte [ds:eax+0x5d], 3; VertexesCount
		jl @rep

		mov edx, dword [ss:ebp+0x10]; Z
		cmp dx, word [ds:eax+0x58]; MinZ
		jl @rep

		mov edx, dword [ss:ebp+0x8]; X
		cmp dx, word [ds:eax+0x50]; MinX
		jl @rep

		cmp dx, word [ds:eax+0x52]; MaxX
		jg @rep

		mov edx, dword [ss:ebp+0xC]; Y
		cmp dx, word [ds:eax+0x54]; MinY
		jl @rep

		cmp dx, word [ds:eax+0x56]; MaxY
		jg @rep

		push ecx
		push eax

		push edi
		push eax
		call absolute ]] .. GetFacetPlaneDefiners .. [[;
		test eax, eax
		jne @planeReady
		pop eax; saved Facet ptr
		pop ecx; floors counter
		jmp @rep

		@planeReady:

		lea eax, dword [ds:edi+0x1C]
		push eax
		push edi
		lea eax, dword [ds:edi+0x10]
		push eax
		lea eax, dword [ss:ebp+0x8]
		push eax
		call absolute ]] .. PlaneLineIntersect .. [[;

		pop eax
		movzx edx, byte [ds:eax+0x5d]; VertexesCount
		push edx
		push dword [ds:eax+0x30]; VertexIds array
		push dword [ds:edi+0x24]
		push dword [ds:edi+0x20]
		push dword [ds:edi+0x1C]; X,Y,Z
		call absolute ]] .. PointInProjection .. [[;
		pop ecx
		test eax, eax
		je @rep

		mov eax, dword [ds:edi+0x24]; intersection Z
		push eax
		movzx eax, word [ds:esi]; FacetId
		push eax
		jmp @rep

	@con2:
	mov eax, dword [ss:esp]
	cmp eax, -1
	je @fault

	mov esi, -30000

	@rep2:
		pop ecx
		pop eax
		cmp eax, esi
		jle @con3
		mov esi, eax
		mov dword [ss:ebp+0x10], ecx
		@con3:
		mov eax, dword [ss:esp]
		cmp eax, -1
		jne @rep2

	mov eax, esi
	mov ecx, dword [ss:ebp+0x10]
	add esp, 0x4

	@end:
	add esp, 0x28
	pop esi
	pop edi
	mov esp, ebp
	pop ebp
	retn 0xC]])

Pathfinder.AltGetFloorLevelAsm = AltGetFloorLevelAsm

------------------------------------------------------

-- mem.call(DirectionToPointAsm, 0, -5456, 4981, -5456, 4981)
-- Takes x1,y1,x2,y2, returns direction (0-2048) in eax and distance in ecx
local DirectionToPointAsm = mem.asmproc([[
	push ebp
	mov ebp, esp

	; get X (edx), Y (ecx) and Hy (eax, st0)
	push dword [ss:ebp+0x14]
	push dword [ss:ebp+0x10]
	push dword [ss:ebp+0xc]
	push dword [ss:ebp+0x8]
	call absolute ]] .. GetDistXYAsm .. [[;
	mov esp, ebp
	push eax
	test eax, eax
	jne @HaveDirection
	; GetDistXYAsm deliberately returns its floating result in ST0.
	; Pop it even for coincident points so repeated calls do not rotate x87 TOP.
	fstp st0
	jmp @end

	@HaveDirection:

	; get Y
	mov eax, ecx
	call absolute ]] .. absAsm .. [[;

	; move Y to st0 (Hy to st1), divide.
	push 0
	push eax
	fild qword [ss:esp]
	fdiv st0, st1

	; get asin
	fst st1
	fmul st0, st0
	fld1
	fsub st0, st1
	fsqrt
	fstp st1
	fpatan

	; get raw angle
	fst st1
	push 0x3FF921FB; rad(90)
	push 0x54442D28
	fld qword [ss:esp]
	fdiv st1, st0
	fstp st2

	push 0
	push 0x200
	fild qword [ss:esp]
	fmul st1, st0
	fstp st2
	fist dword [ss:esp]
	fstp st0
	fstp st0
	pop eax

	; set phase
	cmp edx, 0
	jl @p23
	cmp ecx, 0
	jge @end
	jmp @IV

	@p23:
	cmp ecx, 0
	jl @III
	jmp @II

	@II:
	sub eax, 0x400
	neg eax
	jmp @end
	@III:
	add eax, 0x400
	jmp @end
	@IV:
	sub eax, 0x800
	neg eax

	@end:
	mov ecx, dword [ss:ebp-0x4]
	mov esp, ebp
	pop ebp
	retn]])

-- takes X, Y, Z, Radius, FromX, FromY, returns side shifts in eax and ecx
-- gives correct shifts only for 45 degrees based angles.
local CheckNeighboursAsm = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi
	sub esp, 0x24
	mov edi, esp

	mov eax, dword [ss:ebp+0x8]
	mov dword [ds:edi], eax
	mov eax, dword [ss:ebp+0xC]
	mov dword [ds:edi+0x4], eax
	mov dword [ds:edi+0x8], 0

	mov eax, dword [ss:ebp+0x18]
	mov dword [ds:edi+0xC], eax
	mov eax, dword [ss:ebp+0x1C]
	mov dword [ds:edi+0x10], eax
	mov dword [ds:edi+0x14], 0

	push edi
	push edi
	lea eax, dword [ds:edi+0xC]
	push eax
	call absolute ]] .. MakeVec2D .. [[;
	add esp, 0xC

	mov eax, dword [ds:edi]
	mov dword [ds:edi+0xC], eax
	mov eax, dword [ds:edi+0x4]
	mov dword [ds:edi+0x10], eax
	mov dword [ds:edi+0x14], 1

	lea eax, dword [ds:edi+0x18]
	push eax
	lea eax, dword [ds:edi+0xC]
	push eax
	push edi
	call absolute ]] .. VectorMul .. [[;

	mov eax, dword [ds:edi+0x18]
	mov ecx, dword [ds:edi+0x1C]

	test eax, eax
	je @SetY
	mov eax, dword [ss:ebp+0x14]
	jg @SetY
	neg eax

	@SetY:
	test ecx, ecx
	je @end
	mov ecx, dword [ss:ebp+0x14]
	jg @end
	neg ecx

	@end:
	add esp, 0x24
	pop edi
	mov esp, ebp
	pop ebp
	retn 0x18]])

-- takes X, Y, Z, Radius, FromX, FromY, returns side shifts in eax and ecx
local CheckNeighboursAsm2 = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi
	sub esp, 0x18
	mov edi, esp

	mov eax, dword [ss:ebp+0x8]
	mov dword [ds:edi], eax
	mov eax, dword [ss:ebp+0xC]
	mov dword [ds:edi+0x4], eax
	mov dword [ds:edi+0x8], 0

	mov eax, dword [ss:ebp+0x18]
	mov dword [ds:edi+0xC], eax
	mov eax, dword [ss:ebp+0x1C]
	mov dword [ds:edi+0x10], eax
	mov dword [ds:edi+0x14], 0

	push edi
	push edi
	lea eax, dword [ds:edi+0xC]
	push eax
	call absolute ]] .. MakeVec2D .. [[;
	add esp, 0xC

	cmp dword [ss:edi], 0
	je @OY
	cmp dword [ss:edi+0x4], 0
	je @OX

	mov dword [ds:edi+0xC], 0
	mov dword [ds:edi+0x10], 0x10
	mov dword [ds:edi+0x14], 0

	push edi
	lea eax, dword [ds:edi+0xC]
	push eax
	call absolute ]] .. GetCosVec .. [[;
	add esp, 0x8

	fldz
	fxch
	fst st1
	fmul st0, st0
	fld1
	fsub st0, st1
	fsqrt
	fstp st1
	push dword [ss:ebp+0x14]
	fild dword [ss:esp]
	fmul st0, st1
	fild dword [ss:esp]
	fmul st0, st3
	push 0
	fistp dword [ss:esp]
	fistp dword [ss:esp+0x4]
	fcompp
	pop eax
	pop ecx

	; set phase
	cmp dword [ss:edi], 0
	jl @IoII
	jmp @IIIoIV

	@IoII:
	cmp dword [ss:edi+0x4], 0
	jl @I
	jmp @II

	@IIIoIV:
	cmp dword [ss:edi+0x4], 0
	jl @IV
	jmp @III

	@I:
	nop
	jmp @end

	@II:
	neg ecx
	jmp @end

	@III:
	nop
	jmp @end

	@IV:
	neg eax
	jmp @end

	@OX:
	mov eax, dword [ss:ebp+0x14]
	xor ecx, ecx
	jmp @end

	@OY:
	xor eax, eax
	mov ecx, dword [ss:ebp+0x14]

	@end:
	add esp, 0x18
	pop edi
	mov esp, ebp
	pop ebp
	retn 0x18]])

Pathfinder.CheckNeighboursAsm = CheckNeighboursAsm

-- takes shiftX, shiftY, FromX, FromY, FromZ, ToX, ToY, ToZ, returns 1 in eax, if there's no obstacles on the way
local TraceMonWayLines = mem.asmproc([[
	push ebp
	mov ebp, esp

	push dword [ss:ebp + 0x24]
	add dword [ss:esp], 0x28
	push dword [ss:ebp + 0x20]
	push dword [ss:ebp + 0x1c]
	push dword [ss:ebp + 0x18]
	add dword [ss:esp], 0x28
	push dword [ss:ebp + 0x14]
	push dword [ss:ebp + 0x10]
	push 0
	push 0
	call absolute ]] .. TraceLineAsm .. [[;
	test eax, eax
	je @end

	mov eax, dword [ss:ebp + 0x8]
	mov ecx, dword [ss:ebp + 0xC]
	push dword [ss:ebp + 0x24]
	add dword [ss:esp], 0x64
	push dword [ss:ebp + 0x20]
	add dword [ss:esp], ecx
	push dword [ss:ebp + 0x1c]
	add dword [ss:esp], eax
	push dword [ss:ebp + 0x18]
	add dword [ss:esp], 0x28
	push dword [ss:ebp + 0x14]
	add dword [ss:esp], ecx
	push dword [ss:ebp + 0x10]
	add dword [ss:esp], eax
	push 0
	push 0
	call absolute ]] .. TraceLineAsm .. [[;
	test eax, eax
	je @end

	mov eax, dword [ss:ebp + 0x8]
	mov ecx, dword [ss:ebp + 0xC]
	push dword [ss:ebp + 0x24]
	add dword [ss:esp], 0x64
	push dword [ss:ebp + 0x20]
	sub dword [ss:esp], ecx
	push dword [ss:ebp + 0x1c]
	sub dword [ss:esp], eax
	push dword [ss:ebp + 0x18]
	add dword [ss:esp], 0x28
	push dword [ss:ebp + 0x14]
	sub dword [ss:esp], ecx
	push dword [ss:ebp + 0x10]
	sub dword [ss:esp], eax
	push 0
	push 0
	call absolute ]] .. TraceLineAsm .. [[;
	test eax, eax
	je @end

	@end:
	mov esp, ebp
	pop ebp
	retn 0x20]])

Pathfinder.TraceMonWayLines = TraceMonWayLines

-- Takes MonId, Radius, FromX, FromY, FromZ, ToX, ToY, ToZ
-- returns 1 in eax, if monster can reach point, 0 - otherwise, and actual target Z level in ecx.
-- Uses approximation (faster, less accurate, does not use actual monster, does not crash game, when executed in separate thread).
-- mem.call(Pathfinder.TraceAsm, 0, 0, 30, Party.X, Party.Y, Party.Z, Party.X, Party.Y, Party.Z)
local TraceAsm = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi
	push esi
	sub esp, 0x14

; get shifts
	push dword [ss:ebp + 0x14]
	push dword [ss:ebp + 0x10]
	push dword [ss:ebp + 0xC]
	push dword [ss:ebp + 0x24]
	push dword [ss:ebp + 0x20]
	push dword [ss:ebp + 0x1c]
	call absolute ]] .. CheckNeighboursAsm .. [[;
	mov dword [ss:ebp - 0xC], eax
	mov dword [ss:ebp - 0x10], ecx

; if Z levels are almost same, trace lines beforehand,
; if no obstacles on the way - no need to check each step.
	push dword [ss:ebp + 0x24]
	add dword [ss:esp], 0x28
	push dword [ss:ebp + 0x20]
	push dword [ss:ebp + 0x1c]
	call absolute ]] .. AltGetFloorLevelAsm .. [[;
	mov dword [ss:ebp + 0x24], eax

	sub eax, dword [ss:ebp + 0x18]
	call absolute ]] .. absAsm .. [[;
	cmp eax, 10
	jg @skipTL

	push dword [ss:ebp + 0x24]
	push dword [ss:ebp + 0x20]
	push dword [ss:ebp + 0x1c]
	push dword [ss:ebp + 0x18]
	push dword [ss:ebp + 0x14]
	push dword [ss:ebp + 0x10]
	push dword [ss:ebp - 0x10]
	push dword [ss:ebp - 0xC]
	call absolute ]] .. TraceMonWayLines .. [[;
	mov ecx, dword [ss:ebp + 0x24]
	test eax, eax
	jne @TLsuccess

	@skipTL:

; calc limit
	push dword [ss:ebp + 0x10]
	push dword [ss:ebp + 0x14]
	push dword [ss:ebp + 0x1c]
	push dword [ss:ebp + 0x20]
	call absolute ]] .. GetDistXYAsm .. [[;
	fstp st0
	mov esi, eax
	add esp, 0x10
	; The direct trace above already failed.  Avoid dividing 0 by 0 for a
	; vertical/zero-length XY segment.
	test esi, esi
	jne @HaveTraceDistance
	xor eax, eax
	jmp @TLsuccess

	@HaveTraceDistance:
	push esi
	fild dword [ss:esp]

; calc step offsets
	mov eax, dword [ss:ebp + 0x1c]
	sub eax, dword [ss:ebp + 0x10]
	push eax
	fild dword [ss:esp]

	mov eax, dword [ss:ebp + 0x20]
	sub eax, dword [ss:ebp + 0x14]
	push eax
	fild dword [ss:esp]
	add esp, 0xC

	fdiv st0, st2; y step offset
	fxch
	fdiv st0, st2; x step offset
	fxch

; Set can fly flag
	mov eax, dword [ss:ebp + 0x8]
	imul eax, 0x344; Monster size
	add eax, ]] .. Map.Monsters["?ptr"] .. [[;
	movsx eax, byte [ds:eax+0x3a]
	mov word [ss:ebp+0xE], ax

; trace loop
	mov eax, 6
	cmp esi, eax
	jge @InitialStepReady
	mov eax, esi
	@InitialStepReady:
	mov dword [ss:ebp + 0x8], eax
	mov edi, dword [ss:ebp + 0x18]; previous Z

	mov eax, dword [ss:ebp + 0x10]; X
	mov ecx, dword [ss:ebp + 0x14]; Y
	mov edx, dword [ss:ebp + 0x18]; Z
	mov dword [ss:ebp + 0x1c], eax
	mov dword [ss:ebp + 0x20], ecx
	mov dword [ss:ebp + 0x24], edx

	@rep:
	; save previous point
		mov eax, dword [ss:ebp + 0x1c]; X
		mov ecx, dword [ss:ebp + 0x20]; Y
		mov edx, dword [ss:ebp + 0x24]; Z
		mov dword [ss:ebp - 0x14], eax
		mov dword [ss:ebp - 0x18], ecx
		mov dword [ss:ebp - 0x1C], edx

	; calc Y offset
		push dword [ss:ebp + 0x8]; steps count
		fild dword [ss:esp]
		fmul st0, st1
		fistp dword [ss:esp]
		pop eax; Y

	; calc X offset
		push dword [ss:ebp + 0x8]
		fild dword [ss:esp]
		fmul st0, st2
		fistp dword [ss:esp]
		pop edx; X

	; get new coordinates
		add edx, dword [ss:ebp + 0x10]; X
		add eax, dword [ss:ebp + 0x14]; Y

	; bake new coordinates
		mov dword [ss:ebp + 0x24], edi; Z
		mov dword [ss:ebp + 0x20], eax; Y
		mov dword [ss:ebp + 0x1c], edx; X

	; get floor level
		push dword [ss:ebp + 0x24]
		add dword [ss:esp], 0x28
		push dword [ss:ebp + 0x20]
		push dword [ss:ebp + 0x1c]
		call absolute ]] .. AltGetFloorLevelAsm .. [[;
		cmp eax, -29000
		jle @fault

		@con:
		mov dword [ss:ebp + 0x24], eax
		; if monster can fly, ignore height difference
		cmp word [ss:ebp+0xE], 1
		je @CanFly

		mov eax, edi
		sub eax, dword [ss:ebp + 0x24]
		call absolute ]] .. absAsm .. [[;
		cmp eax, 0x28
		jg @fault

		@CanFly:

	; trace lines
		push dword [ss:ebp + 0x24]
		push dword [ss:ebp + 0x20]
		push dword [ss:ebp + 0x1c]
		push dword [ss:ebp - 0x1C]
		push dword [ss:ebp - 0x18]
		push dword [ss:ebp - 0x14]
		push dword [ss:ebp - 0x10]
		push dword [ss:ebp - 0xC]
		call absolute ]] .. TraceMonWayLines .. [[;
		test eax, eax
		je @fault

	; end loop
		mov edi, dword [ss:ebp + 0x24]
		; Clamp the last step to the destination so the final 1..23 units are
		; checked instead of being silently accepted.
		cmp dword [ss:ebp + 0x8], esi
		jge @result
		add dword [ss:ebp + 0x8], 0x18
		cmp dword [ss:ebp + 0x8], esi
		jle @rep
		mov dword [ss:ebp + 0x8], esi
		jmp @rep

	@result:
; result
	xor eax, eax
	inc eax
	mov ecx, edi
	jmp @end

	@fault:
	xor eax, eax

	@end:
	fstp st0
	fstp st0
	fstp st0

	@TLsuccess:
	add esp, 0x14
	pop esi
	pop edi
	mov esp, ebp
	pop ebp
	retn]])


-- Takes X, Y, returns absolute TileId
local GetTileIdAsm = mem.asmproc([[
	push ebp
	mov ebp, esp

	; calc Tile X
	mov eax, dword [ss:ebp+0x8]
	sar eax, 9
	add eax, 0x40

	; calc Tile Y
	mov ecx, dword [ss:ebp+0xC]
	sar ecx, 9
	mov edx, 0x40
	sub edx, ecx
	mov ecx, edx
	dec ecx

	; get relative TileId
	xchg eax, ecx
	shl eax, 7
	add eax, ecx
	mov ecx, 0x6A0C70
	mov ecx, dword [ds:ecx+0xB8]
	movzx eax, byte [ds:eax+ecx]

	cmp eax, 0x5a
	jl @end

	; calc tileset id and offset
	sub eax, 0x5a
	cdq
	mov ecx, 0x24
	idiv ecx

	; get tileset offset
	mov ecx, 0x6A0C70
	add ecx, 0xa2
	movsx eax, word [ecx+eax*4]
	add eax, edx

	@end:
	mov esp, ebp
	pop ebp
	retn 0x8]])

Pathfinder.GetTileIdAsm = GetTileIdAsm

-- Takes id in eax, returns ptr in eax
local GetCellAsm = mem.asmproc([[
	imul eax, ]] .. CellItemSize .. [[;
	add eax, ]] .. AllCellsPtr .. [[;
	retn]])

-- Takes cell props (Id,X,Y,Z,StableZ,From,Cost,Length) and writes it into AllCells.
local SetCellAsm = mem.asmproc([[
	mov eax, dword [ss:esp+0x4]
	call absolute ]] .. GetCellAsm .. [[;

	; Id
	mov ecx, dword [ss:esp+0x4]
	mov word [ds:eax], cx

	; X
	mov ecx, dword [ss:esp+0x8]
	mov word [ds:eax+0x2], cx

	; Y
	mov ecx, dword [ss:esp+0xc]
	mov word [ds:eax+0x4], cx

	; Z
	mov ecx, dword [ss:esp+0x10]
	mov word [ds:eax+0x6], cx

	; StableZ
	mov ecx, dword [ss:esp+0x14]
	mov word [ds:eax+0x8], cx

	; From
	mov ecx, dword [ss:esp+0x18]
	mov word [ds:eax+0xA], cx

	; Cost
	mov ecx, dword [ss:esp+0x1C]
	mov dword [ds:eax+0xC], ecx

	; Length
	mov ecx, dword [ss:esp+0x20]
	mov dword [ds:eax+0x10], ecx

	retn]])

-- Takes x, y, z, returns 1 in eax if cell with same coordinates exist in AllCells, 0 - otherwise.
local CellExploredAsm = mem.asmproc([[
	xor eax, eax
	mov ecx, ]] .. AllCellsPtr .. [[;
	@rep:
	add ecx, ]] .. CellItemSize .. [[;
	cmp word [ds:ecx], 0
	je @end

	mov edx, dword [ss:esp+0x4]
	cmp word [ds:ecx+2], dx
	jne @rep
	mov edx, dword [ss:esp+0x8]
	cmp word [ds:ecx+4], dx
	jne @rep
	mov edx, dword [ss:esp+0xC]
	cmp word [ds:ecx+8], dx
	je @explored
	jmp @rep

	@explored:
	mov eax, 1
	@end:
	retn]])

-- Clears indexes of AllCells.
local ClearAllCellsAsm = mem.asmproc([[
	xor eax, eax
	xor ecx, ecx
	call absolute ]] .. GetCellAsm .. [[;
	@rep:
	mov word [ds:eax], 0
	add eax, ]] .. CellItemSize .. [[;
	inc ecx
	cmp ecx, ]] .. CellsAmount .. [[;
	jl @rep

	xor ecx, ecx
	mov eax, ]] .. ReachableAsm .. [[;
	@rep2:
	mov word [ds:eax], 0
	add eax, 2
	inc ecx
	cmp ecx, ]] .. CellsAmount .. [[;
	jl @rep2

	retn]])

-- takes cell id in eax, writes it into free slot of reachable cells table
local AddReachableAsm = mem.asmproc([[
	mov ecx, ]] .. ReachableAsm .. [[;
	@rep:
	cmp word [ds:ecx], 0
	je @end
	inc ecx
	inc ecx
	jmp @rep

	@end:
	mov word [ds:ecx], ax
	retn]])

-- takes id in eax, finds it in the reachable table and clears.
local RemoveReachableAsm = mem.asmproc([[
	mov ecx, ]] .. ReachableAsm .. [[;

	@rep:
	cmp word [ds:ecx], ax
	jne @con
	mov word [ds:ecx], 0
	@con:
	inc ecx
	inc ecx
	cmp ecx, ]] .. ReachableAsm + CellsAmount*2 .. [[;
	jl @rep

	retn]])

-- takes nothing, returns amount of items in reachable table in eax.
local ReachableSize = mem.asmproc([[
	mov ecx, ]] .. ReachableAsm .. [[;
	xor eax, eax

	@rep:
	cmp word [ds:ecx], 0
	je @con
	inc eax
	@con:
	inc ecx
	inc ecx
	cmp ecx, ]] .. ReachableAsm + CellsAmount*2 .. [[;
	jl @rep

	retn]])

-- takes nothing, returns cheapest reachable cell in eax.
local GetCheapestCell = mem.asmproc([[
	push esi
	push edi
	mov ecx, ]] .. ReachableAsm .. [[;
	mov esi, 1
	mov edi, 0x0fffffff

	@rep:
	movsx eax, word [ds:ecx]
	test eax, eax
	je @con
	mov edx, eax
	call absolute ]] .. GetCellAsm .. [[;
	mov eax, dword [ds:eax+0xC]; Cost
	cmp eax, edi
	jge @con
	mov edi, eax
	mov esi, edx

	@con:
	inc ecx
	inc ecx
	cmp ecx, ]] .. ReachableAsm + CellsAmount*2 .. [[;
	jl @rep

	mov eax, esi
	pop edi
	pop esi
	retn]])

-- takes facet id in eax, returns 1 in eax if facet is in allowed room, otherwise - 0.
local FacetInAllowedRoom = mem.asmproc([[
	mov ecx, dword [ss:esp+0x4]
	test ecx, ecx
	je @end

	test eax, eax
	jl @nequ

	cmp eax, dword [ds:]] .. MapFacetsCountPtr .. [[]
	jge @nequ

	imul eax, eax, 96; Facet size
	add eax, dword [ds:]] .. MapFacetsPtr .. [[]; MapFacets ptr, indoor - 0x6f3c84, outdoor - custom
	movsx eax, word [ds:eax+0x4c]
	cmp byte [ecx+eax], 1
	je @end

	@nequ:
	xor eax, eax
	jmp @exit

	@end:
	xor eax, eax
	inc eax

	@exit:
	retn]])

local ProcessorNumbers = mem.StaticAlloc(8)
Pathfinder.ProcessorNumbers = ProcessorNumbers
local GetCurrentProcessorNumberPtr = mem.GetProcAddress(
	mem.dll["kernel32"]["?ptr"], "GetCurrentProcessorNumber") or 0
local function CurrentProcessorNumber()
	if GetCurrentProcessorNumberPtr ~= 0 then
		return mem.call(GetCurrentProcessorNumberPtr, 0)
	end
	-- Windows XP does not export GetCurrentProcessorNumber.  Treat both threads
	-- as sharing a processor; CheckExecTime will then use its conservative sleep.
	return 0
end
local UpdateWorkerProcessorAsm = GetCurrentProcessorNumberPtr ~= 0
	and ("call absolute " .. GetCurrentProcessorNumberPtr)
	or "xor eax, eax"
-- print(mem.u4[Pathfinder.ProcessorNumbers], mem.u4[Pathfinder.ProcessorNumbers+4])
local AStarWayParams = mem.StaticAlloc(52)
local MaxExecTime = 12
local CheckExecTime = mem.asmproc([[
	; if pathfinder thread nesting on different logical processor than
	; main thread - skip time check.
	mov eax, dword [ds:]] .. ProcessorNumbers .. [[]
	cmp eax, dword [ds:]] .. ProcessorNumbers + 4 .. [[]
	jne @end

	; if pathfinder thread active longer than max allowed time,
	; and it share processor with main thread, suspend it, to negate fps drops.
	call absolute ]] .. mem.GetProcAddress(mem.dll["kernel32"]["?ptr"], "GetTickCount") .. [[;
	sub eax, dword [ds:]] .. AStarWayParams + 48 .. [[]
	cmp eax, ]] .. MaxExecTime .. [[;
	jl @end

	push 0x8
	call absolute ]] .. mem.GetProcAddress(mem.dll["kernel32"]["?ptr"], "Sleep") .. [[;
	call absolute ]] .. mem.GetProcAddress(mem.dll["kernel32"]["?ptr"], "GetTickCount") .. [[;
	mov dword [ds:]] .. AStarWayParams + 48 .. [[], eax

	@end:
	retn
]])

-- takes MonId, X, Y, Z of target, X, Y, Z of start, output ptr, returns ptr to way table in eax or 0 in eax if way have not been found.
local AStarWayAsm = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi
	push esi

	; store start time
	call absolute ]] .. mem.GetProcAddress(mem.dll["kernel32"]["?ptr"], "GetTickCount") .. [[;
	mov dword [ds:]] .. AStarWayParams + 48 .. [[], eax

	; clear cells table
	call absolute ]] .. ClearAllCellsAsm .. [[;

	; init params
	mov esi, 1; position in cells table
	mov eax, dword [ss:ebp+0x8]
	imul eax, 0x344
	add eax, ]] .. Map.Monsters["?ptr"] .. [[;
	mov edi, eax
	xor eax, eax

	; write first cell
	push eax; Length
	push eax; Cost
	push eax; From
	push dword [ss:ebp+0x20];	StableZ
	push dword [ss:ebp+0x20];	Z
	push dword [ss:ebp+0x1c];	Y
	push dword [ss:ebp+0x18];	X
	push esi; cell id
	call absolute ]] .. SetCellAsm .. [[;
	add esp, 0x20
	mov eax, esi
	inc esi
	call absolute ]] .. AddReachableAsm .. [[;

	; start tracing
	@rep:
		call absolute ]] .. CheckExecTime .. [[;

		; get next reachable cell
		call absolute ]] .. ReachableSize .. [[;
		test eax, eax
		je @endloop
		call absolute ]] .. GetCheapestCell .. [[;
		call absolute ]] .. RemoveReachableAsm .. [[;

		; check if it is close enough to target
		mov dword [ds:]] .. AStarWayParams .. [[], eax
		call absolute ]] .. GetCellAsm .. [[;
		mov dword [ds:]] .. AStarWayParams + 4 .. [[], eax
		push dword [ss:ebp+0xC];	X
		push dword [ss:ebp+0x10];	Y
		push dword [ss:ebp+0x14];	Z of target
		movsx ecx, word [ds:eax+0x2]
		push ecx
		movsx ecx, word [ds:eax+0x4]
		push ecx
		movsx ecx, word [ds:eax+0x6]
		push ecx; X,Y,Z of cell
		call absolute ]] .. GetDistAsm .. [[;
		movzx ecx, word [ds:edi+0x88]; monster body radius
		shl ecx, 1
		add ecx, 0x64
		cmp eax, ecx
		jg @monster_far_or_not_in_sight

		mov eax, dword [ds:]] .. AStarWayParams + 4 .. [[]
		movsx ecx, word [ds:eax+0x6]; Z of cell
		add ecx, 0x28
		push ecx
		movsx ecx, word [ds:eax+0x4]; Y
		push ecx
		movsx ecx, word [ds:eax+0x2]; X
		push ecx
		push dword [ss:ebp+0x14];	Z of target
		add dword [ss:esp], 0x28
		push dword [ss:ebp+0x10];	Y
		push dword [ss:ebp+0xC];	X
		push 0
		push 0
		call absolute ]] .. TraceLineAsm .. [[;
		test eax, eax
		jne @endloop

		@monster_far_or_not_in_sight:
		; insert neighbour cells into AllCells and Reachable:
		; 1. bake current cell coords
		mov eax, dword [ds:]] .. AStarWayParams + 4 .. [[]
		movsx ecx, word [ds:eax+2]
		mov dword [ds:]] .. AStarWayParams + 8 .. [[], ecx
		movsx ecx, word [ds:eax+4]
		mov dword [ds:]] .. AStarWayParams + 12 .. [[], ecx
		movsx ecx, word [ds:eax+6]
		mov dword [ds:]] .. AStarWayParams + 16 .. [[], ecx

		mov dword [ds:]] .. AStarWayParams + 36 .. [[], ]] .. #AllowedDirections .. [[; dirs counter

		@repdirs:
			; Abort the current trace before acknowledging either a stop or a
			; pause.  Map teardown must not wait for a long A* job to finish.
			cmp dword [ds:]] .. QueueFlag .. [[], 3
			je @overflow
			cmp dword [ds:]] .. QueueFlag .. [[], 4
			je @overflow

			; 2. calc neighbour coords
			dec dword [ds:]] .. AStarWayParams + 36 .. [[]
			mov ecx, dword [ds:]] .. AStarWayParams + 36 .. [[]
			cmp ecx, 0
			jl @rep
			imul ecx, ecx, 3
			add ecx, ]] .. AllowedDirsAsm .. [[;

			; if monster can not fly, and Z ~= 0, skip step.
			cmp byte [ds:edi+0x3a], 1
			je @CanFly
			cmp byte [ds:ecx+0x2], 0
			jne @repdirs

			@CanFly:
			movzx eax, word [ds:edi+0x88]; monster body radius
			cmp dword [ds:0x6BE1E0], 2
			;je @DecreaseOutdoorRad
			shl eax, 1
			;@DecreaseOutdoorRad:
			movsx edx, byte [ds:ecx]
			imul eax, edx
			add eax, dword []] .. AStarWayParams + 8 .. [[]
			mov dword [ds:]] .. AStarWayParams + 20 .. [[], eax; Neighbour X

			movzx eax, word [ds:edi+0x88]; monster body radius
			shl eax, 1
			movsx edx, byte [ds:ecx+0x1]
			imul eax, edx
			add eax, dword []] .. AStarWayParams + 12 .. [[]
			mov dword [ds:]] .. AStarWayParams + 24  .. [[], eax; Neighbour Y

			movzx eax, word [ds:edi+0x88]; monster body radius
			shl eax, 1
			movsx edx, byte [ds:ecx+0x2]
			imul eax, edx
			add eax, dword []] .. AStarWayParams + 16 .. [[]
			mov dword [ds:]] .. AStarWayParams + 28  .. [[], eax; Neighbour Z

			; fix Z level
			push dword [ds:]] .. AStarWayParams + 28  .. [[]
			add dword [ss:esp], 0x64
			push dword [ds:]] .. AStarWayParams + 24  .. [[]
			push dword [ds:]] .. AStarWayParams + 20  .. [[]
				call absolute ]] .. AltGetFloorLevelAsm .. [[;
				cmp eax, -29000
				jle @fixZfault
				mov dword [ds:]] .. AStarWayParams + 28  .. [[], eax
				@fixZfault:

				cmp ecx, 0
				jl @repdirs
				cmp ecx, dword [ds:]] .. MapFacetsCountPtr .. [[]
				jge @repdirs

				; check if area is allowed for tracing
				mov eax, ecx
				push ecx
			push dword [ss:ebp+0x28]
			call absolute ]] .. FacetInAllowedRoom .. [[;
			pop ecx
			pop ecx
			test eax, eax
			je @repdirs

			; make monsters prefer horizontal facets
			imul ecx, ecx, 96; Facet size
			add ecx, dword [ds:]] .. MapFacetsPtr .. [[]; MapFacets ptr, indoor - 0x6f3c84, outdoor - custom
			movsx eax, word [ds:ecx+0x58]; MinZ
			movsx ecx, word [ds:ecx+0x5A]; MaxZ
			sub ecx, eax
			mov dword [ds:]] .. AStarWayParams + 40  .. [[], ecx

			; 3. check if cell was explored before
			push dword [ds:]] .. AStarWayParams + 28  .. [[]
			push dword [ds:]] .. AStarWayParams + 24  .. [[]
			push dword [ds:]] .. AStarWayParams + 20  .. [[]
			call absolute ]] .. CellExploredAsm .. [[;
			add esp, 0xC
			test eax, eax
			jne @repdirs

			; 4. set cell and trace way to it
			push 0; Length
			push 0; Cost
			push dword [ds:]] .. AStarWayParams .. [[]; From
			push dword [ds:]] .. AStarWayParams + 28  .. [[]; StableZ
			push dword [ds:]] .. AStarWayParams + 28  .. [[]; Z
			push dword [ds:]] .. AStarWayParams + 24  .. [[]; Y
			push dword [ds:]] .. AStarWayParams + 20  .. [[]; X
			push esi; cell id
			call absolute ]] .. SetCellAsm .. [[;
			add esp, 0x20

			push dword [ds:]] .. AStarWayParams + 28  .. [[]; ToZ
			push dword [ds:]] .. AStarWayParams + 24  .. [[]; ToY
			push dword [ds:]] .. AStarWayParams + 20  .. [[]; ToX
			push dword [ds:]] .. AStarWayParams + 16  .. [[]; FromZ
			push dword [ds:]] .. AStarWayParams + 12  .. [[]; FromY
			push dword [ds:]] .. AStarWayParams + 8   .. [[]; FromX
			movzx eax, word [ds:edi+0x88]; monster body radius
			shr eax, 1
			push eax; Radius
			push dword [ss:ebp+0x8]; Mon Id
			call absolute ]] .. TraceAsm .. [[;
			add esp, 0x20
			test eax, eax
			jne @trace_success

			; SetCellAsm writes into the next free slot before tracing.  A failed
			; trace must restore the zero terminator or CellExploredAsm will treat
			; this rejected coordinate as a closed cell.
			mov eax, esi
			call absolute ]] .. GetCellAsm .. [[;
			mov word [ds:eax], 0
			jmp @repdirs

			@trace_success:

			; calculate length (distance from current cell to neighbour)
			mov eax, esi
			call absolute ]] .. GetCellAsm .. [[;

			cmp byte [ds:edi+0x3a], 1
			je @dont_ground_flying_monsters
			mov word [eax+0x6], cx
			jmp @con_cell_setup

			@dont_ground_flying_monsters:
			movsx edx, word [eax+0x6]
			mov word [eax+0x6], cx
			sub edx, 0x32
			cmp edx, ecx
			jl @con_cell_setup
			mov word [eax+0x6], dx

			@con_cell_setup:
			movsx ecx, word [ds:eax+0x2]
			push ecx
			movsx ecx, word [ds:eax+0x4]
			push ecx
			movsx ecx, word [ds:eax+0x6]
			push ecx
			mov eax, dword [ds:]] .. AStarWayParams + 4 .. [[]
			movsx ecx, word [ds:eax+0x2]
			push ecx
			movsx ecx, word [ds:eax+0x4]
			push ecx
			movsx ecx, word [ds:eax+0x6]
			push ecx
			call absolute ]] .. GetDistAsm .. [[;

			cmp dword [ds:0x6BE1E0], 2
			je @OutdoorLength
			shr eax, 1
			@OutdoorLength:

			mov ecx, eax
			mov eax, dword [ds:]] .. AStarWayParams + 4 .. [[]
			add ecx, dword [ds:eax+0x10]
			push ecx
			mov eax, esi
			call absolute ]] .. GetCellAsm .. [[;
			pop ecx
			mov dword [ds:eax+0x10], ecx; length
			mov dword [ds:eax+0xC], ecx; cost

			; calculate cost (length + distance from neighbour to target)
			movsx ecx, word [ds:eax+0x2]
			push ecx
			movsx ecx, word [ds:eax+0x4]
			push ecx
			movsx ecx, word [ds:eax+0x6]
			push ecx
			push dword [ss:ebp+0xC]
			push dword [ss:ebp+0x10]
			push dword [ss:ebp+0x14]
			call absolute ]] .. GetDistAsm .. [[;
			push eax
			mov eax, esi
			call absolute ]] .. GetCellAsm .. [[;
			pop ecx
			add dword [ds:eax+0xC], ecx
			mov ecx, dword [ds:eax+0xC]
			add ecx, dword [ds:]] .. AStarWayParams + 40  .. [[]
			mov dword [ds:eax+0xC], ecx

			;5. if way traced successfuly, increment AllCells count (esi), otherwise - don't, let cell be overwritten.
			mov eax, esi
			call absolute ]] .. AddReachableAsm .. [[;
			inc esi
			cmp esi, ]] .. CellsAmount .. [[;
			jge @overflow
	jmp @repdirs

	@endloop:
	; if way found, build it
	test eax, eax
	je @end

	mov esi, ]] .. CellsAmount .. [[;
	mov eax, esi
	dec esi
	imul eax, eax, ]] .. CellItemSize .. [[;
	add eax, dword [ss:ebp+0x24]
	mov dword [ds:eax], 0
	add eax, 0x4
	mov dword [ds:eax], 0
	add eax, 0x4
	mov dword [ds:eax], 0
	add eax, 0x4
	mov dword [ds:eax], 0
	add eax, 0x4
	mov dword [ds:eax], 0
	mov eax, dword [ds:]] .. AStarWayParams + 4 .. [[]

	@repbuild:
	mov dword [ds:]] .. AStarWayParams + 36 .. [[], 0
	mov ecx, eax
	mov eax, esi
	imul eax, eax, ]] .. CellItemSize .. [[;
	add eax, dword [ss:ebp+0x24]
	xchg eax, ecx

	@copy:
	mov edx, eax
	add edx, dword [ds:]] .. AStarWayParams + 36 .. [[]
	mov edx, dword [edx]
	mov dword [ecx], edx
	add ecx, 0x4
	add dword [ds:]] .. AStarWayParams + 36 .. [[], 0x4
	cmp dword [ds:]] .. AStarWayParams + 36 .. [[], 0x14
	jl @copy

	@endcopy:
	cmp word [ds:eax+0xA], 0
	jne @conbuild

	mov eax, esi
	imul eax, eax, ]] .. CellItemSize .. [[;
	add eax, dword [ss:ebp+0x24]
	jmp @end

	@conbuild:
	dec esi
	test esi, esi
	je @overflow
	movzx eax, word [ds:eax+0xA]
	call absolute ]] .. GetCellAsm .. [[;
	jmp @repbuild

	@overflow:
	xor eax, eax

	@end:
	pop esi
	pop edi
	mov esp, ebp
	pop ebp
	retn]])

Pathfinder.absAsm = absAsm
Pathfinder.GetDistAsm = GetDistAsm
Pathfinder.GetDistXYAsm = GetDistXYAsm
Pathfinder.DirectionToPointAsm = DirectionToPointAsm
Pathfinder.TraceLoopAsm = TraceAsm
Pathfinder.TraceAsm = TraceAsm
Pathfinder.TraceAsmNative = TraceAsm
Pathfinder.GetCellAsm = GetCellAsm
Pathfinder.SetCellAsm = SetCellAsm
Pathfinder.CellExploredAsm = CellExploredAsm
Pathfinder.ClearAllCellsAsm = ClearAllCellsAsm
Pathfinder.AddReachableAsm = AddReachableAsm
Pathfinder.RemoveReachableAsm = RemoveReachableAsm
Pathfinder.ReachableSize = ReachableSize
Pathfinder.GetCheapestCell = GetCheapestCell
Pathfinder.GetFloorLevelAsm = AltGetFloorLevelAsm
Pathfinder.AStarWayAsm = AStarWayAsm

ffi.cdef([[typedef struct {
	int Status;
	int MonId;
	int ToX;
	int ToY;
	int ToZ;
	int FromX;
	int FromY;
	int FromZ;
	unsigned int OutputPtr;
	unsigned int ResultPtr;
	unsigned int AvAreasPtr;} AStarQueue]])

local AStarQueueC = ffi.new("AStarQueue[?]", QueueSize)
local PendingAsyncAllocations = {}
local QueueSlotOwners = {}
local AStarOutputSize = CellItemSize*(CellsAmount + 2)

local function ReleaseAStarAllocation(Allocation)
	if not Allocation or Allocation.Released then
		return
	end

	Allocation.Released = true
	PendingAsyncAllocations[Allocation] = nil

	if Allocation.QItemId ~= nil and QueueSlotOwners[Allocation.QItemId] == Allocation then
		local Item = AStarQueueC[Allocation.QItemId]
		Item.OutputPtr = 0
		Item.ResultPtr = 0
		Item.AvAreasPtr = 0
		Item.Status = 0
		QueueSlotOwners[Allocation.QItemId] = nil
	end

	if Allocation.AvAreasPtr and Allocation.AvAreasPtr > 0 then
		mem.free(Allocation.AvAreasPtr)
		Allocation.AvAreasPtr = 0
	end
	if Allocation.OutputPtr and Allocation.OutputPtr > 0 then
		mem.free(Allocation.OutputPtr)
		Allocation.OutputPtr = 0
	end
end

local function CancelPendingAsyncAllocations()
	-- The native worker must be stopped before this function is
	-- called.  Suspended Lua coroutines observe Cancelled if they are ever
	-- resumed, and ReleaseAStarAllocation makes their cleanup idempotent.
	local Status = u4[QueueFlag]
	if ThreadHandler ~= 0 and Status ~= 2 then
		return false, "pathfinder worker still owns asynchronous allocations"
	end
	local Pending = {}
	for Allocation in pairs(PendingAsyncAllocations) do
		Pending[#Pending + 1] = Allocation
	end
	for _, Allocation in ipairs(Pending) do
		Allocation.Cancelled = true
		ReleaseAStarAllocation(Allocation)
	end
	return true
end
Pathfinder.CancelPendingAsyncAllocations = CancelPendingAsyncAllocations

local function AbandonAStarCoroutine(Thread)
	for Allocation in pairs(PendingAsyncAllocations) do
		if Allocation.OwnerCoroutine == Thread then
			Allocation.Abandoned = true
			Allocation.Cancelled = true
		end
	end
end
Pathfinder.AbandonAStarCoroutine = AbandonAStarCoroutine

local function ReapAbandonedAStarAllocations()
	local Ready = {}
	for Allocation in pairs(PendingAsyncAllocations) do
		if Allocation.Abandoned then
			local QItemId = Allocation.QItemId
			if QItemId == nil or AStarQueueC[QItemId].Status >= const.AStarQueueItemStatus.DonePathFound then
				Ready[#Ready + 1] = Allocation
			end
		end
	end
	for _, Allocation in ipairs(Ready) do
		ReleaseAStarAllocation(Allocation)
	end
end
Pathfinder.ReapAbandonedAStarAllocations = ReapAbandonedAStarAllocations

local function GetResult(ptr, Allocation)
	local result = {}
	if ptr > 0 and (not Allocation or
			(ptr >= Allocation.OutputPtr and ptr < Allocation.OutputPtr + AStarOutputSize
			and (ptr - Allocation.OutputPtr) % CellItemSize == 0)) then
		local LastItem = CellsAmount
		if Allocation then
			LastItem = math.min(LastItem,
				math.floor((Allocation.OutputPtr + AStarOutputSize - ptr)/CellItemSize) - 1)
		end
		for i = 0, LastItem do
			if u2[ptr+i*20] == 0 then
				break
			end
			result[i+1] = {X = i2[ptr+i*20+2], Y = i2[ptr+i*20+4], Z = i2[ptr+i*20+6]}
		end
	end
	return result
end

local function SetQueueItem(MonId, ToX, ToY, ToZ, FromX, FromY, FromZ, OutputPtr, AvAreasPtr, Allocation)
	local QItemId
	for i = 0, 49 do
		if AStarQueueC[i].Status == 0 then
			QItemId = i
			break
		end
	end

	if not QItemId then
		return false
	end

	AStarQueueC[QItemId].MonId = MonId
	AStarQueueC[QItemId].ToX = ToX
	AStarQueueC[QItemId].ToY = ToY
	AStarQueueC[QItemId].ToZ = ToZ
	AStarQueueC[QItemId].FromX = FromX
	AStarQueueC[QItemId].FromY = FromY
	AStarQueueC[QItemId].FromZ = FromZ
	AStarQueueC[QItemId].OutputPtr = OutputPtr
	AStarQueueC[QItemId].ResultPtr = 0
	AStarQueueC[QItemId].AvAreasPtr = AvAreasPtr
	Allocation.QItemId = QItemId
	QueueSlotOwners[QItemId] = Allocation
	AStarQueueC[QItemId].Status = 1

	return QItemId
end

--~ require("PathfinderAsm")
--~ test = Pathfinder.AStarWayAsm{MonId = 0, ToX = Party.X, ToY = Party.Y, ToZ = Party.Z}
--~ print(#test)
local function AStarWay(t)
	if type(t) ~= "table" then
		error("A* options must be supplied as a table.")
	end
	if Pathfinder.ShuttingDown or Pathfinder.MapTransitioning then
		if t.Async then
			return {}
		end
		error("Synchronous A* is unavailable during a map transition.")
	end
	local MonId, ToX, ToY, ToZ, AvAreas, FromX, FromY, FromZ = t.MonId, t.ToX, t.ToY, t.ToZ, t.AvAreas, t.FromX, t.FromY, t.FromZ

	if not ToX or not ToY or not ToZ then
		error("Attempt to make A* way without target coordinates.")
	end

	if not MonId then
		error("Attempt to make A* way without monster to trace with.")
	end
	if t.Async and (not Pathfinder.QueueWorkerHealthy or not Pathfinder.QueueWorkerHealthy()) then
		return {}
	end
	if not t.Async and Pathfinder.QueueWorkerFailed then
		error("Synchronous A* is disabled after a pathfinder worker failure on this map.")
	end
	if not t.Async and ThreadHandler ~= 0 and u4[QueueFlag] ~= const.AStarQueueStatus.Paused then
		error("Synchronous A* cannot run while the pathfinder worker may be active; pause it first.")
	end
	if not t.Async and (u4[MapVertexesPtr] == 0 or u4[MapFacetsPtr] == 0
			or u4[MapRoomsPtr] == 0 or u4[MapFacetsCountPtr] == 0) then
		error("Synchronous A* cannot run before valid map geometry is loaded.")
	end

	if type(MonId) ~= "number" or MonId < 0 or MonId >= Map.Monsters.count or MonId % 1 ~= 0 then
		error("Attempt to make A* way with invalid monster id " .. tostring(MonId) .. ".")
	end
	local Monster = Map.Monsters[MonId]

	for Name, Value in pairs({ToX = ToX, ToY = ToY, ToZ = ToZ}) do
		if type(Value) ~= "number" or Value ~= Value or Value % 1 ~= 0
				or Value < -32768 or Value > 32767 then
			error("A* " .. Name .. " must be a signed 16-bit integer coordinate.")
		end
	end

	local OwnerCoroutine
	if t.Async then
		OwnerCoroutine = coroutine.running()
		if not OwnerCoroutine then
			error("Asynchronous A* must be called from a coroutine.")
		end
	end
	if AvAreas ~= nil and type(AvAreas) ~= "table" then
		error("A* AvAreas must be a table when supplied.")
	end

	FromX = FromX or Monster.X
	FromY = FromY or Monster.Y
	FromZ = FromZ or Monster.Z
	for Name, Value in pairs({FromX = FromX, FromY = FromY, FromZ = FromZ}) do
		if type(Value) ~= "number" or Value ~= Value or Value % 1 ~= 0
				or Value < -32768 or Value > 32767 then
			error("A* " .. Name .. " must be a signed 16-bit integer coordinate.")
		end
	end

	u4[ProcessorNumbers] = CurrentProcessorNumber()

	local Allocation = {
		OutputPtr = mem.malloc(AStarOutputSize),
		AvAreasPtr = 0,
		Cancelled = false,
		Released = false,
		OwnerCoroutine = OwnerCoroutine,
	}
	if not Allocation.OutputPtr or Allocation.OutputPtr == 0 then
		error("Could not allocate A* output buffer.")
	end
	if t.Async then
		PendingAsyncAllocations[Allocation] = true
	end

	if AvAreas then
		local AreaCount
		if Map.IsOutdoor() then
			local Width = (OutdoorBoundaries.MaxX - OutdoorBoundaries.MinX)/OutdoorBoundaries.AreaSize + 1
			AreaCount = Width*Width + 1
		else
			AreaCount = Map.Rooms.count
		end
		Allocation.AvAreasPtr = mem.malloc(AreaCount)
		if not Allocation.AvAreasPtr or Allocation.AvAreasPtr == 0 then
			ReleaseAStarAllocation(Allocation)
			error("Could not allocate A* area filter.")
		end
		local Filled, FillError = pcall(function()
			mem.fill(Allocation.AvAreasPtr, AreaCount, 0)
			for i = 0, AreaCount - 1 do
				u1[Allocation.AvAreasPtr+i] = AvAreas[i] and 1 or 0
			end
		end)
		if not Filled then
			ReleaseAStarAllocation(Allocation)
			error(FillError, 0)
		end
	end

	local result
	if t.Async then
		local QItemId
		while QItemId == nil and not Allocation.Cancelled do
			QItemId = SetQueueItem(MonId, ToX, ToY, ToZ, FromX, FromY, FromZ,
				Allocation.OutputPtr, Allocation.AvAreasPtr, Allocation)
			if QItemId == false then
				QItemId = nil
			end
			if QItemId == nil then
				coroutine.yield()
			end
		end

		while QItemId ~= nil and not Allocation.Cancelled and
				AStarQueueC[QItemId].Status < const.AStarQueueItemStatus.DonePathFound do
			coroutine.yield()
		end
		if not Allocation.Cancelled and AStarQueueC[QItemId].Status == const.AStarQueueItemStatus.DonePathFound then
			result = GetResult(AStarQueueC[QItemId].ResultPtr, Allocation)
		else
			result = {}
		end

		ReleaseAStarAllocation(Allocation)
	else
		-- Match the unsigned addresses returned by mem.malloc in LAA builds.
		local resultPtr = mem.call{p = AStarWayAsm, ret = "u4",
			MonId, ToX, ToY, ToZ, FromX, FromY, FromZ, Allocation.OutputPtr, Allocation.AvAreasPtr}
		result = GetResult(resultPtr, Allocation)
		ReleaseAStarAllocation(Allocation)
	end

	return result
end
Pathfinder.AStarWayAsm = AStarWay

local function dumpAllCells()
	return GetResult(AllCellsPtr+CellItemSize)
end
Pathfinder.dumpAllCells = dumpAllCells

---------------------------------------------
-- A* queue - add task to queue to be processed by separate thread.

const.AStarQueueItemStatus = {}
const.AStarQueueItemStatus.NoItem = 0
const.AStarQueueItemStatus.WaitingForProcessing = 1
const.AStarQueueItemStatus.InProcess = 2
const.AStarQueueItemStatus.DonePathFound = 3
const.AStarQueueItemStatus.DonePathNotFound = 4
const.AStarQueueItemStatus.Error = 5

const.AStarQueueStatus = {}
const.AStarQueueStatus.NoHandler = 0
const.AStarQueueStatus.Working = 1
const.AStarQueueStatus.Stopped = 2
const.AStarQueueStatus.StopRequested = 3
const.AStarQueueStatus.PauseRequested = 4
const.AStarQueueStatus.Paused = 5

local QueuePtr = cdataPtr(AStarQueueC)
local HandlerAsm = mem.asmproc([[
	push ebp
	mov ebp, esp
	push edi

	mov edi, ]] .. QueuePtr .. [[;
	xor ecx, ecx
	xor edx, edx

	@rep:
	mov eax, dword [ds:]] .. QueueFlag .. [[]
	cmp eax, 3
	je @exit

	cmp eax, 4
	je @PauseRequest

	cmp eax, 5
	je @Sleep

	mov eax, ecx
	imul eax, eax, 0x2C
	add eax, edi
	cmp dword [ds:eax], 1
	je @start

	inc ecx
	cmp ecx, ]] .. QueueSize  .. [[;
	jl @rep
	xor ecx, ecx
	test edx, edx
	mov edx, 0
	je @Sleep
	jmp @rep

	@start:
	mov dword [ds:eax], 2
	push eax
	push dword [ds:eax+0x28]; AvAreasPtr
	push dword [ds:eax+0x20]; OutputPtr
	push dword [ds:eax+0x1C]; FromZ
	push dword [ds:eax+0x18]; FromY
	push dword [ds:eax+0x14]; FromX
	push dword [ds:eax+0x10]; ToZ
	push dword [ds:eax+0xC]; ToY
	push dword [ds:eax+0x8]; ToX
	push dword [ds:eax+0x4]; MonId
	call absolute ]] .. AStarWayAsm .. [[;
	add esp, 0x24
	mov edx, eax
	pop eax
	mov dword [ds:eax+0x24], edx
	test edx, edx
	jne @found
	mov dword [ds:eax], 4
	jmp @endTrace
	@found:
	mov dword [ds:eax], 3
	jmp @endTrace

	@endTrace:
	xor ecx, ecx
	xor edx, edx
	inc edx
	jmp @rep

	@PauseRequest:
	mov dword [ds:]] .. QueueFlag .. [[], 5

	@Sleep:
	push 0x20
	call absolute ]] .. mem.GetProcAddress(mem.dll["kernel32"]["?ptr"], "Sleep") .. [[;

		]] .. UpdateWorkerProcessorAsm .. [[;
	mov dword [ds:]] .. ProcessorNumbers + 4 .. [[], eax

	xor ecx, ecx
	xor edx, edx
	jmp @rep

		@exit:
		mov dword [ds:]] .. QueueFlag .. [[], 2
		pop edi
		mov esp, ebp
		pop ebp
		; LPTHREAD_START_ROUTINE is stdcall and owns its one argument.
		retn 0x4]])

local function UpdatePointers()
	if Map.IsIndoor() then
		SetRoomLayout(false)
		u4[MapVertexesPtr], u4[MapFacetsPtr], u4[MapRoomsPtr] = Map.Vertexes["?ptr"], Map.Facets["?ptr"], Map.Rooms["?ptr"]
		u4[MapFacetsCountPtr] = Map.Facets.count
		return u4[MapVertexesPtr] ~= 0 and u4[MapFacetsPtr] ~= 0 and u4[MapRoomsPtr] ~= 0
	else
		SetRoomLayout(true)
		local Vertexes, Facets, Rooms = Pathfinder.LoadMapDataBin()
		return Vertexes ~= 0 and Facets ~= 0 and Rooms ~= 0
	end
end

local function ReleaseOutdoorMapData()
	if ThreadHandler ~= 0 then
		return false, "pathfinder worker still owns the map data"
	end
	local Ptr = u4[SpacePtr]
	if Ptr ~= 0 then
		mem.free(Ptr)
	end
	u4[SpacePtr] = 0
	u4[SpaceSizePtr] = 0
	u4[MapVertexesPtr] = 0
	u4[MapFacetsPtr] = 0
	u4[MapRoomsPtr] = 0
	u4[MapFacetsCountPtr] = 0
	return true
end
Pathfinder.ReleaseOutdoorMapData = ReleaseOutdoorMapData

local function ClearQueue()
	-- AStarQueueC is a zero-based array with QueueSize entries.  Using
	-- QueueSize as the last index writes past the FFI allocation.
	local Status = u4[QueueFlag]
	if ThreadHandler ~= 0 and Status ~= const.AStarQueueStatus.Stopped then
		return false, "pathfinder worker is not quiescent"
	end

	CancelPendingAsyncAllocations()
	for i = 0, QueueSize - 1 do
		AStarQueueC[i].Status = 0
		AStarQueueC[i].OutputPtr = 0
		AStarQueueC[i].ResultPtr = 0
		AStarQueueC[i].AvAreasPtr = 0
		QueueSlotOwners[i] = nil
	end
	return true
end
Pathfinder.ClearQueue = ClearQueue

local WAIT_OBJECT_0 = 0
local WAIT_TIMEOUT = 0x102
local WAIT_FAILED = 0xffffffff
local Kernel32 = mem.dll["kernel32"]

local function WaitFailed(Result)
	return Result == WAIT_FAILED or Result == -1
end

local function CloseWorkerHandle()
	if ThreadHandler ~= 0 then
		Kernel32.CloseHandle(ThreadHandler)
		ThreadHandler = 0
	end
end

local function FailQueueWorker(Reason)
	Pathfinder.QueueWorkerFailed = true
	Pathfinder.LastQueueError = Reason
	CloseWorkerHandle()
	u4[QueueFlag] = const.AStarQueueStatus.NoHandler
	-- A signaled thread handle proves that no native code can still borrow these
	-- pointers, so main-thread cleanup is safe here.
	ClearQueue()
	return false
end

local function QueueWorkerHealthy()
	if ThreadHandler == 0 or Pathfinder.QueueWorkerFailed or
			u4[QueueFlag] ~= const.AStarQueueStatus.Working then
		return false
	end

	local WaitResult = Kernel32.WaitForSingleObject(ThreadHandler, 0)
	if WaitResult == WAIT_TIMEOUT then
		return true
	elseif WaitResult == WAIT_OBJECT_0 then
		return FailQueueWorker("pathfinder worker exited unexpectedly")
	else
		-- A failed wait does not prove that the worker stopped.  Disable new work,
		-- but retain every borrowed pointer until StopQueueHandler can join it.
		Pathfinder.QueueWorkerFailed = true
		Pathfinder.LastQueueError = "could not query pathfinder worker state (" .. tostring(WaitResult) .. ")"
		u4[QueueFlag] = const.AStarQueueStatus.StopRequested
		return false
	end
end
Pathfinder.QueueWorkerHealthy = QueueWorkerHealthy

local function StartQueueHandler()
	if Pathfinder.ShuttingDown then
		return 0
	end
	local ImprovedPathfinding = Game.ImprovedPathfinding
	if ImprovedPathfinding == false or ImprovedPathfinding == 0 then
		return 0
	end

	if Pathfinder.IsMapPathfindingDisabled and Pathfinder.IsMapPathfindingDisabled() then
		return 0
	end

	if not WinVersionCompatible() then
		return 0
	end

	if QueueWorkerHealthy() then
		return ThreadHandler
	end
	if Pathfinder.QueueWorkerFailed then
		return 0
	end

	if ThreadHandler ~= 0 then
		if u4[QueueFlag] == const.AStarQueueStatus.Paused then
			u4[QueueFlag] = const.AStarQueueStatus.Working
			return ThreadHandler
		end
		return 0
	end

	if not UpdatePointers() then
		u4[QueueFlag] = const.AStarQueueStatus.NoHandler
		return 0
	end
	if Map.IsOutdoor() and u4[MapVertexesPtr] == 0 then
		u4[QueueFlag] = const.AStarQueueStatus.NoHandler
		return 0
	end

	u4[QueueFlag] = const.AStarQueueStatus.Working
	ThreadHandler = Kernel32.CreateThread(nil, 0, HandlerAsm, QueueFlag, 0, nil)
	if not ThreadHandler or ThreadHandler == 0 then
		ThreadHandler = 0
		u4[QueueFlag] = const.AStarQueueStatus.NoHandler
		Pathfinder.LastQueueError = "could not create pathfinder worker"
		return 0
	end
	Kernel32.SetThreadPriority(ThreadHandler, -2)

	local StartupWait = Kernel32.WaitForSingleObject(ThreadHandler, 0)
	if StartupWait == WAIT_OBJECT_0 then
		FailQueueWorker("pathfinder worker exited during startup")
		return 0
	elseif StartupWait ~= WAIT_TIMEOUT then
		Pathfinder.QueueWorkerFailed = true
		Pathfinder.LastQueueError = "could not verify pathfinder worker startup"
		u4[QueueFlag] = const.AStarQueueStatus.StopRequested
		return 0
	end

	return ThreadHandler
end

local function QueueStatus()
	if u4[QueueFlag] == const.AStarQueueStatus.Working then
		if not QueueWorkerHealthy() then
			return const.AStarQueueStatus.NoHandler
		end
	end
	return u4[QueueFlag]
end

local function PauseQueueHandler()
	if ThreadHandler == 0 then
		return true
	end
	if u4[QueueFlag] == const.AStarQueueStatus.Paused then
		return true
	end
	if u4[QueueFlag] ~= const.AStarQueueStatus.Working then
		return false, "pathfinder worker is not running"
	end

	u4[QueueFlag] = const.AStarQueueStatus.PauseRequested
	while u4[QueueFlag] ~= const.AStarQueueStatus.Paused do
		local WaitResult = Kernel32.WaitForSingleObject(ThreadHandler, 0)
		if WaitResult == WAIT_OBJECT_0 then
			return FailQueueWorker("pathfinder worker exited while pausing"), Pathfinder.LastQueueError
		elseif WaitFailed(WaitResult) then
			return false, "could not wait for pathfinder worker"
		end
		Kernel32.Sleep(1)
	end
	return true
end

local function StopQueueHandler()
	if ThreadHandler ~= 0 then
		if u4[QueueFlag] ~= const.AStarQueueStatus.Stopped then
			u4[QueueFlag] = const.AStarQueueStatus.StopRequested
		end

		-- The handle, rather than the shared flag, is the ownership barrier.  Keep
		-- waiting after a diagnostic timeout: freeing map memory while this thread
		-- is alive is a use-after-free and is never a safe fallback.
		local WaitResult = Kernel32.WaitForSingleObject(ThreadHandler, 5000)
		if WaitResult == WAIT_TIMEOUT then
			Pathfinder.LastQueueError = "pathfinder worker took over five seconds to stop"
			repeat
				WaitResult = Kernel32.WaitForSingleObject(ThreadHandler, 1000)
			until WaitResult ~= WAIT_TIMEOUT
		end
		if WaitResult ~= WAIT_OBJECT_0 then
			return false, "could not join pathfinder worker (" .. tostring(WaitResult) .. ")"
		end
		CloseWorkerHandle()
	end
	u4[QueueFlag] = const.AStarQueueStatus.NoHandler
	ClearQueue()
	if Pathfinder.ClearPathfindingCoroutines then
		Pathfinder.ClearPathfindingCoroutines()
	end
	return true
end

Pathfinder.HandlerAsm = HandlerAsm
Pathfinder.StartQueueHandler = StartQueueHandler
Pathfinder.StopQueueHandler = StopQueueHandler
Pathfinder.PauseQueueHandler = PauseQueueHandler
Pathfinder.AStarQueueC = AStarQueueC
Pathfinder.QueueStatus = QueueStatus

local function StopPathfinderForShutdown()
	Pathfinder.ShuttingDown = true
	Pathfinder.MapTransitioning = true

	if Pathfinder.UpdateMonstersMovementHook then
		Pathfinder.UpdateMonstersMovementHook()
	end

	if Pathfinder.CancelPathfindingWork then
		Pathfinder.CancelPathfindingWork()
	end

	if ThreadHandler ~= 0 then
		local Stopped = StopQueueHandler()
		if Stopped then
			ReleaseOutdoorMapData()
		end
	else
		ClearQueue()
		ReleaseOutdoorMapData()
	end
end
Pathfinder.StopForShutdown = StopPathfinderForShutdown

	------------------------------------------------------
	--						Events						--
	------------------------------------------------------

function events.AfterLoadMap()
	Pathfinder.ShuttingDown = false
	Pathfinder.MapTransitioning = false
	Pathfinder.QueueWorkerFailed = false
	Pathfinder.LastQueueError = nil

	if Pathfinder.IsMapPathfindingDisabled and Pathfinder.IsMapPathfindingDisabled() then
		ClearQueue()
		if Pathfinder.UpdateMonstersMovementHook then
			Pathfinder.UpdateMonstersMovementHook()
		end
		return
	end

	StartQueueHandler()
	if Pathfinder.UpdateMonstersMovementHook then
		Pathfinder.UpdateMonstersMovementHook()
	end
end

function events.LeaveMap()
	Pathfinder.MapTransitioning = true
	if Pathfinder.UpdateMonstersMovementHook then
		Pathfinder.UpdateMonstersMovementHook()
	end

	if Pathfinder.CancelPathfindingWork then
		Pathfinder.CancelPathfindingWork()
	end

	local Stopped = StopQueueHandler()
	if Stopped then
		ReleaseOutdoorMapData()
	end
end

function events.BeforeLeaveGame()
	StopPathfinderForShutdown()
end

function events.LeaveGame()
	StopPathfinderForShutdown()
end

function events.ExitMapAction(t)
	-- Exit is used from the main menu, while MainMenu is used when leaving an
	-- active game.  Stop before either transition starts tearing down map data;
	-- LeaveGame is dispatched too late for the native worker thread.
	if t.Action == const.ExitMapAction.Exit or
			t.Action == const.ExitMapAction.MainMenu then
		StopPathfinderForShutdown()
	end
end

------------------------------------------------------
--				Outdoor maps support				--
------------------------------------------------------

local MonstersMovementHooks = HookManager()
local MonstersMovementHook = MonstersMovementHooks.asmpatch(0x402618, [[
	nop
	nop
	nop
	nop
	nop
	pop edi
	pop esi
	pop ebx
	leave
	retn]])
local MonstersMovementHookEnabled = true

local function MonstersMovementHookAllowed()
	if Pathfinder.ShuttingDown or Pathfinder.MapTransitioning then
		return false
	end

	local ImprovedPathfinding = Game.ImprovedPathfinding
	if ImprovedPathfinding == false or ImprovedPathfinding == 0 then
		return false
	end

	if Pathfinder.IsTurnBasedPathfindingPaused then
		if Pathfinder.IsTurnBasedPathfindingPaused() then
			return false
		end

	elseif Game.TurnBased and Game.TurnBasedPhase ~= 1 then
		return false
	end

	if Pathfinder.IsMapPathfindingDisabled and Pathfinder.IsMapPathfindingDisabled() then
		return false
	end

	if not QueueWorkerHealthy() then
		return false
	end

	return true
end

local function UpdateMonstersMovementHook()
	local Enabled = MonstersMovementHookAllowed()
	if Enabled ~= MonstersMovementHookEnabled then
		MonstersMovementHooks.Switch(Enabled)
		MonstersMovementHookEnabled = Enabled
	end
end
Pathfinder.UpdateMonstersMovementHook = UpdateMonstersMovementHook

mem.hook(MonstersMovementHook, function()
	if MonstersMovementHookAllowed() then
		events.call("MonstersChooseDirection")
	else
		UpdateMonstersMovementHook()
	end
end)

function events.Tick()
	UpdateMonstersMovementHook()
end

UpdateMonstersMovementHook()

local function TileAbsoluteId(X, Y)
	X = (64 + X / 0x200):floor()
	Y = (64 - Y / 0x200):floor()

	local TileId = Map.TileMap[Y][X]
	if TileId >= 90 then
		TileId = TileId - 90
		TileId = Map.Tilesets[(TileId/36):floor()].Offset + TileId % 36
	end
	return TileId
end

-- GetFacetPlaneDefiners chooses its second point by vertex id rather than by
-- coordinates, then searches only forward for a third point off that line.
-- Mirror that exact requirement so it can never receive a zero/collinear plane.
local function NativeCrossState(UX, UY, UZ, VX, VY, VZ)
	local Mod32 = 4294967296
	local IntMin = 2147483648
	local CrossX = (UY*VZ - UZ*VY) % Mod32
	local CrossY = (UZ*VX - UX*VZ) % Mod32
	local CrossZ = (UX*VY - UY*VX) % Mod32
	-- INT_MIN is the ambiguous signed-overflow boundary: the true component may
	-- have wrapped from +2^31 or may really be -2^31.  Reject it in serialized
	-- geometry instead of installing a potentially inverted plane normal.
	if CrossX == IntMin or CrossY == IntMin or CrossZ == IntMin then
		return nil
	end
	return CrossX ~= 0 or CrossY ~= 0 or CrossZ ~= 0
end

local function FacetHasNativePlane(VertexIds, Vertexes)
	local FirstId = VertexIds and VertexIds[1]
	local First = FirstId and Vertexes[FirstId]
	if not First then
		return false
	end

	local Second, SecondPosition
	for Position = 2, #VertexIds do
		if VertexIds[Position] ~= FirstId then
			Second = Vertexes[VertexIds[Position]]
			SecondPosition = Position
			break
		end
	end
	if not Second then
		return false
	end

	local UX, UY, UZ = Second.X - First.X, Second.Y - First.Y, Second.Z - First.Z
	if UX == 0 and UY == 0 and UZ == 0 then
		return false
	end

	for Position = SecondPosition + 1, #VertexIds do
		local Third = Vertexes[VertexIds[Position]]
		if Third then
			local VX, VY, VZ = Third.X - First.X, Third.Y - First.Y, Third.Z - First.Z
			local CrossState = NativeCrossState(UX, UY, UZ, VX, VY, VZ)
			if CrossState == nil then
				return false
			elseif CrossState then
				return true
			end
		end
	end
	return false
end

local function ConvertOutdoorData()
	if not Map.IsOutdoor() then
		return false
	end

	local MapVertexes = {}
	local MapFacets = {}
	local MapRooms = {}
	local Val

	local AreaBoxExtraSize = 64 -- used for detecting neighbour facets to increase tracing precision
	local AreaSize = OutdoorBoundaries.AreaSize

	-- set empty default room
	MapRooms[1] = {
		MinX = -30000 - AreaBoxExtraSize,
		MaxX = -30000 + AreaBoxExtraSize,
		MinY = -30000 - AreaBoxExtraSize,
		MaxY = -30000 + AreaBoxExtraSize,
		MinZ = -30000,
		MaxZ = -30000,
		FloorsCount = 0,
		Floors = {},
		WallsCount = 0,
		Walls = {},
		CeilsCount = 0,
		Ceils = {}
	}

	-- Init areas
	for X = OutdoorBoundaries.MinX, OutdoorBoundaries.MaxX, AreaSize do
		for Y = OutdoorBoundaries.MinY, OutdoorBoundaries.MaxY, AreaSize do
			MapRooms[#MapRooms + 1] = {
				MinX = X - AreaBoxExtraSize,
				MaxX = X + AreaBoxExtraSize + AreaSize,
				MinY = Y - AreaBoxExtraSize,
				MaxY = Y + AreaBoxExtraSize + AreaSize,
				MinZ = -1,
				MaxZ = 4096,
				FloorsCount = 0,
				Floors = {},
				WallsCount = 0,
				Walls = {},
				CeilsCount = 0,
				Ceils = {}
			}
		end
	end

	-- Interpret ground as vertexes and facets
	local GroundVertexes = {}
	local aX, aY, TileId
	for Y, Yt in Map.HeightMap do
		aY = (64 - Y)*512
		-- Height-map row zero is world Y = 32768, one unit above the largest
		-- coordinate the signed 16-bit block-map format can represent.  Keep
		-- that outer edge at the representable boundary; writing it unchanged
		-- used to wrap it across the map to -32768.
		if aY > 0x7fff then
			aY = 0x7fff
		end
		GroundVertexes[Y] = {}
		for X, Height in Yt do
			aX = (X - 64)*512
			Val = {Id = #MapVertexes + 1, X = aX, Y = aY, Z = Height*32}
			MapVertexes[Val.Id] = Val
			GroundVertexes[Y][X] = Val
		end
	end

	local V1, V2, V3, V4, TileId
	for X, Yt in pairs(GroundVertexes) do
		for Y, Vertex in pairs(Yt) do
			if GroundVertexes[X+1] and GroundVertexes[X+1][Y+1] then
				V1, V2, V3, V4 = Vertex, GroundVertexes[X][Y+1], GroundVertexes[X+1][Y+1], GroundVertexes[X+1][Y]

				TileId = TileAbsoluteId((V1.X + V3.X)/2, (V1.Y + V3.Y)/2)
				if Game.CurrentTileBin[TileId].Water then
					-- skip water facets as impassable

				-- triangulate non-horizontal facets
				elseif V1.Z == V2.Z and V2.Z == V3.Z and V3.Z == V4.Z then
					Val = {
						VertexIds = {V1.Id, V2.Id, V3.Id, V4.Id},
						Room = 0,
						MinX = math.min(V1.X, V2.X, V3.X, V4.X),
						MaxX = math.max(V1.X, V2.X, V3.X, V4.X),
						MinY = math.min(V1.Y, V2.Y, V3.Y, V4.Y),
						MaxY = math.max(V1.Y, V2.Y, V3.Y, V4.Y),
						MinZ = V1.Z,
						MaxZ = V1.Z,
						-- 3 - horizontal floor, 4 - non-horizontal floor
						PolygonType = 3}

					MapFacets[#MapFacets + 1] = Val
				else
					Val = {
						VertexIds = {V1.Id, V2.Id, V3.Id},
						Room = 0,
						MinX = math.min(V1.X, V2.X, V3.X),
						MaxX = math.max(V1.X, V2.X, V3.X),
						MinY = math.min(V1.Y, V2.Y, V3.Y),
						MaxY = math.max(V1.Y, V2.Y, V3.Y),
						MinZ = math.min(V1.Z, V2.Z, V3.Z),
						MaxZ = math.max(V1.Z, V2.Z, V3.Z),
						PolygonType = 4}

					MapFacets[#MapFacets + 1] = Val

					Val = {
						VertexIds = {V1.Id, V3.Id, V4.Id},
						Room = 0,
						MinX = math.min(V1.X, V3.X, V4.X),
						MaxX = math.max(V1.X, V3.X, V4.X),
						MinY = math.min(V1.Y, V3.Y, V4.Y),
						MaxY = math.max(V1.Y, V3.Y, V4.Y),
						MinZ = math.min(V1.Z, V3.Z, V4.Z),
						MaxZ = math.max(V1.Z, V3.Z, V4.Z),
						PolygonType = 4}

					MapFacets[#MapFacets + 1] = Val
				end

			end
		end
	end

	-- Process models
	for ModelId, Model in Map.Models do
		local CurVertexList = {}
		for VertexId, Vertex in Model.Vertexes do
			CurVertexList[VertexId] = #MapVertexes + 1
			MapVertexes[#MapVertexes + 1] = {X = Vertex.X, Y = Vertex.Y, Z = Vertex.Z}
		end

		for FacetId, Facet in Model.Facets do
			Val = {
				VertexIds = {},
				Room = 0,
				MinX = Facet.MinX,
				MaxX = Facet.MaxX,
				MinY = Facet.MinY,
				MaxY = Facet.MaxY,
				MinZ = Facet.MinZ,
				MaxZ = Facet.MaxZ,
				PolygonType = Facet.PolygonType}

			if Val.PolygonType ~= 3 then -- horizontal floor
				-- increase Z bounds to force small facets detection.
				Val.MinZ = Val.MinZ - 50
				Val.MaxZ = Val.MaxZ + 50
			end

			for _, VertexId in Facet.VertexIds do
				table.insert(Val.VertexIds, CurVertexList[VertexId])
			end
			MapFacets[#MapFacets + 1] = Val
		end
	end

	-- Interpret sprites as X facets pairs
	local DecListItem
	local GrowBoundsVal = 50
	local SpriteFacets, SpriteVertexes = {}, {}
	local SminX, SmaxX, SminY, SmaxY, Radius, BaseId
	for SpriteId, Sprite in Map.Sprites do
		DecListItem = Game.DecListBin[Sprite.DecListId]
		if not DecListItem.NoBlockMovement and not DecListItem.NoDraw
			and DecListItem.Radius > 30 and DecListItem.Height > 30 then -- sprites with sizes less than 30 do not block movement

			Radius = DecListItem.Radius + GrowBoundsVal
			BaseId = #MapVertexes

			SpriteVertexes[1] = {Id = BaseId + 1, X = Sprite.X + Radius, Y = Sprite.Y + Radius, Z = Sprite.Z} -- >^
			SpriteVertexes[2] = {Id = BaseId + 2, X = Sprite.X - Radius, Y = Sprite.Y + Radius, Z = Sprite.Z} -- <^
			SpriteVertexes[3] = {Id = BaseId + 3, X = Sprite.X + Radius, Y = Sprite.Y - Radius, Z = Sprite.Z} -- >
			SpriteVertexes[4] = {Id = BaseId + 4, X = Sprite.X - Radius, Y = Sprite.Y - Radius, Z = Sprite.Z} -- <

			SpriteVertexes[5] = {Id = BaseId + 5, X = Sprite.X + Radius, Y = Sprite.Y + Radius, Z = Sprite.Z + DecListItem.Height}
			SpriteVertexes[6] = {Id = BaseId + 6, X = Sprite.X - Radius, Y = Sprite.Y + Radius, Z = Sprite.Z + DecListItem.Height}
			SpriteVertexes[7] = {Id = BaseId + 7, X = Sprite.X + Radius, Y = Sprite.Y - Radius, Z = Sprite.Z + DecListItem.Height}
			SpriteVertexes[8] = {Id = BaseId + 8, X = Sprite.X - Radius, Y = Sprite.Y - Radius, Z = Sprite.Z + DecListItem.Height}

			-- register vertexes
			for _, Vertex in ipairs(SpriteVertexes) do
				MapVertexes[Vertex.Id] = Vertex
			end

			SminX, SmaxX, SminY, SmaxY = Sprite.X - Radius, Sprite.X + Radius, Sprite.Y - Radius, Sprite.Y + Radius

			-- X

			SpriteFacets[1] = {VertexIds = {SpriteVertexes[1].Id, SpriteVertexes[5].Id, SpriteVertexes[8].Id, SpriteVertexes[4].Id},
				MinX = SminX, MaxX = SmaxX, MinY = SminY, MaxY = SmaxY}

			SpriteFacets[2] = {VertexIds = {SpriteVertexes[2].Id, SpriteVertexes[6].Id, SpriteVertexes[7].Id, SpriteVertexes[3].Id},
				MinX = SminX, MaxX = SmaxX, MinY = SminY, MaxY = SmaxY}

			-- Cube

			SpriteFacets[3] = {VertexIds = {SpriteVertexes[1].Id, SpriteVertexes[5].Id, SpriteVertexes[6].Id, SpriteVertexes[2].Id},
				MinX = SminX, MaxX = SmaxX, MinY = SminY, MaxY = SmaxY}

			SpriteFacets[4] = {VertexIds = {SpriteVertexes[3].Id, SpriteVertexes[7].Id, SpriteVertexes[8].Id, SpriteVertexes[4].Id},
				MinX = SminX, MaxX = SmaxX, MinY = SminY, MaxY = SmaxY}

			SpriteFacets[5] = {VertexIds = {SpriteVertexes[1].Id, SpriteVertexes[5].Id, SpriteVertexes[7].Id, SpriteVertexes[3].Id},
				MinX = SminX, MaxX = SmaxX, MinY = SminY, MaxY = SmaxY}

			SpriteFacets[6] = {VertexIds = {SpriteVertexes[2].Id, SpriteVertexes[6].Id, SpriteVertexes[8].Id, SpriteVertexes[4].Id},
				MinX = SminX, MaxX = SmaxX, MinY = SminY, MaxY = SmaxY}

			-- set rest facet props and register facets
			for _, Facet in ipairs(SpriteFacets) do
				MapFacets[#MapFacets+1] = Facet
				Facet.Room = 0
				Facet.PolygonType = 1 -- wall
				Facet.MinZ = Sprite.Z - GrowBoundsVal
				Facet.MaxZ = Sprite.Z + DecListItem.Height + GrowBoundsVal
			end
		end
	end

	-- Model data can contain duplicate-coordinate or fully collinear facets.
	-- They cannot define a plane for the native tracer, so omit them before ids
	-- and room lists are assigned.  Vertexes remain stable and may be shared.
	local SafeFacets = {}
	local DegenerateFacetsOmitted = 0
	for _, Facet in ipairs(MapFacets) do
		if FacetHasNativePlane(Facet.VertexIds, MapVertexes) then
			SafeFacets[#SafeFacets + 1] = Facet
		else
			DegenerateFacetsOmitted = DegenerateFacetsOmitted + 1
		end
	end
	MapFacets = SafeFacets
	Pathfinder.LastOutdoorConversionDegenerateFacets = DegenerateFacetsOmitted

	-- Assign facets to the synthetic 55x55 room grid.  Computing the intersecting
	-- cell range is equivalent to testing every expanded room bounding box, but
	-- avoids roughly 120 million tests on a typical outdoor map.
	local function BBoxesIntersect(A, B)
		return	A.MinX <= B.MaxX and A.MaxX >= B.MinX
			and	A.MinY <= B.MaxY and A.MaxY >= B.MinY
	end

	local function AddFacetToRoom(RoomId, FacetId, Facet)
		local Room = MapRooms[RoomId]
		if Facet.PolygonType == 1 then -- wall
			table.insert(Room.Walls, FacetId)
		elseif Facet.PolygonType == 3 or Facet.PolygonType == 4 then -- floor
			table.insert(Room.Floors, FacetId)
		else -- ceiling
			table.insert(Room.Ceils, FacetId)
		end
		-- Lua rooms are one-based, while the synthetic native array is
		-- zero-based (MapRooms[1] is binary room zero).
		Facet.Room = RoomId - 1
	end

	local GridWidth = (OutdoorBoundaries.MaxX - OutdoorBoundaries.MinX)/AreaSize + 1
	for FacetId, Facet in ipairs(MapFacets) do
		if BBoxesIntersect(MapRooms[1], Facet) then
			AddFacetToRoom(1, FacetId, Facet)
		end

		local MinCellX = math.max(0, math.ceil((Facet.MinX - OutdoorBoundaries.MinX - AreaSize - AreaBoxExtraSize)/AreaSize))
		local MaxCellX = math.min(GridWidth - 1, math.floor((Facet.MaxX - OutdoorBoundaries.MinX + AreaBoxExtraSize)/AreaSize))
		local MinCellY = math.max(0, math.ceil((Facet.MinY - OutdoorBoundaries.MinY - AreaSize - AreaBoxExtraSize)/AreaSize))
		local MaxCellY = math.min(GridWidth - 1, math.floor((Facet.MaxY - OutdoorBoundaries.MinY + AreaBoxExtraSize)/AreaSize))

		for CellX = MinCellX, MaxCellX do
			for CellY = MinCellY, MaxCellY do
				AddFacetToRoom(2 + CellX*GridWidth + CellY, FacetId, Facet)
			end
		end
	end

	-- set "count" fields, cut extra size, calc bin size
	local extraSize = 0
	-- The serialized vertex and facet blocks each contain an empty element at
	-- index zero so Lua's one-based ids match the assembly's zero-based ids.
	local binSize = (#MapVertexes + 1)*6 + (#MapFacets + 1)*96 + #MapRooms*120
	for FacetId, Facet in ipairs(MapFacets) do
		Facet.VertexesCount = #Facet.VertexIds
	end

	for RoomId, Room in ipairs(MapRooms) do
		Room.FloorsCount = #Room.Floors
		Room.WallsCount = #Room.Walls
		Room.CeilsCount = #Room.Ceils

		extraSize = extraSize + (Room.FloorsCount + Room.WallsCount + Room.CeilsCount)*2

		Room.MinX = Room.MinX + AreaBoxExtraSize
		Room.MaxX = Room.MaxX - AreaBoxExtraSize
		Room.MinY = Room.MinY + AreaBoxExtraSize
		Room.MaxY = Room.MaxY - AreaBoxExtraSize
		Room.MinZ = Room.MinZ + 1
	end

	return {Rooms = MapRooms, Facets = MapFacets, Vertexes = MapVertexes,
		binSize = binSize, extraSize = extraSize,
		DegenerateFacetsOmitted = DegenerateFacetsOmitted}
end

local LegacyBinVersion = 1
local BinVersion = 2
local BinMapDataProps = {
	sizes = 		{R = 120, F = 96, V = 6},
	packedsizes = 	{R = 24, F = 96, V = 6},

	fields = {
		R = {
			FloorsCount	= {m = u4, offset = 0x8,  packed = 0},
			WallsCount	= {m = u4, offset = 0x10, packed = 4},
			CeilsCount	= {m = u4, offset = 0x18, packed = 8},
			MinX		= {m = i2, offset = 0x6C, packed = 12},
			MaxX		= {m = i2, offset = 0x6E, packed = 14},
			MinY		= {m = i2, offset = 0x70, packed = 16},
			MaxY		= {m = i2, offset = 0x72, packed = 18},
			MinZ		= {m = i2, offset = 0x74, packed = 20},
			MaxZ		= {m = i2, offset = 0x76, packed = 22}},

		F = {
			Room = {m = u2, offset = 0x4c, packed = 0x4c},
			MinX = {m = i2, offset = 0x50, packed = 0x50},
			MaxX = {m = i2, offset = 0x52, packed = 0x52},
			MinY = {m = i2, offset = 0x54, packed = 0x54},
			MaxY = {m = i2, offset = 0x56, packed = 0x56},
			MinZ = {m = i2, offset = 0x58, packed = 0x58},
			MaxZ = {m = i2, offset = 0x5a, packed = 0x5a},
			PolygonType = 	{m = u1, offset = 0x5c, packed = 0x5c},
			VertexesCount = {m = u1, offset = 0x5d, packed = 0x5d}},

		V = {
			X = {m = i2, offset = 0, packed = 0},
			Y = {m = i2, offset = 2, packed = 2},
			Z = {m = i2, offset = 4, packed = 4}}},

	tables = {
		R = {
			Floors	= {m = u2, offset = 0xC,  convId = 4},
			Walls	= {m = u2, offset = 0x14, convId = 5},
			Ceils	= {m = u2, offset = 0x1C, convId = 6}},

		F = {
			VertexIds = {m = u2, offset = 0x30, convId = 3}},

		V = {}}
	}

local function ExportMapDataBin(MapData)
	local Props = BinMapDataProps
	local ExpectedAreaWidth = (OutdoorBoundaries.MaxX - OutdoorBoundaries.MinX)/OutdoorBoundaries.AreaSize + 1
	local ExpectedRooms = ExpectedAreaWidth*ExpectedAreaWidth + 1
	local MaxSerializedSize = 0x4000000 -- reject accidental/corrupt exports above 64 MiB

	local function ExportError(Message)
		error("Invalid pathfinder map data: " .. Message, 2)
	end

	local function DenseArray(Value, Name)
		if type(Value) ~= "table" then
			ExportError(Name .. " must be a table")
		end
		local Count = #Value
		for i = 1, Count do
			if Value[i] == nil then
				ExportError(Name .. " is not a dense one-based array")
			end
		end
		for Key in pairs(Value) do
			if type(Key) ~= "number" or Key % 1 ~= 0 or Key < 1 or Key > Count then
				ExportError(Name .. " contains a non-array key")
			end
		end
		return Count
	end

	local function IntegerInRange(Value, Min, Max, Name)
		if type(Value) ~= "number" or Value % 1 ~= 0 or Value < Min or Value > Max then
			ExportError(Name .. " must be an integer in [" .. Min .. ", " .. Max .. "]")
		end
		return Value
	end

	if type(MapData) ~= "table" then
		ExportError("root value must be a table")
	end
	local MapRooms, MapFacets, MapVertexes = MapData.Rooms, MapData.Facets, MapData.Vertexes
	local VertexCount = DenseArray(MapVertexes, "Vertexes")
	local FacetCount = DenseArray(MapFacets, "Facets")
	local RoomCount = DenseArray(MapRooms, "Rooms")
	if VertexCount > 0xffff then
		ExportError("more than 65535 vertexes cannot be represented by u2 ids")
	end
	if FacetCount > 0xffff then
		ExportError("more than 65535 facets cannot be represented by u2 ids")
	end
	if RoomCount ~= ExpectedRooms then
		ExportError("expected " .. ExpectedRooms .. " rooms, got " .. RoomCount)
	end

	for VertexId, Vertex in ipairs(MapVertexes) do
		if type(Vertex) ~= "table" then
			ExportError("Vertexes[" .. VertexId .. "] must be a table")
		end
		IntegerInRange(Vertex.X, -0x8000, 0x7fff, "Vertexes[" .. VertexId .. "].X")
		IntegerInRange(Vertex.Y, -0x8000, 0x7fff, "Vertexes[" .. VertexId .. "].Y")
		IntegerInRange(Vertex.Z, -0x8000, 0x7fff, "Vertexes[" .. VertexId .. "].Z")
	end

	for FacetId, Facet in ipairs(MapFacets) do
		if type(Facet) ~= "table" then
			ExportError("Facets[" .. FacetId .. "] must be a table")
		end
		local IdCount = DenseArray(Facet.VertexIds, "Facets[" .. FacetId .. "].VertexIds")
		if IdCount < 3 or IdCount > 24 then
			ExportError("Facets[" .. FacetId .. "] must contain 3 to 24 inline vertex ids")
		end
		if Facet.VertexesCount ~= IdCount then
			ExportError("Facets[" .. FacetId .. "].VertexesCount does not match VertexIds")
		end
		local FirstId = Facet.VertexIds[1]
		local HasDifferentVertex = false
		for Position, VertexId in ipairs(Facet.VertexIds) do
			IntegerInRange(VertexId, 1, VertexCount,
				"Facets[" .. FacetId .. "].VertexIds[" .. Position .. "]")
			HasDifferentVertex = HasDifferentVertex or VertexId ~= FirstId
		end
		if not HasDifferentVertex then
			ExportError("Facets[" .. FacetId .. "] has no two distinct vertex ids")
		end
		if not FacetHasNativePlane(Facet.VertexIds, MapVertexes) then
			ExportError("Facets[" .. FacetId .. "] cannot define a native tracing plane")
		end
		IntegerInRange(Facet.Room, 0, RoomCount - 1, "Facets[" .. FacetId .. "].Room")
		IntegerInRange(Facet.PolygonType, 0, 0xff, "Facets[" .. FacetId .. "].PolygonType")
		for _, Field in ipairs({"MinX", "MaxX", "MinY", "MaxY", "MinZ", "MaxZ"}) do
			IntegerInRange(Facet[Field], -0x8000, 0x7fff, "Facets[" .. FacetId .. "]." .. Field)
		end
		if Facet.MinX > Facet.MaxX or Facet.MinY > Facet.MaxY or Facet.MinZ > Facet.MaxZ then
			ExportError("Facets[" .. FacetId .. "] has inverted bounds")
		end
	end

	local SerializedExtraSize = 0
	local RoomTableNames = {"Floors", "Walls", "Ceils"}
	for RoomId, Room in ipairs(MapRooms) do
		if type(Room) ~= "table" then
			ExportError("Rooms[" .. RoomId .. "] must be a table")
		end
		for _, Field in ipairs({"MinX", "MaxX", "MinY", "MaxY", "MinZ", "MaxZ"}) do
			IntegerInRange(Room[Field], -0x8000, 0x7fff, "Rooms[" .. RoomId .. "]." .. Field)
		end
		for _, TableName in ipairs(RoomTableNames) do
			local List = Room[TableName]
			local ListCount = DenseArray(List, "Rooms[" .. RoomId .. "]." .. TableName)
			if ListCount > 0xffff then
				ExportError("Rooms[" .. RoomId .. "]." .. TableName .. " exceeds the native u2 count")
			end
			if Room[TableName .. "Count"] ~= ListCount then
				ExportError("Rooms[" .. RoomId .. "]." .. TableName .. "Count does not match its list")
			end
			for Position, Item in ipairs(List) do
				IntegerInRange(Item, 1, FacetCount,
					"Rooms[" .. RoomId .. "]." .. TableName .. "[" .. Position .. "]")
			end
			SerializedExtraSize = SerializedExtraSize + ListCount*2
		end
	end

	local GeneralSize = (VertexCount + 1)*Props.sizes.V
		+ (FacetCount + 1)*Props.sizes.F + RoomCount*Props.sizes.R
	if GeneralSize + SerializedExtraSize > MaxSerializedSize then
		ExportError("expanded data exceeds the 64 MiB safety limit")
	end

	-- Construct the complete file before opening its destination.  Validation or
	-- serialization failures therefore cannot truncate the last good block map.
	local output = {}
	local tinsert = table.insert
	local memstr = mem.string
	local buff = mem.malloc(Props.sizes.R)
	if not buff or buff == 0 then
		error("Could not allocate the pathfinder export buffer", 2)
	end

	local function BuildOutput()
		local function ClearBuff()
			mem.fill(buff, Props.sizes.R, 0)
		end

		local function SetSplitter()
			u4[buff] = 0xffffffff
			tinsert(output, memstr(buff, 4, true))
		end

		local function SetElemHeader(Size, Type)
			u4[buff] = Size
			u1[buff+4] = Type
			tinsert(output, memstr(buff, 5, true))
		end

		ClearBuff()
		u4[buff] = BinVersion
		u4[buff+4] = GeneralSize
		u4[buff+8] = SerializedExtraSize
		tinsert(output, memstr(buff, 12, true))
		SetSplitter()

		SetElemHeader((VertexCount + 1)*Props.packedsizes.V, 0)
		ClearBuff()
		tinsert(output, memstr(buff, Props.packedsizes.V, true))
		for _, Vertex in ipairs(MapVertexes) do
			for Field, Prop in pairs(Props.fields.V) do
				Prop.m[buff + Prop.packed] = Vertex[Field]
			end
			tinsert(output, memstr(buff, Props.packedsizes.V, true))
		end

		SetElemHeader((FacetCount + 1)*Props.packedsizes.F, 1)
		ClearBuff()
		tinsert(output, memstr(buff, Props.packedsizes.F, true))
		for _, Facet in ipairs(MapFacets) do
			ClearBuff()
			for Field, Prop in pairs(Props.fields.F) do
				Prop.m[buff + Prop.packed] = Facet[Field]
			end
			for Position, VertexId in ipairs(Facet.VertexIds) do
				u2[buff + (Position - 1)*2] = VertexId
			end
			tinsert(output, memstr(buff, Props.packedsizes.F, true))
		end

		local OrderedRoomTables = {
			{"Floors", Props.tables.R.Floors},
			{"Walls", Props.tables.R.Walls},
			{"Ceils", Props.tables.R.Ceils},
		}
		for _, Room in ipairs(MapRooms) do
			ClearBuff()
			SetElemHeader(Props.packedsizes.R, 2)
			for Field, Prop in pairs(Props.fields.R) do
				Prop.m[buff + Prop.packed] = Room[Field]
			end
			tinsert(output, memstr(buff, Props.packedsizes.R, true))

			for _, TableInfo in ipairs(OrderedRoomTables) do
				local TableName, Prop = TableInfo[1], TableInfo[2]
				local List = Room[TableName]
				SetElemHeader(#List*2, Prop.convId)
				for _, Item in ipairs(List) do
					u2[buff] = Item
					tinsert(output, memstr(buff, 2, true))
				end
			end
		end

		return table.concat(output, "")
	end

	local Built, Serialized = pcall(BuildOutput)
	mem.free(buff)
	if not Built then
		error(Serialized, 2)
	end
	if #Serialized > MaxSerializedSize then
		ExportError("serialized file exceeds the 64 MiB safety limit")
	end

	local Path = GetOutdoorBlockMapPath(nil, true)
	local TempPath = Path .. ".tmp"
	local bin, OpenError = io.open(TempPath, "wb")
	if not bin then
		error("Could not open temporary pathfinder data for writing: " .. TempPath
			.. (OpenError and " (" .. OpenError .. ")" or ""), 2)
	end
	bin:setvbuf("no")
	local DeleteFileA = mem.dll["kernel32"].DeleteFileA
	local function DeleteTemp()
		pcall(function() DeleteFileA(TempPath) end)
	end
	local IOCallOk, IOOk, IOError = pcall(function()
		local Ok, Message = bin:write(Serialized)
		if not Ok then
			return nil, Message
		end
		Ok, Message = bin:flush()
		if not Ok then
			return nil, Message
		end
		Ok, Message = bin:close()
		if not Ok then
			return nil, Message
		end
		return true
	end)
	if not IOCallOk or not IOOk then
		pcall(function() bin:close() end)
		DeleteTemp()
		error("Could not completely write pathfinder data: "
			.. tostring(IOError or IOOk), 2)
	end

	local Verify = io.open(TempPath, "rb")
	local WrittenSize = Verify and Verify:seek("end")
	if Verify then
		Verify:close()
	end
	if WrittenSize ~= #Serialized then
		DeleteTemp()
		error("Pathfinder data write verification failed for " .. TempPath, 2)
	end

	-- Replace only after the temporary file is complete.  MOVEFILE_WRITE_THROUGH
	-- keeps a failed replacement from destroying the previous valid map.
	local MoveFileExA = mem.dll["kernel32"].MoveFileExA
	local ReplaceCallOk, ReplaceResult = pcall(MoveFileExA, TempPath, Path, 0x1 + 0x8)
	if not ReplaceCallOk or ReplaceResult == 0 then
		DeleteTemp()
		error("Could not replace pathfinder data file: " .. Path, 2)
	end
	return true
end

-- Only for the size-checked file records and the private expansion buffer.
-- Avoid tracing MMExtension's per-field memory probes in these hot loops:
-- on Box64 with LAA they can crash LuaJIT during outdoor map loading.
local function BlockMapAccess(ctype, buffers)
	local width = ffi.sizeof(ctype)
	local ptr = ffi.typeof(ctype .. "*")
	return setmetatable({}, {
		__index = function(_, address)
			if address < buffers.input or address + width > buffers.inputEnd then
				assert(buffers.output and address >= buffers.output and address + width <= buffers.outputEnd,
					"block-map read outside buffer")
			end
			return ffi.cast(ptr, bit.tobit(address))[0]
		end,
		__newindex = function(_, address, value)
			assert(address >= buffers.output and address + width <= buffers.outputEnd,
				"block-map write outside buffer")
			-- Preserve high pointers in the expanded map on 32-bit LuaJIT.
			if ctype == "uint32_t" then
				ffi.cast("int32_t*", bit.tobit(address))[0] = bit.tobit(value)
			else
				ffi.cast(ptr, bit.tobit(address))[0] = value
			end
		end,
	})
end

local function LoadMapDataBin()
	local Path = GetOutdoorBlockMapPath()
	local Props = BinMapDataProps
	local ExpectedAreaWidth = (OutdoorBoundaries.MaxX - OutdoorBoundaries.MinX)/OutdoorBoundaries.AreaSize + 1
	local ExpectedRooms = ExpectedAreaWidth*ExpectedAreaWidth + 1
	local MaxSerializedSize = 0x4000000

	local function Reject(Message)
		Pathfinder.LastBlockMapInfo = nil
		Pathfinder.LastBlockMapError = Path .. ": " .. tostring(Message)
		return 0, 0, 0
	end

	if ThreadHandler ~= 0 then
		return Reject("cannot replace block-map memory while the pathfinder worker exists")
	end

	local Loaded, bin = pcall(io.LoadString, Path)
	if not Loaded or type(bin) ~= "string" then
		return Reject(bin or "could not read file")
	end
	local readsize = #bin
	if readsize < 16 or readsize > MaxSerializedSize then
		return Reject("file size is outside the supported range")
	end

	local binptr = mem.topointer(bin)
	-- Retain the backing string for the lifetime of the file pointers.
	local buffers = {input = binptr, inputEnd = binptr + readsize, source = bin}
	local u1, u2 = BlockMapAccess("uint8_t", buffers), BlockMapAccess("uint16_t", buffers)
	local u4, i2 = BlockMapAccess("uint32_t", buffers), BlockMapAccess("int16_t", buffers)
	local fields = {[mem.u4] = u4, [mem.i2] = i2}
	local function ParseError(Message)
		error(Message, 0)
	end

	local Parsed, Meta = pcall(function()
		local FileBinVersion = u4[binptr]
		if FileBinVersion ~= LegacyBinVersion and FileBinVersion ~= BinVersion then
			ParseError("unsupported block-map version " .. FileBinVersion)
		end
		if u4[binptr + 12] ~= 0xffffffff then
			ParseError("bad block-map splitter")
		end

		local Result = {
			Version = FileBinVersion,
			HeaderGeneralSize = u4[binptr + 4],
			HeaderExtraSize = u4[binptr + 8],
			GeneralSize = 0,
			ExtraSize = 0,
			SerializedExtraSize = 0,
			LegacyFacetExtraSize = 0,
			Records = {},
			RoomCount = 0,
			DegenerateFacets = {},
			DegenerateFacetCount = 0,
			FilteredRoomReferences = 0,
		}
		local ScanPos = 16
		local Stage = 0 -- 0: vertexes, 1: facets, 2: rooms
		local CurrentRoom

		local function FinishRoom()
			if CurrentRoom then
				for Converter = 4, 6 do
					if not CurrentRoom.Seen[Converter] then
						ParseError("room " .. Result.RoomCount .. " is missing subtable " .. Converter)
					end
				end
			end
		end

		local function FacetHasFilePlane(FacetPtr, IdCount)
			local FirstId = u2[FacetPtr]
			local FirstVertex = Result.VertexPayloadPtr + FirstId*Props.sizes.V
			local FirstX, FirstY, FirstZ = i2[FirstVertex], i2[FirstVertex + 2], i2[FirstVertex + 4]
			local SecondPosition, UX, UY, UZ
			for Position = 1, IdCount - 1 do
				local VertexId = u2[FacetPtr + Position*2]
				if VertexId ~= FirstId then
					local VertexPtr = Result.VertexPayloadPtr + VertexId*Props.sizes.V
					SecondPosition = Position
					UX = i2[VertexPtr] - FirstX
					UY = i2[VertexPtr + 2] - FirstY
					UZ = i2[VertexPtr + 4] - FirstZ
					break
				end
			end
			if not SecondPosition or UX == 0 and UY == 0 and UZ == 0 then
				return false
			end

			for Position = SecondPosition + 1, IdCount - 1 do
				local VertexId = u2[FacetPtr + Position*2]
				local VertexPtr = Result.VertexPayloadPtr + VertexId*Props.sizes.V
				local VX = i2[VertexPtr] - FirstX
				local VY = i2[VertexPtr + 2] - FirstY
				local VZ = i2[VertexPtr + 4] - FirstZ
				local CrossState = NativeCrossState(UX, UY, UZ, VX, VY, VZ)
				if CrossState == nil then
					return false
				elseif CrossState then
					return true
				end
			end
			return false
		end

		while ScanPos < readsize do
			if readsize - ScanPos < 5 then
				ParseError("truncated record header at byte " .. ScanPos)
			end
			local HeaderPos = ScanPos
			local CurSize = u4[binptr + HeaderPos]
			local CurConverter = u1[binptr + HeaderPos + 4]
			local PayloadPos = HeaderPos + 5
			if CurSize > readsize - PayloadPos then
				ParseError("truncated record payload at byte " .. HeaderPos)
			end
			local PayloadPtr = binptr + PayloadPos
			local Record = {Converter = CurConverter, Size = CurSize, PayloadPos = PayloadPos}
			Result.Records[#Result.Records + 1] = Record

			if CurConverter == 0 then
				if Stage ~= 0 or CurSize < Props.sizes.V or CurSize % Props.sizes.V ~= 0 then
					ParseError("invalid or misplaced vertex block")
				end
				Result.VertexCount = CurSize/Props.sizes.V
				Result.VertexPayloadPtr = PayloadPtr
				if Result.VertexCount > 0x10000 then
					ParseError("vertex block exceeds u2 ids")
				end
				for Offset = 0, Props.sizes.V - 1 do
					if u1[PayloadPtr + Offset] ~= 0 then
						ParseError("vertex zero is not empty")
					end
				end
				Result.GeneralSize = Result.GeneralSize + CurSize
				Stage = 1

			elseif CurConverter == 1 then
				if Stage ~= 1 or CurSize < Props.sizes.F or CurSize % Props.sizes.F ~= 0 then
					ParseError("invalid or misplaced facet block")
				end
				Result.FacetCount = CurSize/Props.sizes.F
				if Result.FacetCount > 0x10000 then
					ParseError("facet block exceeds u2 ids")
				end
				if u1[PayloadPtr + 0x5d] ~= 0 then
					ParseError("facet zero has a nonzero vertex count")
				end
				if FileBinVersion == BinVersion then
					for Offset = 0, Props.sizes.F - 1 do
						if u1[PayloadPtr + Offset] ~= 0 then
							ParseError("version-two facet zero is not empty")
						end
					end
				end

				for FacetId = 1, Result.FacetCount - 1 do
					local FacetPtr = PayloadPtr + FacetId*Props.sizes.F
					local IdCount = u1[FacetPtr + 0x5d]
					if IdCount < 3 or IdCount > 24 then
						ParseError("facet " .. FacetId .. " has an invalid vertex count")
					end
					if u1[FacetPtr + 0x5e] ~= 0 then
						ParseError("facet " .. FacetId .. " has a nonzero vertex-count high byte")
					end
					local FirstId = u2[FacetPtr]
					local HasDifferentVertex = false
					for Position = 0, IdCount - 1 do
						local VertexId = u2[FacetPtr + Position*2]
						if VertexId == 0 or VertexId >= Result.VertexCount then
							ParseError("facet " .. FacetId .. " references an invalid vertex")
						end
						HasDifferentVertex = HasDifferentVertex or VertexId ~= FirstId
					end
					if not HasDifferentVertex then
						ParseError("facet " .. FacetId .. " has no two distinct vertexes")
					end
					if not FacetHasFilePlane(FacetPtr, IdCount) then
						Result.DegenerateFacets[FacetId] = true
						Result.DegenerateFacetCount = Result.DegenerateFacetCount + 1
					end
					if i2[FacetPtr + 0x50] > i2[FacetPtr + 0x52]
						or i2[FacetPtr + 0x54] > i2[FacetPtr + 0x56]
						or i2[FacetPtr + 0x58] > i2[FacetPtr + 0x5a] then
						ParseError("facet " .. FacetId .. " has inverted bounds")
					end
					local RoomId = u2[FacetPtr + 0x4c]
					local MaxRoomId = FileBinVersion == LegacyBinVersion and ExpectedRooms or ExpectedRooms - 1
					if RoomId > MaxRoomId then
						ParseError("facet " .. FacetId .. " references an invalid room")
					end
					Result.LegacyFacetExtraSize = Result.LegacyFacetExtraSize + IdCount*2 + 2
				end
				Result.GeneralSize = Result.GeneralSize + CurSize
				Stage = 2

			elseif CurConverter == 2 then
				if Stage ~= 2 or CurSize ~= Props.packedsizes.R then
					ParseError("invalid or misplaced room block")
				end
				FinishRoom()
				Result.RoomCount = Result.RoomCount + 1
				CurrentRoom = {
					Counts = {[4] = u4[PayloadPtr], [5] = u4[PayloadPtr + 4], [6] = u4[PayloadPtr + 8]},
					Seen = {},
				}
				for Converter = 4, 6 do
					if CurrentRoom.Counts[Converter] > 0xffff then
						ParseError("room " .. Result.RoomCount .. " subtable count exceeds u2")
					end
				end
				Result.GeneralSize = Result.GeneralSize + Props.sizes.R

			elseif CurConverter >= 4 and CurConverter <= 6 then
				if Stage ~= 2 or not CurrentRoom or CurrentRoom.Seen[CurConverter] then
					ParseError("duplicate or misplaced room subtable " .. CurConverter)
				end
				if CurSize ~= CurrentRoom.Counts[CurConverter]*2 then
					ParseError("room " .. Result.RoomCount .. " subtable size/count mismatch")
				end
				local KeptCount = 0
				for Offset = 0, CurSize - 2, 2 do
					local FacetId = u2[PayloadPtr + Offset]
					if FacetId == 0 or FacetId >= Result.FacetCount then
						ParseError("room " .. Result.RoomCount .. " references an invalid facet")
					end
					if Result.DegenerateFacets[FacetId] then
						Result.FilteredRoomReferences = Result.FilteredRoomReferences + 1
					else
						KeptCount = KeptCount + 1
					end
				end
				Record.KeptCount = KeptCount
				CurrentRoom.Seen[CurConverter] = true
				Result.SerializedExtraSize = Result.SerializedExtraSize + CurSize
				Result.ExtraSize = Result.ExtraSize + KeptCount*2

			else
				ParseError("unknown record converter " .. CurConverter)
			end

			ScanPos = PayloadPos + CurSize
		end

		FinishRoom()
		if ScanPos ~= readsize or Stage ~= 2 or not Result.VertexCount or not Result.FacetCount then
			ParseError("incomplete block-map structure")
		end
		if Result.RoomCount ~= ExpectedRooms then
			ParseError("expected " .. ExpectedRooms .. " rooms, got " .. Result.RoomCount)
		end

		local LegacyExtraSize = Result.LegacyFacetExtraSize
			+ Result.SerializedExtraSize*2 + Result.RoomCount*12
		if FileBinVersion == LegacyBinVersion then
			if Result.HeaderGeneralSize + Props.sizes.V + Props.sizes.F ~= Result.GeneralSize
				or Result.HeaderExtraSize ~= LegacyExtraSize then
				ParseError("version-one header does not match the known legacy layout")
			end
		else
			if Result.HeaderGeneralSize ~= Result.GeneralSize
				or Result.HeaderExtraSize ~= Result.SerializedExtraSize then
				ParseError("version-two header sizes do not match its records")
			end
		end

		Result.SpaceSize = Result.GeneralSize + Result.ExtraSize
		if Result.SpaceSize <= 0 or Result.SpaceSize > MaxSerializedSize then
			ParseError("expanded block map exceeds the 64 MiB safety limit")
		end
		return Result
	end)

	if not Parsed then
		return Reject(Meta)
	end

	local GeneralPtr = mem.malloc(Meta.SpaceSize)
	if not GeneralPtr or GeneralPtr == 0 then
		return Reject("could not allocate " .. Meta.SpaceSize .. " bytes")
	end
	buffers.output, buffers.outputEnd = GeneralPtr, GeneralPtr + Meta.SpaceSize
	mem.fill(GeneralPtr, Meta.SpaceSize, 0)
	local ExtraPtr = GeneralPtr + Meta.GeneralSize
	local GeneralPos = GeneralPtr
	local Pointers = {}
	local CurItemPtr
	local subTProps = {
		[4] = Props.tables.R.Floors,
		[5] = Props.tables.R.Walls,
		[6] = Props.tables.R.Ceils,
	}
	local subTCountProps = {
		[4] = Props.fields.R.FloorsCount,
		[5] = Props.fields.R.WallsCount,
		[6] = Props.fields.R.CeilsCount,
	}

	local Expanded, ExpandError = pcall(function()
		for _, Record in ipairs(Meta.Records) do
			local CurConverter, CurSize = Record.Converter, Record.Size
			local SourcePtr = binptr + Record.PayloadPos
			if CurConverter == 0 then
				Pointers.V = GeneralPos
				mem.copy(GeneralPos, SourcePtr, CurSize)
				GeneralPos = GeneralPos + CurSize

			elseif CurConverter == 1 then
				Pointers.F = GeneralPos
				mem.copy(GeneralPos, SourcePtr, CurSize)
				if Meta.Version == LegacyBinVersion then
					-- The old exporter copied its five-byte block header into facet zero.
					-- Clear all contamination before installing the required self-pointer.
					mem.fill(GeneralPos, Props.sizes.F, 0)
				end
				for FacetPtr = GeneralPos, GeneralPos + CurSize - Props.sizes.F, Props.sizes.F do
					u4[FacetPtr + 0x30] = FacetPtr
				end
				for FacetId in pairs(Meta.DegenerateFacets) do
					u1[GeneralPos + FacetId*Props.sizes.F + 0x5d] = 0
				end
				GeneralPos = GeneralPos + CurSize

			elseif CurConverter == 2 then
				Pointers.R = Pointers.R or GeneralPos
				CurItemPtr = GeneralPos
				for _, Prop in pairs(Props.fields.R) do
					local field = fields[Prop.m]
					field[GeneralPos + Prop.offset] = field[SourcePtr + Prop.packed]
				end
				GeneralPos = GeneralPos + Props.sizes.R

			else
				local Prop = subTProps[CurConverter]
				local CountProp = subTCountProps[CurConverter]
				u4[CurItemPtr + Prop.offset] = ExtraPtr
				fields[CountProp.m][CurItemPtr + CountProp.offset] = Record.KeptCount
				for Offset = 0, CurSize - 2, 2 do
					local FacetId = u2[SourcePtr + Offset]
					if not Meta.DegenerateFacets[FacetId] then
						u2[ExtraPtr] = FacetId
						ExtraPtr = ExtraPtr + 2
					end
				end
			end
		end

		if GeneralPos ~= GeneralPtr + Meta.GeneralSize
			or ExtraPtr ~= GeneralPtr + Meta.SpaceSize then
			error("expanded size mismatch", 0)
		end

		if Meta.Version == LegacyBinVersion then
			-- Legacy conversion stored one-based Lua room ids in a zero-based native
			-- field.  Zero means unassigned; all other ids must be shifted down.
			local FixedRoomIds = 0
			for FacetId = 1, Meta.FacetCount - 1 do
				local FacetPtr = Pointers.F + FacetId*Props.sizes.F
				local RoomId = u2[FacetPtr + 0x4c]
				if RoomId > 0 then
					u2[FacetPtr + 0x4c] = RoomId - 1
					FixedRoomIds = FixedRoomIds + 1
				end
			end
			Meta.FixedLegacyRoomIds = FixedRoomIds

			local function FacetMatches(FacetId, A, B, C, D)
				if FacetId < 1 or FacetId >= Meta.FacetCount then
					return false
				end
				local FacetPtr = Pointers.F + FacetId*Props.sizes.F
				return u1[FacetPtr + 0x5c] == 1 and u1[FacetPtr + 0x5d] == 4
					and u2[FacetPtr] == A and u2[FacetPtr + 2] == B
					and u2[FacetPtr + 4] == C and u2[FacetPtr + 6] == D
			end

			local function VertexXYZ(VertexId)
				local VertexPtr = Pointers.V + VertexId*Props.sizes.V
				return i2[VertexPtr], i2[VertexPtr + 2], i2[VertexPtr + 4]
			end

			local FixedSprites = 0
			local FacetId = 6
			while FacetId < Meta.FacetCount do
				local LastFacet = Pointers.F + FacetId*Props.sizes.F
				local BaseId = u2[LastFacet] - 3
				local IsPattern = BaseId >= 1 and BaseId + 8 < Meta.VertexCount
					and FacetMatches(FacetId - 5, BaseId + 1, BaseId + 5, BaseId + 8, BaseId + 4)
					and FacetMatches(FacetId - 4, BaseId + 2, BaseId + 6, BaseId + 7, BaseId + 3)
					and FacetMatches(FacetId - 3, BaseId + 1, BaseId + 5, BaseId + 6, BaseId + 2)
					and FacetMatches(FacetId - 2, BaseId + 3, BaseId + 7, BaseId + 8, BaseId + 4)
					and FacetMatches(FacetId - 1, BaseId + 1, BaseId + 5, BaseId + 7, BaseId + 3)
					and FacetMatches(FacetId, BaseId + 3, BaseId + 7, BaseId + 8, BaseId + 6)

				if IsPattern then
					local Coordinates = {}
					for VertexOffset = 1, 8 do
						Coordinates[VertexOffset] = {VertexXYZ(BaseId + VertexOffset)}
					end
					local BottomZ, TopZ = Coordinates[1][3], Coordinates[5][3]
					local IsBox = TopZ > BottomZ
						and BottomZ >= -0x8000 + 50 and TopZ <= 0x7fff - 50
					for VertexOffset = 1, 4 do
						IsBox = IsBox and Coordinates[VertexOffset][3] == BottomZ
							and Coordinates[VertexOffset + 4][3] == TopZ
							and Coordinates[VertexOffset][1] == Coordinates[VertexOffset + 4][1]
							and Coordinates[VertexOffset][2] == Coordinates[VertexOffset + 4][2]
					end
					IsBox = IsBox and Coordinates[1][1] == Coordinates[3][1]
						and Coordinates[2][1] == Coordinates[4][1]
						and Coordinates[1][2] == Coordinates[2][2]
						and Coordinates[3][2] == Coordinates[4][2]
						and Coordinates[1][1] ~= Coordinates[2][1]
						and Coordinates[1][2] ~= Coordinates[3][2]

					if IsBox then
						u2[LastFacet] = BaseId + 2
						u2[LastFacet + 2] = BaseId + 6
						u2[LastFacet + 4] = BaseId + 8
						u2[LastFacet + 6] = BaseId + 4
						for SpriteFacetId = FacetId - 5, FacetId do
							local SpriteFacet = Pointers.F + SpriteFacetId*Props.sizes.F
							i2[SpriteFacet + 0x58] = BottomZ - 50
							i2[SpriteFacet + 0x5a] = TopZ + 50
						end
						FixedSprites = FixedSprites + 1
						FacetId = FacetId + 6
					else
						FacetId = FacetId + 1
					end
				else
					FacetId = FacetId + 1
				end
			end
			Meta.FixedLegacySprites = FixedSprites
		end
	end)

	if not Expanded then
		mem.free(GeneralPtr)
		return Reject(ExpandError)
	end

	local OldSpacePtr = mem.u4[SpacePtr]
	SetRoomLayout(true)
	mem.u4[SpacePtr] = GeneralPtr
	mem.u4[SpaceSizePtr] = Meta.SpaceSize
	-- Publish every pointer in the same no-worker transaction before retiring
	-- the old block.  LoadMapDataBin is a public API and may be called directly,
	-- outside UpdatePointers.
	mem.u4[MapVertexesPtr] = Pointers.V
	mem.u4[MapFacetsPtr] = Pointers.F
	mem.u4[MapRoomsPtr] = Pointers.R
	mem.u4[MapFacetsCountPtr] = Meta.FacetCount
	if OldSpacePtr ~= 0 then
		mem.free(OldSpacePtr)
	end

	Pathfinder.LastBlockMapError = nil
	Pathfinder.LastBlockMapInfo = {
		Path = Path,
		Version = Meta.Version,
		HeaderGeneralSize = Meta.HeaderGeneralSize,
		HeaderExtraSize = Meta.HeaderExtraSize,
		GeneralSize = Meta.GeneralSize,
		ExtraSize = Meta.ExtraSize,
		SerializedExtraSize = Meta.SerializedExtraSize,
		RoomCount = Meta.RoomCount,
		FacetCount = Meta.FacetCount,
		VertexCount = Meta.VertexCount,
		DegenerateFacetCount = Meta.DegenerateFacetCount,
		FilteredDegenerateRoomReferences = Meta.FilteredRoomReferences,
		LegacyHeader = Meta.Version == LegacyBinVersion,
		FixedLegacyRoomIds = Meta.FixedLegacyRoomIds or 0,
		FixedLegacySprites = Meta.FixedLegacySprites or 0,
	}

	return Pointers.V, Pointers.F, Pointers.R

end

Pathfinder.TileAbsoluteId		= TileAbsoluteId
Pathfinder.ConvertOutdoorData	= ConvertOutdoorData
Pathfinder.ExportMapDataBin		= ExportMapDataBin
Pathfinder.LoadMapDataBin		= LoadMapDataBin
-- Pathfinder.ExportMapDataBin(Pathfinder.ConvertOutdoorData())
