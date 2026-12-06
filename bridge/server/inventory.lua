--[[
    bridge/server/inventory.lua

    Bridge.hasItem(source, item, count)                       → bool
    Bridge.getItemCount(source, item)                         → number
    Bridge.getItem(source, item)                              → item table | nil
    Bridge.getInventory(source)                               → table
    Bridge.addItem(source, item, count, metadata, slot)       → bool
    Bridge.removeItem(source, item, count, metadata, slot)    → bool
    Bridge.clearInventory(source)                             → void
    Bridge.registerUsableItem(item, cb)                       → void   cb(source, itemData?)
    Bridge.openInventory(source)                              → void
    Bridge.openInventoryFor(source, targetSource)             → void
    Bridge.getItemList()                                      → { [name] = label }  every item the inventory knows

    registerUsableItem on ox_inventory / dg_inventory registers with the
    framework (Config.Framework: qbox → qbx_core CreateUseableItem, qbcore →
    QBCore.Functions.CreateUseableItem, esx → ESX.RegisterUsableItem), which
    the inventory calls for items whose definition declares no consume, client
    or server behaviour. An item with `server = { export = 'res.fn' }` calls
    that export instead and never reaches cb. If registering fails (the core
    is not running, or nd / standalone has no registry) a warning is printed;
    it never throws.
]]

-- ─── ox_inventory / dg_inventory ─────────────────────────────────────────────
-- dg_inventory is a fork of ox_inventory with the same API, so both share one
-- implementation and only the resource name differs.
if Config.Inventory == 'ox_inventory' or Config.Inventory == 'dg_inventory' then
    local inventory = exports[Config.Inventory]

    Bridge.hasItem = function(source, item, count)
        count = count or 1
        local result = inventory:Search(source, 'count', item)
        return (result or 0) >= count
    end

    Bridge.getItemCount = function(source, item)
        return inventory:Search(source, 'count', item) or 0
    end

    Bridge.getItem = function(source, item)
        local result = inventory:Search(source, 'slots', item)
        return result and result[1] or nil
    end

    Bridge.getInventory = function(source)
        return inventory:GetInventoryItems(source) or {}
    end

    Bridge.addItem = function(source, item, count, metadata, slot)
        return inventory:AddItem(source, item, count or 1, metadata, slot) ~= false
    end

    Bridge.removeItem = function(source, item, count, metadata, slot)
        return inventory:RemoveItem(source, item, count or 1, metadata, slot) ~= false
    end

    Bridge.clearInventory = function(source)
        inventory:ClearInventory(source)
    end

    -- Neither inventory has a usable-item registry of its own. Using an item
    -- whose definition declares no consume / client / server behaviour hands
    -- it to the framework's registry, so that is where it is registered.
    -- Items with `server = { export = 'resource.fn' }` call that export
    -- instead and never reach this callback.
    Bridge.registerUsableItem = function(item, cb)
        local ok, err = pcall(function()
            if Config.Framework == 'qbox' then
                exports.qbx_core:CreateUseableItem(item, function(source, itemData)
                    cb(source, itemData)
                end)
            elseif Config.Framework == 'qbcore' then
                exports['qb-core']:GetCoreObject().Functions.CreateUseableItem(item, function(source, itemData)
                    cb(source, itemData)
                end)
            elseif Config.Framework == 'esx' then
                exports['es_extended']:getSharedObject().RegisterUsableItem(item, function(source, _, itemData)
                    cb(source, itemData)
                end)
            else
                error(('Config.Framework "%s" has no usable-item registry'):format(tostring(Config.Framework)), 0)
            end
        end)

        if not ok then
            print(('^3[dg-bridge] could not register usable item "%s": %s. Give it server = { export = \'<resource>.<function>\' } in its %s item definition instead.^0')
                :format(tostring(item), tostring(err), Config.Inventory))
        end
    end

    Bridge.openInventory = function(source)
        TriggerClientEvent(Config.Inventory .. ':openInventory', source)
    end

    Bridge.openInventoryFor = function(source, targetSource)
        inventory:OpenInventory(source, { type = 'player', id = targetSource })
    end

