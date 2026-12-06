--[[
    bridge/client/status.lua
    Player needs and money changes, normalised across frameworks.

    Bridge.getStatus() → { hunger = 0-100, thirst = 0-100, stress = 0-100 }
        hunger / thirst : 100 = full, 0 = empty
        stress          : 0 = calm, 100 = maximum

    Events fired (listen to these in your scripts):
        dg-bridge:client:statusUpdated  (status, key)
            status : a copy of the table above
            key    : 'hunger' | 'thirst' | 'stress' — the value that changed
        dg-bridge:client:moneyUpdated   (account, total, change)
            account : canonical name, 'cash' | 'bank' | 'black'
            total   : the new balance
            change  : signed difference, e.g. 500 or -120

    Where the values come from:
        qbox       → player statebags hunger / thirst / stress + PlayerData sync
        qbcore     → PlayerData.metadata (QBCore:Player:SetPlayerData, hud:client:Update*)
        esx        → esx_status (hunger / thirst) and the stress statebag that
                     Bridge.setMetadata writes on ESX
        nd         → character data from ND_Core
        standalone → player statebags hunger / thirst / stress, if anything sets them

    The statebags are watched on every framework, so any script that writes
    LocalPlayer.state.stress (or hunger / thirst) is picked up as well.

    Money is only reported as a change: the first balance seen after a
    character loads primes the cache silently, so logging in never looks like
    a deposit.
]]

local DEFAULT_STATUS = { hunger = 100, thirst = 100, stress = 0 }

local status = { hunger = DEFAULT_STATUS.hunger, thirst = DEFAULT_STATUS.thirst, stress = DEFAULT_STATUS.stress }

---@type table<string, number>
local money = {}

local function copyStatus()
    return { hunger = status.hunger, thirst = status.thirst, stress = status.stress }
end

--- Turns a framework value into 0-100, or nil when it is not a usable number.
local function toPercent(value)
    value = tonumber(value)
    if not value or value ~= value then return nil end
    if value < 0 then return 0 end
    if value > 100 then return 100 end
    return value
end

---@param key 'hunger'|'thirst'|'stress'
---@param value any
local function setStatus(key, value)
    value = toPercent(value)
    if value == nil or status[key] == value then return end

    status[key] = value
    TriggerEvent('dg-bridge:client:statusUpdated', copyStatus(), key)
end

---@param account string canonical account name
---@param total any
---@param silent boolean? prime the cache without firing an event
local function setMoney(account, total, silent)
    total = tonumber(total)
    if not total or total ~= total then return end

    local previous = money[account]
    money[account] = total

    if silent or previous == nil or previous == total then return end

    TriggerEvent('dg-bridge:client:moneyUpdated', account, total, total - previous)
end

local function reset()
    money = {}
    status.hunger = DEFAULT_STATUS.hunger
    status.thirst = DEFAULT_STATUS.thirst
    status.stress = DEFAULT_STATUS.stress
end

--- Reads the statebags every framework may use. Cheap, and safe to call when
--- they are not set.
local function readStatebags()
    local state = LocalPlayer.state
    setStatus('hunger', state.hunger)
    setStatus('thirst', state.thirst)
    setStatus('stress', state.stress)
end

do
    local bag = ('player:%s'):format(GetPlayerServerId(PlayerId()))

    for key in pairs(DEFAULT_STATUS) do
        AddStateBagChangeHandler(key, bag, function(_, _, value)
            setStatus(key, value)
        end)
    end
end

--- Framework specific: fills the caches for the character that is loaded now.
---@type fun()
local prime = readStatebags

