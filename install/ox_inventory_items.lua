-- Item definitions for spacex-train-heist.
-- Copy the lines between BEGIN and END into the table returned by ox_inventory/data/items.lua (do not replace the
-- file), then copy install/images/*.png into ox_inventory/web/images/ (ox_inventory loads <item name>.png by default).
-- `thermite` is not listed: the resource uses the stock ox_inventory item of that name.
return {
-- BEGIN spacex-train-heist items
['th_angle_grinder'] = {
    label = 'Angle Grinder',
    description = 'Cordless grinder with a cutting disc. Cuts padlocks and container seals.',
    weight = 2400,
    stack = false,
    close = true,
},
['th_dispatch_card'] = {
    label = 'Cloned Dispatch Card',
    description = 'A railway dispatcher keycard, cloned for one use at a rail terminal.',
    weight = 20,
    stack = false,
    close = true,
},
['th_gold_bar'] = {
    label = 'Stamped Gold Bar',
    description = 'Bullion bar stamped with a freight consignment number. Hard to move legally.',
    weight = 1000,
    stack = true,
    close = false,
},
['th_cash_bundle'] = {
    label = 'Cash Roll',
    description = 'A tight roll of banded notes from a freight cash shipment.',
    weight = 500,
    stack = true,
    close = false,
},
['th_diamonds'] = {
    label = 'Diamond Jewelry',
    description = 'Set stones from a sealed jewelry consignment.',
    weight = 150,
    stack = true,
    close = false,
},
['th_bonds'] = {
    label = 'Bearer Bonds',
    description = 'Unregistered bearer bonds. Whoever holds them owns them.',
    weight = 100,
    stack = true,
    close = false,
},
['th_electronics'] = {
    label = 'Military Electronics',
    description = 'Export-controlled guidance boards in a padded transit case.',
    weight = 3000,
    stack = true,
    close = false,
},
['th_contraband'] = {
    label = 'Contraband Brick',
    description = 'A tightly wrapped brick hidden inside a freight shipment.',
    weight = 1000,
    stack = true,
    close = false,
},
-- END spacex-train-heist items
}
