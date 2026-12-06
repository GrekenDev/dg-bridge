--[[
    bridge/server/framework.lua

    Normalised player object returned by Bridge.getPlayer(source):
    {
        source     = number,
        raw        = <framework player>,   -- original framework object
        identifier = string,
        name       = string,
        getJob()   = function → { name, label, grade, gradeLabel, isBoss, onDuty, salary }
        getGang()  = function → { name, label, grade, gradeLabel, isBoss } | nil
        getMoney(account)        → number
        addMoney(account, amt, reason) → bool
        removeMoney(account, amt, reason) → bool
        setMoney(account, amt) → bool
        setJob(name, grade)  → void
        getInventory()       → table
    }

    Bridge.getPlayer(source)                     → normalised player | nil
    Bridge.getPlayerData(source)                 → raw data table | nil
    Bridge.getJob(source)                        → job table | nil
    Bridge.getGang(source)                       → gang table | nil
    Bridge.getIdentifier(source)                 → string
    Bridge.getPlayerName(source)                 → string
    Bridge.getMoney(source, account)             → number
    Bridge.addMoney(source, account, amt, reason)→ bool
    Bridge.removeMoney(source, account, amt, reason) → bool
    Bridge.setJob(source, job, grade)            → void
    Bridge.getPlayers()                          → table of sources
    Bridge.getJobs()                             → { [name] = { label, grades = { [grade] = label } } }
    Bridge.getGangs()                            → same as getJobs; {} without gangs
    Bridge.setDuty(source, onDuty)               → bool (QBCore / QBox; false elsewhere)
    Bridge.setOfflineJob(identifier, job, grade) → bool (online players too)
    Bridge.getJobCount(jobs, onDutyOnly)         → number

    Server events (AddEventHandler): dg-bridge:server:playerLoaded (source),
    dg-bridge:server:playerUnloaded (source), dg-bridge:server:jobUpdated (source, job)
]]

-- Canonical → framework account name mapper
local function mapAccount(canonical)
    return Config.MoneyAccounts[canonical] or canonical
end

-- ─── ESX ──────────────────────────────────────────────────────────────────────
if Config.Framework == 'esx' then
    local ESX = exports['es_extended']:getSharedObject()

    local function wrapPlayer(xPlayer)
        if not xPlayer then return nil end
        return {
            source     = xPlayer.source,
            raw        = xPlayer,
            identifier = xPlayer.identifier,
            name       = xPlayer.getName(),

            getJob = function()
                local j = xPlayer.getJob()
                return {
                    name       = j.name,
                    label      = j.label,
                    grade      = j.grade,
                    gradeLabel = j.grade_label,
                    isBoss     = j.grade_is_boss,
                    onDuty     = true,
                    salary     = j.grade_salary or 0,
                }
            end,

            getGang = function() return nil end,

            getMoney = function(account)
                local acc = xPlayer.getAccount(account == 'cash' and 'money' or account == 'black' and 'black_money' or account)
                return acc and acc.money or 0
            end,

            addMoney = function(account, amount, reason)
                local fwAccount = account == 'cash' and 'money' or account == 'black' and 'black_money' or account
                xPlayer.addAccountMoney(fwAccount, amount)
                return true
            end,

            -- removeAccountMoney does not check the balance and would happily
            -- go negative, so check it here.
            removeMoney = function(account, amount, reason)
                local fwAccount = account == 'cash' and 'money' or account == 'black' and 'black_money' or account
                local acc = xPlayer.getAccount(fwAccount)
                if not acc or (acc.money or 0) < amount then return false end
                xPlayer.removeAccountMoney(fwAccount, amount)
                return true
            end,

            setMoney = function(account, amount)
                local fwAccount = account == 'cash' and 'money' or account == 'black' and 'black_money' or account
                xPlayer.setAccountMoney(fwAccount, amount)
                return true
            end,

            setJob = function(name, grade)
                xPlayer.setJob(name, grade or 0)
            end,

            getInventory = function()
                return xPlayer.inventory or {}
            end,
        }
    end

    Bridge.getPlayer = function(source)
        return wrapPlayer(ESX.GetPlayerFromId(source))
    end

    Bridge.getPlayerData = function(source)
        local xPlayer = ESX.GetPlayerFromId(source)
        return xPlayer and xPlayer.PlayerData or nil
    end

    Bridge.getJob = function(source)
        local p = Bridge.getPlayer(source)
        return p and p.getJob() or nil
    end

    Bridge.getGang = function(source) return nil end

    Bridge.getIdentifier = function(source)
        local xPlayer = ESX.GetPlayerFromId(source)
        return xPlayer and xPlayer.identifier or ''
    end

    Bridge.getPlayerName = function(source)
        local xPlayer = ESX.GetPlayerFromId(source)
        return xPlayer and xPlayer.getName() or GetPlayerName(source) or ''
    end

    Bridge.getMoney = function(source, account)
        local p = Bridge.getPlayer(source)
        return p and p.getMoney(account or 'cash') or 0
    end

    Bridge.addMoney = function(source, account, amount, reason)
        local p = Bridge.getPlayer(source)
        if not p then return false end
        return p.addMoney(account or 'cash', amount, reason)
    end

    Bridge.removeMoney = function(source, account, amount, reason)
        local p = Bridge.getPlayer(source)
        if not p then return false end
        return p.removeMoney(account or 'cash', amount, reason)
    end

    Bridge.setJob = function(source, job, grade)
        local p = Bridge.getPlayer(source)
        if p then p.setJob(job, grade) end
    end

    -- ESX.GetPlayers() returns server ids (not xPlayers) in every ESX version.
    Bridge.getPlayers = function()
        return ESX.GetPlayers()
    end

