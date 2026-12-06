Config = {}

-- ─────────────────────────────────────────────────────────────────────────────
--  FRAMEWORK
--  The core player-data / economy framework running on your server.
--
--  Options:
--    'esx'        → ESX / es_extended (legacy & new)
--    'qbcore'     → QBCore  (qb-core)
--    'qbox'       → QBox    (qbx_core)
--    'nd'         → ND_Core (ND_Core)
--    'standalone' → No framework – identifiers based on license/IP
-- ─────────────────────────────────────────────────────────────────────────────
Config.Framework = 'qbox'

-- ─────────────────────────────────────────────────────────────────────────────
--  INVENTORY
--  Which inventory system is installed on your server.
--
--  Options:
--    'ox_inventory'    → ox_inventory  (overextended)
--    'qb-inventory'    → qb-inventory  (QBCore built-in)
--    'ps-inventory'    → ps-inventory  (project sloth)
--    'codem-inventory' → codem-inventory
--    'origen_inventory'→ origen_inventory
--    'esx'             → es_extended built-in inventory
--    'standalone'      → No inventory — item functions return safe fallbacks
-- ─────────────────────────────────────────────────────────────────────────────
Config.Inventory = 'dg_inventory'

-- ─────────────────────────────────────────────────────────────────────────────
--  NOTIFICATIONS
--  Which notification library to use.
--
--  Options:
--    'ox_lib'      → ox_lib notify          (lib.notify)
--    'qbcore'      → QBCore notify          (QBCore.Functions.Notify)
--    'esx'         → ESX ShowNotification
--    'okok'        → okokNotify             (okokNotify:Alert)
--    'mythic'      → mythic_notify
--    'lation'      → lation_ui notify
--    'ps-ui'       → ps-ui notify
--    'standalone'  → GTA V native DrawNotification
-- ─────────────────────────────────────────────────────────────────────────────
Config.Notify = 'ox_lib'

-- Default duration for notifications in ms (used when no duration is given)
Config.NotifyDuration = 5000

-- ─────────────────────────────────────────────────────────────────────────────
--  PROGRESS BAR
--  Which progress-bar library to use.
--
--  Options:
--    'ox_lib'     → ox_lib progressbar   (lib.progressBar / lib.progressCircle)
--    'qbcore'     → qb-core progressbar  (QBCore.Functions.Progressbar)
--    'esx'        → esx_progressbar
--    'mythic'     → mythic_progbar
--    'standalone' → Simple native timer (no visual bar)
-- ─────────────────────────────────────────────────────────────────────────────
Config.Progress = 'ox_lib'

-- ─────────────────────────────────────────────────────────────────────────────
--  TEXT UI  (press-key hints / interaction labels)
--
--  Options:
--    'ox_lib'     → lib.showTextUI
--    'okok'       → okokTextUI
--    'qbcore'     → QBCore.Functions.DrawText
--    'ps-ui'      → ps-ui DrawText
--    'lation'     → lation_ui textUI
--    'standalone' → 3D text drawn above the player (no extra resource)
-- ─────────────────────────────────────────────────────────────────────────────
Config.TextUI = 'ox_lib'

-- ─────────────────────────────────────────────────────────────────────────────
--  INPUT / DIALOG  (text inputs, number inputs, dropdowns, checkboxes…)
--
--  Options:
--    'ox_lib'     → lib.inputDialog
--    'qb-input'   → qb-input  (exports['qb-input']:ShowInput)
--    'standalone' → no dialog — returns each input's default value and prints a warning
-- ─────────────────────────────────────────────────────────────────────────────
Config.Input = 'ox_lib'

-- ─────────────────────────────────────────────────────────────────────────────
--  CONTEXT MENU  (list-style menus)
--
--  Options:
--    'ox_lib'    → lib.registerContext / lib.showContext
--    'qb-menu'   → qb-menu
--    'lation'    → lation_ui context
-- ─────────────────────────────────────────────────────────────────────────────
Config.ContextMenu = 'ox_lib'

-- ─────────────────────────────────────────────────────────────────────────────
--  RADIAL MENU
--
--  Options:
--    'ox_lib'    → lib.registerRadial / lib.addRadialItem
--    'qb-radial' → qb-radialmenu
-- ─────────────────────────────────────────────────────────────────────────────
Config.RadialMenu = 'ox_lib'

