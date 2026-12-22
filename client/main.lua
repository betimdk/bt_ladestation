-- bt_ladestation (client) – ingen afhængigheder, ingen per-frame loops.
-- Hovedløkken sover 1.5 sek. når du er langt fra alle stationer og ellers 250-750 ms.
local ST = {}
for i, c in ipairs(Config.Stationer) do ST[i] = { pos = vec3(c.x, c.y, c.z), h = c.w } end
local elSet = {}
for _, h in ipairs(Config.ElBiler) do elSet[h] = true end

local props, ropes, dyseStation, oplader = {}, {}, {}, {}
local dyse, dyseLoc, betaling, session
local uiAaben, kioskLoc, cam1, cam2, optaget = false, nil, nil, nil, false
local ctx, ctxKey, hudSynlig = nil, nil, false
local opladerTraad = false

local function ui(action, data) SendNUIMessage({ action = action, data = data }) end
local function notify(tekst, type) ui('toast', { tekst = tekst, type = type or 'inform' }) end

-- ── Hjælpere ────────────────────────────────────────────────────────────────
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
    SetTimeout(6000, function() if pending[id] then pending[id] = nil p:resolve(nil) end end)
    return Citizen.Await(p)
end

local function hentEntity(bag)
    local netId = tonumber(bag:match('entity:(%d+)'))
    if not netId then return 0 end
    local t = GetGameTimer() + 3000
    while not NetworkDoesEntityExistWithNetworkId(netId) do
        if GetGameTimer() > t then return 0 end
        Wait(50)
    end
    return NetworkGetEntityFromNetworkId(netId)
end

local function kontrol(e)
    local t = GetGameTimer() + 2000
    while NetworkGetEntityOwner(e) ~= PlayerId() and GetGameTimer() < t do
        NetworkRequestControlOfEntity(e)
        Wait(25)
    end
end

local function loadAnim(d)
    if HasAnimDictLoaded(d) then return end
    RequestAnimDict(d)
    local t = GetGameTimer() + 3000
    while not HasAnimDictLoaded(d) and GetGameTimer() < t do Wait(10) end
end

local FILL_D, FILL_C = 'timetable@gardener@filling_can', 'gar_ig_5_filling_can'
local blokeret = { 30, 31, 21, 22, 23, 24, 25, 44, 75 }
local function fremdrift(ms, label, mal)
    optaget = true
    local ped = PlayerPedId()
    if mal then TaskTurnPedToFaceCoord(ped, mal.x, mal.y, mal.z, 500) Wait(450) end
    loadAnim(FILL_D)
    TaskPlayAnim(ped, FILL_D, FILL_C, 6.0, -4.0, -1, 49, 0, false, false, false)
    ui('progress', { ms = ms, label = label })
    local slut, ok = GetGameTimer() + ms, true
    while GetGameTimer() < slut do
        for i = 1, #blokeret do DisableControlAction(0, blokeret[i], true) end
        if IsEntityDead(ped) then ok = false break end
        Wait(0)
    end
    StopAnimTask(ped, FILL_D, FILL_C, 1.0)
    ui('progressSlut')
    optaget = false
    return ok
end

-- ── Brændstof ───────────────────────────────────────────────────────────────
local function getFuel(veh)
    local m, r = Config.fuelModus()
    if m == 'statebag' then return Entity(veh).state.fuel end
    if m == 'export' then return exports[r]:GetFuel(veh) end
    return GetVehicleFuelLevel(veh)
end

local function setFuel(veh, v)
    local m, r = Config.fuelModus()
    if m == 'export' then exports[r]:SetFuel(veh, v + 0.0)
    elseif m == 'native' then SetVehicleFuelLevel(veh, v + 0.0) end
end

-- ── Kabel ───────────────────────────────────────────────────────────────────
local function dropRope(id)
    local r = ropes[id]
    if r then
        if r.rope and DoesRopeExist(r.rope) then DeleteRope(r.rope) end
        ropes[id] = nil
    end
