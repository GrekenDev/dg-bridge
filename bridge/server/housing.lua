--[[
    bridge/server/housing.lua

    Properties with a garage, and who may use them, across housing scripts.

    Bridge.housingSystem()                      → 'dg-housing' | 'qbx_properties' | 'ps-housing' | 'qb-houses' | nil
    Bridge.getPropertyGarages()                 → property[]   (owned properties that have a garage)
    Bridge.hasPropertyAccess(source, propertyId) → bool        (owner or key holder, read live)

    property = {
        id       = string,              -- unique per system, e.g. '12' or 'grove_st_1'
        label    = string,              -- street / name of the property
        garage   = { x, y, z, w },      -- where its vehicles come out and park
        owner    = string,              -- citizenid / identifier
        members  = { [identifier] = true },  -- owner and key holders
        resource = string,              -- the housing resource, e.g. 'qbx_properties'
    }

    Supported Config.Housing values:
        'auto'           → the first of the scripts below that is running
        'dg-housing'     → DG Housing        (answers through its getPropertyGarages export)
        'qbx_properties' → Qbox properties   (properties.garage, owner, keyholders)
        'ps-housing'     → Project Sloth     (properties.garage_data, owner_citizenid, has_access)
        'qb-houses'      → QBCore houses     (houselocations.garage, player_houses.keyholders)
        'none'           → no house garages

    Everything is read from the housing script's own tables, so key changes
    count from the next read without any event from the housing script.
]]

local SYSTEMS = { 'dg-housing', 'qbx_properties', 'ps-housing', 'qb-houses' }

---@return string|nil
local function resolveSystem()
    local choice = Config.Housing or 'auto'
    if choice == 'none' then return nil end

    if choice ~= 'auto' then
        return GetResourceState(choice) == 'started' and choice or nil
    end

    for _, name in ipairs(SYSTEMS) do
        if GetResourceState(name) == 'started' then return name end
    end

    return nil
end

--- { x, y, z, w } from the JSON shapes housing scripts use (w / h / heading).
local function point(value)
    value = BridgeDecode(value)
    if type(value) ~= 'table' then return nil end

    local x, y, z = tonumber(value.x), tonumber(value.y), tonumber(value.z)
    if not x or not y or not z then return nil end

    return { x = x, y = y, z = z, w = tonumber(value.w or value.h or value.heading) or 0.0 }
end

--- Key holders stored as a list of identifiers, or as an object keyed by
--- identifier (both appear in the wild).
local function memberSet(owner, holders)
    local set = {}
    if owner then set[owner] = true end

    holders = BridgeDecode(holders)
    if type(holders) == 'table' then
        for key, value in pairs(holders) do
            if type(value) == 'string' then
                set[value] = true
            elseif type(key) == 'string' and value then
                set[key] = true
            end
        end
    end

    return set
end

-- Backends: each returns the owned properties that have a garage.

local backends = {}

-- DG Housing has its own roles and permissions for who may use a garage, so
-- it answers in the bridge's property shape itself.
backends['dg-housing'] = function()
    return exports['dg-housing']:getPropertyGarages() or {}
end

backends['qbx_properties'] = function()
    local rows = BridgeQuery('query',
        'SELECT id, property_name, owner, keyholders, garage FROM properties WHERE owner IS NOT NULL AND garage IS NOT NULL') or {}

    local list = {}
    for _, row in ipairs(rows) do
        local garage = point(row.garage)
        if garage then
            list[#list + 1] = {
                id = tostring(row.id),
                label = row.property_name,
                garage = garage,
                owner = row.owner,
                members = memberSet(row.owner, row.keyholders),
                resource = 'qbx_properties',
            }
        end
    end
    return list
end

backends['ps-housing'] = function()
    local rows = BridgeQuery('query',
        'SELECT property_id, owner_citizenid, street, has_access, garage_data FROM properties WHERE owner_citizenid IS NOT NULL AND garage_data IS NOT NULL') or {}

    local list = {}
    for _, row in ipairs(rows) do
        local garage = point(row.garage_data)
        if garage then
            list[#list + 1] = {
                id = tostring(row.property_id),
                label = row.street and ('%s %s'):format(row.property_id, row.street) or ('#%s'):format(row.property_id),
                garage = garage,
                owner = row.owner_citizenid,
                members = memberSet(row.owner_citizenid, row.has_access),
                resource = 'ps-housing',
            }
        end
    end
    return list
end

backends['qb-houses'] = function()
    local rows = BridgeQuery('query', [[
        SELECT l.name, l.label, l.garage, h.citizenid, h.keyholders
        FROM houselocations l
        JOIN player_houses h ON h.house = l.name
        WHERE l.garage IS NOT NULL
    ]]) or {}

    local list = {}
    for _, row in ipairs(rows) do
        local garage = point(row.garage)
        if garage then
            list[#list + 1] = {
                id = row.name,
                label = row.label or row.name,
                garage = garage,
                owner = row.citizenid,
                members = memberSet(row.citizenid, row.keyholders),
                resource = 'qb-houses',
            }
        end
    end
    return list
end

-- Public API

Bridge.housingSystem = function()
    return resolveSystem()
end

Bridge.getPropertyGarages = function()
    local system = resolveSystem()
    if not system then return {} end

    local ok, list = pcall(backends[system])
    if not ok then
        print(('^1[dg-bridge] reading %s properties failed: %s^0'):format(system, list))
        return {}
    end

    return list
end

Bridge.hasPropertyAccess = function(source, propertyId)
    local identifier = Bridge.getIdentifier(source)
    if not identifier or identifier == '' then return false end

    for _, property in ipairs(Bridge.getPropertyGarages()) do
        if property.id == tostring(propertyId) then return property.members[identifier] == true end
    end

    return false
end
