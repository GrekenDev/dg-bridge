--[[
    bridge/server/vehiclekeys.lua

    Unified API:
        Bridge.giveVehicleKeys(source, plate)       -- give player keys server-side
        Bridge.removeVehicleKeys(source, plate)     -- remove player's keys server-side
        Bridge.hasVehicleKeys(source, plate)        -- returns bool (where supported, else nil)

    `plate` should be a plate string (trimmed/uppercased automatically).

    The qbx_vehiclekeys backend also accepts key requests from clients (the
    client bridge cannot call qbx_vehiclekeys directly). Those are validated:
    the player must be within range, nobody else may be driving, and a vehicle
    spawned with Bridge.spawnVehicle(…, { owner = src }) only accepts its owner.
    Set Config.AllowClientKeyRequests = false to turn the path off entirely.

    Supported Config.VehicleKeys values:
        'qb-vehiclekeys'      → TriggerClientEvent to qb-vehiclekeys
        'qbx_vehiclekeys'     → TriggerClientEvent to qbx_vehiclekeys
        'Renewed-vehiclekeys' → Renewed-vehiclekeys server exports
        'mrnewbs_vehiclekeys' → mrnewbs_vehiclekeys server exports
        'wasabi_carlock'      → wasabi_carlock server exports
        't1ger_keys'          → TriggerClientEvent to t1ger_keys
        'mono_keys'           → mono_keys server exports
        'codem-vehiclekeys'   → codem-vehiclekeys server exports
        'dg-vehiclekeys'      → dg-vehiclekeys server exports
        'standalone'          → TriggerClientEvent to local client store
]]

local function normPlate(plate)
    if not plate then return nil end
    return plate:upper():gsub('%s+', '')
end

-- entity → source. Filled by Bridge.spawnVehicle(…, { owner = src }) so a
-- vehicle spawned for one player can never be claimed by another client.
BridgeVehicleKeyHolders = BridgeVehicleKeyHolders or {}

AddEventHandler('entityRemoved', function(entity)
    BridgeVehicleKeyHolders[entity] = nil
end)

local KEY_REQUEST_RANGE = 10.0
local KEY_REQUEST_COOLDOWN = 500
local lastKeyRequest = {}

AddEventHandler('playerDropped', function()
    lastKeyRequest[source] = nil
end)

-- Clients may only ask for keys to a vehicle they are standing next to, that
-- nobody else is driving and that was not spawned for another player.
-- Scripts that give keys server-side never go through this check.
local function canRequestKeys(src, vehicle)
    if Config.AllowClientKeyRequests == false then return false end
    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) or GetEntityType(vehicle) ~= 2 then return false end

    local now = GetGameTimer()
    if (lastKeyRequest[src] or 0) + KEY_REQUEST_COOLDOWN > now then return false end
    lastKeyRequest[src] = now

    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    if #(GetEntityCoords(ped) - GetEntityCoords(vehicle)) > KEY_REQUEST_RANGE then return false end

    local holder = BridgeVehicleKeyHolders[vehicle]
    if holder and holder ~= src then return false end

    local driver = GetPedInVehicleSeat(vehicle, -1)
    if driver ~= 0 and driver ~= ped then return false end

    return true
end

local _give, _remove, _has

-- ─── qb-vehiclekeys ───────────────────────────────────────────────────────────
if Config.VehicleKeys == 'qb-vehiclekeys' then

    _give = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        TriggerClientEvent('qb-vehiclekeys:client:AddKeys', source, plate)
    end

    _remove = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        TriggerClientEvent('qb-vehiclekeys:client:RemoveKeys', source, plate)
    end

    _has = function() return nil end

