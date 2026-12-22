Config = {}

Config.Navn = 'EnergiPlus'          

Config.Framework = 'auto'

Config.Custom = {
    saldo = function(src, method) return 0 end,          
    betal = function(src, method, beloeb) return false end,   
}
Config.Fuel = 'auto'
Config.FuelResource = nil       
Config.FuelType = nil          

Config.Tast = 'E'              
Config.Debug = false

Config.DyseModeller = {
    -- [`tezeract`] = { offset = vec3(0.04, 0.1, 0.0), rotation = vec3(0.0, 0.0, 90.0) },
}

Config.Holder = vec3(0.0, 0.28, 0.62)

Config.Blips = true


Config.Knogler = { 'petrolcap', 'petroltank_l', 'petroltank' }

-- Biler der kan lades
Config.ElBiler = {
    `surge`, `iwagen`, `voltic`, `voltic2`, `raiden`, `cyclone`, `tezeract`,
    `neon`, `omnisegt`, `caddy`, `caddy2`, `caddy3`, `airtug`, `rcbandito`,
    `imorgon`, `dilettante`, `khamelion`,
}

Config.Pris = {
    perKwh     = 6.0,  
    batteriKwh = 60.0, 
    minSaldo   = 25,   
}

Config.Opladning = {
    procentPerSekund = 0.5,  
    tickMs           = 1000,
}

Config.Afstand = {
    interaktion = 2.4,    
    kiosk       = 5.0,   
    kabel       = 8.0,    
    biltilLader = 14.0,   
    hud         = 20.0,  
    spawn       = 90.0,   
}

Config.Kamera = {
    afstand   = 1.0,   
    hoejde    = 1.25,  
    maalHoejde = 1.2, 
    fov       = 42.0,
    tid       = 1200, 
}

Config.Dyse = {
    offset   = vec3(0.04, 0.0, 0.0),
    rotation = vec3(0.0, 0.0, 90.0),
}

Config.Stationer = {
    vector4(175.9, -1546.65, 28.26, 224.29),
    vector4(-51.09, -1767.02, 28.26, 47.16),
    vector4(-514.06, -1216.25, 17.46, 66.29),
    vector4(-704.64, -935.71, 18.21, 90.02),
    vector4(279.79, -1237.35, 28.35, 181.07),
    vector4(834.27, -1028.7, 26.16, 88.39),
    vector4(1194.41, -1394.44, 34.37, 270.3),
    vector4(1168.38, -323.56, 68.3, 280.22),
    vector4(633.64, 247.22, 102.3, 60.29),
    vector4(-1420.51, -278.76, 45.26, 137.35),
    vector4(-2080.61, -338.52, 12.26, 352.21),
    vector4(-98.12, 6403.39, 30.64, 141.49),
    vector4(181.14, 6636.17, 30.61, 179.96),
    vector4(1714.14, 6425.44, 31.79, 155.94),
    vector4(1703.57, 4937.23, 41.08, 55.74),
    vector4(1994.54, 3778.44, 31.18, 215.25),
    vector4(1770.86, 3337.97, 40.43, 301.1),
    vector4(2690.25, 3265.62, 54.24, 58.98),
    vector4(1208.26, 2649.46, 36.85, 222.32),
    vector4(1033.32, 2662.91, 38.55, 95.38),
    vector4(267.96, 2599.47, 43.69, 5.8),
    vector4(50.21, 2787.38, 56.88, 147.2),
    vector4(-2570.04, 2317.1, 32.22, 21.29),
    vector4(2545.81, 2586.18, 36.94, 83.74),
    vector4(2561.24, 357.3, 107.62, 266.65),
    vector4(-1819.22, 798.51, 137.16, 315.13),
    vector4(-341.63, -1459.39, 29.76, 271.73),
}

local function startet(n) return GetResourceState(n) == 'started' end

local fuelCache
function Config.fuelModus()
    if fuelCache then return fuelCache[1], fuelCache[2] end
    local m, r = Config.Fuel, Config.FuelResource
    if m == 'auto' then
        if startet('ox_fuel') or startet('Renewed-Fuel') then m = 'statebag'
        else
            m = 'native'
            for _, n in ipairs({ 'LegacyFuel', 'ps-fuel', 'cdn-fuel' }) do
                if startet(n) then m, r = 'export', n break end
            end
        end
    end
    fuelCache = { m, r }
    return m, r
end