-- ─── qb-inventory ─────────────────────────────────────────────────────────────
elseif Config.Inventory == 'qb-inventory' then
    local QBCore = exports['qb-core']:GetCoreObject()

    Bridge.hasItem = function(source, item, count)
        count = count or 1
        local Player = QBCore.Functions.GetPlayer(source)
        if not Player then return false end
        local inv = Player.Functions.GetItemByName(item)
        return inv ~= nil and inv.amount >= count
    end

    Bridge.getItemCount = function(source, item)
        local Player = QBCore.Functions.GetPlayer(source)
        if not Player then return 0 end
        local inv = Player.Functions.GetItemByName(item)
        return inv and inv.amount or 0
    end

    Bridge.getItem = function(source, item)
        local Player = QBCore.Functions.GetPlayer(source)
        if not Player then return nil end
        return Player.Functions.GetItemByName(item)
    end

    Bridge.getInventory = function(source)
        local Player = QBCore.Functions.GetPlayer(source)
        return Player and Player.PlayerData.items or {}
    end

    Bridge.addItem = function(source, item, count, metadata, slot)
        local Player = QBCore.Functions.GetPlayer(source)
        if not Player then return false end
        return Player.Functions.AddItem(item, count or 1, slot, metadata) ~= false
    end

    Bridge.removeItem = function(source, item, count, metadata, slot)
        local Player = QBCore.Functions.GetPlayer(source)
        if not Player then return false end
        return Player.Functions.RemoveItem(item, count or 1, slot) ~= false
    end

    Bridge.clearInventory = function(source)
        local Player = QBCore.Functions.GetPlayer(source)
        if Player then Player.Functions.ClearInventory() end
    end

    Bridge.registerUsableItem = function(item, cb)
        QBCore.Functions.CreateUseableItem(item, function(source, itemData)
            cb(source, itemData)
        end)
    end

    Bridge.openInventory = function(source)
        TriggerClientEvent('inventory:client:SetCurrentInventory', source, 'player', source)
    end

    Bridge.openInventoryFor = function(source, targetSource)
        TriggerClientEvent('inventory:client:SetCurrentInventory', source, 'player', targetSource)
    end

-- ─── ps-inventory ─────────────────────────────────────────────────────────────
elseif Config.Inventory == 'ps-inventory' then
    local QBCore = exports['qb-core']:GetCoreObject()

    Bridge.hasItem = function(source, item, count)
        count = count or 1
        local Player = QBCore.Functions.GetPlayer(source)
        if not Player then return false end
        local inv = Player.Functions.GetItemByName(item)
        return inv ~= nil and inv.amount >= count
    end

    Bridge.getItemCount = function(source, item)
        local Player = QBCore.Functions.GetPlayer(source)
        if not Player then return 0 end
        local inv = Player.Functions.GetItemByName(item)
        return inv and inv.amount or 0
    end

    Bridge.getItem = function(source, item)
        local Player = QBCore.Functions.GetPlayer(source)
        if not Player then return nil end
        return Player.Functions.GetItemByName(item)
    end

    Bridge.getInventory = function(source)
        local Player = QBCore.Functions.GetPlayer(source)
        return Player and Player.PlayerData.items or {}
    end

    Bridge.addItem = function(source, item, count, metadata, slot)
        return exports['ps-inventory']:AddItem(source, item, count or 1, slot, metadata) ~= false
    end

    Bridge.removeItem = function(source, item, count, metadata, slot)
        return exports['ps-inventory']:RemoveItem(source, item, count or 1, slot, metadata) ~= false
    end

    Bridge.clearInventory = function(source)
        exports['ps-inventory']:ClearInventory(source)
    end

    Bridge.registerUsableItem = function(item, cb)
        exports['ps-inventory']:CreateUsableItem(item, function(source, itemData)
            cb(source, itemData)
        end)
    end

    Bridge.openInventory = function(source)
        TriggerClientEvent('ps-inventory:client:openInventory', source)
    end

    Bridge.openInventoryFor = function(source, targetSource)
        TriggerClientEvent('ps-inventory:client:openInventory', source, targetSource)
    end

