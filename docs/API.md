# StrikeCore API Reference

Require the module from wherever you placed `src/` (typically `ReplicatedStorage.StrikeCore`):

```lua
local StrikeCore = require(ReplicatedStorage:WaitForChild("StrikeCore"))
```

All functions on `StrikeCore` use dot syntax (`.`), not colon syntax (`:`).

---

## Server Setup & Lifecycle

### `StrikeCore.init(config: PartialConfig?)`
Initializes the server-side framework, creates `ReplicatedStorage.StrikeCoreRemotes` (`Request` and `Feedback` `RemoteEvent`s), and begins tracking players.
- **Server-only** (errors if called on the client).
- **Call once** (errors if called again before `shutdown()`).
- Validates `config` before creating any state; if invalid, `init()` errors and leaves the framework uninitialized so you can retry.

#### `Config` Defaults
| Key | Default | Valid Range | Description |
|-----|---------|-------------|-------------|
| `rateLimitBurst` | `10` | `1..1000` (integer) | Max requests a player can send in a burst. |
| `rateLimitRefillPerSecond` | `5` | `0.01..1000` | Request tokens refilled per second. |
| `timeToleranceSeconds` | `0.25` | `0..5` | Allowed clock skew between `clientTime` and server time. |
| `targetRadius` | `3` | `0..20` | Target hit radius in studs. |
| `debugLogging` | `false` | `boolean` | Enables verbose rejection logging. |

### `StrikeCore.isInitialized(): boolean`
Returns `true` if `init()` has been called and `shutdown()` has not.

### `StrikeCore.shutdown()`
Stops the server side and disconnects remotes. Registered abilities and modifiers are preserved, allowing `init()` to be called again.

---

## Abilities & Modifiers

Can be called **before or after** `init()`.

### `StrikeCore.registerAbility(def: AbilityDef)`
Registers a new ability definition. Rejects invalid fields, unknown keys, or duplicate `id`s.

```lua
export type HitShape = "Ray" | "Sphere" | "Cone"

export type AbilityDef = {
	id: string,
	damage: number,               -- >= 0
	range: number,                -- studs, > 0
	cooldown: number,             -- seconds, >= 0
	windup: number?,              -- seconds before hit resolves, >= 0
	hitShape: HitShape,
	coneAngle: number?,           -- degrees (0 < angle <= 360), required for "Cone"
	requiresLineOfSight: boolean?,
	tags: { string }?,
}
```

### `StrikeCore.addModifier(mod: Modifier)`
Adds a damage modifier to the pipeline. Lower `priority` runs first; equal priorities run in insertion order.

```lua
export type DamageContext = {
	attackerId: number,
	victimId: number,
	abilityId: string,
	tags: { string },
	baseDamage: number,
}

export type Modifier = {
	id: string,
	priority: number,
	apply: (damage: number, ctx: DamageContext) -> number, -- must not yield
}
```

### `StrikeCore.removeModifier(id: string): boolean`
Removes a modifier by `id`. Returns `true` if found and removed.

---

## Server Signals & Helpers

### `StrikeCore.onHit` (`Signal<Player, Instance, number>`)
Fires on the server when a target takes damage: `(attacker: Player, victim: Instance, finalDamage: number)`.
Listener errors are logged as warnings and do not break combat or other listeners.

### `StrikeCore.onRejected` (`Signal<Player, string>`)
Fires on the server when a request is rejected: `(player: Player, reason: RejectReason)`.

### `StrikeCore.request(player: Player, req: HitRequest): HitResult`
Manually submits a combat request on the server (useful for server-driven attacks or testing). Requires `init()`.

```lua
export type HitRequest = {
	abilityId: string,
	aimDirection: Vector3,
	clientTime: number?,
}
```

### `StrikeCore.registerNpc(model: Model): number`
Registers an NPC `Model` (must have a `Humanoid` and `PrimaryPart` / `HumanoidRootPart`) and returns its negative numeric `entityId`. Requires `init()`.

### `StrikeCore.unregisterNpc(id: number)`
Removes a registered NPC from combat tracking. Requires `init()`.

### `StrikeCore.setInvulnerable(entityId: number, invulnerable: boolean): boolean`
Toggles invulnerability for a player (`player.UserId`) or NPC (`registerNpc` id). Returns `false` if the entity is not registered. Requires `init()`.

---

## Client API

### `StrikeCore.connectClient(): Client`
Connects to `StrikeCoreRemotes` and returns a `Client` handle. **Client-only** (errors if called on the server).

- `client:request(abilityId: string, aimDirection: Vector3)` — Sends an ability request with `Workspace:GetServerTimeNow()`.
- `client.onResult` (`Signal<string, HitResult>`) — Fires immediately with the server's response `(abilityId, result)`.
- `client.onResolved` (`Signal<string, HitResult>`) — Fires when a `windup` ability finishes resolving.
- `client:destroy()` — Disconnects remote listeners and clears signals.

#### `HitResult` & `RejectReason`
```lua
export type RejectReason =
	"Cooldown" | "RateLimited" | "OutOfRange" | "NoLineOfSight"
	| "BadArgs" | "Dead" | "UnknownAbility" | "StaleRequest"

export type HitInfo = {
	targetId: number,
	finalDamage: number,
	killed: boolean,
}

export type HitResult = {
	accepted: boolean,
	reason: RejectReason?,
	hits: { HitInfo },
}
```