-- ─── qbx_vehiclekeys ──────────────────────────────────────────────────────────
-- qbx_vehiclekeys is entirely entity-based (no plate API).
-- Internal events let the client trigger give/remove through server exports.
elseif Config.VehicleKeys == 'qbx_vehiclekeys' then

    local function findVehicleByPlate(plate)
        ---@diagnostic disable-next-line: param-type-mismatch
        for _, veh in ipairs(GetAllVehicles()) do
            if GetVehicleNumberPlateText(veh):upper():gsub('%s+', '') == plate then
                return veh
            end
        end
        return nil
    end

    -- Client-initiated give/remove (triggered via TriggerServerEvent from client bridge)
    RegisterNetEvent('dg-bridge:qbx_keys:give', function(netId)
        local src = source
        local vehicle = type(netId) == 'number' and NetworkGetEntityFromNetworkId(netId) or 0
        if not canRequestKeys(src, vehicle) then return end

        exports.qbx_vehiclekeys:GiveKeys(src, vehicle, true)
    end)

    -- Removing only ever affects the caller's own keys.
    RegisterNetEvent('dg-bridge:qbx_keys:remove', function(netId)
        local src = source
        local vehicle = type(netId) == 'number' and NetworkGetEntityFromNetworkId(netId) or 0
        if vehicle == 0 or not DoesEntityExist(vehicle) then return end

        exports.qbx_vehiclekeys:RemoveKeys(src, vehicle, true)
    end)

    _give = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        local vehicle = findVehicleByPlate(plate)
        if not vehicle then return end
        exports.qbx_vehiclekeys:GiveKeys(source, vehicle, true)
    end

    _remove = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        local vehicle = findVehicleByPlate(plate)
        if not vehicle then return end
        exports.qbx_vehiclekeys:RemoveKeys(source, vehicle, true)
    end

    _has = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return false end
        local vehicle = findVehicleByPlate(plate)
        if not vehicle then return false end
        return exports.qbx_vehiclekeys:HasKeys(source, vehicle) == true
    end

-- ─── Renewed-vehiclekeys ──────────────────────────────────────────────────────
elseif Config.VehicleKeys == 'Renewed-vehiclekeys' then

    _give = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        exports['Renewed-vehiclekeys']:addKey(source, plate)
    end

    _remove = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        exports['Renewed-vehiclekeys']:removeKey(source, plate)
    end

    _has = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return false end
        return exports['Renewed-vehiclekeys']:hasKey(source, plate) == true
    end

-- ─── mrnewbs_vehiclekeys ──────────────────────────────────────────────────────
elseif Config.VehicleKeys == 'mrnewbs_vehiclekeys' then

    _give = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        exports.mrnewbs_vehiclekeys:GiveKeysByPlate(source, plate)
    end

    _remove = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        exports.mrnewbs_vehiclekeys:RemoveKeysByPlate(source, plate)
    end

    _has = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return false end
        return exports.mrnewbs_vehiclekeys:HasKeysByPlate(source, plate) == true
    end

-- ─── wasabi_carlock ───────────────────────────────────────────────────────────
elseif Config.VehicleKeys == 'wasabi_carlock' then

    _give = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        exports.wasabi_carlock:GiveKeys(source, plate)
    end

    _remove = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        exports.wasabi_carlock:RemoveKeys(source, plate)
    end

    _has = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return false end
        return exports.wasabi_carlock:HasKeys(source, plate) == true
    end

-- ─── t1ger_keys ───────────────────────────────────────────────────────────────
elseif Config.VehicleKeys == 't1ger_keys' then

    _give = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        TriggerClientEvent('t1ger_keys:client:AddKey', source, plate)
    end

    _remove = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        TriggerClientEvent('t1ger_keys:client:RemoveKey', source, plate)
    end

    _has = function() return nil end

-- ─── mono_keys ────────────────────────────────────────────────────────────────
elseif Config.VehicleKeys == 'mono_keys' then

    _give = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        exports.mono_keys:GiveKeys(source, plate)
    end

    _remove = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        exports.mono_keys:RemoveKeys(source, plate)
    end

    _has = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return false end
        return exports.mono_keys:HasKeys(source, plate) == true
    end

-- ─── codem-vehiclekeys ────────────────────────────────────────────────────────
elseif Config.VehicleKeys == 'codem-vehiclekeys' then

    _give = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        exports['codem-vehiclekeys']:GiveKey(source, plate)
    end

    _remove = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        exports['codem-vehiclekeys']:RemoveKey(source, plate)
    end

    _has = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return false end
        return exports['codem-vehiclekeys']:HasKey(source, plate) == true
    end

-- ─── dg-vehiclekeys ───────────────────────────────────────────────────────────
elseif Config.VehicleKeys == 'dg-vehiclekeys' then

    local keys = exports['dg-vehiclekeys']

    _give = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        keys:GiveKeys(source, plate)
    end

    _remove = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        keys:RemoveKeys(source, plate)
    end

    _has = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return false end
        return keys:HasKeys(source, plate) == true
    end

-- ─── standalone ───────────────────────────────────────────────────────────────
else

    _give = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        TriggerClientEvent('dg-bridge:vehiclekeys:give', source, plate)
    end

    _remove = function(source, plate)
        plate = normPlate(plate)
        if not plate or not source then return end
        TriggerClientEvent('dg-bridge:vehiclekeys:remove', source, plate)
    end

    -- Key state lives client-side; not queryable from server in standalone mode
    _has = function() return nil end

end

Bridge.giveVehicleKeys   = _give
Bridge.removeVehicleKeys = _remove
Bridge.hasVehicleKeys    = _has
