local Spillere, Optaget, CB = {}, {}, {}
local dyseModel = `electric_nozzle`
local elSet = {}
for _, h in ipairs(Config.ElBiler) do elSet[h] = true end

local function brugKey(id) return ('btLadBrug:%s'):format(id) end
local function slet(e) if e and e ~= 0 and DoesEntityExist(e) then DeleteEntity(e) end end
local function stationPos(id) local c = Config.Stationer[id] return vec3(c.x, c.y, c.z) end
local function afstandTil(src, id) return #(GetEntityCoords(GetPlayerPed(src)) - stationPos(id)) end

RegisterNetEvent('bt_lad:cb', function(navn, id, ...)
    local src = source
    local f = CB[navn]
    TriggerClientEvent('bt_lad:cbr', src, id, f and f(src, ...) or nil)
end)

local function lavDyse(src)
    local c = GetEntityCoords(GetPlayerPed(src))
    local obj = CreateObject(dyseModel, c.x, c.y, c.z - 2.0, true, true, false)
    local t = GetGameTimer() + 3000
    while not DoesEntityExist(obj) do
        if GetGameTimer() > t then return nil end
        Wait(0)
    end
    SetEntityIgnoreRequestControlFilter(obj, true)
    return obj, NetworkGetNetworkIdFromEntity(obj)
end

local function saetFuel(s)
    local modus = Config.fuelModus()
    if modus == 'statebag' then
        local st = Entity(s.veh).state
        st:set('fuel', s.fuel + 0.0, true)
        if Config.FuelType then st:set('fuelType', Config.FuelType, true) end
    end
end

local function stopSession(src, aarsag)
    local P = Spillere[src]
    local s = P and P.session
    if not s then return end
    P.session = nil

    local kwh = (s.fuel - s.startFuel) / 100.0 * Config.Pris.batteriKwh
    local skyldig = math.ceil(kwh * Config.Pris.perKwh - 0.001)
    local rest = skyldig - s.betalt
    if rest > 0 and Bridge.betal(src, P.pay, rest) then s.betalt = skyldig end

    if DoesEntityExist(s.veh) then Entity(s.veh).state:set('btLadOplader', nil, true) end
    TriggerClientEvent('bt_lad:client:driveable', -1, s.netId)
    local kvit = {
        aarsag = aarsag, tid = math.floor((GetGameTimer() - s.start) / 1000),
        kwh = kwh, pris = s.betalt, metode = P.pay, fra = s.startFuel, til = s.fuel,
    }
    App.gemKvit(src, P.loc, kvit)
    TriggerClientEvent('bt_lad:client:ended', src, kvit)
end

local function ryd(src)
    local P = Spillere[src]
    if not P then return end
    stopSession(src, 'afbrudt')
    slet(P.dyse)
    Optaget[P.loc] = nil
    GlobalState[brugKey(P.loc)] = nil
    Spillere[src] = nil
    TriggerClientEvent('bt_lad:client:clear', src)
end

local function laegTilbage(src)
    local P = Spillere[src]
    if not P then return end
    stopSession(src, 'afbrudt')
    local dyse, net, loc = P.dyse, P.dyseNet, P.loc
    Optaget[loc] = nil
    Spillere[src] = nil
    TriggerClientEvent('bt_lad:client:clear', src)
    TriggerClientEvent('bt_lad:client:laegTilbage', src, net, loc)
    SetTimeout(4000, function()
        GlobalState[brugKey(loc)] = nil
        slet(dyse)
    end)
end

local function sessionLoop(src, s)
    local sidste = GetGameTimer()
    while Spillere[src] and Spillere[src].session == s do
        Wait(Config.Opladning.tickMs)
        local P = Spillere[src]
        if not P or P.session ~= s then break end
        if not DoesEntityExist(s.veh) then stopSession(src, 'bil') break end

        local nu = GetGameTimer()
        local dt = (nu - sidste) / 1000.0
        sidste = nu

        local forrige = s.fuel
        s.fuel = math.min(100.0, s.fuel + Config.Opladning.procentPerSekund * dt)
        local kwh = (s.fuel - s.startFuel) / 100.0 * Config.Pris.batteriKwh
        local skyldig = math.floor(kwh * Config.Pris.perKwh)
        local diff = skyldig - s.betalt
        if diff > 0 then
            if Bridge.betal(src, P.pay, diff) then
                s.betalt = skyldig
            else
                s.fuel = forrige
                stopSession(src, 'saldo')
                break
            end
        end

        saetFuel(s)
        TriggerClientEvent('bt_lad:client:progress', src, {
            fuel = s.fuel, kwh = kwh, pris = s.betalt, metode = P.pay,
            tid = math.floor((nu - s.start) / 1000),
            eta = math.ceil((100.0 - s.fuel) / Config.Opladning.procentPerSekund),
        })
        if s.fuel >= 100.0 then stopSession(src, 'fuld') break end
    end
