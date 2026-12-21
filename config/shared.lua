-- Client-visible configuration: models, geometry, visuals, scenes, targets and HUD.
-- Gameplay values that players must not read (loot odds, prices, routes, buyer spots) live in config/server.lua.

Config = {}

Config.Debug = false

-- Equipment item names, read by the server checks and the client's third-eye options alike.
Config.Items = {
    card = 'th_dispatch_card', -- needed at the terminal, consumed by a successful hack
    grinder = 'th_angle_grinder',
    thermite = 'thermite',     -- the stock ox_inventory item
}

Config.Models = {
    containers = {
        'tr_prop_tr_container_01a', 'tr_prop_tr_container_01b', 'tr_prop_tr_container_01c',
        'tr_prop_tr_container_01d', 'tr_prop_tr_container_01e', 'tr_prop_tr_container_01f',
        'tr_prop_tr_container_01g', 'tr_prop_tr_container_01h', 'tr_prop_tr_container_01i',
    },
    containerCollision = 'tr_prop_tr_cont_coll_01a', -- body plus both doors open at 90 degrees
    lock = 'tr_prop_tr_lock_01a',
    grinder = 'tr_prop_tr_grinder_01a',
    table = 'tr_prop_tr_table_vault_01a',
    searchCrate = 'tr_prop_tr_mil_crate_02',
    cargoCrates = 'tr_prop_tr_crates_sam_01a',
    brakeBox = 'h4_prop_h4_lever_box_01a',
    brakeCabinet = 'tr_prop_tr_elecbox_01a',
    signal = 'prop_rail_signals02',
    terminal = 'tr_prop_tr_elecbox_01a',
    usb = 'ch_prop_ch_usb_drive01x',
    phone = 'prop_phone_ing',
    thermite = 'hei_prop_heist_thermite',
    tablet = 'prop_cs_tablet',
}

-- Container colour comes from the object tint (SetObjectTextureVariation), not the 01a-01i model:
-- all nine models share one palette whose rows are these colours.
Config.Colours = { [0] = 'Red', [1] = 'Green', [2] = 'Orange', [3] = 'Blue' }

-- Car-local geometry of freightcar2, measured from the game drawable: well floor top at Z -0.27 spanning
-- Y -6.21..6.11, end platforms at Y +-6.35..9.16 with tops at Z 0.56 (walkway plates 0.65). Each end platform
-- carries two air tanks at X +-0.69..1.28, Y +-6.95..8.07, up to Z 1.05. Tune in game with /thdebug nudge.
Config.Layout = {
    slots = {
        [1] = { off = vec3(0.0, 4.27, -0.27), heading = 0.0 },    -- front; doors face the car centre
        [2] = { off = vec3(0.0, -4.25, -0.27), heading = 180.0 }, -- rear; doors face the car centre
    },
    -- Container-local points, from the breach animation's start offsets.
    lock = vec3(0.0, -1.813, 1.194),
    lockSize = 0.4,
    door = vec3(0.0, -1.86, 1.3),
    doorSize = 0.9,
    breachStart = vec3(0.118, -2.668, 1.0),
    -- Container-local. The inner floor is at Z 0.19 and the vault table top 0.85 above that (measured). Wide piles
    -- (cash, coke: 0.82 m) get two places on the 1.74 m table so they do not run into each other.
    interiors = {
        vault = {
            table = { off = vec3(0.0, 1.2, 0.19), heading = 0.0 },
            slots = { vec3(-0.55, 1.2, 1.05), vec3(0.0, 1.2, 1.05), vec3(0.55, 1.2, 1.05) },
            search = { off = vec3(-0.75, -0.9, 0.19), heading = 0.0 },
        },
        vaultWide = {
            table = { off = vec3(0.0, 1.2, 0.19), heading = 0.0 },
            slots = { vec3(-0.44, 1.2, 1.05), vec3(0.44, 1.2, 1.05) },
            search = { off = vec3(-0.75, -0.9, 0.19), heading = 0.0 },
        },
        crates = {
            slots = { vec3(-0.55, 0.9, 0.19), vec3(0.55, 0.9, 0.19) },
            search = { off = vec3(-0.75, -0.9, 0.19), heading = 0.0 },
        },
    },
    cargoCrates = { off = vec3(0.0, 0.0, 0.0), heading = 0.0 }, -- slot-local, for ordinary crate units
    -- The lever box hangs on a cabinet at the front of the well, facing the walkway between the air tanks. The lever
    -- clip starts the player 0.633 m in front of the box and 0.506 m below it, so the box sits at chest height.
    brake = {
        car = 1,
        off = vec3(0.11, 6.83, 2.16), heading = 180.0,
        cabinet = { off = vec3(0.0, 6.62, 0.65), heading = 180.0 },
    },
    guards = {
        riders = {
            { car = 1, off = vec3(0.6, 8.3, 0.56), heading = 0.0 },
            { car = -1, off = vec3(-0.6, -8.3, 0.56), heading = 180.0 }, -- negative car = counted from the last carriage
        },
        deploy = {
            { car = 2, off = vec3(4.5, 0.0, 0.0), heading = 270.0, ground = true },
            { car = 3, off = vec3(-4.5, 2.0, 0.0), heading = 90.0, ground = true },
            { car = 4, off = vec3(4.5, -3.0, 0.0), heading = 270.0, ground = true },
            { car = 3, off = vec3(0.0, 8.0, 0.56), heading = 0.0 },
            { car = 1, off = vec3(-0.6, 8.3, 0.56), heading = 0.0 },
            { car = -1, off = vec3(0.6, -8.3, 0.56), heading = 180.0 },
        },
        reinforce = {
            { off = vec3(6.0, 14.0, 0.0), heading = 180.0, ground = true },
            { off = vec3(-6.0, 14.0, 0.0), heading = 180.0, ground = true },
            { off = vec3(0.0, 18.0, 0.0), heading = 180.0, ground = true },
        },
    },
}