-- ─── QBCore / QBox ────────────────────────────────────────────────────────────
if Config.Framework == 'qbcore' or Config.Framework == 'qbox' then
    local coreResource = Config.Framework == 'qbox' and 'qbx_core' or 'qb-core'

    -- Framework account name → Bridge's canonical name ('crypto' → 'black').
    local canonical = {}
    for name, internal in pairs(Config.MoneyAccounts or {}) do
        canonical[internal] = name
    end

    local function readMetadata(metadata)
        if type(metadata) ~= 'table' then return end
        setStatus('hunger', metadata.hunger)
        setStatus('thirst', metadata.thirst)
        setStatus('stress', metadata.stress)
    end

    local function readMoney(accounts, silent)
        if type(accounts) ~= 'table' then return end
        for internal, total in pairs(accounts) do
            setMoney(canonical[internal] or internal, total, silent)
        end
    end

    local function getPlayerData()
        local ok, data
        if Config.Framework == 'qbox' then
            ok, data = pcall(function() return exports.qbx_core:GetPlayerData() end)
        else
            ok, data = pcall(function() return exports['qb-core']:GetCoreObject().Functions.GetPlayerData() end)
        end
        return ok and type(data) == 'table' and data or nil
    end

    prime = function()
        local data = getPlayerData()
        if data then
            readMetadata(data.metadata)
            readMoney(data.money, true)
        end
        readStatebags()
    end

    -- Sent by the core after every change to PlayerData, money and metadata
    -- included, and always before the core's own money-change event.
    RegisterNetEvent('QBCore:Player:SetPlayerData', function(data)
        local invoking = GetInvokingResource()
        if invoking and invoking ~= coreResource then return end
        if type(data) ~= 'table' then return end

        readMetadata(data.metadata)
        readMoney(data.money, false)
    end)

    -- Older QBCore builds push needs through these instead of PlayerData.
    RegisterNetEvent('hud:client:UpdateNeeds', function(hunger, thirst)
        setStatus('hunger', hunger)
        setStatus('thirst', thirst)
    end)

    RegisterNetEvent('hud:client:UpdateStress', function(stress)
        setStatus('stress', stress)
    end)

-- ─── ESX ──────────────────────────────────────────────────────────────────────
elseif Config.Framework == 'esx' then
    local canonical = { money = 'cash', bank = 'bank', black_money = 'black' }

    local function readAccounts(accounts, silent)
        if type(accounts) ~= 'table' then return end
        for _, account in pairs(accounts) do
            if type(account) == 'table' and account.name then
                setMoney(canonical[account.name] or account.name, account.money, silent)
            end
        end
    end

    prime = function()
        local ok, data = pcall(function()
            local ESX = exports['es_extended']:getSharedObject()
            return ESX.IsPlayerLoaded() and ESX.GetPlayerData() or nil
        end)
        if ok and type(data) == 'table' then
            readAccounts(data.accounts, true)
        end
        readStatebags()
    end

    RegisterNetEvent('esx:playerLoaded', function(xPlayer)
        if type(xPlayer) == 'table' then readAccounts(xPlayer.accounts, true) end
    end)

    RegisterNetEvent('esx:setAccountMoney', function(account)
        readAccounts({ account }, false)
    end)

    -- esx_status fires this locally every tick with every registered status.
    AddEventHandler('esx_status:onTick', function(data)
        if type(data) ~= 'table' then return end
        for _, entry in pairs(data) do
            if type(entry) == 'table' and status[entry.name] ~= nil then
                setStatus(entry.name, entry.percent)
            end
        end
    end)

-- ─── ND_Core ──────────────────────────────────────────────────────────────────
elseif Config.Framework == 'nd' then
    local function readCharacter(character, silent)
        if type(character) ~= 'table' then return end

        setMoney('cash', character.cash, silent)
        setMoney('bank', character.bank, silent)

        local meta = type(character.metadata) == 'table' and character.metadata or character
        setStatus('hunger', meta.hunger)
        setStatus('thirst', meta.thirst)
        setStatus('stress', meta.stress)
    end

    prime = function()
        local ok, character = pcall(function() return exports['ND_Core']:getPlayer() end)
        if ok then readCharacter(character, true) end
        readStatebags()
    end

    RegisterNetEvent('ND:characterLoaded', function(character)
        readCharacter(character, true)
    end)

    RegisterNetEvent('ND:updateCharacter', function(character)
        readCharacter(character, false)
    end)

    RegisterNetEvent('ND:updateMoney', function(cash, bank)
        setMoney('cash', cash, false)
        setMoney('bank', bank, false)
    end)
end

-- ─── Lifecycle ────────────────────────────────────────────────────────────────

AddEventHandler('dg-bridge:client:playerLoaded', function()
    prime()
end)

AddEventHandler('dg-bridge:client:playerUnloaded', function()
    reset()
end)

-- A restart of dg-bridge while a character is loaded: start from what the
-- framework has right now instead of waiting for the next change.
CreateThread(function()
    if Bridge.playerLoaded() then prime() end
end)

--- Current needs. Always returns all three keys.
---@return { hunger: number, thirst: number, stress: number }
Bridge.getStatus = function()
    return copyStatus()
end
