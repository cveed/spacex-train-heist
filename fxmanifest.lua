fx_version 'cerulean'
game 'gta5'
lua54 'yes'
use_experimental_fxv2_oal 'yes'

name 'spacex-train-heist'
description 'Freight train heist for Qbox: intercept a moving mission train, stop it, breach containers, sell the haul.'
version '0.1.0'

dependencies {
    'ox_lib',
    'ox_target',
    'ox_inventory',
    'qbx_core',
}

shared_scripts {
    '@ox_lib/init.lua',
    'config/shared.lua',
}

-- config/server.lua and data/routes.lua are server only: loot odds, prices, routes and buyers never reach clients.
server_scripts {
    'config/server.lua',
    'server/main.lua',
}

client_scripts {
    'client/main.lua',
}

ui_page 'html/index.html'

files {
    'core/*.lua',
    'client/*.lua',
    'client/scenes/*.lua',
    'html/index.html',
    'html/*.css',
    'html/*.js',
    'html/fonts/*.woff2',
    'html/img/*.svg',
}
