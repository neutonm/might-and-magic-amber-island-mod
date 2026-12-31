-- Shared MMExtension module. Launcher catalogues are UTF-8, MM7 fonts are not.
local Mod = {}

local function loadTable(id, kind)
    assert(type(id) == "string" and id:match("^[%w_-]+$"), "Invalid mod ID")
    local ok, data = pcall(dofile, AppPath.."Scripts/ModSettings/"..id.."_"..kind..".lua")
    return ok and type(data) == "table" and data or {}
end

function Mod.Settings(id)
    return loadTable(id, "settings")
end

local function encode(value, codepage)
    if value == "" then return "" end
    -- Older MMExtension versions treat numeric string.convert targets as CP_ACP.
    local wide   = string.convert(value, "utf8", "utf16")
    local buf    = mem.malloc(#value)
    local n      = mem.dll.kernel32.WideCharToMultiByte(codepage, 0, wide, #wide / 2, buf, #value, nil, nil)
    local result = n > 0 and mem.string(buf, n, true) or nil
    mem.free(buf)
    return result
end

function Mod.Localize(id, defaults)
    local catalogue = loadTable(id, "text")
    local text      = {}
    for key, value in pairs(defaults or {}) do text[key] = value end
    local cp = catalogue.codepage
    if type(catalogue.game) == "table" and (cp == 1250 or cp == 1251 or cp == 1252) then
        for key, value in pairs(catalogue.game) do
            if type(value) == "string" then
                text[key] = encode(value, cp) or text[key]
            end
        end
    end
    -- Keep optional mods out of MMExtension's GenerateLocalization exports.
    return text
end

-- Keys are Windows virtual-key codes. Zero deliberately disables a binding.
local function validKey(key)
    return type(key) == "number" and key % 1 == 0 and key >= 0 and key <= 255
end

local function keyHint(hint, key)
    if not hint or key == 0 then return hint end
    local label
    for name, code in pairs(const.Keys) do
        if code == key and (not label or #name < #label or (#name == #label and name < label)) then
            label = name
        end
    end
    return ("%s (%s)"):format(hint, label or key)
end

-- Register once from a General script. Return the resolved actions for use by
-- buttons as well. The callback decides when the mod can consume an input.
function Mod.BindKeys(settings, actions, activate)
    local bound = {}
    local byKey = {}
    for i, definition in ipairs(actions) do
        local id = definition.id
        assert(type(id) == "string" and validKey(definition.default), "Invalid binding: "..tostring(id))
        local key    = settings[id]
        local action = {}
        for k, v in pairs(definition) do action[k] = v end
        if not validKey(key) then key = definition.default end
        action.key  = key
        action.hint = keyHint(definition.hint, key)
        bound[i]    = action
        if key ~= 0 then
            byKey[key] = byKey[key] or {}
            table.insert(byKey[key], action)
        end
    end

    local function dispatch(t, key)
        local matches = byKey[key]
        if not matches or t.Handled or t.WasPressed then return end
        for _, action in ipairs(matches) do
            if activate(action, t) then
                t.Handled = true
                return
            end
        end
    end

    if not next(byKey) then return bound end
    events.Add("KeyDown", function(t)
        dispatch(t, t.Key)
    end)
    -- MMExtension delivers mouse presses as window messages instead of KeyDown.
    local keys = const.Keys
    if not (byKey[keys.LBUTTON] or byKey[keys.RBUTTON] or byKey[keys.MBUTTON]) then return bound end
    local mouse = {[0x201] = keys.LBUTTON, [0x204] = keys.RBUTTON, [0x207] = keys.MBUTTON}
    events.Add("WindowMessage", function(t)
        local key = mouse[t.Msg]
        if key then dispatch(t, key) end
    end)
    return bound
end

return Mod