-- ─── codem-inventory ──────────────────────────────────────────────────────────
elseif Config.Inventory == 'codem-inventory' then
    Bridge.hasItem = function(source, item, count)
        count = count or 1
        return (exports['codem-inventory']:GetItemCount(source, item) or 0) >= count
    end

    Bridge.getItemCount = function(source, item)
        return exports['codem-inventory']:GetItemCount(source, item) or 0
    end

    Bridge.getItem = function(source, item)
        return exports['codem-inventory']:GetItemsByName(source, item)
    end

    Bridge.getInventory = function(source)
        return exports['codem-inventory']:GetInventory(source) or {}
    end

    Bridge.addItem = function(source, item, count, metadata, slot)
        return exports['codem-inventory']:AddItem(source, item, count or 1, metadata) ~= false
    end

    Bridge.removeItem = function(source, item, count, metadata, slot)
        return exports['codem-inventory']:RemoveItem(source, item, count or 1) ~= false
    end

    Bridge.clearInventory = function(source)
        exports['codem-inventory']:ClearInventory(source)
    end

    Bridge.registerUsableItem = function(item, cb)
        exports['codem-inventory']:registerUsableItem(item, function(source, itemData)
            cb(source, itemData)
        end)
    end

    Bridge.openInventory = function(source)
        TriggerClientEvent('inventory:client:openInventory', source)
    end

    Bridge.openInventoryFor = function(source, targetSource)
        TriggerClientEvent('inventory:client:openInventory', source, targetSource)
    end

-- ─── origen_inventory ─────────────────────────────────────────────────────────
elseif Config.Inventory == 'origen_inventory' then
    Bridge.hasItem = function(source, item, count)
        count = count or 1
        return (exports['origen_inventory']:GetItemCount(source, item) or 0) >= count
    end

    Bridge.getItemCount = function(source, item)
        return exports['origen_inventory']:GetItemCount(source, item) or 0
    end

    Bridge.getItem = function(source, item)
        return exports['origen_inventory']:GetItemByName(source, item)
    end

    Bridge.getInventory = function(source)
        return exports['origen_inventory']:GetInventory(source) or {}
    end

    Bridge.addItem = function(source, item, count, metadata, slot)
        return exports['origen_inventory']:AddItem(source, item, count or 1, metadata, slot) ~= false
    end

    Bridge.removeItem = function(source, item, count, metadata, slot)
        return exports['origen_inventory']:RemoveItem(source, item, count or 1, metadata, slot) ~= false
    end

    Bridge.clearInventory = function(source)
        exports['origen_inventory']:ClearInventory(source)
    end

    Bridge.registerUsableItem = function(item, cb)
        exports['origen_inventory']:CreateUsableItem(item, function(source, itemData)
            cb(source, itemData)
        end)
    end

    Bridge.openInventory = function(source)
        TriggerClientEvent('origen_inventory:openInventory', source)
    end

    Bridge.openInventoryFor = function(source, targetSource)
        TriggerClientEvent('origen_inventory:openInventory', source, targetSource)
    end

-- ─── esx default ──────────────────────────────────────────────────────────────
elseif Config.Inventory == 'esx' then
    local ESX = exports['es_extended']:getSharedObject()

    Bridge.hasItem = function(source, item, count)
        count = count or 1
        local xPlayer = ESX.GetPlayerFromId(source)
        if not xPlayer then return false end
        local inv = xPlayer.getInventoryItem(item)
        return inv ~= nil and inv.count >= count
    end

    Bridge.getItemCount = function(source, item)
        local xPlayer = ESX.GetPlayerFromId(source)
        if not xPlayer then return 0 end
        local inv = xPlayer.getInventoryItem(item)
        return inv and inv.count or 0
    end

    Bridge.getItem = function(source, item)
        local xPlayer = ESX.GetPlayerFromId(source)
        if not xPlayer then return nil end
        return xPlayer.getInventoryItem(item)
    end

    Bridge.getInventory = function(source)
        local xPlayer = ESX.GetPlayerFromId(source)
        return xPlayer and xPlayer.inventory or {}
    end

    Bridge.addItem = function(source, item, count, metadata, slot)
        local xPlayer = ESX.GetPlayerFromId(source)
        if not xPlayer then return false end
        xPlayer.addInventoryItem(item, count or 1)
        return true
    end

    Bridge.removeItem = function(source, item, count, metadata, slot)
        local xPlayer = ESX.GetPlayerFromId(source)
        if not xPlayer then return false end
        xPlayer.removeInventoryItem(item, count or 1)
        return true
    end

    Bridge.clearInventory = function(source)
        local xPlayer = ESX.GetPlayerFromId(source)
        if xPlayer then xPlayer.clearInventory() end
    end

    Bridge.registerUsableItem = function(item, cb)
        ESX.RegisterUsableItem(item, function(source, itemName, itemData)
            cb(source, itemData)
        end)
    end

    Bridge.openInventory = function(source)
        TriggerClientEvent('esx_inventoryhud:openInventory', source)
    end

    Bridge.openInventoryFor = function(source, targetSource) end

