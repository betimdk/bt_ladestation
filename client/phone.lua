-- Telefon-app (lb-phone): "EnergiPlus".
-- Venter tålmodigt på at lb-phone starter (også efter genstart af en af dem),
-- registrerer appen én gang og formidler data mellem appens JS og serveren.

local APP = 'bt_ladestation'
local appData = nil
local pending, rid = {}, 0

-- egen callback-hjælper (client/main.lua's er lokal, så den kan ikke genbruges).
-- Serveren svarer altid på bt_lad:cbr; main.lua's handler ignorere id'er den ikke kender.
RegisterNetEvent('bt_lad:cbr', function(id, res)
    local p = pending[id]
    pending[id] = nil
    if p then p:resolve(res) end
end)

local function kald(navn, ...)
    rid = rid + 1
    local id, p = rid, promise.new()
    pending[id] = p
    TriggerServerEvent('bt_lad:cb', navn, id, ...)
    SetTimeout(6000, function()
        if pending[id] then pending[id] = nil p:resolve(nil) end
    end)
    return Citizen.Await(p)
end

-- ── Registrering hos lb-phone ────────────────────────────────────────────────
local function registrer()
    local ok, err = pcall(function()
        exports['lb-phone']:AddCustomApp({
            identifier = APP,
            name = Config.Navn,
            description = 'Se kvitteringer, priser og find de nærmeste ladestandere.',
            developer = 'BT',
            ui = GetCurrentResourceName() .. '/app/index.html',
            icon = ('https://cfx-nui-%s/app/logo.png'):format(GetCurrentResourceName()),
            defaultApp = true,
            size = 512,
        })
    end)
    if ok then
        print(('[bt_ladestation] telefon-appen "%s" er tilføjet.'):format(Config.Navn))
    else
        print('[bt_ladestation] telefon-appen: ' .. tostring(err))
    end
end

CreateThread(function()
    while GetResourceState('lb-phone') ~= 'started' do Wait(1000) end
    while not exports['lb-phone'].AddCustomApp do Wait(500) end   -- exporten skal reelt findes
    Wait(500)
    registrer()

    -- hvis lb-phone genstarter, så registrér igen
    AddEventHandler('onResourceStart', function(res)
        if res == 'lb-phone' then
            Wait(1000)
            registrer()
        end
    end)
end)

-- ── Callbacks fra appens JS (lb-phone videresender disse) ────────────────────
RegisterNUICallback('appData', function(_, cb)
    if not appData then appData = kald('appData') end
    cb(appData or { err = true })
end)

RegisterNUICallback('appKvit', function(_, cb)
    cb(kald('kvitteringer') or {})
end)

RegisterNUICallback('appAabnet', function(_, cb)
    appData = kald('appData')
    cb('ok')
end)

-- GPS-markør + rute til en valgt station
RegisterNUICallback('appGps', function(d, cb)
    local s = Config.Stationer[tonumber(d and d.id)]
    if s then
        SetNewWaypoint(s.x, s.y)
        StartGpsCustomRoute(s.x, s.y, s.z, 4, 1.0, 1.0, 15.0, true, true)
    end
    cb('ok')
end)

-- send egen position mens appen er åben, så afstandene i listen stemmer
CreateThread(function()
    while true do
        Wait(3000)
        local ok, aaben = pcall(function() return exports['lb-phone']:IsPhoneOpen() end)
        if ok and aaben then
            local c = GetEntityCoords(PlayerPedId())
            exports['lb-phone']:SendCustomAppMessage(APP, { appPos = { x = c.x, y = c.y } })
        end
    end
end)