Config.Visuals = {
    -- layout: a Config.Layout.interiors entry. yaw: degrees the model turns relative to the container.
    loot = {
        gold = { label = 'Gold Bars', model = 'h4_prop_h4_gold_stack_01a', grab = 'table', layout = 'vault', icon = 'fa-solid fa-coins' },
        cash = { label = 'Cash', model = 'h4_prop_h4_cash_stack_01a', grab = 'table', layout = 'vaultWide', icon = 'fa-solid fa-money-bill-wave' },
        diamonds = { label = 'Diamond Jewelry', model = 'h4_prop_h4_necklace_01a', grab = 'table', layout = 'vault', icon = 'fa-solid fa-gem' },
        bonds = { label = 'Bearer Bonds', model = 'h4_prop_h4_cash_bon_01a', grab = 'table', layout = 'vault', icon = 'fa-solid fa-file-invoice-dollar' },
        electronics = { label = 'Military Electronics', model = 'm23_1_prop_m31_crate_tech_01a', grab = 'generic', layout = 'crates', yaw = 90.0, icon = 'fa-solid fa-microchip' },
        contraband = { label = 'Contraband', model = 'h4_prop_h4_coke_stack_01a', grab = 'table', layout = 'vaultWide', icon = 'fa-solid fa-cubes' },
    },
}