-- ─── standalone ───────────────────────────────────────────────────────────────
else
    Bridge.hasItem           = function(source, item, count) return false end
    Bridge.getItemCount      = function(source, item) return 0 end
    Bridge.getItem           = function(source, item) return nil end
    Bridge.getInventory      = function(source) return {} end
    Bridge.addItem           = function(source, item, count, metadata, slot) return false end
    Bridge.removeItem        = function(source, item, count, metadata, slot) return false end
    Bridge.clearInventory    = function(source) end
    Bridge.registerUsableItem = function(item, cb) end
    Bridge.openInventory     = function(source) end
    Bridge.openInventoryFor  = function(source, targetSource) end
end

-- ─────────────────────────────────────────────────────────────────────────────
--  ITEM DEFINITIONS
--
--  Bridge.getItemInfo(item)                  → { name, label, weight, description, image } | nil
--  Bridge.canCarryItem(source, item, count, metadata) → bool
--
--  `image` is a full nui:// URL the UI can use directly.
-- ─────────────────────────────────────────────────────────────────────────────

local function imageUrl(resource, item, custom)
    if type(custom) == 'string' and custom ~= '' then
        if custom:match('^[%w]+://') then return custom end
        return ('nui://%s/web/images/%s'):format(resource, custom)
    end
    return ('nui://%s/web/images/%s.png'):format(resource, item)
end

if Config.Inventory == 'ox_inventory' or Config.Inventory == 'dg_inventory' then
    local inventory = exports[Config.Inventory]
    local imagePath = GetConvar('inventory:imagepath', ('nui://%s/web/images'):format(Config.Inventory))

    Bridge.getItemInfo = function(item)
        local data = inventory:Items(item)
        if not data then return nil end

        local image = data.client and data.client.image
        if type(image) ~= 'string' or image == '' then
            image = ('%s/%s.png'):format(imagePath, item)
        elseif not image:match('^[%w]+://') then
            image = ('%s/%s'):format(imagePath, image)
        end

        return {
            name        = item,
            label       = data.label or item,
            weight      = data.weight or 0,
            description = data.description,
            image       = image,
        }
    end

    Bridge.canCarryItem = function(source, item, count, metadata)
        return inventory:CanCarryItem(source, item, count or 1, metadata) == true
    end

elseif Config.Inventory == 'qb-inventory' or Config.Inventory == 'ps-inventory' then
    local QBCore = exports['qb-core']:GetCoreObject()
    local resource = Config.Inventory

    Bridge.getItemInfo = function(item)
        local data = QBCore.Shared.Items[item]
        if not data then return nil end

        return {
            name        = item,
            label       = data.label or item,
            weight      = data.weight or 0,
            description = data.description,
            image       = imageUrl(resource == 'ps-inventory' and 'ps-inventory' or 'qb-inventory', item, data.image),
        }
    end

    Bridge.canCarryItem = function(source, item, count)
        local ok, result = pcall(function()
            return exports[resource]:CanAddItem(source, item, count or 1)
        end)
        if not ok then return true end
        return result ~= false
    end

