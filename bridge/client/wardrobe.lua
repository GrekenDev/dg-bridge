--[[
    bridge/client/wardrobe.lua

    Bridge.openWardrobe() → bool   opens the player's saved outfits

    Uses the first clothing script that is running:
        illenium-appearance (also answered by dg-clothing, which provides it)
        qb-clothing
    Returns false when none of them runs.

    Bridge.applyOutfit(outfit) → bool   puts on a work outfit (uniform)
    Bridge.restoreOutfit()     → bool   puts the clothes from before back on
    Bridge.isWearingOutfit()   → bool

        outfit = {
            components = { [componentId] = piece },
            props      = { [propId] = piece | false },  -- false removes the prop
        }
        or { male = outfit, female = outfit }, picked by the freemode model.

        piece = { drawable, texture }                     a global drawable id
              | { collection = 'mp_m_g6', drawable = 0, texture = 0, fallback = id }

    A collection piece names a garment of an addon clothing pack by the pack's
    collection (its dlcName) and the garment's index inside the pack. It is
    looked up in the game when the outfit goes on, so it never depends on the
    start order of the clothing packs or on the game build. `fallback` (a
    global id) is used only when the game cannot look the collection up.

    The first applyOutfit remembers what the player wore; applying another
    outfit on top keeps that memory, and restoreOutfit puts it back. With
    illenium-appearance (or dg-clothing) running, the full appearance is saved
    and restored through it; otherwise the components and props are restored
    with natives. Works with any clothing script, or none.
]]

Bridge.openWardrobe = function()
    if GetResourceState('illenium-appearance') == 'started' or GetResourceState('dg-clothing') == 'started' then
        TriggerEvent('illenium-appearance:client:openOutfitMenu')
        return true
    end

    if GetResourceState('qb-clothing') == 'started' then
        TriggerEvent('qb-clothing:client:openOutfitMenu')
        return true
    end

    return false
end

local PROP_IDS = { 0, 1, 2, 6, 7 }
local FEMALE_MODEL = joaat('mp_f_freemode_01')

--- Clothes worn before the first applyOutfit, or nil.
local savedOutfit

local function appearanceExports()
    return GetResourceState('illenium-appearance') == 'started' or GetResourceState('dg-clothing') == 'started'
end

local function capture(ped)
    local state = { components = {}, props = {} }

    for id = 0, 11 do
        state.components[id] = { GetPedDrawableVariation(ped, id), GetPedTextureVariation(ped, id), GetPedPaletteVariation(ped, id) }
    end

    for _, id in ipairs(PROP_IDS) do
        state.props[id] = { GetPedPropIndex(ped, id), GetPedPropTextureIndex(ped, id) }
    end

    if appearanceExports() then
        local ok, appearance = pcall(function()
            return exports['illenium-appearance']:getPedAppearance(ped)
        end)
        if ok and type(appearance) == 'table' then state.appearance = appearance end
    end

    return state
end

-- Values may come from Lua ({ 11, 0 }) or JSON ({ drawable = 11, texture = 0 }).
local function drawableOf(value) return tonumber(value[1] or value.drawable) end
local function textureOf(value) return tonumber(value[2] or value.texture) or 0 end

local warnedCollections = {}

--- Global drawable id of a collection piece, or nil. Collections are known by
--- their dlcName ('mp_m_g6') or by the full name ('mp_m_freemode_01_mp_m_g6').
local function fromCollection(ped, isProp, slot, value)
    local lookup = isProp and GetPedPropGlobalIndexFromCollection or GetPedDrawableGlobalIndexFromCollection
    local index = tonumber(value.drawable or value[1]) or 0

    if lookup then
        local model = GetEntityModel(ped) == FEMALE_MODEL and 'mp_f_freemode_01' or 'mp_m_freemode_01'

        for _, name in ipairs({ value.collection, ('%s_%s'):format(model, value.collection) }) do
            local ok, id = pcall(lookup, ped, slot, name, index)
            if ok and type(id) == 'number' and id >= 0 then return id end
        end
    end

    local fallback = tonumber(value.fallback)
    if fallback then return fallback end

    if not warnedCollections[value.collection] then
        warnedCollections[value.collection] = true
        print(('^3[dg-bridge] applyOutfit: clothing collection "%s" was not found (is the clothing pack started, and did you reconnect after adding it?) — its pieces are skipped.^0')
            :format(tostring(value.collection)))
    end

    return nil