end

local function lavRope(id, nozzle)
    if ropes[id] or not props[id] or not DoesEntityExist(props[id]) or not DoesEntityExist(nozzle) then return end
    RopeLoadTextures()
    local t = GetGameTimer() + 5000
    while not RopeAreTexturesLoaded() do
        if GetGameTimer() > t then return end
        Wait(0)
    end
    local p = GetEntityCoords(props[id])
    -- kablet starter i holderen på ladestanderen
    local hold = GetOffsetFromEntityInWorldCoords(props[id], Config.Holder.x, Config.Holder.y, Config.Holder.z)
    local rope = AddRope(hold.x, hold.y, hold.z, 0.0, 0.0, 0.0, 5.0, 1, 2000.0, 0.0, 1.0, false, false, false, 1.0, true, 0.0, 0.0)
    ActivatePhysics(rope)
    local n = GetOffsetFromEntityInWorldCoords(nozzle, -0.005, 0.2, -0.03)
    AttachEntitiesToRope(rope, props[id], nozzle, hold.x, hold.y, hold.z, n.x, n.y, n.z, (Config.Afstand.kabel - 1.0), false, false, nil, nil)
    ropes[id] = { rope = rope, dyse = nozzle, stativ = props[id] }
end

AddStateBagChangeHandler('btLadStation', nil, function(bag, _, val)
    local ent = hentEntity(bag)
    if ent == 0 then return end
    if val then
        dyseStation[ent] = val
        lavRope(val, ent)
    else
        local id = dyseStation[ent]
        if id then dropRope(id) end
        dyseStation[ent] = nil
    end
end)

-- ── Ladestik ────────────────────────────────────────────────────────────────
local function tilHaand()
    local ped = PlayerPedId()
    AttachEntityToEntity(dyse, ped, GetPedBoneIndex(ped, 0x49D9), 0.13, 0.13, 0.02, -180.0, 0.0, 0.0, true, true, false, true, 1, true)
end

-- Finder ladeporten på bilen (aldrig hjulet) og returnerer offset + rotation i bilens lokale rum
local function dysePunkt(veh)
    local model = GetEntityModel(veh)
    local base
    for _, n in ipairs(Config.Knogler) do
        local i = GetEntityBoneIndexByName(veh, n)
        if i ~= -1 then
            local w = GetWorldPositionOfEntityBone(veh, i)
            base = GetOffsetFromEntityGivenWorldCoords(veh, w.x, w.y, w.z)
            break
        end
    end
    if not base then
        local mn, mx = GetModelDimensions(model)
        base = vec3(mn.x, mn.y + (mx.y - mn.y) * 0.2, mn.z + (mx.z - mn.z) * 0.42)
    end
    local ov = Config.DyseModeller[model]
    local o = ov and ov.offset or Config.Dyse.offset
    local r = ov and ov.rotation or Config.Dyse.rotation
    local side = base.x >= 0.0 and 1.0 or -1.0         -- højre / venstre side
    return vec3(base.x + side * o.x, base.y + o.y, base.z + o.z),
           vec3(r.x, r.y, side > 0 and r.z + 180.0 or r.z)
end

-- blød bevægelse af ladestikket (kun et par hundrede ms per-frame)
local function glat(mal, ms)
    local fra = GetEntityCoords(dyse)
    DetachEntity(dyse, true, false)
    local t0 = GetGameTimer()
    while true do
        local k = (GetGameTimer() - t0) / ms
        if k >= 1.0 then break end
        k = k * k * (3.0 - 2.0 * k)
        SetEntityCoordsNoOffset(dyse, fra.x + (mal.x - fra.x) * k, fra.y + (mal.y - fra.y) * k, fra.z + (mal.z - fra.z) * k, false, false, false)
        Wait(0)
    end
end

