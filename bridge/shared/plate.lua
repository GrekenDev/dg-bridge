--[[
    bridge/shared/plate.lua  (shared — runs on both client and server)

    Bridge.normalizePlate(plate) → string | nil
        Uppercased and trimmed at both ends. This is the form the vehicle
        tables store (player_vehicles / owned_vehicles), so use it for every
        database lookup. Inner spaces are kept — ESX plates such as "ABC 123"
        depend on them.

    Bridge.plateKey(plate) → string | nil
        Uppercased with every whitespace character removed. Use it only to
        compare two plates, e.g. an entity's plate text against a stored one,
        because GTA pads plate text to 8 characters.

    Bridge.platesMatch(a, b) → bool
]]

Bridge.normalizePlate = function(plate)
    if type(plate) ~= 'string' then return nil end
    plate = plate:upper():match('^%s*(.-)%s*$')
    return plate ~= '' and plate or nil
end

Bridge.plateKey = function(plate)
    if type(plate) ~= 'string' then return nil end
    plate = plate:upper():gsub('%s+', '')
    return plate ~= '' and plate or nil
end

Bridge.platesMatch = function(a, b)
    local ka, kb = Bridge.plateKey(a), Bridge.plateKey(b)
    return ka ~= nil and ka == kb
end
