# SpaceX Train Heist

A freight train heist for [Qbox](https://github.com/Qbox-project) FiveM servers. A crew takes a contract, hacks a rail terminal, boards a moving freight train, and pulls its emergency brake. They then fight the guards, cut open the secured containers, and sell the loot to a black-market buyer before the police arrive.

Every in-world interaction uses ox_target. The server owns the heist state, checks every action, and pays every reward. One admin can stage and replay each scene alone for testing or recording.

> **Version 0.1.0 is a beta.** It passes its unit, lint, and smoke tests, and it has been played solo on a test server. It has not yet been tested with a full crew and police online. Report problems in the [issue tracker](../../issues).

## How the heist plays

1. **Contract.** A contact offers the job. The server checks the police on duty, the crew size, the cooldowns, and any entry fee or required items. The contact then hands over a cloned dispatch card.
2. **Depot hack.** At a rail depot, a player plugs a USB stick into the terminal and solves a signal-routing puzzle on the phone. A successful hack uses up the card and opens a manifest on a tablet. The manifest lists carriage codes, container colours, the secured containers, and the train's rough position and direction.
3. **Interception.** A mission train with a `freight2` locomotive and five `freightcar2` flatbeds enters the track upstream of one of six interception points. The crew has 90 to 180 seconds to reach it.
4. **Brake.** The crew boards the moving train and uses **Pull Emergency Brake** on a lever box. The train slows to a held stop. In signal mode, the hack stops the train instead.
5. **Guards.** Armed guards ride the train, and more deploy once it stops. Guards stay neutral until an alarm. After that, they fight the crew and anyone who attacks them, and they leave bystanders alone.
6. **Breach.** An angle grinder cuts the container lock with sparks, and the doors swing open. High-tier containers need thermite instead.
7. **Loot.** Gold, cash, diamonds, bonds, electronics, or contraband sit inside as physical props. A player collects each pile with a two-handed grab, and the pile disappears for every player.
8. **Police.** A breach, the brake, gunfire, and fights with guards each alert the police with a description and a map blip. Alerts are throttled per type and capped at six per heist.
9. **Sale.** A buyer, picked at random for each heist, is revealed once the crew escapes. The server checks what the player carries, removes it, and pays for it. A partial haul sells too.

Every ending removes the train, guards, props, targets, and blips. The endings are success, failed hack, missed train, abandoned heist, timeout, disconnect, and resource stop.

A compact objective tracker in the top-right corner shows the train, the secured containers, the guards, and the police timer. Any player can hide it with `/thhud` for clean footage.

## Requirements

| Dependency | Tested version | Notes |
|---|---|---|
| FiveM server with OneSync | | The train and guards are networked entities owned by the server. |
| Game build | 3258 | Set `sv_enforceGameBuild 3258`. The `freight2` locomotive needs build 3095 or later. |
| [qbx_core](https://github.com/Qbox-project/qbx_core) | 1.24.1 | Players, jobs, duty counts, and money. |
| [ox_lib](https://github.com/overextended/ox_lib) | 3.42.2 | Callbacks, commands, skill checks, progress bars, and notifications. |
| [ox_target](https://github.com/overextended/ox_target) | 1.18.1 | Every in-world interaction. |
| [ox_inventory](https://github.com/overextended/ox_inventory) | 2.48.1 | Items, capacity checks, and removal at the buyer. |
| [qbx_police](https://github.com/Qbox-project/qbx_police) | 1.0.0 | Optional. The default police alert adapter. |

The resource does not use oxmysql. It stores cooldowns in the server's key-value store (KVP).

## Install

1. Put the folder in your `resources` directory and name it `spacex-train-heist`. A ZIP download from GitHub extracts as `spacex-train-heist-main`, so rename it.
2. Add this line to `server.cfg`, below the lines that start ox_lib, ox_target, ox_inventory, and qbx_core:

	```cfg
	ensure spacex-train-heist
	```

3. Open `install/ox_inventory_items.lua`. Copy every entry between `-- BEGIN spacex-train-heist items` and `-- END spacex-train-heist items` into the `return { ... }` table of `ox_inventory/data/items.lua`. Thermite needs no entry, because the heist uses the stock `thermite` item.
4. Copy `install/images/*.png` into `ox_inventory/web/images/`. ox_inventory finds each image by item name.
5. Grant the admin permission if your server does not grant it already:

	```cfg
	add_ace group.admin admin allow
	```

6. Restart the server. ox_inventory reads its item list only at start.

## Configure

| File | Loaded by | Contents |
|---|---|---|
| `config/shared.lua` | Server and every client | Models, carriage layout, loot visuals, scenes, target labels and icons, and the HUD position. |
| `config/server.lua` | Server only | Contacts, depots, buyers, prices, loot odds, train, guards, dispatch, timers, cooldowns, and admin mode. |
| `data/routes.lua` | Server only | The interception points and their approach paths along real track. |

Loot odds, prices, and routes stay in server-only files, so clients never download them.

### Common settings

| Setting | Default | Effect |
|---|---|---|
| `ServerConfig.Contract.minPolice` | `3` | Police on duty needed to take the job. |
| `ServerConfig.Contract.crew` | `{ min = 1, max = 4 }` | Crew size. |
| `ServerConfig.Contract.fee` | `{ amount = 0, account = 'cash' }` | Price to take the job. |
| `ServerConfig.Contract.requiredItems` | `{}` | Items a player needs to take the job, for example `{ th_angle_grinder = 1 }`. |
| `ServerConfig.Contract.cooldowns` | `global = 45, player = 90, failedHack = 15, missedTrain = 20` | Cooldowns in minutes. |
| `ServerConfig.Hack` | `attempts = 3, size = 5, seconds = 45` | Puzzle attempts, grid size from 4 to 7, and time limit. |
| `ServerConfig.Train.mode` | `'chase'` | `'chase'` makes the crew board and brake. `'signal'` makes the hack stop the train. |
| `ServerConfig.Cargo.secured` | `{ min = 1, max = 3 }` | Secured containers per train. |
| `ServerConfig.Cargo.highTierChance` | `0.3` | Chance that a secured container needs thermite. |
| `ServerConfig.Cargo.loot` | six loot kinds | Weight, item, count, and pile count of each loot kind. |
| `ServerConfig.Prices.items` | see the file | Sale price of each item. The buyer pays into `ServerConfig.Prices.account`. |
| `ServerConfig.Guards.difficulty` | `'standard'` | Picks the guard profile, `'standard'` or `'hard'`. Each profile sets models, weapon, health, armour, accuracy, and combat style. |
| `ServerConfig.Guards.riders` | `2` | Guards on the moving train. |
| `ServerConfig.Guards.deploy` | `4` | Guards that deploy once the train stops. |
| `ServerConfig.Guards.waves` | `max = 2, perWave = 3, everySeconds = 75, belowAlive = 2` | Up to 2 reinforcement waves of 3 guards. A wave arrives 75 seconds after the stop or the previous wave, or sooner once fewer than 2 guards are alive. |
| `ServerConfig.Dispatch.adapter` | `'qbx_police'` | `'qbx_police'`, `'custom'`, or `'none'`. |
| `ServerConfig.Dispatch.triggers` | all on except `hack_failed` | Which events alert the police. |
| `ServerConfig.Timers` | see the file | Time limit of every stage, in seconds. |
| `ServerConfig.Admin.enabled` | `true` | Registers the admin commands and panel. |
| `Config.UI.tracker` | `anchor = 'top-right', scale = 1.0` | Position and size of the objective tracker. |
| `Config.Debug` | `false` | Debug output. |

### Use another dispatch resource

Set `ServerConfig.Dispatch.adapter = 'custom'`, and give `ServerConfig.Dispatch.custom` a function. The function runs on the server and receives one table:

```lua
ServerConfig.Dispatch.custom = function(alert)
	-- alert = { code = 'breach', title = 'Freight Breach', description = '...',
	--	coords = vector3(...), radius = 120, durationMs = 180000, heistId = 7 }
	exports['your-dispatch']:Send(alert.title, alert.description, alert.coords)
end
```

`alert.code` is `breach`, `train`, `security`, `gunfire`, or `hack_failed`. The resource applies throttling before it calls the function. Replace the `exports` line with your dispatch resource's own call.

## Admin and recording mode

Every admin command checks the ACE in `ServerConfig.Admin.ace` (default `admin`) on the server, and writes an audit line to the server console.

A heist started with `/thstart` is a recording heist. It changes these rules:

- It needs no police on duty, no equipment, and one crew member.
- It ignores cooldowns and turns off failure timers.
- It shows police alerts to the admin only.
- It gives items and money in a sandbox inventory, never the real one. To use the real economy, set `ServerConfig.Admin.allowLiveEconomy = true` and start with `economy` set to `live`.

Admin commands that change the world are refused on a live heist. `/threset` works on both kinds.

| Command | Effect |
|---|---|
| `/thadmin` | Open the admin panel with a form for every command and a live view of the heist. |
| `/thstart [point] [variation] [secured] [guards] [mode] [seed] [economy]` | Start a recording heist. A seed repeats the same cargo, colours, and codes. |
| `/thstage <stage>` | Jump to `contract`, `hack`, `intercept`, `chase`, `braking`, `stopped`, or `escape`. |
| `/thspawn [point]` | Jump to the chase, with the train upstream of the point. |
| `/thgoto <target> [arg]` | Teleport to `contact`, `depot`, `zone`, `train`, `car <n>`, `container <slot>`, or `buyer`. |
| `/thboard [car]` | Stand on a carriage. Car 0 is the locomotive. |
| `/thstop` | Pull the emergency brake. |
| `/thresume` | Release the brake. |
| `/thguards <count\|passive\|clear>` | Replace the guards with a number of new ones, make them ignore you, or remove them. |
| `/thcargo <kind> [count]` | Fill `count` secured containers with one loot kind. |
| `/thbreach [slot] [grinder\|thermite]` | Seal a container again and teleport to its lock. |
| `/thloot [slot]` | Open a container with fresh loot. |
| `/thdispatch [code]` | Preview a police alert. |
| `/thbuyer` | Jump to the escape with a sandbox haul, next to the buyer. |
| `/thdebug [topic]` | Toggle an overlay: `train`, `targets`, `scenes`, `guards`, `geometry`, `nudge`, `capture`, or `cinematic`. |
| `/threset` | End the heist and remove everything it created. |

A slot is a carriage number and a container position. For example, `c3s1` is the front container of carriage 3, and `c3s2` is the rear one.

Every player can use two commands:

| Command | Effect |
|---|---|
| `/thhud` | Hide or show the heist HUD. `Config.UI.cinematicCommand` sets the name. |
| `/thmanifest` | Take out or put away the manifest tablet, after the hack. |

## Before you go live

- Set `ServerConfig.Admin.enabled = false`, or grant the `admin` ACE to trusted staff only.
- Keep `Config.Debug = false`.
- Check `minPolice`, the cooldowns, and the prices against your server's economy.

## Troubleshooting

| Problem | Fix |
|---|---|
| Guards stand idle | Run `/thdebug guards`. It shows whether the alarm is on and each guard's owner, weapon, and target. |
| No grinder sound during the cut | Set `Config.Scenes.breach.playSounds = true`. |
| Container props jitter, or third eye misses the lock on a stopped train | Set `Config.Render.detachWhenStopped = true`. |

## Known limitations

- One heist runs at a time per server. A second crew waits for the cooldown.
- In some solo tests, guards did not react until they were shot.
- The qbx_police blip fades after about three minutes, whatever `durationSeconds` says.
- Reinforcements arrive on foot from the far end of the train, not in vehicles.
- Signal mode sends no train alert, because the crew never touches the train.
- Players who watch a hack see the USB stick and phone vanish when the puzzle closes.
- Six interception points ship in `data/routes.lua`. A track tool generated them from the game files, and that tool is not part of this release.

## License

spacex-train-heist uses the MIT License with the Commons Clause. You can use it on any server, change it, and share it, including your changed versions. You cannot sell it. You also cannot charge for a product or service whose value comes mainly from it, such as a paid download, a paid install, or paid support. The [LICENSE](LICENSE) file has the full terms.

Some files keep their own licenses:

- The Saira typeface in `html/fonts` uses the SIL Open Font License 1.1. See `html/fonts/OFL.txt`.
- The item icons in `install/images` are listed in `install/images/CREDITS.txt`.
- GTA V models, animations, and sounds are referenced by name. This repository does not include them.
