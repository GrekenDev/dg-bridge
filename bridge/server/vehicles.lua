--[[
    bridge/server/vehicles.lua

    Owned vehicles, plates and server-side spawning, normalised across
    frameworks so a garage, dealership or job script never has to know which
    vehicle table the server uses.

        qbox / qbcore → player_vehicles  (citizenid, vehicle, hash, mods, plate, garage, state, depotprice …)
        esx           → owned_vehicles   (owner, plate, vehicle, type, job, stored [, parking, pound])

    Normalised vehicle returned by every getter:
    {
        id         = number | nil,      -- row id (nil on ESX tables without one)
        plate      = string,            -- as stored (see Bridge.normalizePlate)
        owner      = string,            -- citizenid / identifier
        model      = string | nil,      -- model name when the table stores it
        hash       = number | nil,      -- model hash
        props      = table,             -- vehicle properties as stored
        garage     = string | nil,
        state      = 'out' | 'garaged' | 'impounded',
        fuel       = number,            -- 0-100
        engine     = number,            -- 0-1000
        body       = number,            -- 0-1000
        depotPrice = number,
        mileage    = number,
        type       = string | nil,      -- ESX 'type' column
        job        = string | nil,      -- ESX 'job' column
        raw        = table,             -- the untouched row
    }

    Bridge.getVehicleSchema()                          → { table, ownerColumn, stateColumn, garageColumn?, impoundColumn? }
    Bridge.getOwnedVehicles(identifier?, filters?)     → vehicle[]      filters = { state = state|state[], garage = string }
    Bridge.getOwnedVehicle(plate)                      → vehicle | nil
    Bridge.getVehicleOwner(plate)                      → identifier | nil
    Bridge.setVehicleState(plate, state, opts?)        → bool           opts = { garage = string|false, depotPrice, expect = state|state[], owner }
    Bridge.saveVehicleProps(plate, props, opts?)       → bool           opts = { mileage }
    Bridge.setVehicleOwner(plate, identifier, opts?)   → bool           opts = { from = identifier }
    Bridge.createOwnedVehicle(identifier, data)        → plate | nil, id | errorKey
                                                         data = { model, hash?, props?, plate?, garage?, state?, type? }
    Bridge.deleteOwnedVehicle(plate)                   → bool
    Bridge.plateExists(plate)                          → bool
    Bridge.generatePlate(pattern?)                     → string | nil
    Bridge.getCharacterName(identifier)                → 'First Last' | nil   (online or offline)
    Bridge.spawnVehicle(model, coords, opts?)          → entity, netId | nil
    Bridge.getVehicleType(model)                       → 'automobile' | 'bike' | 'boat' | 'heli' | 'plane' | …
    Bridge.protectVehicle(entity, source?)             → only `source` (or nobody) may request keys from the client
    Bridge.getVehicleFuel(entity)                      → number | nil   (fuel statebag)

    Every state change accepts `opts.expect`. The row is only updated while it
    is still in that state, so two requests racing for the same vehicle can
    never both succeed — check the boolean before spawning anything.

    oxmysql is resolved lazily: the bridge still starts without it, and the
    functions here print an error and return safe values instead.
]]

local framework = Config.Framework
local supported = framework == 'qbox' or framework == 'qbcore' or framework == 'esx'

-- Shared with bridge/server/vehiclekeys.lua: entity → source allowed to
-- request keys for it from the client.
BridgeVehicleKeyHolders = BridgeVehicleKeyHolders or {}

-- ─── database ─────────────────────────────────────────────────────────────────

local function db(method, query, params)
    if GetResourceState('oxmysql') ~= 'started' then
        print('^1[dg-bridge] oxmysql is not started — vehicle functions are unavailable.^0')
        return nil
    end

    local p = promise.new()

    exports.oxmysql[method](nil, query, params or {}, function(result, err)
        if err then
            print(('^1[dg-bridge] vehicle query failed: %s^0'):format(err))
            return p:resolve(nil)
        end

        p:resolve(result)
    end, GetCurrentResourceName(), true)

    return Citizen.Await(p)
