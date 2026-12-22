fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'bt_ladestation'
author 'Betim'
description 'Ladestationer til elbiler – standalone, kontant/kort, live ladetid, pris og kvittering'
version '2.0.0'

shared_script 'config.lua'
server_script 'server/app.lua'

-- kvitteringer gemmes her (oprettes automatisk ved første opladning)
file 'serverdata/.keep'
client_script 'client/main.lua'
client_script 'client/phone.lua'
server_scripts { 'server/bridge.lua', 'server/main.lua' }

ui_page 'web/index.html'
files { 'web/index.html', 'web/style.css', 'web/app.js' }

files { 'app/index.html', 'app/style.css', 'app/app.js' }

data_file 'DLC_ITYP_REQUEST' 'stream/[electric_nozzle]/electric_nozzle_typ.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/[electric_charger]/electric_charger_typ.ytyp'
