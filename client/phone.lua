local APP = 'bt_ladestation'
local appData = nil
local pending, rid = {}, 0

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
        if pending[id] then
            pending[id] = nil
            p:resolve(nil)
        end
    end)
    return Citizen.Await(p)
end

local registreretNu = false

local function registrer()
    if registreretNu then return end
    local resName = GetCurrentResourceName()
    local ok, err = pcall(function()
        exports['lb-phone']:AddCustomApp({
            identifier = APP,
            name = Config.Navn,
            description = 'Se kvitteringer, priser og find de nærmeste ladestandere.',
            developer = 'BT',
            ui = resName .. '/app/index.html',
            icon = ('https://cfx-nui-%s/app/logo.png'):format(resName),
            defaultApp = true,
            size = 512,
        })
    end)
    if ok then
        registreretNu = true
        print(('[bt_ladestation] telefon-appen "%s" er tilføjet.'):format(Config.Navn))
    else
        print('[bt_ladestation] telefon-appen: ' .. tostring(err))
    end
end

AddEventHandler('onResourceStart', function(res)
    if res ~= 'lb-phone' then return end
    registreretNu = false
    CreateThread(function()
        Wait(1000)
        registrer()
    end)
end)

CreateThread(function()
    while GetResourceState('lb-phone') ~= 'started' do
        Wait(1000)
    end
    while not exports['lb-phone'].AddCustomApp do
        Wait(500)
    end
    Wait(500)
    registrer()
end)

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

RegisterNUICallback('appGps', function(d, cb)
    local id = type(d) == 'table' and tonumber(d.id) or nil
    local s = id and Config.Stationer[id] or nil
    if s then
        SetNewWaypoint(s.x, s.y)
        StartGpsCustomRoute(s.x, s.y, s.z, 4, 1.0, 1.0, 15.0, true, true)
    end
    cb('ok')
end)

CreateThread(function()
    while true do
        Wait(3000)
        local ok, aaben = pcall(function()
            return exports['lb-phone']:IsPhoneOpen()
        end)
        if ok and aaben then
            local c = GetEntityCoords(PlayerPedId())
            pcall(function()
                exports['lb-phone']:SendCustomAppMessage(APP, { appPos = { x = c.x, y = c.y } })
            end)
        end
    end
end)