end

local function decode(value)
    if type(value) == 'table' then return value end
    if type(value) ~= 'string' or value == '' then return nil end

    local ok, result = pcall(json.decode, value)
    return ok and result or nil
end

-- Shared with other bridge modules (bridge/server/housing.lua). Plain
-- globals, not Bridge.* entries, so they are not exported.
BridgeQuery = db
BridgeDecode = decode

-- ─── schema ───────────────────────────────────────────────────────────────────

-- qb `state`: 0 out, 1 garaged, 2 impounded.
-- ESX `stored` is a TINYINT(1) that oxmysql reads back as a boolean, so it can
-- only say garaged or not; an impound is marked by the `pound` column instead
-- (esx_garage), when the table has one.
local STATE_VALUE = { out = 0, garaged = 1, impounded = 2 }
local STATE_NAME  = { [0] = 'out', [1] = 'garaged', [2] = 'impounded' }

local isQb = framework == 'qbox' or framework == 'qbcore'

local T = isQb and {
    table  = 'player_vehicles',
    owner  = 'citizenid',
    state  = 'state',
    props  = 'mods',
    garage = 'garage',
} or {
    table  = 'owned_vehicles',
    owner  = 'owner',
    state  = 'stored',
    props  = 'vehicle',
}

local columns

-- Optional columns differ between installs (esx_garage adds parking/pound,
-- mileage scripts add mileage). Read them once instead of guessing.
local function hasColumn(name)
    if not columns then
        local rows = db('query', ('SHOW COLUMNS FROM `%s`'):format(T.table))
        if not rows then return false end

        columns = {}
        for _, row in ipairs(rows) do columns[row.Field] = true end

        if not isQb and columns.parking then T.garage = 'parking' end
        if not isQb and columns.pound then T.impound = 'pound' end
    end

    return columns[name] == true
end

local function ensureSchema()
    hasColumn('plate')
end

-- SQL condition matching one state. Only built from the constants above,
-- never from caller input.
local function stateCondition(state)
    if isQb then return ('`state` = %d'):format(STATE_VALUE[state]) end

    if state == 'garaged' then return '`stored` = 1' end

    if T.impound then
        if state == 'impounded' then return ('`%s` IS NOT NULL'):format(T.impound) end
        return ('(`stored` = 0 AND `%s` IS NULL)'):format(T.impound)
    end

    -- Without a pound column, out and impounded look the same in the table.
    return '`stored` = 0'
end

