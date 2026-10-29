--[[
    bridge/client/vehicles.lua

    Bridge.getVehicleProps(vehicle)               → props | nil
    Bridge.setVehicleProps(vehicle, props, fix?)  → bool
    Bridge.getVehicleDamage(vehicle)              → damage
    Bridge.applyVehicleDamage(vehicle, damage)    → void
    Bridge.getModelType(model)                    → CreateVehicleServerSetter type

    Props come from the framework's own implementation so they match what
    the vehicle table already stores (Config.VehicleProperties):
        qbox / standalone → ox_lib  (exports.ox_lib:getVehicleProperties)
        qbcore            → QBCore.Functions.Get/SetVehicleProperties
        esx               → ESX.Game.Get/SetVehicleProperties

    Every backend is topped up with the same damage keys (ox_lib naming), so
    a car parked dented comes back dented on any framework:
        engineHealth, bodyHealth, tankHealth, dirtLevel, fuelLevel,
        windows = { index… }, doors = { index… }, tyres = { ['index'] = 1 burst | 2 rim }

    Server-spawned vehicles (Bridge.spawnVehicle with opts.props) receive their
    props through the 'dg-bridge:props' statebag. The entity owner applies them
    and clears the bag, mirroring ox_lib's setVehicleProperties statebag.
]]

local TYRES = { 0, 1, 2, 3, 4, 5, 45, 47 }

local WINDOW_BONES = {
    [0] = 'window_lf', 'window_rf', 'window_lr', 'window_rr',
    'window_lm', 'window_rm', 'windscreen', 'windscreen_r',
}

-- ─── backend ──────────────────────────────────────────────────────────────────

local mode = Config.VehicleProperties or 'auto'

if mode == 'auto' then
    mode = (Config.Framework == 'qbcore' or Config.Framework == 'esx') and 'framework' or 'ox_lib'
end

local getter, setter, usesOx
local warned = false

local function resolveBackend()
    if getter then return getter, setter end

    if mode == 'framework' then
        if Config.Framework == 'qbcore' and GetResourceState('qb-core') == 'started' then
            local QBCore = exports['qb-core']:GetCoreObject()
            getter, setter = QBCore.Functions.GetVehicleProperties, QBCore.Functions.SetVehicleProperties
        elseif Config.Framework == 'esx' and GetResourceState('es_extended') == 'started' then
            local ESX = exports['es_extended']:getSharedObject()
            getter, setter = ESX.Game.GetVehicleProperties, ESX.Game.SetVehicleProperties
        end
    end

    if not getter and GetResourceState('ox_lib') == 'started' then
        getter = function(vehicle) return exports.ox_lib:getVehicleProperties(vehicle) end
        setter = function(vehicle, props, fix) return exports.ox_lib:setVehicleProperties(vehicle, props, fix) end
        usesOx = true
    end

    if not getter and not warned then
        warned = true
        print('^3[dg-bridge] No vehicle properties backend found (Config.VehicleProperties = "'
            .. tostring(Config.VehicleProperties) .. '") — only model, plate and damage are kept.^0')
    end

    return getter, setter
end

-- ─── damage ───────────────────────────────────────────────────────────────────

