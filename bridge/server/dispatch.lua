--[[
    bridge/server/dispatch.lua

    Two ways to raise an alert:

    1. Client: Bridge.sendDispatch(data) (bridge/client/dispatch.lua) fires the
       net event dg-bridge:dispatch, handled below with the player as source.

    2. Server: Bridge.sendDispatch(data) → bool
       For alerts no player should have to raise (a script's own alarm). Uses
       each dispatch resource's server-side entry point:
           ps-dispatch  → TriggerEvent('ps-dispatch:server:notify', …)
           cd_dispatch  → TriggerEvent('cd_dispatch:AddNotification', …)
           qs-dispatch  → TriggerEvent('qs-dispatch:server:CreateDispatchCall', …)
           standalone   → notification + blip to online players with the jobs
       coords is required (the server has no player position to fall back on).

    data = {
        message  = string,
        code     = string,
        icon     = string,
        coords   = vector3,
        jobs     = table,      -- e.g. { 'police', 'sheriff' }
        priority = number,
        street   = string,     -- optional; the client fills it in
        codeName = string,     -- optional, ps-dispatch blip config key
        alert    = table,      -- optional, ps-dispatch blip settings
        metadata = {
            { label=string, value=string }
        },
    }
]]

local function toVector(coords)
    if type(coords) == 'vector3' or type(coords) == 'vector4' then return vector3(coords.x, coords.y, coords.z) end
    if type(coords) == 'table' and tonumber(coords.x) and tonumber(coords.y) then
        return vector3(coords.x + 0.0, coords.y + 0.0, (tonumber(coords.z) or 0.0) + 0.0)
    end
    return nil
end

-- GetStreetNameAtCoord is a client native and does not exist on the server,
-- so the street normally comes from the client (data.street).
local function getStreetName(coords, given)
    if type(given) == 'string' and given ~= '' then return given end
    if type(GetStreetNameAtCoord) ~= 'function' or type(GetStreetNameFromHashKey) ~= 'function' then return 'Unknown' end

    local ok, streetHash = pcall(GetStreetNameAtCoord, coords.x, coords.y, coords.z)
    if not ok or not streetHash then return 'Unknown' end

    return GetStreetNameFromHashKey(streetHash) or 'Unknown'
end

--- metadata rows as one line, for backends without a field list.
local function metadataText(metadata)
    local parts = {}
    for _, row in ipairs(metadata or {}) do
        if row.label and row.value then parts[#parts + 1] = ('%s: %s'):format(row.label, row.value) end
    end
    return table.concat(parts, ' · ')
end

local function cdNotification(data, coords, jobs)
    TriggerEvent('cd_dispatch:AddNotification', {
        job_table  = jobs,
        coords     = coords,
        title      = ('%s | %s'):format(data.code or '10-31', data.message or 'Alert'),
        message    = data.message   or 'Alert',
        flash      = 0,
        unique_id  = tostring(math.random(0, 9999999)),
        blip = {
            subType = 1,
            flash   = true,
            name    = data.message or 'Alert',
            colour  = data.priority == 1 and 1 or data.priority == 3 and 5 or 3,
            scale   = 1.5,
            alpha   = 255,
        }
    })
end

local function qsDetails(data)
    local details = {}
    for _, m in ipairs(data.metadata or {}) do
        details[#details + 1] = { label = m.label, value = m.value }
    end
    return details
end

local function qsCall(data, coords, jobs)
    return {
        job          = jobs,
        callLocation = coords,
        callCode     = { code = data.code or '10-31', snippet = (data.message or 'alert'):lower():gsub('%s', '_') },
        message      = data.message   or 'Alert',
        cam_words    = {},
        details      = qsDetails(data),
    }
end

local function standaloneAlert(data, coords, jobs)
    local allowed = {}
    for _, j in ipairs(jobs) do allowed[j] = true end

    for _, playerSrc in ipairs(GetPlayers()) do
        local pSrc = tonumber(playerSrc)
        local job = pSrc and Bridge.getJob and Bridge.getJob(pSrc)

        if job and job.name and allowed[job.name] then
            Bridge.notify(pSrc,
                ('[%s] %s'):format(data.code or '10-31', data.message or 'Alert'),
                'error',
                8000
            )
            -- Add blip on their map
            TriggerClientEvent('dg-bridge:dispatch:addBlip', pSrc, {
                coords   = coords,
                message  = data.message,
                code     = data.code,
                icon     = data.icon,
                duration = 30000,
            })
        end
    end
end

-- 1. Raised by a client

RegisterNetEvent('dg-bridge:dispatch', function(data)
    local src = source
    if type(data) ~= 'table' then return end

    local coords = toVector(data.coords) or vector3(0, 0, 0)
    local jobs = data.jobs or Config.DispatchJobs

    -- ps-dispatch
    if Config.Dispatch == 'ps-dispatch' then
        TriggerClientEvent('ps-dispatch:client:CreateDispatchCall', src, {
            code       = data.code     or '10-31',
            message    = data.message  or 'Alert',
            job_table  = jobs,
            coords     = coords,
            street     = getStreetName(coords, data.street),
            icon       = data.icon     or 'fas fa-circle-exclamation',
            priority   = data.priority or 2,
            metadata   = data.metadata or {},
        })

    -- cd_dispatch
    elseif Config.Dispatch == 'cd_dispatch' then
        cdNotification(data, coords, jobs)

    -- qs-dispatch
    elseif Config.Dispatch == 'qs-dispatch' then
        TriggerClientEvent('qs-dispatch:server:CreateDispatchCall', src, qsCall(data, coords, jobs))

    -- standalone
    else
        standaloneAlert(data, coords, jobs)
    end
end)

-- 2. Raised by the server

Bridge.sendDispatch = function(data)
    if type(data) ~= 'table' then return false end

    local coords = toVector(data.coords)
    if not coords then
        print('^3[dg-bridge] Bridge.sendDispatch (server) needs data.coords.^0')
        return false
    end

    local jobs = data.jobs or Config.DispatchJobs

    if Config.Dispatch == 'ps-dispatch' then
        local information = metadataText(data.metadata)

        TriggerEvent('ps-dispatch:server:notify', {
            message     = data.message  or 'Alert',
            codeName    = data.codeName or 'NONE',
            code        = data.code     or '10-31',
            icon        = data.icon     or 'fas fa-circle-exclamation',
            priority    = data.priority or 2,
            coords      = coords,
            street      = getStreetName(coords, data.street),
            information = information ~= '' and information or nil,
            alert       = data.alert,
            jobs        = jobs,
        })

    elseif Config.Dispatch == 'cd_dispatch' then
        cdNotification(data, coords, jobs)

    elseif Config.Dispatch == 'qs-dispatch' then
        TriggerEvent('qs-dispatch:server:CreateDispatchCall', qsCall(data, coords, jobs))

    else
        standaloneAlert(data, coords, jobs)
    end

    return true
end