-- ─── QBCore ───────────────────────────────────────────────────────────────────
elseif Config.Framework == 'qbcore' then
    local QBCore = exports['qb-core']:GetCoreObject()

    local function wrapPlayer(Player)
        if not Player then return nil end
        local pd = Player.PlayerData
        return {
            source     = Player.PlayerData.source,
            raw        = Player,
            identifier = pd.citizenid,
            name       = (pd.charinfo and (pd.charinfo.firstname .. ' ' .. pd.charinfo.lastname)) or GetPlayerName(pd.source) or '',

            getJob = function()
                local j = pd.job
                return {
                    name       = j.name,
                    label      = j.label,
                    grade      = j.grade.level,
                    gradeLabel = j.grade.name,
                    isBoss     = j.isboss,
                    onDuty     = j.onduty,
                    salary     = j.payment or 0,
                }
            end,

            getGang = function()
                local g = pd.gang
                if not g then return nil end
                return {
                    name       = g.name,
                    label      = g.label,
                    grade      = g.grade.level,
                    gradeLabel = g.grade.label,
                    isBoss     = g.isboss,
                }
            end,

            getMoney = function(account)
                return pd.money[mapAccount(account)] or 0
            end,

            -- qb-core / qbx_core return false on failure (unknown account,
            -- insufficient funds); older builds return nothing on success.
            addMoney = function(account, amount, reason)
                return Player.Functions.AddMoney(mapAccount(account), amount, reason or '') ~= false
            end,

            removeMoney = function(account, amount, reason)
                return Player.Functions.RemoveMoney(mapAccount(account), amount, reason or '') ~= false
            end,

            setMoney = function(account, amount)
                Player.Functions.SetMoney(mapAccount(account), amount)
                return true
            end,

            setJob = function(name, grade)
                Player.Functions.SetJob(name, grade or 0)
            end,

            getInventory = function()
                return pd.items or {}
            end,
        }
    end

    Bridge.getPlayer = function(source)
        return wrapPlayer(QBCore.Functions.GetPlayer(source))
    end

    Bridge.getPlayerData = function(source)
        local Player = QBCore.Functions.GetPlayer(source)
        return Player and Player.PlayerData or nil
    end

    Bridge.getJob = function(source)
        local p = Bridge.getPlayer(source)
        return p and p.getJob() or nil
    end

    Bridge.getGang = function(source)
        local p = Bridge.getPlayer(source)
        return p and p.getGang() or nil
    end

    Bridge.getIdentifier = function(source)
        local Player = QBCore.Functions.GetPlayer(source)
        return Player and Player.PlayerData.citizenid or ''
    end

    Bridge.getPlayerName = function(source)
        local Player = QBCore.Functions.GetPlayer(source)
        if not Player then return GetPlayerName(source) or '' end
        local ci = Player.PlayerData.charinfo
        return ci and (ci.firstname .. ' ' .. ci.lastname) or GetPlayerName(source) or ''
    end

    Bridge.getMoney = function(source, account)
        local p = Bridge.getPlayer(source)
        return p and p.getMoney(account or 'cash') or 0
    end

    Bridge.addMoney = function(source, account, amount, reason)
        local p = Bridge.getPlayer(source)
        if not p then return false end
        return p.addMoney(account or 'cash', amount, reason)
    end

    Bridge.removeMoney = function(source, account, amount, reason)
        local p = Bridge.getPlayer(source)
        if not p then return false end
        return p.removeMoney(account or 'cash', amount, reason)
    end

    Bridge.setJob = function(source, job, grade)
        local p = Bridge.getPlayer(source)
        if p then p.setJob(job, grade) end
    end

    Bridge.getPlayers = function()
        local players = {}
        for _, Player in pairs(QBCore.Functions.GetPlayers()) do
            players[#players + 1] = Player
        end
        return players
    end

-- ─── QBox (qbx_core) ──────────────────────────────────────────────────────────
elseif Config.Framework == 'qbox' then
    local QBX = exports.qbx_core

    local function wrapPlayer(Player)
        if not Player then return nil end
        local pd = Player.PlayerData
        return {
            source     = pd.source,
            raw        = Player,
            identifier = pd.citizenid,
            name       = (pd.charinfo and (pd.charinfo.firstname .. ' ' .. pd.charinfo.lastname)) or GetPlayerName(pd.source) or '',

            getJob = function()
                local j = pd.job
                return {
                    name       = j.name,
                    label      = j.label,
                    grade      = j.grade.level,
                    gradeLabel = j.grade.name,
                    isBoss     = j.isboss,
                    onDuty     = j.onduty,
                    salary     = j.payment or 0,
                }
            end,

            getGang = function()
                local g = pd.gang
                if not g then return nil end
                return { name = g.name, label = g.label, grade = g.grade.level, gradeLabel = g.grade.label, isBoss = g.isboss }
            end,

            getMoney = function(account)
                return pd.money[mapAccount(account)] or 0
            end,

            -- qb-core / qbx_core return false on failure (unknown account,
            -- insufficient funds); older builds return nothing on success.
            addMoney = function(account, amount, reason)
                return Player.Functions.AddMoney(mapAccount(account), amount, reason or '') ~= false
            end,

            removeMoney = function(account, amount, reason)
                return Player.Functions.RemoveMoney(mapAccount(account), amount, reason or '') ~= false
            end,

            setMoney = function(account, amount)
                Player.Functions.SetMoney(mapAccount(account), amount)
                return true
            end,

            setJob = function(name, grade)
                Player.Functions.SetJob(name, grade or 0)
            end,

            getInventory = function()
                return pd.items or {}
            end,
        }
    end

    Bridge.getPlayer = function(source)
        return wrapPlayer(QBX:GetPlayer(source))
    end

    Bridge.getPlayerData = function(source)
        local p = QBX:GetPlayer(source)
        return p and p.PlayerData or nil
    end

    Bridge.getJob = function(source)
        local p = Bridge.getPlayer(source)
        return p and p.getJob() or nil
    end

    Bridge.getGang = function(source)
        local p = Bridge.getPlayer(source)
        return p and p.getGang() or nil
    end

    Bridge.getIdentifier = function(source)
        local p = QBX:GetPlayer(source)
        return p and p.PlayerData.citizenid or ''
    end

    Bridge.getPlayerName = function(source)
        local p = QBX:GetPlayer(source)
        if not p then return GetPlayerName(source) or '' end
        local ci = p.PlayerData.charinfo
        return ci and (ci.firstname .. ' ' .. ci.lastname) or GetPlayerName(source) or ''
    end

    Bridge.getMoney = function(source, account)
        local p = Bridge.getPlayer(source)
        return p and p.getMoney(account or 'cash') or 0
    end

    Bridge.addMoney = function(source, account, amount, reason)
        local p = Bridge.getPlayer(source)
        if not p then return false end
        return p.addMoney(account or 'cash', amount, reason)
    end

    Bridge.removeMoney = function(source, account, amount, reason)
        local p = Bridge.getPlayer(source)
        if not p then return false end
        return p.removeMoney(account or 'cash', amount, reason)
    end

    Bridge.setJob = function(source, job, grade)
        local p = Bridge.getPlayer(source)
        if p then p.setJob(job, grade) end
    end

    Bridge.getPlayers = function()
        local sources = {}
        for src, _ in pairs(QBX:GetQBPlayers()) do
            sources[#sources + 1] = src
        end
        return sources
    end

-- ─── ND_Core ──────────────────────────────────────────────────────────────────
elseif Config.Framework == 'nd' then
    local ND = exports['ND_Core']

    local function wrapPlayer(player, source)
        if not player then return nil end
        local jobInfo = player.jobInfo or {}
        return {
            source     = source,
            raw        = player,
            identifier = tostring(player.id),
            name       = (player.firstname or '') .. ' ' .. (player.lastname or ''),

            getJob = function()
                return {
                    name       = player.job      or 'unemployed',
                    label      = jobInfo.label   or 'Unemployed',
                    grade      = jobInfo.rank    or 0,
                    gradeLabel = jobInfo.rankName or '',
                    isBoss     = jobInfo.isBoss  or false,
                    onDuty     = true,
                    salary     = 0,
                }
            end,

            getGang = function() return nil end,

            getMoney = function(account)
                return player[account == 'cash' and 'cash' or account] or 0
            end,

            addMoney = function(account, amount, reason)
                ND:addMoney(source, account == 'cash' and 'cash' or account, amount)
                return true
            end,

            removeMoney = function(account, amount, reason)
                ND:removeMoney(source, account == 'cash' and 'cash' or account, amount)
                return true
            end,

            setMoney = function(account, amount)
                ND:setMoney(source, account, amount)
                return true
            end,

            setJob = function(name, grade)
                ND:setJob(source, name, grade or 0)
            end,

            getInventory = function()
                return {}
            end,
        }
    end

    Bridge.getPlayer = function(source)
        return wrapPlayer(ND:getPlayer(source), source)
    end

    Bridge.getPlayerData = function(source)
        return ND:getPlayer(source)
    end

    Bridge.getJob = function(source)
        local p = Bridge.getPlayer(source)
        return p and p.getJob() or nil
    end

    Bridge.getGang = function(source) return nil end

    Bridge.getIdentifier = function(source)
        local p = ND:getPlayer(source)
        return p and tostring(p.id) or ''
    end

    Bridge.getPlayerName = function(source)
        local p = ND:getPlayer(source)
        if not p then return GetPlayerName(source) or '' end
        return (p.firstname or '') .. ' ' .. (p.lastname or '')
    end

    Bridge.getMoney = function(source, account)
        local p = Bridge.getPlayer(source)
        return p and p.getMoney(account or 'cash') or 0
    end

    Bridge.addMoney = function(source, account, amount, reason)
        local p = Bridge.getPlayer(source)
        if not p then return false end
        return p.addMoney(account or 'cash', amount, reason)
    end

    Bridge.removeMoney = function(source, account, amount, reason)
        local p = Bridge.getPlayer(source)
        if not p then return false end
        return p.removeMoney(account or 'cash', amount, reason)
    end

    Bridge.setJob = function(source, job, grade)
        local p = Bridge.getPlayer(source)
        if p then p.setJob(job, grade) end
    end

    Bridge.getPlayers = function()
        local sources = {}
        for src in pairs(ND:getPlayers()) do
            sources[#sources + 1] = src
        end
        return sources
    end

-- ─── standalone ───────────────────────────────────────────────────────────────
else
    local function getLicense(source)
        for i = 0, GetNumPlayerIdentifiers(source) - 1 do
            local id = GetPlayerIdentifier(source, i)
            if id:find('license:') then return id end
        end
        return 'license:' .. tostring(source)
    end

    Bridge.getPlayer = function(source)
        return {
            source     = source,
            raw        = nil,
            identifier = getLicense(source),
            name       = GetPlayerName(source) or '',
            getJob     = function() return { name = 'unemployed', label = 'Unemployed', grade = 0, gradeLabel = '', isBoss = false, onDuty = true, salary = 0 } end,
            getGang    = function() return nil end,
            getMoney   = function() return 0 end,
            addMoney   = function() return false end,
            removeMoney = function() return false end,
            setMoney   = function() return false end,
            setJob     = function() end,
            getInventory = function() return {} end,
        }
    end

    Bridge.getPlayerData  = function(source) return {} end
    Bridge.getJob         = function(source) return { name = 'unemployed', label = 'Unemployed', grade = 0, gradeLabel = '', isBoss = false, onDuty = true, salary = 0 } end
    Bridge.getGang        = function(source) return nil end
    Bridge.getIdentifier  = function(source) return getLicense(source) end
    Bridge.getPlayerName  = function(source) return GetPlayerName(source) or '' end
    Bridge.getMoney       = function(source, account) return 0 end
    Bridge.addMoney       = function(source, account, amount, reason) return false end
    Bridge.removeMoney    = function(source, account, amount, reason) return false end
    Bridge.setJob         = function(source, job, grade) end
    Bridge.getPlayers     = function()
        local sources = {}
        for _, src in ipairs(GetPlayers()) do
            sources[#sources + 1] = tonumber(src)
        end
        return sources
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
--  EXTENDED FUNCTIONS  (appended after per-framework blocks)
--
--  Bridge.setGang(source, gang, grade)
--  Bridge.getPlayerByIdentifier(identifier)   → normalised player | nil
--
--  Bridge.getMetadata(source, key)            → any
--  Bridge.setMetadata(source, key, value)     → void
--
--  Bridge.getLicenses(source)                 → table
--  Bridge.hasLicense(source, license)         → bool
--  Bridge.addLicense(source, license)         → void
--  Bridge.removeLicense(source, license)      → void
-- ─────────────────────────────────────────────────────────────────────────────

-- ─── setGang ──────────────────────────────────────────────────────────────────
if Config.Framework == 'qbcore' then
    local _QBCore = exports['qb-core']:GetCoreObject()

    Bridge.setGang = function(source, gang, grade)
        local Player = _QBCore.Functions.GetPlayer(source)
        if Player then Player.Functions.SetGang(gang, grade or 0) end
    end

elseif Config.Framework == 'qbox' then
    local _QBX = exports.qbx_core

    Bridge.setGang = function(source, gang, grade)
        local Player = _QBX:GetPlayer(source)
        if Player then Player.Functions.SetGang(gang, grade or 0) end
    end

else
    -- ESX and ND_Core have no gang system
    Bridge.setGang = function() end
end

-- ─── getPlayerByIdentifier ────────────────────────────────────────────────────
if Config.Framework == 'qbcore' then
    local _QBCore2 = exports['qb-core']:GetCoreObject()

    Bridge.getPlayerByIdentifier = function(identifier)
        local Player = _QBCore2.Functions.GetPlayerByCitizenId(identifier)
        return Player and Bridge.getPlayer(Player.PlayerData.source) or nil
    end

elseif Config.Framework == 'qbox' then
    local _QBX2 = exports.qbx_core

    Bridge.getPlayerByIdentifier = function(identifier)
        local Player = _QBX2:GetPlayerByCitizenId(identifier)
        return Player and Bridge.getPlayer(Player.PlayerData.source) or nil
    end

elseif Config.Framework == 'esx' then
    local _ESX2 = exports['es_extended']:getSharedObject()

    Bridge.getPlayerByIdentifier = function(identifier)
        local xPlayer = _ESX2.GetPlayerFromIdentifier(identifier)
        return xPlayer and Bridge.getPlayer(xPlayer.source) or nil
    end

elseif Config.Framework == 'nd' then
    local _ND2 = exports['ND_Core']

    Bridge.getPlayerByIdentifier = function(identifier)
        for src, player in pairs(_ND2:getPlayers()) do
            if tostring(player.id) == tostring(identifier) then
                return Bridge.getPlayer(src)
            end
        end
        return nil
    end

else
    Bridge.getPlayerByIdentifier = function() return nil end
end

-- ─── Metadata ─────────────────────────────────────────────────────────────────
if Config.Framework == 'qbcore' then
    local _QBCoreMeta = exports['qb-core']:GetCoreObject()

    Bridge.getMetadata = function(source, key)
        local Player = _QBCoreMeta.Functions.GetPlayer(source)
        return Player and Player.Functions.GetMetaData(key) or nil
    end

    Bridge.setMetadata = function(source, key, value)
        local Player = _QBCoreMeta.Functions.GetPlayer(source)
        if Player then Player.Functions.SetMetaData(key, value) end
    end

elseif Config.Framework == 'qbox' then
    local _QBXMeta = exports.qbx_core

    Bridge.getMetadata = function(source, key)
        local Player = _QBXMeta:GetPlayer(source)
        return Player and Player.Functions.GetMetaData(key) or nil
    end

    Bridge.setMetadata = function(source, key, value)
        local Player = _QBXMeta:GetPlayer(source)
        if Player then Player.Functions.SetMetaData(key, value) end
    end

elseif Config.Framework == 'esx' then
    -- ESX has no native metadata; use FiveM statebags as a universal store.
    Bridge.getMetadata = function(source, key)
        return Player(source).state[key]
    end

    Bridge.setMetadata = function(source, key, value)
        Player(source).state:set(key, value, true)
    end

elseif Config.Framework == 'nd' then
    local _NDMeta = exports['ND_Core']

    Bridge.getMetadata = function(source, key)
        local p = _NDMeta:getPlayer(source)
        return p and p[key] or nil
    end

    Bridge.setMetadata = function(source, key, value)
        _NDMeta:setPlayerData(source, key, value)
    end

else
    Bridge.getMetadata = function() return nil end
    Bridge.setMetadata = function() end
end

-- ─── Licenses ─────────────────────────────────────────────────────────────────
if Config.Framework == 'qbcore' then
    local _QBCoreLic = exports['qb-core']:GetCoreObject()

    Bridge.getLicenses = function(source)
        local Player = _QBCoreLic.Functions.GetPlayer(source)
        return Player and Player.Functions.GetMetaData('licences') or {}
    end

    Bridge.hasLicense = function(source, license)
        local lics = Bridge.getLicenses(source)
        return lics[license] == true
    end

    Bridge.addLicense = function(source, license)
        local Player = _QBCoreLic.Functions.GetPlayer(source)
        if Player then Player.Functions.AddLicence(license) end
    end

    Bridge.removeLicense = function(source, license)
        local Player = _QBCoreLic.Functions.GetPlayer(source)
        if Player then Player.Functions.RemoveLicence(license) end
    end

elseif Config.Framework == 'qbox' then
    local _QBXLic = exports.qbx_core

    Bridge.getLicenses = function(source)
        local Player = _QBXLic:GetPlayer(source)
        return Player and Player.Functions.GetMetaData('licences') or {}
    end

    Bridge.hasLicense = function(source, license)
        local lics = Bridge.getLicenses(source)
        return lics[license] == true
    end

    Bridge.addLicense = function(source, license)
        local Player = _QBXLic:GetPlayer(source)
        if Player then Player.Functions.AddLicence(license) end
    end

    Bridge.removeLicense = function(source, license)
        local Player = _QBXLic:GetPlayer(source)
        if Player then Player.Functions.RemoveLicence(license) end
    end

elseif Config.Framework == 'esx' then
    local _ESXLic = exports['es_extended']:getSharedObject()

    Bridge.getLicenses = function(source)
        local xPlayer = _ESXLic.GetPlayerFromId(source)
        return xPlayer and xPlayer.getLicences() or {}
    end

    Bridge.hasLicense = function(source, license)
        for _, lic in ipairs(Bridge.getLicenses(source)) do
            if lic.type == license then return true end
        end
        return false
    end

    Bridge.addLicense = function(source, license)
        local xPlayer = _ESXLic.GetPlayerFromId(source)
        if xPlayer then xPlayer.addLicence(license, license) end
    end

    Bridge.removeLicense = function(source, license)
        local xPlayer = _ESXLic.GetPlayerFromId(source)
        if xPlayer then xPlayer.removeLicence(license) end
    end

else
    -- ND_Core and standalone have no license system
    Bridge.getLicenses   = function() return {} end
    Bridge.hasLicense    = function() return false end
    Bridge.addLicense    = function() end
    Bridge.removeLicense = function() end
end

-- ─────────────────────────────────────────────────────────────────────────────
--  OFFLINE MONEY
--
--  Reads and writes a wallet belonging to a character who is not connected,
--  addressed by identifier instead of by source. Needed by any script that has
--  to pay or charge a player who happens to be offline — bank transfers,
--  invoices, payouts.
--
--  Bridge.getOfflineMoney(identifier, account)                  → number
--  Bridge.addOfflineMoney(identifier, account, amount, reason)  → bool
--  Bridge.removeOfflineMoney(identifier, account, amount, reason) → bool
--
--  `account` is a canonical name ('cash', 'bank', 'black') and is mapped the
--  same way as the online functions above.
--
--  Not every framework can do this. Where it is unsupported the functions
--  return safe values (0 / false) and warn once, so callers can fall back
--  instead of silently losing money.
-- ─────────────────────────────────────────────────────────────────────────────

if Config.Framework == 'qbox' then
    local _QBXOffline = exports.qbx_core

    -- qbx_core's money functions accept a citizenid and handle the offline case
    -- themselves, saving straight to storage.
    Bridge.getOfflineMoney = function(identifier, account)
        if not identifier then return 0 end

        local amount = _QBXOffline:GetMoney(identifier, mapAccount(account or 'bank'))

        return type(amount) == 'number' and amount or 0
    end

    Bridge.addOfflineMoney = function(identifier, account, amount, reason)
        if not identifier or not amount or amount <= 0 then return false end

        return _QBXOffline:AddMoney(identifier, mapAccount(account or 'bank'), amount, reason or 'dg-bridge') == true
    end

    Bridge.removeOfflineMoney = function(identifier, account, amount, reason)
        if not identifier or not amount or amount <= 0 then return false end

        return _QBXOffline:RemoveMoney(identifier, mapAccount(account or 'bank'), amount, reason or 'dg-bridge') == true
    end

elseif Config.Framework == 'qbcore' then
    local _QBCoreOffline = exports['qb-core']:GetCoreObject()

    local function offlinePlayer(identifier)
        local ok, player = pcall(_QBCoreOffline.Functions.GetOfflinePlayerByCitizenId, identifier)
        return ok and player or nil
    end

    Bridge.getOfflineMoney = function(identifier, account)
        local player = offlinePlayer(identifier)
        if not player then return 0 end

        return player.PlayerData.money[mapAccount(account or 'bank')] or 0
    end

    Bridge.addOfflineMoney = function(identifier, account, amount, reason)
        if not amount or amount <= 0 then return false end

        local player = offlinePlayer(identifier)
        if not player then return false end

        local ok = pcall(player.Functions.AddMoney, mapAccount(account or 'bank'), amount, reason or 'dg-bridge')

        return ok
    end

    Bridge.removeOfflineMoney = function(identifier, account, amount, reason)
        if not amount or amount <= 0 then return false end

        local player = offlinePlayer(identifier)
        if not player then return false end

        local wallet = mapAccount(account or 'bank')
        if (player.PlayerData.money[wallet] or 0) < amount then return false end

        local ok = pcall(player.Functions.RemoveMoney, wallet, amount, reason or 'dg-bridge')

        return ok
    end

else
    -- ESX, ND_Core and standalone have no supported offline wallet API.
    local warned = false

    local function warnOnce()
        if warned then return end
        warned = true
        print('^3[dg-bridge] offline money is not supported for Config.Framework = "'
            .. tostring(Config.Framework) .. '" — callers will fall back.^0')
    end

    Bridge.getOfflineMoney    = function() warnOnce() return 0 end
    Bridge.addOfflineMoney    = function() warnOnce() return false end
    Bridge.removeOfflineMoney = function() warnOnce() return false end
end

-- ─────────────────────────────────────────────────────────────────────────────
--  JOB AND GANG LISTS  (pickers in admin tools)
--
--  Bridge.getJobs()  → { [name] = { label = string, grades = { [grade] = label } } }
--  Bridge.getGangs() → same; {} where the framework has no gangs
--
--  Every framework keys and names grades a little differently; these return
--  one shape. Never throws: a framework that cannot list them returns {}.
-- ─────────────────────────────────────────────────────────────────────────────

---@param grades any
---@return table<integer, string>
local function gradeLabels(grades)
    local out = {}

    for key, grade in pairs(type(grades) == 'table' and grades or {}) do
        local level = tonumber(key) or (type(grade) == 'table' and tonumber(grade.grade or grade.level)) or nil

        if level then
            local label = type(grade) == 'table' and (grade.label or grade.name) or grade
            out[level] = tostring(label or level)
        end
    end

    return out
end

---@param groups any
---@return table<string, { label: string, grades: table<integer, string> }>
local function groupTable(groups)
    local out = {}

    for name, group in pairs(type(groups) == 'table' and groups or {}) do
        if type(name) == 'string' and type(group) == 'table' then
            out[name] = { label = tostring(group.label or name), grades = gradeLabels(group.grades) }
        end
    end

    return out
end

---@param fn function
---@return table
local function safeGroups(fn)
    local ok, result = pcall(fn)
    return ok and groupTable(result) or {}
end

if Config.Framework == 'qbox' then
    Bridge.getJobs = function() return safeGroups(function() return exports.qbx_core:GetJobs() end) end
    Bridge.getGangs = function() return safeGroups(function() return exports.qbx_core:GetGangs() end) end

elseif Config.Framework == 'qbcore' then
    local _QBCoreLists = exports['qb-core']:GetCoreObject()

    Bridge.getJobs = function() return safeGroups(function() return _QBCoreLists.Shared.Jobs end) end
    Bridge.getGangs = function() return safeGroups(function() return _QBCoreLists.Shared.Gangs end) end

elseif Config.Framework == 'esx' then
    local _ESXLists = exports['es_extended']:getSharedObject()

    Bridge.getJobs = function() return safeGroups(function() return _ESXLists.GetJobs() end) end
    Bridge.getGangs = function() return {} end

else
    -- ND_Core and standalone: no list to read.
    Bridge.getJobs = function() return {} end
    Bridge.getGangs = function() return {} end
end

--[[
    DUTY, OFFLINE JOBS, JOB COUNTS AND PLAYER EVENTS

    Bridge.setDuty(source, onDuty)               → bool   false where the framework has no duty
    Bridge.setOfflineJob(identifier, job, grade) → bool   works for online players too
    Bridge.getJobCount(jobs, onDutyOnly)         → number jobs: name or list of names

    Server events (TriggerEvent, local to the server: listen with
    AddEventHandler, never RegisterNetEvent):
        dg-bridge:server:playerLoaded   (source)
        dg-bridge:server:playerUnloaded (source)      logout, character switch or drop
        dg-bridge:server:jobUpdated     (source, job) job = Bridge.getJob(source),
                                                      also fired when duty changes
]]

local warnedFor = {}

local function warnOnce(what)
    if warnedFor[what] then return end
    warnedFor[what] = true
    print(('^3[dg-bridge] %s is not supported for Config.Framework = "%s" — it returns false.^0')
        :format(what, tostring(Config.Framework)))
end

-- Duty

if Config.Framework == 'qbox' then
    local _QBXDuty = exports.qbx_core

    Bridge.setDuty = function(source, onDuty)
        if not _QBXDuty:GetPlayer(source) then return false end
        -- Fires QBCore:Server:SetDuty / QBCore:Client:SetDuty itself.
        _QBXDuty:SetJobDuty(source, onDuty == true)
        return true
    end

elseif Config.Framework == 'qbcore' then
    local _QBCoreDuty = exports['qb-core']:GetCoreObject()

    Bridge.setDuty = function(source, onDuty)
        local Player = _QBCoreDuty.Functions.GetPlayer(source)
        if not Player then return false end

        onDuty = onDuty == true
        Player.Functions.SetJobDuty(onDuty)
        -- Same events qb-core's own duty toggle sends.
        TriggerEvent('QBCore:Server:SetDuty', source, onDuty)
        TriggerClientEvent('QBCore:Client:SetDuty', source, onDuty)
        return true
    end

else
    -- ESX and ND_Core have no duty state (Bridge.getJob reports onDuty = true).
    Bridge.setDuty = function()
        warnOnce('Bridge.setDuty')
        return false
    end
end

-- Offline jobs

if Config.Framework == 'qbox' then
    local _QBXJob = exports.qbx_core

    Bridge.setOfflineJob = function(identifier, job, grade)
        if type(identifier) ~= 'string' or identifier == '' or type(job) ~= 'string' then return false end

        -- qbx_core resolves a citizenid to the loaded or the offline player
        -- and saves the offline one itself.
        local ok, success = pcall(_QBXJob.SetJob, _QBXJob, identifier, job, tonumber(grade) or 0)
        return ok and success == true
    end

elseif Config.Framework == 'qbcore' then
    local _QBCoreJob = exports['qb-core']:GetCoreObject()

    Bridge.setOfflineJob = function(identifier, job, grade)
        if type(identifier) ~= 'string' or identifier == '' or type(job) ~= 'string' then return false end

        local online = Bridge.getPlayerByIdentifier(identifier)
        if online then
            Bridge.setJob(online.source, job, grade)
            return true
        end

        local found, player = pcall(_QBCoreJob.Functions.GetOfflinePlayerByCitizenId, identifier)
        if not found or not player then return false end

        local set = pcall(player.Functions.SetJob, job, tonumber(grade) or 0)
        if not set then return false end

        return (pcall(player.Functions.Save))
    end

elseif Config.Framework == 'esx' then
    Bridge.setOfflineJob = function(identifier, job, grade)
        if type(identifier) ~= 'string' or identifier == '' or type(job) ~= 'string' then return false end

        local online = Bridge.getPlayerByIdentifier(identifier)
        if online then
            Bridge.setJob(online.source, job, grade)
            return true
        end

        -- BridgeQuery is defined in bridge/server/vehicles.lua (loaded later,
        -- read at call time).
        if not BridgeQuery then return false end

        local changed = BridgeQuery('update', 'UPDATE `users` SET `job` = ?, `job_grade` = ? WHERE `identifier` = ?',
            { job, tonumber(grade) or 0, identifier })
        return (tonumber(changed) or 0) > 0
    end

else
    Bridge.setOfflineJob = function(identifier, job, grade)
        local online = Bridge.getPlayerByIdentifier(identifier)
        if online then
            Bridge.setJob(online.source, job, grade)
            return true
        end

        warnOnce('Bridge.setOfflineJob (offline players)')
        return false
    end
end

-- Job counts

Bridge.getJobCount = function(jobs, onDutyOnly)
    local wanted = {}
    if type(jobs) == 'table' then
        for _, name in ipairs(jobs) do wanted[name] = true end
    elseif type(jobs) == 'string' then
        wanted[jobs] = true
    else
        return 0
    end

    local count = 0
    for _, src in ipairs(Bridge.getPlayers()) do
        local job = Bridge.getJob(tonumber(src) or src)
        if job and wanted[job.name] and (not onDutyOnly or job.onDuty) then count = count + 1 end
    end

    return count
end

-- Player events

local loadedPlayers = {}

local function playerLoaded(source)
    source = tonumber(source)
    if not source or source <= 0 then return end

    loadedPlayers[source] = true
    TriggerEvent('dg-bridge:server:playerLoaded', source)
end

local function playerUnloaded(source)
    source = tonumber(source)
    if not source or not loadedPlayers[source] then return end

    loadedPlayers[source] = nil
    TriggerEvent('dg-bridge:server:playerUnloaded', source)
end

local function jobUpdated(source)
    source = tonumber(source)
    if not source or source <= 0 then return end

    TriggerEvent('dg-bridge:server:jobUpdated', source, Bridge.getJob(source))
end

if Config.Framework == 'qbox' or Config.Framework == 'qbcore' then
    AddEventHandler('QBCore:Server:PlayerLoaded', function(Player)
        playerLoaded(Player and Player.PlayerData and Player.PlayerData.source)
    end)

    AddEventHandler('QBCore:Server:OnPlayerUnload', playerUnloaded)
    AddEventHandler('QBCore:Server:OnJobUpdate', jobUpdated)
    AddEventHandler('QBCore:Server:SetDuty', jobUpdated)

elseif Config.Framework == 'esx' then
    AddEventHandler('esx:playerLoaded', playerLoaded)
    AddEventHandler('esx:playerLogout', playerUnloaded)
    AddEventHandler('esx:setJob', jobUpdated)

elseif Config.Framework == 'nd' then
    AddEventHandler('ND:characterLoaded', function(character)
        playerLoaded(character and character.source)
    end)

    AddEventHandler('ND:characterUnloaded', playerUnloaded)

    AddEventHandler('ND:updateCharacter', function(character)
        jobUpdated(character and character.source)
    end)

else
    -- Standalone: the identifier is the license, so joining is loading.
    AddEventHandler('playerJoining', function()
        playerLoaded(source)
    end)
end

-- Every framework: a drop always ends with playerUnloaded (once).
AddEventHandler('playerDropped', function()
    playerUnloaded(source)
end)

-- Players already in game when the bridge (re)starts count as loaded, so their
-- drop still produces playerUnloaded.
CreateThread(function()
    for _, src in ipairs(Bridge.getPlayers()) do
        local id = tonumber(src)
        if id then loadedPlayers[id] = true end
    end
end)
