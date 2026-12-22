local KVIT_MAPPE = 'serverdata'
local maxKvit = 500
local Kvit = {}

local aarsagNavn = {
    fuld    = 'Batteriet er fuldt opladet',
    manuel  = 'Opladning afsluttet',
    saldo   = 'Stoppet – ikke penge nok',
    bil     = 'Køretøjet blev fjernet',
    afbrudt = 'Opladning afbrudt',
}

App = {}

local function filSti(id)
    local sikkerId = id:gsub('[^%w_]', '_')
    return ('%s/%s.json'):format(KVIT_MAPPE, sikkerId)
end

local function laes(id)
    local res = GetCurrentResourceName()
    local raw = LoadResourceFile(res, filSti(id))
    if not raw or raw == '' then return nil end

    local ok, data = pcall(json.decode, raw)
    if not ok or type(data) ~= 'table' then return nil end
    return data
end

local function gem(id, liste)
    local res = GetCurrentResourceName()
    local ok, encoded = pcall(json.encode, liste)
    if not ok or not encoded then return end

    local gemt = SaveResourceFile(res, filSti(id), encoded, -1)
    if not gemt then
        print(('[bt_ladestation] kunne ikke gemme kvitteringer til %s'):format(filSti(id)))
    end
end

local function idFor(src)
    for _, id in ipairs(GetPlayerIdentifiers(src)) do
        if id:find('license:', 1, true) then return id end
    end
    return nil
end

function App.gemKvit(src, loc, r)
    local id = idFor(src)
    if not id then return end

    local list = laes(id) or {}
    table.insert(list, 1, {
        tid      = os.time(),
        kwh      = math.max(0, tonumber(r.kwh) or 0),
        pris     = tonumber(r.pris) or 0,
        metode   = r.metode,
        aarsag   = aarsagNavn[r.aarsag] or 'Afsluttet',
        station  = loc,
        fra      = math.floor(tonumber(r.fra) or 0),
        til      = math.floor(tonumber(r.til) or 0),
        varighed = tonumber(r.tid) or 0,
    })
    while #list > maxKvit do table.remove(list) end
    gem(id, list)
    Kvit[id] = list
end

function App.kvitteringer(src)
    local id = idFor(src)
    if not id then return {} end
    if not Kvit[id] then Kvit[id] = laes(id) or {} end
    return Kvit[id]
end

function App.data()
    local ZONER = {
        { x0 = -2900, x1 = -1600, y0 = -1200, y1 = 400,  navn = 'Pacific Bluffs' },
        { x0 = -1600, x1 = -800,  y0 = -1400, y1 = -400, navn = 'Del Perro' },
        { x0 = -1400, x1 = -400,  y0 = -600,  y1 = 600,  navn = 'Vinewood' },
        { x0 = -800,  x1 = 0,     y0 = -1800, y1 = -800, navn = 'Los Santos havn' },
        { x0 = -400,  x1 = 700,   y0 = -1600, y1 = -700, navn = 'Strawberry' },
        { x0 = 700,   x1 = 1600,  y0 = -1500, y1 = -700, navn = 'Downtown' },
        { x0 = 1000,  x1 = 1600,  y0 = -700,  y1 = 200,  navn = 'La Mesa' },
        { x0 = 1600,  x1 = 3400,  y0 = -900,  y1 = 1000, navn = 'Vespucci/Mirror Park' },
        { x0 = 2000,  x1 = 3400,  y0 = 3000,  y1 = 5200, navn = 'Blaine County' },
        { x0 = -3200, x1 = -1600, y0 = 2000,  y1 = 3600, navn = 'Chumash' },
        { x0 = 3000,  x1 = 3800,  y0 = 5000,  y1 = 6500, navn = 'Sandy Shores' },
        { x0 = 100,   x1 = 1400,  y0 = 6300,  y1 = 7200, navn = 'Paleto Bay' },
    }
    local function bydel(x, y)
        for _, z in ipairs(ZONER) do
            if x >= z.x0 and x <= z.x1 and y >= z.y0 and y <= z.y1 then return z.navn end
        end
        return 'San Andreas'
    end

    local stationer = {}
    for i, c in ipairs(Config.Stationer) do
        stationer[#stationer + 1] = {
            id = i, x = c.x, y = c.y, z = c.z,
            navn = ('%s · Ladestation %s'):format(bydel(c.x, c.y), i),
        }
    end
    return {
        pris      = Config.Pris.perKwh,
        batteri   = Config.Pris.batteriKwh,
        brand     = Config.Navn,
        hastighed = Config.Opladning.procentPerSekund,
        stationer = stationer,
    }
end

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for id, list in pairs(Kvit) do gem(id, list) end
end)