local function getVehicleDamage(vehicle)
    if not vehicle or not DoesEntityExist(vehicle) then return nil end

    local windows, doors, tyres = {}, {}, {}

    for i = 0, 7 do
        if GetEntityBoneIndexByName(vehicle, WINDOW_BONES[i]) ~= -1 and not IsVehicleWindowIntact(vehicle, i) then
            windows[#windows + 1] = i
        end
    end

    for i = 0, 5 do
        if DoesVehicleHaveDoor(vehicle, i) and IsVehicleDoorDamaged(vehicle, i) then
            doors[#doors + 1] = i
        end
    end

    -- String keys keep the table a JSON object; a sparse numeric table
    -- would not survive json.encode.
    for _, i in ipairs(TYRES) do
        if IsVehicleTyreBurst(vehicle, i, false) then
            tyres[tostring(i)] = IsVehicleTyreBurst(vehicle, i, true) and 2 or 1
        end
    end

    return {
        engineHealth = math.floor(GetVehicleEngineHealth(vehicle) * 10 + 0.5) / 10,
        bodyHealth   = math.floor(GetVehicleBodyHealth(vehicle) * 10 + 0.5) / 10,
        tankHealth   = math.floor(GetVehiclePetrolTankHealth(vehicle) * 10 + 0.5) / 10,
        dirtLevel    = math.floor(GetVehicleDirtLevel(vehicle) * 10 + 0.5) / 10,
        fuelLevel    = Bridge.getVehicleFuel(vehicle),
        windows      = windows,
        doors        = doors,
        tyres        = tyres,
    }
end

local function applyVehicleDamage(vehicle, damage)
    if not vehicle or not DoesEntityExist(vehicle) or type(damage) ~= 'table' then return end

    if damage.engineHealth then SetVehicleEngineHealth(vehicle, damage.engineHealth + 0.0) end
    if damage.bodyHealth then SetVehicleBodyHealth(vehicle, damage.bodyHealth + 0.0) end
    if damage.tankHealth then SetVehiclePetrolTankHealth(vehicle, damage.tankHealth + 0.0) end
    if damage.dirtLevel then SetVehicleDirtLevel(vehicle, math.max(0.0, math.min(15.0, damage.dirtLevel + 0.0))) end

    if type(damage.windows) == 'table' then
        for _, index in pairs(damage.windows) do SmashVehicleWindow(vehicle, tonumber(index)) end
    end

    if type(damage.doors) == 'table' then
        for _, index in pairs(damage.doors) do SetVehicleDoorBroken(vehicle, tonumber(index), true) end
    end

    if type(damage.tyres) == 'table' then
        for index, burst in pairs(damage.tyres) do
            SetVehicleTyreBurst(vehicle, tonumber(index), burst == 2, 1000.0)
        end
    end
end

-- ─── props ────────────────────────────────────────────────────────────────────

local function getVehicleProps(vehicle)
    if not vehicle or not DoesEntityExist(vehicle) then return nil end

    local get = resolveBackend()
    local ok, props = true, nil

    if get then ok, props = pcall(get, vehicle) end
    if not ok or type(props) ~= 'table' then props = {} end

    props.model = props.model or GetEntityModel(vehicle)
    props.plate = props.plate or GetVehicleNumberPlateText(vehicle)

    for key, value in pairs(getVehicleDamage(vehicle) or {}) do
        if props[key] == nil then props[key] = value end
    end

    -- The fuel script is the source of truth, not the native.
    props.fuelLevel = Bridge.getVehicleFuel(vehicle) or props.fuelLevel

    return props
end

local function setVehicleProps(vehicle, props, fix)
    if not vehicle or not DoesEntityExist(vehicle) or type(props) ~= 'table' then return false end

    local _, set = resolveBackend()

    if fix then SetVehicleFixed(vehicle) end

    if set then
        local ok, err = pcall(set, vehicle, props, fix)
        if not ok then print(('^1[dg-bridge] setVehicleProps failed: %s^0'):format(err)) end
    end

    -- ox_lib already applies the damage keys itself.
    if not fix and not usesOx then applyVehicleDamage(vehicle, props) end

    if props.fuelLevel then Bridge.setVehicleFuel(vehicle, props.fuelLevel) end

    return true
end

-- ─── model type ───────────────────────────────────────────────────────────────

local function getModelType(model)
    local hash = type(model) == 'string' and joaat(model) or model
    if not hash or not IsModelInCdimage(hash) then return nil end

    if IsThisModelAHeli(hash) then return 'heli' end
    if IsThisModelAPlane(hash) then return 'plane' end
    if IsThisModelABoat(hash) or IsThisModelAJetski(hash) then return 'boat' end
    if IsThisModelABike(hash) or IsThisModelABicycle(hash) then return 'bike' end
    if IsThisModelATrain(hash) then return 'train' end
    if IsThisModelACar(hash) or IsThisModelAQuadbike(hash) then return 'automobile' end
    if GetVehicleClassFromName(hash) == 14 then return 'submarine' end

    return 'trailer'
end

-- ─── server-spawned props ─────────────────────────────────────────────────────

local PROPS_BAG = 'dg-bridge:props'

AddStateBagChangeHandler(PROPS_BAG, '', function(bagName, _, value)
    if not value then return end

    CreateThread(function()
        local entity, deadline = 0, GetGameTimer() + 10000

        while entity == 0 do
            entity = GetEntityFromStateBagName(bagName)
            if entity ~= 0 then break end
            if GetGameTimer() > deadline then return end
            Wait(0)
        end

        -- Ownership can move between clients right after spawning; keep
        -- checking for a while instead of giving up on the first miss.
        for _ = 1, 10 do
            if not DoesEntityExist(entity) then return end

            if NetworkGetEntityOwner(entity) == PlayerId() then
                setVehicleProps(entity, value)
                Entity(entity).state:set(PROPS_BAG, nil, true)
                return
            end

            Wait(400)

            if not Entity(entity).state[PROPS_BAG] then return end
        end
    end)
end)

-- A vehicle spawned while no player was near gets its props once a client
-- owns it. Depending on timing that client may have received the statebag
-- with the entity instead of as a change, so check owned vehicles now and then.
CreateThread(function()
    while true do
        Wait(2000)

        local me = PlayerId()
        for _, vehicle in ipairs(GetGamePool('CVehicle')) do
            local props = Entity(vehicle).state[PROPS_BAG]
            if props and NetworkGetEntityOwner(vehicle) == me then
                setVehicleProps(vehicle, props)
                Entity(vehicle).state:set(PROPS_BAG, nil, true)
            end
        end
    end
end)

Bridge.getVehicleProps    = getVehicleProps
Bridge.setVehicleProps    = setVehicleProps
Bridge.getVehicleDamage   = getVehicleDamage
Bridge.applyVehicleDamage = applyVehicleDamage
Bridge.getModelType       = getModelType
