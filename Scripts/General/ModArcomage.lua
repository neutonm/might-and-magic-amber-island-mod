--[[
Description:    Arcomage enhancements
Author:         Henrik Chukhran, 2022 - 2026
]]

-- Enables MMExtension's Arcomage data table/support module.
local Arcomage = require("Arcomage")

Arcomage.Enable()

-- Arcomage looks up sprites.pcx by binary search. Some translations append
-- it and several other entries out of order. Sort only the in-memory index,
-- keeping each filename with its original data offset and size.
local function SortLocalizedIcons(files)
    local entries = {}
    local sorted = true
    for i, file in files do
        local name = file.Name:lower()
        if i > 0 and entries[i].name > name then
            sorted = false
        end
        entries[i + 1] = {name = name, index = i}
    end
    if sorted then
        return
    end

    table.sort(entries, function(a, b)
        if a.name == b.name then
            return a.index < b.index
        end
        return a.name < b.name
    end)
    local size = files[0]["?size"]
    local records = {}
    for i, entry in ipairs(entries) do
        records[i] = mem.string(files[entry.index]["?ptr"], size, true)
    end
    mem.copy(files[0]["?ptr"], table.concat(records), size * #records)
end

function events.GameInitialized1()
    -- MM7Patch lists pairs of standard and custom LOD pointers.
    local getList = mem.dll.mm7patch.GetCustomLodsList
    local list = getList and getList()
    if not list or list == 0 then
        return
    end
    for i = 0, mem.u4[list - 4] - 1 do
        local pair = list + i * 8
        if mem.u4[pair] == Game.IconsLod["?ptr"] then
            local lod = structs.Lod:new(mem.u4[pair + 4])
            if path.name(lod.FileName):lower() == "loc.icons.lod" then
                SortLocalizedIcons(lod.Files)
            end
        end
    end
end
