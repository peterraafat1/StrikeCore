# StrikeCore

A small, reusable, **server-authoritative** combat framework for Roblox written in strict Luau (`--!strict`).

The client only sends **intent** (`abilityId`, `aimDirection`, `clientTime`). The server owns all validation, cooldowns, rate limiting, line-of-sight checks, damage modifiers, and health updates.

## Features (v1)

- **Data-driven abilities** (`id`, `damage`, `range`, `cooldown`, optional `windup`, `hitShape`, `coneAngle`, `requiresLineOfSight`, `tags`).
- **Server-side hit validation** (`Ray`, `Cone`, `Sphere`, range + target radius, optional line-of-sight raycast, timestamp window).
- **Per-player cooldowns & token-bucket rate limiting**.
- **Ordered damage pipeline** with priority-sorted modifiers (armor, buffs, crits) and frozen `DamageContext`.
- **NPC & player combat state** (`registerNpc`, `unregisterNpc`, `setInvulnerable`).
- **Client feedback** via `onResult` (immediate) and `onResolved` (post-windup).
- **240 unit tests** running pure Luau outside Roblox via [Lune](https://lune-org.github.io/docs/).
- **Interactive demo arena** with 3 abilities (`Slash`, `Bolt`, `Slam`), practice dummies, and cheat-test buttons.

## Installation

### Option 1: Rojo (recommended)

1. Copy `src/` into your project (for example under `ReplicatedStorage.StrikeCore`), or build a `.rbxm` model with [Rojo](https://rojo.space/):
   ```powershell
   rojo build default.project.json -o StrikeCore.rbxm
   ```
2. Drag `StrikeCore.rbxm` into `ReplicatedStorage` in Roblox Studio.

### Option 2: Toolchain with Rokit

The repository includes `rokit.toml` pinned to `lune@0.11.1` and `rojo@7.7.1`:
```powershell
rokit install
```

## Quick Start

### Server (`Script` in `ServerScriptService`)

```lua
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StrikeCore = require(ReplicatedStorage:WaitForChild("StrikeCore"))

-- 1. Register abilities (data)
StrikeCore.registerAbility({
	id = "Slash",
	damage = 15,
	range = 8,
	cooldown = 0.8,
	hitShape = "Cone",
	coneAngle = 90,
})

-- 2. Optional damage modifiers (lower priority runs first)
StrikeCore.addModifier({
	id = "Armor",
	priority = 10,
	apply = function(damage, ctx)
		return damage * 0.8
	end,
})

-- 3. Listen to server events
StrikeCore.onHit:Connect(function(attacker, victim, damage)
	print(attacker.Name, "hit", victim.Name, "for", damage)
end)

StrikeCore.onRejected:Connect(function(player, reason)
	print(player.Name, "rejected:", reason)
end)

-- 4. Initialize once on the server
StrikeCore.init({
	debugLogging = false,
})
```

### Client (`LocalScript` in `StarterPlayerScripts`)

```lua
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local StrikeCore = require(ReplicatedStorage:WaitForChild("StrikeCore"))

local client = StrikeCore.connectClient()

client.onResult:Connect(function(abilityId, result)
	if not result.accepted then
		warn(abilityId, "rejected:", result.reason)
	else
		print(abilityId, "hits:", #result.hits)
	end
end)

-- Ask the server to use an ability
local aim = Workspace.CurrentCamera.CFrame.LookVector
client:request("Slash", aim)
```

## Running the Demo Arena

![StrikeCore Demo](docs/demo.gif)

The `demo/` folder contains a full playable arena (`demo.project.json`) with three abilities (`Slash`, `Bolt`, `Slam`), respawning practice dummies, and **cheat buttons** (spam x30, fake target + 9999 dmg, out-of-range, through-wall, bad types, NaN aim, unknown ability, stale timestamp) so you can watch the server reject them live.

```powershell
rojo serve demo.project.json
```

Then open a fresh Baseplate in Roblox Studio, click **Plugins → Rojo → Connect**, and press **Play (F5)**.

## Limitations

- **No lag compensation**: Requests are checked against a fixed `timeToleranceSeconds` window; there is no server-side position rewind.
- **Sphere hitboxes**: Targets are modeled as spheres (`targetRadius`) around their root position rather than per-limb or mesh hitboxes.
- **Humanoid-only**: Health, death, and damage application assume Roblox `Humanoid` characters and NPCs.

## Running Tests

```powershell
lune run tests/run
```

Expected output: `240 passed, 0 failed`.

## Documentation

- [API Reference](docs/API.md)
- [Design & Threat Model](docs/Design.md)
- [Testing Guide](docs/Testing.md)

## License

MIT — see [LICENSE](LICENSE).