end

CB.appData = function(src) return App.data() end
CB.kvitteringer = function(src) return App.kvitteringer(src) end

CB.saldi = function(src, id)
    if not Config.Stationer[id] then return { err = 'Ukendt ladestander.' } end
    if Spillere[src] then return { err = 'Du har allerede et ladestik.' } end
    if Optaget[id] then return { err = 'Ladestanderen er optaget.' } end
    if afstandTil(src, id) > Config.Afstand.kiosk then return { err = 'Du er for langt væk.' } end
    return {
        navn = Config.Navn, kwh = Config.Pris.perKwh, min = Config.Pris.minSaldo,
        cash = Bridge.saldo(src, 'cash'), bank = Bridge.saldo(src, 'bank'), station = id,
    }
end

CB.vaelg = function(src, id, metode)
    if not Config.Stationer[id] or (metode ~= 'cash' and metode ~= 'bank') then return { ok = false, msg = 'Ugyldig anmodning.' } end
    if Spillere[src] then return { ok = false, msg = 'Du har allerede et ladestik.' } end
    if Optaget[id] then return { ok = false, msg = 'Ladestanderen er optaget.' } end
    if afstandTil(src, id) > Config.Afstand.kiosk then return { ok = false, msg = 'Du er for langt væk.' } end
    if Bridge.saldo(src, metode) < Config.Pris.minSaldo then
        return { ok = false, msg = ('Du skal have mindst %s kr. %s.'):format(Config.Pris.minSaldo, metode == 'cash' and 'i kontanter' or 'på kortet') }
    end

    local dyse, net = lavDyse(src)
    if not dyse then return { ok = false, msg = 'Kunne ikke klargøre ladestikket.' } end

    Spillere[src] = { loc = id, pay = metode, dyse = dyse, dyseNet = net }
    Optaget[id] = src
    GlobalState[brugKey(id)] = src
    Entity(dyse).state:set('btLadStation', id, true)
    TriggerClientEvent('bt_lad:client:tagDyse', src, net, id, metode)
    return { ok = true }
end

CB.start = function(src, vehNet, klientFuel)
    local P = Spillere[src]
    if not P or P.session then return { ok = false, msg = 'Du har intet ladestik.' } end

    local veh = NetworkGetEntityFromNetworkId(vehNet)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return { ok = false, msg = 'Køretøjet blev ikke fundet.' } end
    if not elSet[GetEntityModel(veh)] then return { ok = false, msg = 'Denne bil kan ikke lades.' } end
    if #(GetEntityCoords(veh) - stationPos(P.loc)) > Config.Afstand.biltilLader then
        return { ok = false, msg = 'Bilen står for langt fra ladestanderen.' }
    end

    local st = Entity(veh).state
    if st.btLadOplader then return { ok = false, msg = 'Bilen bliver allerede ladet.' } end

    local fuel = Config.fuelModus() == 'statebag' and st.fuel or klientFuel
    if type(fuel) ~= 'number' then return { ok = false, msg = 'Bilens batteri kunne ikke aflæses.' } end
    fuel = fuel + 0.0
    if fuel >= 99.5 then return { ok = false, msg = 'Batteriet er allerede fuldt opladet.' } end
    if Bridge.saldo(src, P.pay) < Config.Pris.minSaldo then
        return { ok = false, msg = 'Du har ikke penge nok til at starte opladningen.' }
    end

    local s = { veh = veh, netId = vehNet, startFuel = fuel, fuel = fuel, start = GetGameTimer(), betalt = 0 }
    P.session = s
    st:set('btLadOplader', src, true)
    CreateThread(function() sessionLoop(src, s) end)
    return { ok = true }
end

RegisterNetEvent('bt_lad:server:stop', function() stopSession(source, 'manuel') end)
RegisterNetEvent('bt_lad:server:tilbage', function() laegTilbage(source) end)
AddEventHandler('playerDropped', function() ryd(source) end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for _, P in pairs(Spillere) do
        slet(P.dyse)
        GlobalState[brugKey(P.loc)] = nil
    end
end)