elseif Config.Inventory == 'esx' then
    local ESX = exports['es_extended']:getSharedObject()

    Bridge.getItemInfo = function(item)
        local label = ESX.GetItemLabel(item)
        if not label then return nil end

        return { name = item, label = label, weight = 0, image = imageUrl('esx_inventoryhud', item) }
    end

    Bridge.canCarryItem = function(source, item, count)
        local xPlayer = ESX.GetPlayerFromId(source)
        if not xPlayer then return false end
        return xPlayer.canCarryItem(item, count or 1)
    end

else
    -- codem / origen / standalone: no reliable definition lookup, so callers
    -- fall back to their own config.
    Bridge.getItemInfo  = function() return nil end
    Bridge.canCarryItem = function() return true end
end

-- ─────────────────────────────────────────────────────────────────────────────
--  ITEM METADATA
--
--  Bridge.getItemMetadata(source, slot)            → table | nil
--  Bridge.setItemMetadata(source, slot, metadata)  → bool
--
--  setItemMetadata MERGES into what the slot already has; set a key to false
--  to clear it. ox_inventory calls it `metadata`, qb-inventory
--  and ps-inventory `info` — both are read and written here, so callers never
--  need to know which.
--
--  Inventories without per-item data (esx default, standalone) return nil /
--  false.
-- ─────────────────────────────────────────────────────────────────────────────

local function merge(into, patch)
    for key, value in pairs(patch) do
        if value == false then into[key] = nil else into[key] = value end
    end
    return into
end

if Config.Inventory == 'ox_inventory' or Config.Inventory == 'dg_inventory' then
    local inventory = exports[Config.Inventory]

    Bridge.getItemMetadata = function(source, slot)
        local item = inventory:GetSlot(source, slot)
        return item and item.metadata or nil
    end

    Bridge.setItemMetadata = function(source, slot, metadata)
        local item = inventory:GetSlot(source, slot)
        if not item then return false end

        inventory:SetMetadata(source, slot, merge(item.metadata or {}, metadata))
        return true
    end

elseif Config.Inventory == 'qb-inventory' or Config.Inventory == 'ps-inventory' then
    local QBCore = exports['qb-core']:GetCoreObject()

    Bridge.getItemMetadata = function(source, slot)
        local Player = QBCore.Functions.GetPlayer(source)
        local item = Player and Player.PlayerData.items[slot]
        return item and item.info or nil
    end

    Bridge.setItemMetadata = function(source, slot, metadata)
        local Player = QBCore.Functions.GetPlayer(source)
        if not Player then return false end

        local items = Player.PlayerData.items
        local item = items[slot]
        if not item then return false end

        item.info = merge(type(item.info) == 'table' and item.info or {}, metadata)
        Player.Functions.SetPlayerData('items', items)
        return true
    end

else
    local warned = false

    Bridge.getItemMetadata = function() return nil end

    Bridge.setItemMetadata = function()
        if not warned then
            warned = true
            print('^3[dg-bridge] Bridge.setItemMetadata is not supported for Config.Inventory = "'
                .. tostring(Config.Inventory) .. '".^0')
        end
        return false
    end
end

-- ─── Item list (pickers in admin tools) ─────────────────────────────────────
-- Never throws: an inventory that cannot list its items returns {}.

---@param items any
---@return table<string, string>
local function itemLabels(items)
    local out = {}

    for name, item in pairs(type(items) == 'table' and items or {}) do
        if type(name) == 'string' then
            out[name] = type(item) == 'table' and tostring(item.label or name) or name
        end
    end

    return out
end

if Config.Inventory == 'ox_inventory' or Config.Inventory == 'dg_inventory' then
    Bridge.getItemList = function()
        local ok, items = pcall(function() return exports[Config.Inventory]:Items() end)
        return ok and itemLabels(items) or {}
    end

else
    -- qb-style inventories keep their items in the core's shared list.
    Bridge.getItemList = function()
        if GetResourceState('qb-core') ~= 'started' then return {} end

        local ok, items = pcall(function() return exports['qb-core']:GetCoreObject().Shared.Items end)
        return ok and itemLabels(items) or {}
    end
end
