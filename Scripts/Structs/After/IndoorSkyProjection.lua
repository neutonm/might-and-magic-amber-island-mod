if offsets.MMVersion ~= 7 then return end

-- D3D interpolates U/W, V/W and 1/W linearly across each triangle.
-- A triangle spanning a bend in the projection interpolates differently
-- as its corners move. Split only at those bends, in screen space.
-- Preserve reciprocal face depth at the new edges for the depth buffer.
local function split(src, n, cut, upper, lower)
    local a, b = 0, 0
    local p = src[n-1]
    for j = 0, n-1 do
        local q = src[j]
        if (p.d < cut and q.d > cut) or (p.d > cut and q.d < cut) then
            local f = (cut - p.d)/(q.d - p.d)
            local v = upper[a]
            v.x, v.y = p.x + (q.x-p.x)*f, p.y + (q.y-p.y)*f
            v.iz, v.d = p.iz + (q.iz-p.iz)*f, cut
            lower[b] = v
            a, b = a+1, b+1
        end
        if q.d <= cut then upper[a], a = q, a+1 end
        if q.d >= cut then lower[b], b = q, b+1 end
        p = q
    end
    return a, b
end

local function stabilize()
    if not ffi then return end
    local site = 0x479EDD
    -- Verify the indoor projection frame, vertex buffer and sky draw.
    if mem.u1[0x479CA4] ~= 0xBE or mem.u4[0x479CA5] ~= 0x507BCC
        or mem.string(site-18, 6, true) ~= string.char(0x8D,0x85,0xA0,0xFE,0xFF,0xFF)
        or mem.u1[site] ~= 0xE8 or site+5+mem.i4[site+1] ~= 0x4A2E65 then return end

    local poly = ffi.typeof("struct {double x, y, iz, d;}[64]")
    local first, upper, lower = poly(), poly(), poly()
    local verts = ffi.cast("float *", 0x507BB0)
    local i4, r4 = mem.i4, mem.r4
    -- Signed 16.16 divisor at each join, then intercept and slope of
    -- its corrected magnitude. Ease through the horizon to retain the
    -- original apparent cloud scale without a hard stripe at eye level.
    local bands = {
        {-40960, 0, -1}, {-10240, 6656, -0.8375}, {0, 9600, -0.55},
        {16384, 9600, -0.2734375}, {57344, 6144, -0.0625}, {math.huge, 2560, 0},
    }

    mem.hookcall(site, 1, 3, function(d, draw, renderer, count, sky, texture)
        -- Leave the previous black-gap fix active even when opted out.
        -- The native draw buffer holds 50 vertices. A clipped band can
        -- take two endpoints per input edge, even on a concave face.
        local bp = d.ebp
        if Game.StableIndoorSky == false or sky ~= bp-0x160 or count < 3 or count > 24 then
            return draw(renderer, count, sky, texture)
        end

        -- Read the same camera, rotated texture axes, scroll offsets and
        -- bitmap dimensions that MM7 just used. Keep subpixel precision.
        local axes = i4[bp-0x128]
        if axes ~= 0x801848 then return draw(renderer, count, sky, texture) end
        local cx, cy = i4[0x51B5D4], i4[bp-0x30]
        local scale = i4[bp-0x28]/65536
        local base, slope = i4[bp-0x148], i4[bp-0x140]
        local us, vs = r4[bp-0x44]/65535, r4[bp-0x3C]/65535
        local du, dv = i4[bp-0x48], i4[bp-0x54]
        local u0, ux, uy = i4[axes+12], i4[axes+16], i4[axes+20]
        local v0, vx, vy = i4[axes+24], i4[axes+28], i4[axes+32]
        local src, rest = first, lower
        local lo, hi = math.huge, -math.huge
        for j = 0, count-1 do
            local p, k = src[j], j*12
            if verts[k+3] <= 0 then return draw(renderer, count, sky, texture) end
            p.x, p.y, p.iz = verts[k+6], verts[k+7], 1/verts[k+3]
            p.d = base + slope*(cy-p.y)*scale
            lo, hi = math.min(lo, p.d), math.max(hi, p.d)
        end

        local result = 0
        for _, band in ipairs(bands) do
            local cut = band[1]
            if lo < cut or hi == cut then
                local part, n = src, count
                if hi > cut then
                    part = upper
                    n, count = split(src, count, cut, upper, rest)
                    src, rest, lo = rest, src, cut
                end
                for j = 0, n-1 do
                    local p, k = part[j], j*12
                    local w = band[2] + band[3]*p.d
                    local x, y = (cx-p.x)*scale, (cy-p.y)*scale
                    -- MM7's 512-unit sky plane and four-bit UV shift.
                    local uv = 512*65536/16/w
                    verts[k+3], verts[k+6], verts[k+7] = 1/p.iz, p.x, p.y
                    verts[k+8] = w/(512*65536)
                    verts[k+9] = ((u0 + ux*x + uy*y)*uv + du)*us
                    verts[k+10] = ((v0 + vx*x + vy*y)*uv + dv)*vs
                end
                result = draw(renderer, n, sky, texture)
                if hi <= cut then break end
            end
        end
        return result
    end)
end

-- Indoor D3D sky walls and ceilings use a horizontal texture plane.
-- Near the horizon its signed 16.16 divisor crosses zero. A positive
-- divisor produces a negative reciprocal W and can black out the face.
-- Floor skies, ordinary geometry and outdoor skies use other paths.
function events.GameInitialized2()
    if not Game.IsD3D then return end

    -- Check the divisor slot, following store and MM7's divide guard.
    local site = 0x479D68
    local original = string.char(0x83, 0x7D, 0xD4, 0, 0x89, 0x4D, 0xF4,
                                 0x74, 0x2A, 0xC1, 0xFB, 0x0E)
    if mem.string(site, #original, true) ~= original then return end

    -- Keep MM7's projection above the horizon band. Continue at 1/4
    -- slope from -12288, then 1/16 from +16384 to avoid flattening the
    -- texture when looking down. Both joins are continuous. Stay clear
    -- of the original divide guard (absolute divisor below 2048).
    mem.asmhook(site, [[
        cmp dword [ebp-0x2c], -12288
        jle @done
        push eax
        mov eax, [ebp-0x2c]
        cmp eax, 16384
        jg @lower
        sar eax, 2
        sub eax, 9216
        jmp @store
    @lower:
        sar eax, 4
        sub eax, 6144
        cmp eax, -2560
        jle @store
        mov eax, -2560
    @store:
        mov [ebp-0x2c], eax
        pop eax
    @done:
    ]], 7)
    stabilize()
end