-- ─────────────────────────────────────────────────────────────────────────────
--  TARGET  (3D interaction zones / entity targeting)
--
--  Options:
--    'ox_target'   → ox_target
--    'dg-interact' → dg-interact (3D interactions, ox_target compatible API)
--    'qb-target'   → qb-target
--    'qtarget'     → qtarget
--    'standalone'  → distance-based DrawText3D (no extra resource needed)
-- ─────────────────────────────────────────────────────────────────────────────
Config.Target = 'dg-interact'

-- ─────────────────────────────────────────────────────────────────────────────
--  DISPATCH  (police/emergency alerts)
--
--  Options:
--    'ps-dispatch'  → ps-dispatch
--    'cd_dispatch'  → cd_dispatch  (Codesign)
--    'qs-dispatch'  → qs-dispatch  (Quasar)
--    'standalone'   → built-in blip + notification to jobs in-game
-- ─────────────────────────────────────────────────────────────────────────────
Config.Dispatch = 'ps-dispatch'

-- ─────────────────────────────────────────────────────────────────────────────
--  MONEY ACCOUNT MAPPING  (QBCore / QBox only)
--  Maps Bridge's canonical account names to your framework's internal names.
--  Only change if your server uses custom account/wallet names.
--
--  Canonical names used by Bridge: 'cash', 'bank', 'black'
--
--  Ignored by the other frameworks: ESX maps cash → money and
--  black → black_money itself, and ND_Core passes names through unchanged.
-- ─────────────────────────────────────────────────────────────────────────────
Config.MoneyAccounts = {
    -- [canonical] = [framework internal name]
    cash  = 'cash',
    bank  = 'bank',
    black = 'crypto', -- QBCore / QBox call dirty money "crypto" by default
}

-- ─────────────────────────────────────────────────────────────────────────────
--  SOCIETY MANAGEMENT
--  If your server uses a society/boss-banking script for job finances, set it here.
--  This is used by Bridge.getSocietyMoney / addSocietyMoney / removeSocietyMoney.
--
--  Options:
--    'dg-banking'      → dg-banking     (QBox / QBCore) — Development By Greken
--    'Renewed-Banking' → Renewed-Banking (QBCore / QBox)
--    'qb-management'   → qb-management  (QBCore)
--    'esx_society'     → esx_society    (ESX)  — uses esx_addonaccount internally
--    'fd_banking'      → fd_banking     (QBCore / QBox)
--    'wasabi_banking'  → wasabi_banking (QBCore / QBox)
--    'crm-banking'     → crm-banking    (QBCore / QBox)
--    'none'            → disabled — all society calls return safe no-ops
--
--  Want another script supported? Open a ticket or contribute a PR!
-- ─────────────────────────────────────────────────────────────────────────────
Config.SocietyManagement = 'dg-banking'

-- ─────────────────────────────────────────────────────────────────────────────
--  DISPATCH JOBS
--  Default job list for dispatch alerts that don't pass their own `jobs`.
--  Used by every Config.Dispatch backend; with 'standalone', online players
--  with one of these jobs get the blip + notification.
-- ─────────────────────────────────────────────────────────────────────────────
Config.DispatchJobs = { 'police', 'sheriff', 'ambulance' }

-- ─────────────────────────────────────────────────────────────────────────────
--  NPC DIALOG  (immersive conversation-style UI with a ped)
--
--  Options:
--    'bl_dialog'  → bl_dialog  (exports.bl_dialog:showDialog)
--    'ox_lib'     → ox_lib context menu fallback (multi-page via openContext)
--    'standalone' → no-op (logs to console)
-- ─────────────────────────────────────────────────────────────────────────────
Config.NPCDialog = 'bl_dialog'

-- ─────────────────────────────────────────────────────────────────────────────
--  VEHICLE KEYS
--  Which vehicle key script is installed on your server.
--
--  Options:
--    'qb-vehiclekeys'      → qb-vehiclekeys      (QBCore)
--    'qbx_vehiclekeys'     → qbx_vehiclekeys     (QBox)
--    'Renewed-vehiclekeys' → Renewed-vehiclekeys (Renewed)
--    'mrnewbs_vehiclekeys' → mrnewbs_vehiclekeys (MrNewb)
--    'wasabi_carlock'      → wasabi_carlock      (Wasabi Scripts)
--    't1ger_keys'          → t1ger_keys          (t1ger)
--    'mono_keys'           → mono_keys           (Nox_Aeterna)
--    'codem-vehiclekeys'   → codem-vehiclekeys   (CodeM)
--    'dg-vehiclekeys'      → dg-vehiclekeys      (Development By Greken)
--    'standalone'          → keys tracked in the bridge + SetVehicleDoorsLocked (no extra resource)
-- ─────────────────────────────────────────────────────────────────────────────
Config.VehicleKeys = 'dg-vehiclekeys'

