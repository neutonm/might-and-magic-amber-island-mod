if offsets.MMVersion ~= 7 then
	return
end

-- Wine exports wine_get_version from ntdll on all host architectures.
local ntdll = mem.dll.ntdll
if not (ntdll and ntdll.wine_get_version) then
	return
end

-- MM7 adds 1.5 * 2^52 and reads the low 32 bits of a double to round a float.
-- Box64 can round the sum to single precision, losing the entire coordinate.
-- Use FISTP directly into the same local, preserving the x87 stack depth.
local function fixRounding(address, bias, slot)
	local original = string.char(0xD8, 0x05, bias % 256, math.floor(bias / 256), 0x4D, 0,
		0xDD, 0x5D, slot, 0x8B, 0x45, slot)
	if mem.string(address, #original, true) == original then
		mem.bytecodepatch(address, string.char(0xDB, 0x5D, slot), 9)
	end
end

-- The patched D3D renderer rounds to 16.16 fixed point in a separate stub.
-- Keep its subpixel processing and final rounding. Replace only the biased
-- addition and double store with multiplication by 2^16 and an integer store.
local scale
local function fixCoordinate(address, slot)
	if mem.u2[address] ~= 0x05D8 or mem.u1[address + 6] ~= 0xE9 then
		return fixRounding(address, 0x8578, slot)
	end

	local stub = address + 11 + mem.i4[address + 7]
	local store = string.char(0xDD, 0x5D, slot, 0x8B, 0x45, slot, 0x68)
	if mem.r4[mem.u4[address + 2]] ~= 1.5 * 2^36
		or mem.string(stub, #store, true) ~= store
		or mem.u4[stub + 7] ~= address + 12 or mem.u1[stub + 11] ~= 0xE9 then
		return
	end

	if not scale then
		scale = mem.StaticAlloc(4)
		mem.r4[scale] = 65536
	end
	mem.asmpatch(address, "fmul dword [" .. scale .. "]", 6)
	mem.bytecodepatch(stub, string.char(0xDB, 0x5D, slot), 3)
end

-- Startup patches can rewrite part of these instructions after Structs loads.
-- Check the final bytes before the first map is rendered.
function events.BeforeLoadMap()
	-- D3D screen X and Y (Y is then subtracted from the viewport height).
	fixCoordinate(0x436ABC, 0xF8)
	fixCoordinate(0x436AEB, 0xF0)

	-- Indoor sprite scale uses the same conversion.
	fixRounding(0x43FCD7, 0x8610, 0xC8)
	fixRounding(0x43FD28, 0x8610, 0xC8)
	fixRounding(0x4400AB, 0x8610, 0xB8)
	fixRounding(0x440531, 0x8610, 0xB0)
end
