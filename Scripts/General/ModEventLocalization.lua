local EventText = require("ModEventText")

local Tables = {
    ["items.txt"]    = { Array = "ItemsTxt",    Columns = {Name = 3, NotIdentifiedName = 11, Notes = 17} },
    ["monsters.txt"] = { Array = "MonstersTxt", Columns = {Name = 2} },
    ["mapstats.txt"] = { Array = "MapStats",    Columns = {Name = 2} },
    ["history.txt"]  = { Array = "HistoryTxt",  Columns = {Text = 2, Title = 4} },
    ["2devents.txt"] = { Array = "Houses",      Columns = {Name = 6, OwnerName = 7, OwnerTitle = 8, EnterText = 24} },
    ["npcdata.txt"]  = { Array = "NPCDataTxt",  Columns = {Name = 2} },
    ["npcnews.txt"]  = { Array = "NPCNews",     Columns = {Text = 2}, Strings = true },
    ["placemon.txt"] = { Array = "PlaceMonTxt", Columns = {Text = 2}, Strings = true },
    ["scroll.txt"]   = { Array = "ScrollTxt",   Columns = {Text = 2}, Strings = true },
    ["trans.txt"]    = { Array = "TransTxt",    Columns = {Text = 2}, Strings = true },
}

-- Fields added or changed relative to English Events.lod. Pairs are inclusive ID ranges.
local AmberFields = {
    ItemsTxt = {
        Name              = {{664, 668}, 670, {772, 778}, {781, 799}},
        NotIdentifiedName = {{666, 670}, 777, {781, 799}},
        Notes             = {{664, 668}, 670, {775, 799}},
    },
    MonstersTxt = {
        Name = {{67, 69}, {250, 252}, {265, 273}, {277, 303}},
    },
    MapStats    = {Name = {{77, 90}}},
    HistoryTxt  = {Text = {{29, 34}}, Title = {{30, 34}}},
    Houses = {
        Name = {3, 14, 17, 28, 41, 53, 91, {101, 102}, 117, 120, 140, 142, 144, 146,
            148, 150, 152, 154, 156, 158, 160, 162, 164, 166, {191, 199}, {240, 258}, {524, 585}, {602, 607}},
        OwnerName = {3, 14, 17, 28, 41, 53, 91, {101, 102}, 117, 120, 140, 142, 144, 146,
            148, 150, 152, 154, 156, 158, 160, 162, 164, 166, {240, 247}, {249, 258}, {602, 603}},
        OwnerTitle = {{240, 247}, {249, 258}, {602, 603}},
        EnterText  = {{240, 247}, {249, 258}, {602, 603}},
    },
    NPCDataTxt  = {Name = {{447, 551}}},
    NPCNews     = {Text = {{37, 38}, {40, 45}}},
    PlaceMonTxt = {Text = {{14, 15}}},
    ScrollTxt   = {Text = {{772, 778}}},
    TransTxt    = {Text = {{12, 152}, 154, 156, 158, 160, 162, 164, {166, 169}, {191, 199}, {234, 455}}},
}

for _, fields in pairs(AmberFields) do
    for field, ranges in pairs(fields) do
        local ids = {}
        for _, range in ipairs(ranges) do
            if type(range) == "table" then
                for id = range[1], range[2] do
                    ids[id] = true
                end
            else
                ids[range] = true
            end
        end
        fields[field] = ids
    end
end

local OfficialText = {}
local DecorationNames = {}
local NPCNames = {}

local function HasText(text)
    return type(text) == "string" and text:find("%S") and text ~= "0" and text ~= "Placeholder Text"
end

local function ApplyText(filename)
    local spec = Tables[filename]
    local name = spec.Array
    local array = Game[name]
    local official = OfficialText[filename] or {}

    for id = array.low, array.high do
        local row = spec.Strings and array or array[id]
        local defaults = {}
        local columns = official[id]
        for field, column in pairs(spec.Columns) do
            local key = spec.Strings and id or field
            local current = row[key]
            if AmberFields[name][field][id] then
                if HasText(current) then
                    defaults[field] = current
                end
            elseif columns and HasText(columns[column]) and HasText(current) then
                row[key] = columns[column]
            end
            if name == "NPCDataTxt" and row[key] ~= current then
                NPCNames[id] = {Source = current, Text = row[key]}
            end
        end

        if next(defaults) then
            local translated = LocalizeAll.AmberTables[name][id](defaults)
            for field, source in pairs(defaults) do
                local text = translated[field]
                if type(text) == "string" and text ~= source then
                    row[spec.Strings and id or field] = text
                    if name == "NPCDataTxt" then
                        NPCNames[id] = {Source = source, Text = text}
                    end
                end
            end
        end
    end
end

local function ApplyDecorationNames()
    if next(DecorationNames) then
        for _, dec in Game.DecListBin do
            local label = DecorationNames[dec.Name:lower()]
            if label then
                dec.GameName = label
            end
        end
    end
end

function events.GameInitialized2()
    local names = table.copy(Tables, {["ddeclist.bin"] = true})
    local entries = EventText.ReadLodEntries(AppPath .. "Data/loc.Events.lod", names)
    DecorationNames = EventText.ReadDecorationNames(entries["ddeclist.bin"])
    for filename in pairs(Tables) do
        local data = entries[filename]
        if data then
            local byID = {}
            for _, row in ipairs(EventText.ParseRows((data:gsub("%z+$", "")))) do
                local id = tonumber(row[1])
                if id then
                    byID[id] = row
                end
            end
            OfficialText[filename] = byID
        end
        ApplyText(filename)
    end
    ApplyDecorationNames()
end

function events.TxtFilesReloaded()
    ApplyText("history.txt")
end

events.DataTablesLoaded = ApplyDecorationNames

-- Outdoor maps reload DecListBin. Restore labels before ModSpriteEvents builds hints.
events.BeforeLoadMapScripts = ApplyDecorationNames

function events.AmberDifficultyTablesLoaded()
    ApplyText("monsters.txt")
    ApplyText("mapstats.txt")
    for id, name in pairs(NPCNames) do
        if id >= Game.NPC.low and id <= Game.NPC.high and Game.NPC[id].Name == name.Source then
            Game.NPC[id].Name = name.Text
        end
    end
end
