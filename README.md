# spacex-train-heist

Freight train heist for Qbox: intercept a moving mission train, stop it, breach containers, sell the haul.

## Installing

This section covers everything outside the resource folder: the server config line, the inventory items, the item images and the admin permission. Nothing here is applied automatically.

## Requirements

| Requirement | Tested with | Notes |
|---|---|---|
| FiveM server with OneSync | txAdmin default | The train and guards are server-owned networked entities. |
| Game build | `sv_enforceGameBuild 3258` | The `freight2` locomotive ships in build 3095 and later. |
| qbx_core | 1.24.1 | Players, jobs, duty counts and money. |
| ox_lib | 3.42.2 | Callbacks, commands, skill checks, progress bars, notifications. |
| ox_target | 1.18.1 | Every in-world interaction. |
| ox_inventory | 2.48.1 | Items, capacity checks and removal at the buyer. |
| qbx_police | 1.0.0 | Optional. It is the default dispatch adapter. Other dispatch resources plug in through `ServerConfig.Dispatch`. |

oxmysql is not used. Cooldowns are stored with the resource's key-value store (KVP).

## Steps

1. **Place the folder.** Keep it at `resources/spacex-train-heist`. No bracket folder ensure covers that path, so the resource needs its own line.

2. **Ensure it after its dependencies.** In `server.cfg`, below `ensure [ox]` and `ensure [qbx]`:

   ```cfg
   ensure spacex-train-heist
   ```

3. **Add the items.** Open `install/ox_inventory_items.lua`. Copy every entry between `-- BEGIN spacex-train-heist items` and `-- END spacex-train-heist items` into the `return { ... }` table of `ox_inventory/data/items.lua`. Thermite uses the stock `thermite` item that ox_inventory already defines.

4. **Copy the item images.** Copy `install/images/*.png` into `ox_inventory/web/images/`. ox_inventory finds an image by item name, so no item needs an `image` field.

5. **Grant the admin permission.** Recording and test commands check the ACE named in `ServerConfig.Admin.ace` (default `admin`). Most Qbox servers already grant it in `permissions.cfg`:

   ```cfg
   add_ace group.admin admin allow
   ```

6. **Restart the server.** ox_inventory reads `items.lua` at start, so a full restart is the simplest way to load the new items together with the resource.

## Configuration

| File | Who can read it | What it holds |
|---|---|---|
| `config/shared.lua` | Server and every client | Models, car layout, loot visuals, scenes, target labels and icons, HUD position. |
| `config/server.lua` | Server only | Contacts, depots, buyers, prices, loot odds, train settings, guards, dispatch, timers, cooldowns, admin mode. |
| `data/routes.lua` | Server only | Interception points with approach paths, and the positions of contacts, depots and buyers beside real track. |

Loot odds, prices, routes and buyer positions live only in server-only files, so clients never download them.

### Before a public release

- Set `ServerConfig.Admin.enabled = false`. This removes every `/th*` command and the admin panel.
- Keep `Config.Debug = false`.
- Check the rights to the six item images marked in `install/images/CREDITS.txt`. CC0 replacements are listed there.

### Dispatch with another resource

Set `ServerConfig.Dispatch.adapter = 'custom'` and give `ServerConfig.Dispatch.custom` a function. It runs on the server and receives one table:

```lua
{ code = 'breach', title = 'Freight Breach', description = '...', coords = vector3(...), radius = 120, durationMs = 180000, heistId = 7 }
```

`code` is one of `breach`, `train`, `security`, `gunfire` or `hack_failed`. Throttling has already been applied when the function runs. Set `adapter = 'none'` to turn police alerts off.

The qbx_police adapter sends the same events qbx_truckrobbery uses. Its map blip fades after about three minutes whatever `durationSeconds` says.