-- loesr stikket, glid det hen til punktet og fastgoer det der (med et lille klik)
local function fastgoer(mal, rot, ms, ent)
    glat(mal, ms)
    AttachEntityToEntity(dyse, ent, -1, GetOffsetFromEntityGivenWorldCoords(ent, mal.x, mal.y, mal.z),
        rot.x, rot.y, rot.z, true, true, false, false, 2, true)
    PlaySoundFrontend(-1, 'PICK_UP', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
end

local function tilTilbage(id)
    local prop = props[id]
    if not dyse or not DoesEntityExist(dyse) or not prop or not DoesEntityExist(prop) then return end
    kontrol(dyse)
    local mal = GetOffsetFromEntityInWorldCoords(prop, Config.Holder.x, Config.Holder.y, Config.Holder.z)
    fastgoer(mal, vec3(0.0, 0.0, GetEntityHeading(prop)), 500, prop)
end

local function tilBil(veh)
    local o, r = dysePunkt(veh)
    fastgoer(GetOffsetFromEntityInWorldCoords(veh, o.x, o.y, o.z), r, 450, veh)
end

local function tilHaandGlat()
    local ped = PlayerPedId()
    local h = GetPedBoneCoords(ped, 0x49D9, 0.0, 0.0, 0.0)
    glat(h, 350)
    tilHaand()
end

RegisterCommand('btlad_holder', function(_, a)
    if not Config.Debug or #a < 3 then return end
    Config.Holder = vec3(tonumber(a[1]) + 0.0, tonumber(a[2]) + 0.0, tonumber(a[3]) + 0.0)
    print(('Config.Holder = vec3(%s, %s, %s)'):format(a[1], a[2], a[3]))
end, false)

RegisterCommand('btlad_dyse', function(_, a)
    if not Config.Debug or #a < 6 then return end
    Config.Dyse.offset = vec3(tonumber(a[1]) + 0.0, tonumber(a[2]) + 0.0, tonumber(a[3]) + 0.0)
    Config.Dyse.rotation = vec3(tonumber(a[4]) + 0.0, tonumber(a[5]) + 0.0, tonumber(a[6]) + 0.0)
    if session and dyse and DoesEntityExist(session.veh) then
        local o, r = dysePunkt(session.veh)
        AttachEntityToEntity(dyse, session.veh, -1, o.x, o.y, o.z, r.x, r.y, r.z, true, true, false, false, 2, true)
    end
    print(('Config.Dyse = { offset = vec3(%s, %s, %s), rotation = vec3(%s, %s, %s) }'):format(a[1], a[2], a[3], a[4], a[5], a[6]))
end, false)

RegisterNetEvent('bt_lad:client:tagDyse', function(netId, id, metode)
    local t = GetGameTimer() + 5000
    while not NetworkDoesEntityExistWithNetworkId(netId) do
        if GetGameTimer() > t then return end
        Wait(25)
    end
    local e = NetworkGetEntityFromNetworkId(netId)
    kontrol(e)
    dyse, dyseLoc, betaling = e, id, metode
    tilHaand()
end)

RegisterNetEvent('bt_lad:client:clear', function()
    session, hudSynlig = nil, false
    ui('hudSkjul')
end)

-- stikket skal fysisk tilbage i holderen på ladestanderen
RegisterNetEvent('bt_lad:client:laegTilbage', function(netId, loc)
    CreateThread(function()
        local t = GetGameTimer() + 3000
        while not NetworkDoesEntityExistWithNetworkId(netId) do
            if GetGameTimer() > t then return end
            Wait(25)
        end
        dyse = NetworkGetEntityFromNetworkId(netId)
        tilTilbage(loc)
        dyse, dyseLoc, betaling = nil, nil, nil
    end)
end)

-- ── Kamera + skærm ──────────────────────────────────────────────────────────
local function lukKiosk()
    if not uiAaben then return end
    SetNuiFocus(false, false)
    ui('lukKiosk')
    RenderScriptCams(false, true, 800, true, false)
    Wait(850)
    if cam1 then DestroyCam(cam1, false) end
    if cam2 then DestroyCam(cam2, false) end
    cam1, cam2 = nil, nil
    ClearPedTasks(PlayerPedId())
    uiAaben, kioskLoc = false, nil
end

local function aabenKiosk(id)
    if uiAaben or dyse or session or optaget then return end
    local data = kald('saldi', id)
    if not data or data.err then return notify(data and data.err or 'Ingen forbindelse til serveren.', 'error') end

    uiAaben, kioskLoc = true, id
    local ped = PlayerPedId()
    local pos = ST[id].pos
    local prop = props[id]

    -- vend mod ladestanderen
    TaskTurnPedToFaceCoord(ped, pos.x, pos.y, pos.z, 700)
    Wait(700)
    loadAnim('amb@prop_human_atm@male@idle_a')
    TaskPlayAnim(ped, 'amb@prop_human_atm@male@idle_a', 'idle_a', 4.0, -4.0, -1, 1, 0, false, false, false)

    local gc, gr, gf = GetGameplayCamCoord(), GetGameplayCamRot(2), GetGameplayCamFov()
    cam1 = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', gc.x, gc.y, gc.z, gr.x, gr.y, gr.z, gf, true, 2)
    RenderScriptCams(true, false, 0, true, false)

    local K = Config.Kamera
    local p = (prop and DoesEntityExist(prop)) and GetEntityCoords(prop) or pos
    local q = GetEntityCoords(ped)
    local dx, dy = q.x - p.x, q.y - p.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.01 then dx, dy, len = 0.0, 1.0, 1.0 end
    dx, dy = dx / len, dy / len

    cam2 = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', p.x + dx * K.afstand, p.y + dy * K.afstand, p.z + K.hoejde, 0.0, 0.0, 0.0, K.fov, false, 2)
    PointCamAtCoord(cam2, p.x, p.y, p.z + K.maalHoejde)
    SetCamActiveWithInterp(cam2, cam1, K.tid, 1, 1)
    Wait(K.tid)

    SetNuiFocus(true, true)
    ui('kiosk', data)
end

RegisterNUICallback('vaelg', function(d, cb)
    local r = kald('vaelg', kioskLoc, d.metode)
    cb(r or { ok = false, msg = 'Ukendt fejl.' })
    if r and r.ok then SetTimeout(2600, lukKiosk) end
end)

RegisterNUICallback('luk', function(_, cb)
    cb('ok')
    CreateThread(lukKiosk)
end)

-- ── Opladning ───────────────────────────────────────────────────────────────
local function saetLadestik(veh)
    if not dyse or session then return end
    local o = dysePunkt(veh)
    local mal = GetOffsetFromEntityInWorldCoords(veh, o.x, o.y, o.z)
    if not fremdrift(2600, 'Sætter ladestik i…', mal) then return end
    local res = kald('start', VehToNet(veh), getFuel(veh))
    if not res or not res.ok then return notify(res and res.msg or 'Opladning kunne ikke startes.', 'error') end
    kontrol(dyse)
    session = { veh = veh, loc = dyseLoc }
    tilBil(veh)
    notify('Opladning startet.', 'success')
end

local function fjernLadestik()
    if not session then return end
    local o = dysePunkt(session.veh)
    local mal = GetOffsetFromEntityInWorldCoords(session.veh, o.x, o.y, o.z)
    if fremdrift(1800, 'Tager ladestik ud…', mal) then TriggerServerEvent('bt_lad:server:stop') end
end

RegisterNetEvent('bt_lad:client:progress', function(p)
    if not session then return end
    if DoesEntityExist(session.veh) then setFuel(session.veh, p.fuel) end
    p.vis = hudSynlig
    ui('hud', p)
end)

local aarsager = {
    fuld = { 'Batteriet er fuldt opladet.', 'success' },
    manuel = { 'Opladningen er afsluttet.', 'success' },
    saldo = { 'Opladningen stoppede – ikke penge nok.', 'error' },
    bil = { 'Køretøjet blev fjernet – opladningen er stoppet.', 'error' },
    afbrudt = { 'Opladningen blev afbrudt.', 'error' },
}

RegisterNetEvent('bt_lad:client:ended', function(r)
    session, hudSynlig = nil, false
    ui('hudSkjul')
    if r.kwh > 0 then ui('kvittering', r) end
    local a = aarsager[r.aarsag]
    if a then notify(a[1], a[2]) end
    if dyse and DoesEntityExist(dyse) and r.aarsag ~= 'afbrudt' then
        kontrol(dyse)
        CreateThread(tilHaandGlat)
    end
    if r.kwh > 0 and r.aarsag ~= 'afbrudt' then PlaySoundFrontend(-1, 'CHALLENGE_UNLOCKED', 'HUD_AWARDS', true) end
end)

-- biler under opladning (tråd kører kun mens der er biler i listen)
local function startOpladerTraad()
    if opladerTraad then return end
    opladerTraad = true
    CreateThread(function()
        while next(oplader) do
            for veh in pairs(oplader) do
                if DoesEntityExist(veh) then
                    if NetworkGetEntityOwner(veh) == PlayerId() then
                        SetVehicleUndriveable(veh, true)
                        SetVehicleEngineOn(veh, false, true, true)
                    end
                else
                    oplader[veh] = nil
                end
            end
            Wait(500)
        end
        opladerTraad = false
    end)
end

AddStateBagChangeHandler('btLadOplader', nil, function(bag, _, val)
    local veh = hentEntity(bag)
    if veh == 0 then return end
    if val then
        oplader[veh] = true
        startOpladerTraad()
    else
        oplader[veh] = nil
    end
end)

RegisterNetEvent('bt_lad:client:driveable', function(netId)
    if not NetworkDoesEntityExistWithNetworkId(netId) then return end
    local veh = NetworkGetEntityFromNetworkId(netId)
    if veh ~= 0 and DoesEntityExist(veh) then
        oplader[veh] = nil
        SetVehicleUndriveable(veh, false)
    end
end)

-- ── Props ───────────────────────────────────────────────────────────────────
local function spawnProp(id)
    if props[id] and DoesEntityExist(props[id]) then return end
    local model = `electric_charger`
    RequestModel(model)
    local t = GetGameTimer() + 5000
    while not HasModelLoaded(model) and GetGameTimer() < t do Wait(10) end
    if not HasModelLoaded(model) then return end
    local s = ST[id]
    local o = CreateObject(model, s.pos.x, s.pos.y, s.pos.z, false, false, false)
    SetEntityHeading(o, s.h - 180.0)
    FreezeEntityPosition(o, true)
    SetModelAsNoLongerNeeded(model)
    props[id] = o
    for e, sid in pairs(dyseStation) do
        if sid == id and DoesEntityExist(e) then lavRope(id, e) end
    end
end

local function fjernProp(id)
    dropRope(id)
    if props[id] then
        if DoesEntityExist(props[id]) then DeleteEntity(props[id]) end
        props[id] = nil
    end
end

-- ── Interaktion (tast via RegisterKeyMapping – ingen per-frame polling) ─────
local function saetCtx(nytt)
    local key = nytt and (nytt.typ .. (nytt.id or '') .. (nytt.veh or '')) or nil
    if key == ctxKey then ctx = nytt return end
    ctx, ctxKey = nytt, key
    if nytt then
        ui('prompt', { tast = Config.Tast, tekst = nytt.tekst })
    else
        ui('promptSkjul')
    end
end

local function tryk()
    if optaget or uiAaben or not ctx then return end
    local c = ctx
    CreateThread(function()
        if c.typ == 'kiosk' then aabenKiosk(c.id)
        elseif c.typ == 'tilbage' then TriggerServerEvent('bt_lad:server:tilbage')
        elseif c.typ == 'saet' then saetLadestik(c.veh)
        elseif c.typ == 'fjern' then fjernLadestik() end
    end)
end

RegisterCommand('btlad_brug', tryk, false)
RegisterKeyMapping('btlad_brug', 'Ladestation: brug / ladestik', 'keyboard', Config.Tast)

CreateThread(function()
    if Config.Blips then
        for i = 1, #ST do
            local b = AddBlipForCoord(ST[i].pos.x, ST[i].pos.y, ST[i].pos.z)
            SetBlipSprite(b, 361)
            SetBlipDisplay(b, 4)
            SetBlipScale(b, 0.8)
            SetBlipColour(b, 2)
            SetBlipAsShortRange(b, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName('Ladestation')
            EndTextCommandSetBlipName(b)
        end
    end

    local A = Config.Afstand
    while true do
        local ped = PlayerPedId()
        local pc = GetEntityCoords(ped)
        local nid, nd = nil, 1e9

        for id = 1, #ST do
            local p = ST[id].pos
            local d = #(vec2(pc.x - p.x, pc.y - p.y))
            if d < nd and math.abs(pc.z - p.z) < 6.0 then nid, nd = id, d end
            if d < A.spawn then
                if not props[id] then spawnProp(id) end
            elseif d > A.spawn + 30.0 and props[id] then
                fjernProp(id)
            end
        end

        -- rydder op hvis ladestikket forsvandt, eller kablet er for kort
        if dyse and not session then
            if not DoesEntityExist(dyse) or not dyseLoc then
                dyse, dyseLoc, betaling = nil, nil, nil
            else
                local p = ST[dyseLoc].pos
                if #(pc - p) > A.kabel then
                    notify('Kablet er for kort – ladestikket blev lagt tilbage.', 'error')
                    TriggerServerEvent('bt_lad:server:tilbage')
                end
            end
        end

        -- ladepanel kun i nærheden af stationen
        if session then
            local skal = #(pc - ST[session.loc].pos) <= A.hud
            if skal ~= hudSynlig then
                hudSynlig = skal
                ui('hudVis', { vis = skal })
            end
        end

        -- hvad kan man gøre lige nu?
        local nytt
        if not uiAaben and not optaget then
            if session then
                if DoesEntityExist(session.veh) and #(pc - GetEntityCoords(session.veh)) < 4.0 then
                    nytt = { typ = 'fjern', veh = session.veh, tekst = 'Afslut opladning' }
                end
            elseif dyse then
                if nid and nd <= A.interaktion then
                    nytt = { typ = 'tilbage', id = nid, tekst = 'Hæng ladestik tilbage' }
                else
                    local veh = GetClosestVehicle(pc.x, pc.y, pc.z, 3.5, 0, 70)
                    if veh ~= 0 and elSet[GetEntityModel(veh)] and not Entity(veh).state.btLadOplader
                        and #(GetEntityCoords(veh) - ST[dyseLoc].pos) <= A.biltilLader then
                        nytt = { typ = 'saet', veh = veh, tekst = 'Sæt ladestik i' }
                    end
                end
            elseif nid and nd <= A.interaktion and not GlobalState[('btLadBrug:%s'):format(nid)] then
                nytt = { typ = 'kiosk', id = nid, tekst = 'Brug ladestander' }
            end
        end
        saetCtx(nytt)

        if nd > 200.0 and not dyse and not session then Wait(1500)
        elseif nd < 40.0 or dyse or session then Wait(250)
        else Wait(750) end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for id in pairs(ropes) do dropRope(id) end
    for id in pairs(props) do fjernProp(id) end
    if uiAaben then
        SetNuiFocus(false, false)
        RenderScriptCams(false, false, 0, true, false)
    end
end)