-- Let clients ask the server for keys (only used by the qbx_vehiclekeys
-- backend, whose give/remove exports are server-only). Requests are checked:
-- the player must stand next to the vehicle, nobody else may be driving it, and
-- a vehicle spawned for another player is refused. Set to false once every
-- script you run gives keys server-side.
Config.AllowClientKeyRequests = true

-- ─────────────────────────────────────────────────────────────────────────────
--  VEHICLE PROPERTIES
--  How Bridge.getVehicleProps / setVehicleProps read and write mods, colours
--  and damage. Must match what your vehicle table already stores.
--
--  Options:
--    'auto'      → ox_lib on QBox / standalone, the framework's own on QBCore / ESX
--    'ox_lib'    → exports.ox_lib:getVehicleProperties
--    'framework' → QBCore.Functions / ESX.Game Get/SetVehicleProperties
-- ─────────────────────────────────────────────────────────────────────────────
Config.VehicleProperties = 'auto'

-- ─────────────────────────────────────────────────────────────────────────────
--  PLATE FORMAT  (Bridge.generatePlate)
--  1 = digit, A = letter, . = letter or digit, ^x = literal x, anything else is
--  copied as is. Max 8 characters.
--  'auto' → '11AAA111' on QBCore / QBox, 'AAA 111' on ESX
-- ─────────────────────────────────────────────────────────────────────────────
Config.PlateFormat = 'auto'

-- ─────────────────────────────────────────────────────────────────────────────
--  HOUSING  (Bridge.getPropertyGarages / hasPropertyAccess)
--  Which housing script owns the properties and their garages.
--
--  Options:
--    'auto'           → the first of the scripts below that is running
--    'qbx_properties' → Qbox properties
--    'ps-housing'     → ps-housing (Project Sloth)
--    'qb-houses'      → qb-houses (QBCore)
--    'none'           → no housing integration
-- ─────────────────────────────────────────────────────────────────────────────
Config.Housing = 'auto'

-- ─────────────────────────────────────────────────────────────────────────────
--  FUEL SYSTEM
--  Which fuel resource is installed on your server.
--
--  Options:
--    'ox_fuel'     → ox_fuel
--    'LegacyFuel'  → LegacyFuel
--    'ps-fuel'     → ps-fuel
--    'cdn-fuel'    → cdn-fuel
--    'standalone'  → SetVehicleFuelLevel native (no extra resource)
-- ─────────────────────────────────────────────────────────────────────────────
Config.Fuel = 'ox_fuel'

-- ─────────────────────────────────────────────────────────────────────────────
--  LOGGING / AUDIT
--  Backend used by Bridge.log() for audit trails and economy logging.
--
--  Options:
--    'ox_lib'   → lib.logger  (Datadog / Fivemanage / Loki, picked with the ox:logger convar)
--                 Without a running ox_lib, entries are printed to the server console.
--    'discord'  → Discord webhook  — requires Config.LoggingWebhook below
--    'none'     → silent no-op
-- ─────────────────────────────────────────────────────────────────────────────
Config.Logging = 'none'
Config.LoggingWebhook = ''   -- Discord webhook URL (only used when Config.Logging = 'discord')

-- ─────────────────────────────────────────────────────────────────────────────
--  PHONE SYSTEM
--  Which phone resource is installed on your server.
--  Used by Bridge.getPhoneNumber() and Bridge.sendSMS().
--
--  Options:
--    'dg-phone' → dg-phone  (Development by Greken)
--    'lb-phone' → lb-phone
--    'gksphone' → GKSPhone
--    'npwd'     → NPWD (New Phone Who Dis)
--    'none'     → silent no-op
-- ─────────────────────────────────────────────────────────────────────────────
Config.Phone = 'dg-phone'
Config.PhoneBotNumber = '555-0000'   -- "from" number used when sending SMS (lb-phone / npwd)
