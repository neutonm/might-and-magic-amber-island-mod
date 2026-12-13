--[[
Description:    Custom events for sprites
Author:         Henrik Chukhran, 2022 - 2026
]]

local SpriteEvents      = 20000
local TrashHeapId       = Game.LoadDecSprite("dec10")
local TrashHeapSprites  = {
    dec01 = true,
    dec10 = true,
    dec11 = true
}
local ChallengePedestal  = {
    dec60 = true,
    dec61 = true,
    dec62 = true,
    dec63 = true,
}

local FruitPlate        = "dec08"

local function NullEvent(EvtId)
    -- No bonuses or disease checks in Amber Island
    -- No challenge contest feature
end

local function InitSprite(i, a, funcEvent, hintStr)
    a.Event                     = SpriteEvents + i
    evt.map[SpriteEvents + i]   = funcEvent and funcEvent   or NullEvent
    evt.hint[SpriteEvents + i]  = hintStr   and hintStr     or ModTxt.CNull
end

------------------------------------------------------------------------------
-- EVENTS
------------------------------------------------------------------------------

function events.LoadMap()
    -- The engine uses GameName for passive hints. Outdoor maps reload this table.
    for _, dec in Game.DecListBin do
        local name = dec.GameName
        if name:match("^%l") then
            dec.GameName = name:gsub("^%l", string.upper)
        end
    end

    local trashHeapHint = Game.DecListBin[TrashHeapId].GameName
    for i, a in Map.Sprites do

        if not a.IsUniqueEvent then
            if TrashHeapSprites[a.DecName] then
                InitSprite(i, a, NullEvent, trashHeapHint)
            elseif ChallengePedestal[a.DecName] then
                InitSprite(i, a)
            elseif a.DecName == FruitPlate then
                if IsWarrior() then
                    InitSprite(i, a)
                end
            end
        end
    end
end
