local function ParseRows(s)
    local rows, row, field, quoted = {}, {}, {}, false
    local i, n = 1, #s
    while i <= n do
        local ch = s:sub(i, i)
        if quoted then
            if ch == '"' then
                if s:sub(i + 1, i + 1) == '"' then
                    field[#field + 1] = ch
                    i = i + 1
                else
                    quoted = false
                end
            else
                field[#field + 1] = ch
            end
        elseif ch == '"' and #field == 0 then
            quoted = true
        elseif ch == "\t" then
            row[#row + 1], field = table.concat(field), {}
        elseif ch == "\r" or ch == "\n" then
            row[#row + 1], field = table.concat(field), {}
            if ch == "\r" and s:sub(i + 1, i + 1) == "\n" then
                i = i + 1
            end
            if row[1] ~= nil and not (#row == 1 and row[1] == "") then
                rows[#rows + 1] = row
            end
            row = {}
        else
            field[#field + 1] = ch
        end
        i = i + 1
    end
    row[#row + 1] = table.concat(field)
    if row[1] ~= nil and not (#row == 1 and row[1] == "") then
        rows[#rows + 1] = row
    end
    return rows
end

local function ReadInt(s, first, last)
    local value = 0
    for i = last, first, -1 do
        value = value * 256 + s:byte(i)
    end
    return value
end

local function ReadEntryText(entry)
    if #entry < 48 then
        return
    end

    -- Events.lod uses the MMVI icon entry header even for .txt resources.
    local size = ReadInt(entry, 21, 24)
    local unpackedSize = ReadInt(entry, 41, 44)
    if size > #entry - 48 or unpackedSize > 16 * 1024 * 1024 then
        return
    end

    local data = entry:sub(49, 48 + size)
    if unpackedSize == 0 then
        return data
    end

    local buffer = mem.malloc(unpackedSize + 4)
    if buffer == 0 then
        return
    end
    mem.u4[buffer] = unpackedSize
    local status = Game.Uncompress(buffer + 4, buffer, data, size)
    local text = status == 0 and mem.string(buffer + 4, mem.u4[buffer], true)
    mem.free(buffer)
    return text or nil
end

local function ReadLodEntries(filename, names)
    local result = {}
    local data = io.load(filename, false, true)
    if not data or #data < 288 or data:sub(1, 8) ~= "LOD\0MMVI" then
        return result
    end

    local base = ReadInt(data, 273, 276)
    local count = ReadInt(data, 285, 286)
    if base < 288 or base + count * 32 > #data then
        return result
    end

    for offset = base + 1, base + count * 32, 32 do
        local name = data:sub(offset, offset + 15):match("^[^%z]*"):lower()
        if names[name] then
            local start = ReadInt(data, offset + 16, offset + 19)
            local size = ReadInt(data, offset + 20, offset + 23)
            if start >= count * 32 and base + start + size <= #data then
                result[name] = ReadEntryText(data:sub(base + start + 1, base + start + size))
            end
        end
    end
    return result
end

local function ReadDecorationNames(data)
    local names = {}
    local size = structs.DecListItem["?size"]
    if not data or #data < 4 or #data ~= 4 + ReadInt(data, 1, 4) * size then
        return names
    end

    -- Each MM7 record starts with two fixed 32-byte strings: Name and GameName.
    for offset = 5, #data, size do
        local name = data:sub(offset, offset + 31):match("^[^%z]+")
        local label = data:sub(offset + 32, offset + 63):match("^[^%z]+")
        if name and label and #label < 32 then
            names[name:lower()] = label
        end
    end
    return names
end

return {ParseRows = ParseRows, ReadLodEntries = ReadLodEntries, ReadDecorationNames = ReadDecorationNames}