-- '(a OR b)' for one state or a list of them; nil when none are valid.
local function statesCondition(value)
    local list = type(value) == 'table' and value or { value }
    local parts = {}

    for _, state in ipairs(list) do
        if STATE_VALUE[state] then parts[#parts + 1] = stateCondition(state) end
    end

    if #parts == 0 then return nil end
    return ('(%s)'):format(table.concat(parts, ' OR '))
end

local function rowState(row)
    if isQb then return STATE_NAME[tonumber(row.state) or 0] or 'out' end

    if T.impound and row[T.impound] ~= nil then return 'impounded' end

    local stored = row.stored
    return (stored == true or tonumber(stored) == 1) and 'garaged' or 'out'
end

local function placeholders(count)
    return ('?'):rep(count, ', ')
end

-- A nil inside a parameter array leaves a hole that shifts every following
-- placeholder, so NULL is written into the SQL instead of being bound.
local function setColumn(sets, params, column, value)
    if value == nil then
        sets[#sets + 1] = ('`%s` = NULL'):format(column)
    else
        sets[#sets + 1] = ('`%s` = ?'):format(column)
        params[#params + 1] = value
    end
end

local function fromRow(row)
    if not row then return nil end

    local props = decode(row[T.props]) or {}

    return {
        id         = row.id,
        plate      = row.plate,
        owner      = row[T.owner],
        model      = isQb and row.vehicle or nil,
        hash       = tonumber(row.hash) or (isQb and row.vehicle and joaat(row.vehicle)) or tonumber(props.model),
        props      = props,
        garage     = T.garage and row[T.garage] or nil,
        state      = rowState(row),
        fuel       = tonumber(row.fuel) or tonumber(props.fuelLevel) or 100.0,
        engine     = tonumber(row.engine) or tonumber(props.engineHealth) or 1000.0,
        body       = tonumber(row.body) or tonumber(props.bodyHealth) or 1000.0,
        depotPrice = tonumber(row.depotprice) or 0,
        mileage    = tonumber(row.mileage) or tonumber(row.drivingdistance) or 0,
        type       = row.type,
        job        = row.job,
        raw        = row,
    }
end

-- ─── reads ────────────────────────────────────────────────────────────────────

local function getOwnedVehicle(plate)
    plate = Bridge.normalizePlate(plate)
    if not plate then return nil end

    ensureSchema()

    local row = db('single', ('SELECT * FROM `%s` WHERE plate = ? LIMIT 1'):format(T.table), { plate })

    -- Entity plate text can carry different inner spacing than the stored
    -- plate; fall back to a whitespace-insensitive match before giving up.
    if not row then
        row = db('single', ("SELECT * FROM `%s` WHERE REPLACE(plate, ' ', '') = ? LIMIT 1"):format(T.table),
            { Bridge.plateKey(plate) })
    end

    return fromRow(row)
end

local function getOwnedVehicles(identifier, filters)
    ensureSchema()
    filters = filters or {}

    local where, params = {}, {}

    if identifier then
        where[#where + 1] = ('`%s` = ?'):format(T.owner)
        params[#params + 1] = identifier
    end

    if filters.state then
        local condition = statesCondition(filters.state)
        if not condition then return {} end

        where[#where + 1] = condition
    end

    if filters.garage then
        if not T.garage then return {} end

        where[#where + 1] = ('`%s` = ?'):format(T.garage)
        params[#params + 1] = filters.garage
    end

    -- Refuse an unfiltered dump of the whole table.
    if #where == 0 then return {} end

    local rows = db('query', ('SELECT * FROM `%s` WHERE %s'):format(T.table, table.concat(where, ' AND ')), params) or {}
    local vehicles = {}

    for i = 1, #rows do vehicles[i] = fromRow(rows[i]) end

    return vehicles
end

-- ─── writes ───────────────────────────────────────────────────────────────────

local function setVehicleState(plate, state, opts)
    plate = Bridge.normalizePlate(plate)
    if not plate or not STATE_VALUE[state] then return false end

    ensureSchema()
    opts = opts or {}

    local sets, params = {}, {}

    if isQb then
        setColumn(sets, params, 'state', STATE_VALUE[state])
    else
        setColumn(sets, params, 'stored', state == 'garaged' and 1 or 0)
    end

    if opts.garage ~= nil and T.garage and (isQb or state ~= 'impounded') then
        setColumn(sets, params, T.garage, opts.garage or nil)
    end

    if T.impound then
        setColumn(sets, params, T.impound, state == 'impounded' and (opts.garage or 'impound') or nil)
    end

    if opts.depotPrice ~= nil and isQb then
        sets[#sets + 1] = 'depotprice = ?'
        params[#params + 1] = math.max(0, math.floor(tonumber(opts.depotPrice) or 0))
    end

    local where = { 'plate = ?' }
    params[#params + 1] = plate

    if opts.expect then
        local condition = statesCondition(opts.expect)
        if not condition then return false end

        where[#where + 1] = condition
    end

    if opts.owner then
        where[#where + 1] = ('`%s` = ?'):format(T.owner)
        params[#params + 1] = opts.owner
    end

    local affected = db('update', ('UPDATE `%s` SET %s WHERE %s'):format(T.table, table.concat(sets, ', '), table.concat(where, ' AND ')), params)

    return (affected or 0) > 0
end

local function clampNumber(value, min, max, fallback)
    value = tonumber(value)
    if not value then return fallback end
    return math.max(min, math.min(max, value))
end

local function saveVehicleProps(plate, props, opts)
    if type(props) ~= 'table' then return false end

    local current = getOwnedVehicle(plate)
    if not current then return false end

    opts = opts or {}

    -- The stored plate and model stay authoritative: a fake plate or a
    -- missing model in the incoming props must never rewrite the record.
    props.plate = current.plate
    props.model = props.model or current.hash

    local affected

    if isQb then
        local sets = { 'mods = ?', 'fuel = ?', 'engine = ?', 'body = ?' }
        local params = {
            json.encode(props),
            clampNumber(props.fuelLevel, 0, 100, current.fuel),
            clampNumber(props.engineHealth, -4000, 1000, current.engine),
            clampNumber(props.bodyHealth, 0, 1000, current.body),
        }

        if opts.mileage then
            local column = hasColumn('mileage') and 'mileage' or hasColumn('drivingdistance') and 'drivingdistance'
            if column then
                sets[#sets + 1] = ('`%s` = ?'):format(column)
                params[#params + 1] = math.max(0, tonumber(opts.mileage) or 0)
            end
        end

        params[#params + 1] = current.plate
        affected = db('update', ('UPDATE player_vehicles SET %s WHERE plate = ?'):format(table.concat(sets, ', ')), params)

        if (affected or 0) > 0 and framework == 'qbox' and current.id then
            TriggerEvent('qbx_vehicles:server:vehicleSaved', current.id)
        end
    else
        affected = db('update', 'UPDATE owned_vehicles SET vehicle = ? WHERE plate = ?', { json.encode(props), current.plate })
    end

    return (affected or 0) > 0
end

local function setVehicleOwner(plate, identifier, opts)
    plate = Bridge.normalizePlate(plate)
    if not plate or type(identifier) ~= 'string' or identifier == '' then return false end

    opts = opts or {}

    local query, params

    if isQb then
        query = 'UPDATE player_vehicles SET citizenid = ?, license = COALESCE((SELECT license FROM players WHERE citizenid = ?), license) WHERE plate = ?'
        params = { identifier, identifier, plate }
    else
        query = 'UPDATE owned_vehicles SET owner = ? WHERE plate = ?'
        params = { identifier, plate }
    end

    if opts.from then
        query = query .. (' AND `%s` = ?'):format(T.owner)
        params[#params + 1] = opts.from
    end

    return (db('update', query, params) or 0) > 0
end

-- ─── plates ───────────────────────────────────────────────────────────────────

local LETTERS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
local DIGITS  = '0123456789'
local ALNUM   = LETTERS .. DIGITS

local DEFAULT_PATTERN = framework == 'esx' and 'AAA 111' or '11AAA111'

local function pick(set)
    local i = math.random(1, #set)
    return set:sub(i, i)
end

-- Pattern: 1 = digit, A = letter, . = letter or digit, ^x = literal x,
-- anything else is copied as is. GTA plates hold at most 8 characters.
local function fromPattern(pattern)
    local out, i = {}, 1

    while i <= #pattern do
        local c = pattern:sub(i, i)

        if c == '^' and i < #pattern then
            i = i + 1
            out[#out + 1] = pattern:sub(i, i):upper()
        elseif c == '1' then
            out[#out + 1] = pick(DIGITS)
        elseif c == 'A' then
            out[#out + 1] = pick(LETTERS)
        elseif c == '.' then
            out[#out + 1] = pick(ALNUM)
        else
            out[#out + 1] = c:upper()
        end

        i = i + 1
    end

    return Bridge.normalizePlate(table.concat(out):sub(1, 8))
end

local function plateExists(plate)
    plate = Bridge.normalizePlate(plate)
    if not plate then return false end

    ensureSchema()
    return db('scalar', ('SELECT 1 FROM `%s` WHERE plate = ? LIMIT 1'):format(T.table), { plate }) ~= nil
end

local function generatePlate(pattern)
    if type(pattern) ~= 'string' or pattern == '' then
        pattern = (Config.PlateFormat and Config.PlateFormat ~= 'auto') and Config.PlateFormat or DEFAULT_PATTERN
    end

    for _ = 1, 50 do
        local plate = fromPattern(pattern)
        if plate and not plateExists(plate) then return plate end
    end

    return nil
end

-- ─── create / delete ──────────────────────────────────────────────────────────

local function createOwnedVehicle(identifier, data)
    if type(identifier) ~= 'string' or identifier == '' or type(data) ~= 'table' then return nil, 'invalid' end

    ensureSchema()

    local model = data.model
    local hash = tonumber(data.hash) or (type(model) == 'string' and joaat(model)) or tonumber(model)
    if not hash then return nil, 'invalid_model' end

    local plate = Bridge.normalizePlate(data.plate) or generatePlate()
    if not plate then return nil, 'plate_generation_failed' end
    if plateExists(plate) then return nil, 'plate_taken' end

    local props = type(data.props) == 'table' and data.props or {}
    props.model = hash
    props.plate = plate
    props.engineHealth = props.engineHealth or 1000.0
    props.bodyHealth = props.bodyHealth or 1000.0
    props.fuelLevel = props.fuelLevel or 100.0

    local state = STATE_VALUE[data.state] and data.state or (data.garage and 'garaged' or 'out')

    if isQb then
        local cols = { 'citizenid', 'vehicle', 'hash', 'mods', 'plate', 'fuel', 'engine', 'body', 'state', 'depotprice' }
        local params = {
            identifier,
            type(model) == 'string' and model or tostring(hash),
            tostring(hash),
            json.encode(props),
            plate,
            props.fuelLevel, props.engineHealth, props.bodyHealth,
            STATE_VALUE[state],
            0,
        }

        if data.garage then
            cols[#cols + 1] = 'garage'
            params[#params + 1] = data.garage
        end

        -- license is looked up from players so qbx's foreign key and
        -- qb's license-based queries both stay valid.
        params[#params + 1] = identifier

        local id = db('insert', ('INSERT INTO player_vehicles (%s, license) VALUES (%s, (SELECT license FROM players WHERE citizenid = ?))')
            :format(table.concat(cols, ', '), placeholders(#cols)), params)

        if not id then return nil, 'insert_failed' end
        return plate, id
    end

    local cols, params = { 'owner', 'plate', 'vehicle', 'stored' }, { identifier, plate, json.encode(props), state == 'garaged' and 1 or 0 }

    if hasColumn('type') then
        cols[#cols + 1] = 'type'
        params[#params + 1] = data.type or 'car'
    end

    if T.garage and data.garage then
        cols[#cols + 1] = T.garage
        params[#params + 1] = data.garage
    end

    local id = db('insert', ('INSERT INTO owned_vehicles (%s) VALUES (%s)'):format(table.concat(cols, ', '), placeholders(#cols)), params)
    if id == nil then return nil, 'insert_failed' end

    return plate, id
end

local function deleteOwnedVehicle(plate)
    plate = Bridge.normalizePlate(plate)
    if not plate then return false end

    ensureSchema()
    return (db('update', ('DELETE FROM `%s` WHERE plate = ?'):format(T.table), { plate }) or 0) > 0
end

-- ─── spawning ─────────────────────────────────────────────────────────────────

local typeCache = {}

-- CreateVehicleServerSetter needs the vehicle type up front. The server can
-- only learn it from a real entity, so create a throwaway one once per model
-- (the approach qbx_core uses) and cache the answer.
local function resolveVehicleType(hash)
    if typeCache[hash] then return typeCache[hash] end

    local temp = CreateVehicle(hash, 0.0, 0.0, -200.0, 0.0, true, true)
    local deadline = GetGameTimer() + 2000

    while not DoesEntityExist(temp) and GetGameTimer() < deadline do Wait(0) end

    local vehicleType

    if DoesEntityExist(temp) then
        vehicleType = GetVehicleType(temp)
        DeleteEntity(temp)
    else
        -- Clean it up if it shows up late rather than leaving it under the map.
        CreateThread(function()
            local late = GetGameTimer() + 10000
            while GetGameTimer() < late do
                if DoesEntityExist(temp) then return DeleteEntity(temp) end
                Wait(250)
            end
        end)
    end

    if vehicleType then typeCache[hash] = vehicleType end

    return vehicleType or 'automobile'
end

--- opts = {
---     heading?    number   (defaults to coords.w)
---     type?       string   CreateVehicleServerSetter type; resolved when omitted
---     plate?      string
---     props?      table    applied by the entity owner (see client/vehicles.lua)
---     fuel?       number   written to the 'fuel' statebag
---     owner?      number   source allowed to request keys for this entity
---     warp?       number   source to seat as driver
---     bucket?     number   routing bucket
---     statebags?  table    extra replicated statebags, e.g. { vehicleid = 12 }
---     orphanMode? number   SetEntityOrphanMode value, default 2 (keep entity)
--- }
local function spawnVehicle(model, coords, opts)
    opts = opts or {}

    local hash = type(model) == 'string' and joaat(model) or tonumber(model)
    if not hash or not coords then return nil end

    local heading = (opts.heading or coords.w or 0.0) + 0.0
    local vehicleType = opts.type or resolveVehicleType(hash)

    local vehicle = CreateVehicleServerSetter(hash, vehicleType, coords.x + 0.0, coords.y + 0.0, coords.z + 0.0, heading)
    local deadline = GetGameTimer() + 5000

    while not DoesEntityExist(vehicle) do
        if GetGameTimer() > deadline then return nil end
        Wait(0)
    end

    if opts.bucket then SetEntityRoutingBucket(vehicle, opts.bucket) end
    pcall(SetEntityOrphanMode, vehicle, opts.orphanMode or 2)

    local plate = Bridge.normalizePlate(opts.plate or (type(opts.props) == 'table' and opts.props.plate))
    if plate then SetVehicleNumberPlateText(vehicle, plate) end

    local state = Entity(vehicle).state

    if type(opts.statebags) == 'table' then
        for key, value in pairs(opts.statebags) do state:set(key, value, true) end
    end

    if opts.fuel then state:set('fuel', math.max(0.0, math.min(100.0, opts.fuel + 0.0)), true) end

    if opts.owner then BridgeVehicleKeyHolders[vehicle] = opts.owner end

    if type(opts.props) == 'table' then
        opts.props.plate = plate or opts.props.plate
        state:set('dg-bridge:props', opts.props, true)
    end

    if opts.warp then
        local ped = GetPlayerPed(opts.warp)

        for _ = 1, 50 do
            if GetVehiclePedIsIn(ped, false) == vehicle then break end
            SetPedIntoVehicle(ped, vehicle, -1)
            Wait(50)
        end
    end

    return vehicle, NetworkGetNetworkIdFromEntity(vehicle)
end

local function getVehicleFuel(vehicle)
    if not vehicle or not DoesEntityExist(vehicle) then return nil end
    return tonumber(Entity(vehicle).state.fuel)
end

-- ─── character names ──────────────────────────────────────────────────────────

--- First and last name of a character, online or not — vehicle owners are
--- often offline when a garage or an impound needs to show who they are.
local function getCharacterName(identifier)
    if type(identifier) ~= 'string' or identifier == '' then return nil end

    local online = Bridge.getPlayerByIdentifier(identifier)
    if online and online.name and online.name ~= '' then return online.name end

    if isQb then
        local charinfo = decode(db('scalar', 'SELECT charinfo FROM players WHERE citizenid = ?', { identifier }))
        if charinfo and charinfo.firstname then
            return ('%s %s'):format(charinfo.firstname, charinfo.lastname or '')
        end
    elseif framework == 'esx' then
        local row = db('single', 'SELECT firstname, lastname FROM users WHERE identifier = ?', { identifier })
        if row and row.firstname then
            return ('%s %s'):format(row.firstname, row.lastname or '')
        end
    end

    return nil
end

-- ─── exports ──────────────────────────────────────────────────────────────────

if supported then
    Bridge.getVehicleSchema = function()
        ensureSchema()
        return {
            table         = T.table,
            ownerColumn   = T.owner,
            stateColumn   = T.state,
            garageColumn  = T.garage,
            impoundColumn = T.impound,
        }
    end

    Bridge.getOwnedVehicles   = getOwnedVehicles
    Bridge.getOwnedVehicle    = getOwnedVehicle
    Bridge.getVehicleOwner    = function(plate)
        local vehicle = getOwnedVehicle(plate)
        return vehicle and vehicle.owner or nil
    end
    Bridge.setVehicleState    = setVehicleState
    Bridge.saveVehicleProps   = saveVehicleProps
    Bridge.setVehicleOwner    = setVehicleOwner
    Bridge.createOwnedVehicle = createOwnedVehicle
    Bridge.deleteOwnedVehicle = deleteOwnedVehicle
    Bridge.plateExists        = plateExists
    Bridge.generatePlate      = generatePlate
    Bridge.getCharacterName   = getCharacterName
else
    local warned = false

    local function warnOnce()
        if warned then return end
        warned = true
        print('^3[dg-bridge] owned vehicles are not supported for Config.Framework = "'
            .. tostring(framework) .. '" — vehicle functions return empty values.^0')
    end

    Bridge.getVehicleSchema   = function() warnOnce() return nil end
    Bridge.getOwnedVehicles   = function() warnOnce() return {} end
    Bridge.getOwnedVehicle    = function() warnOnce() return nil end
    Bridge.getVehicleOwner    = function() warnOnce() return nil end
    Bridge.setVehicleState    = function() warnOnce() return false end
    Bridge.saveVehicleProps   = function() warnOnce() return false end
    Bridge.setVehicleOwner    = function() warnOnce() return false end
    Bridge.createOwnedVehicle = function() warnOnce() return nil, 'unsupported' end
    Bridge.deleteOwnedVehicle = function() warnOnce() return false end
    Bridge.plateExists        = function() warnOnce() return false end
    Bridge.generatePlate      = function(pattern) return fromPattern(type(pattern) == 'string' and pattern or DEFAULT_PATTERN) end
    Bridge.getCharacterName   = function(identifier)
        local online = Bridge.getPlayerByIdentifier(identifier)
        return online and online.name or nil
    end
end

-- Spawning and fuel only need natives, so they work on every framework.
Bridge.spawnVehicle   = spawnVehicle
Bridge.getVehicleFuel = getVehicleFuel

--- Who may ask for keys to a vehicle from the client (qbx_vehiclekeys path):
--- only `source`, or nobody when it is nil — for a vehicle whose owner is
--- offline, such as one a persistence script put back.
Bridge.protectVehicle = function(vehicle, source)
    if not vehicle or not DoesEntityExist(vehicle) then return end
    BridgeVehicleKeyHolders[vehicle] = source or -1
end

--- CreateVehicleServerSetter type of a model ('automobile', 'bike', 'boat',
--- 'heli', 'plane', 'submarine', 'trailer', 'train'). Cached per model; the
--- first lookup creates a throwaway entity, so call it before spawning rather
--- than in a loop over a whole garage.
Bridge.getVehicleType = function(model)
    local hash = type(model) == 'string' and joaat(model) or tonumber(model)
    if not hash then return nil end
    return resolveVehicleType(hash)
end