end

--- Global drawable id of any piece, or nil when it cannot be worn.
local function resolve(ped, isProp, slot, value)
    if type(value) ~= 'table' then return nil end
    if value.collection then return fromCollection(ped, isProp, slot, value) end
    return drawableOf(value)
end

local warnedPieces = {}

--- Does the game have this drawable and texture for the ped? Putting on one
--- it does not have can leave that body part invisible, so such pieces are
--- skipped and reported once (F8).
local function exists(ped, isProp, slot, drawable, texture, value)
    local textures = isProp and GetNumberOfPedPropTextureVariations(ped, slot, drawable)
        or GetNumberOfPedTextureVariations(ped, slot, drawable)
    local valid = (tonumber(textures) or 0) > texture
    if valid and not isProp then valid = IsPedComponentVariationValid(ped, slot, drawable, texture) end
    if valid then return true end

    local key = ('%s:%d:%d:%d'):format(isProp and 'p' or 'c', slot, drawable, texture)
    if not warnedPieces[key] then
        warnedPieces[key] = true
        print(('^3[dg-bridge] applyOutfit: %s %d drawable %d texture %d does not exist for this ped (%s textures)%s — skipped.^0'):format(
            isProp and 'prop' or 'component', slot, drawable, texture, tostring(textures),
            value.collection and (' [collection %s, piece %s]'):format(value.collection, tostring(value.drawable or value[1])) or ''))
    end

    return false
end

Bridge.applyOutfit = function(outfit)
    if type(outfit) ~= 'table' then return false end

    local ped = PlayerPedId()

    if outfit.male or outfit.female then
        outfit = GetEntityModel(ped) == FEMALE_MODEL and outfit.female or outfit.male
        if type(outfit) ~= 'table' then return false end
    end

    if not savedOutfit then savedOutfit = capture(ped) end

    for id, value in pairs(outfit.components or {}) do
        local componentId = tonumber(id)
        local drawable = componentId and resolve(ped, false, componentId, value)
        local texture = drawable and textureOf(value)

        if drawable and exists(ped, false, componentId, drawable, texture, value) then
            SetPedComponentVariation(ped, componentId, drawable, texture, 0)
        end
    end

    for id, value in pairs(outfit.props or {}) do
        local propId = tonumber(id)

        if propId then
            local drawable = value ~= false and resolve(ped, true, propId, value) or nil

            if value == false or (drawable and drawable < 0) then
                ClearPedProp(ped, propId)
            elseif drawable and exists(ped, true, propId, drawable, textureOf(value), value) then
                SetPedPropIndex(ped, propId, drawable, textureOf(value), true)
            end
        end
    end

    return true
end

Bridge.restoreOutfit = function()
    if not savedOutfit then return false end

    local ped = PlayerPedId()
    local state = savedOutfit
    savedOutfit = nil

    if state.appearance and appearanceExports() then
        local ok = pcall(function()
            exports['illenium-appearance']:setPedAppearance(ped, state.appearance)
        end)
        if ok then return true end
    end

    for id, value in pairs(state.components) do
        SetPedComponentVariation(ped, id, value[1], value[2], value[3] or 0)
    end

    for id, value in pairs(state.props) do
        if value[1] < 0 then
            ClearPedProp(ped, id)
        else
            SetPedPropIndex(ped, id, value[1], value[2], true)
        end
    end

    return true
end

Bridge.isWearingOutfit = function()
    return savedOutfit ~= nil
end