Config.Scenes = {
    breach = {
        dict = 'anim@scripted@player@mission@tunf_train_ig1_container_p1@male@',
        durationMs = 11400,
        -- Phase windows of the one clip, with no duffel bag. The grinder clip only holds the grinder between its own
        -- create (0.1228) and delete (0.5760) tags and parks it under the scene outside them. The cut starts after
        -- the bag rummage (0.1035) with a 0.25 s blend that lands on create, and ends just after delete. The doors
        -- start after the bag pickup (0.6448), one 0.67 s blend before the door grab (0.7305).
        segments = {
            cut = { from = 0.105, to = 0.58, blendIn = 4.0 },
            open = { from = 0.67, to = 1.0 },
        },
        clips = { player = 'action', container = 'action_container', lock = 'action_lock', grinder = 'action_angle_grinder' },
        grinderBone = 'Disk_01',
        -- The grinder clip's own fx_on and fx_off tags: the disc settles on the lock, then the lock drops.
        sparks = { asset = 'scr_tn_tr', name = 'scr_tn_tr_angle_grinder_sparks', from = 0.3129, to = 0.4561 },
        -- Replayed only if the clip's own audio tags prove silent in FiveM.
        sounds = {
            { at = 0.286, name = 'Anim_Missions_TUNF_TRAIN_IG1_CONTAINER_Angle_Grinder_master' },
            { at = 0.446, name = 'Anim_Missions_TUNF_TRAIN_IG1_CONTAINER_Lock_Collision_master' },
            { at = 0.731, name = 'Anim_Missions_TUNF_TRAIN_IG1_CONTAINER_Grab_Container_Door_master' },
        },
        playSounds = false,
    },
    thermite = {
        dict = 'anim@heists@ornate_bank@thermal_charge',
        -- With no duffel bag: the player is already crouched at 0.157 and the default 0.67 s blend lands as the
        -- charge rises into the hands (0.24). The window ends after the last keypad press (0.537), before the
        -- player reaches back for the bag (0.56).
        from = 0.157, to = 0.55,
        clips = { player = 'thermal_charge', charge = 'bomb_thermal_charge' },
        smoke = { asset = 'scr_tn_tr', name = 'scr_tn_tr_door_smoke' },
        explosion = { asset = 'scr_tn_tr', name = 'scr_tn_tr_door_explosion' },
        -- Every wave sits in a resident bank, so no audio bank is requested. dev/tools/asset-probe.ps1 proves each pair.
        blast = {
            { set = 'dlc_ch_heist_thermal_charge_sounds', name = 'keypad_break' },
            { set = 'dlc_heists_ornate_bank_finale_sounds', name = 'gate_lock_break' },
        },
    },
    grab = {
        -- A two-handed grab at waist height, no bag. The pile stays on the table and vanishes as the hands close on
        -- it (`takeAt`, the clip's prop delete tag), and the grab commits there. `stand` is the scene origin from the
        -- pile: 0.863 m toward the doors (the clip's prop offset) and down to the container floor, so the player
        -- stands between the doors and the table. `durationMs` is the clip's length; the asset probe prints both.
        -- `minMs` is the server's floor from claim to commit and must stay under the client's commit moment.
        table = {
            dict = 'anim@scripted@player@freemode@gen_grab@male@', clip = 'med_2h', takeAt = 0.383, durationMs = 2000,
            minMs = 600, stand = vec3(0.0, -0.863, -0.86),
        },
        generic = { dict = 'pickup_object', clip = 'pickup_low', durationMs = 2200, minMs = 2000 },
    },
    -- The casino keypad hack, no bag: a USB stick goes into the terminal, then the puzzle runs on the phone. Each
    -- prop plays <clip>_<model>. `shown` holds when each prop is in the hands, from the prop clips' create and delete
    -- tags.
    hack = {
        dict = 'anim_heist@hs3f@ig1_hack_keypad@male@',
        clips = {
            enter = 'action_var_01', loop = 'hack_loop_var_01',
            solved = 'success_react_exit_var_01', failed = 'fail_react_quick',
        },
        props = { 'usb', 'phone' }, -- Config.Models keys
        shown = {
            enter = { usb = { from = 0.172 }, phone = { from = 0.697 } },
            solved = { usb = { to = 0.650 }, phone = { to = 0.293 } },
            failed = { usb = { to = 0.648 }, phone = { to = 0.288 } },
        },
        origin = vec3(0.14, -0.35, 1.36), -- terminal-local: the stick's port on the front face, at chest height
    },
    search = { dict = 'amb@prop_human_bum_bin@idle_b', clip = 'idle_d', durationMs = 5000 },
    brake = {
        dict = 'anim@scripted@heist@ig2_hand_lever@male@',
        clips = { enter = 'enter', exit = 'exit', leverEnter = 'enter_lever', leverExit = 'exit_lever' },
        durationMs = 2500,
        fx = { asset = 'scr_tn_tr', name = 'scr_exp_train_brake' },
        sound = 'Freight_Train_Robbery_Exp_Train_Brake_mt',
    },
    sale = { dict = 'mp_common', player = 'givetake1_a', buyer = 'givetake1_b' },
    -- Manifest tablet held in the left hand (PH_L_Hand). Tune the hold in game if the tablet clips the fingers.
    tablet = {
        dict = 'amb@code_human_in_bus_passenger_idles@female@tablet@base', clip = 'base',
        bone = 60309, offset = vec3(0.03, 0.002, -0.0), rotation = vec3(10.0, 160.0, 0.0),
        raiseMs = 500,
    },
}

Config.Targets = {
    contact = {
        distance = 2.5,
        ask = { label = 'Ask About Work', icon = 'fa-solid fa-comments' },
        join = { label = 'Join the Crew', icon = 'fa-solid fa-user-plus' },
        start = { label = 'Start the Job', icon = 'fa-solid fa-play' },
        leave = { label = 'Leave the Job', icon = 'fa-solid fa-person-walking-arrow-right' },
    },
    terminal = { label = 'Access Rail Dispatch', icon = 'fa-solid fa-laptop-code', distance = 1.8 },
    brake = { label = 'Pull Emergency Brake', icon = 'fa-solid fa-hand', distance = 1.8 },
    inspect = { label = 'Inspect Container', icon = 'fa-solid fa-magnifying-glass', distance = 3.0 },
    cut = { label = 'Cut Security Lock', icon = 'fa-solid fa-bolt', distance = 1.6 },
    thermite = { label = 'Place Thermite', icon = 'fa-solid fa-fire', distance = 1.6 },
    open = { label = 'Open Container Doors', icon = 'fa-solid fa-door-open', distance = 2.2 },
    collect = { label = 'Collect %s', icon = 'fa-solid fa-hand-holding-dollar', distance = 1.6, offsetSize = 0.25 }, -- offsetSize: aim radius around each pile, under half the gap between piles
    search = { label = 'Search Remaining Cargo', icon = 'fa-solid fa-box-open', distance = 2.0 },
    cargo = { label = 'Inspect Cargo', icon = 'fa-solid fa-boxes-stacked', distance = 3.0 },
    sell = { label = 'Sell Goods', icon = 'fa-solid fa-handshake', distance = 2.5 },
}

Config.UI = {
    tracker = { anchor = 'top-right', offsetX = 1.6, offsetY = 3.2, scale = 1.0 }, -- offsets in % of the screen
    safeZone = true,              -- shrink offsets by the game's safe-zone setting
    cinematicCommand = 'thhud',   -- any player: hide the heist HUD for clean footage
    toasts = true,
}

Config.Render = {
    loopMs = 500,
    detachWhenStopped = false, -- fallback: spawn stopped-train props as frozen world objects
}
