--[[
    bridge/server/stash.lua

    Named storage (stashes) a resource owns and opens for players after its
    own access check, across inventory systems.

    Bridge.registerStash(id, label, slots, weight, owner) → bool
        Creates the stash, or updates its size and label. Safe to call again on
        every start. `owner` = nil (shared) | true (one per player) | string
        (one per identifier), as ox_inventory treats it.
    Bridge.openStash(source, id)                          → bool
        Opens a registered stash for one player. The caller has already
        decided that this player may open it.
    Bridge.guardStashes(pattern, check)                   → id | true | false
        Refuses opening any stash whose id matches the Lua pattern unless
        check(source, id) returns true. Stops clients from opening a stash by
        id through the inventory's own events (server opens pass through the
        same check). Returns a guard id to remove later, true when nothing needs
        guarding, false when the inventory cannot do it (then the stash's own
        owner/groups settings are the only protection).
    Bridge.unguardStashes(id)                             → void
        Removes a guard. Call it when the resource that added it stops: the
        hook belongs to dg-bridge and would otherwise outlive the callback.

    Supported Config.Inventory values: 'ox_inventory', 'dg_inventory',
    'qb-inventory' (2.x export API). Others print one warning and return false.
]]

local warned = {}

---@param fn string
local function unsupported(fn)
    if warned[fn] then return false end
    warned[fn] = true
    print(('^3[dg-bridge] %s is not supported with Config.Inventory = %s^0'):format(fn, tostring(Config.Inventory)))
    return false
end

---@param id any
---@return boolean
local function validId(id)
    return type(id) == 'string' and id ~= '' and #id <= 64
end

-- ─── ox_inventory / dg_inventory ─────────────────────────────────────────────
if Config.Inventory == 'ox_inventory' or Config.Inventory == 'dg_inventory' then
    local inventory = exports[Config.Inventory]

    Bridge.registerStash = function(id, label, slots, weight, owner)
        if not validId(id) then return false end
        local ok, err = pcall(function()
            inventory:RegisterStash(id, label or id, tonumber(slots) or 50, tonumber(weight) or 100000, owner)
        end)
        if not ok then print(('^1[dg-bridge] RegisterStash %s failed: %s^0'):format(id, err)) end
        return ok
    end

    Bridge.openStash = function(source, id)
        if not validId(id) then return false end
        local ok, result = pcall(function()
            return inventory:forceOpenInventory(source, 'stash', id)
        end)
        return ok and result ~= nil and result ~= false
    end

    Bridge.guardStashes = function(pattern, check)
        local ok, result = pcall(function()
            return inventory:registerHook('openInventory', function(payload)
                local id = payload and payload.inventoryId
                if type(id) ~= 'string' or not id:find(pattern) then return true end
                return check(payload.source, id) == true
            end, { inventoryFilter = { pattern } })
        end)
        if not ok then
            print(('^1[dg-bridge] guardStashes failed: %s^0'):format(result))
            return false
        end
        return result or true
    end

    Bridge.unguardStashes = function(id)
        if type(id) ~= 'number' then return end
        pcall(function() inventory:removeHooks(id) end)
    end

-- ─── qb-inventory 2.x ────────────────────────────────────────────────────────
-- qb-inventory creates a stash the first time it is opened, with the size it
-- is opened with, so the size is kept here and passed on every open.
elseif Config.Inventory == 'qb-inventory' then
    local stashes = {}

    Bridge.registerStash = function(id, label, slots, weight)
        if not validId(id) then return false end
        stashes[id] = { label = label or id, slots = tonumber(slots) or 50, maxweight = tonumber(weight) or 100000 }
        return true
    end

    Bridge.openStash = function(source, id)
        local stash = stashes[id]
        if not stash then return false end
        local ok = pcall(function()
            exports['qb-inventory']:OpenInventory(source, id, stash)
        end)
        return ok
    end

    -- qb-inventory only opens stashes through its server export, which a
    -- client cannot call, so there is nothing to guard.
    Bridge.guardStashes = function() return true end
    Bridge.unguardStashes = function() end

-- ─── everything else ─────────────────────────────────────────────────────────
else
    Bridge.registerStash = function() return unsupported('registerStash') end
    Bridge.openStash = function() return unsupported('openStash') end
    Bridge.guardStashes = function() return unsupported('guardStashes') end
    Bridge.unguardStashes = function() end
end
