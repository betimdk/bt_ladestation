Bridge = {}

local fw, ESX, QB
local rid = 0

local function log(...) if Config.Debug then print('[bt_ladestation]', ...) end end
local function startet(n) return GetResourceState(n) == 'started' end

local function find()
    if fw then return fw end
    fw = Config.Framework
    if fw == 'auto' then
        if startet('es_extended') then fw = 'esx'
        elseif startet('qbx_core') or startet('qb-core') then fw = 'qb'
        elseif startet('vrp') or startet('vRP') then fw = 'vrp'
        else fw = 'none' end
    end
    if fw == 'esx' then
        ESX = exports['es_extended']:getSharedObject()
    elseif fw == 'qb' then
        QB = startet('qbx_core') and exports['qbx_core'] or exports['qb-core']:GetCoreObject()
    end
    print(('[bt_ladestation] framework: %s'):format(fw))
    if fw == 'none' then print('[bt_ladestation] intet framework fundet – opladning er GRATIS. Sæt Config.Framework eller Config.Custom.') end
    return fw
end

local function vrp(member, ...)
    rid = rid + 1
    local my, res = rid, nil
    local ident = GetCurrentResourceName()
    local h = AddEventHandler(('vRP:%s:proxy_res'):format(ident), function(r, rets)
        if r == my then res = rets end
    end)
    TriggerEvent('vRP:proxy', member, { ... }, ident, my)
    RemoveEventHandler(h)
    return res and res[1]
end

local function qbPlayer(src)
    return QB.GetPlayer and QB:GetPlayer(src) or QB.Functions.GetPlayer(src)
end

local function _saldo(src, m)
    local f = find()
    if f == 'esx' then
        local p = ESX.GetPlayerFromId(src)
        if not p then return 0 end
        return m == 'cash' and p.getMoney() or p.getAccount('bank').money
    elseif f == 'qb' then
        local p = qbPlayer(src)
        return p and p.PlayerData.money[m] or 0
    elseif f == 'vrp' then
        local id = vrp('getUserId', src)
        if not id then return 0 end
        return (m == 'cash' and vrp('getMoney', id) or vrp('getBankMoney', id)) or 0
    elseif f == 'custom' then
        return Config.Custom.saldo(src, m) or 0
    end
    return 999999
end

local function _betal(src, m, b)
    if b <= 0 then return true end
    local f = find()
    if f == 'esx' then
        local p = ESX.GetPlayerFromId(src)
        if not p then return false end
        if m == 'cash' then
            if p.getMoney() < b then return false end
            p.removeMoney(b, 'Ladestation')
        else
            if p.getAccount('bank').money < b then return false end
            p.removeAccountMoney('bank', b, 'Ladestation')
        end
        return true
    elseif f == 'qb' then
        local p = qbPlayer(src)
        return p and p.Functions.RemoveMoney(m, b, 'ladestation') or false
    elseif f == 'vrp' then
        local id = vrp('getUserId', src)
        if not id then return false end
        if m == 'cash' then return vrp('tryPayment', id, b) and true or false end
        local bank = vrp('getBankMoney', id) or 0
        if bank < b then return false end
        vrp('setBankMoney', id, bank - b)
        return true
    elseif f == 'custom' then
        return Config.Custom.betal(src, m, b) and true or false
    end
    return true
end

function Bridge.saldo(src, m)
    local ok, r = pcall(_saldo, src, m)
    if not ok then log('saldo fejl:', r) return 0 end
    return tonumber(r) or 0
end

function Bridge.betal(src, m, b)
    local ok, r = pcall(_betal, src, m, b)
    if not ok then log('betal fejl:', r) return false end
    return r and true or false
end